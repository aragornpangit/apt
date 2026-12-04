# APT 设计（从 AI 软件工程角度重述）

> 本文是**设计**，不是现状说明。现状以 `apt-dir/apt_contract.yaml` 与 `apt-dir/team/` 为准。
> 版本 1 · 2026-11-21（2026-11-26 校订：测试线移出、七角色、门数；2026-12-02 校订：三档模型、默认 Standard 四角色）· 依据：`apt-dir/apt_contract.yaml`（版本与角色清单）、`apt-dir/checks/`（门脚本 + `registry.yaml`）、`apt-lite` SKILL.md。数字不在此处固定，按下方口径实测。
> **本文里的枚举数字会过期**：以 `ls apt-dir/checks/*.sh`、`check-closure.sh --verbose`、`scripts/run-capability-evals.sh` 的实测输出为准，别引用本文数字当证据。

## 0. 三条设计立场

1. **AI 团队的瓶颈是上下文与证据，不是文档产量。** 文档越多不等于越可控；能被机器判的规则一旦只写在散文里，就一定会漂移。
2. **契约 ⊃ 门 ⊃ 文档。** 任何规则只有三种合法归属：契约里可机读、门里可执行、或纯解释性文字。解释性文字不得成为唯一载体。
3. **产物 = 接口。** 一次交付的边界由产物定义，产物由 schema 定义，schema 由门校验；没有可重放证据的产物视为未完成。

## 1. 分层

```
┌ 契约层  apt_contract.yaml          谁能做什么、产物落哪、阈值多少   （唯一事实源）
├ 门层    checks/<id>.sh + registry   把契约变成可执行判定 + 负控
├ 角色层  7 × SKILL.md + 条件加载文档  只装当前阶段需要的上下文
└ 适配层  harness_matrix.yaml + ops/   平台差异只在这两层出现
```

约束：上层不得推翻下层；下层不得复制上层的规则文本（只能引用 id）。

## 2. 角色形态：常驻 3 + 子代理 4（与契约一致，不改拓扑）

实际运行环境是 **orca / herdr 的 pane + harness 原生 subagent**，形态划分已写进契约并受门校验：

| 形态 | 角色 | 契约字段 | 运行事实 |
|---|---|---|---|
| 常驻 pane（人开、长期在线） | `dir` / `dm` / `am` | `kind: pane, pane: true, dispatch: pane` | 一个角色一个 pane，pane 标题 = 角色名；3 个 pane 常驻 |
| 子代理（派发即生、只回报派发者） | `pde` / `de` / `ae` / `reviewer` | `kind: agent, pane: false, dispatch: subagent`，`run_id: apt-<role>{n}` | 禁 `orca terminal create` / `herdr pane create` / `agent launch`；结束即回收 |

设计判据（本仓已执行，设计只负责守住它）：**形态由「是否持有跨任务状态」决定，不由平台能力决定**——dir 持授权、dm 持 merge/push 权与集成 worktree、am 持调研线编排，故必须常驻；pde/de/ae/reviewer 是单任务执行者，故只能是子代理。

2026-12-02：三档模型（契约 `profiles`）把**默认面**收窄为 `standard`（dir/dm/de/reviewer）；am/pde/ae 与调研、issue、handoff 按需升 Full，`apt-lite` 是单 agent 档、不参与本拓扑。上表的 3 常驻 + 4 子代理是 Full 的全集。

2026-11-26 用户裁定：原测试线（`tm` 常驻 + `te` 子代理）整体移出——两者既不再常驻也不参与主链，验收统一由 DM 另派未参与实现的 `apt-reviewer` 按 ticket 判据完成；历史件收在 `attic/2026-11-26-tm-te-attic/`，残留字样由 A8b 门把关。

因此本设计的重点不是改拓扑，而是**按形态分配上下文预算**（见 §5）：常驻 pane 的上下文会被长期占用，必须最紧；子代理每次派发重载，可以松一档，但必须有上限。

## 2.1 审计发现（2026-11-21，基于上面的真实拓扑复核）

| # | 发现 | 影响 | 处置 |
|---|---|---|---|
| F1 | 本文件 v1 把形态写反（de/reviewer 设为常驻、am 设为按需） | 与契约 `skills.dispatch` 直接冲突，按它执行会导致被派发角色无法按子代理派发 | **已修正**（本节） |
| F2 | 3 个常驻角色正文都写了「禁 terminal create / pane create」；4 个子代理角色正文**一次都没写**自己是子代理、不得自我派生 pane | 子代理（尤其 de/reviewer）可能自行派生 pane，破坏「一个常驻角色一个 pane」 | ✅ 已落地（2026-11-22 复核：4 份子代理 SKILL.md 均含「形态：子代理…不建 pane」自述；原 5 份含已移出的 te） |
| F3 | 闭包统计把「仅路径引用」当成必读 | am 实测 1005 行里有 674 行是 REA 的**回退路径**，不是必读；误判会把预算定歪 | 指标改两档：`must-read`（必读文档）与 `on-demand`（只出现路径） |
| F4 | am（常驻）是最大单点上下文：必读 331 行 + 674 行 REA 回退路径 | 常驻 pane 长期占着最肥的引用 | ✅ 已解：REA 归 AE 且标 on-demand（am 不再引用），am must-read 1005→331→143 |

## 3. 产物契约（schema 化）

七类产物，每类一个 schema 文件 `apt-dir/artifacts/<type>.schema.yaml`：

| 产物 | 权威写者 | 必备证据块 |
|---|---|---|
| PRD | dir（用户批准版本） | 批准时间 + 版本号 |
| SPEC | pde → dir 批准 | 可测判据 id 列表 |
| TICKET | dm | 文件边界 + 判据 + `review_commit` |
| REVIEW | reviewer（非实现者） | 门读数 + `git show --stat` |
| HANDOFF(integration) | dm 单写 / reviewer 只读 | 完整 `merge_commit` + `status: READY` |
| TEST-REPORT | reviewer（按 ticket 判据实跑） | 实跑 SHA + 命令 + 退出码 + 计数 |
| RESEARCH | am（ae 供证据） | 来源/复现命令 + `[OBS]/[INF]/[UNK]` 分级 |

每条 schema 字段三分类：**标识**（seq/version/上级引用）、**内容**（业务字段）、**证据**（`cmd`/`exit`/`sha`）。
门职责：按 schema 校验必填 + 重放证据块一次（重放失败 = 产物无效）。
产物位置仍按项目约定（见 `team/05-dirs.md` 的可选布局），schema 不管路径，只管形状。

## 4. 门架构：单体 → registry

改造前现状（2026-11-21）：`check-apt.sh` 1228 行、20 个标签（A1…A6m）、无 registry、无负控样本，任何新增都只能继续往里塞。

目标形态：

```
apt-dir/checks/
  registry.yaml          # id → 描述 / 级别(block|warn) / 适用对象 / 负控样本
  A1_skills_layout.sh
  A6f_role_skills.sh
  ...
bash apt-dir/scripts/apt.sh check --id A6f .   # 单跑一道门（--id 已落地，2026-12-03）
bash apt-dir/scripts/apt.sh check .            # 全量（CI 入口；默认即 --all，保持退出码语义）
# 负控自检：bash apt-dir/checks/run-negative.sh（独立入口，不属于 check 子命令）
```

> 2026-12-03 补记：`apt` 薄 CLI（`apt-dir/scripts/apt.sh`）已落地 `check` / `init` / `install`
> 三个子命令的路由；`trace` 仍是设计项（BACKLOG D3），调用时明确 rc=2 并给临时替代手段，
> 不伪造「查不到即完成」。上表按实际实现收窄，不再把未落地的 `--negative` 写成可用。

硬规则：
- 每个 check **必须**声明 `negative`：注入一个违规样本，必须变红；无负控的 check 视为未实现。
- `block` 级 check 变红即阻断；`warn` 只出报告，但必须在 registry 里写明"为什么可以是 warn"。
- 新增 check 必须在同一 PR 里附一条负控运行记录。
- `check-apt.sh` 保留为薄壳入口（向后兼容），不再承接新逻辑。

## 5. 上下文经济：按形态的双预算 + 棘轮

现状只有 `skill_budgets`（按字节，现 3000–5000 B），且一路只涨：`apt-am` 4150→4500→4800→5000、`apt-dm` 4500→4700、`apt-ae` 3000→3400（历史涨幅详见 CHANGELOG）；预算没有下降通道，等于没有预算。而且它只管 SKILL.md，不管**引用闭包**——真正的加载成本在闭包里。

改成**双档预算**（`closure_budgets`，单位=must-read 行数）：

| 形态 | 角色 | must-read 上限 | 现状（修正后） |
|---|---|---|---|
| 常驻 pane | dir / dm / am | **≤ 320 行**（`closure_budgets.pane_max`） | 以 `check-closure.sh --verbose` 实测为准 |
| 子代理 | ae / de / pde / reviewer | ≤ 600 行（`subagent_max`） | 同上 |

配套规则：
1. `skill_budgets`（SKILL.md 字节）**冻结当前值**，只允许「删同等额度才可上调」（棘轮）。
2. 闭包按 **must-read / on-demand** 两档统计：只以路径形式出现（"需要时读 Y"）的文档不计入 must-read，但必须能被门识别为 on-demand。
3. 常驻 pane 超标只能靠**条件加载**解决，不能调大预算：分支文档移出主链路，SKILL.md 留一行路由。当前无超标项（pane 上限 320，以 `check-closure.sh --verbose` 为准）。

## 6. 证据经济

- 每个产物必须有 1 个**可重放块**：命令、退出码、SHA 三元组。
- 门负责重放一次并记录；不可重放 = 未完成，不得标 DONE。
- 报告口径统一为"结论 + 证据路径/SHA + 残余"，禁止只写"已完成"。

## 7. 可观测：一条 trace

`apt trace <ticket>`（**尚未落地**，见 BACKLOG D3；CLI 当前对该子命令返回 rc=2 并给临时替代）：
ticket → worktree/branch → commits → review verdict → handoff → merge/push。
数据全部来自 git + artifacts 的事实，不靠人工台账；任一时刻可重建"这个 ticket 现在卡在哪一步"。

## 8. 演进规则

- 契约 `version` 单调递增；破坏性变更必须带迁移脚本（`apt-dir/scripts/migrate-NN.sh`）。
- 预算上调 = 在 PR 里同时给出"删掉/下沉了什么"，否则 CI 拒绝（棘轮）。
- CHANGELOG 只记"为什么变"，不重述 diff（diff 本身在 git 里）。

## 9. 落地状态看板

下表是各项设计的**唯一状态源**。状态只允许 `✅ 已落地` / `🚧 进行中` / `📋 未落地（已登记 BACKLOG）` 三种；
未落地项必须在 `apt-dir/harness/BACKLOG.md` 有对应条目（含判据），不允许"写了设计却无人跟踪"。

> **枚举数字会过期**：以 `ls apt-dir/checks/*.sh`、`check-closure.sh --verbose`、`scripts/run-capability-evals.sh` 的实测输出为准，别引用本文数字当证据。

| # | 内容 | 状态 | 验收判据 / 备注 |
|---|---|---|---|
| P1 | 门拆分 + registry + 负控 | ✅ 已落地 | 1228 行单体 → `checks/` 分节 + `registry.yaml` + `check-all.sh` + `run-negative.sh`；`expect_token` + `inject_must_change` 防假绿 |
| P2 | 七类产物 schema 化 + 门校验 | 🚧 进行中 | 2026-12-03：ticket 类已落地（`artifacts/ticket.schema.yaml` + A12 真读产物门 + 能力评测语料）；其余六类待续，见 BACKLOG D1，判据：每类 schema 齐备 + 删必填字段必须红 |
| P3 | 闭包预算（must-read / on-demand）+ 条件加载 | ✅ 已落地 | `closure_budgets` 入库、`check-closure.sh` 进门与 CI；现行上限以 `closure_budgets` 为准（本文历史数字 350 已过期） |
| P4 | 子代理形态自述 + 常驻闭包瘦身 | ✅ 已落地 | 4 份活跃子代理 SKILL.md 各含「我是子代理、不得派生 pane」自述；dir/dm 闭包回落至预算内（原 5 份含已移出的 te） |
| P5 | 确定性分层：硬规则 → 执行者 | ✅ 已落地 | `role_permissions` + A8 记账（无执行者计 debt）；只读面三侧引擎级白名单；debt 明细见 BACKLOG D2 |
| P6 | §3 产物 schema / 字段校验 | 🚧 进行中 | 与 P2 同一件事（§3 是设计描述），跟踪项合并到 D1；ticket 类已落地，其余待续 |
| P7 | §7 `apt trace <ticket>` 生命周期可观测 | 📋 未落地（已登记 BACKLOG） | 无实现；见 BACKLOG D3，判据：`apt trace <ticket>` 可从 git + artifacts 重建 ticket 当前卡点（§7 为设计描述，BACKLOG/CHANGELOG 亦有提及） |

## 10. 演进规则

- 不引入外部 tracker / 数据库：事实源仍是 git + artifacts。
- 不为了"看起来工程化"增加文档数量；本章程之外的文档一律进 `attic/` 或按需 references。
- 不让 SKILL.md 承担流程细节；细节只在 schema、门和条件加载文档里。
