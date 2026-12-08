# 可选：helper 适配器（常驻角色的临时分身）

helper 是常驻 pane 角色（`apt-dir` / `apt-dm` / `apt-am` / `apt-testleader`）的临时执行分身，**不是角色**：契约 `skills:` 与 `naming.roles` 里都没有它，它没有自己的 `run_id`，用的是本体技能（`apt-dm-helper` 加载的就是 `apt-dm`）。只有在待办可独立拆分、额外容量有收益、且本体仍在处理其他工作时才启用；是否派生由本体判断。

判据（可观测，2026-11-04 裁定）：本体 pane 处于工作态、且同一角色有 ≥1 条待办超过 10 分钟未处理；旧口径「忙不过来 / 回报积压 / 仍有待办 三条同时成立」因无可观测判据已废弃。

## 派生 → 派活 → 汇总裁

```bash
bash apt-dir/scripts/spawn-helper.sh <apt-dir|apt-dm|apt-am> "<任务>"
bash apt-dir/scripts/helper-report.sh <本体角色> <回报正文文件>   # 分身侧执行
bash apt-dir/scripts/close-helper.sh <apt-dir|apt-dm|apt-am>      # 本体侧回收
```

- **派生**：平台由 `runtime-detect.sh` 判定，herdr 与 orca **都支持**。
  - **harness 继承本体**（2026-12-07 修）：`harness-detect.sh` 判本进程所在会话 ⇒ 注册表 `.apt/panes.tsv` 第 4 列 ⇒ 才回落 `codebuddy`（回落时 stderr 告警并建议显式 `--harness`）。旧行为恒回落 `codebuddy`（全仓无人设 `APT_HARNESS`），本体跑 claudecode/codex/pi 时派出的 helper 技能加载方式与权限档全错。跑 `--dry-run` 会打印 `harness=<名>（来源=explicit|detected|registry|default）`。
  - herdr：在派生者自身 pane 所在的 tab 内、从派生者 pane 向下 split，label `{角色}-helper`（需在派生者 pane 内执行）。
  - orca：`orca terminal create` 起一个 title 为 `{角色}-helper` 的终端，登记回收台账 `.apt/orca-terminals.tsv` 与寻址注册表 `.apt/panes.tsv`；headless 下 `set-pane-title` 不可靠，身份以注册表为准。
  - 裸跑（`none`）无 helper，`unknown`（两平台标记冲突）直接拒绝、不猜。
- **派活**：任务随派生**一次性**下发，写清输入、边界、产物和回报；此后不再向它发送任何输入框内容。技能同本体（`apt-dir`→`apt-dir` / `apt-dm`→`apt-dm` / `apt-am`→`apt-am`）。
- **汇总审核**：helper 默认无独立收件箱、不收件，成果用 `helper-report.sh` **单向**写回本体（`inbox/<本体>/`，方向 `{角色}-helper2{角色}`，无门铃）；本体扫箱收取、核验后自行入账，结论归本体。
- **不承担独立裁决**：merge、push、回滚、发布四权都不可移交，始终由 `apt-dm` 本体执行；硬件设备写操作同样归本体。共享设备操作仍按项目授权。

完成后用 `close-helper.sh` 回收（herdr 关 pane；orca `terminal close` 并清注册表行）。关闭前确认成果已入账、工作区已清理、相关消息已收口；保留派生者 pane / 终端，不连带关闭其他资源。孤儿回收：`orca-reap.sh` 按台账统一处理。

## 触发面：谁让「积压可见」真的发生

F1 的 `ROLE_BACKLOG` 只有在 `monitor-tick.sh` **周期性运行**时才会产生；脚本本身不会自己跑。
**不默认修改系统 crontab**（共享状态，须用户裁定）。触发义务归**启用 helper 的项目的当班 DIR（或该项目维护者）**：

- 有人值守时，DIR 在开始一轮派工前手动跑一次 `bash apt-dir/scripts/monitor-tick.sh --root <项目根>`；
  若本轮较长，按需要重复跑。收到 `ROLE_BACKLOG` 点名后由该常驻角色本体决定是否派生 helper，
  哨兵不替它决策。
- 需要自动周期化时，由 DIR **请用户裁定**后再执行 `monitor-install.sh`；未经裁定不得代挂 cron。
- `apt-dir/checks/` 的 WARN 门 A20 核验这条责任：若 helper 已启用、`monitor-tick.sh` 未挂 cron、
  且本文档未交代人工挂载责任，则报 WARN（不阻断），提醒补上责任主体。
