# 通用工作流

主链：**用户 ↔ DIR（需求）→ AM 调研 → DIR 固化需求 → DM 拆单与交付**。

1. **澄清**：DIR 与用户确认目标、范围外、约束、产物和验收口径。
2. **调研**：需要取证时 DIR 派 AM；AM 拆 8 渠道给 AE 并行取证、复核分档，写含 Proposal 的调研报告（唯一报告写者），只报 DIR。
3. **需求固化**：DIR 拟制 PRD，**用户显式批准该版本**后，PDE 用 `to-spec` 起草 SPEC；DIR 批准 SPEC 后连同集成分支起点交 DM。
4. **拆单**：DM 用 `to-tickets` 把 SPEC 拆成票（`docs/dev/tickets/`），再用 `gitlab-issue.sh create` 把每票发成 GitLab issue。issue 描述必含问题描述、用户故事、解决方案、ADR、验收判据五段；issue 号回写票面。
5. **实施**：DM 为每票建开发 worktree，**`--base` 必填**（同轮各票共用本轮集成分支或 DIR 指定起点，契约 `dev_worktree`）。DE **一票一子代理**：`tdd` → `implement` → `code-review` → `commit` → 回执并结束；不自建 worktree、不碰 GitLab。
6. **评审**：DM 派未参与该票实现的 reviewer，读本地基线跑 `review-gate.sh`（默认 strict：应执行却 SKIP 是证据缺口），按 ticket 判据逐项验收；INCONCLUSIVE 不得 PASS，不得用 `--no-strict` 凑通过。通过即把该票 issue 置 `review`。
7. **合流**：全部票评审通过后 DM 一次 merge、一次 push（**只推 GitLab 远程**，契约 `push_policy`）；推送后刷 issue 终态 `done`，票标 `DONE`，记录 `review_commit` / `merge_commit` / `push_remote`，原子写 integration handoff（`status: READY` + 完整 SHA）。失败不得标 `DONE`。回滚与发布同样只由 DM 按授权执行。
8. **SPEC 收尾**：本轮全部票收口后 DM 先 `handoff` 落会话交接文档，再执行一次 harness 原生 `/compact`；顺序不可颠倒（先落盘，后压缩）。
9. **收口**：向派发者交付产物、证据、摘要和未决项。

## 测试线（不在工作流主链）

TM/TE 不属于上述流程。只有用户**单独点名** TM 时才启动测试线：TM 建 `cross-tickets`（单 SPEC）或 `cross-spec`（PRD + 至少两个 SPEC）计划，为每个 TE 建独立集成 worktree，TE 在主树写证据，TM 汇总后销毁 worktree。TM 只产证据、不判 PASS；缺口由 DM 签收。这是针对特殊情况的旁路测试，不是每轮必经步骤。

## 产物最小字段

- PRD：用户需求、调研引用、问题、场景、方案、用户故事、`{seq}.ac{NN}`、范围外、开放问题、**用户批准版本与时间**。
- SPEC：用户批准的 PRD 与调研引用、Proposal 取舍、目标、方案、实现决策、可测判据、测试接缝、范围外、依赖。
- 工单：目标、输入、判据、文件边界、依赖、状态、验证、`gitlab_issue`、`review_commit`、`merge_commit`、`push_remote`；硬件另记设备与退出证据。
- 调研：问题、结论、来源或复现命令、证据分级、限制、对比、Proposal。
- integration handoff：`seq`、`spec_version`、`status: READY`、完整 `merge_commit`；DM 单写。
- 测试计划 / 报告（仅旁路测试线）：tier、追溯矩阵、接缝、用例表、实跑 SHA、命令与退出码、覆盖矩阵、复现命令、隔离清单；不写 PASS/FAIL 裁决。

字段可按项目模板调整；格式完整不能替代内容可验证。

## 循环（第 10 步）

工作流是**闭环**：收口不是终点。

- 有未覆盖项/缺口：经 DIR 交 DM 开票修复（回到拆单 → 实施 → 评审）。
- 有新需求：回到第 1 步澄清（DIR）。
- 发布后再进入下一轮；每轮沿用同一 integration handoff 与 issue 状态口径（契约 `flow_loop`）。
