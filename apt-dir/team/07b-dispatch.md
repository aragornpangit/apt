# 可选：派发模板

按任务裁剪字段，不为简单工作堆砌流程。

```text
角色与技能：<能力或技能路径>
单元：<一句话目标>
输入：<需求、代码、资料及位置>
边界：<允许与禁止修改的范围>
产物：<位置与格式>
判据：<逐项可测>
验证：<命令、来源或证据要求>
回报：<结果、证据、未决项；只报派发者；不带下级句柄>
约束：<时间、资源、安全或平台要求，按需>
```

回报给产物，不给观测通道。启用第三方适配器时按 [`../ops/optional-skills.md`](../ops/optional-skills.md) 和契约逐项点名；不可用标 `[SKILL_UNAVAILABLE]`，不静默跳过。产物约定压过上游外部 tracker / `.scratch/` / ADR 指令。

第三方来源直接使用契约中的公开 URL；需要准备依赖时显式运行 `scripts/install-third-party-skills.sh --bootstrap`，普通派发不隐式联网。REA 的安装、验证与回退**只归 AE**（AM 不代办、不透传、不验证）；AE 缺 REA 时标 `[SKILL_UNAVAILABLE]` 回报，AM 只按 [`../ops/optional-skills.md`](../ops/optional-skills.md) 显式准备依赖，失败时 AE 走仓内 vendored 直读回退。

调研派发附需求摘要、允许来源、时间/版本窗口与脱敏要求；AM 按契约 12 个渠道拆给 AE，AE 留痕回报，AM 复核分三档并写唯一含 Proposal 报告。

产品线保持：DIR 先拟 acceptance_criteria → **用户逐条确认 AC** → DIR 拟制引用确认件的 SPEC → A16 → **用户批准 SPEC（含需求正文）** → PDE 起草 SPEC → DIR 批准 SPEC → DM。

验证线保持：DIR 派 `apt-testleader` 以用户确认 AC 为主键产出 readiness matrix → DIR 批准 → A14 → DM 按纵向交付链拆票。TL 由 DIR 派、向 DIR 回报，DM 不派 TL。readiness 可在 SPEC 批准前从已确认 AC 起草，但只能在已批准 SPEC（含需求正文）/SPEC 上定稿。
首张 DE 开工后 AC 冻结；SPEC 语义变化必须走 APPROVED change-order 并由 A15 放行。

## 测试计划与 TE 执行

原 TM 在 2026-11-26 移出且不恢复。验证设计由 `apt-testleader` 承担。`apt-te` 是 Full 内置或 Standard `device` add-on（已有 READY plan 时也可只加 `te`）的执行子代理。2026-12-07 起测试线的编排由常驻 `apt-testleader` 承担（DIR 派 TL、TL 派 TE），仍不恢复 TM 的测试经理层级：TL 不是「经理之上再套一层」，它就是原本该有的那个编排者；TE 仍无下级 agent。TE 对 testplan 给 PASS/FAIL/INCONCLUSIVE（判词人是 TE）；未参与实现的 `apt-reviewer` 按 ticket 判据独立给票级判词，两层同词不同权。

独立评审由 DM 派未参与实现者：先读本地基线，再跑默认 strict 的 `review-gate.sh`，最后功能检查；SKIP/INCONCLUSIVE 不得凑 PASS，不执行 merge/push/发布/回滚，只报 DM。

**TE 测试执行（2026-12-05 用户裁定）**：

- Full 内置 `apt-te`；Standard 用 `--with device`（已有 READY plan 时也可只加 `te`）。**2026-12-07 用户裁定**：TE 由常驻 `apt-testleader`（TL）自主派发；TL 由 DIR 派发，DM 既不派 TL 也不派 TE；测试线不设独立经理层级，TL 自己就是编排者。
- 输入必须是 `docs/test/plan/{seq}.tp{NN}-*.yaml` 里的 READY `readiness` 节与 `plan.cases` 用例表、TL 分配的设备窗口与证据目录。
- TE 只执行计划内命令，只写证据目录；不改产品代码、不改测试/断言、不改 testplan；对 testplan 输出 PASS/FAIL/INCONCLUSIVE。
- 同一设备同一时刻只允许一个 TE；DM 持锁并负责收尾。reviewer 仍按 ticket 判据独立判定，不能由 TE 代判。
- **写入范围（2026-12-07）**：派单必须写明写入范围，且该范围要能对上契约 `role_write_scopes`。启动会话若带 `--settings .apt/role-settings/apt-te.json`，引擎会按其中的 `Edit(...)` 规则拒绝写入 `docs/pd`、`docs/dev/tickets`、`docs/dev/changes`、`docs/test`、`docs/analyst`、`docs/handoff`；但该 deny 只在带 `--settings` 时生效，且 bash 重定向（`> path`）不过 Edit 权限面。**收尾前必须跑** `write-scope-guard.sh --role apt-te --root <WORKTREE> --base <EXPECTED_SHA> --extra <证据目录>`（rc=0 才算守住；rc=1 逐条列出越界路径），把这条弱强制落成证据。
- 同理，DIR 给 `apt-testleader` 也要写明写入范围（默认 `docs/dev/changes`、`docs/test/plan`、`docs/test/report`），收尾前跑 `write-scope-guard.sh --role apt-testleader ...`；TL 派 TE 时同样要给 TE 的写入范围（`docs/dev/evidence` 下的分给它的子目录）。

**评审与集成**：

- **票级（必做）**：同一 SPEC 的 1–5 张 ticket 组成一个 `tckBundle`，DM 派一个未参与该捆任一实现的 reviewer session，逐票给 PASS/FAIL/INCONCLUSIVE。评审开始后组成冻结；reviewer 跑静态门 + 关键/低成本影响面测试。遇非 PASS，记录判词和阻断原因后停止 session；DM 核 candidate commit、环境、依赖和证据，保留原判词后派新 session。DM 不得改判；改票集即新的交付状态。
- **SPEC 级终审（条件化）**：跨票架构、共享契约或高风险 SPEC 在全部票 `REVIEW` 后、merge 前，再派**未参与本 SPEC 任一票**的 `apt-reviewer`，输入 `main...<集成分支>` 全量 diff + SPEC，查架构一致、跨票重复实现和 `{seq}.ac{NN}` 覆盖。低风险 SPEC 不重复这一层，以一个 `tckBundle` 的集成门收口。
- **测试阶梯**：DE 跑受影响测试 + 一条关键回归；reviewer 跑静态门 + ticket/影响面测试；每个 `tckBundle` 只跑一次全量门。成功结果仅在 tree SHA、命令、工具版本、配置哈希全部一致时复用；任一变化、失败、override 或 INCONCLUSIVE 即重跑。
- **合流树验证**：DM 将一个 `tckBundle` 合并到集成分支，运行 `review-gate.sh --root <集成 worktree>`（默认 strict），SPEC 写了 `smoke:` 的一并执行；合流树与成功结果满足完整 exact cache key 时复用，否则重跑。任一段 FAIL 就不得 push（`revert` 是四权之一，不自动执行，由 DM 按授权处置）。
- `tests/e2e/` **不设产出义务**（2026-12-04 用户裁定）：跨票集成由上面两项兼顾，不另立 e2e 用例目录。该裁定只针对 `tests/e2e/` 这个目录，不含义「测试线不干活」——2026-12-07 起 `apt-testleader` 常驻，其产物落 `docs/test/`，与 `tests/e2e/` 无关。

DM 派 DE 时默认只带本地 ticket；仅启用外部跟踪时，票面才带已由 `gitlab-issue.sh create` 建好的 `gitlab_issue:`。默认一票一个 DE；仅当同一 SPEC、无依赖、文件边界不相交且为微票时，允许 2–3 票交给同一 DE，仍一票一 commit、一票一份证据。reviewer 可在同一 `tckBundle` 内一次审 1–5 票，但每票独立判词。DM 派单模板（节选）：

```text
单元：实现 ticket <票号>（默认一票一子代理；同 SPEC 微批另列，但一票一 commit）
输入：SPEC、ticket 路径、判据；启用外部跟踪时附 gitlab_issue:<n>
边界：只改 ticket `touches` 范围内的文件；不碰 GitLab、不 merge/push
验证：`implement` 单票闭环（内部按 `tdd` 红绿 → 受影响测试 + 一条关键回归 → `code-review` 自审，必须项清零）→ commit；附命令 + 退出码
回报：tckBundle 编号、功能分支、commit SHA、改动文件、判据读数、未决项
```

reviewer 派单模板（节选）：

```text
单元：一个 reviewer session，容器 {seq}.tckBundle{NN}，审核 ticket <票号...>（同一 SPEC，1–5 票；逐票独立 PASS/FAIL/INCONCLUSIVE）
输入：SPEC、各票 commit/diff/判据、候选树与测试证据
边界：只审不实现、不 merge/push、不改判据；未参与本捆任一票实现
验证：逐票 strict review-gate + 关键/低成本影响面；全量套件每个 tckBundle 至多一次
回报：每票 PASS/FAIL/INCONCLUSIVE + 证据路径、阻断项、是否建议停止 session；失败原因按实现/环境/证据分类。DM 只决定停 session、补条件或派新 session，不代改判词。
```

Android 项目派 DM/DE 时按 [`../ops/optional-skills.md`](../ops/optional-skills.md) 检查 `android-cli`、Android skills 集合与 platform-tools；缺失提醒并协调安装，不静默省略。

## 平台适配

- 优先用平台原生命名子代理、技能注入与完成通知；无法命名时在 prompt 给角色和技能绝对路径。
- **收活判据只看子代理的原始回执，不看主会话的转述**：claude / codebuddy 用 `Agent` 工具，判据是 `Agent` 那条 `tool_result`（cbc 回执带 `[Agent ID: …]`），不是最终 `result` 文本 —— 主会话倾向自己再 `Read` 一遍再把内容混在「子代理说」里，只看转述会把主会话的活记成子代理的活。取法：`claude -p --output-format json` 读 `subagent_stats.{spawned,completed,failed,by_type}`（`by_type: {"apt-reviewer": n}` 即按角色名派到了）；`claude -p --output-format stream-json --verbose` 取 `tool_use name=Agent` 的输入与对应 `tool_result`；`codebuddy -p --output-format stream-json` 取 `type=tool_use, name=Agent` 的输入与对应 `tool_result`。pi 用 `subagent` 返回的 `run <id>`。
- **角色形态先于平台**：`apt-dir` / `apt-dm` / `apt-am` / `apt-testleader` 是常驻 pane；`apt-pde` / `apt-de` / `apt-ae` / `apt-reviewer` / `apt-te` 是 subagent，只能按 harness 原生 subagent / 命名 agent 派发。**AE 有两个合法派发者（2026-11-26 用户裁定）**：调研线 `apt-am`（走 SPEC 级、出 `{seq}.ana{NN}` 报告），实施期一次性取证 `apt-dm`（只出证据件 `{seq}.ev{NN}`，不写报告）。**谁派谁收口** —— 派生者汇总整合成果并管理其生命周期（起、停、回收）；下级只向派生者回报。`apt-testleader` 只由 DIR 派发（测试线归产品侧），`apt-te` 只由 `apt-testleader` 派发；TE 没有下级 agent。harness 决定**怎么派**，平台只决定**怎么找 pane、怎么收发与回收**；`orchestration worker-start` 失败（`selector_not_found` / 无匹配）时按 harness 重派，禁止改用 `orca terminal create` / `orca agent launch` / `herdr pane create` 起被派发角色，机制不可用标 `[UNK]` 回报。
- pi-coding-agent 使用 `pi-coding-agent-agents/`；未安装时用 `delegate` + 技能绝对路径，不伪造派发。**用户级技能发现 ≠ 子代理白名单**：`~/.agents/skills/` 只让主会话看见技能，子代理白名单须装在 `<root>/.pi/agents/`（项目）或 `~/.pi/agent/agents/`（`install-skills.sh --user`）；pi-subagents 不扫 `~/.pi/agents/`，装错即主会话有技能、子代理报 `Unknown agent`。
- **`code-review` / `research` 的「子代理」步骤在 APT 里不可执行**：上游 `code-review` 第 4 步要求并行起两个子代理（Standards / Spec 两轴），`research` 要求起后台 agent；而契约 `role_tools` 不给 `apt-reviewer` / `apt-ae` 任何 `Agent` / 子代理工具（`tools:` 是引擎级白名单，见 [`../harness/claudecode.md`](../harness/claudecode.md)）。**两轴评审与取证一律本进程内联串行执行**，回执明写执行形态（`内联：Standards → Spec`），**不得声称已并行派子代理**——这与本页「收活判据只看子代理的原始回执」同源：没发生过的派发不许出现在回执里。要真并行只能由派发者（DM / AM）自己拆成多个子代理任务。
- reviewer 加载按 harness：codebuddy invoke；claudecode 命名子代理（`.claude/agents/apt-reviewer.md`，`subagent_type: apt-reviewer`）或未落定义时给绝对路径直读；codex 给绝对路径直读；opencode2 单独纯 `@apt-reviewer`；pi-coding-agent 用命名 agent。
- 寻址与身份规则见 [`00-runtime-boundary.md`](00-runtime-boundary.md) 第 2 节；平台命令：herdr 走 `label → pane_id`（[`../ops/runtime.md`](../ops/runtime.md)），Orca 按 paneTitle（可带 worktree）解析 handle（[`../harness/orca.md`](../harness/orca.md)）。调用前缀以 [`../harness_matrix.yaml`](../harness_matrix.yaml) 为准。
- 具体机制见 [`../harness/README.md`](../harness/README.md)，仅实际使用时读取。

## 验收处置 / 资源窗口 / 注入面派发

这三类派发有固定分工，避免「DIR 亲自采集、DM 等锁、一判据一票」的串行化。

### 验收处置表

- **触发**：全部票 PASS 时不生成；仅任一票非 PASS、接受风险/范围变化、延期/MUST-NOW 或要求审计轨迹时落表。
- **汇总与落盘**：DM 读 SPEC/SPEC 判据、票面证据、reviewer 报告，是处置表唯一写者。
- **裁决与闭环**：DIR 对每条 `{seq}.ac{NN}` 的最终验收状态负责（用户可代签）；DM 记录裁决；reviewer 只核对 evidence 是否支撑状态，不改状态。reviewer PASS 不等于 DIR 接受范围或风险。
- 输入：判据清单、evidence 目录、未决项；产物：TSV + 阻断项列表。
- 约束：`OUT-OF-SCOPE` / `DEFERRED` 不得写 `PASS`；`DEFERRED` 必须 `owner + due + risk`；`FAIL` / `MUST-NOW` 才阻断签收。

### 资源窗口

- **属主**：DM；DIR / AM 不直接跑采集，需要新数据由属主执行。
- 一个窗口一个脚本，一次采完所有互不冲突的臂；**采完即放锁，分析在锁外**。
- 派发写清：资源、窗口时长、臂与样本数、热态/频率记录、失败处置、收尾（退出/熄屏/恢复设置）。

### 注入面

- **一票做完，不按判据拆**；debug-only，release 不编译；每条注入必须有 host 负向臂。
- 产物：注入开关、host 门、设备跑一次的证据；一次覆盖所有依赖它的判据。

### 验证就绪与 TE 执行

```text
验证设计：apt-testleader（TL），产出 docs/test/plan/{seq}.tp{NN}-…-V{N}.yaml（第 1 节 readiness 判定面、第 2 节 plan.cases 用例表；用例不另建文件）
输入：用户 CONFIRMED 的 acceptance_criteria、已批准 SPEC（含需求正文）/SPEC、目标设备、现有证据
必须：逐 AC 判定面、命令/证据、纵向交付链、AC 冻结、WIP 策略
device 轨另加：设备矩阵、实验协议、ABBA、温控与频率记录
门槛：A14 READY；首张 DE 开工前 DIR 批准

TE 执行：apt-te，仅 apt-testleader（TL）派发；Full 内置，Standard 用 device add-on（已有 READY plan 时也可用 te）
输入：testplan 的 READY readiness 节与 plan.cases、AC/用例 ID、设备窗口、资源锁、WORKTREE/EXPECTED_SHA、证据目录、写入范围
边界：只执行、只写证据；不改代码/测试/计划，对 testplan 判 PASS/FAIL/INCONCLUSIVE，不判 ticket/AC
收尾：write-scope-guard.sh --role apt-te --root <WORKTREE> --base <EXPECTED_SHA> --extra <证据目录>（rc=0 才算守住）
回报：testplan 三态判词、命令、退出码、原始证据、收尾状态、未执行项
```

## 并行派单前的 `[P]` 检查（静态声明）

票面写 `parallel: true` 就是声明"这张票可与同批其它票并行"。声明必须自洽，否则并发只是
把冲突从合流时提前到评审时，代价一样。

```yaml
---
parallel: true
touches:                 # 允许改动的路径前缀；越界即红
  - ncnn-android-yolo11/libyolo/
  - ncnn-android-yolo11/tools/099-zoom-debug-knob/
---
```

派单前必跑：

```bash
bash apt-dir/scripts/ticket-parallel-check.sh --root <项目根> [--batch 089]
```

| 输出 | 含义 | 处置 |
|---|---|---|
| `PARALLEL-OVERLAP` | 同 SPEC 内两票都并行且 `touches` 相交 | **拆开**：改串行，或先合并改动面 |
| `PARALLEL-NO-SCOPE` | `parallel: true` 但 `touches` 为空 | 补 `touches`，否则等于没有约束 |
| `PARALLEL CHECK OK` | 声明自洽 | 可并行派 |

纪律：

- 只在**同 SPEC（同票号前缀）内**判重叠；跨 SPEC 的改动面相交不在此门管（`file-claim.sh` 负责运行时）。
- **旧票不写 `parallel` 即视为串行**，不报错——兼容优先，别为过门去补一堆 front-matter。
- 这是**静态声明**检查，不替代运行时文件占用锁（`ops/file-claim.md`）。
