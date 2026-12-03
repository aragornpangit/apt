# apt

**APT（A Product-team Toolkit，原名 APDT）—— 多角色软件交付技能包（multi-role software delivery skill pack）。**

先看 **[QUICKSTART.md](QUICKSTART.md)**：默认只走 5 步薄路径，PRD/调研/issue/handoff/board 按需启用。

agent-skills 形式：常驻 pane 承载总监/经理、subagent 承载工程师；把 PRD → SPEC → ticket → 实现 → 独立评审 → 集成交接 固化为角色职责、权限边界、产物格式与回报线，用契约与机检保证产物闭合。技能可独立使用，也可组合成团队。

三档：`lite`（单 agent 小改）/ `standard`（默认，DIR + DM + DE + reviewer）/ `full`（7 角色 + 调研 + issue + handoff）；升档判据见 [QUICKSTART.md](QUICKSTART.md)。

通用协作原则见 [`apt-dir/team.md`](apt-dir/team.md)；可选完整团队拓扑见 [`apt-dir/team/01-org.md`](apt-dir/team/01-org.md)。

## 角色

- `apt-dir`：需求入口、PRD 起草、任务协调与跨域裁决。
- `apt-dm`：评估输入、工单拆分、开发安排与授权整合。
- `apt-de`：指定 worktree 功能分支内的实现、测试与 commit（不 merge / push）。
- `apt-reviewer`：以 ticket 为单位的独立评审（子代理，不参与被审实现）；静态门为 `apt-dir/scripts/review-gate.sh`，规范基线在 `apt-reviewer/references/`（Python / Java / JavaScript / TypeScript / C++，离线可读）。
- `apt-am`：接调研需求后拆分任务（含渠道扫描：契约 `research_channels` 共 12 个，通用 10 个、视觉项目另加 2 个）、并行派多个 AE、复核证据、汇总整合，并把含 Proposal 的报告写入 `docs/analyst/`。
- `apt-ae`：单个取证单元（含指定渠道扫描）的一手来源、可复现结论和证据产物；REA 配套技能 `reverse-engineer-anything` 随仓分发（[`reverse-engineer-anything/`](reverse-engineer-anything/)，离线可读），MCP 未注册时直读其 `SKILL.md` 与 `references/`。
- `apt-pde`：根据**用户已批准 PRD** 与调研报告使用 `to-spec` 起草 SPEC。

角色数量和组合由任务决定，不要求固定组织、pane 或目录。默认产品线是 DIR 按需派 AM 调研 → AM 写含 Proposal 的报告 → DIR 拟制 PRD → **用户批准 PRD** → PDE 写 SPEC → DIR 批准。开发线是 DM 拆 ticket 并建开发 worktree → DE 实现和 commit → reviewer 独立审核 → DM merge/push、标 DONE，并把完整 `merge_commit` 原子写入 `docs/handoff/{seq}-integration-{YYMMDDHHMM}-V{N}.md`。**DM 亦可就地派 `apt-ae` 做实施期调研分析**（2026-11-26 用户裁定）：由 DM 汇总整合 AE 成果并管理其生命周期，产物落 `docs/dev/`（调研分析在 `analyst/` 子目录），与 AM 的 `docs/analyst/` 不混算。**测试线已于 2026-11-26 整体移出**（原 TM/TE 两个技能连同产物目录一并撤出，历史件收在 `attic/`），主链验收由 DM 另派未参与实现的 `apt-reviewer` 按 ticket 判据完成。merge、push、回滚、发布四权都只归 DM。多 pane 适配器按需启用，见 [`apt-dir/ops/runtime.md`](apt-dir/ops/runtime.md)。

## 脚本分层

- 主流程保留：`install-skills.sh`、`check-apt.sh`、`check-closure.sh`、`harness-matrix.sh`、`review-gate.sh`、`worktree.sh`、`init-project.sh`、`publish.sh`。
- 精简保留：`harness-detect.sh`、`runtime-detect.sh`（`apt-dir/scripts/`）；仓级维护脚本 `scripts/install-third-party-skills.sh`、`scripts/fetch-style-baselines.sh`、`scripts/sync-mattpocock-codex-compat.sh`（不随安装分发）。
- 完整脚本清单以契约 `apt-dir/apt_contract.yaml` 的 `core_scripts` / `optional_scripts` 为准（现 48 个），本段只列主流程与精简保留项；漏登记会被 A4/REG 门拦住。
- 可选运行适配器：收件箱、Orca 启动与回收、CodeBuddy 复核健康门、特定二进制兼容补丁；不作为角色开工前置，详见 [`apt-dir/OPS.md`](apt-dir/OPS.md)。herdr 与 Orca 是两个并列的可选运行平台，由 `runtime-detect.sh` 判定后二选一启用；都是 harness 运行环境，不是 harness。常驻角色容量不足时可按 [`apt-dir/ops/helper.md`](apt-dir/ops/helper.md) 派生本体分身（`{角色}-helper`，非角色，两平台皆支持），由本体派活、汇总审核并回收。

## 安装

```bash
bash apt-dir/scripts/install-skills.sh <项目根>                 # 默认 standard：dir/dm/de/reviewer
bash apt-dir/scripts/install-skills.sh <项目根> --copy
bash apt-dir/scripts/install-skills.sh <项目根> --profile full  # 7 角色 + REA
bash apt-dir/scripts/install-skills.sh <项目根> --harness claudecode,codebuddy
```

默认使用软链，`--copy` 创建独立副本；`--harness` 只安装指定平台需要的落点。`--profile lite` 只装 `apt-lite`；`--profile standard` 只装 4 个默认角色技能；`--profile full` 装 7 角色 + `reverse-engineer-anything`。换档重跑会清掉上一档的残留技能目录。安装器负责技能落点与结构检查，不创建产品目录；维护日志和变更历史不进入核心安装。安装末尾默认只跑 **runtime 面的 9 道开工门**（约 12s）；需要全量门时用 `APT_INSTALL_CHECK_ARGS=--full bash apt-dir/scripts/install-skills.sh <项目根>`（约 26s，等同旧默认）。日常开发与验收只需 runtime 面，全量门/负控/单测属于技能仓 CI（见「检查」节）。

`--copy` 会在 `<项目根>/apt-dir/.apt-install.json` 写一份版本戳（版本 / commit / 安装时间）。技能仓升级后用
`bash apt-dir/scripts/install-stamp.sh check` 自查项目副本是否漂移（rc=1 即需重跑 `install-skills.sh --copy`）；
软链安装不需要这一步，版本恒随技能仓。

显式安装项目技能并建立核心产物目录与可选收件箱：

```bash
bash apt-dir/scripts/init-project.sh <项目根>
```

初始化不是技能加载步骤；它会安装项目技能、创建核心产物目录，并建立可接收件箱。角色加载后先按 `apt-dir/team/02-runtime.md` 探测当前 harness 与其运行平台（herdr / orca 二选一；都不是 harness）；被派发角色只走 harness 原生 subagent。差异文档、收件箱和运行平台适配器只在实际使用时读取 `apt-dir/harness/` 或 `apt-dir/OPS.md`。

### 可选第三方适配器

核心角色可独立安装；一旦启用第三方适配器，其 `names` 清单就是硬依赖。维护仓显式准备并校验：

```bash
bash scripts/install-third-party-skills.sh --bootstrap
bash scripts/install-third-party-skills.sh --check
```

`--bootstrap` 会把两个上游仓 clone 到 **`~/.agents/skills-src/`**（源克隆必须在技能扫描根之外：留在 `~/.agents/skills/` 里会让客户端把上游正本当候选技能，explicit-only 的锁定副本一旦赢得同名冲突，模型就看不到该技能）、生成 explicit-only 解锁副本，并把 12 个技能与 REA 以**自包含副本**铺到各 harness 落点（不再是软链）。普通安装与检查不隐式联网。Android 项目另需给 DM/DE 准备 Android skills 与 platform-tools，见 `apt-dir/ops/optional-skills.md`。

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
- **worktree 内脚本一律用绝对路径**：`worktree.sh add` 输出 `APT_SCRIPTS=`，
  或用 `bash <脚本目录>/apt-paths.sh` 现取 `APT_ROOT` / `APT_SCRIPTS` / `APT_SKILLS`。
  worktree 是独立 checkout，里面没有 `apt-dir/`，相对路径必然失效；主工作树的 DM 在项目根可用 `apt-dir/scripts/`。

## 可选运行配置

`.env.example` 提供本地适配器配置示例，`.env` 不提交。`publish.sh` 默认只推 `origin`，可用 `--remotes` 或 `APT_PUSH_REMOTES` 显式选择其他 remote；发布频率和授权遵循项目策略。

Codex 默认使用 yolo：`codex --dangerously-bypass-approvals-and-sandbox`（连沙箱一并放行）。仅在用户已授权的工作仓使用；需要受限沙箱时显式用 `APT_HARNESS_CMD` 覆盖为 `codex -a never`。

## 维护

- 版本号单一来源是 `apt-dir/apt_contract.yaml` 的 `version:`；改版本用 `bump-version.sh <X.Y.Z> --date <YYYY-MM-DD>`（同步 team.md 与 7 份 SKILL.md）。
- **每个版本打一次 tag** `vX.Y.Z` 并推送：下游靠 tag pin 版本；CI 在 tag 流水线里校验 `tag == 契约 version`，不一致即红。
- 变更写进 `apt-dir/CHANGELOG.md`，并说明判据是否变化；被吸收的方案放 `attic/`。

- 角色正文只写职责与完成条件；共享原则以 `team.md` 为唯一来源。
- 文档命名以 `apt-dir/team/04-naming.md` 为正文、契约 `naming_contract` 为机器可读事实源（PRD `prd{seq}-…`、SPEC `spc{seq}-…`、工单 `spc{seq}.tck{NN}-…`、工单期调研 `spc{seq}.tck{NN}.ana{NN}-…`，时间戳 `YYMMDDHHMM`）。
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
