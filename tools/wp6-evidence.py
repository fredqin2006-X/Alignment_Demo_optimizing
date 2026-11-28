"""Offline history verification and per-attempt screenshot/native-event matching."""
import argparse
import gzip
import hashlib
import json
import re
import subprocess
from datetime import datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = "7c901a3206f8164139520e250f5cf72e76c39deb"
WP6 = ROOT / "evidence/mcp3/WP6"
FIRST = "evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/"
SECOND = "evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/"
WP2 = "evidence/mcp3/WP2/live/test-user-7037f502-3140-4846-83db-ea60784b3024/"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def rows(data):
    return [json.loads(line) for line in data.decode("utf-8-sig").splitlines() if line]


def history():
    files = {}

    def source(path):
        b = subprocess.check_output(["git", "show", BASE + ":" + path], cwd=ROOT)
        files[path] = {"git_blob_sha256": sha(b), "bytes": len(b)}
        return b

    short = "匝道长度不足"
    closed = "封闭式道路禁止设置平面交叉路口"
    rebuild = "交通仿真路网重建失败：未能采样可通行车道"
    snapshots = []
    for folder, filename, line_field, samples in [
        (FIRST, "native-events.jsonl", "line", [(64, 65, short), (1632, 1633, closed),
         (1632, 1635, rebuild), (2313, 2314, "前方长度不足：110.066 - 98.577"), (2313, 2316, rebuild)]),
        (SECOND, "events.jsonl", "source_line", [(77, 78, short), (93, 94, "前方长度不足：110.083 - 98.589")])
    ]:
        events = {r[line_field]: r for r in rows(source(folder + filename))}
        for start, tip, expected in samples:
            submit, shown = events[start], events[tip]
            require(submit["event"].endswith(":SubmitDualRoads"), "Missing historical submit")
            require(shown["event"].endswith("UI_Tips_C:ShowTip") and shown["data"]["Message"] == expected,
                    "Historical display text changed")
            snapshots.append(dict(source=folder+filename, submit_line=start, tip_line=tip,
                                  submit_tick=submit["tick_ms"], tip_tick=shown["tick_ms"], utc=shown["utc"],
                                  delta_ms=shown["tick_ms"]-submit["tick_ms"], message=expected))

    records = rows(source(WP2 + "checks.jsonl"))
    observed = [r["receipt"] for r in records if r.get("name") == "road_diverge" and
                any(m.get("message") == short for m in r.get("receipt", {}).get("game_messages", []))]
    require(len(observed) == 2 and all(r["effect"] == "applied" for r in observed), "WP2 short exits")
    actions = rows(source(FIRST + "actions.jsonl"))
    require(actions[5]["body"]["road_id"] == "4" and actions[5]["body"]["ramp_connections"] == [],
            "WP1 intersection readback A6")
    require(actions[8]["body"]["road_id"] == "5" and actions[8]["body"]["ramp_connections"] == [],
            "WP1 entry later readback A9")
    trials = []
    for name in ["live-short", "live-folded", "live-return"]:
        p = "evidence/mcp/WP4/" + name + ".jsonl"
        r = rows(source(p))[0]
        if name == "live-return":
            require(r["isError"] and r["body"]["data"]["submitted"] is False and
                    r["body"]["data"]["messages"] == [], "Unexpected historical refusal")
        else:
            require(not r["isError"] and r["body"]["road_id"], "Unexpected historical create")
        trials.append({"source":p, **r})
    for p in [FIRST + "img_intersection_feedback.jpg", FIRST + "img_entry_feedback.jpg",
              "evidence/mcp/WP4/run-9ppre9/img_short_ramp_warning.jpg", FIRST+"sources.json",
              FIRST+"ui.jsonl", FIRST+"editor.jsonl", SECOND+"receipts.jsonl", SECOND+"sources.json",
              WP2+"short-ramp-history.json", WP2+"receipts.jsonl.gz", "evidence/mcp/WP4/run-9ppre9/receipts.jsonl",
              "evidence/mcp/WP6/trial-saves.json", "evidence/mcp/WP6/showtip-reachability.md",
              "evidence/mcp/WP6/showtip-witnesses.tsv", "evidence/mcp3/WP1/static.md"]:
        source(p)
    return {"historical_only":True, "source_commit":BASE, "native_events":snapshots, "wp2_short_exits":observed,
            "phase2_counterexamples":trials, "files":files}


def read(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def review(case_dir, frame, text):
    d = case_dir.resolve()
    require(d.parent.parent == WP6 and re.fullmatch(r"test-user-[a-f0-9-]{36}", d.parent.name),
            "Expected a WP6 live case directory")
    candidate = read(d/"candidate.json")
    require(candidate["id"] == d.name and candidate["message"] == text, "Transcription differs from receipt")
    burst = read(d/"frames.json")
    require(re.fullmatch(r"frame-[0-9]+\.jpg",frame), "Invalid frame filename")
    item = next(i for i in burst["frames"] if i["name"] == frame)
    raw = (Path(burst["folder"])/frame).read_bytes()
    require(raw.startswith(b"\xff\xd8") and sha(raw) == item["sha256"].lower(), "Frame identity mismatch")
    captured = datetime.fromisoformat(item["utc"])
    native = gzip.decompress((d/"native.jsonl.gz").read_bytes())
    receipt_log = rows((d/"receipts.jsonl").read_bytes())
    offsets = next(r for r in receipt_log if "probe_start" in r)
    require(len(native) == offsets["probe_end"]-offsets["probe_start"] and sha(native) == offsets["sha256"],
            "Probe interval integrity failure")
    stream = rows(native)
    tips = [r for r in stream if r["event"].endswith("UI_Tips_C:ShowTip") and r["data"]["Message"] == text]
    matches = []
    for tip in tips:
        # Probe UTC is truncated to seconds. Preserve tick_ms for native ordering.
        t = datetime.fromisoformat(tip["utc"])
        if t <= captured <= t + timedelta(seconds=1+tip["data"]["Time"]):
            matches.append(tip)
    require(len(matches)==1,"Expected one matching native tip during the selected frame")
    tip = matches[0]
    submissions = [r for r in stream if r["event"].endswith(":SubmitDualRoads")]
    if d.name == "protected-endpoint":
        require(not submissions, "Submit hook observed on the pre-submit refusal candidate")
    else:
        require(any(r["tick_ms"] <= tip["tick_ms"] for r in submissions), "Expected prior submit hook")
    if d.name == "short-entry":
        body = read(d/"response.json")["structuredContent"]
        rid, parent = body["ramp_road_id"], body["main_road_id"]
        after_submit = [r for r in stream if r["tick_ms"] >= submissions[0]["tick_ms"] and isinstance(r["data"],dict)]
        # WP1 trial sampler and editor snapshots can both establish direction.
        def entry(row):
            ed = row["data"]
            for editor in ed.get("editors", []):
                if editor.get("object") == ed.get("singleton"):
                    for c in editor["connections"]:
                        if str(c["id"]) == rid and c["RampIn"] == [int(parent), int(rid), False]:
                            return True
            return False
        def ramp_object(row):
            state = row["data"].get("state", {})
            c = state.get("m_ConnetData", {})
            return row["event"] == "BaseRampObject" and state.get("m_RoadOut") is False and \
                c.get("outIsSubHead") is False and str(c.get("SubRoadID",{}).get("RoadId")) == rid and \
                str(c.get("MainRoadId",{}).get("RoadId")) == parent
        require(any(entry(r) or ramp_object(r) for r in after_submit),"Entry direction needs native object/editor evidence")
    evidence = {"transcribed_from_frame":text,"frame":item, "native_tip":tip,"submissions":submissions,
                "raw_native_sha256":sha(native), "files":{}}
    for name in ["target.json","target.jpg","survey.json","survey-after.json","before.json","after.json","delayed.json","operation.json",
                 "response.json","native.jsonl.gz","receipts.jsonl","archive-manifest.json","frames.json","candidate.json"]:
        if (d/name).is_file():
            evidence["files"][name] = sha((d/name).read_bytes())
    image = d/"displayed.jpg"
    if image.exists():
        require(image.read_bytes() == raw, "A different frame is already archived")
    else:
        with image.open("xb") as out:
            out.write(raw)
    report = d/"visual-review.json"
    if report.exists():
        require(read(report) == evidence, "Archived review differs")
    else:
        with report.open("x", encoding="utf-8") as out:
            json.dump(evidence,out,ensure_ascii=False,indent=2)
    print("Visual transcription matched native event and exact receipt. Inspect topology and delivery review separately.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd",required=True)
    h = sub.add_parser("history")
    h.add_argument("--write",action="store_true")
    r = sub.add_parser("review")
    r.add_argument("case_dir",type=Path)
    r.add_argument("frame")
    r.add_argument("transcription")
    args = parser.parse_args()
    if args.cmd == "review":
        review(args.case_dir,args.frame,args.transcription)
    else:
        manifest = history()
        dest = WP6/"historical-sources.json"
        if args.write:
            with dest.open("x",encoding="utf-8",newline="\n") as f:
                json.dump(manifest,f,indent=2,ensure_ascii=False)
                f.write("\n")
        else:
            require(manifest == read(dest),"Historical manifest differs")
        print(f"{len(manifest['files'])} pinned historical sources, {len(manifest['native_events'])} submit-to-tip observations")
