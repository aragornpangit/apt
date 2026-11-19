# 开发线与分析线拓扑

默认开发线为**两级**：`apdt-dm` 评估输入后用 `to-tickets` 拆成 ticket、直接派 `apdt-de`，完工后另派加载 `apdt-reviewer` 技能的子代理按 ticket 独立评审，通过才 merge / push。项目可裁剪角色、数量和协作方向。

```text
产品线：apdt-dir（按需派研究）→ apdt-am（多个 apdt-ae 并行取证）→ apdt-am（docs/analyst/ 报告含 Proposal）
        → apdt-dir（PRD）→ apdt-pde（SPEC）→ apdt-dir 审核批准 → apdt-dm
开发线（默认）：apdt-dm（评估 SPEC/需求/bug → to-tickets 拆 ticket）→ apdt-de（tdd/implement/code-review，无依赖 ticket 并行）
                └→ apdt-reviewer 子代理（按 ticket 审查，apdt-dm 另派、未参与实现）→ apdt-dm merge/push
测试线（默认单 SPEC 跨 ticket）：apdt-tm（SPEC 判据 → 计划/用例清单/接缝）→ 多个 apdt-te 子代理并行执行（只跑集成 ref）
                └→ apdt-tm 收口证据、回收 TE 派生资源 → apdt-dir 签收未覆盖项（接受风险 / 开票修复）
```

- `apdt-dir` 负责需求与跨域裁决；需求存在选型、复用、竞品或架构不确定性时派 `apdt-am`，常规明确需求可跳过外部调研并记录原因。
- `apdt-am` 按渠道或问题把调研（含 8 个渠道的扫描）拆成独立单元，并行派多个 `apdt-ae`；AE 逐渠道留痕并只回报证据，AM 复核后汇总整合、写唯一报告到 `docs/analyst/`，报告必须含 Proposal。
- `apdt-dir` 根据用户需求和含 Proposal 的调研报告（如有）亲自起草 PRD；再安排 `apdt-pde` 用 `to-spec` 据 PRD 起草 SPEC。DIR 审核批准 SPEC 后，把路径与版本交给 `apdt-dm`。
- `apdt-dm` 只从已批准 SPEC 启动，用 `to-tickets` 自行拆出工单并先建 worktree，再**直接向 `apdt-de` 派单**（无依赖单元一次开满）；完工后另派加载 `apdt-reviewer` 技能的独立评审子代理审核 commit/diff，评审通过才 merge、push 并标记 ticket 完成。
- 开发线内部的派单、工作安排、进度与结果回报由开发线自行闭环，不需 `apdt-dir` 确认；只有需求 / SPEC 或验收口径变更、以及跨域冲突才交 `apdt-dir` 裁决。
- `apdt-am` 是调研报告的唯一权威写者；`apdt-de` 是所分配 worktree 功能分支的唯一实现写者与 committer，但不自建 worktree。
- 开发线 Git 权限按**两级 ＋ 独立评审 gate**：`apdt-de` 在功能分支 commit、`apdt-dm` 另派与实现者不同且加载 `apdt-reviewer` 技能的临时子代理基于该 commit 按 ticket 独立评审、评审通过后由 `apdt-dm` merge / push；一个实施单元一个隔离 worktree（独立 index）+ 独立分支，由 `worktree.sh add <ticket>` 建、`worktree.sh remove <ticket>` 收，详见 [`07-discipline.md`](07-discipline.md)。
- 代码验收只在开发线内完成；`apdt-dir` 核对需求、文档与调研结论，不抽检开发团队的代码。
- **观测通道沿汇报线单向向下持有**：`apdt-dm` 持有 `apdt-de` / `apdt-reviewer` 的 pane / terminal 句柄，`apdt-am` 持有 `apdt-ae` 的，`apdt-tm` 持有 `apdt-te` 的；`apdt-dir` 不得索取、接收或读取这些下级的句柄与屏幕。`apdt-dir` 想核验开发、调研或测试进展，只用上级可见的可复核产物（commit SHA、diff、测试输出、报告与证据路径），不看下级实时屏幕。
- `apdt-pde`、`apdt-de`、`apdt-ae`、`apdt-te` 通常作为子代理，只向派发者回报；`apdt-te` 由 `apdt-tm` 派发并回收。回报含一手证据路径，汇总不得只留摘要而丢证据。`apdt-tm` 与 `apdt-dm` / `apdt-am` 一样是常驻 pane 角色。
- 独立评审由 `apdt-dm` 派未参与实现的临时子代理承担，**加载 `apdt-reviewer` 技能**、以 ticket 为单位审查；跨组共享资源由共同协调者串行化，评审者不能与被审实现者相同。
- 测试线是**顾问侧线**，挂 `apdt-dir` 而不是开发线：默认单 SPEC 跨 ticket，E2E（PRD 验收项）与跨 SPEC 层按需启用。`apdt-tm` 在 SPEC 批准后、拆票前出计划（含接缝清单与用例表），在开发线全部 `DONE` 后按域派多个 `apdt-te` 子代理在**集成 ref** 上执行（只进集成 worktree，不碰 DE 的 ticket worktree）；TE 只向 TM 回报，TM 收口证据、回收 TE 派生资源并写 `docs/test/report/`。它**只产证据不产裁决**：逐票结论仍归 `apdt-reviewer`、合并仍归 `apdt-dm`、发布仍归 `apdt-dir`；`e2e_release_gate` 默认 `advisory`，未覆盖项由 DIR 逐项签收（接受风险 / 开票修复）。
- `apdt-tm` 是计划、用例清单与报告的唯一权威写者；`docs/test/plan`、`docs/test/report`、`tests/e2e` 的写权归 TM；`docs/test/case` 仅在复杂用例时使用。**提交权仍归 `apdt-dm`、评审权仍归 `apdt-reviewer`**——测试代码与产品代码同标准，否则绿的是测试不是产品。
- 用户可直接调用任意角色。独立使用时服从任务指定的派发关系，不补建其余角色。

默认通过 harness 原生 subagent 和返回通道协作，不需要多 pane、收件箱或 helper。只有实际采用这些运行适配器时才读 [`02-runtime.md`](02-runtime.md) 与 [`../OPS.md`](../OPS.md)；收件箱允许方向见 [`../ops/comms.md`](../ops/comms.md)。
