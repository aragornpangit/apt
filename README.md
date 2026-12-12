# apt

**APT（A Product-team Toolkit，原名 APDT）—— 多角色软件交付技能包（multi-role software delivery skill pack）。**

先看 **[QUICKSTART.md](QUICKSTART.md)**：默认只走 3 个阶段，SPEC/调研/issue/handoff/board 按需启用。

agent-skills 形式：常驻 pane 承载总监/经理，subagent 承载工程师。默认链是 DIR 定义 AC → DM 拆票 → DE 实现 → reviewer 逐票判词 → DM 按 SPEC 集成交付；复杂需求才插入 SPEC、SPEC、调研、readiness 与 TE。

两档：`standard`（默认，DIR + DM + TL + DE + reviewer）/ `full`（完整角色集，含 TE 与 evidence）。Standard 可用 `--with pde,am,ae,te,research,device` 组合能力，不必为一个角色升整套 Full；选档判据见 [QUICKSTART.md](QUICKSTART.md)。

通用协作原则见 [`apt-dir/team.md`](apt-dir/team.md)；可选完整团队拓扑见 [`apt-dir/team/01-org.md`](apt-dir/team/01-org.md)。

## 角色

- `apt-dir`：需求入口、SPEC 起草、任务协调与跨域裁决，并负责逐条 `{seq}.ac{NN}` 的最终闭环。
- `apt-dm`：评估输入、工单拆分、开发安排与授权整合。
- `apt-de`：指定 worktree 功能分支内的实现、测试与 commit（不 merge / push）。
- `apt-reviewer`：同一 SPEC 下的全部 ticket 可由一个未参与实现的 reviewer session 审核，但每票必须有独立 PASS/FAIL/INCONCLUSIVE（子代理）；静态门为 `apt-dir/scripts/review-gate.sh`，规范基线在 `apt-reviewer/references/`（Python / Java / JavaScript / TypeScript / C++，离线可读）。
- `apt-am`：接调研需求后拆分任务（含渠道扫描：契约 `research_channels` 共 12 个，通用 10 个、视觉项目另加 2 个）、并行派多个 AE、复核证据、汇总整合，并把含 Proposal 的报告写入 `docs/analysisDpt/`。
- `apt-ae`：单个取证单元（含指定渠道扫描）的一手来源、可复现结论和证据产物；REA 配套技能 `reverse-engineer-anything` 随仓分发（[`reverse-engineer-anything/`](reverse-engineer-anything/)，离线可读），MCP 未注册时直读其 `SKILL.md` 与 `references/`。
- `apt-pde`：根据**用户已批准 SPEC（含需求正文）** 与调研报告使用 `to-spec` 起草 SPEC。
- `apt-tl`：测试计划工程师（TL，常驻 pane）。**仅 device 轨**产出 testplan：DE 派工前把 AC 转成可执行判定面与纵向交付链，并补设备矩阵和实验协议（软件轨的验证面唯一来源是 SPEC 的 `## 验证面`，不由 TL 起草）；开发线 DONE 后自主派 TE 并收口证据、写测试报告。不执行测试、不判 testplan 结果、不闭环 AC。
- `apt-te`：受限测试执行子代理（Full 内置；Standard 用 `--with device`，已有 READY plan 时也可只加 `te`），由 TL 派发。只按 tl READY 计划，在派发者分配的资源与证据目录内执行；不改计划/产品代码/断言，不判 ticket/AC，只给测试计划 `PASS/FAIL/INCONCLUSIVE` 判词。

角色数量和组合由任务决定。Full 的额外步骤只按需插入；TL 在 Standard 与 Full 都常驻，TE 属 Full 或 Standard add-on，设备执行由 TL 按 READY 计划与 DM 分配的窗口派发。

SPEC 是集成、merge/push 与回滚的粒度，不是 AC 或业务验收颗粒；同一 SPEC 下的全部 ticket 构成评审集合。一个未参与实现的 reviewer session 逐票判 PASS/FAIL/INCONCLUSIVE；非 PASS 时停审、核环境后派新 session，DM 不改判。全票 PASS 后在该 SPEC 的 integration 分支上跑一次完整集成套件、一次 merge/push 和一份集成交付记录；ticket 在该 SPEC 交付成功前保持 `REVIEW`，push 后统一 `DONE`。

## 脚本分层

- 主流程保留：`install-skills.sh`、`check-apt.sh`、`check-closure.sh`、`harness-matrix.sh`、`review-gate.sh`、`worktree.sh`、`init-project.sh`、`publish.sh`。
- 精简保留：`harness-detect.sh`、`runtime-detect.sh`（`apt-dir/scripts/`）；仓级维护脚本 `scripts/install-third-party-skills.sh`、`scripts/fetch-style-baselines.sh`、`scripts/sync-mattpocock-codex-compat.sh`（不随安装分发）。
- 完整脚本清单以契约 `apt-dir/apt_contract.yaml` 的 `core_scripts` / `optional_scripts` 为准，本段只列主流程与精简保留项；漏登记会被 A4/REG 门拦住。
- 可选运行适配器：收件箱、Orca 启动与回收、CodeBuddy 复核健康门、特定二进制兼容补丁；不作为角色开工前置，详见 [`apt-dir/OPS.md`](apt-dir/OPS.md)。herdr 与 Orca 是两个并列的可选运行平台，由 `runtime-detect.sh` 判定后二选一启用；都是 harness 运行环境，不是 harness。常驻角色容量不足时可按 [`apt-dir/ops/helper.md`](apt-dir/ops/helper.md) 派生本体分身（`{角色}-helper`，非角色，两平台皆支持），由本体派活、汇总审核并回收。

## 安装

```bash
npm install -g billion-context --prefix=~/.local
bash apt-dir/scripts/install-skills.sh <项目根>                 # 默认 standard：dir/dm/tl/de/reviewer
bash apt-dir/scripts/install-skills.sh <项目根> --copy
bash apt-dir/scripts/install-skills.sh <项目根> --profile full  # 完整角色集 + TE + evidence + REA
bash apt-dir/scripts/install-skills.sh <项目根> --profile standard --with pde
bash apt-dir/scripts/install-skills.sh <项目根> --profile standard --with research,device
bash apt-dir/scripts/install-skills.sh <项目根> --harness claudecode,codebuddy
bash apt-dir/scripts/install-skills.sh --user --harness all       # 可选：用户级 standard 技能落点
```

安装先检查 Node.js >=20 与 `bili --version`；缺 `bili` 时会自动执行上面的 npm 安装，并校验六条 harness `start_cmd` 都经 `bili <launcher> -- <client>` 进入本机 endpoint 代理。`APT_BILLION_CONTEXT_INSTALL=check` 只检查、不联网安装。

默认使用软链，`--copy` 创建独立副本；`--harness` 只安装指定平台需要的落点。`--user` 把技能链到各 harness 的用户发现根（`.agents/skills`、`.claude/skills`、`.codebuddy/skills`、`.opencode/skills`、`.hermes/skills`），不写用户级权限配置。`--profile standard` 装 5 个默认角色技能（含常驻 TL），`--with` 再叠加正交能力；`device` 同时装 tl 与 TE（TL 已在 standard 内，故主要补 TE），`te` 只用于已有 READY plan 的项目。`--profile full` 装完整角色集（含 TE 与 evidence）及 `reverse-engineer-anything`。安装器写 `.apt-profile`、`.apt-roles`、`.apt-addons` 作为实际安装面，换档或换组合重跑会清掉未选角色目录。

安装末尾默认只跑 **runtime 面的开工门**（契约 `check_registry.runtime_ids`，秒级）；需要全量门时用 `APT_INSTALL_CHECK_ARGS=--full bash apt-dir/scripts/install-skills.sh <项目根>`（等同旧默认）。`--require-artifacts` 依赖不在 runtime 面的 A3 产物目录门，会自动强制全量。日常开发与验收只需 runtime 面，全量门/负控/单测属于技能仓 CI（见「检查」节）。哪道门属于哪一面由 `runtime_ids` 上方的注释定判据，不由本文的秒数决定。

验收闭环：用户确认 AC 语义，DIR 对每条 `{seq}.ac{NN}` 的最终状态负责；reviewer 的 PASS 只是独立证据结论，不是范围或风险接受。

`--copy` 会在 `<项目根>/apt-dir/.apt-install.json` 写一份版本戳（版本 / commit / 安装时间）。技能仓升级后用
`bash apt-dir/scripts/install-stamp.sh check` 自查项目副本是否漂移（rc=1 即需重跑 `install-skills.sh --copy`）；
软链安装不需要这一步，版本恒随技能仓。

建立核心产物目录与可选收件箱（默认同时安装 Standard）：

```bash
bash apt-dir/scripts/init-project.sh <项目根>
```

初始化不是 agent 运行时加载动作。未给 `--skip-skills` 时，它创建目录与可选收件箱并安装 Standard；准备安装 Full 或 add-on 时，先用 `--skip-skills` 建目录，再执行上面的 `install-skills.sh`。`--user` 是独立的用户级发现根，适合跨项目使用；项目本地安装仍以 `init-project.sh` 或带项目根的 `install-skills.sh` 为准。角色加载后先按 `apt-dir/team/02-runtime.md` 探测当前 harness 与其运行平台（herdr / orca 二选一；都不是 harness）；被派发角色只走 harness 原生 subagent。差异文档、收件箱和运行平台适配器只在实际使用时读取 `apt-dir/harness/` 或 `apt-dir/OPS.md`。

### 可选第三方适配器

核心角色可独立安装；一旦启用第三方适配器，其 `names` 清单就是硬依赖。维护仓显式准备并校验：

```bash
bash scripts/install-third-party-skills.sh --bootstrap
bash scripts/install-third-party-skills.sh --check
```

`--bootstrap` 会把两个上游仓 clone 到 **`~/.agents/skills-src/`**（源克隆必须在技能扫描根之外：留在 `~/.agents/skills/` 里会让客户端把上游正本当候选技能，explicit-only 的锁定副本一旦赢得同名冲突，模型就看不到该技能）、生成 explicit-only 解锁副本，并把 13 个技能与 REA 以**自包含副本**铺到各 harness 落点（不再是软链）。普通安装与检查不隐式联网。Android 项目另需给 DM/DE 准备 Android skills 与 platform-tools，见 `apt-dir/ops/optional-skills.md`。

## 检查

```bash
bash apt-dir/scripts/check-apt.sh <项目根>
bash apt-dir/scripts/check-apt.sh --verbose <项目根>
APT_SKILLS_DIR="$PWD" bash apt-dir/scripts/check-apt.sh "$PWD"  # 维护本仓
```

默认只输出失败和摘要。结构事实由 `apt_contract.yaml` 与 `harness_matrix.yaml` 驱动；不使用固定中文句子替代行为验证。

本仓用 `.gitlab-ci.yml` 强制跑结构自检、负控、回归测试与 shell 语法/自证套件——
契约与磁盘漂移（新增脚本未登记）曾直接进 master，把仓库自检带红，故设门禁。

三层门的分工：结构门（本节）管「契约与磁盘没漂移」；能力评测第 1 层
（`bash scripts/run-capability-evals.sh`，CI `evals` job）管「判据抓不抓得住坏产物」
（带标签语料的漏报/误报率）；第 2 层（真实任务 + 人/模型评分，`evals/README.md`）
管「流程产不产出好产物」。三层都绿才谈得上可信。

## 静态门与路径

- `review-gate.sh` 的退出码是结论的一部分：`0`=PASS、`1`=FAIL、`4`=INCONCLUSIVE。**门禁类脚本**（`checks/*.sh`、`check-*.sh`、`review-gate.sh`、`run-negative.sh`）的退出码以契约 `apt-dir/apt_contract.yaml` 的 `exit_codes` 表为准（`2`=用法错、`3`=依赖缺失、`5`=项目配置放行的 SKIP）；运行适配器另有私有码，见各自 usage。
  **INCONCLUSIVE 表示一段可执行检查都没真跑过**（工具全缺、语言未识别），
  不得据此判 PASS。默认 strict：应执行却 SKIP 即为证据缺口并判 FAIL；`--no-strict` 只作兼容旧行为的显式选项，独立评审不得用它凑 PASS。
- 测试结果复用是显式 opt-in：`review-gate.sh --test-cache-dir <root 外目录>` 只缓存成功的测试段；键为 exact `tree SHA + command + tool versions + config hash`，失败、override、INCONCLUSIVE、工具/config 漂移和脏树都不命中。
- **worktree 内脚本一律用绝对路径**：`worktree.sh add` 输出 `APT_SCRIPTS=`，
  或用 `bash <脚本目录>/apt-paths.sh` 现取 `APT_ROOT` / `APT_SCRIPTS` / `APT_SKILLS`。
  worktree 是独立 checkout，里面没有 `apt-dir/`，相对路径必然失效；主工作树的 DM 在项目根可用 `apt-dir/scripts/`。

## 可选运行配置

`.env.example` 提供本地适配器配置示例，`.env` 不提交。仓维护脚本 `publish.sh` 默认只推 `origin`，可用 `--remotes` 或 `APT_PUSH_REMOTES` 显式选择其他 remote；角色交付链中的 DM 仍只推契约指定的 GitLab remote。

Codex 默认经 billion-context 使用 yolo：`bili codex -- codex --dangerously-bypass-approvals-and-sandbox`（连沙箱一并放行）。仅在用户已授权的工作仓使用；需要受限沙箱时显式用 `APT_HARNESS_CMD='bili codex -- codex -a never'` 覆盖。

## 维护

- 版本号单一来源是 `apt-dir/apt_contract.yaml` 的 `version:`；改版本用 `bump-version.sh <X.Y.Z> --date <YYYY-MM-DD>`（同步契约 `version_sources` 的全部条目）。
- **每个版本打一次 tag** `vX.Y.Z` 并推送：下游靠 tag pin 版本；CI 在 tag 流水线里校验 `tag == 契约 version`，不一致即红。
- 变更写进 `apt-dir/CHANGELOG.md`，并说明判据是否变化；被吸收的方案放 `attic/`。

- 角色正文只写职责与完成条件；共享原则以 `team.md` 为唯一来源。
- 文档命名以 `apt-dir/team/04-naming.md` 为正文、契约 `naming_contract` 为机器可读事实源（SPEC `{seq}.ac{NN}-…`、SPEC `{seq}.spc-…`、判据 `{seq}.ac{NN}`、工单 `{seq}.tck{NN}-…`、调研 `{seq}.ana{NN}-…`、证据 `{seq}.ev{NN}-…`，时间戳 `{YYMMDD}T{HHMM}`）。
- 平台机器事实只改 `harness_matrix.yaml`；操作适配器只在对应任务中加载。
- 修改公开技能、脚本接口、契约、矩阵或链接后运行结构检查和相关测试。
- 回归测试：`python3 -m unittest discover -s tests -v`。
- 刷新评审规范基线：`bash scripts/fetch-style-baselines.sh`（五语言原文，带来源/日期/许可证），`--check` 只校验。
- 新增脚本必须登记进契约 `core_scripts` / `optional_scripts`；仓级维护脚本登记进 `repo_scripts`（A6d 校验），否则机检 A4/A6d 判 FAIL（CI 会拦）。
- 旧文档命名迁移用 `apt-dir/scripts/migrate-naming.sh`（默认 dry-run，`--apply` 才移动并改写引用）。
- 自动启动档必须登记进契约 `harness_authorizations`（`auto_mode_authorized` + `scope`），
  否则机检 A5 判 FAIL —— 危险档不能默认成合规项。
- 项目改名 / 换品牌：只改契约 `naming:` 段（项目名、角色前缀、角色集合、旧名白名单），再跑 `bash apt-dir/scripts/rename-project.sh --check`；旧名前缀或旧项目名有残留会被门 NAME 拦住。
- CHANGELOG 仅用于维护，不属于运行时阅读清单。

## 许可证

[MIT](LICENSE) © 2026 aragornpangit。`apt-reviewer/references/` 与 `reverse-engineer-anything/` 含第三方原文，按各自许可证分发，详见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。
