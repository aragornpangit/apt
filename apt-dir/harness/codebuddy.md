# harness 差异：codebuddy

共性见 [`COMMON.md`](COMMON.md)，机器事实见 [`../harness_matrix.yaml`](../harness_matrix.yaml)。

- 项目技能目录为 `.codebuddy/skills/`，用户级为 `~/.codebuddy/skills/`。
- 技能调用为 `/<技能名>`；子代理工具名为 `Agent`（2.186.0 实测，参数 `subagent_type` / `description` / `prompt` / `run_in_background`，旧文档写的 `teammate` 不存在），子代理用唯一角色名并显式说明任务。
- 技能是否进模型可见列表只看 `SKILL.md` frontmatter 的 `disable-model-invocation: true`；**置 true 只是移出推荐列表，不拦截**：2.189.0 实测 `Skill("<名>")` 在主会话与子代理里都返回技能正文（无拒绝、无提示），能起作用的只有 claudecode（见 [`claudecode.md`](claudecode.md)）。`agents/openai.yaml` 的 `allow_implicit_invocation` 是 codex 专有字段，codebuddy 不读。第三方 explicit-only 技能必须指向 `~/.agents/skills-unlocked/<name>`，用 `install-third-party-skills.sh --check` 复验。
- 启动档经 billion-context：`CODEBUDDY_AUTO_REVIEW_TIMEOUT_MS=300000 bili codebuddy -- codebuddy --permission-mode auto --subagent-permission-mode auto`。首次进入新目录仍可能有一次信任确认；`auto` 不等于全放行，仍受 CodeBuddy 的权限策略约束。
- codebuddy pane 不用 `cbc-herdr` 做状态上报（该插件不启用）；**门铃仍走 `herdr agent prompt`**（唯一通道，2026-12-14 用户裁定），不因 cbc 状态上报缺位而改走 `pane send-text`。若 `agent prompt` 报 `agent_not_ready`，先用 `herdr agent explain <pane>` 看 herdr 对前台进程的识别结果（进程检测同时识别可执行名 `cbc` 与 `codebuddy`），再按 [`../ops/runtime.md`](../ops/runtime.md) 处置；`send-msg.sh` 不会退回敲键盘，未接受即 rc=5 报未送达。
- 并发实际上限读取矩阵或当前环境配置，不要求开满。
- 无法调用技能时读取对应 `SKILL.md`；无法使用子代理时报告能力缺口。
- **命名子代理**（2026-11-26 用户裁定，与 claudecode 同构）：`.codebuddy/agents/apt-*.md` 注册后可直接寻址 `Agent{type:"apt-de"}`，由 `install-skills.sh --harness codebuddy` 铺入；frontmatter `tools:` 由契约 `role_tools` × codebuddy 别名生成（`gen-role-agents.sh` 第 ④ 阶段），手改即漂移、A6o 门会红。**未铺或机制不可用时**才退回 `general-purpose` + prompt 里点名技能（`/<技能名>`）或给 `SKILL.md` 绝对路径，并标 `[UNK]`；子代理能否读到取决于该点名，cbc 不会自动继承技能清单。判据看 `Agent` 的 `tool_result`，别只看最终 `result` 文本——主会话会倾向自己再 `Read` 一遍并混在转述里。
- **角色工具面**（2026-11-22）：用 `general-purpose` 退回派发时须带 `--tools`，取值同下表。这是 cbc 侧把「只读角色不改文件」从散文变成权限面的办法 —— `auto` 权限档不限制工具集；命名子代理则直接吃定义文件里的 `tools:`。

<!-- gen:role-tools:codebuddy（由 gen-role-agents.sh 生成，勿手改） -->
派 Agent 时带的参数（由契约 `role_tools` / `role_denied_commands` 生成）：

| 角色 | `--tools` | `--disallowedTools` |
|---|---|---|
| `apt-ae` | `Read,Grep,Glob,Bash,Write,Skill,ToolSearch` | `（无）` |
| `apt-de` | `Read,Grep,Glob,Bash,Edit,Write,Skill,ToolSearch` | `Bash(git push:*),Bash(git merge:*)` |
| `apt-pde` | `Read,Grep,Glob,Bash,Write,Skill,ToolSearch` | `（无）` |
| `apt-spec-reviewer` | `Read,Grep,Glob,Bash,Write,Skill,ToolSearch` | `Bash(git push:*),Bash(git merge:*)` |
| `apt-te` | `Read,Grep,Glob,Bash,Write,Skill,ToolSearch` | `（无）` |

（`Skill` 用来调用技能、`ToolSearch` 用来发现工具；MCP server 由各 harness 的 MCP 配置文件注册，不进 `--tools`。`--disallowedTools` 是**引擎级**拒绝：实测 `Bash(git push:*)` 直接报 deny rule，命令根本跑不出去。）
<!-- /gen:role-tools:codebuddy -->
