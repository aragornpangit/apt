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

调研派发附需求摘要、允许来源、时间/版本窗口与脱敏要求；AM 拆 8 渠道给 AE，AE 留痕回报，AM 复核分三档并写唯一含 Proposal 报告。

产品线保持：DIR 拟制 PRD → **用户显式批准该 PRD 版本** → PDE 起草 SPEC → DIR 批准 SPEC → DM。PDE 不得把 DIR 拟制当成用户批准。

## 测试线派发（旁路，不在工作流主链）

**只有用户单独点名才启动**，DIR / DM 不主动派 TM/TE，也不把测试线塞进交付链；主链上的验收由 DM 派 `apt-reviewer` 完成。用户点名时按下表派：

```text
角色与技能：apt-tm（无点名项；派 apt-te 时透传执行纪律）
单元：cross-tickets=<一个 SPEC>；或 cross-spec=<PRD + 至少两个 SPEC>
输入：上游路径与版本、代码仓、integration handoff 绝对路径
边界：只写 docs/test/** 与 tests/e2e/**；不改产品代码/判据，不 merge/push/发布/回滚
产物：计划、报告；handoff 只读，不改写
判据：用例挂接缝并回指上游；cross-spec 使用 PRD 链号且至少两个真实 SPEC 引用
验证：handoff READY + 完整 SHA；每 TE 独立 worktree/证据目录；命令 + 退出码 + 日志
回报：报告路径 + 三行结论 + 缺口；只报点名者，不被主链任何角色调度
约束：TM 串行建/收 worktree；TE 可隔离并行；gate 默认 advisory；失败重跑 3 次
```

派 TE 额外给：测试域、接缝、用例 ID、`WORKTREE`、`EXPECTED_SHA`、`APT_SCRIPTS`、环境命令、资源配额和主树证据目录。TE 先校验工作树根与 HEAD，不自建、切换或销毁 worktree。

独立评审由 DM 派未参与实现者：先读本地基线，再跑默认 strict 的 `review-gate.sh`，最后功能检查；SKIP/INCONCLUSIVE 不得凑 PASS，不执行 merge/push/发布/回滚，只报 DM。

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
- **收活判据只看子代理的原始回执，不看主会话的转述**：claude / codebuddy 用 `Agent` 工具，判据是 `Agent` 那条 `tool_result`（cbc 回执带 `[Agent ID: …]`），不是最终 `result` 文本 —— 主会话倾向自己再 `Read` 一遍再把内容混在「子代理说」里，只看转述会把主会话的活记成子代理的活。取法：`claude -p --output-format json` 读 `subagent_stats.{spawned,completed,failed,by_type}`（`by_type: {"apt-te": n}` 即按角色名派到了）；`claude -p --output-format stream-json --verbose` 取 `tool_use name=Agent` 的输入与对应 `tool_result`；`codebuddy -p --output-format stream-json` 取 `type=tool_use, name=Agent` 的输入与对应 `tool_result`。pi 用 `subagent` 返回的 `run <id>`。
- **角色形态先于平台**：`apt-dir` / `apt-dm` / `apt-am` 是常驻 pane（`apt-tm` 仅用户单独点名时起）；`apt-pde` / `apt-de` / `apt-ae` / `apt-reviewer` / `apt-te` 是 subagent，只能按 harness 原生 subagent / 命名 agent 派发。harness 决定**怎么派**，平台只决定**怎么找 pane、怎么收发与回收**；`orchestration worker-start` 失败（`selector_not_found` / 无匹配）时按 harness 重派，禁止改用 `orca terminal create` / `orca agent launch` / `herdr pane create` 起被派发角色，机制不可用标 `[UNK]` 回报。
- pi-coding-agent 使用 `pi-coding-agent-agents/`；未安装时用 `delegate` + 技能绝对路径，不伪造派发。
- reviewer 加载按 harness：codebuddy invoke；claudecode 命名子代理（`.claude/agents/apt-reviewer.md`，`subagent_type: apt-reviewer`）或未落定义时给绝对路径直读；codex 给绝对路径直读；opencode2 单独纯 `@apt-reviewer`；pi-coding-agent 用命名 agent。
- 每次发送前按当前运行平台实时现查当次地址、撞名/缺失即停、不缓存：herdr 走 `label → pane_id`（[`../ops/runtime.md`](../ops/runtime.md)），Orca 按 paneTitle（可带 worktree）解析 handle（[`../harness/orca.md`](../harness/orca.md)）。调用前缀以 [`../harness_matrix.yaml`](../harness_matrix.yaml) 为准。
- 具体机制见 [`../harness/README.md`](../harness/README.md)，仅实际使用时读取。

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
