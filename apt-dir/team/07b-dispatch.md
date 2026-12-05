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

产品线保持：DIR 拟制 PRD → **用户显式批准该 PRD 版本** → PDE 起草 SPEC → DIR 批准 SPEC → DM。PDE 不得把 DIR 拟制当成用户批准。

## 测试线（已于 2026-11-26 整体移出）

原测试线两个角色（测试设计与证据收口 / 单域执行）连同 `docs/test/**`、`tests/e2e/**` 产物目录一并撤出 APT，历史件收在仓根 `attic/2026-11-26-tm-te-attic/`。主链上的验收由 DM 另派未参与实现的 `apt-reviewer` 按 ticket 判据完成；**不再有可点名的测试线角色**，任何「派测试线角色」的说法都属旧结构。

独立评审由 DM 派未参与实现者：先读本地基线，再跑默认 strict 的 `review-gate.sh`，最后功能检查；SKIP/INCONCLUSIVE 不得凑 PASS，不执行 merge/push/发布/回滚，只报 DM。

**两级评审（2026-12-04 用户裁定）**：

- **票级**：一票一派，输入是被审票的 commit + diff + 票面判据（上面那段）。
- **PRD 级终审**：全部票 `REVIEW` 后、merge 前，再派一次**未参与本 PRD 任一票**的 `apt-reviewer`，输入换成 `main...<集成分支>` 全量 diff + SPEC，只查三件：架构与 SPEC 一致、跨票重复实现、`{seq}.ac{NN}` 判据覆盖。终审不改代码，发现问题退回责任票。**这是流程一步、不设机检**（全量 diff 无法可靠机判）。
- **合流后必须重跑**：DM merge 后在集成分支上重跑 `review-gate.sh --root <集成 worktree>`（默认 strict），SPEC 写了 `smoke:` 的一并执行其命令与期望退出码；任一段 FAIL 就不得 push（`revert` 是四权之一，不自动执行，由 DM 按授权处置）。
- `tests/e2e/` **不设产出义务**（2026-12-04 用户裁定）：跨票集成由上面两项兼顾，不另立 e2e 用例目录，也不派任何测试线角色。

DM 派 DE 时票面须带 `gitlab_issue:`（已由 `gitlab-issue.sh create` 建好）；**一票一个 DE**，做完即回执结束，不跨票。DM 派单模板（节选）：

```text
单元：实现 ticket <票号>（一票一子代理，做完即回执退出）
输入：SPEC、ticket 路径、gitlab_issue:<n>、判据
边界：只改 ticket `touches` 范围内的文件；不碰 GitLab、不 merge/push
验证：tdd → implement → code-review（必须项清零）→ commit；附命令 + 退出码
回报：功能分支、commit SHA、改动文件、判据读数、未决项
```

Android 项目派 DM/DE 时按 [`../ops/optional-skills.md`](../ops/optional-skills.md) 检查 `android-cli`、Android skills 集合与 platform-tools；缺失提醒并协调安装，不静默省略。

## 平台适配

- 优先用平台原生命名子代理、技能注入与完成通知；无法命名时在 prompt 给角色和技能绝对路径。
- **收活判据只看子代理的原始回执，不看主会话的转述**：claude / codebuddy 用 `Agent` 工具，判据是 `Agent` 那条 `tool_result`（cbc 回执带 `[Agent ID: …]`），不是最终 `result` 文本 —— 主会话倾向自己再 `Read` 一遍再把内容混在「子代理说」里，只看转述会把主会话的活记成子代理的活。取法：`claude -p --output-format json` 读 `subagent_stats.{spawned,completed,failed,by_type}`（`by_type: {"apt-reviewer": n}` 即按角色名派到了）；`claude -p --output-format stream-json --verbose` 取 `tool_use name=Agent` 的输入与对应 `tool_result`；`codebuddy -p --output-format stream-json` 取 `type=tool_use, name=Agent` 的输入与对应 `tool_result`。pi 用 `subagent` 返回的 `run <id>`。
- **角色形态先于平台**：`apt-dir` / `apt-dm` / `apt-am` 是常驻 pane；`apt-pde` / `apt-de` / `apt-ae` / `apt-reviewer` 是 subagent，只能按 harness 原生 subagent / 命名 agent 派发。**AE 有两个合法派发者（2026-11-26 用户裁定）**：调研线 `apt-am`（走 PRD 级、出 `{seq}.ana{NN}` 报告），实施期一次性取证 `apt-dm`（只出证据件 `{seq}.ev{NN}`，不写报告）。**谁派谁收口** —— 派生者汇总整合 AE 成果并管理其生命周期（起、停、回收）；AE 只向派生者回报。产物不混算：调研报告只归 `docs/analyst/`（AM 单写），票在 `docs/dev/tickets/`。harness 决定**怎么派**，平台只决定**怎么找 pane、怎么收发与回收**；`orchestration worker-start` 失败（`selector_not_found` / 无匹配）时按 harness 重派，禁止改用 `orca terminal create` / `orca agent launch` / `herdr pane create` 起被派发角色，机制不可用标 `[UNK]` 回报。
- pi-coding-agent 使用 `pi-coding-agent-agents/`；未安装时用 `delegate` + 技能绝对路径，不伪造派发。**用户级技能发现 ≠ 子代理白名单**：`~/.agents/skills/` 只让主会话看见技能，子代理白名单须装在 `<root>/.pi/agents/`（项目）或 `~/.pi/agent/agents/`（`install-skills.sh --user`）；pi-subagents 不扫 `~/.pi/agents/`，装错即主会话有技能、子代理报 `Unknown agent`。
- reviewer 加载按 harness：codebuddy invoke；claudecode 命名子代理（`.claude/agents/apt-reviewer.md`，`subagent_type: apt-reviewer`）或未落定义时给绝对路径直读；codex 给绝对路径直读；opencode2 单独纯 `@apt-reviewer`；pi-coding-agent 用命名 agent。
- 寻址与身份规则见 [`00-runtime-boundary.md`](00-runtime-boundary.md) 第 2 节；平台命令：herdr 走 `label → pane_id`（[`../ops/runtime.md`](../ops/runtime.md)），Orca 按 paneTitle（可带 worktree）解析 handle（[`../harness/orca.md`](../harness/orca.md)）。调用前缀以 [`../harness_matrix.yaml`](../harness_matrix.yaml) 为准。
- 具体机制见 [`../harness/README.md`](../harness/README.md)，仅实际使用时读取。

## 验收处置 / 资源窗口 / 注入面派发

这三类派发有固定分工，避免「DIR 亲自采集、DM 等锁、一判据一票」的串行化。

### 验收处置表

- **汇总**：DM 读 SPEC/PRD 判据、票面证据、reviewer 报告，落 `docs/handoff/{seq}-disposition-{YYMMDD}T{HHMM}-V{N}.tsv`。
- **裁决**：DIR（用户可代签）；reviewer 只核对 evidence 是否支撑状态，不改状态。
- 输入：判据清单、evidence 目录、未决项；产物：TSV + 阻断项列表。
- 约束：`OUT-OF-SCOPE` / `DEFERRED` 不得写 `PASS`；`DEFERRED` 必须 `owner + due + risk`；`FAIL` / `MUST-NOW` 才阻断签收。

### 资源窗口

- **属主**：DM；DIR / AM 不直接跑采集，需要新数据由属主执行。
- 一个窗口一个脚本，一次采完所有互不冲突的臂；**采完即放锁，分析在锁外**。
- 派发写清：资源、窗口时长、臂与样本数、热态/频率记录、失败处置、收尾（退出/熄屏/恢复设置）。

### 注入面

- **一票做完，不按判据拆**；debug-only，release 不编译；每条注入必须有 host 负向臂。
- 产物：注入开关、host 门、设备跑一次的证据；一次覆盖所有依赖它的判据。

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
