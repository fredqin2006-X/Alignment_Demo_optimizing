"""Replay the native witnesses and inspect the clean JMAP as ordinary files."""
import base64
import csv
import hashlib
import json
import re
import struct
import sys
from pathlib import Path

ROAD = "/Script/DSGame.RoadBuildingActor:"
MSG = "/Script/DSGame.DSMessageWidget:"
EXEC = {
    ROAD + "OnCrossSectionKeyChanged": 0x555C690,
    ROAD + "OnCrossSectionTypeChanged": 0x555C740,
    ROAD + "GetCrossSectionKey": 0x5558670,
    ROAD + "GetEditRoadId": 0x5558910,
    ROAD + "LaneOffsetRoad": 0x555B8E0,
    ROAD + "GeoTransform": 0x5557E10,
    ROAD + "SwitchEditAnchor": 0x5561440,
    ROAD + "GetRoadsNeedSync": 0x5559F40,
    ROAD + "SubmitDualRoads": 0x5561390,
    MSG + "OnUserConfirmed": 0x551C620,
}
UI = ("UI_03_RoadCrossSection_C:OnSelectionChanged", "UI_03_RoadCrossSection_C:OnMenuChanged",
      "UI_03_RoadCrossSection_C:ExecuteUbergraph_UI_03_RoadCrossSection",
      "UI_MessageBox_C:ExecuteUbergraph_UI_MessageBox", "UI_RoadInfo_C:ExecuteUbergraph_UI_RoadInfo")
MATCH = re.compile(r"sectionkey|crosssection|widthinfo|laneparam|station|presetkey|templatekey", re.I)
NAMES = re.compile(r"crosssection|roadisupdate|updateroad|roaddata|roadwidth|lanewidth|sectionkey|"
                   r"setroad|selectroad|selectanchor|lanesection|roadsection", re.I)
FIELDS = {
    "RoadBuildingActor": ("m_OperationType", "m_Hit", "m_CreateParams", "m_Core", "m_Snapshots", "m_SnapshotCursor"),
    "RoadBuilding_CreateParams": ("UsedCrossSectionKey", "SelectedCrossSectionKey"),
    "RBCore": ("Map_Road", "EditRoadId"),
    "CloRoad": ("RoadId", "Geometries", "CrossSectionKey", "WidthInfo"),
    "CloRoadGeometry": ("BS", "ES"),
    "DualRoadGeom": ("m_CrossSectionKey", "m_CrossSectionLaneParam"),
}


def check_hash(path, expected):
    with path.open("rb") as src:
        actual = hashlib.file_digest(src, "sha256").hexdigest()
    if actual != expected:
        raise ValueError(f"{path.name}: expected {expected}, got {actual}")
    print(path.name, actual)


def verify_pe(path):
    check_hash(path, "7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d")
    with path.open("rb") as src, Path(__file__).with_name("native.tsv").open(encoding="utf8") as ledger:
        src.seek(0x3c)
        pe, = struct.unpack("<I", src.read(4))
        src.seek(pe + 4)
        _, count, _, _, _, opt, _ = struct.unpack("<HHIIIHH", src.read(20))
        src.seek(opt, 1)
        sections = [struct.unpack("<8sIIIIIIHHI", src.read(40)) for _ in range(count)]
        rows = list(csv.DictReader(ledger, delimiter="\t"))
        for row in rows:
            rva = int(row["RVA"], 16)
            expected = bytes.fromhex(row["bytes"])
            section = next(s for s in sections if s[2] <= rva and rva + len(expected) <= s[2] + s[3])
            offset = rva - section[2] + section[4]
            src.seek(offset)
            if int(row["file_offset"], 16) != offset or src.read(len(expected)) != expected:
                raise ValueError(row)
        print("Matched native instructions, names, registration pairs and literals:", len(rows))


def inspect_jmap(path):
    check_hash(path, "e4b0b2a7744aada9c11acc86a8ac4a4cd0d0d89cdb40ffe672fd1fdb633ca3a4")
    dump = json.loads(path.read_bytes())
    image = int(dump["image_base_address"], 16)
    funcs = {k: v for k, v in dump["objects"].items() if v["type"] in ("Function", "DelegateFunction")}
    addr = {int(v["address"], 16): k for k, v in funcs.items()}
    print("Capture", dump["metadata"]["timestamp"], "module base", hex(image))
    for owner, names in FIELDS.items():
        obj = dump["objects"]["/Script/DSGame." + owner]
        fields = {p["name"]: p for p in obj["properties"]}
        for field in names:
            prop = fields[field]
            print(f"{owner}.{field} +{prop['offset']:#x} size {prop['size']:#x} {prop['type']}")
    for k, rva in EXEC.items():
        f = funcs[k]
        actual = int(f["func"], 16) - image
        if actual != rva or "FUNC_Native" not in f["function_flags"]:
            raise ValueError(f"native binding mismatch for {k}")
        params = [p["name"] + "=" + p["type"] for p in f["properties"] if "CPF_Parm" in p["flags"]]
        print(f"{k} exec RVA {actual:#x}", ", ".join(params))

    game = {k: v for k, v in funcs.items() if k.startswith("/Script/DSGame.")}
    print("DSGame function/delegate records", len(game), "native-flagged",
          sum("FUNC_Native" in v["function_flags"] for v in game.values()))
    print("Matching reflected function or argument names (including unrelated domains)")
    for k, f in game.items():
        names = [p["name"] for p in f["properties"] if "CPF_Parm" in p["flags"] and "CPF_ReturnParm" not in p["flags"]]
        args = " ".join(names)
        if NAMES.search(k.split(":")[-1]) or MATCH.search(args) or (re.search("roadid", args, re.I) and
                                  re.search("range|start|end|begin|width|length|section|key|preset", args, re.I)):
            print(k, args)

    print("Kismet offsets are byte offsets into each base64-decoded script")
    scan = re.compile(rb"(?=([\x1c\x46\x68])(.{8}))", re.S)
    scripts = 0
    for k, f in funcs.items():
        if not f["script"]:
            continue
        scripts += 1
        code = base64.b64decode(f["script"], validate=True)
        if k.endswith(UI[3]):
            if code[0x120:0x125] != bytes.fromhex("06 d9 00 00 00"):
                raise ValueError("message box cancel jump mismatch")
            print(f"{k} +0x120 EX_Jump -> +0xd9")
        props = {int(p["address"], 16): p["name"] for p in f["properties"]}
        for m in scan.finditer(code):
            target = addr.get(int.from_bytes(m[2], "little"))
            if not target:
                continue
            # Pick up the key/type entry's direct references anywhere in the snapshot.
            # In the named UI scripts also show direct calls relevant to selection, confirm and push.
            if not (target in (ROAD+"OnCrossSectionKeyChanged", ROAD+"OnCrossSectionTypeChanged") or
                    (k.endswith(UI) and (target.startswith((ROAD, MSG)) or target.endswith(":Conv_NameToString"))) or
                    ("Button_" in k and k.startswith("/Game/") and target.endswith(UI[3:]))):
                continue
            start = m.start()
            pos = start + 9
            args = []
            # Decode the simple operands used at these call sites. Preserve other tokens as hex.
            while pos < len(code) and code[pos] != 0x16:
                token = code[pos]
                if token == 0 and pos+9 <= len(code):
                    a = int.from_bytes(code[pos+1:pos+9], "little")
                    args.append(props.get(a, hex(a)))
                    pos += 9
                elif token in (0x27, 0x28):
                    args.append("true" if token == 0x27 else "false")
                    pos += 1
                elif token == 0x1d and pos+5 <= len(code):
                    args.append(hex(int.from_bytes(code[pos+1:pos+5], "little")))
                    pos += 5
                else:
                    args.append(f"other expression {token:#x}")
                    break
            print(f"{k} +{start:#x} opcode {m[1].hex()} -> {target} ({', '.join(args)})")
    print("Scanned nonempty function scripts", scripts)


if __name__ == "__main__":
    exe_path, clean_jmap = map(Path, sys.argv[1:])
    verify_pe(exe_path)
    inspect_jmap(clean_jmap)
