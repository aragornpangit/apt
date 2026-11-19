# ADE 编排适配器：Orca

Orca 是编排层（ADE），不是 harness：其中运行的仍是 [`../harness_matrix.yaml`](../harness_matrix.yaml) `harnesses:` 段里的某个 agent CLI。共性见 [`COMMON.md`](COMMON.md)；机器事实见矩阵 `ades.orca`（`kind: ade`）；`runtimes:` 与 `ades:` 是并列两段，herdr 不是 Orca 的衬底。仅在实际使用 Orca 编排时读取本文；harness 运行平台由 `runtime-detect.sh` 在加载技能后判定，本文不改 `harnesses:` 段或 `per_harness` 清单。

## 运行时

1. `orca serve --no-pairing --json` 起 headless runtime（前台常驻），`orca open --json` 起桌面端；先 `orca status --json` 确认 `runtime.state=ready`。
2. 未启动时 `status` 报 `stale_bootstrap/disconnected`，`worktree` / `terminal` / `orchestration` 等命令报 `runtime_unavailable`；这是状态问题，不是技能不兼容。
3. Linux 上裸 `orca` 可能是 GNOME screen reader；可执行文件按当前会话规则选择（`ORCA_CLI_COMMAND` / `orca-ide` / `orca-dev`），不要硬编码。

## 技能

- `install-skills.sh <worktree> --copy --harness all` 把 9 个角色技能铺到三处落点；worktree 内 `check-apdt.sh` 应 `ALL_PASS`。
- `orca skills installed --json` 列出用户安装的技能（含 apdt-\*，各带 selector id）；项目级 `.agents/skills` 优先于用户级同名技能。
- `orca skills list/get` 只服务 Orca 自带的版本匹配指南，`skills get apdt-dir` 报 `Unknown skill topic`，不是缺陷。
- `orca skills share` 会发布外链，需 Settings → Share Skills 与用户显式授权，不作为团队通信默认前提。
- 终端里的 agent 若无 Skill 工具（如 pi），按 [`pi.md`](pi.md) 降级为直接读取 `SKILL.md`，不要假设斜杠命令可用。

## 工作区与派发

- 一个实施单元一个 worktree：`orca repo add --path <path>` → `orca worktree create --repo path:<path> --name <name> --setup skip --json`，对应 [`../team/07-discipline.md`](../team/07-discipline.md) 的隔离要求。
- **启动正名用窗格标题，不用 tab 标题**：角色身份落在 `paneTitle`（详情见下节「agent 身份层：paneTitle」）——在终端区右键「设置标题」→「窗格标题」写入 `apdt-dir` / `apdt-am` / `apdt-dm` / `apdt-tm`；`tabTitle` 只作展示，不作身份。部署上仍维持一角色一 tab 一 pane、子代理不改父 pane 标题；`paneTitle` 到 pane 粒度，split 后也能区分。
- `orca agent launch --agent <id> --worktree path:<path> --surface terminal --json` 返回 terminal handle；首轮 prompt 用 `orca terminal send` 注入，不假定启动即接受 prompt。
- **启动档不受矩阵 `start_cmd` 控制**：`agent launch` 用 Orca 自己的参数表（实测 1.4.237：claude / codebuddy `--dangerously-skip-permissions`、codex `--dangerously-bypass-approvals-and-sandbox`、hermes `--yolo`；**pi 与 opencode 原表缺失**，pi 会起成裸 `pi` 停在目录信任提示）。要统一 yolo，用 `orca-launch.sh <harness> --worktree path:<path>` 起终端 —— 它按矩阵 `start_cmd` 下发并登记台账；完成后 `orca-reap.sh` 回收。
- **本机已打 Orca 本地补丁（2026-11-15）**：在 `orcad-artifacts/.../out/cli/index.js` 的 `YW={` 与 `orcad-server.js` 的 `yA={` 后各插入 `pi:"--approve",opencode:"--auto",`，使 `agent launch` 对 6 个 harness 全部走 yolo。原文件留 `.bak-apdt-yolo` 备份，`node --check` 通过。**Orca 升级会覆盖，升级后需重打**；生效需重启运行时（`systemctl --user restart orca-serve`），重启会结束当前所有终端。
- **handle 只归派发者**：`agent launch` / `terminal create` / `orca-launch.sh` 返回的 handle 由发起者持有，不向上级转交，也不接受越级索取。上级要看进展，收产物（commit SHA、diff、测试输出），不读下级屏幕；`orca terminal read` 只对派发者自己派生的终端使用。
- **派生终端要回收**：`orca-launch.sh` 写入 `<项目根>/.apdt/orca-terminals.tsv`，`orca-reap.sh [--role <name>] [--list|--dry-run]` 按台账关闭；手工起的终端用 `orca terminal close --terminal <handle>`。规则见 [`../team/07-discipline.md`](../team/07-discipline.md)「派生资源的生命周期」。
- **投递三步（回执）**：`orca terminal send` 默认**不追加回车**，必须显式 `--enter`；一律用 `orca terminal send --terminal <id> --text '<msg>' --enter --wait-submit 15`，再复核提交回执（send-text → enter → 复核，见 [`../team/03-comms.md`](../team/03-comms.md)，对应 herdr 的 `pane send-text` + `pane send-keys enter` + `pane read`）。`--wait-submit` 只观察已接受的 prompt，超时返回 input-accepted 收据且**不重发**；传输歧义时用返回的 `--retry-request <id>` 原样重发，不要另拼文本。
- 无依赖单元并行派发用 `orchestration task-create` / `dispatch` / `worker-start`；等待用 `terminal wait --for tui-idle`、`orchestration worker-read` / `ask`，避免无意义轮询。
- 子代理只向派发者回报：`orchestration reply` / `send` 指向派发者 handle，worker 完成走 `worker_done`；角色间互连仍按 [`../team.md`](../team.md) 禁止。
- `orchestration task-list` 等命令从 CLI 裸调会报 `no_active_sender_terminal`，需 `--from <自身终端句柄>` 或在 Orca 终端内带 `ORCA_TERMINAL_HANDLE`。
- 并发上限取矩阵 `harnesses:` 的值与 Orca 当前容量的交集，矩阵不另设 ADE 独立上限。

## 与 herdr 适配器的差异

- `send-msg.sh` / `setup-team.sh` 与 `lib-apdt.sh` 的 `apdt_herdr_*` 绑 herdr，在 Orca 里不可用；`msg-done.sh` 只操作文件，可在 Orca 使用；用上文的 Orca 原生命令替代，不伪造多代理。
- 门铃由 `orca terminal send --terminal <id> --text '<msg>' --enter --wait-submit 15` + `orchestration inbox` 承担，替代 `herdr agent prompt`；发送后按三步复核提交。[`../ops/runtime.md`](../ops/runtime.md) 的 pane 布局只适用于 herdr 部署。
- `file-claim.sh` 仍可用于同一 worktree 内多写者协调；跨 worktree 的隔离由 Orca 物理边界保证。

## 实测记录

2026-11-09，Orca 1.4.237：`serve` → `repo add` → `worktree create` → `agent launch --agent pi`。pi 启动屏 `[Skill warnings]` 登记全部 7 个 apdt 技能（当时角色数；现为 9 个，项目级优先）；随后读取 `apdt-dir/SKILL.md` 回报 `version 5.19.7`（当时版本）与工作流第 1 条原文，并明确结论「可用」。

## 运行时稳态：寻址、实例隔离、回收（2026-11-16 实测）

> 本节只写 Orca 运行时纪律，不改 `harnesses:` 段与任何判据。逐条对应本机一手实测。

1. **一角色一 harness，中途不换**：换 harness ＝ 换进程，上下文只能靠自述延续，且 `agentIdentity` 会滞后（曾报 `None`）。要换档就新起 pane 派新角色，不在原 pane 里重启换 CLI。
2. **寻址用 `ORCA_PANE_KEY`（`<tabId>:<leafId>`），不用 handle／`title`／identity**：
   - **agent 的人工身份是 `paneTitle`，不是 `title`**：`title` 是程序／摘要标题（实测被写成过「执行 apdt-dir 命令」「⠋ π - apdt」），tab split 后多个 pane 可能全叫 `pi` ⇒ 只能作线索。
   - `ORCA_TERMINAL_HANDLE` 随 pane 重启（incarnation）失效；发令前用 `orca terminal list --json` 反查当前 handle。
   - `agentIdentity` 会滞后 ⇒ 不作寻址键。
   - 派生台账 `.apdt/orca-terminals.tsv` 已增第 6 列 `pane_key`（`scripts/orca-launch.sh` 写入、`orca-reap.sh` 消费；旧 5 列行按 `-` 补齐）。
   - **Orca 没有 `label` 概念**：人工命名只有 tab 标题与窗格标题两层；前者 tab 级且被摘要覆盖，后者才是 per-pane 稳定身份（下节）。
     `send-msg.sh` 已加 Orca 回退：`APDT_ORCA_TERMINAL` → 台账 `.apdt/orca-terminals.tsv`（角色→handle，校验 handle 仍 live）→ title 精确 → 去前导字形后精确；多命中不猜，改打印候选清单。
3. **命名改走 `paneTitle`；`rename` 只改 tab 标题、`set-pane-title` 在 headless 下写不了**：实测同一 handle 下
   `orca terminal rename --terminal "$ORCA_TERMINAL_HANDLE" --title apdt-dir` ⇒ `ok:true`（tab 级、会被摘要覆盖）；
   `orca terminal set-pane-title` ⇒ `terminal_handle_stale`——这个错误码是误导，真实原因是 headless runtime 无桌面端（文档：「Requires the running Orca desktop」），同一时刻网页 UI 写 `paneTitle` 是成功的。所以：**名称由人在 UI 里设，脚本只读 `paneTitle`**，重设也由人做。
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

## agent 身份层：paneTitle（2026-11-19 实测）

一个 pane 可以没有 agent，也可以换过 agent；`title` 会被对话摘要覆盖，tab split 后多个 pane 还可能同名。**区分 agent 的身份层是窗格标题 `paneTitle`。** herdr 侧同构：对应 `herdr pane rename` 写入的 pane label，见 [`../ops/runtime.md`](../ops/runtime.md)。两平台的口径一致——**程序标题只作线索，人工命名层才是身份**。

- **写入**：网页／桌面端在终端区右键「设置标题」→ 文本框标识「窗格标题」，值落到 runtime（实测 UI 设 `d1` / `d2` 后 `terminal list` 立即可读，不是浏览器本地态）。CLI 的 `set-pane-title` 在 headless 下恒失败（见稳态第 3 条）⇒ **定名与重命名都由人在 UI 做**。
- **读法**：`orca terminal list --worktree <selector> --json` → `terminals[].paneTitle`；`null` 即界面上的「未分配」。
- **显示优先级**：服务端按 `paneTitleUpdatedAt` 与 agent 的 `lastOscTitleAt` 比新决定显示标题，但 `paneTitle` 字段值不变 ⇒ 脚本读字段，不读界面标题。
- **命名格式**：`<role>[.<n>]/<agentType>`，全小写（UI 会把 `D1` 落成 `d1`），如 `apdt-am.1/pi`。同一 pane 换 harness 后名字不变而 `orcaSessionId` 变了，故名字必须带 `agentType` 以便校验漂移。
- **解析纪律**：`paneTitle` 精确匹配 → 命中必须恰为 1 个（无唯一性约束，同名字符串可共存）→ 该 pane 必须有 agent 行（裸 shell 不出现在 `worktree ps` 的 `agents[]`，投递给它等于打空 shell）→ 再从 `agents[].paneKey` 取 `orcaSessionId`、从 `terminal list` 取 `handle`。“有名字” 不等于 “有 agent”。
- **chat 会话不在此列**：chat 没有 terminal handle，`orcaSessionId` 字段为 `null`，身份藏在 `paneKey` 前缀 `structured-agent-session-<sessionId>`；改名走 `orca chat rename --session <id> --name`（对应 `conversationName`），传空名会被拒，等于不可还原。

## 工具件（2026-11-17 落地，逐条可跑）

| 脚本 | 干什么 | 用法 | 何时跑 |
|---|---|---|---|
| `scripts/orca-yolo-check.sh` | 查两侧 artifact 的本地补丁是否还在（CLI 需 `impl/*`；daemon 需 `pi:"--approve"`） | `bash orca-yolo-check.sh [--fix]` | **每次 `orca --version` 变化后**；rc≠0 即补丁被升级覆盖 |
| `scripts/orca-fix-cli-impl.sh` | 补 `out/cli/impl/*`（幂等） | `--check` 只判定 | hooks 报 `Cannot find module './impl/format'` 时 |
| `scripts/orca-pane-snapshot.sh` | 落 `handle / pane_key / identity / connected / title` 快照到 `.apdt/` | `--print` 只看不落 | **派单前后各一次**（事后回答"当时那个 pane 是谁"） |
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
