# 可选：pane 角色公共动作（herdr / Orca）

只有角色部署在 pane（herdr 或 Orca）时使用本页。统一寻址抽象以 [`02-runtime.md`](02-runtime.md) 为准：**按稳定角色标签识别、不以 tab 为判据、每次发送前实时现查当次地址、仅本次有效不缓存**。

- 各平台的身份层细节：herdr 用 `label` 作角色身份、`pane_id` 为当次地址；Orca 用 `paneTitle` 作意图锚点、`terminalHandle` 为当次地址，会话身份用 `orcaSessionId`。见 [`../harness/orca.md`](../harness/orca.md) 与 [`../ops/runtime.md`](../ops/runtime.md)。
- 启动后把 **pane 标题**改为本角色名：三个常驻 pane 的标题必须精确为 `apt-dir` / `apt-dm` / `apt-am`（`apt-tm` 仅用户点名时起，标题须为 `apt-tm`）（当前角色前缀；带旧前缀视为命名残留，须人工改正）。一个常驻角色一个 pane，子代理不改父 pane 标题。
- **身份与地址分离**：找角色只按稳定角色标签（herdr `label`、Orca `paneTitle`），不以 tab 为判据；标签每次发送前再对当前平台实时现查当次地址（herdr `pane_id`、Orca terminal `handle`），仅本次有效、不缓存，命中不唯一即停。细则见 [`02-runtime.md`](02-runtime.md)。
- 角色声明所需容量和生命周期意图；具体 pane 创建与关闭由当前平台的运行脚本执行。
- 派发只走 harness 原生 subagent，不新建 pane；被派发角色（pde/de/ae/reviewer/te）只向派发者回报。
- 关闭前确认工作已收口，避免连带关闭其他角色的 pane。
- 技能调用前缀和子代理方式从 harness 矩阵生成，不手猜。
- 完成、阻塞或需要裁决时向派发者回报目标、结论、产物、证据和未决项。

详细操作见 [`../ops/runtime.md`](../ops/runtime.md)、[`../ops/comms.md`](../ops/comms.md) 和 [`../ops/helper.md`](../ops/helper.md)。
