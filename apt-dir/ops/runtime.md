# 可选：herdr / Orca pane 运行适配器

两个运行平台（herdr、Orca）都可承载常驻角色；**角色开工不依赖任何平台细节**，只在部署到 pane 时才读本页。统一寻址抽象见 [`../team/02-runtime.md`](../team/02-runtime.md)：以稳定角色标签识别、每次发送前实时现查当次地址、不缓存。herdr 命令见本节，Orca 的识别、启动、投递与回收见 [`../harness/orca.md`](../harness/orca.md)。

## 共用：角色身份与布局

- 常驻 pane：`apt-dir` / `apt-dm` / `apt-am` / `apt-tm` 各一个，标题必须精确等于对应角色名（当前角色前缀；带旧前缀视为命名残留，须人工改正）。
- **一个常驻角色一个 pane**：不把两个常驻角色塞进同一个 pane，也不在常驻 pane 内再 split（helper 为临时例外，完成即回收）。
- tab 只作终端展示分组，**不作为角色身份或布局判据**。
- 关闭前核实在办任务与工作区状态，避免连带关闭其他角色的 pane。

## herdr 通道

```bash
herdr pane list | jq
```

取 `label`（稳定角色身份，如 `apt-dir`）↔ `pane_id`（当次地址，如 `w8:p1`）的映射：
- 以 `label` 唯一定位角色；`terminal_id` / `terminal_title` 不是寻址目标。
- **每次发送前重新现查** `label → pane_id`，仅本次有效，**不缓存**；命中不唯一或缺失即停并报告。
- 脚本侧已内建该解析：`lib-apt.sh` 的 `apt_pane_by_label` / `apt_herdr_*`，`send-msg.sh` / `setup-team.sh` 即调用它；直接调用时不必手写 `jq`。

**门铃提交（2026-12-14 用户裁定）**：解析出 `pane_id` 后用 `herdr agent prompt <pane> <text> --wait` 提交（CLI 自述即 "Submit a prompt to an agent"）。这是 herdr 上的**唯一**门铃通道：送达判据是返回 `agent_prompted`，拿不到即 `send-msg.sh` 退 rc=5 并明确报「消息已落盘、未送达」。

不退回 `pane send-text` + `pane send-keys enter`：那是往终端里敲字，① 不经过 herdr 的 agent 提交面，拿不到可观测收据；② 输入框被占用时 Enter 会被吞（文本进去、回车没进）；③ 于是「命令没报错」被当成送达。`pane read` 仍用于**看回复**，不用于判断提交是否被接受。

失败码与处置（不作退避重试）：

| 输出 | 含义 | 处置 |
|---|---|---|
| `agent_not_found` | 该 pane 不是 herdr 认识的 agent | `herdr agent explain <pane>` 看识别结果；裸 shell 需重开为 agent pane |
| `agent_not_ready` | 前台进程未被识别为 agent（cbc 常见） | 同上；`send-msg.sh` 会额外提示 `apt_pane_is_cbc` 命中 |
| `agent_blocked` | agent 已阻塞，提交被拒 | 请用户先处理阻塞，不重投 |
| `agent_prompt_stalled` | 已接受但未观测到 working/blocked | 复核 pane 输出（可能仍在跑上一个 turn） |

等待上限用 `APT_DOORBELL_TIMEOUT_MS`（默认 15000）。

部署完整团队（显式步骤，不是技能加载步骤）。常驻 pane 现有四个：`apt-dir` / `apt-dm` / `apt-am` / `apt-tm`（Lean 默认四个全启；Standard 档可不建 `apt-am`，TM 随 device 附加件或 Full 启用）：

```bash
bash apt-dir/scripts/setup-team.sh --harness <name>
```

启动命令和就绪方式以 harness 矩阵为准。

## Orca 通道

- 角色启动：统一 yolo 用 `orca-launch.sh <harness> --worktree path:<path>`（按矩阵 `start_cmd`，CodeBuddy 为 `--permission-mode auto --subagent-permission-mode auto`）；`orca agent launch` 走 Orca 自带参数表，不保证与矩阵一致。
- 识别与投递：发送前 `orca-resolve.sh <paneName> [worktree名]` 唯一现查当次 handle，撞名/缺失即停；`orca terminal send --terminal <id> --text '<msg>' --enter --wait-submit 15`。被派发角色一律 harness 原生 subagent，不新建 pane。
- `set-pane-title` 在 `desktopWindowStatus: blocked` 的 headless 状态下对所有 pane 返回 `terminal_handle_stale`，CLI 无法改名；复现细节见 [`../harness/orca.md`](../harness/orca.md)。

## 启动档与正名

角色启动后先正名：herdr 的 pane `label` 与 Orca 的 `paneTitle` 都是稳定角色身份锚点；Orca 的会话身份另看 `orcaSessionId`。Orca 每次发送前用 `orca-resolve.sh <paneName> [worktree名]` 唯一重解析当次 handle，herdr 用 `apt_pane_by_label` 现查 `pane_id`；撞名/缺失即停。

启动档使用各 harness 的自动模式（参数见矩阵 `start_cmd`，以 `<harness> --help` 实测）。首次进入新项目仍有一次目录信任或 `hermes skills trust`，那是信任门槛。CodeBuddy 使用 `--permission-mode auto --subagent-permission-mode auto`（主会话与子代理同为 auto 档），不默认全放行；Codex 当前矩阵的自动档会连沙箱一并放行，说明见 [`../harness/codex.md`](../harness/codex.md)。

## 派生资源回收

派生的 pane / terminal / 进程由派生者负责回收（规则见 [`../team/07-discipline.md`](../team/07-discipline.md)「派生资源的生命周期」）：

- herdr：`herdr pane close <id>`；helper pane 用 `close-helper.sh`（带收件箱安检）。
- Orca：`orca-launch.sh` 起终端并登记 `.apt/orca-terminals.tsv`，完成后用 `orca-reap.sh` 回收；手工起的终端用 `orca terminal close --terminal <handle>`。
- 长期角色 pane（`apt-dir` / `apt-dm` / `apt-am` / `apt-tm`）是部署设施，不在回收范围。

helper 见 [`helper.md`](helper.md)，文件占用见 [`file-claim.md`](file-claim.md)。

## 哨兵（静默卡住的兜底）

常驻 pane 全部空闲但票还没关，是**静默**的卡住——没有报错、没有退出码，只有时间在流失。
`monitor-tick.sh` 就是这条兜底：只报两种态，其余一律不说话。

| 态 | 判定 | 处置 |
|---|---|---|
| `ALL-WAITING-BUT-OPEN` | 所有角色 inbox 空且 `.doing/` 空，但仍有开放票 | 点名对应角色；仍无响应则由人介入 |
| `MISSED-MSG` | 某角色 inbox 有 `.md` 超过 `--stale-min` 分钟未认领 | 提醒该角色认领，或改派 |

用法：

```bash
bash apt-dir/scripts/monitor-install.sh --root <项目根> --every 3   # 挂上（幂等）
bash apt-dir/scripts/monitor-tick.sh --root <项目根> --dry-run -v   # 先看它会不会叫
bash apt-dir/scripts/monitor-stop.sh  --root <项目根>               # 收口时撤掉
```

纪律：

- **去重**：同一种告警在 `--window`（默认 30）分钟内只报一次；哨兵"总在响"等于没有哨兵。
- **退出码**：`0`=本轮无告警；`3`=有告警（按告警处理，**不是脚本错误**）；`2`=用法错。
- **角色白名单**默认 `apt-dir apt-dm apt-am`；换项目换角色名用 `APT_MONITOR_ROLES` 覆盖，例如 `APT_MONITOR_ROLES="apt-dir apt-dm apt-am"`。
- **自证必跑**：`bash tests/test_monitor.sh`（N1/N2/N3 三条负控 + P1 十条静默正控）。缺正控就会出现"每轮都叫"的假阳性哨兵。
- 哨兵只发消息与记账，**不派活、不起 pane**——派发仍只走原生 subagent（`team.md` 原则 8）。

## 休眠协议（waiting：空闲不烧上下文）

常驻角色不是"开着就一直想事"。**两个收件箱都空就是该睡的信号**：

| 条件 | 动作 |
|---|---|
| `inbox/<role>/` 无 `*.md` 且 `.doing/` 为空 | 进入 `waiting`：**不再自发轮询、不主动扫描仓库、不重复自检** |
| 收到 `send-msg.sh` 点名 | 唤醒：先 `msg-take.sh` 认领，再干活 |
| 想确认"有没有新活" | 用哨兵（`monitor-tick.sh`），**不要自己定时扫** |
| 任务整体收口 | 哨兵由 `monitor-stop.sh` 撤掉；角色保持 waiting |

纪律：

- **禁群发**：`send-msg.sh --all` / 收件方 `all` / `*` 一律 exit 2。群发会同时唤醒全部常驻角色、把所有人的上下文一起烧掉；要通知多人就**逐条点名**。
- **唤醒要回读**：`send` 返回 `input_accepted` 只表示键盘收到，**不等于已读**；发完必须回读屏幕确认动起来了。
- **休眠不等于失联**：`waiting` 期间哨兵 `monitor-tick.sh` 仍按 `--stale-min` 做 stale 判定并点名（2026-12-07 修正：stale 判定不在 `lib-apt.sh`，而在哨兵里；`ROLE_BACKLOG` 达到 `--backlog-min` 时还会落进该角色自己的 inbox）。卡住会被点名。

## 换模型（接力，不是热换）

额度耗尽或需要交叉验证时用 `switch-model.sh`：

```bash
bash apt-dir/scripts/switch-model.sh <role> <model> [--harness H] [--check] [--dry-run]
```

- **能力边界**：正在跑的会话**不能热换模型**（那是宿主运行时能力）；本脚本改的是**下次启动**的模型。
- 角色正忙（`.doing/` 有在办）一律拒绝（rc=3）：先把在办的收口，别一边办一边换。
- 切换后脚本会打印**交接序号**（公告板最后一条）；新会话接上后先 `board-tail.sh --from <序号>` 补读。
- **上下文可以丢，序号不能丢**——补读后再开工，别凭记忆推进。
- 各 harness 落点：codebuddy/claude/pi/opencode 写 json、codex 写 toml、hermes 写 yaml（`model.default`）；写前一律留 `.bak`，写失败 rc=4。
