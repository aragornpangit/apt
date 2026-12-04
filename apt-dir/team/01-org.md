# 开发线与分析线拓扑

默认开发线为**两级**：DM 拆 ticket、直接派 DE，完工后另派未参与实现的 reviewer；通过才 merge/push。项目可裁剪角色与数量。

```text
产品线：DIR（先编 prd{seq}，按需派研究）→ AM（针对 prd{seq}，多个 AE 并行取证）→ AM（`docs/analyst/{seq}.ana{NN}` 报告含 Proposal）
        → DIR 拟制 PRD → 用户批准 PRD → PDE（SPEC）→ DIR 批准 SPEC → DM
开发线：DM（to-tickets + 按需 issue + 开发 worktree）→ DE（tdd/commit，一票一子代理）
        → reviewer 子代理（按 ticket 判据验收）→ DM merge/push → 写 integration handoff（按需 issue 状态）
```

- DIR 负责需求与跨域裁决；不确定性存在时派 AM，常规明确需求可跳过外部调研并记录原因。
- AM 把渠道扫描（契约 12 个：通用 10 个，视觉项目另加 2 个）拆成独立单元并行派 AE；AE 留痕并只报证据，AM 复核后写唯一报告 `{seq}.ana{NN}-…-V{N}.md` 到 `docs/analyst/`，必含 Proposal。**调研维度是需求级（2026-12-04 用户裁定）**：一个 `prd{seq}` 可有多份 `.ana{NN}`，不再按工单拆调研。
- **DM 可派 AE 做一次性取证（2026-11-26 用户裁定）**：实施期遇技术选型、竞品、方案逆向时，DM 可直接派 `apt-ae`（按问题拆成互不依赖单元并行派）并管理其生命周期；成果以证据件 `{seq}.ev{NN}` 进票，**调研报告仍归 AM 唯一书写**（需要成篇报告时上报 DIR 派 AM）。
- DIR 拟制 PRD，**用户显式批准该版本**后才交 PDE；DIR 批准 SPEC 后，把 SPEC 与集成交接文件路径交 DM。
- DM 只从已批准 SPEC 启动：`to-tickets` 拆票（默认本地票；要外部跟踪时用 `gitlab-issue.sh create` 发 GitLab issue，五段必填），再建开发 worktree 派 DE；每票评审通过后一次合流，merge/push 后逐票刷 issue 状态，并把完整 `merge_commit` 原子写入 `docs/handoff/{seq}-integration-{YYMMDD}T{HHMM}-V{N}.md`。DM 不再调度测试线角色（2026-11-26 起已移出，验收由 DM 另派 reviewer 完成）。
- merge、push、回滚、发布是四项不同操作，执行权都仅归 DM，不能移交 DE、reviewer、helper、DIR 或其他角色。DM 容量不足时可派生 `apt-dm-helper`（本体分身，非角色）：派活、汇总审核、回收归 DM，四权不移交（[`../ops/helper.md`](../ops/helper.md)）。
- AM 是其 AE 线调研报告的唯一写者（DM 派出的 AE 由 DM 收口，不并入 AM 报告）；DE 是所分配功能分支唯一实现写者与 committer，但不自建 worktree。
- 开发线内部自行闭环；只有需求/SPEC/验收变化及跨域冲突交 DIR。
- 代码验收只在开发线内完成；DIR 核对需求、文档与调研证据，不抽检代码。
- 观测通道沿汇报线向下持有：DM 持有 DE / reviewer / 其派出的 AE 句柄，AM 持有 AE。DIR 不收下级实时屏幕，只收 commit、diff、测试输出和证据路径。
- PDE、DE、AE、reviewer 作为子代理，只向派发者回报；DM 与 AM 一样是常驻 pane 角色。
- 2026-11-26 用户裁定（DIR 373）：原测试线（`cross-tickets` / `cross-spec` 计划、每角色独立集成 worktree、证据汇总）整体移出 APT。逐票结论归 reviewer，merge/push/回滚/发布归 DM。`tests/e2e/` 目录**不设产出义务**（2026-12-04 用户裁定：不写）：跨票集成由「合流后重跑门 + SPEC 里的 `smoke:` 命令」兼顾，不再单独立 e2e 用例目录。历史件收在仓根 `attic/2026-11-26-tm-te-attic/`。
- 用户可直接调用任意角色；独立使用时服从任务指定关系，不补建其余角色。

被派发角色只走 harness 原生 subagent（不是可选项，没有 pane 备选），不需要多 pane、收件箱或 helper；采用运行适配器时才读 [`02-runtime.md`](02-runtime.md) 与 [`../OPS.md`](../OPS.md)。收件箱方向见 [`../ops/comms.md`](../ops/comms.md)，开发 worktree 纪律见 [`07-discipline.md`](07-discipline.md)。
