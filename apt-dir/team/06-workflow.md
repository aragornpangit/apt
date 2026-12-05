# 通用工作流

主链：**用户 ↔ DIR（需求）→ AM 调研 → DIR 固化需求 → DM 拆单与交付**。

## 默认路径（Standard，5 步）

默认只启用 `DIR / DM / DE`（`reviewer` 按需独立评审）。小改动不走 PRD/调研/issue/board：

1. **澄清**：DIR 确认目标、范围外与验收口径；小改动可只写需求摘要。
2. **SPEC**：需要时 PDE 起草、DIR 批准；单票小改可直接开票。
3. **拆票 + worktree**：DM `to-tickets` 到 `docs/dev/tickets/`，每票 `worktree.sh add --base`。
4. **实施**：DE `tdd` → `commit`（一票一子代理）。
5. **验收**：DM 派 reviewer 跑 `review-gate` + 票面判据；通过后 merge/push。

以下 9 步是**完整模式**（AM 调研 / PRD / issue / handoff / board 全开），按需展开，不是默认前置。

## 完整模式

1. **澄清与编码**：不管需求来自用户提交还是问题发现，DIR 先给 `prd{seq}`（唯一标识），再与用户确认目标、范围外、约束、产物和验收口径。
2. **调研**：需要取证时 DIR 派 AM；AM 针对该 `prd{seq}`，按契约 `research_channels` 的 12 个渠道拆给 AE 并行取证、复核分档，写含 Proposal 的调研报告 `{seq}.ana{NN}-…-V{N}.md` 到 `docs/analyst/`（本线唯一报告写者），只报 DIR。
3. **需求固化**：DIR 拟制 PRD（`prd{seq}-{slug}-{YYMMDD}T{HHMM}-V{N}.md`，判据 `{seq}.ac{NN}`），**用户显式批准该版本**后，PDE 用 `to-spec` 起草 SPEC（`{seq}.spc-{slug}-{YYMMDD}T{HHMM}-V{N}.md`）；DIR 批准 SPEC 后连同集成分支起点交 DM。
4. **拆单**：DM 用 `to-tickets` 把 SPEC 拆成票（`docs/dev/tickets/`）。**默认只拆本地票**；SPEC 或 DIR 要求外部跟踪时才用 `gitlab-issue.sh create` 发 GitLab issue（五段必填：问题描述、用户故事、解决方案、ADR、验收判据）。
5. **实施**：DM 为每票建开发 worktree，**`--base` 必填**（同轮各票共用本轮集成分支或 DIR 指定起点，契约 `dev_worktree`）。DE **一票一子代理**：`tdd`（三律已内联）→ `commit` → 回执并结束；`implement` / `code-review` 可选加速，不作前置。不自建 worktree、不碰 GitLab。
6. **评审**：DM 派未参与该票实现的 reviewer，跑 `review-gate.sh`（默认 strict：应执行却 SKIP 是证据缺口），按 ticket 判据逐项验收；INCONCLUSIVE 不得 PASS，不得用 `--no-strict` 凑通过。通过即把该票标 `REVIEW`（有 issue 时同步 `review`）。
7. **终审 → 合流**：先由 DM 派一次**未参与该 PRD 任一票实现**的 reviewer 做 PRD 级终审（`2026-12-04` 用户裁定：写成流程一步，不设机检）——输入是全量 diff（`main...<集成分支>`）加 SPEC，只查三件：架构与 SPEC 一致、跨票重复实现、`{seq}.ac{NN}` 判据覆盖；终审不改代码，发现问题退回责任票。然后全部票通过后 DM 一次 merge、一次 push（**只推 GitLab 远程**，契约 `push_policy`）。**merge 后、push 前必须在集成分支上重跑 `review-gate.sh --root <集成 worktree>`（默认 strict）；SPEC 写了 `smoke:` 的一并执行该命令与期望退出码；任一段 FAIL 就不得 push**（不自动 revert：revert 是四权之一，由 DM 按授权处置）。推送后票标 `DONE`（有 issue 时刷终态 `done`），记录 `review_commit` / `merge_commit` / `push_remote`，原子写 integration handoff（`status: READY` + 完整 SHA）。失败不得标 `DONE`。回滚与发布同样只由 DM 按授权执行。
8. **收尾按需要**：合流证据落盘即可进入下一轮。只有换手或上下文接近上限时才做 `handoff` + `/compact`（先落盘后压缩）。
9. **收口**：向派发者交付产物、证据、摘要和未决项。

## 验收处置表（PRD 级终审前）

全部票 `REVIEW` 后、PRD 级终审前，DM 汇总一张 **验收处置表** `docs/handoff/{seq}-disposition-{YYMMDD}T{HHMM}-V{N}.tsv`，DIR 逐条裁决（用户可代签），reviewer 核对证据：

- 每条判据（含子项）一行，状态只允许 `PASS / FAIL / OUT-OF-SCOPE / ACCEPTED-RISK / DEFERRED / MUST-NOW`；
- **只有 `FAIL` / `MUST-NOW` 阻断签收**；`DEFERRED` 必须带 `owner + due + risk`，并进入发布风险清单；
- `OUT-OF-SCOPE` 必须有用户裁定与理由，**不得改写为 PASS**；`ACCEPTED-RISK` 必须写风险句；
- `PASS` 必须有可复核 evidence（路径/命令/退出码/SHA），无证据不判 PASS；
- 表是签收的唯一清单：不得为签收删除非阻断行，也不得用「有 PASS 面」冒充整条 PASS。

机器校验：`bash apt-dir/checks/32-a13-disposition.sh`（状态白名单、每档必填项、criterion 唯一）。

## 产物最小字段

- PRD：用户需求、调研引用、问题、场景、方案、用户故事、`{seq}.ac{NN}`、范围外、开放问题、**用户批准版本与时间**。
- SPEC：用户批准的 PRD 与调研引用、Proposal 取舍、目标、方案、实现决策、可测判据、测试接缝、`smoke`（选填：一条可执行集成命令 + 期望退出码，DM 合流后执行；不写则记 `smoke: none` 并说明理由，由 reviewer 显式接受）、范围外、依赖。
- 工单：目标、输入、判据、文件边界、依赖、状态、验证、`gitlab_issue`、`review_commit`、`merge_commit`、`push_remote`；硬件另记设备与退出证据。
- 调研：问题、结论、来源或复现命令、证据分级、限制、对比、Proposal。
- integration handoff：`seq`、`spec_version`、`status: READY`、完整 `merge_commit`；DM 单写。
- 验收处置表：`criterion`、`status`、`evidence`、`owner`、`due`、`risk`、`note`；DM 汇总、DIR 裁决；只有 `FAIL`/`MUST-NOW` 阻断签收。

字段可按项目模板调整；格式完整不能替代内容可验证。

## 循环（第 10 步）

工作流是**闭环**：收口不是终点。

- 有未覆盖项/缺口：经 DIR 交 DM 开票修复（回到拆单 → 实施 → 评审）。
- 有新需求：回到第 1 步澄清（DIR）。
- 发布后再进入下一轮；每轮沿用同一 integration handoff 与 issue 状态口径（契约 `flow_loop`）。
