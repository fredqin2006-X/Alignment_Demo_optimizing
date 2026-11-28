# Map05 native road refusal evidence

**No fixed Map05 coordinates in the saved evidence reproduce a native refusal for either tool.** The shipping executable contains reachable refusal branches for both. Which branch runs depends on the native pointer hit, the generated road, and the map state. The three cases in the earlier WP6 trial list have since been exercised.

| Recorded input | Observed outcome |
|---|---|
| `road_create`, 0.2 m between requested points | Created road 1. Readback length 0.01 m, empty message list. [WP4 receipt](../WP4/live-short.jsonl) |
| `road_create`, three-point foldback | Created road 2. Readback length 678.1891 m, empty message list. [WP4 receipt](../WP4/live-folded.jsonl) |
| `road_diverge`, valid nose then endpoint back over the same main road | No preview. The receipt explicitly records `submitted:false` and `messages:[]`. That run could never reach a submit-time refusal. [WP4 receipt](../WP4/live-return.jsonl) |

## Road creation

The strongest whole-operation refusal is **`道路穿过禁区{0}`**, with the native area name substituted for `{0}`. Within `SubmitDualRoads` (RVA `0x5804ed0`), the builder checks `m_Rules.bEnforceForbidArea` at `0x580521c` and tests the affected road ID against the native forbidden-area passing data at `0x5805312`. A positive result formats the message at `0x58053ff`, calls the draft-tip helper at `0x580559b` and exits at `0x58055bd`, before the apply call at `0x5805638`. The helper calls `DSTools::ShowTip` at `0x57609dc`.

A reproducible crossing requires a submit-ready draft, enforcement enabled, and the new road registered as passing through a particular area. The isolated Map05 baseline `Manual_1.dsarchive` has an empty serialized `Map_ForbidArea` in its first LZ4 frame (property name at decoded offset `0xf5068`). The exported type stores area GUIDs and road IDs. That map contains no polygon coordinates, and the baseline supplies no serialized enforcement value. An empty coverage map also fits a level with a zone and no road through it. These sources do not identify two world-space points that meet the native conditions. [Save identities](trial-saves.json)

Another early exit displays `道路存在不连续线元` if the native continuity check on generated road elements fails (`0x5805191`, `0x57fc241`, `0x57fc251`, `0x58051ae`). MCP supplies pointer positions. It cannot set adjacent generated elements' endpoints or directions independently. Separately, `封闭式道路禁止设置平面交叉路口` is emitted during junction processing at `0x5807a26`. That path skips the junction locally, so the message alone cannot establish that road creation failed.

## Road divergence

**`该道路不允许创建匝道`** (localization key `RB_Fail_1_0`) is reachable on the second clicked point, before submission. The ramp builder resolves the selected main road and the current hit road at `0x57d08b6` and `0x57d08c1`. It discards a hit on that same main road at `0x57d08c8`. With a valid hit on a distinct registered road, `0x57d0975` tests that road's `PrimaryData.bAllowModify` and `bAllowCreateRamp`. Either flag being false selects the message at `0x57d097e` and returns false at `0x57d1752`. In create mode, a failed click forwards the populated draft text to the tip helper. This is the most direct refusal to target if a saved scene identifies a second road with either flag false and a verified pointer hit on that road.

The archived successful ramp establishes a valid nose at native station 100.2702 m. It supplies no protected endpoint. The four serialized occurrences of each permission flag in the first frame of its associated `Manual_4.dsarchive` all carry the same true Boolean tag. The bridge computes the first click from the parent and station and replaces the caller's first ramp point. Changing that point cannot force the native “off main road” case. [Successful ramp](trial-ramp.jsonl) · [Nose construction](../../../src/bridge/native.cpp)

**`匝道的长度不够`** is a later native ramp-generation failure. After submit enters apply, the ramp pass calls `StaticGenerateRamp` at `0x580813f`. Both its existing-object and newly created-object paths call the checker (`0x58cd9f0`, `0x58cdb49`). The checker requires valid main and sub-road lookups. At `0x58cf933–0x58cf948` it compares the sub-road's native length scalar against `m_ConnetData.SubStopLaneLenth + 10.0`. A strictly smaller value selects the literal at `0x58cf94a`, calls `ShowTip` at `0x58d06ef` and returns false. The input chord does not determine those operands. The saved ramp omits `SubStopLaneLenth`, and this failure occurs after road application has begun. A subsequent road and connection readback is necessary to establish what was applied.

The executable also registers `匝道偏转角超过45°`. The direct RIP-relative references found for the Chinese literal and the key `RB_Fail_1_2` lead to localization initialization. They do not establish a refusal call from these tools.

## Where a click can stop

The bridge projects a point into the usable viewport and issues one foreground Pawn press/release. The native click handler calls `TryValidHit` at `0x57ed625`. A rejected hit can call `ShowTip` at `0x57ed729` with `无效点击` or tutorial-specific text, before dispatch to `CreateGeo` at `0x57ed7fc`. An offscreen coordinate can fail projection in the bridge before the Pawn receives a click. Inside create mode, a failed click with nonempty draft text can display it. An empty draft takes the exit at `0x57609a0`. If no matching preview exists, WP6 reads back the scene and stops before `SubmitDualRoads`. A missing preview alone therefore cannot identify a particular native refusal. [Pointer, preview and submission](../../../src/bridge/lua/road_edit.lua)

WP4 on main at `bd908cc` requires matching displayed text and warning evidence to promote a measured road no-effect to `E_GAME_REJECTED`. A static `DSTools::ShowTip` call site establishes neither an observed widget nor a matching warning for a specific request. [WP4 capture implementation](../../../src/bridge/lua/game_messages.lua)

## Offline replay

Paths below are relative to the **main checkout** unless an absolute path is given. The numeric addresses above are PE RVAs. The [instruction and literal ledger](showtip-witnesses.tsv) also gives raw file offsets. It includes the reflected UFunction-to-native calls and the exact UTF-8 and UTF-16LE literals.

- Executable: `F:/SteamLibrary/steamapps/common/ALIGNMENT_Demo/DSGame/Binaries/Win64/DSGame-Win64-Shipping.exe`, SHA-256 `7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d`.
- Clean reflection export: `probe/dumps/7ead11e2/unhooked/DSGame-5.8.4-58902052+++UE5+Release-5.8-30afe5ff.jmap`, SHA-256 `e4b0b2a7744aada9c11acc86a8ac4a4cd0d0d89cdb40ffe672fd1fdb633ca3a4`. The companion `probe/dumps/7ead11e2/DSGame.hpp` gives the ramp permission fields around line 486, area relationships around line 563, `SubStopLaneLenth` at line 1782, the enforcement flag at line 2027 and `m_ConnetData` at line 2922.
- Isolated saves: `build/test-user-5518df11-63af-406f-b559-e8104c216ff5/Saved/DSRecord/Archive/Level_5/`. [Per-file SHA-256](trial-saves.json)

Run the following Python from the WP6 worktree to check the ledger against the original executable as a data file.

```python
import csv
import hashlib
from pathlib import Path

image = Path("F:/SteamLibrary/steamapps/common/ALIGNMENT_Demo/DSGame/Binaries/Win64/DSGame-Win64-Shipping.exe")
ledger = Path("evidence/mcp/WP6/showtip-witnesses.tsv")
with image.open("rb") as exe, ledger.open(encoding="utf-8", newline="") as table:
    assert hashlib.file_digest(exe, "sha256").hexdigest() == "7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d"
    for count, row in enumerate(csv.DictReader(table, delimiter="\t"), 1):
        expected = bytes.fromhex(row["bytes"])
        exe.seek(int(row["file_offset"], 16))
        assert exe.read(len(expected)) == expected, row["rva"]
        if row["instruction / literal"].startswith("call 0x"):
            dest = int(row["rva"], 16) + 5 + int.from_bytes(expected[1:5], "little", signed=True)
            assert dest == int(row["instruction / literal"].split()[1], 16), row["rva"]
    print(f"{count} native witnesses verified")
```
