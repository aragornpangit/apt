# APT 组织图（v7.8.0；默认 Standard，Full 展开为 7 角色）

> 来源：`apt-dir/team.md`（原则 1–10）、`apt-dir/team/01-org.md`、`apt-dir/team/00-runtime-boundary.md`、
> `apt-dir/apt_contract.yaml`（`skills:` 的 `pane` / `dispatch` 字段）。
> 本图不是新规则，只是把上述单一出处可视化；冲突时以上述文件为准。
> 角色是**可组合能力**，不是固定编制：可单人使用、可裁剪、可不补建其余角色。
> 默认档 Standard 只启用 `dir / dm / de / reviewer`；`am` / `ae` / `pde` 与调研、issue、handoff 按需升 Full；`lite` 是单 agent 档（`apt-lite`），不参与本图角色编排。

## 1. 指挥线（谁派谁）

```text
用户  ← PRD 唯一批准人 / 最终签收
│
└─ apt-dir            [常驻 pane]  裁决权：需求、PRD、批 SPEC、跨域冲突
   │
   ├─ apt-am          [常驻 pane]  按需派（不确定性存在时才起调研）
   │  └─ apt-ae{1..N} [subagent]   ×N 并行，一单元一 AE → 只交证据件
   │
   ├─ apt-pde         [subagent]   仅凭「用户已批准的那一版 PRD」→ to-spec
   │
   └─ apt-dm          [常驻 pane]  提交权：拆票 / worktree / merge·push / 回收
      │
      ├─ apt-de{1..N}       [subagent]  一票一个 DE，做完即退，不跨票
      ├─ apt-reviewer{1..N} [subagent]  未参与该票实现者
      └─ apt-ae{1..N}       [subagent]  实施期调研（2026-11-26 用户裁定）
```

## 2. 流转线与唯一写者

```text
[调研]  apt-am ──派──> apt-ae×N ──证据──> apt-am ──唯一报告(含 Proposal)──> docs/analyst/
                                                    │
[产品]                                              ▼
        apt-dir ──拟 PRD──> docs/pd/prd/ ──用户显式批准──> apt-pde ──SPEC──> docs/pd/spec/
                                                    │
                                             apt-dir 批准
                                                    ▼
[开发]  apt-dm ──to-tickets──> docs/dev/tickets/ ──worktree.sh add──> .worktrees/<ticket>
           │                                                              │
           ├──派──> apt-de ──commit──> apt/<ticket> 分支 <────────────────┘
           ├──派──> apt-reviewer ──逐项 PASS/FAIL──> 回 DM
           └──merge/push──> 主分支 + issue→DONE + docs/handoff/{seq}-integration-*.md
```

产物写者互斥：`docs/pd/prd`→DIR · `docs/pd/spec`→PDE · `docs/dev/tickets`→DM ·
`docs/analyst`→AM · `docs/dev/analyst`（工单期调研）→DM 收口。

## 3. 权限分立

| 权限 | 持有者 | 不可移交对象 |
|---|---|---|
| merge / push / 回滚 / 发布 | **apt-dm** | DIR、DE、reviewer、AM、helper |
| 代码评审 | **apt-reviewer**（非实现者） | 实现该票的 DE |
| 需求 / SPEC 裁决 | **apt-dir** | DM、PDE |
| PRD 批准 | **用户** | DIR（只能拟制） |

## 4. 禁止线

- **横向直连**：任何两个角色之间不得互派、越级、跨部门直连；跨域冲突只能回共同协调者。
- **越级派发**：`apt-dir` ✗→ `apt-de` / `apt-reviewer`（2026-11-28 收紧，开发线派发权只属 DM）。
  由 `apt-dir/checks/16-a6i-workflow.sh` 做文本门审计；越权直派的产物不得作为交付证据。
- **观测越级**：DIR 不得索取/读取 `apt-de` / `apt-ae` / `apt-reviewer` 的 pane 句柄与屏幕，
  只收 commit SHA、diff、测试输出、证据路径。
- **建 pane 越权**：`apt-pde` / `apt-de` / `apt-ae` / `apt-reviewer` 一律 subagent，
  禁 `orca terminal create` / `orca agent launch` / `herdr pane create`。
- **已撤销**：TM / TE 测试线（2026-11-26 整体移出，历史件在 `attic/2026-11-26-tm-te-attic/`），
  任何「派测试线角色」的说法都属旧结构。

## 5. 两轴（运行平台 ≠ harness）

- harness（承载 agent 的 CLI）：由 `apt-dir/scripts/harness-detect.sh` 判定，
  清单以 `apt-dir/harness_matrix.yaml` 的 `harnesses:` 为准。
- 运行平台（承载 harness 的环境）：由 `apt-dir/scripts/runtime-detect.sh` 判定，
  清单以 `runtimes:` / `ades:` 为准。
- 判定不出即标 `[UNK]` 回报派发者，不猜默认值、不降级。

## 6. 维护

- 拓扑改动落在 `apt-dir/team/01-org.md` / `team.md` 原则 8 与契约 `skills:`，
  本图随其同步；改完跑 `bash apt-dir/scripts/check-apt.sh <项目根>`（维护仓用 `APT_SKILLS_DIR="$PWD"`）。
- 本文件不属于角色产物目录，不参与 `workflow_contract.artifact_owners` 的唯一写者判定。
