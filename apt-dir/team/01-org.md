# 开发线与分析线拓扑

默认开发线为**两级**：DM 拆 ticket、直接派 DE，完工后另派未参与实现的 reviewer；通过才 merge/push。项目可裁剪角色与数量。

```text
产品线：DIR 分配需求 seq（AC 名用 {seq}.ac{NN}）→ 拟 acceptance_criteria → 用户逐条确认
        →（按需 AM 调研）→ AC 稳定：DIR 确认 AC 并起草含 `## 需求` 的 SPEC（与 testleader 起草 readiness 并行）→ 用户确认 AC / A16 校验覆盖
        → PDE 定稿 SPEC（含 `## 需求`，与 testleader 定稿 readiness 并行）→ DIR 一次批准 → A14 → DM
开发线：DM → DE（默认一票一子代理，微票可 2–3 张同批）→ reviewer session（一个 tckBundle 1–5 票，逐票判 PASS/FAIL/INCONCLUSIVE）→ DM 按 tckBundle merge/push
执行线：device 轨（Full 内置；Standard 用 `--with device`，已有 READY plan 时也可只加 `te`），TL 按资源占用编排 TE 并给设备窗口，执行 READY 计划；TE 对 testplan 给 PASS/FAIL/INCONCLUSIVE 判词，不改计划/代码/断言
验收闭环：DIR 对 `{seq}.ac{NN}` 最终状态负责；DM 记录处置，reviewer 只供证据判词
```

图中的「并行」是**同时进行、无先后依赖**，不是「二者择一」。两个产物各有独立的上游：SPEC 等 AC 稳定，readiness 只要 AC 已确认即可起草；SPEC 与 readiness 的定稿也互不等待，最终由 DIR 一次批准同时收口（A16 校验 AC↔SPEC，A14 校验 readiness 的每条 surface 都能映射到 AC）。

## 角色主责颗粒

| 角色 | 主责颗粒 | 执行 / 判词颗粒 |
|---|---|---|
| DIR | `{seq}.ac{NN}`、`{seq}.ac{NN}` | 逐条 AC 裁决；批准 `{seq}.spec`，但不拥有 SPEC 正文 |
| DM | `{seq}.tck{NN}`、`{seq}.tckBundle{NN}` | 拆票、组捆、按 bundle 集成、合流与 push |
| DE | `{seq}.tck{NN}` | 每票独立 commit 与证据 |
| reviewer | `{seq}.tckBundle{NN}` | 每票独立 PASS/FAIL/INCONCLUSIVE |

一个 reviewer session 对应一张 `tckBundle`，判词颗粒是 ticket；遇到非 PASS 时停止 session，DM 核环境/条件、保留既有判词，再派新 session。`tckBundle` 组成在评审开始时冻结，不能借重派偷换 ticket 集合。SPEC 由 PDE 起草、DIR 批准，是跨角色的技术契约，不归入上述任一角色的主责颗粒。

- DIR 负责需求与跨域裁决；不确定性存在时派 AM，常规明确需求可跳过外部调研并记录原因。
- AM 把渠道扫描（契约 12 个：通用 10 个，视觉项目另加 2 个）拆成独立单元并行派 AE；AE 留痕并只报证据，AM 复核后写唯一报告 `{seq}.ana{NN}-…-V{N}.md` 到 `docs/analyst/`，必含 Proposal。**调研维度是需求级（2026-12-04 用户裁定）**：一个 `{seq}.ac{NN}` 可有多份 `.ana{NN}`，不再按工单拆调研。
- **DM 可派 AE 做一次性取证（2026-11-26 用户裁定）**：实施期遇技术选型、竞品、方案逆向时，DM 可直接派 `apt-ae`（按问题拆成互不依赖单元并行派）并管理其生命周期；成果以证据件 `{seq}.ev{NN}` 进票，**调研报告仍归 AM 唯一书写**（需要成篇报告时上报 DIR 派 AM）。
- DIR 起草 SPEC，**用户显式批准该版本**后才交 PDE；DIR 批准 SPEC 后把 SPEC 与预分配的集成交付记录绝对路径交 DM，记录本身由 DM 在交付后创建。
- DM 从已批准 SPEC 启动；没有独立 SPEC 的单票小改，以 DIR 确认的需求/AC 启动。readiness 由 DIR 直接派 testleader 产出并通过 A14（DM 不代派），之后 DM 再按纵向交付链拆票。首张 DE 开工后 AC 冻结，后续 SPEC 语义变化必须走 APPROVED change-order。同一 SPEC 的 1–5 票组成一个 `{seq}.tckBundle{NN}`，由未参与实现的 reviewer session 逐票判词；整捆一次集成全量门、一次 merge/push、一份集成交付记录。失败恢复和 exact-tree 缓存规则见 `06-workflow.md`；每票仍有独立 `candidate_commit` / `review_commit` / `merge_commit`。
- merge、push、回滚、发布是四项不同操作，执行权都仅归 DM，不能移交 DE、reviewer、helper、DIR 或其他角色。DM 容量不足时可派生 `apt-dm-helper`（本体分身，非角色）：派活、汇总审核、回收归 DM，四权不移交（[`../ops/helper.md`](../ops/helper.md)）。
- AM 是其 AE 线调研报告的唯一写者（DM 派出的 AE 由 DM 收口，不并入 AM 报告）；DE 是所分配功能分支唯一实现写者与 committer，但不自建 worktree。
- 开发线内部自行闭环；只有需求/SPEC/验收变化及跨域冲突交 DIR。
- 代码验收只在开发线内完成；DIR 核对需求、文档与调研证据，不抽检代码。
- 观测通道沿汇报线向下持有：DIR 持有 DM / AM / TL 句柄，DM 持有 DE / reviewer / 其派出的 AE 句柄，TL 持有 TE 句柄，AM 持有 AE。DIR 不收下级实时屏幕，只收 commit、diff、测试输出和证据路径。
- PDE、DE、AE、reviewer、TE 作为子代理，只向派发者回报；DIR、DM、AM、TL（testleader）是常驻 pane 角色。TL 的派发者与回报对象都是 DIR（测试线整条归产品侧）；DM 与 TL 之间没有消息边，测试结论经 DIR 中转——见 [`../ops/comms.md`](../ops/comms.md)。
- 2026-11-26 原测试线整体移出，TM 不恢复。**2026-12-07 用户裁定**：testleader 升为常驻 pane（TL）并接回测试线的编排职责——DIR 派 TL，TL 定 readiness、开发线 DONE 后派 TE、收口证据、写测试报告、回收 worktree。TE 仍是无 pane 的执行子代理，Full 内置、Standard 用 `device` add-on（已有 READY plan 时也可只加 `te`）。TE 对 testplan 给 PASS/FAIL/INCONCLUSIVE，逐票证据判词归 reviewer，AC 最终闭环与风险接受归 DIR，按 `tckBundle` 的 merge/push/回滚/发布归 DM。`tests/e2e/` 不设产出义务；跨票集成由每个 `tckBundle` 一次集成门与 SPEC `smoke:` 兼顾。
- 用户可直接调用任意角色；独立使用时服从任务指定关系，不补建其余角色。

被派发角色只走 harness 原生 subagent（不是可选项，没有 pane 备选），不需要多 pane、收件箱或 helper；**常驻角色（`apt-dir` / `apt-dm` / `apt-am` / `apt-testleader`）容量不足时必须派生同角色 helper，不得以同角色额外 subagent 替代**（helper 是扩容器，不是派发通道）。采用运行适配器时才读 [`02-runtime.md`](02-runtime.md) 与 [`../OPS.md`](../OPS.md)。收件箱方向见 [`../ops/comms.md`](../ops/comms.md)，开发 worktree 纪律见 [`07-discipline.md`](07-discipline.md)。

## 组织图（可视化索引）

本节是上面拓扑与颗粒表的可视化重述，不引入新规则；与正文或 `../team.md`、契约冲突时以它们为准。

### 角色形态

```text
用户
│
├─ apt-dir                 [常驻 pane]  需求、AC、SPEC、SPEC 裁决
│  ├─ apt-am              [常驻 pane]  按需调研；唯一写调研报告
│  │  └─ apt-ae{1..N}     [subagent]   一单元一 AE，只交证据
│  ├─ apt-pde             [subagent]   仅凭用户已批准 SPEC（含需求正文） 起草 SPEC
│  ├─ apt-testleader      [常驻 pane]  验证就绪设计 + 派 TE + 证据收口 + 测试报告
│  │  └─ apt-te{1..N}     [subagent]   Full/device（或已有 READY plan 的 te）；按计划执行并判 testplan 三态
│  └─ apt-dm              [常驻 pane]  拆票、worktree、验收编排、merge/push/回滚/发布
│     ├─ apt-de{1..N}     [subagent]   一票一 DE，不跨票
│     ├─ apt-reviewer{1..N} [subagent] 未参与实现者逐票判 PASS/FAIL/INCONCLUSIVE
│     └─ apt-ae{1..N}     [subagent]   实施期一次性取证
```

档位以契约 `profiles` 为准：Standard 默认装 `dir / dm / testleader / de / reviewer`，其余角色按需；Full 展开需求、调研与 TE 执行，并含 evidence。

### 主链

```text
需求 seq
  → DIR 拟 acceptance_criteria
  → 用户逐条确认 AC
  →（按需 AM 调研）
  → DIR 拟引用确认件的 SPEC → A16 → 用户批准 SPEC（含需求正文）
  → PDE 起草 SPEC → DIR 批准 SPEC
  → DIR 派 testleader（常驻 TL）产出 readiness matrix → DIR 批准 → A14
  → DM 按纵向交付链拆票
  → DE 实现 → reviewer 逐票验收 → SPEC 级终审
  →（device 轨）TL 派 TE 按 READY 计划执行
  → DM merge/push
```

首张 DE 开工后 AC 冻结；后续 AC、SPEC 或 SPEC 语义变化必须经 APPROVED change-order 并由 A15 放行。TE 只执行，不设计、不改计划/产品代码/断言；它对 testplan 给 `PASS/FAIL/INCONCLUSIVE`，ticket/AC 判词仍归 reviewer 与 DIR。

### 唯一权威写者

| 产物 | 写者 |
|---|---|
| `docs/pd/acceptance/` 验收标准 | DIR 起草，用户确认 |
| `docs/pd/spec/` SPEC | DIR |
| `docs/pd/spec/` SPEC | PDE |
| `docs/test/plan/` 测试计划（一份 YAML 两节：readiness 判定面 + plan 用例表） | testleader |
| `docs/test/report/` 测试报告 | testleader |
| `docs/dev/changes/` 变更单 | testleader 起草，DIR 批准 |
| `docs/dev/tickets/` 工单 | DM |
| `docs/analyst/` 调研报告与 Proposal | AM |
| `docs/dev/evidence/` 指定子目录 | TE（TL 分配子目录）；设备窗口与锁归 TL 编排 |
| integration record | DM |
| 验收处置表（条件件） | DM 单写；DIR 裁决，reviewer 核证据 |

`docs/handoff/` 与 `docs/dev/evidence/` 是共享物理目录，不等于共享文件权威；同类文件的唯一写者仍按上表与 [`05-dirs.md`](05-dirs.md) 判定。角色续接件由该角色自己写。

### 权限与禁止线

| 权限 | 持有者 |
|---|---|
| AC、SPEC、SPEC 裁决 | DIR；SPEC 与 AC 的最终确认/批准归用户 |
| merge、push、回滚、发布 | DM，且需项目授权 |
| 代码评审 | reviewer，且不得评审自己参与的票 |
| 设备窗口与资源锁 | TL 按资源占用编排（TL 归 DIR，DM 不参与测试线） |

- DIR 不得直派 `apt-de` / `apt-reviewer` / `apt-te`；开发线（DE / reviewer）派发权只属 DM。测试线相反：DIR 派常驻 `apt-testleader`，TL 自主派 `apt-te`，DM 不派 TL、不直连 TL。
- 被派发角色一律走 harness 原生 subagent 或命名 agent；不可用标 `[UNK]`，不得降级为 pane。
- 子代理只向派发者回报；观测通道、句柄与回收责任都沿派生关系归属。
- 不恢复 TM 测试经理层级；测试线编排并入常驻 TL。TE 属于 Full 内置或 Standard 的 `device` add-on；已有 READY plan 时也可只加 `te`。由 TL 派发，没有下级 agent。

运行时探测、平台寻址与回收方式只读 [`00-runtime-boundary.md`](00-runtime-boundary.md)，本节不复述。
