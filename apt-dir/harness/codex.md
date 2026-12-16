# harness 差异：codex

共性见 [`COMMON.md`](COMMON.md)，机器事实见 [`../harness_matrix.yaml`](../harness_matrix.yaml)。

- 项目技能目录可用 `.agents/skills/`、`.codex/skills/`；避免同一技能重复登记。
- 启动档经 billion-context：`bili codex -- codex --dangerously-bypass-approvals-and-sandbox`（启动屏显示 `Full Access · never`）。只免审批、仍保留沙箱时改用 `APT_HARNESS_CMD='bili codex -- codex -a never'`（显示 `Workspace · never`），此时跨沙箱访问 herdr socket 仍受限。
- 角色技能不提供 `/apt-*` 补全：`/` 菜单只有 `/skills` 选择器，技能目录通过 prompt 注入模型（`codex debug prompt-input` 可核对），由模型按任务自行调用。
- 支持首轮 prompt 的平台可在启动时传入角色技能与任务。

## 多 subagent（2026-12-15 当前实测）

**结论：Codex + `unv-ty` + `deepseek-v4.1-flash-1017` 可以完成原生 `spawn_agent` 闭环。** 2026-12-15 在该组合上实测，子代理能够收到任务正文、执行工作并回报；因此 apt 不再把第三方网关 subagent 标为结构性不可用，X3 已收口。

同一会话还观察到一种可恢复的投递现象：首次 `spawn_agent` 后子代理偶尔只显示空任务壳；对同一 agent 发送 follow-up 后任务正文送达，子代理完成审查并正常返回。处置是重发一次 follow-up，不把它判成通道不可用；若 follow-up 仍无正文，再按 `[SUBAGENT_UNAVAILABLE]` 降级并保留现场。

当前配置（本机 `~/.codex/config.toml`）：

```toml
model_provider = "unv-ty"

[features]
multi_agent_v2 = true

[agents]
default_subagent_model = "deepseek-v4.1-flash-1017"
default_subagent_reasoning_effort = "medium"
```

原生派发仍要求提示或项目规则明确授权派生；`multi_agent_v2 = true` 只表示能力开启，Codex 不会仅凭配置主动 spawn。角色任务按契约派发，子代理只向派发者回报。

### 历史失败（2026-12-14，已被当前实现推翻）

2026-12-14 用当时配置复测时，`spawn_agent` 能创建子线程，但任务正文进入 `encrypted_content`，子代理只看到空 `Payload:`。该读数只保留为历史回归背景，不再作为当前能力判定。升级 Codex、provider 或模型后，应重新跑一次最小载荷派发→执行→`wait_agent`→核对回报；通过即按原生通道使用。

### 隔离式兜底

`codex exec` 仍可用于需要独立进程、独立上下文的单次任务：

```bash
codex exec --dangerously-bypass-approvals-and-sandbox -C <worktree> '<prompt>'
```

它不共享主会话上下文，不冒充原生子代理回报；只在任务需要进程隔离或原生通道实测失败时使用。主 pane 自代与非 Codex harness 承载仍可作为故障降级。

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
