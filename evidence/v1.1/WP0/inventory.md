# v1.1 WP0 工作树与分支盘点

盘点基线为 `main` 01658e2。工作树来自 `git worktree list --porcelain`，分支来自 `git for-each-ref refs/heads`。已合入以 Git 祖先关系为准，工作区状态来自各目录的 `git -C <路径> status --porcelain`，包括已跟踪和未跟踪改动。盘点仅列候选，所有条目保留。

引用按盘点时检出的 `docs/` 与 `evidence/` 已跟踪文本查找，统一正反斜杠与大小写。工作树查目录路径，分支查完整分支名。表中列出匹配文件数与一处示例。旧盘点中的路径和名称同样计为文字引用。单独的提交号、标签和工作包编号不视作路径或分支名引用。

候选条件为已合入、无未提交改动、无上述引用，并且当前工作包和根工作树均保留。有检出工作树的分支还须满足对应工作树的候选条件。忽略的本地产物未纳入 Git 状态，后续如需删除，须单独核对并获授权。

## 工作树

根工作树为 `E:/Codex-bulid/Alignment_Demo_optimizing`。其余路径相对该目录。

| 工作树 | 检出分支 | HEAD | 已合入 | 未提交改动 | 文字或链接引用 | 删除候选 |
|---|---|---|---|---|---|---|
| `.` | `main` | `01658e2` | 是 | 有 | 有（44 处文件，见 [docs/PROTOCOL.md 第 110 行](../../../docs/PROTOCOL.md)） | 否 |
| `build/phase3-checkpoints` | `mcp3/wp7-checkpoints` | `5d2fc89` | 是 | 有 | 有（1 处文件，见 [evidence/v1.0/WP0/inventory.md 第 12 行](../../../evidence/v1.0/WP0/inventory.md)） | 否 |
| `build/phase3-integration` | `v1.0/plan` | `1c7f740` | 是 | 无 | 有（1 处文件，见 [evidence/v1.0/WP0/inventory.md 第 16 行](../../../evidence/v1.0/WP0/inventory.md)） | 否 |
| `build/phase3-wp2` | `mcp3/wp2` | `1b175bd` | 是 | 无 | 有（15 处文件，见 [evidence/mcp3/WP2/bridge-tests.txt 第 1 行](../../../evidence/mcp3/WP2/bridge-tests.txt)） | 否 |
| `build/phase3-wp3` | `mcp3/wp3` | `f2be2c9` | 是 | 无 | 有（8 处文件，见 [evidence/mcp3/WP3/bridge-tests.txt 第 1 行](../../../evidence/mcp3/WP3/bridge-tests.txt)） | 否 |
| `build/phase3-wp4` | `mcp3/wp4` | `3a74027` | 是 | 有 | 有（9 处文件，见 [evidence/mcp3/WP4/bridge-integrated.txt 第 1 行](../../../evidence/mcp3/WP4/bridge-integrated.txt)） | 否 |
| `build/phase3-wp5` | `mcp3/wp5` | `102a644` | 是 | 有 | 有（5 处文件，见 [evidence/mcp3/WP5/bridge-tests.txt 第 1 行](../../../evidence/mcp3/WP5/bridge-tests.txt)） | 否 |
| `build/phase3-wp6` | `mcp3/wp6` | `3b8cd92` | 是 | 无 | 有（3 处文件，见 [evidence/mcp3/WP6/integrated-build.txt 第 9 行](../../../evidence/mcp3/WP6/integrated-build.txt)） | 否 |
| `build/phase3-wp8` | `mcp3/wp8` | `82d4d1f` | 是 | 有 | 有（1 处文件，见 [evidence/v1.0/WP0/inventory.md 第 40 行](../../../evidence/v1.0/WP0/inventory.md)） | 否 |
| `build/v1.0-rc1` | 分离 HEAD | `d79df10` | 是 | 无 | 无 | 是 |
| `build/v1.0-rc2` | 分离 HEAD | `84d20f1` | 是 | 无 | 无 | 是 |
| `build/v1.0-rc3` | 分离 HEAD | `2b28b15` | 是 | 无 | 有（16 处文件，见 [evidence/v1.0/G2/rc3/offline-build.txt 第 9 行](../../../evidence/v1.0/G2/rc3/offline-build.txt)） | 否 |
| `build/v1.0-rc4` | 分离 HEAD | `1824594` | 是 | 无 | 有（35 处文件，见 [docs/v1.0/RELEASE-REPORT.md 第 45 行](../../../docs/v1.0/RELEASE-REPORT.md)） | 否 |
| `build/v1.0-turbine-connect` | `v1.0/turbine-native-connect` | `6b932b0` | 是 | 无 | 无 | 是 |
| `build/v1.0-turbine-destination-contract` | `v1.0/turbine-destination-contract` | `234051c` | 是 | 无 | 无 | 是 |
| `build/v1.0-viewport-fix` | `v1.0/turbine-viewport-fix` | `22c04de` | 是 | 无 | 无 | 是 |
| `build/v1.0-wp2` | `v1.0/wp2` | `021a68c` | 是 | 无 | 有（1 处文件，见 [evidence/v1.0/WP0/inventory.md 第 44 行](../../../evidence/v1.0/WP0/inventory.md)） | 否 |
| `build/v1.0-wp3` | `v1.0/wp3` | `d65c0c1` | 是 | 无 | 有（2 处文件，见 [evidence/v1.0/WP3/offline-bridge-tests.txt 第 1 行](../../../evidence/v1.0/WP3/offline-bridge-tests.txt)） | 否 |
| `build/v1.0-wp4` | `v1.0/wp4` | `85ed4aa` | 是 | 无 | 有（1 处文件，见 [evidence/v1.0/WP4/offline-tests.txt 第 8 行](../../../evidence/v1.0/WP4/offline-tests.txt)） | 否 |
| `build/v1.0-wp5` | `v1.0/wp5` | `93b9c23` | 是 | 无 | 有（3 处文件，见 [evidence/v1.0/WP5/offline-release-build.txt 第 9 行](../../../evidence/v1.0/WP5/offline-release-build.txt)） | 否 |
| `build/v1.1-wp0` | `v1.1/wp0` | `01658e2` | 是 | 有 | 无 | 否 |
| `build/v1.1-wp5` | `v1.1/wp5` | `01658e2` | 是 | 有 | 无 | 否 |
| `build/wp1` | `mcp/wp1` | `5aad23f` | 是 | 有 | 有（1 处文件，见 [evidence/v1.0/WP0/inventory.md 第 52 行](../../../evidence/v1.0/WP0/inventory.md)） | 否 |
| `build/wp2` | `mcp/wp2` | `cf12cc8` | 是 | 无 | 有（2 处文件，见 [evidence/mcp/WP2/mcp-tests.txt 第 6 行](../../../evidence/mcp/WP2/mcp-tests.txt)） | 否 |
| `build/wp3` | `mcp/wp3` | `b1a4ffb` | 是 | 无 | 有（3 处文件，见 [evidence/mcp/WP3/ctest.txt 第 1 行](../../../evidence/mcp/WP3/ctest.txt)） | 否 |
| `build/wp4` | `mcp/wp4` | `1b8810c` | 是 | 无 | 有（7 处文件，见 [evidence/mcp/WP4/bridge-tests.txt 第 1 行](../../../evidence/mcp/WP4/bridge-tests.txt)） | 否 |
| `build/wp5` | `mcp/wp5` | `44c63ea` | 是 | 无 | 有（7 处文件，见 [evidence/mcp/WP5/apply-candidate-ctest.txt 第 1 行](../../../evidence/mcp/WP5/apply-candidate-ctest.txt)） | 否 |
| `build/wp6` | `mcp/wp6` | `ebd11df` | 是 | 无 | 有（2 处文件，见 [evidence/mcp/WP6/bridge-tests.txt 第 10 行](../../../evidence/mcp/WP6/bridge-tests.txt)） | 否 |
| `build/wp7` | `mcp/wp7` | `b671e3e` | 是 | 无 | 有（2 处文件，见 [evidence/mcp/WP7/scenario-tests.txt 第 6 行](../../../evidence/mcp/WP7/scenario-tests.txt)） | 否 |
| `build/wp7-apply` | `mcp/wp7-apply` | `94d94d6` | 是 | 无 | 有（1 处文件，见 [evidence/v1.0/WP0/inventory.md 第 80 行](../../../evidence/v1.0/WP0/inventory.md)） | 否 |
| `build/wp8` | `mcp/wp8` | `32f3c16` | 是 | 无 | 有（1 处文件，见 [evidence/v1.0/WP0/inventory.md 第 84 行](../../../evidence/v1.0/WP0/inventory.md)） | 否 |

## 本地分支

| 分支 | HEAD | 已合入 | 未提交改动 | 文字或链接引用 | 删除候选 |
|---|---|---|---|---|---|
| `docs/reorg-1128` | `a480aa1` | 是 | 未检出 | 有（1 处文件，见 [evidence/v1.0/WP0/inventory.md 第 240 行](../../../evidence/v1.0/WP0/inventory.md)） | 否 |
| `main` | `01658e2` | 是 | 有 | 有（28 处文件，见 [docs/phase2/ACCEPTANCE-REVIEW-1128.md 第 3 行](../../../docs/phase2/ACCEPTANCE-REVIEW-1128.md)） | 否 |
| `mcp/wp0` | `084a2c8` | 是 | 未检出 | 有（4 处文件，见 [docs/phase2/DEVELOPMENT-REPORT.md 第 60 行](../../../docs/phase2/DEVELOPMENT-REPORT.md)） | 否 |
| `mcp/wp1` | `5aad23f` | 是 | 有 | 有（10 处文件，见 [docs/phase2/DEVELOPMENT-REPORT.md 第 11 行](../../../docs/phase2/DEVELOPMENT-REPORT.md)） | 否 |
| `mcp/wp2` | `cf12cc8` | 是 | 无 | 有（5 处文件，见 [docs/phase2/DEVELOPMENT-REPORT.md 第 9 行](../../../docs/phase2/DEVELOPMENT-REPORT.md)） | 否 |
| `mcp/wp3` | `b1a4ffb` | 是 | 无 | 有（5 处文件，见 [docs/phase2/DEVELOPMENT-REPORT.md 第 10 行](../../../docs/phase2/DEVELOPMENT-REPORT.md)） | 否 |
| `mcp/wp4` | `1b8810c` | 是 | 无 | 有（9 处文件，见 [docs/phase2/ACCEPTANCE-REVIEW-1128.md 第 22 行](../../../docs/phase2/ACCEPTANCE-REVIEW-1128.md)） | 否 |
| `mcp/wp5` | `44c63ea` | 是 | 无 | 有（8 处文件，见 [docs/phase2/DEVELOPMENT-REPORT.md 第 11 行](../../../docs/phase2/DEVELOPMENT-REPORT.md)） | 否 |
| `mcp/wp6` | `ebd11df` | 是 | 无 | 有（12 处文件，见 [docs/phase2/DEVELOPMENT-REPORT.md 第 27 行](../../../docs/phase2/DEVELOPMENT-REPORT.md)） | 否 |
| `mcp/wp7` | `b671e3e` | 是 | 无 | 有（6 处文件，见 [docs/phase2/ACCEPTANCE-REVIEW-1128.md 第 17 行](../../../docs/phase2/ACCEPTANCE-REVIEW-1128.md)） | 否 |
| `mcp/wp7-apply` | `94d94d6` | 是 | 无 | 有（1 处文件，见 [evidence/v1.0/WP0/inventory.md 第 82 行](../../../evidence/v1.0/WP0/inventory.md)） | 否 |
| `mcp/wp8` | `32f3c16` | 是 | 无 | 有（5 处文件，见 [docs/phase2/ACCEPTANCE-REVIEW-1128.md 第 16 行](../../../docs/phase2/ACCEPTANCE-REVIEW-1128.md)） | 否 |
| `mcp3/g2` | `7c901a3` | 是 | 未检出 | 有（2 处文件，见 [docs/phase3/MCP-PLAN-v2.0.md 第 316 行](../../../docs/phase3/MCP-PLAN-v2.0.md)） | 否 |
| `mcp3/wp1` | `96cdac1` | 是 | 未检出 | 有（6 处文件，见 [docs/phase3/DEVELOPMENT-REPORT.md 第 3 行](../../../docs/phase3/DEVELOPMENT-REPORT.md)） | 否 |
| `mcp3/wp2` | `1b175bd` | 是 | 无 | 有（9 处文件，见 [docs/phase3/ACCEPTANCE-REVIEW-1128.md 第 17 行](../../../docs/phase3/ACCEPTANCE-REVIEW-1128.md)） | 否 |
| `mcp3/wp3` | `f2be2c9` | 是 | 无 | 有（7 处文件，见 [docs/phase3/ACCEPTANCE-REVIEW-1128.md 第 18 行](../../../docs/phase3/ACCEPTANCE-REVIEW-1128.md)） | 否 |
| `mcp3/wp4` | `3a74027` | 是 | 有 | 有（8 处文件，见 [docs/phase3/ACCEPTANCE-REVIEW-1128.md 第 19 行](../../../docs/phase3/ACCEPTANCE-REVIEW-1128.md)） | 否 |
| `mcp3/wp5` | `102a644` | 是 | 有 | 有（7 处文件，见 [docs/phase3/ACCEPTANCE-REVIEW-1128.md 第 20 行](../../../docs/phase3/ACCEPTANCE-REVIEW-1128.md)） | 否 |
| `mcp3/wp6` | `3b8cd92` | 是 | 无 | 有（7 处文件，见 [docs/phase3/ACCEPTANCE-REVIEW-1128.md 第 21 行](../../../docs/phase3/ACCEPTANCE-REVIEW-1128.md)） | 否 |
| `mcp3/wp7` | `7a73b73` | 是 | 未检出 | 有（5 处文件，见 [docs/phase3/ACCEPTANCE-REVIEW-1128.md 第 3 行](../../../docs/phase3/ACCEPTANCE-REVIEW-1128.md)） | 否 |
| `mcp3/wp7-checkpoints` | `5d2fc89` | 是 | 有 | 有（1 处文件，见 [evidence/v1.0/WP0/inventory.md 第 14 行](../../../evidence/v1.0/WP0/inventory.md)） | 否 |
| `mcp3/wp8` | `82d4d1f` | 是 | 有 | 有（5 处文件，见 [docs/phase3/ACCEPTANCE-REVIEW-1128.md 第 16 行](../../../docs/phase3/ACCEPTANCE-REVIEW-1128.md)） | 否 |
| `v1.0/plan` | `1c7f740` | 是 | 无 | 有（1 处文件，见 [evidence/v1.0/WP0/inventory.md 第 18 行](../../../evidence/v1.0/WP0/inventory.md)） | 否 |
| `v1.0/turbine-destination-contract` | `234051c` | 是 | 无 | 有（1 处文件，见 [docs/v1.0/ACCEPTANCE-REVIEW.md 第 21 行](../../../docs/v1.0/ACCEPTANCE-REVIEW.md)） | 否 |
| `v1.0/turbine-native-connect` | `6b932b0` | 是 | 无 | 有（1 处文件，见 [docs/v1.0/ACCEPTANCE-REVIEW.md 第 21 行](../../../docs/v1.0/ACCEPTANCE-REVIEW.md)） | 否 |
| `v1.0/turbine-test` | `0a7173b` | 是 | 未检出 | 有（4 处文件，见 [docs/v1.0/ACCEPTANCE-REVIEW.md 第 21 行](../../../docs/v1.0/ACCEPTANCE-REVIEW.md)） | 否 |
| `v1.0/turbine-viewport-fix` | `22c04de` | 是 | 无 | 无 | 是 |
| `v1.0/wp0` | `0a1cbc5` | 是 | 未检出 | 有（4 处文件，见 [docs/v1.0/MCP-PLAN.md 第 73 行](../../../docs/v1.0/MCP-PLAN.md)） | 否 |
| `v1.0/wp1` | `32be550` | 是 | 未检出 | 有（1 处文件，见 [docs/v1.0/MCP-PLAN.md 第 74 行](../../../docs/v1.0/MCP-PLAN.md)） | 否 |
| `v1.0/wp2` | `021a68c` | 是 | 无 | 有（3 处文件，见 [docs/v1.0/MCP-PLAN.md 第 76 行](../../../docs/v1.0/MCP-PLAN.md)） | 否 |
| `v1.0/wp3` | `d65c0c1` | 是 | 无 | 有（4 处文件，见 [docs/PROTOCOL.md 第 60 行](../../../docs/PROTOCOL.md)） | 否 |
| `v1.0/wp4` | `85ed4aa` | 是 | 无 | 有（2 处文件，见 [docs/v1.0/MCP-PLAN.md 第 78 行](../../../docs/v1.0/MCP-PLAN.md)） | 否 |
| `v1.0/wp5` | `93b9c23` | 是 | 无 | 有（4 处文件，见 [docs/v1.0/MCP-PLAN.md 第 79 行](../../../docs/v1.0/MCP-PLAN.md)） | 否 |
| `v1.0/wp6` | `2d82db9` | 是 | 未检出 | 有（2 处文件，见 [docs/v1.0/MCP-PLAN.md 第 81 行](../../../docs/v1.0/MCP-PLAN.md)） | 否 |
| `v1.0/wp7` | `03d1b6e` | 是 | 未检出 | 有（1 处文件，见 [docs/v1.0/MCP-PLAN.md 第 262 行](../../../docs/v1.0/MCP-PLAN.md)） | 否 |
| `v1.1/wp0` | `01658e2` | 是 | 有 | 有（1 处文件，见 [docs/v1.1/MCP-PLAN.md 第 75 行](../../../docs/v1.1/MCP-PLAN.md)） | 否 |
| `v1.1/wp5` | `01658e2` | 是 | 有 | 有（1 处文件，见 [docs/v1.1/MCP-PLAN.md 第 81 行](../../../docs/v1.1/MCP-PLAN.md)） | 否 |

## 汇总

- 工作树 31 个，本地分支 37 个，当前 HEAD 均是基线的祖先或与基线相同。
- 工作树删除候选 5 个，为 `build/v1.0-rc1`、`build/v1.0-rc2`、`build/v1.0-turbine-connect`、`build/v1.0-turbine-destination-contract`、`build/v1.0-viewport-fix`。
- 本地分支删除候选 1 个，为 `v1.0/turbine-viewport-fix`。
- 有文字或链接引用并保留的工作树 24 个。RC4 另在发布报告中被具体引用到 `build/v1.0-rc4/build/release/1.0.0/manifest.json`。[v1.0 发布报告](../../../docs/v1.0/RELEASE-REPORT.md)
