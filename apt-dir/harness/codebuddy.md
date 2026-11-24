# harness 差异：codebuddy

共性见 [`COMMON.md`](COMMON.md)，机器事实见 [`../harness_matrix.yaml`](../harness_matrix.yaml)。

- 项目技能目录为 `.codebuddy/skills/`，用户级为 `~/.codebuddy/skills/`。
- 技能调用为 `/<技能名>`；teammate 可继承技能清单，子代理用唯一角色名并显式说明任务。
- 技能是否进模型可见列表只看 `SKILL.md` frontmatter 的 `disable-model-invocation: true`（置 true 后只剩手敲 `/<技能名>`）；`agents/openai.yaml` 的 `allow_implicit_invocation` 是 codex 专有字段，codebuddy 不读。第三方 explicit-only 技能必须指向 `~/.agents/skills-unlocked/<name>`，用 `install-third-party-skills.sh --check` 复验。
- 启动档为自动模式：`codebuddy --permission-mode auto --subagent-permission-mode auto`。首次进入新目录仍可能有一次信任确认；`auto` 不等于全放行，仍受 CodeBuddy 的权限策略约束。
- codebuddy pane 不用 `cbc-herdr` 做状态上报（该插件不启用）；herdr 门铃改走 `pane send-text` + `send-keys enter`，见 [`../ops/runtime.md`](../ops/runtime.md)。进程检测同时识别可执行名 `cbc` 与 `codebuddy`。
- 并发实际上限读取矩阵或当前环境配置，不要求开满。
- 无法调用技能时读取对应 `SKILL.md`；无法使用子代理时报告能力缺口。
- **角色工具面**（2026-11-22）：派 teammate 时必须带 `--tools`，取值由契约 `role_tools` × `harness_tool_aliases.codebuddy` 生成（`gen-role-agents.sh --write`）。这是 cbc 侧把「只读角色不改文件」从散文变成权限面的唯一办法 —— `auto` 权限档不限制工具集。

<!-- gen:role-tools:codebuddy（由 gen-role-agents.sh 生成，勿手改） -->
派 teammate 时带的参数（由契约 `role_tools` / `role_denied_commands` 生成）：

| 角色 | `--tools` | `--disallowedTools` |
|---|---|---|
| `apt-ae` | `Read,Grep,Glob,Bash,Write,Skill,ToolSearch` | `（无）` |
| `apt-de` | `Read,Grep,Glob,Bash,Edit,Write,Skill,ToolSearch` | `Bash(git push:*),Bash(git merge:*)` |
| `apt-pde` | `Read,Grep,Glob,Bash,Write,Skill,ToolSearch` | `（无）` |
| `apt-reviewer` | `Read,Grep,Glob,Bash,Skill,ToolSearch` | `（无）` |
| `apt-te` | `Read,Grep,Glob,Bash,Write,Skill,ToolSearch` | `（无）` |

（`Skill` 用来调用技能、`ToolSearch` 用来发现工具；MCP 如 REA 由 `.mcp.json` 注册，不进 `--tools`。`--disallowedTools` 是**引擎级**拒绝：实测 `Bash(git push:*)` 直接报 deny rule，命令根本跑不出去。）
<!-- /gen:role-tools:codebuddy -->
