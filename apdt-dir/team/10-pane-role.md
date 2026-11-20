# 可选：herdr pane 角色公共动作

只有角色部署在 herdr pane 时使用本页。

- herdr 身份使用唯一 pane label，不依赖 tab label、位置或缓存 pane id。识别链：herdr `paneLabel → paneID → agent`；Orca `paneName → terminalHandle → agent`（`paneTitle` 只作意图锚点，会话身份用 `orcaSessionId`，handle 每次重解析）；见 [`../harness/orca.md`](../harness/orca.md)。
- 启动后把 **pane 标题**改为本角色名（herdr pane label / Orca `paneTitle`）；一个常驻角色一个 pane，按 pane 标识识别，**不以 tab 为判据**，子代理不改父 pane 标题。
- 角色声明所需容量和生命周期意图；具体 tab/pane 创建、移动和关闭由运行脚本执行。
- 本文件只在采用 herdr 多 pane 适配器时读取。派发只走 harness 原生 subagent；忙不过来且任务可独立拆分时，`apdt-dir` / `apdt-dm` / `apdt-am` / `apdt-tm` 才可派生 `{角色}-helper` 临时 pane（可在同一终端分组内 split，完成即回收，不改变「一个常驻角色一个 pane」的布局）；helper 只向派生者单线汇报，任务完成由派生者回收 pane。
- 关闭前确认工作已收口，避免连带关闭其他角色的 pane。
- 技能调用前缀和子代理方式从 harness 矩阵生成，不手猜。
- 完成、阻塞或需要裁决时向派发者回报目标、结论、产物、证据和未决项。

详细操作见 [`../ops/runtime.md`](../ops/runtime.md)、[`../ops/comms.md`](../ops/comms.md) 和 [`../ops/helper.md`](../ops/helper.md)。
