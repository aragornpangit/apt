# 可选：第三方技能与 MCP 点名表

项目启用本适配器后才读取；通用工具口径见 [`../team/03-comms.md`](../team/03-comms.md)。本表约束**派发者**，不改写角色 `SKILL.md`：派发对应角色时，必须在 prompt 中按名写出下表技能/MCP。B 增强版另行把「必用技能 + 降级」写进每个角色 `SKILL.md` 并由 A6f 机检复核，两处不冲突：本表管派发点名，SKILL.md 管角色自带要求。

| 角色技能 | 派发者必须点名 / 角色必用 | 用途 |
|---|---|---|
| `apt-dir` | `grilling`（需要澄清时必用；`grill-me`、`grill-with-docs`、`handoff` 按需） | 需求问穿、方案与文档交叉拷问、同角色跨 session 续接 |
| `apt-pde` | `to-spec` | SPEC 落笔 |
| `apt-dm` | `to-tickets`、`implement-spec`（`handoff` 按需） | 评估输入并拆成多张 ticket；`implement-spec` 在 to-tickets 之后按 task graph / frontier 编排整份 SPEC 的派活（merge/push 仍归 DM）；上下文将满时由同角色在后续 session 续接 |
| `apt-de` | `implement`、`tdd`（`code-review` 为自审，独立评审归 reviewer） | `implement` 单票完整闭环（内部调 `tdd` 红绿 + 末尾自审 + commit）；`tdd` 下位必用，红绿循环不得跳过 |
| `apt-reviewer` | `code-review` | 按 ticket 为单位的独立评审 |
| `apt-ae` | `research`、`rea`（REA MCP） | 按渠道一手取证、竞品逆向 |
| `apt-testleader` | `handoff`（常驻 pane，必用） | readiness matrix、实验协议、纵向交付链、测试计划与报告 |
| `apt-te` | 无第三方必用（Full/`device`；已有 READY plan 时也可用 `te`） | 按 READY 计划执行，给 testplan `PASS/FAIL/INCONCLUSIVE` 判词 |
| `apt-am` | 无必用（`handoff` 按需） | 拆调研任务、复核与汇总整合；同角色跨 session 续接 |

角色→技能的机器可读映射在契约 `third_party_skills.role_skills`（A6f 正向机检从此读，不写死在脚本里）。技能名与上游 mattpocock/skills 目录名一致；`rea` 是 REA MCP，不在该仓；上游无 `to-prd`，SPEC 由 `apt-dir` 起草，不由 `apt-pde` 起草。

## 仓内 vendored 技能（随仓分发，2026-11-19）

与上面「用户级安装」清单并行的一层：正文与 `references/` 直接入库，随 `install-skills.sh` 铺到目标项目的技能发现目录（**full 档**；standard 不装，因为 REA 只服务 `apt-ae`）。

| 技能 | 仓内路径 | 上游 | 许可证 | 使用角色 |
|---|---|---|---|---|
| `reverse-engineer-anything`（REA 配套技能） | 仓根同名目录 `reverse-engineer-anything/` | [morluto/rea](https://github.com/morluto/rea) `519547d` · metadata v63 · rea-agents 6.9.0 | MIT | `apt-ae`（必用 `rea` 的回退直读；AM 不透传、不验证） |

- 路径用代码片段不用相对链接：copy 安装时 `apt-dir/` 是实体目录、技能在目标 `.codebuddy/skills`（或同等落点）下，两边相对深度不同，链接必断；角色正文统一用 `../reverse-engineer-anything/SKILL.md`（从角色技能目录解析，link/copy 两种布局都成立）。
- 契约登记在 `third_party_skills.vendored`；A6m 校验「契约 → 目录 → 安装器」三处对齐（目录名 = frontmatter name、有 `references/*.md`、有 `LICENSE`、安装器真的分发）。
- **装技能 ≠ 注册 MCP**：本层只供指令。REA 工具要靠上游 `rea setup` / `rea doctor` 注册 MCP server；未注册时按技能正文的 CLI 回退（`npx -y rea-agents@latest …`），或直接直读本目录 `SKILL.md` 与 `references/` 完成取证。
- 只在结论依赖已发布二进制、打包产物、固件或运行时证据时使用；普通源码仓库的架构分析不上 REA（技能正文首段就写了这条边界）。
- 升级方式：从上游复制 `.agents/skills/reverse-engineer-anything/` 与 `LICENSE` 覆盖，并同步契约的 `upstream_ref` / `upstream_version` / `fetched`；正文逐字复制，不改写不裁剪（`verbatim: true`）。

### REA 用户级缺失处理

REA 的安装、验证与回退**只归 AE**（`apt-ae/SKILL.md` 正典）；AM 收到 AE 的 REA `[SKILL_UNAVAILABLE]` 时
只负责**准备依赖**（显式运行维护仓 bootstrap），不代为安装验证、不透传、不引用 vendored 目录：

```bash
git clone https://github.com/morluto/rea.git ~/.agents/skills-src/rea   # 源克隆放扫描根之外
ln -s ~/.agents/skills/rea/.agents/skills/reverse-engineer-anything \
  ~/.agents/skills/reverse-engineer-anything
test -f ~/.agents/skills/reverse-engineer-anything/SKILL.md
```

仓库根目录本身不是可发现技能；必须链接 `.agents/skills/reverse-engineer-anything`。已有目录不覆盖、不自动 pull；安装失败保留错误并使用上述 vendored 离线回退，不能宣称用户级安装成功。装技能仍不等于注册 REA MCP。

## Android 项目条件依赖（DM / DE）

只有 Android 项目启用。这两个角色开工前须确认 `android-cli`、Android skills 集合和 platform-tools；非 Android 项目不安装、不阻塞。

```bash
# 获取 Android 官方技能仓（也可由维护者集中准备）
gh repo clone android/skills
# 在克隆目录按上游说明把全部技能安装到目标 Android 项目
android skills add --all --project=<Android项目根>
# platform-tools 从官方页下载并配置 PATH 后验证
adb --version
```

- 来源：`https://github.com/android/skills`；真实技能 `android-cli` 位于 `devtools/android-cli/`。`android-skills` 是技能集合/插件名，**不存在名为 `android-skill` 的统一目录**。
- platform-tools 官方下载：`https://developer.android.com/tools/releases/platform-tools`；`adb` 不可用标 `[SKILL_UNAVAILABLE]` 并沿 DM 回报线协调安装。
- 设备写操作仍需项目授权；安装技能或 platform-tools 不等于获得设备安装、卸载、启动、停止权限。

## 派发写法（B 增强版）

- [`../team/07b-dispatch.md`](../team/07b-dispatch.md) 的「角色与技能」行按上表逐项写出，与单元、边界、产物、判据并列。
- 每个角色 `SKILL.md` 边界段自带：必用技能名、按 harness 的调用方式、`[SKILL_UNAVAILABLE]` 降级，三者由 `check-apt.sh` A6f 逐角色硬校验。
- 调用前缀由 [`../harness_matrix.yaml`](../harness_matrix.yaml) 决定，加载规则见 [`../harness/README.md`](../harness/README.md)；子代理加载方式见 [`../team/07b-dispatch.md`](../team/07b-dispatch.md)「平台适配」。
- 未安装或不可用时标 `[SKILL_UNAVAILABLE]` 并回报派发者，改用直读该技能 `SKILL.md` 绝对路径等可验证替代方法，不静默跳过。

## 产物适配（优先级 1 · A 方案）

`to-spec` / `to-tickets` / `grill-with-docs` 上游默认把产物发布到外部 issue tracker、写 `.scratch/`、套用 ADR/triage 约定；`handoff` 上游默认写 OS 临时目录。四者与 apt 的目录/命名约定冲突。约束（契约 `third_party_skills.artifact_adaptation`）：

> 产物按 [`../team/04-naming.md`](../team/04-naming.md) 与 [`../team/05-dirs.md`](../team/05-dirs.md) 落盘，不发布到外部 issue tracker、不写 `.scratch/`、不套用上游 ADR/triage 约定；技能正文与 apt 约定冲突时以 apt 约定为准。

采用「点名表 + 角色 SKILL.md 约束行」而非「apt wrapper 副本」：第三方技能正文只有一处（上游/解锁副本），不引入双源、不随安装分发进目标项目、跨机器一致。代价是技能正文里仍有冲突指令，靠 prompt 中的 apt 约束压过 —— 这也是 B 增强版把约束写进角色自带要求的原因。

## 条件加载层（优先级 3 · 不进硬保证）

以下技能**不写进** `role_skills`、不受 A6f 硬机检约束；只在可用时按 [`../team/07b-dispatch.md`](../team/07b-dispatch.md) 点名，否则标 `[SKILL_UNAVAILABLE]` 并回退到 apt 自带约定（`07-discipline.md` / `05-dirs.md`）。superpowers 登记在 `third_party_skills.conditional_skills`；handoff 是另一类按需续接技能，只登记在 `names` + `explicit_only`。

- **superpowers（三层结合）**：本机仅 claude 官方 plugin `superpowers@claude-plugins-official` v7.0.0 提供，技能在版本化 plugin cache 路径，**未铺到 6 个 harness 的技能发现目录**；ECC / pstack 整套不引入。结合方式按三层，契约登记在 `third_party_skills.conditional_skills`：
  - **层 1 纪律同构（首要）**：`verification-before-completion`（Evidence before claims）、`systematic-debugging`（先找根因）、`using-git-worktrees`（先探测已有隔离）、`dispatching-parallel-agents`（独立上下文、精确构造、不继承会话）已作为判据并入 [`../team/07-discipline.md`](../team/07-discipline.md)，apt 自带、可机检、跨 6 harness 一致，不依赖 plugin。
  - **层 2 条件加载（按角色）**：仅 claudecode 可用时点名 —— `apt-dir`→`brainstorming`（与 `grill-me` 二选一，不并列）、`apt-dm`→`using-git-worktrees` / `dispatching-parallel-agents`、`apt-de`→`systematic-debugging` / `test-driven-development`、`apt-reviewer`→`verification-before-completion` / `requesting-code-review`；其余 harness 标 `[SKILL_UNAVAILABLE]` 回退层 1。
  - **层 3 禁入与排除**：`using-superpowers`（自动路由，与「按需加载」冲突）、`executing-plans` / `subagent-driven-development`（自带子代理拓扑，绕过两级开发线）、`finishing-a-development-branch`（含 merge/push，给 de 会越权）一律不点名；superpowers 不进 `role_skills` / A6f 硬机检（只有 1/6 harness 可用，写进硬保证即成假保证）。
- **handoff**：解锁副本 `~/.agents/skills-unlocked/handoff` 须铺齐全 harness；它是同一角色跨 session 续接的按需第三方技能，登记在契约 `names` + `explicit_only`，不进 `role_skills` / A6f。产物按 `05-dirs.md` 落 `docs/handoff/`，不写上游默认的 OS 临时目录。
- **herdr / orca**：是 harness 运行平台（pane-runtime / ADE），其 CLI 控制说明与内置 guides 不是可点名的 SKILL.md，走 [`../team/02-runtime.md`](../team/02-runtime.md) 适配器路径，不进点名表。

## 落点与前缀

- 13 个技能的清单与 explicit-only 标记在 [`../apt_contract.yaml`](../apt_contract.yaml) 的 `third_party_skills:`；用户级落点由 `harness_matrix.yaml` 的 `skills.dir_user`（opencode2 另含 `dir_project_extra`）推导。`grilling` 既是 `grill-me` / `grill-with-docs` 的转发目标、也是 `apt-dir` 在需要澄清时直接使用的压力访谈技能，`domain-modeling` 是 `grill-with-docs` 的第二个转发目标；三者必须与对应技能一起铺齐，否则转发链断。`tdd` 条件引用的 `codebase-design` 也必须铺到矩阵声明的全部用户级落点，由安装脚本 `--check` 复验。
- 13 个技能的上游来源是契约 `third_party_skills.source_url`：`https://github.com/mattpocock/skills.git`。需要启用适配器时显式运行维护仓 `scripts/install-third-party-skills.sh --bootstrap`，它会 clone 正本、生成 explicit-only 解锁副本、链接全部硬依赖并校验；普通 link / `--check` 不隐式联网。
- 维护仓的 `scripts/install-third-party-skills.sh` 幂等铺设扁平软链并可用 `--check` 复验；各 harness 的调用语法（`/`、`mattpocock-skills:`、`@`、`/skill:`）以矩阵为准。
- 6 个 explicit-only 技能（`grill-me`、`grill-with-docs`、`to-spec`、`implement`、`to-tickets`、`handoff`；`grilling` / `domain-modeling` / `tdd` / `codebase-design` / `code-review` / `research` 上游本就带 `disable-model-invocation: false`）必须指向解锁副本 `~/.agents/skills-unlocked/<name>`，因为上游正本带两道不同的隐藏标记：
  - **`SKILL.md` 的 `disable-model-invocation: true`** —— 效力**按 harness 分档**，只有 claudecode 是硬门（见下表）。`install-third-party-skills.sh --check` 逐落点硬校验这条：六个落点一个带锁的正本都不许留。
  - **`agents/openai.yaml` 的 `policy.allow_implicit_invocation: false`** —— 只有 codex 读这个文件（codebuddy 完全不读 `agents/openai.yaml`），表现为列得出却不加载。
  解锁副本同时剥离两者；explicit-only 缺解锁副本时脚本直接报错，不再静默回退上游正本。

  **带锁正本的实际效力（2026-12-05 逐 harness 实测，夹具为带 `disable-model-invocation: true` 的最小技能）**：

  | harness | 模型/子代理主动调用 | 用户手敲 `/name` | 直读 `SKILL.md` |
  |---|---|---|---|
  | claudecode 2.1.335 | **硬拒**（主会话与子代理同一条 `tool_use_error`，errorCode 4） | 可以 | 可以 |
  | codebuddy 2.189.0 | 可以（`Skill` 主会话与子代理都返回正文） | 可以 | 可以 |
  | hermes 0.23.2 | 可以（`skill_view` 返回正文） | 可以 | 可以 |
  | opencode 2.4.5 | 可以（`Skill` 返回 `<skill_content>`） | 可以 | 可以 |
  | pi-coding-agent 1.8.0 | 子代理白名单注入时**静默丢弃**（不报错，见 `../harness/pi-coding-agent.md`） | 可以 | 可以 |
  | codex 0.173.0 | 拒绝（`Unavailable: … has disable-model-invocation: true`） | — | 可以 |

  故「解锁副本」是六个 harness 的共同要求，但**只有 claudecode 与 codex 会因为带锁而真拦模型调用**；其余四个的锁只是「不被广告」。反过来，即使某处落了带锁正本，角色也不会失能——直读 `SKILL.md` 在所有 harness 上都成立，这正是本表「不可用标 `[SKILL_UNAVAILABLE]` 并直读」的兜底。
- 本适配器是可选件：机检对落点缺失只 WARN，硬保证由安装脚本 `--check` 承担；角色自带要求由 A6f 硬校验。实际技能能否进上下文仍以各 harness 运行时为准；OpenCode v2 的 `@<skill-id>` 已于 5.19.11 在 v2.2.5 收口（判据与证据见维护仓 `apt-dir/CHANGELOG.md`，`@` 纯引用限制见 [`../harness/opencode2.md`](../harness/opencode2.md)）。

## 已知限制（实证）

- 上游正本的 6 个 explicit-only 技能（含 `handoff`）带 `disable-model-invocation: true`；`install-third-party-skills.sh` 铺的 `skills-unlocked` 解锁副本已剥离该字段，可被模型自动调用、也可被 `skills:` 白名单注入。`sync-mattpocock-codex-compat.sh` 生成的 codex 兼容副本只剥离 `allow_implicit_invocation: false`，仍带 `disable-model-invocation`；若该字段导致选中不加载，按直读 `SKILL.md` 处理。
- Codex 0.166 曾出现“列得出但选中不加载”；0.167 未复测，本机虽为 0.170.0 也尚未做当前功能复测。复测前保留 `sync-mattpocock-codex-compat.sh` 兼容副本与直读回退，不宣称已修复。
- 转发式技能（`grill-with-docs` / `grill-me` / `implement` / `tdd`）依赖 Skill 工具二次调用；无 Skill 工具的平台降级为直读子技能文件。
