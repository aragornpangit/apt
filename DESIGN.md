# APDT 设计（从 AI 软件工程角度重述）

> 本文是**设计**，不是现状说明。现状以 `apdt-dir/apdt_contract.yaml` 与 `apdt-dir/team/` 为准。
> 版本 1 · 2026-11-21 · 依据：契约 7.0.3、`check-apdt.sh`（1228 行 / 20 个门标签 A1–A6m）、九角色 SKILL.md（25–32 行 / 闭包 216–1005 行）。

## 0. 三条设计立场

1. **AI 团队的瓶颈是上下文与证据，不是文档产量。** 文档越多不等于越可控；能被机器判的规则一旦只写在散文里，就一定会漂移。
2. **契约 ⊃ 门 ⊃ 文档。** 任何规则只有三种合法归属：契约里可机读、门里可执行、或纯解释性文字。解释性文字不得成为唯一载体。
3. **产物 = 接口。** 一次交付的边界由产物定义，产物由 schema 定义，schema 由门校验；没有可重放证据的产物视为未完成。

## 1. 分层

```
┌ 契约层  apdt_contract.yaml          谁能做什么、产物落哪、阈值多少   （唯一事实源）
├ 门层    checks/<id>.sh + registry   把契约变成可执行判定 + 负控
├ 角色层  9 × SKILL.md + 条件加载文档  只装当前阶段需要的上下文
└ 适配层  harness_matrix.yaml + ops/   平台差异只在这两层出现
```

约束：上层不得推翻下层；下层不得复制上层的规则文本（只能引用 id）。

## 2. 角色：常驻 4 + 按需 5（能力包）

现状 9 个角色是**职位模型**，每个都要常驻上下文与 pane。改为 **2 类**：

| 类别 | 角色 | 形态 | 理由 |
|---|---|---|---|
| 常驻（有状态、跨任务） | `dir` / `dm` / `de` / `reviewer` | 常驻 pane，各 1 | 决议、集成、实现、独立评审都需跨任务记忆 |
| 按需（一次性、有明确退出） | `am` / `ae` / `pde` / `tm` / `te` | 子代理或临时 pane，退出即卸载 | 只服务单条流程线，常驻只增加上下文噪声 |

判据：常驻角色 = 会持有跨任务状态（授权、merge 权、被审实现）；其余一律按需。
落地方式：把按需角色改写成 **流程线能力包**（line packs）——`research-line`（am+ae）、`define-line`（pde）、`test-line`（tm+te），由 `dir` 按任务形态挂载，挂载即加载其 SKILL.md，卸载即结束。

## 3. 产物契约（schema 化）

七类产物，每类一个 schema 文件 `apdt-dir/artifacts/<type>.schema.yaml`：

| 产物 | 权威写者 | 必备证据块 |
|---|---|---|
| PRD | dir（用户批准版本） | 批准时间 + 版本号 |
| SPEC | pde → dir 批准 | 可测判据 id 列表 |
| TICKET | dm | 文件边界 + 判据 + `review_commit` |
| REVIEW | reviewer（非实现者） | 门读数 + `git show --stat` |
| HANDOFF(integration) | dm 单写 / tm 只读 | 完整 `merge_commit` + `status: READY` |
| TEST-REPORT | tm | 实跑 SHA + 命令 + 退出码 + 计数 |
| RESEARCH | am（ae 供证据） | 来源/复现命令 + `[OBS]/[INF]/[UNK]` 分级 |

每条 schema 字段三分类：**标识**（seq/version/上级引用）、**内容**（业务字段）、**证据**（`cmd`/`exit`/`sha`）。
门职责：按 schema 校验必填 + 重放证据块一次（重放失败 = 产物无效）。
产物位置仍按项目约定（见 `team/05-dirs.md` 的可选布局），schema 不管路径，只管形状。

## 4. 门架构：单体 → registry

现状：`check-apdt.sh` 1228 行、20 个标签（A1…A6m）、无 registry、无负控样本，任何新增都只能继续往里塞。

目标形态：

```
apdt-dir/checks/
  registry.yaml          # id → 描述 / 级别(block|warn) / 适用对象 / 负控样本
  A1_skills_layout.sh
  A6f_role_skills.sh
  ...
apdt check --id A6f --negative   # 单跑 + 负控自检
apdt check --all                 # CI 入口（保持现有退出码语义）
```

硬规则：
- 每个 check **必须**声明 `negative`：注入一个违规样本，必须变红；无负控的 check 视为未实现。
- `block` 级 check 变红即阻断；`warn` 只出报告，但必须在 registry 里写明"为什么可以是 warn"。
- 新增 check 必须在同一 PR 里附一条负控运行记录。
- `check-apdt.sh` 保留为薄壳入口（向后兼容），不再承接新逻辑。

## 5. 上下文经济：双预算

现状只有 `skill_budgets`（按字节，2800–4800 B），且一路只涨：`dir 4500→4700`、`dm 4700→4800`、`reviewer` 的注释写明"再挤就超预算"。预算没有下降通道，等于没有预算。

改成**双预算 + 棘轮**：

1. `skill_budgets`（SKILL.md 字节，现有）：**冻结当前值**，只允许"删同等额度才可上调"。
2. `closure_budgets`（引用闭包行数，新增）：每角色 ≤ 250 行。实测超标项：`apdt-ae` 962、`apdt-am` 1005（主因是链入 REA `SKILL.md` 674 行）。
3. 超标只能靠**条件加载**解决，不能靠调大预算：把"逆向取证"这类分支文档从主链路移出，写进 SKILL.md 的一行路由（"需要 X 时读 Y"），由门检查主链路闭包。

## 6. 证据经济

- 每个产物必须有 1 个**可重放块**：命令、退出码、SHA 三元组。
- 门负责重放一次并记录；不可重放 = 未完成，不得标 DONE。
- 报告口径统一为"结论 + 证据路径/SHA + 残余"，禁止只写"已完成"。

## 7. 可观测：一条 trace

`apdt trace <ticket>`：ticket → worktree/branch → commits → review verdict → handoff → test report → merge/push。
数据全部来自 git + artifacts 的事实，不靠人工台账；任一时刻可重建"这个 ticket 现在卡在哪一步"。

## 8. 演进规则

- 契约 `version` 单调递增；破坏性变更必须带迁移脚本（`apdt-dir/scripts/migrate-NN.sh`）。
- 预算上调 = 在 PR 里同时给出"删掉/下沉了什么"，否则 CI 拒绝（棘轮）。
- CHANGELOG 只记"为什么变"，不重述 diff（diff 本身在 git 里）。

## 9. 落地顺序（四个可独立验收的 PR）

| # | 内容 | 验收判据 | 风险 |
|---|---|---|---|
| P1 | 门拆分 + registry + 负控 | `apdt check --all` 与旧 `check-apdt.sh` 输出集合一致；每个 check 有负控运行记录 | 低（语义不变） |
| P2 | 七类产物 schema 化 + 门校验 | 现有 3 个真实产物通过；故意删一个必填字段必须红 | 中（需补齐历史产物字段） |
| P3 | 闭包预算 + 条件加载 | 9 个角色闭包 ≤250 行；REA/optional-skills/07b 改为条件读 | 低（只动路由） |
| P4 | 角色 4+5 化（能力包） | 常驻 pane 从 3–4 降到 2–3；按需角色可挂载/卸载并留痕 | 高（动拓扑，需要一次真实任务试跑） |

## 10. 明确不做

- 不引入外部 tracker / 数据库：事实源仍是 git + artifacts。
- 不为了"看起来工程化"增加文档数量；本章程之外的文档一律进 `attic/` 或按需 references。
- 不让 SKILL.md 承担流程细节；细节只在 schema、门和条件加载文档里。
