# harness 差异：claudecode

共性见 [`COMMON.md`](COMMON.md)，机器事实见 [`../harness_matrix.yaml`](../harness_matrix.yaml)。

- 项目技能目录为 `.claude/skills/`，用户级为 `~/.claude/skills/`；OpenCode 不使用该目录。
- **同名技能：用户级遮蔽项目级**（2026-12-11 实测，与 opencode 相反）。项目 `.claude/skills/apt-de`
  的 `description` 打上 marker 后，会话读到的仍是 `~/.claude/skills/apt-de`（即 `~/.agents/skills/apt-de`
  的软链）；换成干净 HOME（`HOME`/`CLAUDE_CONFIG_DIR` 指向空目录）后同一工程即读到项目级副本。
  用户级没有的同名技能（如临时 `zzz-probe`）项目级能正常加载 ⇒ 不是落点失效，是优先级。
  影响：本机 `~/.claude/skills/apt-*` 常驻（软链→仓内）时，`install-skills.sh` 装的项目级副本
  **不生效**（内容若与仓内一致则无感，装修订版时会静默读到旧版）。要验证装进去的副本真的被读，
  必须清空用户级或指到干净的 `HOME` 再试。
- 技能调用为 `/<技能名>`；无法调起时读取技能文件路径。
- **`disable-model-invocation: true` 在 claudecode 是硬门**（2.1.335 实测）：模型（主会话与子代理都一样）调 `Skill` 直接返回 `<tool_use_error>Skill <name> cannot be used with Skill tool due to disable-model-invocation. …reserved for explicit user invocation.</tool_use_error>`（errorCode 4）；只有**用户本人手敲** `/<name>` 才放行。子代理没有「用户本轮敲过」这回事，所以带锁技能**永远不可能由子代理经 Skill 工具加载**——pi / codebuddy 的锁只是不广告，这里是真的拒绝。兜底只有直读 `SKILL.md`（`Read` 不受此限）。故第三方 explicit-only 技能必须用 `~/.agents/skills-unlocked/<name>` 解锁副本，不能靠「显式点名」绕过。
- 子代理使用平台原生机制，派发字段见 [`../team/07b-dispatch.md`](../team/07b-dispatch.md)。

## 派发（命名子代理，2026-11-25 实测 2.1.332）

- **`subagent_type` 可直接写角色名**：`.claude/agents/apt-*.md` 注册后 `Agent{subagent_type:"apt-reviewer"}` 就是那个角色，不必再写 `general-purpose` + prompt 点名技能。注册的是契约里全部 `dispatch: subagent` 角色（现含 `apt-te`；`apt-testleader` 自 2026-12-07 起是 pane，不再注册）；pane 角色不经子代理。写成契约里没有的名字报 `agent not found`。
- **定义从契约生成**：`apt-dir/harness/claudecode-agents/apt-*.md` 由 `gen-role-agents.sh` 按 `role_tools` 出 `tools:`，`install-skills.sh` 铺到项目 `.claude/agents/`（copy/link 都支持）。手改即漂移，A6n 门会红。
- **`tools:` 是引擎级白名单**：没列的工具子代理根本调不出来——不给 `Write` 的 reviewer 回执里只有 `tools-used: Read, Skill`，不是「约定少用」。因此只读评审由这一层强制；TE 虽不得越过 DM 分配的证据目录，但其 `Write` 路径不受 `tools:` 约束，不能把该边界说成平台保证。A8 的 `claudecode_agent_tools` 条目只核这些文件的 tools 行。`contact_supervisor` 是 pi 专有、`ls` 由 `Glob` 覆盖、MCP（`mcp:rea`）走 `.mcp.json`，都不写进 tools。
- **正文只让子代理加载技能**：定义文件不重述角色职责，正文一律「先用 Skill 工具加载 `<role>` 技能」；子代理首个工具调用即 `Skill{<role>}`，不继承父会话技能清单。
- 不落定义文件时的等价物是 `claude --agents '<json>'`：record 形态 `{name:{description, tools:[...], prompt}}`，`tools` 必须是**数组**（字符串报 `expected array, received string`）。

- 启动档经 billion-context：`bili claude -- claude --dangerously-skip-permissions`（启动屏显示 `bypass permissions on`）。首次进入新目录仍会问一次是否信任该文件夹，信任后不再逐次审批。
- **「de 不得 push」靠项目权限文件，不靠命令行开关**：`install-skills.sh` 把契约
  `role_denied_commands` × `harness_deny_map.claudecode` 渲染成 `Bash(git push:*)` /
  `Bash(git merge:*)` 写进项目 `.claude/settings.json` 的 `permissions.deny`。2026-12-11 实测：
  `--permission-mode bypassPermissions` 下该规则仍由引擎拒绝，模型回报「规则拦截了本次 git push」，
  远端 sha 未变。踩过的坑：`--disallowedTools` 是**变参**，会把紧邻其后的位置参数当工具名吞掉
  （报 `Permission deny rule "你是" matches no known tool`），所以一次性派发一律 `<bin> [args] <prompt>`、
  prompt 放最后，不再追加任何变参开关；脚本侧口径见矩阵 `headless` 段。
- **子代理继承父会话权限档**（Claude Code 实测 2.1.330）：父会话在 `bypassPermissions` 时，子代理同档（其自身 `permissionMode` 被忽略）；父会话在 `default` / `dontAsk` 时，子代理才用自身 `permissionMode`，且请求 `bypassPermissions` 会被父档覆盖。⇒ 只要主会话在 yolo，APT 派出的 DE / AE / reviewer / PDE 子代理自动在 yolo，不需要额外配置。
- 若主会话不是 yolo（如用户手开 `claude` 而未带参数），需在 `~/.claude/settings.json` 写 `"permissions": {"defaultMode": "bypassPermissions"}`，否则子代理会退回 `default` 逐次审批。用户配置可能使实际权限与 argv 不一致，判断失败时以实际配置为准。
- 并发能力和环境变量以矩阵为准；上限不是并行目标。
