# APT 设计（从 AI 软件工程角度重述）

> 本文是**设计**，不是现状说明。现状以 `apt-dir/apt_contract.yaml` 与 `apt-dir/team/` 为准。
> 版本 5 · 2026-12-06（两档 + 3/5 阶段执行路径；软件/设备分轨；`tckBundle` 交付颗粒）· 依据：契约、门 registry、角色技能。
> **本文里的枚举数字会过期**：以 `ls apt-dir/checks/*.sh`、`check-closure.sh --verbose`、`scripts/run-capability-evals.sh` 的实测输出为准，别引用本文数字当证据。

## 0. 三条设计立场

1. **AI 团队的瓶颈是上下文与证据，不是文档产量。** 文档越多不等于越可控；能被机器判的规则一旦只写在散文里，就一定会漂移。
2. **契约 ⊃ 门 ⊃ 文档。** 任何规则只有三种合法归属：契约里可机读、门里可执行、或纯解释性文字。解释性文字不得成为唯一载体。
3. **产物 = 接口。** 一次交付的边界由产物定义，产物由 schema 定义，schema 由门校验；没有可重放证据的产物视为未完成。

## 1. 分层

```
┌ 契约层  apt_contract.yaml          谁能做什么、产物落哪、阈值多少   （唯一事实源）
├ 门层    checks/<id>.sh + registry   把契约变成可执行判定 + 负控
├ 角色层  角色 × SKILL.md + 条件加载文档  只装当前阶段需要的上下文
└ 适配层  harness_matrix.yaml + ops/   平台差异只在这两层出现
```

约束：上层不得推翻下层；下层不得复制上层的规则文本（只能引用 id）。

## 2. 角色形态：常驻 3 + 按需子代理

实际运行环境是 **orca / herdr 的 pane + harness 原生 subagent**，形态划分已写进契约并受门校验：

| 形态 | 角色 | 契约字段 | 运行事实 |
|---|---|---|---|
| 常驻 pane（人开、长期在线） | `dir` / `dm` / `am` / `testleader` | `kind: pane, pane: true, dispatch: pane` | 一个角色一个 pane，pane 标题 = 角色名；4 个 pane 常驻（Standard 可不起 `am`） |
| 子代理（派发即生、只回报派发者） | `pde` / `de` / `ae` / `reviewer` / `te` | `kind: agent, pane: false, dispatch: subagent`，`run_id: apt-<role>{n}` | 禁 `orca terminal create` / `herdr pane create` / `agent launch`；结束即回收 |

设计判据：**形态由「是否持有跨任务状态」决定**——dir 持授权、dm 持 merge/push 权与集成 worktree、am 持调研线编排、testleader 持测试线编排（并需派 TE，子代理不能派子代理），故常驻；其余验证/实现/评审执行者是单任务子代理。

两档模型把默认面收窄为 `standard`（dir/dm/testleader/de/reviewer）。`profile_addons` 允许 Standard 按需叠加
`pde/am/ae/te/research/device`，而不是为了单个角色装整套 Full；TL（testleader）在 Standard 与 Full 都常驻。Full 是完整角色集，内建
受限 TE 与 evidence。issue 与 handoff 始终按需，不是 Full 的隐含前置。

执行路径按阶段计数：Standard 是 `定义 → 实施 → 评审交付` 3 阶段；Full 展开为 `定义 → 设计 → 实施 → 评审集成 → 闭环交付` 5 阶段。PRD、调研、SPEC、readiness、TE 都是阶段内的条件动作，不是默认节点；安装档位选择不属于流程。

当前不恢复 TM；testleader 升为常驻 pane（TL），承接原测试线的编排职责（派 TE、收证据、写报告）；TE 内建于 Full，Standard 用 `device` add-on（已有 READY plan 时也可只加 `te`），按 READY 计划在 TL 分配的资源与证据目录执行，不设计、不改计划/产品代码/断言，给测试计划 `PASS/FAIL/INCONCLUSIVE` 判词；ticket/AC 判词边界不变，也不存在 TE 再派发层级。

AC 闭环责任不随角色拆分：用户确认语义，DIR 对每条 `{seq}.ac{NN}` 的最终 PASS/风险接受/延期/返工裁决负责；
DE 提供实现和测试证据，reviewer 给独立证据 PASS/FAIL/INCONCLUSIVE，DM 汇总处置并合流。reviewer PASS 不等于 DIR 已接受范围或风险。

工作颗粒固定为 **PRD、`{seq}.ac{NN}`、SPEC、ticket、`tckBundle`**。`tckBundle` 只承载集成、全量测试、合流与 push，同 PRD/SPEC 下 1–5 票，ID 为 `{prd-seq}.tckBundle{NN}`。一个未参与实现的 reviewer session 审核一个 bundle，逐票给 PASS/FAIL/INCONCLUSIVE；非 PASS 时停止 session，DM 核环境后重派，不改判。ticket 在整捆成功前保持 `REVIEW`，一次 push 后统一 `DONE`。evidence、review verdict、change-order 是控制产物，不是工作颗粒。

因此本设计的重点不是改拓扑，而是**按形态分配上下文预算**（见 §5）：常驻 pane 的上下文会被长期占用，必须最紧；子代理每次派发重载，可以松一档，但必须有上限。

## 3. 产物契约（schema 化）

产物类型以 `apt-dir/artifacts/*.schema.yaml` 与契约的 `naming_contract` / `workflow_contract` 为准。下表说明核心产物的权威写者与证据面；尚未 schema 化的项仍受相应命名契约、流程门或按需角色约束，收口项见 BACKLOG D1。

| 产物 | 权威写者 | 必备证据块 |
|---|---|---|
| ACCEPTANCE_CRITERIA | dir（用户确认） | 用户确认时间 + 逐条 AC |
| PRD | dir（用户批准版本） | 批准时间 + 版本号 |
| SPEC | pde → dir 批准 | 可测判据 id 列表 |
| TICKET | dm | 文件边界 + 判据 + `candidate_commit` / `review_commit` |
| REVIEW | reviewer（非实现者） | 门读数 + `git show --stat` |
| DELIVERY(integration) | dm 单写 / reviewer 只读 | `tckBundle` 票列表 + 各票 `merge_commit` + 共享 `push_remote` + `status: READY` |
| VERIFICATION_READINESS | testleader → dir 批准 | AC 到判定面映射 + 协议 + 冻结策略 |
| CHANGE_ORDER | testleader → dir 批准 | 冻结前 sha + 当前 sha + 重跑范围 |
| ACCEPTANCE_DISPOSITION | dm 单写 / dir 裁决 | 逐 AC 状态 + evidence |
| TEST-REPORT | reviewer（按 ticket 判据实跑） | 实跑 SHA + 命令 + 退出码 + 计数 |
| RESEARCH | am（ae 供证据） | 来源/复现命令 + `[OBS]/[INF]/[UNK]` 分级 |

每条 schema 字段三分类：**标识**（seq/version/上级引用）、**内容**（业务字段）、**证据**（`cmd`/`exit`/`sha`）。
门职责：按 schema 校验必填 + 重放证据块一次（重放失败 = 产物无效）。
产物位置仍按项目约定（见 `team/05-dirs.md` 的可选布局），schema 不管路径，只管形状。

## 4. 门架构：单体 → registry

当前形态：

```
apt-dir/checks/
  registry.yaml          # id → 描述 / 级别(block|warn) / 适用对象 / 负控样本
  <NN>-<id>-<slug>.sh    # 一道门一个文件
  _lib.sh                # 共用解析
  check-all.sh
  run-negative.sh
bash apt-dir/scripts/apt.sh check --id A6f .   # 单跑一道门
bash apt-dir/scripts/apt.sh check .            # 全量（CI 入口；默认即 --all，保持退出码语义）
# 负控自检：bash apt-dir/checks/run-negative.sh（独立入口，不属于 check 子命令）
```

> `apt` 薄 CLI（`apt-dir/scripts/apt.sh`）已落地 `check` / `init` / `install`
> 三个子命令的路由；`trace` 仍是设计项（BACKLOG D3），调用时明确 rc=2 并给临时替代手段，
> 不伪造「查不到即完成」。上表按实际实现收窄，不再把未落地的 `--negative` 写成可用。

硬规则：
- 每个 check **必须**声明 `negative`：注入一个违规样本，必须变红；无负控的 check 视为未实现。
- `block` 级 check 变红即阻断；`warn` 只出报告，但必须在 registry 里写明"为什么可以是 warn"。
- 新增 check 必须在同一 PR 里附一条负控运行记录。
- `check-apt.sh` 保留为薄壳入口（向后兼容），不再承接新逻辑。

## 5. 上下文经济：按形态的双预算 + 棘轮

预算分两层：`skill_budgets`（SKILL.md 字节）与 `closure_budgets`（must-read 行数）。后者按形态设上限：

| 形态 | 角色 | must-read 上限 |
|---|---|---|
| 常驻 pane | dir / dm / am / testleader | `closure_budgets.pane_max` |
| 子代理 | pde / de / ae / reviewer / te | `closure_budgets.subagent_max` |

具体数值只读契约，实测读数用 `check-closure.sh --verbose`，不在设计文档复制。

配套规则：
1. `skill_budgets`（SKILL.md 字节）**冻结当前值**，只允许「删同等额度才可上调」（棘轮）。
2. 闭包按 **must-read / on-demand** 两档统计：只以路径形式出现（"需要时读 Y"）的文档不计入 must-read，但必须能被门识别为 on-demand。
3. 常驻 pane 超标只能靠**条件加载**解决，不能调大预算：分支文档移出主链路，SKILL.md 留一行路由。

## 6. 证据经济

- 每个产物必须有 1 个**可重放块**：命令、退出码、SHA 三元组。
- 门负责重放一次并记录；不可重放 = 未完成，不得标 DONE。
- 报告口径统一为"结论 + 证据路径/SHA + 残余"，禁止只写"已完成"。
- 测试采用阶梯：DE 跑受影响测试 + 一条关键回归；ticket reviewer 跑静态门 + 票面/影响测试；
  每个 `tckBundle` 跑一次完整套件。只有 exact `tree SHA + command + tool versions + config hash` 的成功结果可复用；
  失败、override、INCONCLUSIVE 和工具/config 漂移都不得命中缓存。
- `review-gate.sh --test-cache-dir` 把上述缓存键落成可执行机制，仅缓存成功的测试段，缓存目录必须在评审根之外。
- 评审按风险分层：ticket 独立评审始终必需；同一 PRD/SPEC 的 1–5 票可由同一未参与实现的 reviewer session 一次审完，但每票独立 PASS/FAIL/INCONCLUSIVE；跨 ticket 架构、共享契约或高风险 PRD 再加一次 PRD 级终审。

## 7. 可观测：一条 trace

`apt trace <ticket>`（**尚未落地**，见 BACKLOG D3；CLI 当前对该子命令返回 rc=2 并给临时替代）：
ticket → worktree/branch → commits → review verdict → integration record → merge/push。
数据全部来自 git + artifacts 的事实，不靠人工台账；任一时刻可重建"这个 ticket 现在卡在哪一步"。

## 8. 演进规则

- 契约 `version` 单调递增；破坏性变更必须带迁移脚本（`apt-dir/scripts/migrate-NN.sh`）。
- 预算上调 = 在 PR 里同时给出"删掉/下沉了什么"，否则 CI 拒绝（棘轮）。
- CHANGELOG 只记"为什么变"，不重述 diff（diff 本身在 git 里）。
- 不引入外部 tracker / 数据库：事实源仍是 git + artifacts。
- 不为"看起来工程化"增加文档数量；不把流程细节塞回 SKILL.md。

### 外部方案吸收：已拒绝过的（2026-11-20/21 评审，理由仍然成立）

外部框架的提案原件已于 2026-12-08 清理（`attic/` 删除），结论留在这里——避免同一议题被反复提出：
| 被拒机制 | 理由 |
|---|---|
| 调度员自动验收（agy `/swarm`） | 协调者自行判定交付，会把"能跑"当"合格"；本仓的 PASS 必须能追溯到判据与证据，且实现与评审分离。 |
| `narrator` / UI 渲染层 | 本仓无可视化层，公告板即叙事；多一层渲染器只增维护面。 |
| 公告板反向覆盖 inbox | 板是索引、inbox 是事实源；反过来会让"谁真的收到活了"变得不可判定。 |
| `Tests are OPTIONAL`（spec-kit） | 测试是验收证据的唯一来源，可选即等于放弃证据链。 |
| `constitution` 当唯一权威（spec-kit） | 单一权威在本仓是 `apt_contract.yaml` + 执行门，不是一份不可机检的文档。 |

## 9. 落地状态看板

下表是**交付快照**，不是状态事实源；状态事实以契约、门 registry、BACKLOG 与 CHANGELOG 为准。状态只允许 `✅ 已落地` / `🚧 进行中` / `📋 未落地（已登记 BACKLOG）` 三种；
未落地项必须在 `apt-dir/harness/BACKLOG.md` 有对应条目（含判据），不允许"写了设计却无人跟踪"。

| # | 内容 | 状态 | 验收判据 / 备注 |
|---|---|---|---|
| P1 | 门拆分 + registry + 负控 | ✅ 已落地 | `checks/` 一门一文件 + `registry.yaml` + `check-all.sh` + `run-negative.sh`；`expect_token` + `inject_must_change` 防假绿 |
| P2 | 产物 schema 化 + 门校验 | 🚧 进行中 | 已落地 ticket、acceptance_criteria、verification_readiness、change_order、acceptance_disposition 及对应门；PRD/SPEC/REVIEW/HANDOFF/TEST-REPORT/RESEARCH 与证据重放待续，见 BACKLOG D1 |
| P3 | 闭包预算（must-read / on-demand）+ 条件加载 | ✅ 已落地 | `closure_budgets` 入库、`check-closure.sh` 进门与 CI；现行上限以 `closure_budgets` 为准 |
| P4 | 运行时边界单一出处 + 常驻闭包瘦身 | ✅ 已落地 | 五个被派发角色只保留一行运行时指针，细节集中在 `team/00-runtime-boundary.md`；dir/dm/am/testleader 闭包在预算内 |
| P5 | 确定性分层：硬规则 → 执行者 | ✅ 已落地 | `role_permissions` + A8 记账（无执行者计 debt）；只读面三侧引擎级白名单；debt 明细见 BACKLOG D2 |
| P7 | §7 `apt trace <ticket>` 生命周期可观测 | 📋 未落地（已登记 BACKLOG） | 无实现；见 BACKLOG D3，判据：`apt trace <ticket>` 可从 git + artifacts 重建 ticket 当前卡点（§7 为设计描述，BACKLOG/CHANGELOG 亦有提及） |
