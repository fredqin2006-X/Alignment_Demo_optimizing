import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { performance } from "node:perf_hooks";

const gameRoot = "F:/SteamLibrary/steamapps/common/ALIGNMENT_Demo";
const gamePath = join(gameRoot, "DSGame/Binaries/Win64/DSGame-Win64-Shipping.exe");
const reflection = resolve("../../probe/dumps/7ead11e2");
const evidence = "evidence/v1.1/WP1";
const sha256 = buffer => createHash("sha256").update(buffer).digest("hex").toUpperCase();
const hex = value => "0x" + value.toString(16);
const image = readFileSync(gamePath);
const digest = sha256(image);
assert.equal(digest, "7EAD11E2085C690D2C08554A4160D4857C1EB9D7CC866B7BC2A436A44B042F6D");
const pe = image.readUInt32LE(0x3c);
assert.equal(image.toString("ascii", pe, pe + 4), "PE\0\0");
const sections = new Map();
let header = pe + 24 + image.readUInt16LE(pe + 20);
for (let i = 0; i < image.readUInt16LE(pe + 6); i++, header += 40) {
  sections.set(image.toString("ascii", header, header + 8).replace(/\0+$/, ""), {
    rva: image.readUInt32LE(header + 12),
    size: image.readUInt32LE(header + 16),
    offset: image.readUInt32LE(header + 20),
  });
}
const code = sections.get(".text");
const data = sections.get(".rdata");
const rva = offset => offset - code.offset + code.rva;
const rip = offset => rva(offset) + 7 + image.readInt32LE(offset + 3);
const raw = address => address - data.rva + data.offset;

function cString(address, encoding) {
  const start = raw(address);
  if (start < data.offset || start >= data.offset + data.size) return "";
  const stride = encoding === "utf16le" ? 2 : 1;
  let end = start;
  while (end < start + 768 && end + stride <= data.offset + data.size) {
    if (stride === 2 ? image.readUInt16LE(end) === 0 : image[end] === 0) break;
    end += stride;
  }
  return image.toString(encoding, start, end);
}

function save(section, filename, content, started) {
  writeFileSync(join(evidence, section, filename), content);
  console.log(JSON.stringify({ section, filename, elapsed_seconds: (performance.now() - started) / 1000 }));
}

function declarations(section, names, enumNames = []) {
  const started = performance.now();
  const files = [["DSGame.hpp", names], ["DSGame_enums.hpp", enumNames]];
  const output = [`EXE SHA-256 ${digest}`];
  for (const [file, targets] of files) {
    if (!targets.length) continue;
    const bytes = readFileSync(join(reflection, file));
    const lines = bytes.toString("utf8").split(/\r?\n/);
    output.push(`\n${file} SHA-256 ${sha256(bytes)}\n`);
    for (const name of targets) {
      const first = lines.findIndex(line => new RegExp(`^(?:struct|class|enum class) ${name}(?:\\s|$)`).test(line));
      assert(first >= 0, name);
      const last = lines.findIndex((line, index) => index > first && line.startsWith("};"));
      assert(last > first, name);
      output.push(...lines.slice(first, last + 1).map((line, index) => `${first + index + 1}\t${line.trimEnd()}`), "");
    }
  }
  save(section, "reflection.txt", output.join("\n"), started);
}

declarations("profile", [
  "FCloRoad", "FRoadElevationList", "FRoadElevationPoint", "FRoadElevationCurve",
  "ARoadBuildingActor", "URoadElevationEditComponent",
], ["ERoadBuildingOperateType"]);
declarations("structure", [
  "UBridgePageWidget", "UTunnelPageWidget", "ABriderTunnelManagerActor", "FBridgeData", "FTunnelData",
  "FRoadCtrParser", "ADualRoadGeom", "ATunnelObject", "ARoadBedSegmentManagerActor", "ARoadEdgeLineActor", "ARoadBedSegmentActor",
  "FRadBedSegmentCreateParams", "FRBS_EdgeLine", "FRBS_EdgePos", "FRBS_EdgeSection",
  "ASlopePart", "FArtificialSlopeSegment", "FPolygon", "FCloRoad_OverlapSpan", "FPolygonOverlapPoint",
], ["ERoadBedType", "ERBS_ManagerOperateType"]);

const resourcesStarted = performance.now();
const tocPath = join(gameRoot, "DSGame/Content/Paks/DSGame-Windows.utoc");
const toc = readFileSync(tocPath);
const resources = readFileSync("recon/strings_road.txt", "utf8").split(/\r?\n/)
  .filter(line => line.includes("\tindex-name\t") &&
    /\/BriderTunnelManager\/|T_BridgeSplitting_|MI_RoadBedRange_(?:Bridge|Tunnel)|T_RoadMetric_Bridge/.test(line));
const resourceRows = resources.map(row => {
  const [, , , path] = row.split("\t");
  const leaf = path.split("/").at(-1);
  const offset = toc.indexOf(Buffer.from(leaf + "\0"));
  assert(offset >= 0, leaf);
  return `${hex(offset)}\t${leaf}\t${path}`;
});
save("structure", "resources.tsv", [
  `UTOC SHA-256\t${sha256(toc)}`, "leaf_file_offset\tleaf_verified_in_utoc\tpath_from_previous_inventory",
  ...resourceRows, "",
].join("\n"), resourcesStarted);

const started = performance.now();
const rows = [];
const targets = new Map();
const prefix = Buffer.from("4c8d0d", "hex");
let registrations = 0;
for (let i = image.indexOf(prefix, code.offset); i >= 0 && i + 21 < code.offset + code.size; i = image.indexOf(prefix, i + 1)) {
  if (image.readUIntBE(i + 7, 3) !== 0x4c8d05 || image.readUIntBE(i + 14, 3) !== 0x488d15) continue;
  if (cString(rip(i + 14), "utf16le") !== "FDSLanguageModule") continue;
  registrations++;
  const key = cString(rip(i + 7), "utf16le");
  const message = cString(rip(i), "utf16le");
  if (!/^(RB_Fail_|Ramp_|Grade(?:Deny|Reverse|Allow)_)/.test(key) &&
      !/交叉|净空|重叠|边坡|坡脚|遮挡|占用/.test(key + message)) continue;
  if (/[\u0000-\u001f\ufffd]/.test(key + message) || !key || !message) continue;
  const row = { key, message, registration: hex(rva(i)), key_rva: hex(rip(i + 7)), text_rva: hex(rip(i)), refs: [] };
  rows.push(row);
  // Some lookups use the original text as their narrow identifier.
  for (let j = i + 21; j <= i + 40; j++) {
    if (image.readUIntBE(j, 3) !== 0x488d15) continue;
    const address = rip(j);
    const lookup = cString(address, "utf8");
    if (lookup === key || lookup === message) {
      row.lookup_rva = hex(address);
      row.lookup = lookup;
      row.lookup_registration_ref = hex(rva(j));
      targets.set(address, row);
      break;
    }
  }
}
const unregisteredLiterals = ["净空 %.1fm%s", "S 大半径连接求解失败（请检查双线净距与桩号范围）"].map(message => {
  const offset = image.indexOf(Buffer.from(message + "\0", "utf16le"), data.offset);
  assert(offset >= data.offset && offset < data.offset + data.size, message);
  const address = offset - data.offset + data.rva;
  const row = { message, text_rva: hex(address), refs: [] };
  targets.set(address, row);
  return row;
});
for (let i = code.offset; i + 7 <= code.offset + code.size; i++) {
  if ((image[i] & 0xf8) !== 0x48 || image[i + 1] !== 0x8d || (image[i + 2] & 0xc7) !== 0x05) continue;
  const target = targets.get(rip(i));
  if (target && hex(rva(i)) !== target.lookup_registration_ref) {
    target.refs.push({ rva: hex(rva(i)), offset: hex(i), bytes: image.subarray(i, i + 7).toString("hex") });
  }
}
assert(rows.some(row => row.key === "RB_Fail_2_2") && rows.some(row => row.key === "Ramp_014"));
const clearanceLiterals = ["净空", "净高", "净距", "桥下高度", "边坡冲突", "边坡压占"].map(literal => {
  const offsets = {};
  for (const encoding of ["utf8", "utf16le"]) {
    const offset = image.indexOf(Buffer.from(literal, encoding), data.offset);
    offsets[encoding] = offset >= 0 && offset < data.offset + data.size ? hex(offset) : null;
  }
  return { literal, first_rdata_file_offset: offsets };
});
save("tips", "registrations.json", JSON.stringify({
  gamePath, digest, registrations, clearanceLiterals, unregisteredLiterals, rows,
}, null, 2) + "\n", started);
