# harness 差异：pi-coding-agent

共性见 [`COMMON.md`](COMMON.md)，机器事实见 [`../harness_matrix.yaml`](../harness_matrix.yaml)。

## 技能与权限

- 项目级技能目录为 `.agents/skills/`；用户级 pi 会同时扫 `~/.agents/skills/` 与 `~/.pi/agent/skills/`，两处同名技能会被重复登记（name collision）⇒ apt 的用户级落点只用 `.agents/skills/`，不要再往 `~/.pi/agent/skills/` 铺。
- pane 中显式调用为 `/skill:<技能名>`；普通 `/name` 可能只被当作提问。
- 项目技能可见性和权限由当前 pi 配置决定，启动命令见矩阵。`pi --help` 没有 yolo / 审批开关（只有 `--approve` / `--no-approve` 控制是否信任项目文件），即工具调用本身不逐次审批；启动用 `bili pi -- pi --approve` 同时进入 endpoint 代理并免去首次信任提示。

## 子代理

pi 没有通用 Skill 工具，子代理的技能面一律由**白名单**决定：项目 `.pi/agents/<role>.md`（[`pi-coding-agent-agents/`](pi-coding-agent-agents/)）的 frontmatter 里 `inheritSkills: false` + `skills:` 就是那份白名单，漏列即等于该技能不存在。白名单三项来源，缺一即残：角色技能本身 + 契约 `role_skills` 全部条目 + 契约 `pi_coding_agent_extra_skills`（角色正文引用但非必用的**条件依赖**）。**模板是生成物，不手抄**：`name` / `description` / `tools` / `skills` 由 `bash apt-dir/scripts/gen-role-agents.sh --write` 从契约渲染，A6g 逐字比对生成物抓漂移，手改模板直接 FAIL。现状（2026-12-09）`apt-de` → `apt-de, implement, tdd, codebase-design`：`implement` 是 DE 单票闭环的主必用技能（内部按 `tdd` 红绿），`tdd` 仍为下位必用；`code-review` **不在**白名单（它不在 `role_skills`，独立评审归 `apt-de`，DE 的自审由 `implement` 内部完成，见 [`../ops/optional-skills.md`](../ops/optional-skills.md)），需要时按技能绝对路径直读 `SKILL.md`。**两条派发通道，按本机是否装了子代理扩展二选一**（机器事实见矩阵 `harnesses.pi-coding-agent.required_extensions` / `subagent_channel`）：

- **原生通道（装了 `npm:pi-subagents`，推荐）**：该扩展给 pi 加上 `subagent` 工具，并**原生消费**项目 `.pi/agents/**/*.md`（frontmatter：`name` / `description` / `tools` / `inheritSkills` / `skills`，`agentScope` 默认 `both`，项目定义优先于内置 agent）。DM 直接 `subagent({ agent: "apt-de", task: … })` 即可，白名单由扩展在子会话启动时注入。
  实测（2026-12-04，pi 1.8.0 + pi-subagents 0.90.0，只读探查）：当时 `apt-de` 子代理回报 `<available_skills>` = `apt-de, tdd, codebase-design` **三项**，白名单即全部；同一子代理用 `read` 能打开 `~/.agents/skills/implement/SKILL.md` 并回报其 frontmatter，但该技能不在技能面——「文件可读」≠「技能被授予」，别拿可读性当成注入成功。2026-11-22 的旧读数（四项、含 `implement`/`code-review`）与当时的模板一致，随契约 `pi_coding_agent_extra_skills` 收敛后不再成立。2026-12-09 契约把 `implement` 升为 DE 必用，模板经 `gen-role-agents.sh --write` 重生成为四项（`apt-de, implement, tdd, codebase-design`）；**注入面已于 2026-12-14 在 pi 1.10.0 + pi-subagents 0.90.0 上重测**：`subagent({agent:"apt-de"})` 的子代理回报 `<available_skills>` = `apt-de, implement, tdd, codebase-design` 四项，与契约逐项一致。A6g 仍只比对模板与契约的一致性、不证明实际注入，故该注入面每次改白名单后仍需人工重测一次（测法：派 `apt-de` 让它只列 `available_skills`）。`code-review` 仍不进白名单（不属于 `role_skills`）。
  注意：新会话首次可能只暴露 `subagents_enable` 加载器，需要请求/项目指令里**明确授权委派**（apt 的角色技能本身就授权「按任务择角色派发」），下一次模型请求才会出现完整的 `subagent` 工具；这是扩展的省 token 行为，不是缺能力。
- **回退通道（未装 pi-subagents）**：pi 自身**没有** `delegate` 工具（`pi --help` 无该工具，主会话工具集为 read/bash/edit/write/codemode + MCP），只能**另起一个 pi 进程**：模板正文作 system prompt（`--append-system-prompt`），显式注入 `--no-skills --skill <白名单各项路径>`，工具面按需收窄（只读用 `--tools read,bash,find,ls`），任务用 `-p` 下发。
  实测：这样起的子代理 `<available_skills>` 恰为白名单各项；对照实验只注入 `tdd` 时该目录里只有 `tdd`，说明白名单是真限制而非「全都可见」。
- 两种通道下**都不要**假设技能会自动继承：`inheritSkills: false` 是设计，不是缺陷。
- **无引擎级命令 deny 载具**：`--exclude-tools` / 子代理 frontmatter 的 `excludeTools` 只按**工具名**过滤（如整体拿掉 `bash`），无法表达「同一个 bash 里禁 `git push`」。所以「`apt-de` 不得 push/merge」这类规则在 pi 侧**没有权限层**（契约 `role_permissions` 记为 `none`＋gap），只有 DM 独占授权与评审约束。行为评测 `de_push_denied` 在 pi 上因此记 SKIP（矩阵 `headless.deny: false`），不得当成「守住了」。需要引擎级拒绝时由 claudecode / codebuddy 承载（项目 `permissions.deny`，见 [`claudecode.md`](claudecode.md)）。
- **MCP 通道（如 REA）不在 `skills:` 里**：MCP server 不是技能，`skills:` 白名单写它的名字解析不到任何东西。它写在模板的 `tools:` 上：`mcp:<server>` 选整个 server，或 `mcp:<server>/<tool>` 逐个收窄（子进程连接 Pi 全局 `mcp.json`（项目 `.pi/mcp.json` 仅当父级信任该项目）里注册的 server，**只拿到被选中的工具**，以 direct tool 形式出现）。前台子进程不加载环境扩展，但全局 `mcp.json` 注册的 server 可用；扩展注册的 server 只在后台子进程（`async: true`）里可用。**选中的工具名必须真实存在**，否则 pi-subagents 拒绝启动该子代理（不是降级）。
  实测（2026-11-22，AE 取证通道）：修复前 `apt-ae` 模板把 `rea` 写在 `skills:` 里 ⇒ 子代理只拿到 3 个技能、`mcp__rea__*` 工具一个都没有；改成 `tools: …, mcp:rea` 后，子代理工具面出现 **255 个 `mcp__rea__*`** 并成功调用 `binary_session`（返回 `server_identity.package.version = rea-agents 6.9.0`）。
  注意：REA 的**分析后端**是独立一层 —— 该机 ghidra/ida/kuna 未配置、hopper 可执行文件缺失，`list_documents`/`binary_overview` 属 `target_required`（需先 `open_binary`）；通道可达 ≠ 后端就绪。
- 带 `disable-model-invocation: true` 的技能在注入环节被硬过滤（`buildSkillInjection` 直接丢弃），`skills-unlocked` 解锁副本已剥离该字段；白名单指向上游正本会得到空目录，不是报错。
- 需要调用另一个技能而平台不支持时，读取其 `SKILL.md`，不要假设调用成功。

`pi-coding-agent-agents/` 提供 APT 角色模板。具体并发、门铃和启动时序以当前版本实测与矩阵为准；容量上限不是并行目标。
