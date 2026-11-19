# 可选：helper 适配器

helper 是常驻 pane 角色（`apdt-dir` / `apdt-dm` / `apdt-am` / `apdt-tm`）的临时执行分身，不是必需角色。只有待办可独立拆分、额外容量有收益且本体仍在处理其他工作时才启用。仅 herdr 部署可用（`spawn-helper.sh` 需要 `HERDR_PANE_ID`）。

```bash
bash apdt-dir/scripts/spawn-helper.sh <apdt-dir|apdt-dm|apdt-am|apdt-tm> "<任务>"
```

- 任务随创建一次下发，写清输入、边界、产物和回报；helper pane 已存在时脚本不重建，直接视为已就绪。
- helper pane 在派生者所在 tab 内、从派生者 pane 向下 split 生成（label `{角色}-helper`），不另建 helper tab。
- helper 使用与本体相应的角色能力，不建立独立上下级关系。
- 默认无独立收件箱，成果用 `helper-report.sh` 单向写回本体。
- helper 不承担独立裁决；merge、push、回滚、发布四权都不可移交，始终由 `apdt-dm` 本体执行。共享设备操作仍按项目授权。

完成后用 `close-helper.sh` 回收。关闭前确认成果已入账、工作区已清理、相关消息已收口；保留派生者 pane 与所在 tab，不连带关闭其他 pane。
