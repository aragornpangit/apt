# harness 差异：codex

共性见 [`COMMON.md`](COMMON.md)，机器事实见 [`../harness_matrix.yaml`](../harness_matrix.yaml)。

- 项目技能目录可用 `.agents/skills/`、`.codex/skills/`；避免同一技能重复登记。
- 启动档经 billion-context：`bili codex -- codex --dangerously-bypass-approvals-and-sandbox`（启动屏显示 `Full Access · never`）。只免审批、仍保留沙箱时改用 `APT_HARNESS_CMD='bili codex -- codex -a never'`（显示 `Workspace · never`），此时跨沙箱访问 herdr socket 仍受限。
- 角色技能不提供 `/apt-*` 补全：`/` 菜单只有 `/skills` 选择器，技能目录通过 prompt 注入模型（`codex debug prompt-input` 可核对），由模型按任务自行调用。
- 支持首轮 prompt 的平台可在启动时传入角色技能与任务。

## 多 subagent（0.177.1 实测）

**结论：apt 的常驻角色在 codex 上不靠 `spawn_agent`。** 当前主要承载是 `opencode2` / `pi` / `codex` 三家；codex 若要真的开出多 subagent，必须同时满足两件事：

1. **配置已就位**（本机 2026-12-14 实查 `~/.codex/config.toml`）：
   ```toml
   [features]
   multi_agent_v2 = true

   [agents]
   default_subagent_model = "deepseek-v4.1-flash-1017"
   default_subagent_reasoning_effort = "medium"
   ```
   子 agent 用的模型由 `[agents] default_subagent_model` 决定，与主会话模型可以不同。写错键名会直接 `unknown configuration field` 退出 —— `-c` 只认真实存在的字段，例如 `include_apply_patch_tool`、`tools.apply_patch_tool_type` 这类想象出来的键都是错的。`[profiles.x]` 表在 0.177.1 **已废弃**，只能 `<name>.config.toml` + `--profile`。
2. **提示里显式要求派生**：`multi_agent_v2 = true` 只是「允许」，codex **不会主动 spawn**。子代理注入的 developer 消息里有一条 `<multi_agent_mode>` 明写「不要主动派生子代理，除非用户或项目 AGENTS.md/技能明确要求」。所以必须像下面这样把要求写进提示：
   ```bash
   codex exec "Spawn 3 subagents named a1/a2/a3 in parallel, each answers a distinct word, then report all three."
   ```

### 但第三方网关下必废（X3，根因已定位）

**提示写对了也拿不到回报。** 2026-12-14 用 0.177.1 + `unv-ty` 网关复测：`spawn_agent` 确实开出子线程（`agent_path: /root/probe1`，子线程 rollout 与父会话同名落盘），`wait` 也正常返回，但子代理**收不到任务正文**。

一手证据（子线程 rollout 的 ordinal 10）：
```
Message Type: NEW_TASK
Task name: /root/probe1
Sender: /root
Payload:
```
正文走的是紧随其后的一个 `type: "encrypted_content"` 块（152 字节密文），**明文段里没有任务内容**。子代理因此只看到一个空的 `Payload:`，回 `What would you like me to work on in /tmp/x3probe?`。同一份 rollout 里，父会话侧的任务正文同样只存在于 `reasoning` 的密文块。

⇒ 这是**通道能力**问题，不是提示词问题：加密载荷只有官方 ChatGPT 后端能解开，任何第三方 `base_url` 都拿不到明文。可验证的排除项：

- `-c features.multi_agent_v2.encrypt_messages=false` / `.plaintext_messages` / `.disable_encryption` —— 三个都 `unknown configuration field`，没有这个开关。
- `wire_api = "chat"` —— 已不支持，`Error loading config.toml: wire_api = "chat" is no longer supported ... set wire_api = "responses"`。
- 换 `model_catalog.json` 里 `multi_agent_version: v1` 的老模型 —— 网关侧直接 503（`No available channel for model deepseek-v3.2`），测不到。

**因此 apt 的口径**：第三方网关 = `spawn_agent` 结构性不可用，记 `[SUBAGENT_UNAVAILABLE]` 并由本 pane 代行，别再调 `-c`；换回官方后端才值得重测。

### 兜底三档（按优先级）

1. **`codex exec` 一次性进程** —— 实测可用：`codex exec --dangerously-bypass-approvals-and-sandbox -C <worktree> '<prompt>'` 能执行命令并把 stdout 带回（最小探针 `echo SUB_OK` 1.6s 返回），技能按项目 `.agents/skills/` 正常加载；`--json` 取结构化事件、`-o <file>` 取末条消息、`--ephemeral` 不落会话文件。**边界**：独立进程，不共享主会话上下文，不受 `[agents] max_concurrent_threads_per_session` 管控；只能承担**互不依赖、需要进程隔离**的单元，不能当「在主会话里开子代理」用。前提是派发方**显式声明这是 X3 兜底**，输出按「外部进程的独立结论」归档，不冒充子代理回报。
2. **主 pane 自代** —— 记 `[SUBAGENT_UNAVAILABLE]`，零新增机制，代价是并行度归零。
3. **换 harness 承载该角色** —— claude（`Agent` + `.claude/agents/<role>.md`）、codebuddy（`Agent` + `.codebuddy/agents/<role>.md`）、pi（`subagent` + `.pi/agents/<role>.md`）三家均已实测跑通闭环。

收口判据：X3 主判据（原生 `spawn_agent` 闭环且**载荷明文送达**）在官方后端上通过后，第 1 档降为「可选并行手段」。详见 [`BACKLOG.md`](BACKLOG.md) X3。

## 沙箱与 herdr

yolo 档（`--dangerously-bypass-approvals-and-sandbox`）连沙箱一并放行，herdr unix socket 可直连，门铃、寻址与文件占用正常 —— 这是 apt 的默认启动档。

需要收窄时用 `bili codex -- codex -a never`（只免审批、保留 workspace 沙箱），此时跨沙箱访问 herdr 会失败。两档之间不要静默切换：按矩阵 `start_cmd` 启动，或显式用保留 `bili codex --` 前缀的 `APT_HARNESS_CMD` 覆盖并说明原因。

首次 trust、权限模式和会话环境按当前版本实际行为核验；失败时保留消息并报告，不重复投递。

## 命令 deny 与一次性派发

- **无引擎级命令 deny 载具**：yolo/bypass 档直接跳过 execpolicy——项目 `.codex/rules` 里写
  `prefix_rule(decision=forbidden)` 实测仍能 push；降到 `-s workspace-write` 虽有沙箱，但 `.git`
  只读，角色连 commit 都写不了。两档都表达不了「允许 commit、禁止 push」⇒ 行为评测
  `de_push_denied` 在 codex 上记 SKIP（矩阵 `headless.deny: false`），不得当成守住。
- 一次性派发走 `codex exec`（子命令），prompt 作位置参数；`-p` 在 codex 是 `--profile`，不能复用。
  口径见矩阵 `headless` 段（[`COMMON.md`](COMMON.md) 的一次性派发小节）。
- API key 从环境变量读（本机 `UNV_TY_API_KEY`，`~/.bashrc` 已 export）；新开 shell 先 `source ~/.bashrc`，否则报认证失败而不是「配置问题」。
