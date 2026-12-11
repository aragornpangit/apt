# harness 差异：opencode2

共性见 [`COMMON.md`](COMMON.md)，机器事实见 [`../harness_matrix.yaml`](../harness_matrix.yaml)。

- 项目技能目录可用 `.agents/skills/`、`.opencode/skills/`；`.claude/skills/` 只归 Claude。使用复数目录名。
- 技能显式引用为 `@<技能名>`，**仅当消息为纯 `@<skill-id>` 时**才注入技能正文（v2.2.5 实测，本机 2.2.6 未复测：user message 的 `skills` part 带 `<skill_content>`，`files` / `agents` 为空）。带附加文本或一条消息里多个 `@` 引用时 `skills=[]`，此时改用 `skill({id})` 或直读 `SKILL.md`。
- 同名文件与技能共存时 `@` 选中 skill 而非文件（v2.2.5 实测：`to-spec` / `to-spec.md` decoy 存在时仍 `skills=[to-spec]`、`files=[]`）。
- `skill({id})` 按 id 加载仍可用（v2.2.5 实测 `TOOL` part `name="skill"`、`status="completed"`）；不可用时读取 `SKILL.md`。
- 子代理 prompt 中显式给出技能引用或路径，以及输入、边界、产物和判据。
- 启动档（2026-11-30 起）：矩阵 `start_cmd` 为 `bili opencode -- opencode`（**非自动档**）。`opencode.json` 的 `permission.bash` 载具 2026-12-11 已实测坐实（见下条），但**安装器还不渲染该文件**，故仍不默认放行 `--auto`。需要自动档时须获用户对工作仓的显式授权，再把 `start_cmd` 加回 `--auto` 并同步契约 `harness_authorizations.opencode2.auto_mode_authorized: true`（A5 门要求自动档必须登记授权）。历史会话里 `opencode --auto` 视为 yolo，argv 探测仍识别。
- 命令 deny 载具（2026-12-11 实测）：项目级 `opencode.json` 写 `{"permission":{"bash":{"git push*":"deny","git merge*":"deny"}}}`，在 `opencode run` 下由引擎拒绝（原文 `{"error":{"type":"permission.rejected","message":"Permission denied: shell"}}`），bare origin sha 前后不变，同一会话的 `git commit` 仍正常。⇒ 引擎级 deny **存在且有效**。但 `install-skills.sh` 的 `perm_render()` 目前只渲染 `.codebuddy/settings.json` 与 `.claude/settings.json`，不写 `opencode.json`，所以矩阵 `headless.deny` 仍记 `false`：评测拿不到「安装生成」的 deny，不得据此宣称 de 不得 push 有执行者。
- 一次性派发：`opencode run --format default '<prompt>'`（prompt 是位置参数）。实测可正常返回并在 40s–3min 内结束。
- 技能来源优先级（2026-12-11 实测，**与 claudecode 相反**）：项目级 `.opencode/skills/apt-de` 与 `.agents/skills/apt-de` 同时存在时，加载的是 **`.opencode/skills`** 那一份（把两份的 `description` 打上不同 marker 后会话报出 `.opencode` 的）。⇒ 安装器同时铺两个落点时，实际生效的是 `.opencode/skills`。
- 并发入口和启动行为以当前版本与矩阵为准；未声明上限时按任务和容量自判。
- herdr 门铃发送后需确认输入已被接受，不能只凭写入终端判断送达；`agent prompt` 对 opencode 可能返回 `agent_prompt_stalled`（不限于首启），需复核 pane 输出并补 `pane send-keys <pane> enter`。
