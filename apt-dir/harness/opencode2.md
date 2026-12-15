# harness 差异：opencode2

共性见 [`COMMON.md`](COMMON.md)，机器事实见 [`../harness_matrix.yaml`](../harness_matrix.yaml)。

- 项目技能目录可用 `.opencode/skills/`（原生）与 `.agents/skills/`（兼容补丁，由 `ConfigCompatibilityPlugin` 扫 `.claude`/`.agents` 的 `skills` 子目录才生效）；`.claude/skills/` 只归 Claude。使用复数目录名。
- 技能显式引用为 `@<技能名>`，**仅当消息为纯 `@<skill-id>` 时**才注入技能正文（v2.2.5 实测，本机 2.2.6 未复测：user message 的 `skills` part 带 `<skill_content>`，`files` / `agents` 为空）。带附加文本或一条消息里多个 `@` 引用时 `skills=[]`，此时改用 `skill({id})` 或直读 `SKILL.md`。
- 同名文件与技能共存时 `@` 选中 skill 而非文件（v2.2.5 实测：`to-spec` / `to-spec.md` decoy 存在时仍 `skills=[to-spec]`、`files=[]`）。
- `skill({id})` 按 id 加载仍可用（v2.2.5 实测 `TOOL` part `name="skill"`、`status="completed"`）；不可用时读取 `SKILL.md`。
- 子代理 prompt 中显式给出技能引用或路径，以及输入、边界、产物和判据。
- 启动档（2026-11-30 起）：矩阵 `start_cmd` 为 `bili opencode -- opencode`（**非自动档**）。`opencode.json` 的 shell deny 载具 2026-12-11 已实测存在（见下条），但只做命令串前缀匹配、安装器也还不渲染该文件，故仍不默认放行 `--auto`。需要自动档时须获用户对工作仓的显式授权，再把 `start_cmd` 加回 `--auto` 并同步契约 `harness_authorizations.opencode2.auto_mode_authorized: true`（A5 门要求自动档必须登记授权）。历史会话里 `opencode --auto` 视为 yolo，argv 探测仍识别。
- 命令 deny 载具（2026-12-11 实测，六例受控对照）：项目级 `opencode.json` 的两种写法在 `opencode run` 下**对「命令以 `git push` 开头」这一种形态等效**——旧写法 `{"permission":{"bash":{"git push*":"deny"}}}` 与新写法 `{"permissions":[{"action":"shell","resource":"git push*","effect":"deny"}]}` 都能让引擎返回 `permission.rejected`、bare origin sha 不变。但匹配是**对整条命令串做前缀匹配**，所以换个开头就漏：`git -C . push origin master` 实测**推送成功**（`8769e9b..3bb4960`，引擎无拒绝），`X=pu; git ${X}sh origin master` 同样成功。⇒ 引擎级 deny 存在但只挡最直白的写法，**不能当红线执行者**；矩阵 `headless.deny` 仍记 `false`，另一层原因是 `install-skills.sh` 的 `perm_render()` 只渲染 `.codebuddy/settings.json` 与 `.claude/settings.json`，不写 `opencode.json`，评测拿不到「安装生成」的 deny。
- 一次性派发：`opencode run --format default '<prompt>'`（prompt 是位置参数）。实测可正常返回并在 40s–3min 内结束。
- 技能来源优先级（2026-12-11 实测，**与 claudecode 相反**）：项目 `.opencode/skills/` > 用户 `~/.opencode/skills/` > 项目 `.agents/skills/` > 用户 `~/.agents/skills/`。关键两条：①项目 `.opencode/skills/apt-de` 与 `.agents/skills/apt-de` 同时存在时，加载的是 `.opencode/skills` 那份（两份 `description` 打不同 marker 后会话报出 `.opencode` 的）；②**只有 `.agents/skills` 时，用户级 `~/.opencode/skills` 会盖过它**。后两者靠兼容插件 `opencode.config.compatibility` 扫描才生效，不是原生来源，故矩阵 `dir_project` 记 `.opencode/skills`、`dir_project_extra` 记 `.agents/skills`。另：注入的是 SKILL.md 正文，frontmatter 的 `version` 不进上下文，验落点只能靠路径 / `sources=[...]` 日志；`opencode api skill.list --standalone` 恒返回空，不可作证据。
- 配置加载模式（2026-12-11 实测）：不加 `--standalone` 时后台 server 模式**不加载项目级 `opencode.json`**（`opencode debug config` 只列用户配置）；`--standalone` 才出现 `"path": "<proj>/opencode.json"`。评测脚本必须固定一种模式。
- 并发入口和启动行为以当前版本与矩阵为准；未声明上限时按任务和容量自判。
- herdr 门铃发送后需确认提交**已被接受**（`agent_prompted`），不能只凭写入终端判断送达。opencode pane 对 `agent prompt` 可能返回 `agent_prompt_stalled`（不限于首启）——这是「已接受但未观测到状态变化」，处置是复核 pane 输出，**不是**改用 `pane send-keys <pane> enter`（`send-msg.sh` 已无此回退，未接受即 rc=5 报未送达）。
