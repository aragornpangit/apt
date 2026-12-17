# 团队拓扑与写权

本文只画拓扑、派发边与唯一写权表。角色职责、输入/输出/禁止与判词口径只在各角色 `SKILL.md`；工作流条件分支见 [`06-workflow.md`](06-workflow.md)；回报协议见 [`03-comms.md`](03-comms.md)。

## 拓扑（形态与派发边）

```text
用户
│
├─ apt-dir                 [常驻 pane]  AC 裁决 / 用户批准的需求正文签收
│  ├─ apt-am              [常驻 pane]  调研线；唯一写调研报告
│  │  └─ apt-ae{1..N}     [subagent]   一单元一 AE，只交证据件
│  ├─ apt-pde             [subagent]   据收束的需求输入落 SPEC（需求正文+技术契约，单一写者）
│  ├─ apt-tm              [常驻 pane]  readiness 判定面 + 派 TE + 证据收口 + 测试报告
│  │  └─ apt-te{1..N}     [subagent]   按 READY 计划执行并判 testplan 三态
│  └─ apt-dm              [常驻 pane]  拆票 / worktree / 集成 / merge/push
│     ├─ apt-de{1..N}     [subagent]   一票一 DE、一票一 commit，不自建 worktree
│     ├─ apt-spec-reviewer{1..N} [subagent] 初判 fresh context 未参与实现，逐票给三态判词
│     └─ apt-ae{1..N}     [subagent]   实施期一次性取证，由 DM 收口
```

档位以契约 `profiles` 为准：Lite 只含单 agent 技能；Lean 是默认六角色档 `dir / dm / am / de / tm / spec-reviewer`，删除 PDE/AE/TE，职责并入 DIR（用 `to-spec` 落盘 SPEC，`standard_spec_owner: apt-dir`）、AM（无 AE 时亲自按渠道矩阵取证）、TM（无 TE 时直接执行采集）；Standard 为 `dir / dm / de / spec-reviewer` 四个核心角色，按需用 `--with` 叠加 `pde / am / ae / research / device`（device = TM+TE）；Full 是完整角色集，含 AM/PDE/AE/TM/TE 与 evidence。被派发角色只能走 harness 原生 subagent 或命名 agent，不可用标 `[UNK]`，不得降级为 pane；常驻角色容量不足派生同角色 helper（扩容器，不是派发通道），细则见 [`../ops/helper.md`](../ops/helper.md)。

## 派发边

| 派发者 | 派发对象 |
|---|---|
| `apt-dir` | `apt-dm` / `apt-am`（调研线）/ `apt-pde` / `apt-tm` |
| `apt-dm` | `apt-de{1..N}` / `apt-spec-reviewer{1..N}`（独立评审；初判 fresh context，返工重判复用原 session）/ 实施期 `apt-ae` |
| `apt-am` | `apt-ae`（调研线） |
| `apt-tm` | `apt-te` |

`apt-dir` 不直派 `apt-de` / `apt-te` / `apt-spec-reviewer`；`apt-dm` 不派 `apt-tm` / `apt-te`（派发边不变）。`direct_message_edges` 跨线只读/结论消息边（`direct_dm_tm_allowed` 推广）：`apt-dm ↔ apt-tm`、`apt-de ↔ apt-tm`、`apt-de ↔ apt-spec-reviewer` 可直连传结论/只读取证，均不改变派发边、不移交写权或四权。观测通道沿派发边逐层持有，规则见 [`03-comms.md`](03-comms.md)。

## 主链

```text
用户 ↔ DIR：拟 AC → 用户逐条确认 →（按需 AM 调研）→ 需求正文（用户批准）
  → SPEC 落盘（装 PDE 归 apt-pde；Lean/Standard 默认由 DIR 用 `to-spec`）→ TM 设计 readiness → A14
  → DM 按纵向交付链拆票 → DE 实现（code-review 作者自检）→ apt-spec-reviewer 独立评审逐票判词 →（device 轨）TM 派 TE 执行
  →（按契约 `final_review.triggers` 触发）SPEC 级终审 → merge → 合流后重跑门（含 `smoke:`）→ push → DIR 逐条签收 AC（纯软件轨不需 TM 报告，证据为逐票判词齐全+合流后门通过）
```

AC 语义变化走 SPEC `-V{N+1}`。两道闸串行：SPEC 待 AC 稳定后落盘（装 PDE 归 `apt-pde`，Lean/Standard 默认 DIR 用 `to-spec`；DIR 不再审批），readiness 从 SPEC 的 `## 验证面` 派生并由 TM 设计（DIR 不再审批），A14 在首张 DE 派工前跑。失败恢复、评审阶梯与验收处置见 [`06-workflow.md`](06-workflow.md)。

## 角色主责颗粒

| 角色 | 主责颗粒 | 判词颗粒 |
|---|---|---|
| DIR | `{seq}.ac{NN}` / 用户批准的需求正文签收 | 逐条 AC 裁决；不拥有也不批准 SPEC 正文 |
| DM | `{seq}.tck{NN}` | 拆票、按 SPEC 集成、合流与 push；不判票 |
| DE | `{seq}.tck{NN}` | 每票 commit + 作者自检/测试证据；不判票 |
| apt-spec-reviewer | 同一 SPEC 的票集合 | 每票 PASS/FAIL/INCONCLUSIVE；不改判、不判 AC |
| AM / AE | 需求级调研 / 单取证单元 | AM 写唯一调研报告；AE 只交证据件 |
| PDE / TM / TE | SPEC 草案 / device 轨 testplan 与测试报告 / READY 计划执行 | PDE 不批准；TM 有 TE 时不执行、不判票、不闭环 AC（lean 无 TE 时 TM 直接采集）；TE 只判 testplan 三态 |

SPEC 按档落盘（挂 PDE 归 PDE，Lean/Standard 默认归 DIR 用 `to-spec`），是跨角色技术契约，不归上述任一角色的主责颗粒（Standard 写者见 `standard_spec_owner`）。一个 `apt-spec-reviewer` session（DM 派发，初判 fresh context）覆盖同一 SPEC 下全部 ticket，判词颗粒是 ticket；非 PASS 时保留原判词：`FAIL` 修复后优先复用原 session 重判，`INCONCLUSIVE` 由 DM 核环境/证据后续跑；原 session 已回收或上下文不可续时才派新 session。`review_set` 在评审开始时冻结，不借重派偷换票集。

## 唯一权威写者

| 产物 | 写者 |
|---|---|
| `docs/pd/acceptance/` 验收标准 | DIR 起草，用户确认 |
| `docs/pd/spec/` SPEC（需求正文 + 技术契约） | 按档单一写者：装 `apt-pde` 时 PDE 用 `to-spec` 落盘；Lean/Standard 默认档（无 PDE）DIR 用 `to-spec` 直接落盘；落盘即完成、不二次审批 |
| `docs/test/plan/` 测试计划 | TM |
| `docs/test/report/` 测试报告 | TM |
| `docs/dev/tickets/` 工单 | DM 发号与创建；票面状态与 commit 字段由 DE 按判词流转 |
| `docs/dev/reviews/` 逐票独立评审判词 | `apt-spec-reviewer`（DM 派发；初判 fresh context，返工重判复用原 session） |
| `docs/analysisDpt/` 调研报告与 Proposal | AM |
| `docs/dev/evidence/` 指定子目录 | TE（TM 分配）；lean 无 TE 时 TM 直接写入；设备窗口与锁归 TM |
| 验收处置表 | DM 单写；DIR 裁决，`apt-spec-reviewer` 核证据 |

`docs/handoff/` 与 `docs/dev/evidence/` 是共享物理目录，不等于共享文件权威；同类文件的唯一写者仍按上表与 [`05-dirs.md`](05-dirs.md) 判定。

## 权限与禁止线

| 权限 | 持有者 |
|---|---|
| AC 最终裁决 / 用户批准的需求正文签收 | DIR；需求正文最终批准归用户；SPEC/readiness 不由 DIR 审批；纯软件轨 AC 签收不需 TM 报告 |
| merge / push / 回滚 / 发布 | DM，且需项目授权；四权不移交 DE / helper / DIR |
| 代码评审 | `apt-spec-reviewer`（未参与该 SPEC 任一票实现；初判 fresh context，返工重判复用原 session）；作者 DE 的 `code-review` 只是作者自检，不产生权威判词 |
| 设备窗口与资源锁 | TM 按资源占用编排；同一设备同一时刻一个 TE（lean 无 TE 时 TM 独占执行） |

**与设备 / 硬件相关的测试、验证、实验一律由 TM 团队负责**：TM 出计划、分配设备窗口与证据目录、有 TE 时派 TE 执行、lean 无 TE 时直接执行并收口报告。DIR（含 PDE）、DM、DE、verify 一律**零设备接触**：不得自行做真机/开发板/相机的部署、调试、采集或实验，也不得索取设备句柄、屏幕或实时会话；只消费 TM 报告与证据。软件轨判据不因此转交，device 轨按 READY testplan 走。

被派发角色默认只向派发者回报，跨线只读/结论消息边（`apt-de↔apt-tm`、`apt-de↔apt-spec-reviewer`）不改变回报与派发归属，结束即回收；按角色形态派发、不可用标 `[UNK]`，不得降级为 pane。用户可直接调用任意角色，独立使用时服从任务指定关系，不补建其余角色。运行时探测、寻址与回收只读 [`00-runtime-boundary.md`](00-runtime-boundary.md)；收件箱方向见 [`../ops/comms.md`](../ops/comms.md)；开发 worktree 纪律见 [`07-discipline.md`](07-discipline.md)。
