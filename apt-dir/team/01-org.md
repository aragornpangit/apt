# 开发线与分析线拓扑

默认开发线为**两级**：DM 拆 ticket、直接派 DE，完工后另派未参与实现的 reviewer；通过才 merge/push。项目可裁剪角色与数量。

```text
产品线：DIR（按需派研究）→ AM（多个 AE 并行取证）→ AM（docs/analyst/ 报告含 Proposal）
        → DIR 拟制 PRD → 用户批准 PRD → PDE（SPEC）→ DIR 批准 SPEC → DM
开发线：DM（to-tickets + GitLab issue + 开发 worktree）→ DE（tdd/implement/code-review/commit，一票一子代理）
        → reviewer 子代理（按 ticket 判据验收）→ DM merge/push → 刷 issue 状态 → DM 写 SPEC handoff
测试线（旁路）：用户单独点名才启动 TM（cross-tickets 或 cross-spec 计划）→ 每 TE 独立集成 worktree
        → TM 汇总证据并回收 worktree；不在工作流主链
```

- DIR 负责需求与跨域裁决；不确定性存在时派 AM，常规明确需求可跳过外部调研并记录原因。
- AM 把渠道扫描（通用 9 个，视觉项目另加 2 个）拆成独立单元并行派 AE；AE 留痕并只报证据，AM 复核后写唯一报告到 `docs/analyst/`，必含 Proposal。
- DIR 拟制 PRD，**用户显式批准该版本**后才交 PDE；DIR 批准 SPEC 后，把 SPEC 与集成交接文件路径交 DM。
- DM 只从已批准 SPEC 启动：`to-tickets` 拆票后逐票建 GitLab issue（`gitlab-issue.sh create`，五段必填），再建开发 worktree 派 DE；每票评审通过后一次合流，merge/push 后逐票刷 issue 状态，并把完整 `merge_commit` 原子写入 `docs/handoff/{seq}-integration-{YYMMDD-HHMM}-V{N}.md`。DM 不调度 TM。
- merge、push、回滚、发布是四项不同操作，执行权都仅归 DM，不能移交 DE、reviewer、helper、DIR 或其他角色。
- AM 是调研报告唯一写者；DE 是所分配功能分支唯一实现写者与 committer，但不自建 worktree。
- 开发线内部自行闭环；只有需求/SPEC/验收变化及跨域冲突交 DIR。
- 代码验收只在开发线内完成；DIR 核对需求、文档与调研证据，不抽检代码。
- 观测通道沿汇报线向下持有：DM 持有 DE/reviewer 句柄，AM 持有 AE；TM（被点名时）持有 TE。DIR 不收下级实时屏幕，只收 commit、diff、测试输出和证据路径。
- PDE、DE、AE、TE 通常作为子代理，只向派发者回报；DM 与 AM 一样是常驻 pane 角色，TM 只在被点名时起。
- 测试线只有 `cross-tickets`（来源一个 SPEC）与 `cross-spec`（来源 PRD，至少两个 SPEC）。TM 从交接文件读 SHA，为每个 TE 建独立集成 worktree，给绝对路径和期望 SHA；TE 只读产品代码、证据写主树，返回后 TM 汇总并销毁其 worktree。
- TM 只产证据：逐票结论归 reviewer，merge/push/回滚/发布及测试 gate 签收归 DM；TM 不判 PASS、不进交付链。
- TM 是测试计划、用例与报告唯一写者；`tests/e2e/` 是通用自动化代码目录，不是 E2E 计划层级。测试代码仍由 DM 提交、reviewer 评审。
- 用户可直接调用任意角色；独立使用时服从任务指定关系，不补建其余角色。

被派发角色只走 harness 原生 subagent（不是可选项，没有 pane 备选），不需要多 pane、收件箱或 helper；采用运行适配器时才读 [`02-runtime.md`](02-runtime.md) 与 [`../OPS.md`](../OPS.md)。收件箱方向见 [`../ops/comms.md`](../ops/comms.md)，开发 worktree 纪律见 [`07-discipline.md`](07-discipline.md)。
