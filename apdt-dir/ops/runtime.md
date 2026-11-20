# 可选：herdr pane 运行适配器

仅在多 pane 部署时使用。识别链固定为 **paneLabel → paneID → agent**：角色身份取唯一 pane label，paneID 只用于本次操作，agent 以该 pane 内前台进程为准；不依赖 tab 位置，也不缓存 pane id。

## 布局与容量

默认开发线为两级（`apdt-dm` 直接派 `apdt-de`，独立评审由其另派临时子代理），只需要 `apdt-dm` pane；**不把 `apdt-dir` 与 `apdt-am` 合并到一个 pane**。以下为显式启用可选完整团队适配器时的默认布局，项目可按需裁剪：

- 常驻 pane：`apdt-dir` / `apdt-am` / `apdt-dm` / `apdt-tm` 各一个，按 herdr pane label 识别。
- **一个常驻角色一个 pane**：总监/经理各自独占一个 pane；不把两个常驻角色塞进同一个 pane，也不在常驻 pane 内再 split（helper 为临时例外，完成即回收）。
- tab 只作终端展示分组，**不作为角色身份或布局判据**；不要为「一角色一 tab」去新建、移动或重命名 tab。
- 关闭前核实在办任务与工作区状态，避免连带关闭其他角色的 pane。

## 启动

`setup-team.sh` 用于显式部署完整 APDT 团队，不是技能加载步骤：

```bash
bash apdt-dir/scripts/setup-team.sh --harness <name>
```

`setup-team.sh` 部署上述布局。启动命令和就绪方式以 harness 矩阵为准。

角色启动后先正名：herdr pane label 是角色身份；Orca `paneTitle` 只是**意图锚点**，不是会话身份。Orca 每次发送前用 `orca-resolve.sh <paneName> [worktree名]` 唯一重解析当次 handle，撞名/缺失即停；会话连续性另验 `orcaSessionId` 与 agent show places，详见 [`../harness/orca.md`](../harness/orca.md)。

启动档使用各 harness 的自动模式（参数见矩阵 `start_cmd`，以 `<harness> --help` 实测）。首次进入新项目仍有一次目录信任或 `hermes skills trust`，那是信任门槛。CodeBuddy 使用 `--permission-mode auto`，不默认全放行；Codex 当前矩阵的自动档会连沙箱一并放行，说明见 [`../harness/codex.md`](../harness/codex.md)。

## 派生资源回收

派生的 pane / terminal / 进程由派生者负责回收（规则见 [`../team/07-discipline.md`](../team/07-discipline.md)「派生资源的生命周期」）：

- herdr：`herdr pane close <id>`；helper pane 用 `close-helper.sh`（带收件箱安检）。
- Orca：`orca-launch.sh` 起终端并登记 `.apdt/orca-terminals.tsv`，完成后用 `orca-reap.sh` 回收；手工起的终端用 `orca terminal close --terminal <handle>`。
- 长期角色 pane（`apdt-dir` / `apdt-dm` / `apdt-am` / `apdt-tm`）是部署设施，不在回收范围。

helper 见 [`helper.md`](helper.md)，文件占用见 [`file-claim.md`](file-claim.md)。
