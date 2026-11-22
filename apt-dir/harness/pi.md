# harness 差异：pi

共性见 [`COMMON.md`](COMMON.md)，机器事实见 [`../harness_matrix.yaml`](../harness_matrix.yaml)。

## 技能与权限

- 项目级技能目录为 `.agents/skills/`；用户级 pi 会同时扫 `~/.agents/skills/` 与 `~/.pi/agent/skills/`，两处同名技能会被重复登记（name collision）⇒ apt 的用户级落点只用 `.agents/skills/`，不要再往 `~/.pi/agent/skills/` 铺。
- pane 中显式调用为 `/skill:<技能名>`；普通 `/name` 可能只被当作提问。
- 项目技能可见性和权限由当前 pi 配置决定，启动参数见矩阵。`pi --help` 没有 yolo / 审批开关（只有 `--approve` / `--no-approve` 控制是否信任项目文件），即工具调用本身不逐次审批；启动用 `pi --approve` 免去首次信任提示。

## 子代理

pi 没有通用 Skill 工具，子代理默认也不一定继承技能。项目 `.pi/agents/` 下的命名定义（[`pi-agents/`](pi-agents/)）在本版本**不是平台自动消费的执行入口**，而是「怎么起这个子代理」的规格：

- `skills:` 是**白名单**：子代理必须以 `--no-skills` 启动，再由调用方显式 `--skill <路径>` 注入白名单里的每一项，只有列出的技能进入其 `<available_skills>`。必须同时列角色技能本身与契约 `role_skills` 全部条目（如 `apt-de` → `apt-de, tdd, implement, code-review`），漏列即等于该技能不存在。模板见 [`pi-agents/`](pi-agents/)。
- **派发形态（2026-11-22 实测 pi 1.5.2）**：本版本**没有 `delegate` 子代理工具**（`pi --help` 无该工具，主会话工具集是 read/bash/edit/write/codemode + MCP）。派发只能是**另起一个 pi 进程**：把模板正文作为 system prompt（`--append-system-prompt`），按上一条注入 `--no-skills --skill …`，工具面按需要收窄（如只读用 `--tools read,bash,find,ls`），任务用 `-p` 下发。
  实测回报（apt-de）：`tdd / 在白名单内 / ~/.agents/skills/tdd/SKILL.md`（implement、code-review 同）；对照实验：只注入 `tdd` 时 `<available_skills>` 里只有 `tdd`，说明白名单是真限制而非「全都可见」。
  **不要**再按旧文档假设存在 `delegate`；也不要假设 `.pi/agents/*.md` 的 frontmatter 会被平台自动读取。
- 带 `disable-model-invocation: true` 的技能在注入环节被硬过滤（`buildSkillInjection` 直接丢弃），`skills-unlocked` 解锁副本已剥离该字段；白名单指向上游正本会得到空目录，不是报错。
- 需要调用另一个技能而平台不支持时，读取其 `SKILL.md`，不要假设调用成功。

`pi-agents/` 提供 APT 角色模板。具体并发、门铃和启动时序以当前版本实测与矩阵为准；容量上限不是并行目标。
