# 可选：Orca pane 角色公共动作（herdr 通道已停用）

只有角色部署在 Orca pane 时使用本页；herdr 通道已停用，其 pane label 操作仅作历史参考。

- Orca 身份链为 `paneName（paneTitle） → terminalHandle → agent`：`paneTitle` 只作意图锚点，会话身份用 `orcaSessionId`，handle 每次发送前重解析；`tab` 不参与识别。见 [`../harness/orca.md`](../harness/orca.md)。
- 启动后把 **pane 标题**改为本角色名：四个常驻 pane 的 `paneTitle` 必须精确为 `apt-dir` / `apt-dm` / `apt-am` / `apt-tm`（当前角色前缀；带旧前缀视为命名残留，须在 Orca 桌面端由人改正）。一个常驻角色一个 pane，按 `paneTitle` 识别，**不以 tab 为判据**，子代理不改父 pane 标题。
- 角色声明所需容量和生命周期意图；具体 pane 创建与关闭由 Orca 运行脚本执行。
- 派发只走 harness 原生 subagent，不新建 pane；原 herdr 的 `{角色}-helper` 临时 pane 通道已停用，不再派生。被派发角色（pde/de/ae/reviewer/te）只向派发者回报。
- 关闭前确认工作已收口，避免连带关闭其他角色的 pane。
- 技能调用前缀和子代理方式从 harness 矩阵生成，不手猜。
- 完成、阻塞或需要裁决时向派发者回报目标、结论、产物、证据和未决项。

详细操作见 [`../ops/runtime.md`](../ops/runtime.md)、[`../ops/comms.md`](../ops/comms.md) 和 [`../ops/helper.md`](../ops/helper.md)。
