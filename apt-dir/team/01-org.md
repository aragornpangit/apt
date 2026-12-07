# 开发线与分析线拓扑

默认开发线为**两级**：DM 拆 ticket、直接派 DE，完工后另派未参与实现的 reviewer；通过才 merge/push。项目可裁剪角色与数量。

```text
产品线：DIR 分配需求 seq（PRD 名用 prd{seq}）→ 拟 acceptance_criteria → 用户逐条确认
        →（按需 AM 调研）→ AC 稳定：DIR 拟 PRD（与 testleader 起草 readiness 并行）→ A16/用户批准 PRD
        → PDE 定稿 SPEC（与 testleader 定稿 readiness 并行）→ DIR 一次批准 → A14 → DM
开发线：DM → DE（默认一票一子代理，微票可 2–3 张同批）→ reviewer session（一个 tckBundle 1–5 票，逐票判 PASS/FAIL/INCONCLUSIVE）→ DM 按 tckBundle merge/push
执行线：device 轨（Full 内置；Standard 用 `--with device`，已有 READY plan 时也可只加 `te`），TL 按资源占用编排 TE 并给设备窗口，执行 READY 计划；TE 对 testplan 给 PASS/FAIL/INCONCLUSIVE 判词，不改计划/代码/断言
验收闭环：DIR 对 `{seq}.ac{NN}` 最终状态负责；DM 记录处置，reviewer 只供证据判词
```

图中的「并行」是**同时进行、无先后依赖**，不是「二者择一」。两个产物各有独立的上游：PRD 等 AC 稳定，readiness 只要 AC 已确认即可起草；SPEC 与 readiness 的定稿也互不等待，最终由 DIR 一次批准同时收口（A16 校验 AC↔PRD，A14 校验 readiness 的每条 surface 都能映射到 AC）。

## 角色主责颗粒

| 角色 | 主责颗粒 | 执行 / 判词颗粒 |
|---|---|---|
| DIR | `prd{seq}`、`{seq}.ac{NN}` | 逐条 AC 裁决；批准 `{seq}.spec`，但不拥有 SPEC 正文 |
| DM | `{seq}.tck{NN}`、`{prd-seq}.tckBundle{NN}` | 拆票、组捆、按 bundle 集成、合流与 push |
| DE | `{seq}.tck{NN}` | 每票独立 commit 与证据 |
| reviewer | `{prd-seq}.tckBundle{NN}` | 每票独立 PASS/FAIL/INCONCLUSIVE |

一个 reviewer session 对应一张 `tckBundle`，判词颗粒是 ticket；遇到非 PASS 时停止 session，DM 核环境/条件、保留既有判词，再派新 session。`tckBundle` 组成在评审开始时冻结，不能借重派偷换 ticket 集合。SPEC 由 PDE 起草、DIR 批准，是跨角色的技术契约，不归入上述任一角色的主责颗粒。

- DIR 负责需求与跨域裁决；不确定性存在时派 AM，常规明确需求可跳过外部调研并记录原因。
- AM 把渠道扫描（契约 12 个：通用 10 个，视觉项目另加 2 个）拆成独立单元并行派 AE；AE 留痕并只报证据，AM 复核后写唯一报告 `{seq}.ana{NN}-…-V{N}.md` 到 `docs/analyst/`，必含 Proposal。**调研维度是需求级（2026-12-04 用户裁定）**：一个 `prd{seq}` 可有多份 `.ana{NN}`，不再按工单拆调研。
- **DM 可派 AE 做一次性取证（2026-11-26 用户裁定）**：实施期遇技术选型、竞品、方案逆向时，DM 可直接派 `apt-ae`（按问题拆成互不依赖单元并行派）并管理其生命周期；成果以证据件 `{seq}.ev{NN}` 进票，**调研报告仍归 AM 唯一书写**（需要成篇报告时上报 DIR 派 AM）。
- DIR 拟制 PRD，**用户显式批准该版本**后才交 PDE；DIR 批准 SPEC 后把 SPEC 与预分配的集成交付记录绝对路径交 DM，记录本身由 DM 在交付后创建。
- DM 从已批准 SPEC 启动；没有独立 SPEC 的单票小改，以 DIR 确认的需求/AC 启动。readiness 由 DIR 直接派 testleader 产出并通过 A14（DM 不代派），之后 DM 再按纵向交付链拆票。首张 DE 开工后 AC 冻结，后续 SPEC 语义变化必须走 APPROVED change-order。同一 PRD/SPEC 的 1–5 票组成一个 `{prd-seq}.tckBundle{NN}`，由未参与实现的 reviewer session 逐票判词；整捆一次集成全量门、一次 merge/push、一份集成交付记录。失败恢复和 exact-tree 缓存规则见 `06-workflow.md`；每票仍有独立 `candidate_commit` / `review_commit` / `merge_commit`。
- merge、push、回滚、发布是四项不同操作，执行权都仅归 DM，不能移交 DE、reviewer、helper、DIR 或其他角色。DM 容量不足时可派生 `apt-dm-helper`（本体分身，非角色）：派活、汇总审核、回收归 DM，四权不移交（[`../ops/helper.md`](../ops/helper.md)）。
- AM 是其 AE 线调研报告的唯一写者（DM 派出的 AE 由 DM 收口，不并入 AM 报告）；DE 是所分配功能分支唯一实现写者与 committer，但不自建 worktree。
- 开发线内部自行闭环；只有需求/SPEC/验收变化及跨域冲突交 DIR。
- 代码验收只在开发线内完成；DIR 核对需求、文档与调研证据，不抽检代码。
- 观测通道沿汇报线向下持有：DIR 持有 DM / AM / TL 句柄，DM 持有 DE / reviewer / 其派出的 AE 句柄，TL 持有 TE 句柄，AM 持有 AE。DIR 不收下级实时屏幕，只收 commit、diff、测试输出和证据路径。
- PDE、DE、AE、reviewer、TE 作为子代理，只向派发者回报；DIR、DM、AM、TL（testleader）是常驻 pane 角色。TL 的派发者与回报对象都是 DIR（测试线整条归产品侧）；DM 与 TL 之间没有消息边，测试结论经 DIR 中转——见 [`../ops/comms.md`](../ops/comms.md)。
- 2026-11-26 原测试线整体移出，TM 不恢复。**2026-12-07 用户裁定**：testleader 升为常驻 pane（TL）并接回测试线的编排职责——DIR 派 TL，TL 定 readiness、开发线 DONE 后派 TE、收口证据、写测试报告、回收 worktree。TE 仍是无 pane 的执行子代理，Full 内置、Standard 用 `device` add-on（已有 READY plan 时也可只加 `te`）。TE 对 testplan 给 PASS/FAIL/INCONCLUSIVE，逐票证据判词归 reviewer，AC 最终闭环与风险接受归 DIR，按 `tckBundle` 的 merge/push/回滚/发布归 DM。`tests/e2e/` 不设产出义务；跨票集成由每个 `tckBundle` 一次集成门与 SPEC `smoke:` 兼顾。
- 用户可直接调用任意角色；独立使用时服从任务指定关系，不补建其余角色。

被派发角色只走 harness 原生 subagent（不是可选项，没有 pane 备选），不需要多 pane、收件箱或 helper；采用运行适配器时才读 [`02-runtime.md`](02-runtime.md) 与 [`../OPS.md`](../OPS.md)。收件箱方向见 [`../ops/comms.md`](../ops/comms.md)，开发 worktree 纪律见 [`07-discipline.md`](07-discipline.md)。
