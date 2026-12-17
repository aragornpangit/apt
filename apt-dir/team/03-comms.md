# 回报协议（平台无关正典）

本节是所有回报、交接、回执与观测通道规则的唯一来源；角色 `SKILL.md`、`team.md`、`ops/comms.md`、`07b-dispatch.md` 只引用本节，不复述。收件箱方向表与写消息命令见 [`../ops/comms.md`](../ops/comms.md)。

## 单线回报

直接子代理只通过派发者提供的原生返回通道向**派发者**回报结果、证据与未决项；跨域问题由共同协调者收口。角色间互连、越级与跨部门直连一律禁止（唯一例外是 [`../ops/comms.md`](../ops/comms.md)「允许方向」表列出的跨线只读/结论消息边：`apt-dm ↔ apt-tm`、`apt-de ↔ apt-tm`、`apt-de ↔ apt-spec-reviewer`；`direct_message_edges` 仅放开消息边，派发边与写权不变），该禁令与拓扑、角色组合和是否启用收件箱无关。阻塞与能力缺失沿同一方向回报，回报包含目标、结论、产物、证据和未决项。

**观测通道沿汇报线逐层持有**：下级 pane / terminal 句柄与实时屏幕只归其直接派发者（`apt-dir` → `apt-dm` / `apt-am` / `apt-tm`；`apt-dm` → `apt-de` / `apt-spec-reviewer` / 其派出的 `apt-ae`；`apt-tm` → `apt-te`；`apt-am` → `apt-ae`），不得索取、转交或越级读取。上级核验只用可复核产物（commit SHA、diff、测试输出、日志路径）；集成 ref 只经工单 commit/push 交接，不开放任何原生、收件箱或 Orca 横向直连。

现有裁定的消息边：DM 可直接派 AE 做一次性取证（派生者汇总、管生命周期，该线 AE 由 DM 收口，不走 AM 报告）；测试线整条归产品侧（DIR 派 TM，TM 向 DIR 回报并自主派 TE）；2026-12-14 用户裁定放开 `direct_dm_tm_allowed` —— **DM ↔ TM 有消息边**，测试结论与 readiness 缺口可直达 DM，不强制经 DIR 中转；2026-12-16 推广 `direct_message_edges` 至跨线只读/结论边：`apt-de ↔ apt-tm`（DE 直问测试结论/环境读数）与 `apt-de ↔ apt-spec-reviewer`（判词证据澄清，评审员只读/结论不派活），均不改变派发边：DM 仍不派 TM、TM 仍由 DIR 派、reviewer 仍只由 DM 派。历史锚点见 [`../ops/comms.md`](../ops/comms.md)。

## 回执三步

发送文本 → 提交 → 复核提交已被接受；缺一步视为未送达，不凭「写入终端」判断送达。**herdr 的提交与复核是同一个动作**：`herdr agent prompt <pane> <text> --wait`（2026-12-14 用户裁定，唯一通道），拿到 `agent_prompted` 才算接受，配 `pane read` 看回复；不退回 `pane send-text` + `pane send-keys enter`（那是敲终端：不经过 agent 提交面，输入框被占时 Enter 会被吞）。Orca 走 `orca terminal send --terminal <id> --text '<msg>' --enter --wait-submit 15`（`terminal send` 默认不追加回车）。平台命令按 [`02-runtime.md`](02-runtime.md) 探测结果选取。

## 长回执与交接件

终端回滚窗口有限，换 harness 或换会话等于换进程，上下文只能靠自述延续：

- 回执超过一屏（约 40 行）时落盘为 `<role>-reply-<YYMMDD>T<HHMM>.md`，终端只回「路径 + 三行结论」。
- `handoff` 由用户在上一会话结束前显式触发：它把当前进展压缩成交接件，供**同一角色**在下一 session 读取后继续，不靠回忆复述。交接件不是跨角色通信渠道，也不是任何角色的开工前置。
- 交接件写证据路径而非结论摘要，接手人凭路径复核。`/tmp` 下的件会丢，关键结论回写仓内证据桶，交接件只留指针。

```markdown
# <角色> 交接 — <主题>（<YYYY-MM-DD HH:MM>）

## 目标与状态
- 目标：<一句话>
- 当前状态：<已完成 / 进行中 / 阻塞>
- 上一动作与结果：<命令或动作> ⇒ <rc / 结论>

## 产物与证据（必须可复现）
| 产物 | 路径（绝对或仓内） | 身份/校验 |
|---|---|---|
| … | … | <sha256 / commit / 文件行号> |

## 未决项（接手人必须知道）
- <待裁 / 待跑 / 待补>

## 口径限制（不得外推）
- <跨包不横比 / 单写者 / 样本 n / 已作废轮次>

## 下一步（按序）
1. …
```

## 工具与技能

按任务选择当前环境可用且适合的工具，不强制供应商、技能包或版本；启用第三方适配器时按 [`../ops/optional-skills.md`](../ops/optional-skills.md) 点名执行。工具不可用时说明影响并采用可验证替代方法，需用户授权的能力不自行放开。加载技能后按 [`02-runtime.md`](02-runtime.md) 探测两轴环境，平台调用方式只在实际使用时读 [`../harness/README.md`](../harness/README.md)。多写者共享文件可启用 [`../ops/file-claim.md`](../ops/file-claim.md) 协调占用，单写者无需额外仪式。

## 公告板与序号交接

交接不复制整篇汇报，只传序号：板是索引，inbox 是事实源。

```bash
bash apt-dir/scripts/board-append.sh --role <角色> --type claim|change|test|done|block \
     --summary "一句话" [--ref "commit SHA/路径"]
bash apt-dir/scripts/board-tail.sh --from <序号>
bash apt-dir/scripts/board-tail.sh --last 8
bash apt-dir/scripts/board-verify.sh
```

序号全项目唯一、单调递增、不重用，由 `board-append.sh` 在 `flock` 内分配，不许手写板；交接写法为 `详见 #000012`。`msg-done.sh` 收口时自动落 `done`。板写失败不阻断收口，但 `board-verify.sh` 报红必须立刻修。板序号与 `04-naming.md` 的票号/验收号是两套序号。
