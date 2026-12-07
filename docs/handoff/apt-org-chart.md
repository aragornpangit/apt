# APT 组织图（按当前契约）

> 来源：`apt-dir/team.md`、`apt-dir/team/01-org.md`、`apt-dir/team/00-runtime-boundary.md`、
> `apt-dir/apt_contract.yaml` 的 `skills`、`profiles`、`artifact_owners` 与 `workflow_contract`。
> 本图只是可视化索引，不是新规则；冲突时以上述单一出处为准。

## 1. 角色形态

```text
用户
│
├─ apt-dir                 [常驻 pane]  需求、AC、PRD、SPEC 裁决
│  ├─ apt-am              [常驻 pane]  按需调研；唯一写调研报告
│  │  └─ apt-ae{1..N}     [subagent]   一单元一 AE，只交证据
│  ├─ apt-pde             [subagent]   仅凭用户已批准 PRD 起草 SPEC
│  ├─ apt-testleader      [常驻 pane]  验证就绪设计 + 派 TE + 证据收口 + 测试报告
│  │  └─ apt-te{1..N}     [subagent]   Full/device（或已有 READY plan 的 te）；按计划执行并判 testplan 三态
│  └─ apt-dm              [常驻 pane]  拆票、worktree、验收编排、merge/push/回滚/发布
│     ├─ apt-de{1..N}     [subagent]   一票一 DE，不跨票
│     ├─ apt-reviewer{1..N} [subagent] 未参与实现者逐票判 PASS/FAIL/INCONCLUSIVE
│     └─ apt-ae{1..N}     [subagent]   实施期一次性取证
```

档位以契约 `profiles` 为准：Standard 默认安装 `dir / dm / testleader / de / reviewer`，其余角色按需；
Full 展开需求、调研与 TE 执行，并含 evidence。

## 2. 主链

```text
需求 seq
  → DIR 拟 acceptance_criteria
  → 用户逐条确认 AC
  →（按需 AM 调研）
  → DIR 拟引用确认件的 PRD → A16 → 用户批准 PRD
  → PDE 起草 SPEC → DIR 批准 SPEC
  → DIR 派 testleader（常驻 TL）产出 readiness matrix → DIR 批准 → A14
  → DM 按纵向交付链拆票
  → DE 实现 → reviewer 逐票验收 → PRD 级终审
  →（device 轨）TL 派 TE 按 READY 计划执行
  → DM merge/push
```

首张 DE 开工后 AC 冻结；后续 AC、PRD 或 SPEC 语义变化必须经 APPROVED change-order 并由 A15 放行。
TE 只执行，不设计、不改计划/产品代码/断言；它对 testplan 给 `PASS/FAIL/INCONCLUSIVE`，ticket/AC 判词仍归 reviewer 与 DIR。

## 3. 唯一权威写者

| 产物 | 写者 |
|---|---|
| `docs/pd/acceptance/` 验收标准 | DIR 起草，用户确认 |
| `docs/pd/prd/` PRD | DIR |
| `docs/pd/spec/` SPEC | PDE |
| `docs/test/plan/` 测试计划（一份 YAML 两节：readiness 判定面 + plan 用例表） | testleader |
| `docs/test/report/` 测试报告 | testleader |
| `docs/dev/changes/` 变更单 | testleader 起草，DIR 批准 |
| `docs/dev/tickets/` 工单 | DM |
| `docs/analyst/` 调研报告与 Proposal | AM |
| `docs/dev/evidence/` 指定子目录 | TE（TL 分配子目录）；设备窗口与锁归 DM |
| integration record | DM |
| 验收处置表（条件件） | DM 单写；DIR 裁决，reviewer 核证据 |

`docs/handoff/` 与 `docs/dev/evidence/` 是共享物理目录，不等于共享文件权威；同类文件的唯一写者仍按上表与
[`../apt-dir/team/05-dirs.md`](../../apt-dir/team/05-dirs.md) 判定。角色续接件由该角色自己写。

## 4. 权限与禁止线

| 权限 | 持有者 |
|---|---|
| AC、PRD、SPEC 裁决 | DIR；PRD 与 AC 的最终确认/批准归用户 |
| merge、push、回滚、发布 | DM，且需项目授权 |
| 代码评审 | reviewer，且不得评审自己参与的票 |
| 设备窗口与资源锁 | TL 按资源占用编排（TL 归 DIR，DM 不参与测试线） |

- DIR 不得直派 `apt-de` / `apt-reviewer` / `apt-te`；开发线（DE / reviewer）派发权只属 DM。测试线相反：DIR 派常驻 `apt-testleader`，TL 自主派 `apt-te`，DM 不派 TL、不直连 TL。
- 五个被派发角色一律走 harness 原生 subagent 或命名 agent；不可用标 `[UNK]`，不得降级为 pane。
- 子代理只向派发者回报；观测通道、句柄与回收责任都沿派生关系归属。
- 不恢复 TM 测试经理层级；测试线编排并入常驻 TL。TE 属于 Full 内置或 Standard 的 `device` add-on；已有 READY plan 时也可只加 `te`。由 TL 派发，没有下级 agent。

运行时探测、平台寻址与回收方式只读
[`apt-dir/team/00-runtime-boundary.md`](../../apt-dir/team/00-runtime-boundary.md)，本图不复述。

## 5. 维护

拓扑改动落在 `apt-dir/team/01-org.md`、`apt-dir/team.md`、契约 `skills` / `profiles` /
`artifact_owners` / `workflow_contract`，本图随其同步。改完运行：

```bash
APT_SKILLS_DIR="$PWD" bash apt-dir/scripts/check-apt.sh "$PWD"
```
