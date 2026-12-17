# 可选：APT 收件箱通信

收件箱是可选运行适配器，只服务常驻 pane 的收发；普通子代理用原生返回通道，不必建收件箱。回报、交接、回执与观测通道的规则只在 [`../team/03-comms.md`](../team/03-comms.md)，本文不复述。

正文写文件；门铃按当前运行平台现查：herdr 用 `herdr pane list | jq` 取 `label → pane_id`（`lib-apt.sh` 的 `apt_pane_by_label`），再用 **`herdr agent prompt <pane> <text> --wait`** 提交（2026-12-14 用户裁定：herdr 上这是唯一门铃通道，送达判据 `agent_prompted`）；Orca 用 `orca-resolve.sh` 按 paneTitle(+可选 worktree) 取当次 handle。两者每次发送前现查、只本次有效、不缓存；撞名/缺失即停。Orca 身份连续性另验 `orcaSessionId` 与 places（见 [`../harness/orca.md`](../harness/orca.md)），herdr 见 [`runtime.md`](runtime.md)。

## 允许方向（收件箱方向表）

| 发送方 | 收件方 |
|---|---|
| `apt-dir` | `apt-dm` / `apt-am` / `apt-tm` |
| `apt-dm` / `apt-am` / `apt-tm` | `apt-dir` |
| `apt-dm` ↔ `apt-tm` | 双向直连（2026-12-14 放开 `direct_dm_tm_allowed`；派发边不变） |
| `apt-de` ↔ `apt-tm` | 双向直连（2026-12-16 `direct_message_edges`；只读/结论，派发边不变） |
| `apt-de` ↔ `apt-spec-reviewer` | 双向直连（2026-12-16 `direct_message_edges`；只读/结论，派发边不变） |
| `{角色}-helper` | 本体（单向，无门铃） |

`apt-tm`（TM）有收件箱且 `apt-dir ↔ apt-tm` 是双向边：DIR 派 TM（readiness 何时启动、测试报告何时写、TE 何时开跑），TM 回测试报告路径、缺口票号与 AC 证据。**2026-12-14 用户裁定放开 `direct_dm_tm_allowed`**：`apt-dm ↔ apt-tm` 也是双向边，测试结论与 readiness 缺口可直达 DM，不再强制经 DIR 中转（历史锚点 `fa2dc46^` 曾记 `direct_dm_tm_allowed: false`，本轮推翻）。**只放开消息边**：DM 仍不派 TM、TM 仍由 DIR 派。**2026-12-16 推广**：`direct_message_edges` 允许 `apt-de ↔ apt-tm`、`apt-de ↔ apt-spec-reviewer` 跨线只读/结论直连（`send-msg.sh` 已支持子代理角色基本名），派发边仍不变（DE 不派 TM/reviewer、reviewer 只由 DM 派、TM 仍由 DIR 派）；仅限只读取证与结论交换，不传派活指令、不移交写权。`apt-te` 没有收件箱，走 TM 的原生返回通道；`apt-dm` 派出的 `apt-ae` 也不走收件箱，由 DM 汇总收口。独立角色或裁剪拓扑由项目消息机制定义，不套用此表。

`send-msg.sh` 是该方向表的唯一实现，非法方向返回 2 且不写消息。句柄归属按 [`../team/03-comms.md`](../team/03-comms.md) 执行，本文不复述。

## 写消息

路径为 `inbox/<收件角色>/{seq}-{方向}-{slug}-{YYMMDD}T{HHMM}.md`：

- `{seq}` 至少三位零填充，超过 999 后自然增长；取号为现有消息、`.doing/` 与 `.seq` 的最大值加一，不重用。
- **只能走脚本落盘**：手写文件名不动 `.seq`、不看 `.doing/`，必然撞号；A18（`apt-dir/checks/37-a18-inbox-seq.sh`）用 SEQ-DUP / SEQ-HIGHWATER / SEQ-DIRECTION 抓出来。
- slug 简明可读；正文包含摘要、相关路径、请求动作、产物和回报要求。

```bash
bash apt-dir/scripts/send-msg.sh <收件角色> <自己> <slug> <正文文件> --worktree <路径|path:绝对路径>
```

`--worktree` 必需：缺省 exit 2 且不落盘，避免同名角色解析到错误 pane；正文文件不可读或为空同样 exit 2。门铃按当前平台现解析目标，不长期缓存；目标阻塞时保留消息并请用户处理，不重复投递。

## 三态取件

`msg-take.sh` 将未读消息移入 `.doing/` → 从 `.doing/` 读取并处理 → `msg-done.sh` 收口后删除处理中消息。超时、stale 消息和巡检频率由项目约定；完成或阻塞时沿派发关系回报。
