# 可选 pi 子代理模板

本目录用命名 agent + `skills:` 白名单注入 APDT 子代理角色技能。`apdt-dir` / `apdt-dm` / `apdt-am` / `apdt-tm` 是 pane 角色，不在此目录，用 `/skill:<name>` 启动。安装 pi 适配器后，优先使用与任务对应的 agent 名：

- `apdt-de`
- `apdt-ae`
- `apdt-pde`
- `apdt-reviewer`
- `apdt-te`

`skills:` 是**白名单而非附加项**：`inheritSkills: false` 时子代理以 `--no-skills` 启动，只有列在这里的技能会进入子代理的 `<available_skills>` 目录。因此必须同时列出角色技能本身与契约 `role_skills` 的全部条目，漏列等于子代理不知道该技能存在：

| 模板 | `skills:` |
|---|---|
| `apdt-de` | `apdt-de, tdd, implement, code-review` |
| `apdt-reviewer` | `apdt-reviewer, code-review` |
| `apdt-pde` | `apdt-pde, to-spec` |
| `apdt-ae` | `apdt-ae, research, reverse-engineer-anything, rea` |
| `apdt-te` | `apdt-te` |

`apdt-ae` 契约里的 `rea` 是 REA MCP；6.1.0 起仓内自带其配套技能 `reverse-engineer-anything`（随 `install-skills.sh` 铺到目标项目技能目录，pi 白名单已列）。MCP 本身仍需上游 `rea setup` 注册，未注册时按该技能正文的 CLI 回退或直读 `SKILL.md` / `references/`。

pi 无通用 Skill 工具，子代理按注入目录里的描述自行决定，命中后 `read` 对应 `SKILL.md`。带 `disable-model-invocation: true` 的技能会被注入环节过滤，所以白名单必须指向 `skills-unlocked` 解锁副本。

未安装命名定义时，用 `delegate` 并在 prompt 中给出角色技能绝对路径。机制见 [`../pi.md`](../pi.md)。
