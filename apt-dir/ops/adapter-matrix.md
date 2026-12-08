# 可选运行适配器矩阵

主流程不依赖本表。以下能力保留为按需工具，避免删除已有实测能力，但不得成为角色开工前置。

| 类别 | 脚本 / 文档 | 启用条件 |
|---|---|---|
| 收件箱 | `send-msg.sh`、`msg-take.sh`、`msg-done.sh`、`comms.md` | 跨 pane 角色不能使用原生返回通道 |
| helper | `spawn-helper.sh`、`helper-report.sh`、`close-helper.sh`、`helper.md` | 常驻角色容量不足时的**扩容器**（必须派生，不得以同角色额外 subagent 替代）；不作为**被派发角色**的通道；herdr 与 orca 均支持，完成即回收 |
| 文件占用 | `file-claim.sh`、`file-claim.md` | 同一 worktree 内多写者需要协调 |
| herdr | `setup-team.sh`、`launch.sh`、`runtime.md`、`lib-apt.sh apt_herdr_*` | `runtime-detect.sh` ⇒ herdr 时启用；`label → pane_id` 每次现查 |
| Orca | `orca-resolve.sh`、`orca-launch.sh`、`orca-reap.sh`、`orca-pane-snapshot.sh`、`harness/orca.md` | `runtime-detect.sh` ⇒ orca 时启用；每次发送实时唯一解析，台账只作回收 |
| Orca（本机维护工具，不随安装分发） | `orca-fix-cli-impl.sh`、`orca-yolo-check.sh` | 修/查本机 Orca artifact 与 CLI 实现；硬编码 `$HOME/.config/orca`，仅适配维护时用，不是产品运行前置 |
| CodeBuddy 复核 | `auto-review-model.sh`、`permission-notes.md` | 使用本地复核端点并需要健康门 |
| 上下文预算 | `ctx-budget.sh` | 接近 harness 上下文阈值，需要量化剩余预算 |
| Hermes 隔离 | `hermes-isolated.sh` | 多 Hermes 实例并存，需要隔离用户级状态 |
| 维护 | `bump-version.sh`、`install-git-hooks.sh` | 维护技能仓自身 |

herdr 与 Orca 都是可选运行平台，由 `runtime-detect.sh` 判定当前环境后二选一启用；两者的脚本与文档都不作为角色开工前置。

`check-apt.sh --verbose` 的 A4 会校验主流程脚本与可选脚本均已登记；登记表示可执行物与测试职责清晰，不表示主流程必须运行全部脚本。
