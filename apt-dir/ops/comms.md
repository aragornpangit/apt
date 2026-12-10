# 可选：APT 收件箱通信

启用文件收件箱时，正文写文件；门铃按当前运行平台走：herdr 用 `herdr pane list | jq` 现查 `label → pane_id`（`lib-apt.sh` 的 `apt_pane_by_label`），Orca 用 `orca-resolve.sh` 按 paneTitle(+可选 worktree) 现查当次 handle。两者都**每次发送前现查、只本次有效、不缓存**，撞名/缺失即停；Orca 身份连续性另验 `orcaSessionId` 与 places（见 [`../harness/orca.md`](../harness/orca.md)），herdr 细节见 [`runtime.md`](runtime.md)。派发只走 harness 原生 subagent，普通子代理使用原生返回通道，不必建立收件箱。

## 完整团队模式的允许方向

| 发送方 | 收件方 |
|---|---|
| `apt-dir` | `apt-dm` / `apt-am` / `apt-testleader` |
| `apt-dm` / `apt-am` / `apt-testleader` | `apt-dir` |
| `{角色}-helper` | 本体（单向，无门铃） |

`apt-dir` 安排 `apt-pde` 定稿 SPEC，也直接派 `apt-testleader`（自 2026-12-07 起是常驻 pane，简称 TL）做验证就绪规划与测试线编排；TL 在开发线 DONE 后自主派 `apt-te` 执行（Full 内置，Standard 用 `device` add-on，已有 READY plan 时也可只加 `te`）。**TL 有收件箱、TE 没有**：收件箱只有 `apt-dir ↔ apt-testleader` 这一条边，TE 走 TL 的原生返回通道。`apt-dir → apt-dm` 是允许方向。**DM → AE 不走收件箱**：DM 汇总整合并管理其生命周期。

**`apt-dir ↔ apt-testleader` 是双向边（2026-12-07 用户裁定：测试线整条归产品侧）**：DIR 派 TL（readiness 何时启动、testReport 何时写、TE 何时开跑都由 DIR 定），TL 向 DIR 递测试报告路径、缺口票号与 AC 闭环证据。理由是 TL 的输入（CONFIRMED AC、批准 SPEC（含需求正文）/SPEC、批准 readiness）与终态裁决（`{seq}.ac{NN}` 逐条闭环）本来就全在 DIR 手上，中间过一道 DM 只增加延迟。**`apt-dm` 与 `apt-testleader` 之间没有消息边**：测试结论经 DIR 中转，DM 与 TL 不直连——这与历史锚点一致（`fa2dc46^` 的 `test_contract.line_dispatcher: apt-dir`、`direct_dm_tm_allowed: false`）。观测通道随之调整：DIR 持有 TL 的 pane 句柄，TL 持有 TE 的句柄。

`send-msg.sh` 是该可选拓扑的方向白名单实现；非法方向返回 2 且不写消息。独立角色或裁剪后的拓扑由项目消息机制定义，不套用此表；但 `team.md` 原则 7 的互连、越级、跨部门直连禁令始终生效，不因拓扑裁剪而豁免。

**句柄与屏幕同受方向约束**：上表管消息，同样管观测 —— 下级 pane / terminal 句柄只归其派发者，不向上转交、不被越级索取。`apt-dir` 要看开发或调研进展，收的是 `apt-dm` / `apt-am` 回报里的产物（commit SHA、diff）；测试进展本来就是 DIR 的直属线，DIR 可直接看 TL 的 pane，但 TE 的句柄仍只归 TL。DM 派出的 AE 句柄归 DM，AM 派出的归 AM；两者都不得向上转交。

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
