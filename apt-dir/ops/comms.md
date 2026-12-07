# 可选：APT 收件箱通信

启用文件收件箱时，正文写文件；门铃按当前运行平台走：herdr 用 `herdr pane list | jq` 现查 `label → pane_id`（`lib-apt.sh` 的 `apt_pane_by_label`），Orca 用 `orca-resolve.sh` 按 paneTitle(+可选 worktree) 现查当次 handle。两者都**每次发送前现查、只本次有效、不缓存**，撞名/缺失即停；Orca 身份连续性另验 `orcaSessionId` 与 places（见 [`../harness/orca.md`](../harness/orca.md)），herdr 细节见 [`runtime.md`](runtime.md)。派发只走 harness 原生 subagent，普通子代理使用原生返回通道，不必建立收件箱。

## 完整团队模式的允许方向

| 发送方 | 收件方 |
|---|---|
| `apt-dir` | `apt-dm` / `apt-am` |
| `apt-dm` / `apt-am` | `apt-dir` |
| `apt-dm` | `apt-testplanner` |
| `apt-testplanner` | `apt-dm` / `apt-dir`（单向报告） |
| `{角色}-helper` | 本体（单向，无门铃） |

`apt-dir` 安排 `apt-pde` 定稿 SPEC；TM 不恢复。`apt-dm` 先派 `apt-testplanner`（自 2026-12-07 起是常驻 pane，简称 TP）做验证就绪规划，再按纵向交付链派 `apt-de`；TP 在开发线 DONE 后自主派 `apt-te` 执行（Full 内置，Standard 用 `device` add-on，已有 READY plan 时也可只加 `te`）。**TP 有收件箱、TE 没有**：接收件箱的角色见上表 `apt-dm ↔ apt-testplanner` 与 `apt-testplanner → apt-dir`，TE 走 TP 的原生返回通道。`apt-dir → apt-dm` 是允许方向。**DM → AE 不走收件箱**：DM 汇总整合并管理其生命周期。

**`apt-testplanner → apt-dir` 是单向报告通道（2026-12-07 用户裁定 B）**：TP 递测试报告路径、缺口票号与 AC 闭环证据给 DIR，因为 `{seq}.ac{NN}` 的终态裁决归 DIR，而 TP 的输入（CONFIRMED AC、批准 PRD/SPEC、批准 readiness）也全在 DIR 手上——让 DM 逐份转呈等于让 DM 转发自己不看的东西。**反向不开放**：`apt-dir → apt-testplanner` 仍被拒（DIR 不指挥 TP，派发权只在 DM）。该通道只递产物路径与结论，不构成汇报线变更——TP 的派发者仍是 DM，观测通道仍按下文由 DM 持有。

`send-msg.sh` 是该可选拓扑的方向白名单实现；非法方向返回 2 且不写消息。独立角色或裁剪后的拓扑由项目消息机制定义，不套用此表；但 `team.md` 原则 7 的互连、越级、跨部门直连禁令始终生效，不因拓扑裁剪而豁免。

**句柄与屏幕同受方向约束**：上表管消息，同样管观测 —— 下级 pane / terminal 句柄只归其派发者，不向上转交、不被越级索取。`apt-dir` 要看开发、调研或测试进展，收的是 `apt-dm` / `apt-am` 回报里的产物（commit SHA、diff、测试输出、报告路径），不是 `apt-de` / `apt-ae` 的实时屏幕。DM 派出的 AE 句柄归 DM，AM 派出的归 AM；两者都不得向上转交。

## 写消息

路径为 `inbox/<收件角色>/{seq}-{方向}-{slug}-{YYMMDD}T{HHMM}.md`。

- `{seq}` 至少三位零填充，超过 999 后继续自然增长；`.seq` 保存无前导零的十进制高水位。
- 取号为现有消息、`.doing/` 和 `.seq` 的最大值加一，序列不得重用。
- **只能走脚本落盘**：手写文件名不动 `.seq`、也不看 `.doing/`，必然撞号（BCR/PRD-016 6 天 29 组重号）。A18 `apt-dir/checks/37-a18-inbox-seq.sh` 用 SEQ-DUP / SEQ-HIGHWATER / SEQ-DIRECTION 三条判据把这种手写抓出来。
- slug 简明可读；正文包含摘要、相关路径、请求动作、产物和回报要求。

```bash
bash apt-dir/scripts/send-msg.sh <收件角色> <自己> <slug> <正文文件> --worktree <路径|path:绝对路径>
```

`--worktree` **必需**（2026-11-26 用户裁定）：缺省即 exit 2 且不落盘，避免同一角色名在多 worktree 下解析到错误 pane；正文文件不可读或为空同样 exit 2。门铃按当前平台现解析目标（herdr `label → pane_id`、Orca `paneTitle → handle`），不长期缓存。目标阻塞时保留消息并请用户处理，不重复投递。

## 三态与回报

1. `msg-take.sh` 将未读消息移入 `.doing/`。
2. 从 `.doing/` 读取并处理。
3. `msg-done.sh` 在收口后删除处理中消息。

超时、 stale 消息和巡检频率由项目约定。完成或阻塞时沿派发关系回报，包含结论、产物、证据和未决项。
