# WP0 工作树与分支盘点

盘点基线为 `main` 1c7f740。已合入以 Git 祖先关系为准。工作树和存档均保留。当前仓库进入本轮前唯一工作树改动为根目录的未跟踪 `.clawbench/uploads/`。

## 工作树

~~~text
worktree E:/Codex-bulid/Alignment_Demo_optimizing
HEAD 1c7f740ec7ff44d2e35d66e3be746a359798329c
branch refs/heads/v1.0/wp0

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-checkpoints
HEAD 5d2fc8921f69cf9fc27f667de244f7c38e354df1
branch refs/heads/mcp3/wp7-checkpoints

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-integration
HEAD 1c7f740ec7ff44d2e35d66e3be746a359798329c
branch refs/heads/v1.0/plan

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-wp2
HEAD 1b175bdcd5d109deb6bf4c1803bed7f460b055ca
branch refs/heads/mcp3/wp2

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-wp3
HEAD f2be2c94e6aaa21c06971b271e232e978ef1f57e
branch refs/heads/mcp3/wp3

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-wp4
HEAD 3a7402724b38d4c87fe06735dc329cbe744fe358
branch refs/heads/mcp3/wp4

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-wp5
HEAD 102a6442ced77923bf2f9068cb6ddcae95c6817f
branch refs/heads/mcp3/wp5

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-wp6
HEAD 3b8cd92cb535a4630c05ce01fda373d6b6d33b79
branch refs/heads/mcp3/wp6

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-wp8
HEAD 82d4d1f4e9f04550cdec8fed71e9f7d95c95a2fd
branch refs/heads/mcp3/wp8

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/v1.0-wp2
HEAD 1c7f740ec7ff44d2e35d66e3be746a359798329c
branch refs/heads/v1.0/wp2

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/v1.0-wp5
HEAD 1c7f740ec7ff44d2e35d66e3be746a359798329c
branch refs/heads/v1.0/wp5

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/wp1
HEAD 5aad23f0063f747306da08353ad4b52e0a81da96
branch refs/heads/mcp/wp1

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/wp2
HEAD cf12cc8676cf00192b3b47cc9b376e8186e5d338
branch refs/heads/mcp/wp2

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/wp3
HEAD b1a4ffbe31d895e7042f778926027a1f61dae994
branch refs/heads/mcp/wp3

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/wp4
HEAD 1b8810cdba1dcefbebccfc20fce736bb854c751f
branch refs/heads/mcp/wp4

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/wp5
HEAD 44c63ea730e5f9bb714e9f96b4a9bce1e4fece5f
branch refs/heads/mcp/wp5

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/wp6
HEAD ebd11dfb86a4c5eec4e071c2915f3bedd9ff45c9
branch refs/heads/mcp/wp6

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/wp7
HEAD b671e3eb69483d7e9bdfac7e33873c580bfe1d65
branch refs/heads/mcp/wp7

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/wp7-apply
HEAD 94d94d6c6b0f294cd11db06081e68dd7cc9a4ca8
branch refs/heads/mcp/wp7-apply

worktree E:/Codex-bulid/Alignment_Demo_optimizing/build/wp8
HEAD 32f3c1663dcf17cb64d3e4b156ac7c19e1e0ab57
branch refs/heads/mcp/wp8


E:/Codex-bulid/Alignment_Demo_optimizing
 M docs/protocol-schemas.json
 M probe/lua/Phase3Probe/scripts/main.lua
 M src/bridge/CMakeLists.txt
 M src/bridge/build-contracts.json
 M src/bridge/native.cpp
 M src/mcp-server/package.json
 M src/mcp-server/src/index.ts
 M src/mcp-server/src/mock/index.ts
 M src/mcp-server/src/mock/state.ts
 M src/mcp-server/src/protocol-schema.ts
 M src/mcp-server/src/rpc.ts
 M src/mcp-server/src/tools.ts
 M src/mcp-server/tests/mcp.test.ts
 M src/mcp-server/tests/wp7-relay.test.ts
 M tools/wp2-live.mjs
 M tools/wp2-session.ps1
 M tools/wp2-timeout-server.mjs
 M tools/wp3-feedback-live.mjs
 M tools/wp5-live.mjs
 M tools/wp6-capture.mjs
 M tools/wp6-cases.mjs
 M tools/wp6-offline.test.mjs
 M tools/wp7-agent.mjs
 M tools/wp7-audit.mjs
 M tools/wp7-regression.mjs
 M tools/wp7-session.ps1
 M tools/wp7-tip-frames.ps1
?? .clawbench/uploads/
?? VERSION
?? src/mcp-server/scripts/
?? src/mcp-server/src/product-version.ts
?? tools/live/

E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-checkpoints
 M docs/PROTOCOL.md
 M src/bridge/checkpoint.hpp
 M src/bridge/native.cpp
 M src/mcp-server/src/mock/state.ts

E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-integration
(clean)

E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-wp2
(clean)

E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-wp3
(clean)

E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-wp4
 M tools/wp7-session.ps1
?? evidence/mcp3/WP4/live/
?? evidence/mcp3/WP4/run-XLLsp8/
?? evidence/mcp3/WP4/run-ZMocwo/
?? evidence/mcp3/WP4/run-kBhxsg/
?? evidence/mcp3/WP4/run-zklduV/
?? evidence/mcp3/WP4/test-user-4624b83f-3610-48b9-aeac-eb111c844fa5/
?? evidence/mcp3/WP4/test-user-d02af593-6f87-44dc-8a87-3a213921351f/

E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-wp5
A  evidence/mcp3/WP3/REPORT.md
A  evidence/mcp3/WP3/archive-manifest.json
M  evidence/mcp3/WP3/bridge-tests.txt
A  evidence/mcp3/WP3/final-clean.txt
A  evidence/mcp3/WP3/final-files.json
A  evidence/mcp3/WP3/final-idle.json
A  evidence/mcp3/WP3/final-installed.txt
A  evidence/mcp3/WP3/installed-files.json
A  evidence/mcp3/WP3/installed.txt
A  evidence/mcp3/WP3/integrated-clean.txt
A  evidence/mcp3/WP3/integrated-files.json
A  evidence/mcp3/WP3/integrated-installed.txt
A  evidence/mcp3/WP3/integrated-snapshot.json
A  evidence/mcp3/WP3/interim-clean.txt
A  evidence/mcp3/WP3/test-user-26be192d-f771-49b5-83dd-cde38977cb41/receipts.jsonl.gz
A  evidence/mcp3/WP3/test-user-26be192d-f771-49b5-83dd-cde38977cb41/snapshot.json
A  evidence/mcp3/WP3/test-user-26be192d-f771-49b5-83dd-cde38977cb41/tip-6ca3357b-c068-4b27-a319-edf70378c02a-frame-639314608763974763.jpg
A  evidence/mcp3/WP3/test-user-26be192d-f771-49b5-83dd-cde38977cb41/tip-6ca3357b-c068-4b27-a319-edf70378c02a-frame-639314608765291590.jpg
A  evidence/mcp3/WP3/test-user-45f194dd-0b33-4f34-9b9f-a35f00e82558/receipts.jsonl.gz
A  evidence/mcp3/WP3/test-user-45f194dd-0b33-4f34-9b9f-a35f00e82558/snapshot.json
A  evidence/mcp3/WP3/test-user-45f194dd-0b33-4f34-9b9f-a35f00e82558/tip-7ba8a260-13cc-4054-9a39-4b5da15f48ba-frame-639314614988266802.jpg
A  evidence/mcp3/WP3/test-user-45f194dd-0b33-4f34-9b9f-a35f00e82558/tip-7ba8a260-13cc-4054-9a39-4b5da15f48ba-frame-639314614990310645.jpg
A  evidence/mcp3/WP3/test-user-51ef5798-9855-42d1-a2f9-44e8798cf208/receipts.jsonl.gz
A  evidence/mcp3/WP3/test-user-51ef5798-9855-42d1-a2f9-44e8798cf208/snapshot.json
A  evidence/mcp3/WP3/test-user-51ef5798-9855-42d1-a2f9-44e8798cf208/tip-cbc8a67e-6e57-450d-8b84-28ccf50f932f-frame-639314611535949492.jpg
A  evidence/mcp3/WP3/test-user-51ef5798-9855-42d1-a2f9-44e8798cf208/tip-cbc8a67e-6e57-450d-8b84-28ccf50f932f-frame-639314611538250141.jpg
A  evidence/mcp3/WP3/test-user-582645d8-3155-424e-88af-4e4748715a51/receipts.jsonl.gz
A  evidence/mcp3/WP3/test-user-582645d8-3155-424e-88af-4e4748715a51/snapshot.json
A  evidence/mcp3/WP3/test-user-582645d8-3155-424e-88af-4e4748715a51/tip-0c23595e-6151-45c7-9d6b-9beac2767b58-frame-639314612351365819.jpg
A  evidence/mcp3/WP3/test-user-582645d8-3155-424e-88af-4e4748715a51/tip-0c23595e-6151-45c7-9d6b-9beac2767b58-frame-639314612353322732.jpg
M  src/bridge/feedback_ledger.hpp
UU src/bridge/lua/main.lua
MM src/bridge/lua/road_edit.lua
M  src/bridge/native.cpp
UU src/bridge/tests/feedback_ledger.cpp
 M src/bridge/tests/ramp_readback.lua
MM src/bridge/tests/scoped_undo.lua
 M src/mcp-server/src/mock/state.ts
 M src/mcp-server/src/write-scenario.ts
 M src/mcp-server/tests/mcp.test.ts
 M src/mcp-server/tests/write-scenario.test.ts
AM tools/wp3-feedback-live.mjs
 M tools/wp5-live.mjs

E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-wp6
(clean)

E:/Codex-bulid/Alignment_Demo_optimizing/build/phase3-wp8
 M README.md
 M docs/DEVELOPMENT-REPORT-phase3.md
 M docs/MCP-PLAN.md
 M docs/USER-GUIDE.md

E:/Codex-bulid/Alignment_Demo_optimizing/build/v1.0-wp2
 M src/bridge/checkpoint.hpp
 M src/bridge/native.cpp

E:/Codex-bulid/Alignment_Demo_optimizing/build/v1.0-wp5
?? tools/bridge-installation.ps1

E:/Codex-bulid/Alignment_Demo_optimizing/build/wp1
?? probe/lua/Phase2Probe/

E:/Codex-bulid/Alignment_Demo_optimizing/build/wp2
(clean)

E:/Codex-bulid/Alignment_Demo_optimizing/build/wp3
(clean)

E:/Codex-bulid/Alignment_Demo_optimizing/build/wp4
(clean)

E:/Codex-bulid/Alignment_Demo_optimizing/build/wp5
(clean)

E:/Codex-bulid/Alignment_Demo_optimizing/build/wp6
(clean)

E:/Codex-bulid/Alignment_Demo_optimizing/build/wp7
(clean)

E:/Codex-bulid/Alignment_Demo_optimizing/build/wp7-apply
(clean)

E:/Codex-bulid/Alignment_Demo_optimizing/build/wp8
(clean)
~~~

## 本地分支、未合入提交及证据引用

~~~text
docs/reorg-1128 a480aa1
已合入 main
main 1c7f740
已合入 main
main:evidence/mcp/WP1/lua-coverage.tsv
main:evidence/mcp/WP1/section-reflection.txt
main:evidence/mcp/WP1/static/README.md
main:evidence/mcp/WP1/static/g1-cross-section/check_evidence.py
main:evidence/mcp/WP1/static/g1-cross-section/replay.txt
main:evidence/mcp/WP1/static/lua-reflection.tsv
main:evidence/mcp/WP1/static/traffic_reader_test.cpp
main:evidence/mcp/WP1/static/verify_static.py
main:evidence/mcp/WP4/live-return.jsonl
main:evidence/mcp/WP4/run-7l8J4Y/receipts.jsonl
main:evidence/mcp/WP4/run-9ppre9/receipts.jsonl
main:evidence/mcp/WP4/run-Lj5MAD/receipts.jsonl
main:evidence/mcp/WP4/run-brzCY2/receipts.jsonl
main:evidence/mcp/WP4/run-rq3bXc/receipts.jsonl
main:evidence/mcp/WP5/apply-candidate-installed.txt
main:evidence/mcp/WP5/apply-first-live.json
main:evidence/mcp/WP5/apply-hashes.txt
main:evidence/mcp/WP5/apply-scope-installed.txt
main:evidence/mcp/WP5/artifacts.txt
main:evidence/mcp/WP6/REPORT.md
main:evidence/mcp/WP6/map05-trials.json
main:evidence/mcp/WP6/showtip-reachability.md
main:evidence/mcp/WP6/trial-ramp.jsonl
main:evidence/mcp/WP7/camera-installed.txt
main:evidence/mcp/WP7/pawn-installed.txt
main:evidence/mcp/WP7/run-3RCSac/receipts.jsonl
main:evidence/mcp/WP7/run-3RCSac/tools.json
main:evidence/mcp/WP7/run-9n6S6W/receipts.jsonl
main:evidence/mcp/WP7/run-9n6S6W/tools.json
main:evidence/mcp/WP7/run-D0hTIm/receipts.jsonl
main:evidence/mcp/WP7/run-D0hTIm/tools.json
main:evidence/mcp/WP7/run-GJgwCG/tools.json
main:evidence/mcp/WP7/run-Jz7jLx/receipts.jsonl
main:evidence/mcp/WP7/run-Jz7jLx/tools.json
main:evidence/mcp/WP7/run-etBjFv/receipts.jsonl
main:evidence/mcp/WP7/run-etBjFv/tools.json
main:evidence/mcp/WP7/run-kfCrCN/receipts.jsonl
main:evidence/mcp/WP7/run-kfCrCN/tools.json
main:evidence/mcp/WP7/run-mtVfvm/tools.json
main:evidence/mcp/WP7/run-xXOZ6V/receipts.jsonl
main:evidence/mcp/WP7/run-xXOZ6V/tools.json
main:evidence/mcp/WP7/run-xpUMyU/tools.json
main:evidence/mcp/WP8/installed.txt
main:evidence/mcp/WP8/runtime-sha256.txt
main:evidence/mcp3/WP1/exercise-installed.txt
main:evidence/mcp3/WP1/installed.txt
main:evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/probe-hashes.json
main:evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/receipts.jsonl
main:evidence/mcp3/WP1/test-user-2ffdfeb8-b336-42f6-a23f-bc7a7f970f13/ui.jsonl
main:evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/phases.csv
main:evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/probe-hashes.json
main:evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/quality-changes.jsonl
main:evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/receipts.jsonl
main:evidence/mcp3/WP1/test-user-f5c142e8-026d-4d70-83f8-639bc3ad45df/ui.jsonl
main:evidence/mcp3/WP2/REPORT.md
main:evidence/mcp3/WP2/live/anchor-files.json
main:evidence/mcp3/WP2/live/anchor-installed.txt
main:evidence/mcp3/WP2/live/installed.txt
main:evidence/mcp3/WP2/live/loaded-files.json
main:evidence/mcp3/WP2/live/selection-files.json
main:evidence/mcp3/WP2/live/selection-installed.txt
main:evidence/mcp3/WP2/live/test-user-4a3c105c-6ba1-4202-be30-05ce8765c736/checks.jsonl
main:evidence/mcp3/WP2/live/test-user-4c444612-e467-4ee8-85af-6d2943559aa0/checks.jsonl
main:evidence/mcp3/WP2/live/test-user-7037f502-3140-4846-83db-ea60784b3024/checks.jsonl
main:evidence/mcp3/WP2/live/test-user-9306ee17-c732-4129-b50f-f4187082dc4b/checks.jsonl
main:evidence/mcp3/WP3/REPORT.md
main:evidence/mcp3/WP3/final-files.json
main:evidence/mcp3/WP3/final-installed.txt
main:evidence/mcp3/WP3/installed-files.json
main:evidence/mcp3/WP3/installed.txt
main:evidence/mcp3/WP3/integrated-files.json
main:evidence/mcp3/WP3/integrated-installed.txt
main:evidence/mcp3/WP3/integrated-snapshot.json
main:evidence/mcp3/WP3/test-user-26be192d-f771-49b5-83dd-cde38977cb41/snapshot.json
main:evidence/mcp3/WP3/test-user-45f194dd-0b33-4f34-9b9f-a35f00e82558/snapshot.json
main:evidence/mcp3/WP3/test-user-51ef5798-9855-42d1-a2f9-44e8798cf208/snapshot.json
main:evidence/mcp3/WP3/test-user-582645d8-3155-424e-88af-4e4748715a51/snapshot.json
main:evidence/mcp3/WP4/resumed-live/installed.txt
main:evidence/mcp3/WP5/test-user-8fecf2f6-808a-43c6-a27a-125845e34fc2/receipts.jsonl
main:evidence/mcp3/WP5/test-user-95035902-5c77-49ef-b7bf-0b99368532af/receipts.jsonl
main:evidence/mcp3/WP6/historical-sources.json
main:evidence/mcp3/WP6/map04-survey/candidate-installed.txt
main:evidence/mcp3/WP6/map04-survey/foreground-retry-installed.txt
main:evidence/mcp3/WP6/map04-survey/installed.txt
main:evidence/mcp3/WP6/map04-survey/retry-installed.txt
main:evidence/mcp3/WP6/test-user-121228dc-9d84-4899-8dd8-8e8048266b73/profile.json
main:evidence/mcp3/WP6/test-user-121228dc-9d84-4899-8dd8-8e8048266b73/short-exit/after.json
main:evidence/mcp3/WP6/test-user-121228dc-9d84-4899-8dd8-8e8048266b73/short-exit/delayed.json
main:evidence/mcp3/WP6/test-user-121228dc-9d84-4899-8dd8-8e8048266b73/short-exit/operation.json
main:evidence/mcp3/WP6/test-user-121228dc-9d84-4899-8dd8-8e8048266b73/short-exit/receipts.jsonl
main:evidence/mcp3/WP6/test-user-121228dc-9d84-4899-8dd8-8e8048266b73/short-exit/response.json
main:evidence/mcp3/WP6/test-user-7d66ca4c-95c2-4574-a073-93f3591f3358/profile.json
main:evidence/mcp3/WP6/test-user-7d66ca4c-95c2-4574-a073-93f3591f3358/short-entry/after.json
main:evidence/mcp3/WP6/test-user-7d66ca4c-95c2-4574-a073-93f3591f3358/short-entry/before.json
main:evidence/mcp3/WP6/test-user-7d66ca4c-95c2-4574-a073-93f3591f3358/short-entry/delayed.json
main:evidence/mcp3/WP6/test-user-7d66ca4c-95c2-4574-a073-93f3591f3358/short-entry/operation.json
main:evidence/mcp3/WP6/test-user-7d66ca4c-95c2-4574-a073-93f3591f3358/short-entry/receipts.jsonl
main:evidence/mcp3/WP6/test-user-7d66ca4c-95c2-4574-a073-93f3591f3358/short-entry/response.json
main:evidence/mcp3/WP6/test-user-9c56e62d-0c0d-40c6-93a3-551864e35072/closed-intersection/after.json
main:evidence/mcp3/WP6/test-user-9c56e62d-0c0d-40c6-93a3-551864e35072/closed-intersection/before.json
main:evidence/mcp3/WP6/test-user-9c56e62d-0c0d-40c6-93a3-551864e35072/closed-intersection/delayed.json
main:evidence/mcp3/WP6/test-user-9c56e62d-0c0d-40c6-93a3-551864e35072/closed-intersection/receipts.jsonl
main:evidence/mcp3/WP6/test-user-9c56e62d-0c0d-40c6-93a3-551864e35072/profile.json
main:evidence/mcp3/WP7/integrated-build/alias-fix-installed.txt
main:evidence/mcp3/WP7/integrated-build/fix-installed.txt
main:evidence/mcp3/WP7/integrated-build/installed.txt
main:evidence/mcp3/WP7/integrated-build/no-probe-installed.txt
main:evidence/mcp3/WP7/integrated-build/observer-fix-files.txt
main:evidence/mcp3/WP7/integrated-build/observer-fix-installed.txt
main:evidence/mcp3/WP7/test-user-03024b7f-6e84-410d-912f-733ce278c919/roads-65e2b798-e9c9-41b6-8c15-1ded7cc29008/receipts.jsonl
main:evidence/mcp3/WP7/test-user-20b245ca-8030-4015-a9ae-313fe2e857f5/roads-b769028f-eca7-4a3b-80a0-00e6af58e077/receipts.jsonl
main:evidence/mcp3/WP7/test-user-611cb08e-9876-44c5-b4b3-cf4a9681f80c/agent-audit.json
main:evidence/mcp3/WP7/test-user-611cb08e-9876-44c5-b4b3-cf4a9681f80c/agent-c0375832-d352-4813-ab81-e434140264c0/calls.jsonl
main:evidence/mcp3/WP7/test-user-611cb08e-9876-44c5-b4b3-cf4a9681f80c/agent-c0375832-d352-4813-ab81-e434140264c0/tools.json
main:evidence/mcp3/WP7/test-user-6f074903-82f0-4909-87d8-73f3b2e6e73c/agent-10ae679d-3dc0-4d49-b589-25f78b00b85f/calls.jsonl
main:evidence/mcp3/WP7/test-user-6f074903-82f0-4909-87d8-73f3b2e6e73c/agent-10ae679d-3dc0-4d49-b589-25f78b00b85f/tools.json
main:evidence/mcp3/WP7/test-user-6f074903-82f0-4909-87d8-73f3b2e6e73c/agent-audit.json
main:evidence/mcp3/WP7/test-user-eaf071d9-6902-4137-af58-af3cfa12e949/roads-3fbd406e-0f57-47d7-9dd5-504c955f4210/receipts.jsonl
main:evidence/mcp3/WP7/test-user-f7e93cc7-6135-49f3-bdab-514e95329f49/roads-041dbc97-5a6c-4597-90ba-a8c3e3de62d2/receipts.jsonl
main:evidence/mcp3/WP8/installed.txt
main:evidence/mcp3/WP8/release-build.json
main:evidence/phase1/final-installation-audit.txt
main:evidence/phase1/final-readback.txt
main:evidence/phase1/ramp-undo-acceptance.txt
main:evidence/phase1/split-rollback-level.stderr.txt
main:evidence/phase1/split-undo-regression.stderr.txt
main:evidence/phase1/write-scenario.txt
mcp/wp0 084a2c8
已合入 main
mcp/wp1 5aad23f
已合入 main
main:evidence/mcp/WP1/static/README.md
mcp/wp2 cf12cc8
已合入 main
main:evidence/mcp/WP2/mcp-report.md
main:evidence/mcp/WP4/REPORT.md
mcp/wp3 b1a4ffb
已合入 main
mcp/wp4 1b8810c
已合入 main
main:evidence/mcp/WP4/REPORT.md
mcp/wp5 44c63ea
已合入 main
mcp/wp6 ebd11df
已合入 main
mcp/wp7 b671e3e
已合入 main
mcp/wp7-apply 94d94d6
已合入 main
mcp/wp8 32f3c16
已合入 main
mcp3/g2 7c901a3
已合入 main
main:evidence/mcp3/WP3/REPORT.md
main:evidence/mcp3/WP4/REPORT.md
main:evidence/mcp3/WP5/REPORT.md
main:evidence/mcp3/WP6/historical-sources.json
main:evidence/mcp3/WP6/start.json
main:evidence/mcp3/WP7/build.json
mcp3/wp1 96cdac1
已合入 main
mcp3/wp2 1b175bd
已合入 main
main:evidence/mcp3/WP2/REPORT.md
mcp3/wp3 f2be2c9
已合入 main
main:evidence/mcp3/WP3/REPORT.md
main:evidence/mcp3/WP6/REPORT.md
main:evidence/mcp3/WP6/final-wp3-offline.txt
mcp3/wp4 3a74027
已合入 main
main:evidence/mcp3/WP4/resumed-live/before.json
mcp3/wp5 102a644
已合入 main
main:evidence/mcp3/WP5/REPORT.md
mcp3/wp6 3b8cd92
已合入 main
main:evidence/mcp3/WP6/REPORT.md
main:evidence/mcp3/WP6/start.json
mcp3/wp7 7a73b73
已合入 main
mcp3/wp7-checkpoints 5d2fc89
已合入 main
mcp3/wp8 82d4d1f
已合入 main
v1.0/plan 1c7f740
已合入 main
v1.0/wp0 1c7f740
已合入 main
v1.0/wp2 1c7f740
已合入 main
v1.0/wp5 1c7f740
已合入 main
~~~

`build/phase3-map04-candidate` 为历史本地产物。其取证归档见 [第三阶段 MapLevel04 证据](../../mcp3/WP6/map04-survey/)。`build/test-user-*` 目录保留。
