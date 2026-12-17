# 可选：派发模板与平台适配

本文只留派单模板、平台差异与并行派单 `[P]` 检查。3 阶段、评审阶梯与验收处置只认 [`06-workflow.md`](06-workflow.md)；拓扑与派发边只认 [`01-org.md`](01-org.md)；回报与回执只认 [`03-comms.md`](03-comms.md)。按任务裁剪字段，不为简单工作堆砌流程。

## 派单模板

```text
角色与技能：<能力或技能路径>
单元：<一句话目标>
输入：<需求、代码、资料及位置>
边界：<允许与禁止修改的范围；写入范围须对上契约 role_write_scopes>
产物：<位置与格式>
判据：<逐项可测>
验证：<命令、来源或证据要求>
回报：<结果、证据、未决项；只报派发者；不带下级句柄>
约束：<时间、资源、安全或平台要求，按需>
```

回报给产物，不给观测通道。启用第三方适配器时按 [`../ops/optional-skills.md`](../ops/optional-skills.md) 和契约逐项点名；不可用标 `[SKILL_UNAVAILABLE]`，不静默跳过。产物约定压过上游外部 tracker / `.scratch/` / ADR 指令；第三方来源用契约公开 URL，普通派发不隐式联网。

**DE 模板（节选）**：单元 `实现 ticket <票号>`（默认一票一子代理；同 SPEC 微票另列，仍一票一 commit）；输入 SPEC、ticket 路径、判据；边界只改 ticket `touches` 内文件、不碰 GitLab、不 merge/push；验证 `implement` 单票闭环（内部 `tdd` 红绿 → 受影响测试 + 一条关键回归 → `code-review` 作者自检）后 commit，附命令 + 退出码；权威判词由 DM 另派 `apt-spec-reviewer` 给出；回报 SPEC 编号、功能分支、commit SHA、改动文件、判据读数、未决项。**收尾跑 `write-scope-guard.sh --role apt-de --root <WORKTREE> --base <基线> --extra <票面 touches 各前缀>`**（rc=0 才算守住；DE 的产品代码范围不在契约里，靠 `--extra` 传入）。

**两级评审与收尾**（细则只认 [`06-workflow.md`](06-workflow.md) 第 3 步）：DM 以同一 SPEC 的 `review_set` 为集合、派未参与该 SPEC 任一票实现的 `apt-spec-reviewer` 逐票独立判词；条件 SPEC 级终审命中时在 merge 前另派一次 fresh session。非 PASS 返工：DM 先核环境/证据，`FAIL` 修复后优先复用原 session（`same-session` + `reused_from`），`INCONCLUSIVE` 补齐条件续跑，原 session 不可续才派新 `apt-spec-reviewer`。同一票 `FAIL`/`INCONCLUSIVE` 满 2 轮即熔断（票置 `BLOCKED` 升级 DIR）。部分票完成时 DM 可先跑 SPEC `smoke:` 做 per-SPEC 早期集成冒烟（不替代合流后门）。全部票 PASS 后按 ①条件终审 → ② merge → ③ `integration` 分支重跑门（`apt verify --full` 与 `smoke`）→ ④ 一次 push 的次序收尾；任一段 FAIL 不得 push。`tests/e2e/` **不设产出义务**（2026-12-04 用户裁定）：跨票集成由票级评审与条件终审兼顾，不另立 e2e 用例目录，也不派任何测试线角色。

**apt-spec-reviewer 独立评审判词模板（节选）**：单元 `评审同一 SPEC 的全部 ticket 并逐票独立判词`（同 SPEC 的 `review_set` 评审开始后冻结，初判 fresh context，逐票独立判词）；输入 SPEC、票面 commit/diff/判据、候选树与测试证据；边界不 merge/push、不改产品代码/判据；验证逐票 `check-apt.sh` + 关键/低成本影响面，留 rc 与判词产物 `docs/dev/reviews/`，全量套件每个 SPEC 的 integration 分支至多一次；回报每票 PASS/FAIL/INCONCLUSIVE + 证据路径、阻断项。`GATE INCONCLUSIVE`/无证据不得判 PASS；DM 不代写判词，`apt-spec-reviewer` 不改判据凑绿。同票累计 2 轮非 PASS 即熔断，DM 置 `BLOCKED` 升级 DIR。DE↔reviewer 可只读/结论直连澄清证据（不派活）。重判口径（非 PASS：DM 核环境；`FAIL` 修复后优先复用原 session 以 `same-session`+`reused_from` 重判，`INCONCLUSIVE` 补齐条件续跑；原 session 不可续才派新 apt-spec-reviewer）见 [`06-workflow.md`](06-workflow.md)。派单一次给全输入（SPEC/票面/commit/diff/证据路径/判据），回报一次列全阻断项，避免多轮追问。

**TE 模板（节选）**：输入必须是 `docs/test/plan/{seq}.tp{NN}-*.yaml` 的 READY `readiness` 节与 `plan.cases` 用例表、TM 分配的设备窗口与证据目录；边界按票面判据执行采集：只跑计划内命令、只写分配的证据目录，不改产品代码/测试/断言或 testplan；写入范围须对上契约 `role_write_scopes`，收尾前跑 `write-scope-guard.sh --role apt-te --root <WORKTREE> --base <EXPECTED_SHA> --extra <证据目录>`（rc=0 才算守住）；回报计划 ID、用例 ID、命令、退出码、证据路径、未执行项与 testplan 三态判词。派 TE 者写 `--settings .apt/role-settings/apt-te.json` 时引擎按 `Edit(...)` 规则拒绝越界写入，但 bash 重定向不过 Edit 权限面，故 guard 必跑。TM 与 DM 派单同样写明写入范围并按角色跑 guard。

Android 项目派 DM/DE 时按 [`../ops/optional-skills.md`](../ops/optional-skills.md) 检查 `android-cli`、Android skills 与 platform-tools；缺失提醒并协调安装，不静默省略。

调研派发附需求摘要、允许来源、时间/版本窗口与脱敏要求；AM 按契约渠道矩阵拆给 AE（lean 无 AE 时 AM 亲自扫描并留痕），AE 留痕回报，AM 复核分三档并写唯一含 Proposal 报告。领域取证工具由 AE 按任务选择并自担降级；AM 不代办、不透传、不引用具体工具。

## 平台适配

- 优先用平台原生命名子代理、技能注入与完成通知；无法命名时在 prompt 给角色和技能绝对路径。角色形态先于平台：pane 角色见 [`01-org.md`](01-org.md)，派发机制与越权禁令见 [`team.md`](../team.md)。harness 决定怎么派，平台只决定怎么找 pane、怎么收发与回收；机制不可用标 `[UNK]` 回报，禁止改用 `terminal create` / `pane create` / `agent launch` 起被派发角色。
- **收活判据只看子代理的原始回执，不看主会话的转述**：claude / codebuddy 用 `Agent` 工具，判据是那条 `tool_result`（cbc 回执带 `[Agent ID: …]`），不是最终 `result` 文本。取法：`claude -p --output-format json` 读 `subagent_stats.{spawned,completed,failed,by_type}`；`claude -p --output-format stream-json --verbose` 取 `tool_use name=Agent` 与对应 `tool_result`；`codebuddy -p --output-format stream-json` 取 `type=tool_use, name=Agent` 与对应 `tool_result`；pi 用 `subagent` 返回的 `run <id>`。
- pi-coding-agent 用 `pi-coding-agent-agents/`；未安装时 `delegate` + 技能绝对路径。用户级技能发现 ≠ 子代理白名单：子代理白名单须装在 `<root>/.pi/agents/` 或 `~/.pi/agent/agents/`，装错即主会话有技能、子代理报 `Unknown agent`。
- `code-review` / `research` 的上游「子代理」步骤在 APT 里不可执行：契约 `role_tools` 不给 DE / apt-spec-reviewer / AE 子代理工具，作者自检、独立评审与取证一律本进程内联串行，回执写明执行形态，不得声称已并行派子代理；真并行由派发者自己拆成多个子代理任务。
- `code-review` 的加载按 harness：codebuddy invoke；claudecode 命名子代理（`.claude/agents/apt-de.md` / `apt-spec-reviewer.md`）或给绝对路径直读；codex 绝对路径直读；opencode2 单独纯 `@apt-de` / `@apt-spec-reviewer`；pi-coding-agent 用命名 agent。
- 寻址与身份见 [`00-runtime-boundary.md`](00-runtime-boundary.md) 第 2 节；herdr 走 `label → pane_id`，Orca 按 paneTitle（可带 worktree）解析 handle。调用前缀以 [`../harness_matrix.yaml`](../harness_matrix.yaml) 为准，具体机制见 [`../harness/README.md`](../harness/README.md)，仅实际使用时读取。

## 并行派单 `[P]` 检查

- 无依赖的工作单元即并行派发；容量与收益只决定并发度。共享文件、构建目标和设备须协调写者；并行判据是资源冲突，worktree 级约束不构成任务级串行。
- 同一设备同一时刻只允许一个 TE；不同设备可并行，共享资源只串行占用其 I/O 步骤，分析在锁外做。
- 派单模板中写 `[P]` 的单元必须与同批其他 `[P]` 单元无依赖、文件边界不相交；不满足则拆批或改串行。

## 静态声明检查

```bash
bash apt-dir/scripts/ticket-parallel-check.sh --root <项目根> [--batch 089]
```

| 输出 | 处置 |
|---|---|
| `PARALLEL-OVERLAP` | 同 SPEC 内两票 `touches` 相交：拆开（改串行或先合并改动面） |
| `PARALLEL-NO-SCOPE` | `parallel: true` 且 `touches` 空：补 `touches` |
| `PARALLEL CHECK OK` | 声明自洽，可并行派 |

票面写 `parallel: true` 即声明可与同批其他票并行，`touches` 是允许改动的路径前缀。这是静态声明检查，不替代运行时文件占用锁（[`../ops/file-claim.md`](../ops/file-claim.md)）：只在同 SPEC（同票号前缀）内判重叠，跨 SPEC 由 `file-claim.sh` 负责；旧票不写 `parallel` 视为串行，兼容优先，不为过门补 front-matter。
