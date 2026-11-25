# 通用工作流

1. **澄清**：确认目标、范围外、约束、产物和验收口径。
2. **设计**：形成与现状一致的方案，标明决策、依赖、风险和测试接缝。
3. **拆分**：按可独立验证的纵向单元分工，明确输入、文件边界和依赖。
4. **研究与定义**：需要调研时 AM 拆 8 渠道给 AE 并行取证、复核分档并写含 Proposal 的报告。DIR 拟制 PRD，**用户显式批准该版本**后，PDE 才用 `to-spec` 起草 SPEC；DIR 批准 SPEC 后交 DM。
5. **测试设计与执行**：TM 只建 `cross-tickets`（单 SPEC）或 `cross-spec`（PRD + 至少两个 SPEC）计划，含接缝与用例表。DIR 给 DM/TM 同一 integration handoff 路径；DM merge 后原子写完整 SHA 和 READY，TM 只读校验。TM 为每个 TE 建独立集成 worktree，TE 校验路径与 SHA、在主树写证据；TM 汇总后逐个销毁 worktree。TM 不判 PASS，缺口经 DIR 交 DM 签收。
6. **实施**：DM 建开发 worktree，**`--base` 必填**（同轮各票共用本轮集成分支或 DIR 指定起点，契约 `dev_worktree`），DE 最小充分改动、跑相关测试并保留真实结果和 commit。
7. **评审**：未参与实现者读本地基线，跑 `review-gate.sh`（默认 strict：应执行却 SKIP 是证据缺口），再按 ticket 审核 commit/diff；INCONCLUSIVE 不得 PASS，不得用 `--no-strict` 凑通过。`tests/e2e/` 通用自动化代码与产品代码同标准评审。
8. **整合**：仅 DM 按授权执行 merge、push（**只推 GitLab 远程**，契约 `push_policy`）、回滚、发布；失败不得标 DONE。测试代码写权归 TM，提交仍归 DM。
9. **收口**：向派发者交付产物、证据、摘要和未决项。

## 产物最小字段

- PRD：用户需求、调研引用、问题、场景、方案、用户故事、`{seq}.ac{NN}`、范围外、开放问题、**用户批准版本与时间**。
- SPEC：用户批准的 PRD 与调研引用、Proposal 取舍、目标、方案、实现决策、可测判据、测试接缝、范围外、依赖。
- 工单：目标、输入、判据、文件边界、依赖、状态、验证、`review_commit`、`merge_commit`、`push_remote`；硬件另记设备与退出证据。
- 调研：问题、结论、来源或复现命令、证据分级、限制、对比、Proposal。
- integration handoff：`seq`、`spec_version`、`status: READY`、完整 `merge_commit`；DM 单写、TM 只读。
- 测试计划：上游号与版本、tier、追溯矩阵、接缝、用例表、方法、覆盖边界、scope-out、`[OBS]`/`[INF]`/`[UNK]`。
- 测试报告：实跑 SHA、命令与退出码、计数、覆盖矩阵、复现命令与日志、隔离清单、DM 签收；不写 PASS/FAIL 裁决。

字段可按项目模板调整；格式完整不能替代内容可验证。

## 循环（第 15 步）

工作流是**闭环**：收口不是终点。

- 有未覆盖项/缺口：经 DIR 交 DM 开票修复（回到拆票 → 实施 → 评审）。
- 有新需求：回到第 1 步澄清（DIR）。
- 发布后再进入下一轮；每轮沿用同一 integration handoff 与测试 tier 口径（契约 `flow_loop`）。
