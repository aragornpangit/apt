# harness 差异：pi

共性见 [`COMMON.md`](COMMON.md)，机器事实见 [`../harness_matrix.yaml`](../harness_matrix.yaml)。

## 技能与权限

- 项目级技能目录为 `.agents/skills/`；用户级 pi 会同时扫 `~/.agents/skills/` 与 `~/.pi/agent/skills/`，两处同名技能会被重复登记（name collision）⇒ apt 的用户级落点只用 `.agents/skills/`，不要再往 `~/.pi/agent/skills/` 铺。
- pane 中显式调用为 `/skill:<技能名>`；普通 `/name` 可能只被当作提问。
- 项目技能可见性和权限由当前 pi 配置决定，启动参数见矩阵。`pi --help` 没有 yolo / 审批开关（只有 `--approve` / `--no-approve` 控制是否信任项目文件），即工具调用本身不逐次审批；启动用 `pi --approve` 免去首次信任提示。

## 子代理

pi 没有通用 Skill 工具，子代理的技能面一律由**白名单**决定：项目 `.pi/agents/<role>.md`（[`pi-agents/`](pi-agents/)）的 frontmatter 里 `inheritSkills: false` + `skills:` 就是那份白名单，必须同时列角色技能本身与契约 `role_skills` 全部条目（如 `apt-de` → `apt-de, tdd, implement, code-review`），漏列即等于该技能不存在。**两条派发通道，按本机是否装了子代理扩展二选一**（机器事实见矩阵 `harnesses.pi.required_extensions` / `subagent_channel`）：

- **原生通道（装了 `npm:pi-subagents`，推荐）**：该扩展给 pi 加上 `subagent` 工具，并**原生消费**项目 `.pi/agents/**/*.md`（frontmatter：`name` / `description` / `tools` / `inheritSkills` / `skills`，`agentScope` 默认 `both`，项目定义优先于内置 agent）。DM 直接 `subagent({ agent: "apt-de", task: … })` 即可，白名单由扩展在子会话启动时注入。
  实测（2026-11-22，pi 1.5.2 + pi-subagents 0.89.2）：`apt-de` 子代理回报 `<available_skills>` = `apt-de, tdd, implement, code-review` 四项，tdd/implement/code-review 三个技能各自读到了 SKILL.md 并回报了其 frontmatter 原文。
  注意：新会话首次可能只暴露 `subagents_enable` 加载器，需要请求/项目指令里**明确授权委派**（apt 的角色技能本身就授权「按任务择角色派发」），下一次模型请求才会出现完整的 `subagent` 工具；这是扩展的省 token 行为，不是缺能力。
- **回退通道（未装 pi-subagents）**：pi 自身**没有** `delegate` 工具（`pi --help` 无该工具，主会话工具集为 read/bash/edit/write/codemode + MCP），只能**另起一个 pi 进程**：模板正文作 system prompt（`--append-system-prompt`），显式注入 `--no-skills --skill <白名单各项路径>`，工具面按需收窄（只读用 `--tools read,bash,find,ls`），任务用 `-p` 下发。
  实测：这样起的子代理 `<available_skills>` = 白名单四项；对照实验只注入 `tdd` 时该目录里只有 `tdd`，说明白名单是真限制而非「全都可见」。
- 两种通道下**都不要**假设技能会自动继承：`inheritSkills: false` 是设计，不是缺陷。
- 带 `disable-model-invocation: true` 的技能在注入环节被硬过滤（`buildSkillInjection` 直接丢弃），`skills-unlocked` 解锁副本已剥离该字段；白名单指向上游正本会得到空目录，不是报错。
- 需要调用另一个技能而平台不支持时，读取其 `SKILL.md`，不要假设调用成功。

`pi-agents/` 提供 APT 角色模板。具体并发、门铃和启动时序以当前版本实测与矩阵为准；容量上限不是并行目标。
