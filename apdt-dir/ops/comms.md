# 可选：APDT 收件箱通信

启用文件收件箱时，正文写文件，herdr 只发送简短门铃；Orca 每次发送前用 `orca-resolve.sh` 按 paneTitle(+可选 worktree) 唯一现查当次 handle，撞名/缺失即停，禁止台账或旧 handle 缓存；身份连续性另验 `orcaSessionId` 与 places（见 [`../harness/orca.md`](../harness/orca.md)）。普通子代理使用原生返回通道，不必建立收件箱。

## 完整团队模式的允许方向

| 发送方 | 收件方 |
|---|---|
| `apdt-dir` | `apdt-dm` / `apdt-am` / `apdt-tm` |
| `apdt-dm` / `apdt-am` / `apdt-tm` | `apdt-dir` |
| `{角色}-helper` | 本体（单向，无门铃） |

`apdt-dir` 安排 `apdt-pde` 定稿 SPEC；测试线由 `apdt-dir` 派 `apdt-tm` 出计划与用例，TM 再派 `apdt-te`。开发线默认由 SPEC 产物启动，`apdt-dm` 用 `to-tickets` 拆单后**直接派 `apdt-de`**（子代理走平台原生返回通道，不进收件箱）。`apdt-dir → apdt-dm` / `apdt-tm` 是允许方向，需要时总监可向经理派单。

`send-msg.sh` 是该可选拓扑的方向白名单实现；非法方向返回 2 且不写消息。独立角色或裁剪后的拓扑由项目消息机制定义，不套用此表；但 `team.md` 原则 7 的互连、越级、跨部门直连禁令始终生效，不因拓扑裁剪而豁免。

**句柄与屏幕同受方向约束**：上表管消息，同样管观测 —— 下级 pane / terminal 句柄只归其派发者，不向上转交、不被越级索取。`apdt-dir` 要看开发、调研或测试进展，收的是 `apdt-dm` / `apdt-am` / `apdt-tm` 回报里的产物（commit SHA、diff、测试输出、报告路径），不是 `apdt-de` / `apdt-ae` / `apdt-te` 的实时屏幕。

## 写消息

路径为 `inbox/<收件角色>/{seq}-{方向}-{slug}-{YYMMDDHHMM}.md`。

- `{seq}` 至少三位零填充，超过 999 后继续自然增长；`.seq` 保存无前导零的十进制高水位。
- 取号为现有消息、`.doing/` 和 `.seq` 的最大值加一，序列不得重用。
- slug 简明可读；正文包含摘要、相关路径、请求动作、产物和回报要求。

```bash
bash apdt-dir/scripts/send-msg.sh <收件角色> <自己> <slug> <正文文件>
```

门铃按当前 pane label 解析目标，不长期缓存 pane id。目标阻塞时保留消息并请用户处理，不重复投递。

## 三态与回报

1. `msg-take.sh` 将未读消息移入 `.doing/`。
2. 从 `.doing/` 读取并处理。
3. `msg-done.sh` 在收口后删除处理中消息。

超时、 stale 消息和巡检频率由项目约定。完成或阻塞时沿派发关系回报，包含结论、产物、证据和未决项。
