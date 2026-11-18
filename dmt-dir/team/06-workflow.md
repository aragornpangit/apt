# 通用工作流

1. **澄清**：确认目标、范围外、约束、产物和验收口径。
2. **设计**：形成与现状一致的方案，标明关键决策、依赖、风险和测试接缝。
3. **拆分**：按可独立验证的纵向单元分工，明确输入、文件边界和依赖关系。
4. **研究与定义**：存在选型、复用、竞品或架构不确定性时，AM 据 DIR 的需求摘要建检索矩阵，按渠道逐个扫描（GitHub / Stack Overflow / Reddit / Medium / Hacker News / X（Twitter）/ Facebook / Google，各自留检索式与命中记录），把命中分为「现成可用 / 接近可借鉴 / 仅思路」三档，派多个 AE 取证并汇总 `docs/analyst/` 报告（含 Proposal）；DIR 据用户需求和报告写 PRD，PDE 据已批准 PRD 用 `to-spec` 写 SPEC，DIR 审核批准后才交开发线。
5. **测试设计与执行**（按需）：SPEC 批准后、拆票前，TM 据 SPEC 判据与 PRD 验收项 `{seq}.ac{NN}` 建追溯矩阵，写计划 `docs/test/plan/` 与用例 `docs/test/case/`，用例代码落 `tests/e2e/`；开发线 `DONE` 后，TM 在 DM 给出的集成 ref 上按域派多个 TE 并行执行（只进集成 worktree），收口退出码、日志与复现命令到 `docs/test/report/`。TM 只产证据，不判 PASS；未覆盖与失败项由 DIR 逐项签收（接受风险 / 开票修复）。
6. **实施**：DM 先创建隔离 worktree，DE 在分配工作区做最小充分改动，运行相关测试并保留真实结果和 commit。
7. **评审**：由未参与实现者先取本地规范基线（`dmt-reviewer/references/`，不联网检索），再跑 `dmt-dir/scripts/review-gate.sh`（类型检查 → lint → 测试），最后按 ticket 判据审核指定 commit 和 diff；静态门任一段 FAIL 或判据不满足即 FAIL 退回派发者，由派发者退回实现者。`tests/e2e/` 下的测试代码与产品代码同标准评审（否则绿灯是造出来的）。
8. **整合**：DM 获授权后 merge、push，记录 ticket 完成字段；失败不得标 `DONE`。测试代码同样由 DM 提交与合并（写权归 TM，提交权仍归 DM）。
9. **收口**：向派发者交付产物、证据、变更摘要和未决项。

## 产物最小字段

- PRD（`dmt-dir` 起草）：上游用户需求、调研报告引用、问题、用户与场景、方案、用户故事、验收标准、范围外、开放问题。
- SPEC（`dmt-pde` 起草）：批准的 PRD 与调研报告引用、Proposal 采纳或拒绝理由、目标、方案、实现决策、验收标准、测试接缝、范围外、依赖。
- 工单：目标、输入、验收判据、文件边界、依赖、状态、验证要求、`review_commit`、`merge_commit`、`push_remote`；涉及硬件时另含设备标识、启动方式、退出验证与设备状态证据。
- 调研（`dmt-am` 落盘 `docs/analyst/`）：问题、结论、来源或可复现命令、证据分级、限制、对比、Proposal（建议、取舍、风险、待决项）。
- 测试计划（`dmt-tm` 落盘 `docs/test/plan/`）：SPEC 号与版本、实跑层级（E2E / 跨域）、追溯矩阵（`{seq}.ac{NN}` → 判据 → `{seq}.tc{NN}` → 证据形式）、方法、覆盖边界、显式 scope-out、`[OBS]`/`[INF]`/`[UNK]`。
- 测试报告（`dmt-tm` 落盘 `docs/test/report/`）：实跑集成 ref（SHA）、命令与退出码、通过/失败/跳过计数、覆盖矩阵、失败复现命令与日志路径、隔离清单、DIR 签收（接受风险 / 开票修复）。报告不写 PASS/FAIL 裁决。

这些字段可按项目模板调整；格式完整不能替代内容可验证。
