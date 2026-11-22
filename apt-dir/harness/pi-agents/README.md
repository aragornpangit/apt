# 可选 pi 子代理模板

本目录用命名 agent + `skills:` 白名单注入 APT 子代理角色技能。`apt-dir` / `apt-dm` / `apt-am` / `apt-tm` 是 pane 角色，不在此目录，用 `/skill:<name>` 启动。安装 pi 适配器后，优先使用与任务对应的 agent 名：

- `apt-de`
- `apt-ae`
- `apt-pde`
- `apt-reviewer`
- `apt-te`

`skills:` 是**白名单而非附加项**：`inheritSkills: false` 时子代理以 `--no-skills` 启动，只有列在这里的技能会进入子代理的 `<available_skills>` 目录。因此必须同时列出角色技能本身与契约 `role_skills` 的全部条目，漏列等于子代理不知道该技能存在：

| 模板 | `skills:` |
|---|---|
| `apt-de` | `apt-de, tdd, implement, code-review, codebase-design`（末项是 `tdd` 条件引用的词汇表） |
| `apt-reviewer` | `apt-reviewer, code-review` |
| `apt-pde` | `apt-pde, to-spec` |
| `apt-ae` | `apt-ae, research, reverse-engineer-anything`（REA 走 `tools: mcp:rea`） |
| `apt-te` | `apt-te, code-review`（`code-review` 是正文说的只读参考检查点） |

`apt-ae` 契约里的 `rea` 是 **REA MCP server，不是技能**：它只能写在模板的 `tools:`（`mcp:rea` 选整个 server，
或逐个 `mcp:rea/<tool>` 收窄），写进 `skills:` 白名单解析不到任何东西（2026-11-22 实测 AE 只拿到 3 个技能、
且没有任何 `mcp__rea__*` 工具，就是因为这个）。子进程连接的是 Pi 全局 `mcp.json` 里注册的 server（REA 已注册），
前台子进程不加载环境扩展但全局 server 可用；**选中的工具名必须真实存在**，否则 pi-subagents 直接拒绝启动该子代理。
6.1.0 起仓内自带配套技能 `reverse-engineer-anything`（随 `install-skills.sh` 铺到目标项目技能目录，pi 白名单已列）；
MCP 本身仍需上游 `rea setup` 注册，未注册时按技能正文的 CLI 回退或直读 `SKILL.md` / `references/`。

pi 无通用 Skill 工具，子代理按注入目录里的描述自行决定，命中后 `read` 对应 `SKILL.md`。带 `disable-model-invocation: true` 的技能会被注入环节过滤；落点是**自包含副本**（内容取自上游 `skills-unlocked`，不含该字段），不是指向 `skills-unlocked` 的软链 —— 软链指向扫描根外会被判 `symlink_escape`，指向根内又会争名。

派发通道：装了 `npm:pi-subagents` 时用它的 `subagent` 工具（原生消费本目录模板）；未装时回退「另起 pi 进程 + `--no-skills --skill …`」（pi 自身没有 `delegate` 工具）。机制见 [`../pi.md`](../pi.md)。
