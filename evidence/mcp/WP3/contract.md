# WP3 native and MCP interface

The native bridge embeds src/bridge/build-contracts.json at configure time. An incremental CMake build tracks edits to the JSON. The installer uses the same source. A candidate entry can register a single write and its level without enabling the other writes.

* The hello envelope retains its v1 keys. Its capabilities reflect the executable and configuration before a level is sampled.
* Status adds `executable_sha256` (lowercase digest or null on read failure), `contract_hit`, `contract_features`, `contract_levels` and `level_supported`. Keep `executable_verified` as a compatibility alias for the hash hit. Status capabilities and `allow_write` reflect the current level and configuration.
* `traffic_verify` depends only on its own feature. A missing traffic reader or failed runtime capture returns E_GAME_STATE. Unknown writes return E_VERSION_MISMATCH. Known builds missing the specific write return E_GAME_STATE. A registered write with the switch off returns E_WRITE_DISABLED. Level mismatches return E_GAME_STATE. Dry runs have the same gates.
