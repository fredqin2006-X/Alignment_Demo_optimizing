# WP3 native and MCP interface

The native bridge embeds src/bridge/build-contracts.json at configure time. An incremental CMake build tracks edits to the JSON. The installer uses the same source. A candidate entry can register a single write and its level without enabling the other writes.

* The hello envelope retains its v1 keys. Its capabilities reflect the executable and configuration before a level is sampled.
* Status adds `executable_sha256` (lowercase digest or null on read failure), `contract_hit`, `contract_features`, `contract_levels` and `level_supported`. Keep `executable_verified` as a compatibility alias for the hash hit. Status capabilities and `allow_write` reflect the current level and configuration.
* `traffic_verify` depends only on its own feature. The integrated reader checks the measured digest and mapped code before calling a native address. A failed ABI check removes traffic from hello and status. A missing reader or unavailable capture returns E_GAME_STATE. Unknown writes return E_VERSION_MISMATCH. Known builds missing the specific write return E_GAME_STATE. A registered write with the switch off returns E_WRITE_DISABLED. Level mismatches return E_GAME_STATE. Dry runs have the same gates.

The mock accepts a lowercase test digest in `ALIGNMENT_MOCK_EXE_SHA256` and uses the shared contract file. Its default legacy fixture exercises all five writes. The status schema also accepts v1 replies from before the contract fields were introduced.

Win64 Release DLL SHA-256 at 6b468a4 (initial JSON with empty current-build features): `7939cdbaaba3fcea7ff1c4e88d223ab93d05dbf1ef2b4c99064abb72667c0494`.
Release DLL SHA-256 with WP5 cross_section_get from e8560d5 and the same JSON is 39ae47bfd53724c97977bbf3b6203eb0bdb1b9628dc515bc4396ce5d5fde790d.
