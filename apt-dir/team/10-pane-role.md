# 可选：pane 角色公共动作（herdr / Orca）

只有角色部署在 pane（默认 herdr，显式指定时也可为 Orca）时使用本页。身份、寻址与 pane 规则以 [`00-runtime-boundary.md`](00-runtime-boundary.md) 第 2 节为准，本页只写 pane 侧动作。

- 平台身份层细节见 [`../harness/orca.md`](../harness/orca.md) 与 [`../ops/runtime.md`](../ops/runtime.md)；本页不重复寻址规则。
- 启动后把 **pane 标题**改为本角色名：四个常驻 pane 的标题必须精确为 `apt-dir` / `apt-dm` / `apt-am` / `apt-tm`（当前角色前缀；带旧前缀视为命名残留，须人工改正）。一个常驻角色一个 pane，子代理不改父 pane 标题。Lean（默认）四个 pane 全启（AM 兼 AE、TM 兼 TE）；Standard 档不必起 `apt-am`（调研走 add-on）；`apt-tm` 随 device 附加件或 Full 安装，启用 device 轨时常驻。
- **身份与地址分离**：规则见 [`00-runtime-boundary.md`](00-runtime-boundary.md) 第 2 节（稳定角色标签、不以 tab 为判据、每次现查不缓存、命中不唯一即停）。
- 角色声明所需容量和生命周期意图；具体 pane 创建与关闭由当前平台的运行脚本执行。
- 派发只走 harness 原生 subagent，不新建 pane；被派发角色（pde/de/ae/te）只向派发者回报（`apt-te` 的派发者是 `apt-tm`）。
- 关闭前确认工作已收口，避免连带关闭其他角色的 pane。
- 技能调用前缀和子代理方式从 harness 矩阵生成，不手猜。
- 完成、阻塞或需要裁决时向派发者回报目标、结论、产物、证据和未决项。

详细操作见 [`../ops/runtime.md`](../ops/runtime.md)、[`../ops/comms.md`](../ops/comms.md) 和 [`../ops/helper.md`](../ops/helper.md)。
