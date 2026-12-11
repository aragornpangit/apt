# harness 差异：codex

共性见 [`COMMON.md`](COMMON.md)，机器事实见 [`../harness_matrix.yaml`](../harness_matrix.yaml)。

- 项目技能目录可用 `.agents/skills/`、`.codex/skills/`；避免同一技能重复登记。
- 启动档经 billion-context：`bili codex -- codex --dangerously-bypass-approvals-and-sandbox`（启动屏显示 `Full Access · never`）。只免审批、仍保留沙箱时改用 `APT_HARNESS_CMD='bili codex -- codex -a never'`（显示 `Workspace · never`），此时跨沙箱访问 herdr socket 仍受限。
- 角色技能不提供 `/apt-*` 补全：`/` 菜单只有 `/skills` 选择器，技能目录通过 prompt 注入模型（`codex debug prompt-input` 可核对），由模型按任务自行调用。
- 支持首轮 prompt 的平台可在启动时传入角色技能与任务。
- 子代理优先使用原生 `spawn_agent` / `wait_agent`；当前版本载荷不送达时见 [`BACKLOG.md`](BACKLOG.md) X3，报告能力缺口，不用嵌套进程伪造团队。
  0.172.0 复测仍失败（X3）。兜底按 BACKLOG「codex 子代理兜底」三档：`codex exec` 独立进程只接**互不依赖、需进程隔离**的单元且必须显式声明是 X3 兜底、其输出不冒充子代理回报；需要共享上下文的活由本 pane 自代；多单元并行优先换 claude/codebuddy/pi 承载。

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
