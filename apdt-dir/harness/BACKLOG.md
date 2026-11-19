# 各 harness 改善清单（BACKLOG）

> 来源：六 harness 端到端实测（历史测试报告已清理，不随安装分发）。
> 只留未收口项；`DONE` 项已融进仓，见 CHANGELOG。每项必须写「判据」。
> O5（OpenCode v2 `@<skill-id>`）已于 5.19.11 收口，三条判据与证据见 CHANGELOG。

| # | 项 | 判据 | 状态 |
|---|---|---|---|
| X3 | codex `spawn_agent` 载荷不送达（0.166 历史复测失败；0.167 未复测；本机现为 0.170.0，尚未做功能复测） | 用当前版本执行最小载荷派发→wait_agent→核对完整 prompt 与回报并留证据；通过前不改判 | **WATCH**（待复测；当前记 `[SUBAGENT_UNAVAILABLE]` 并由本 pane 代行） |
