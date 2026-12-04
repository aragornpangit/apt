# ADE 编排适配器：Orca

Orca 是编排层（ADE），不是 harness：其中运行的仍是 [`../harness_matrix.yaml`](../harness_matrix.yaml) `harnesses:` 段里的某个 agent CLI。共性见 [`COMMON.md`](COMMON.md)；机器事实见矩阵 `ades.orca`（`kind: ade`）；`runtimes:` 与 `ades:` 是并列两段，herdr 不是 Orca 的衬底；两者是**并列的两个运行平台**，由 `runtime-detect.sh` 判定后二选一。仅在实际使用 Orca 编排时读取本文；本文不改 `harnesses:` 段或 `per_harness` 清单。

## 运行时

1. `orca serve --no-pairing --json` 起 headless runtime（前台常驻），`orca open --json` 起桌面端；先 `orca status --json` 确认 `runtime.state=ready`。
2. 未启动时 `status` 报 `stale_bootstrap/disconnected`，`worktree` / `terminal` / `orchestration` 等命令报 `runtime_unavailable`；这是状态问题，不是技能不兼容。
3. Linux 上裸 `orca` 可能是 GNOME screen reader；可执行文件按当前会话规则选择（`ORCA_CLI_COMMAND` / `orca-ide` / `orca-dev`），不要硬编码。

## 技能

- `install-skills.sh <worktree> --copy --harness all` 按档铺设技能：`standard` 装 4 个角色技能（dir/dm/de/reviewer），`full` 装 7 角色 + `reverse-engineer-anything`。落点为四处 skills 目录（`.agents/`、`.claude/`、`.opencode/`、`.codebuddy/`，见 `harness_matrix.yaml` 的 `install_all_dirs`；pi 另加 `.pi/agents/` 一处子代理定义）；worktree 内 `check-apt.sh` 应 `ALL_PASS`。
- `orca skills installed --json` 列出用户安装的技能（含 apt-\*，各带 selector id）；项目级 `.agents/skills` 优先于用户级同名技能。
- `orca skills list/get` 只服务 Orca 自带的版本匹配指南，`skills get apt-dir` 报 `Unknown skill topic`，不是缺陷。
- `orca skills share` 会发布外链，需 Settings → Share Skills 与用户显式授权，不作为团队通信默认前提。
- 终端里的 agent 若无 Skill 工具（如 pi-coding-agent），按 [`pi-coding-agent.md`](pi-coding-agent.md) 降级为直接读取 `SKILL.md`，不要假设斜杠命令可用。

## 工作区与派发

- 一个实施单元一个 worktree：`orca repo add --path <path>` → `orca worktree create --repo path:<path> --name <name> --setup skip --json`，对应 [`../team/07-discipline.md`](../team/07-discipline.md) 的隔离要求。
- **启动正名用窗格标题，不用 tab 标题**：`paneTitle` 是人读的**意图锚点**，不是 agent 会话身份；三层识别见下节。在终端区右键「设置标题」→「窗格标题」写入角色名；`tabTitle` 只作展示，**不作为身份或布局判据**。常驻 pane 的 `paneTitle` 必须精确等于 `apt-dir` / `apt-dm` / `apt-am`（当前角色前缀；带旧前缀一律视为命名残留，须在 Orca 桌面端由人改正）。部署是**一个常驻角色一个 pane**（dir/dm/am，按 `paneTitle` 识别）；被派发角色（pde/de/ae/reviewer）是 subagent，不新建 pane，子代理不改父 pane 标题。
- `orca agent launch --agent <id> --worktree path:<path> --surface terminal --json` 返回 terminal handle；首轮 prompt 用 `orca terminal send` 注入，不假定启动即接受 prompt。
- **启动档不受矩阵 `start_cmd` 控制**：`agent launch` 用 Orca 自己的参数表（实测 1.4.237：claude / codebuddy `--dangerously-skip-permissions`、codex `--dangerously-bypass-approvals-and-sandbox`、hermes `--yolo`；**pi 与 opencode 原表缺失**，pi 会起成裸 `pi` 停在目录信任提示）。要统一 yolo，用 `orca-launch.sh <harness> --worktree path:<path>` 起终端 —— 它按矩阵 `start_cmd` 下发并登记台账；完成后 `orca-reap.sh` 回收。
- **本机已打 Orca 本地补丁（2026-11-15）**：在 `orcad-artifacts/.../out/cli/index.js` 的 `YW={` 与 `orcad-server.js` 的 `yA={` 后各插入 `pi:"--approve",opencode:"--auto",`，使 `agent launch` 对 6 个 harness 全部走 yolo。原文件留 `.bak-apt-yolo` 备份，`node --check` 通过。**Orca 升级会覆盖，升级后需重打**；生效需重启运行时（`systemctl --user restart orca-serve`），重启会结束当前所有终端。
- **handle 只归派发者**：创建返回的 handle 仅作当次回执和资源回收凭据，不向上级转交；后续发消息必须重新按 paneTitle(+worktree) 唯一解析，禁止复用台账或上次 handle。
- **派生终端要回收**：`orca-launch.sh` 写入 `<项目根>/.apt/orca-terminals.tsv`，`orca-reap.sh [--role <name>] [--list|--dry-run]` 按台账关闭；手工起的终端用 `orca terminal close --terminal <handle>`。规则见 [`../team/07-discipline.md`](../team/07-discipline.md)「派生资源的生命周期」。
- **投递三步（回执）**：`orca terminal send` 默认**不追加回车**，必须显式 `--enter`；一律用 `orca terminal send --terminal <id> --text '<msg>' --enter --wait-submit 15`，再复核提交回执（send-text → enter → 复核，见 [`../team/03-comms.md`](../team/03-comms.md)，对应 herdr 的 `pane send-text` + `pane send-keys enter` + `pane read`）。`--wait-submit` 只观察已接受的 prompt，超时返回 input-accepted 收据且**不重发**；传输歧义时用返回的 `--retry-request <id>` 原样重发，不要另拼文本。
- 无依赖单元并行派发用 `orchestration task-create` / `dispatch` / `worker-start`；等待用 `terminal wait --for tui-idle`、`orchestration worker-read` / `ask`，避免无意义轮询。`worker-start` 失败（`selector_not_found` / 无匹配）时按 harness 原生 subagent 重派；**禁止**改用 `terminal create` / `agent launch` 起被派发角色（那是常驻 pane 的启动方式，不是派发方式）。
- 子代理只向派发者回报：`orchestration reply` / `send` 指向派发者 handle，worker 完成走 `worker_done`；角色间互连仍按 [`../team.md`](../team.md) 禁止。
- `orchestration task-list` 等命令从 CLI 裸调会报 `no_active_sender_terminal`，需 `--from <自身终端句柄>` 或在 Orca 终端内带 `ORCA_TERMINAL_HANDLE`。
- 并发上限取矩阵 `harnesses:` 的值与 Orca 当前容量的交集，矩阵不另设 ADE 独立上限。

## 与 herdr 适配器的差异（两平台并列，按 `runtime-detect.sh` 二选一）

- `send-msg.sh` / `setup-team.sh` 与 `lib-apt.sh` 的 `apt_herdr_*` 只在 herdr 运行时可用；Orca 下用本文的 Orca 原生命令替代，不伪造多代理。`msg-done.sh` 只操作文件，两个平台都可用。
- helper 分身**两个平台都支持**（`spawn-helper.sh` 按 `runtime-detect.sh` 选分支）：orca 侧用 `orca terminal create --title {角色}-helper` 起终端、三步投递、双台账登记，`close-helper.sh` 用 `terminal close` 回收并清注册表行。语义仍见 [`../ops/helper.md`](../ops/helper.md)：非角色、单向回报、四权不移交。
- Orca 门铃由 `orca terminal send --terminal <id> --text '<msg>' --enter --wait-submit 15` + `orchestration inbox` 承担；herdr 门铃由 `send-msg.sh` + `apt_pane_by_label` 现查 `label → pane_id` 后 `pane send-text` + `send-keys enter` 承担。两者都发送后按三步复核提交，见 [`../ops/runtime.md`](../ops/runtime.md)。
- `file-claim.sh` 仍可用于同一 worktree 内多写者协调；跨 worktree 的隔离由 Orca 物理边界保证。

## 运行时稳态：寻址、实例隔离、回收（2026-11-16 实测）

> 本节只写 Orca 运行时纪律，不改 `harnesses:` 段与任何判据。逐条对应本机一手实测。

1. **一角色一 harness，中途不换**：换 harness ＝ 换进程，上下文只能靠自述延续，且 `agentIdentity` 会滞后（曾报 `None`）。要换档就新起 pane 派新角色，不在原 pane 里重启换 CLI。
2. **发送前实时解析，禁止缓存 handle**：`ORCA_TERMINAL_HANDLE` 会随 pane 重启失效；每次 `terminal send` / orchestration 发送前都用 `orca-resolve.sh <paneName> [worktree名]` 重新查询。`ORCA_PANE_KEY` 只是 pane 坐标，供 places 关联，不是发送地址。
   - 台账 `.apt/orca-terminals.tsv` 只记录资源所有权供 `orca-reap.sh` 回收，发送逻辑不得读取它寻址。
   - `agentIdentity` 会滞后，不作意图、寻址或会话身份键。
3. **命名仍走 `paneTitle`**：`rename` 只改 tab 标题；`set-pane-title` 在 headless 下需要桌面端。名称由人在 UI 设置，脚本只读；重设也由人做。
4. **`orca agent hooks status` 的 `Cannot find module './impl/format'` 已修，升级后会复发**：
   根因是 orca 1.4.237 的 `out/cli/index.js` 内联了 jsonc-parser 主模块，但 UMD 分支仍 `require("./impl/format")`，
   而 bundle 未含 `impl/*` 四个子模块。修法＝把本机 `jsonc-parser`（3.x，UMD 版）的
   `impl/{format,edit,scanner,parser,string-intern}.js` 复制到 `<artifact>/out/cli/impl/`。
   脚本：`scripts/orca-fix-cli-impl.sh`（幂等；`--check` 只判定）。**每次 orca 升级后跑一次**，
   否则 hooks 子系统静默不可用。未修前不得用 hooks 判活，改用 `terminal list --json` 的 `connected`／`agentIdentity`。
5. **Hermes 实例隔离**：本机 gateway 与 agent 共用默认 `~/.hermes`（含 `memory/`、`skills/`、`state.db`），已发生互相覆盖。
   多实例必须各设 `HERMES_HOME`，技能用副本而非共享软链。
6. **裸 shell 及时回收**：`identity=None` 且无前台进程的 pane 属残留，用 `orca terminal close --terminal <handle>` 关；
   关前先 `orca terminal read` 看前台，避免误杀正在跑的命令。
7. **一个证据目录同时只允许一个写者**：同桶并发写会互相覆盖（2026-11-16 135 实测：两路同时跑同一 `raw/`，
   窗口时刻非单调、读数不可采信）。跨角色共桶时按路分桶或先取锁。
8. **长回执落盘、终端只回指针**：回执超一屏必写 `<role>-reply-<ts>.md`，终端回路径＋三行结论；关键结论回写仓内证据桶，`/tmp` 件会丢。

## Orca 三层识别：意图、寻址、身份（不得合并）

识别链固定为 **paneName（`paneTitle`）→ terminalHandle → agent**：pane 名是入口，handle 只用于一次寻址，agent 身份用 `orcaSessionId` 校验；**tab 不参与识别**。

| 层 | 字段 | 唯一职责 | 纪律 |
|---|---|---|---|
| 意图层 | paneName（实际字段 `paneTitle`，可带 worktree） | 人读锚点，表达要找哪个 pane | 每次现查、精确匹配，命中数必须 ==1；撞名/缺失即停 |
| 寻址层 | terminal `handle` | 本次 `terminal send` 的真实地址 | 每次发送前重解析；禁止台账、环境变量或上次 handle 缓存 |
| 身份层 | `orcaSessionId` | 判断是否同一 agent 会话 | 用 `orca agent show <id> --json` 的 places 与 paneKey 关联；不能用名称或 handle 顶替 |

```bash
bash apt-dir/scripts/orca-resolve.sh apt-am [worktree名]
# 输出 HANDLE / WORKTREE / PANE_KEY；字段不全或命中不唯一即失败
bash apt-dir/scripts/orca-resolve.sh apt-am [worktree名] --expect-session <orcaSessionId>
# 额外验证会话未变化，且 agent show places 含当前 tabId:leafId
```

- 可选 worktree 过滤通过 `orca terminal list --worktree name:<名> --json` 缩小范围，零命中不得退回全量；不过滤时跨 worktree 撞名同样失败。
- resolver 默认只依赖 terminal list，不把“寻址成功”冒充“会话身份已验证”。需要连续性时必须用 `--expect-session`，当前 session 缺失、变化、agent show 失败或 places 不含当前 pane 都停止。
- pane 重启可改变 handle；同名 pane 可换了 agent；同一 agent 也可能跨 pane。只有 orcaSessionId 与 places 能回答会话身份问题。
- `title` / `tabTitle` 是展示线索，`agentIdentity` 会滞后，`PANE_KEY` 只是坐标；三者均不替代三层字段。
- chat 会话没有 terminal handle，不能走 terminal resolver；其 session 在 `paneKey` 的 `structured-agent-session-<id>` 前缀中，另按 chat 命令处理。
- 派生台账只用于资源回收；`send-msg.sh` 每次发送都调用 resolver，解析失败时消息可留 inbox，但返回非零且不得调用 terminal send。

## 工具件（2026-11-17 落地，逐条可跑）

| 脚本 | 干什么 | 用法 | 何时跑 |
|---|---|---|---|
| `scripts/orca-resolve.sh` | paneTitle(+worktree) 唯一现查；输出当次 handle；可选 orcaSessionId/places 校验 | `<paneName> [worktree] [--expect-session <id>]` | **每次 Orca 发送前**；禁止缓存结果 |
| `scripts/orca-yolo-check.sh`（本机维护工具，不随安装分发） | 查两侧 artifact 的本地补丁是否还在（CLI 需 `impl/*`；daemon 需 `pi:"--approve"`） | `bash orca-yolo-check.sh [--fix]` | **每次 `orca --version` 变化后**；rc≠0 即补丁被升级覆盖 |
| `scripts/orca-fix-cli-impl.sh`（本机维护工具，不随安装分发） | 补 `out/cli/impl/*`（幂等） | `--check` 只判定 | hooks 报 `Cannot find module './impl/format'` 时 |
| `scripts/orca-pane-snapshot.sh` | 落 `handle / pane_key / identity / connected / title` 快照到 `.apt/` | `--print` 只看不落 | **派单前后各一次**（事后回答"当时那个 pane 是谁"） |
| `scripts/ctx-budget.sh` | 上下文预算预警 | `--json`／`--quiet`（可挂 hook） | 长会话每完成一个交付单元后 |
| `scripts/hermes-isolated.sh` | 每实例独立 `HERMES_HOME`（技能用副本） | `<名> --dry-run` 先看 | 起 hermes agent 实例时 |

**两条实测口径（别按直觉读）**：

1. **本机有两个 artifact，各有各的消费者**：`orca` 启动器指向 `<artifact>/out/cli/index.js`（CLI 侧，需要 `impl/*`），
   daemon 进程的 `--app-version`／`--entry-path` 指向**另一个** artifact（daemon 侧，需要 `pi:"--approve"`）。
   实测 CLI→`…repair-1`（有 impl、无 yolo）、daemon→`0.1.0+033018f7660d`（有 yolo、无 impl）。
   ⇒ **只查"最新那个 artifact"会漏判**，必须按角色分别查（`orca-yolo-check.sh` 已按此实现）。
2. **上下文预算不能量整份 jsonl**：日志保留全部历史（含已被压缩掉的部分），实测整文件 9.4 MB 而当前窗口仅 0.45 MB
   ⇒ 用整文件会把 110K 读成 3M。`ctx-budget.sh` 以最近一次 `"type":"session-meta"` 压缩点为界只量其后字节，
   并在输出里标明基准；token 仍是区间估算（bytes/4 … bytes/2.5），**不是精确值**。
