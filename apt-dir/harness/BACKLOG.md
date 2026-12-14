# 各 harness 改善清单（BACKLOG）

> 来源：六 harness 端到端实测（历史测试报告已清理，不随安装分发）。
> 只留未收口项；`DONE` 项已融进仓，见 CHANGELOG。每项必须写「判据」。
> O5（OpenCode v2 `@<skill-id>`）已于 5.19.11 收口，三条判据与证据见 CHANGELOG。

| # | 项 | 判据 | 状态 |
|---|---|---|---|
| X3 | codex `spawn_agent` 载荷不送达 —— **根因已定位（2026-12-14，0.177.1）**：不是「没派发」，是**派发出去的 prompt 走 `encrypted_content` 通道**，第三方网关解不开，子代理只收到 `Payload:` 空壳。证据：子代理 rollout `~/.codex/sessions/2026/12/14/rollout-2026-12-14T16-13-49-01a2739d-782d-73d2-879e-ec60ebcc88cc.jsonl` 的 ordinal 10 —— `Message Type: NEW_TASK / Task name: /root/probe1 / Sender: /root / Payload:` 是明文 `input_text`，紧随一个 `type: encrypted_content`（152 字节密文），**明文里没有任务正文**；子代理随即回 `What would you like me to work on in /tmp/x3probe?`。同一份 rollout 的父会话侧任务正文也只出现在 `reasoning` 的密文块里。⇒ 走 ChatGPT 后端（能解密）可用，走任何第三方 `base_url` 必废；**不是配置开关问题**：`features.multi_agent_v2.encrypt_messages` / `.plaintext_messages` / `.disable_encryption` 三个猜测键全部报 `unknown configuration field`，`-c` 里没有对应字段，`wire_api = "chat"` 也已不再被支持（`set wire_api = "responses"`）。 | 用**官方 ChatGPT 后端 + v2 模型**执行最小载荷派发→`wait_agent`→核对完整 prompt 与回报并留证据；通过前不改判。第三方网关场景按「结构性不可用」处理，不要再花时间调 `-c` | **BLOCKED（上游通道能力缺失，非本仓代码）**：第三方网关下 `spawn_agent` 恒不可用，本 pane 代行或换 harness 承载（见下方三档兜底）；只有换回官方后端才值得重测 |
| D1 | `DESIGN.md` §3 产物 schema 化（P2）：ticket、acceptance_criteria、verification_readiness、change_order、acceptance_disposition 已有 schema 与对应门；其余六类仍无 schema 与门校验；能力评测第 1 层现有 7 例（含 ticket 字段缺陷） | ① 每类产物一份 schema 到 `apt-dir/artifacts/`，字段分标识/内容/证据三类；② **新增真正读产物文件的门**，按 schema 校验必填并重放证据块（cmd/exit/sha），删一个必填字段必须红；③ 门落地后在 `run-capability-evals.sh` 补对应产物缺陷语料，恢复有区分度的 recall 度量 | **部分落地（2026-12-05）**：已落地 ticket（A12）、acceptance_criteria（A16）、verification_readiness（A14）、change_order（A15）、acceptance_disposition（A13）及 `ticket_missing_fields` 语料；剩余 SPEC/REVIEW/HANDOFF/TEST-REPORT/RESEARCH 与「证据块重放」PENDING（owner：DM 拆票→DE 实现→reviewer 独立验收） |
| D2 | `role_permissions` 四条 debt 无执行者：`apt-ae` 不改产品代码（write 路径无关）、`apt-am` 不写产品代码（`enforced_by: none`）、`apt-de` 不得 push/merge 在 pi 侧无执行者（pi 只有工具名 deny，表达不了「bash 里禁某条命令」）、`apt-dm` merge/push 按授权范围执行（2026-11-30 审计：原挂 `gate_exists: 16-a6i-workflow.sh` 是**假执行者**——A6i 只做结构文本断言，不执行授权范围；2026-12-14 改 `none` 计入 debt） | ① AM 若未来上命名子代理，复用 `*_agent_tools` 执行者（与 claude/cbc 同构）；② DE pi 侧改可机检判据：CI 校验 push 来自允许分支/author，或 worktree 分支保护；③ DM 授权范围：CI 校验 push 来自允许分支/author + remote 白名单（与②同构）；④ 收口前不得按「已保证」对外讲，只按 debt 讲 | **DEBT**（已诚实登记在契约；owner：DIR 授权机制、DM 落地 CI 判据） |
| D3 | `DESIGN.md` §7 `apt trace <ticket>` 生命周期可观测：全仓仅在该文档出现，无实现 | `apt trace <ticket>` 能从 git + artifacts 重建 ticket 当前卡点：worktree/branch → commits → review verdict → merge/push；不靠人工台账 | **PENDING**（设计项，未落地；owner：DM 拆票→DE 实现） |

## codex 子代理兜底：`codex exec` 非交互进程（2026-11-25 实测 codex-cli 0.172.0）

`spawn_agent` 不通（X3）时的替代通路，**按优先级三档**（三档的完整口径与代码已收进
[`codex.md`](codex.md) 的「多 subagent」一节，此处只留判据与状态）：

1. **`codex exec` 一次性进程** —— 实测可用：`codex exec --dangerously-bypass-approvals-and-sandbox -C <worktree> '<prompt>'`
   能执行命令并把 stdout 带回（最小探针 `echo SUB_OK` 于 1.6s 内返回），技能按项目目录 `.agents/skills/` 正常加载。
   加 `--json` 可取结构化事件、`-o <file>` 取末条消息、`--ephemeral` 不落会话文件。
   **边界**：它是独立进程，不共享主会话上下文，也不受 `[agents] max_concurrent_threads_per_session` 管控；
   因此它只能承担**互不依赖、需要进程隔离的独立单元**，不能当「在主会话里开子代理」用。
   与 `codex.md` 的「不用嵌套进程伪造团队」不冲突的前提是：**派发方显式声明这是 X3 的兜底**，
   输出按「外部进程的独立结论」归档，不假装成主会话的子代理回报；需要共享上下文的活仍由本 pane 自代。
2. **主 pane 自代** —— 记 `[SUBAGENT_UNAVAILABLE]`，零新增机制，代价是并行度归零；多单元任务串行执行。
3. **换 harness 承载该角色** —— claude（`Agent`，`.claude/agents/<role>.md` 命名子代理，`subagent_type` 直接写角色名）、codebuddy（`Agent`，`.codebuddy/agents/<role>.md` 命名子代理，`type` 直接写角色名；未铺时退回 `general-purpose` + prompt 点名）、pi（`subagent` + `.pi/agents/<role>.md` 命名子代理）三家子代理均已实测跑通闭环，可作为结构性规避。

收口判据：X3 主判据（原生 `spawn_agent` 闭环**且载荷明文送达**）在**官方 ChatGPT 后端**上通过后，
本节的第 1 档降为「可选并行手段」，不再是兜底。第三方网关（如 `unv-ty`）**永远达不到**该判据 ——
prompt 走 `encrypted_content`，见 X3 行的根因证据；不要再拿第三方网关重测同一件事。

## 运行适配器私有退出码未统一文档化 —— **已收口（2026-12-14）**

门禁类脚本的退出码由契约 `exit_codes` 统一（0/1/2/3/4/5）。运行适配器另有私有码
（`close-helper` 的 rc=3「有未读回报不关」、`ctx-budget` 的 rc=5「已达动作线」、
`spawn-helper` 的 rc=5「建了但解析不到 handle」等），这些从契约表推不出来。

收口方式：**不是逐个人补文档，而是加一道门**。A5b（`checks/08-a5b-platform.sh`）新增断言
「凡脚本里出现 `exit 4` / `exit 5`，头部必须有『退出码』段」，判据取「用了私有码就必须声明」，
只用 0/1/2/3 的与契约表一致、不强制重写。负控：删掉 `setup-team.sh` 的退出码段 ⇒ 必须红且命中
`头部未声明含义：setup-team.sh`（该负控首次写成时红对了但**没命中 token**，run-negative 报
blind=1 —— 原因是多脚本命中时逐条 `ok` 而 `bad` 只出一条，verify 的 token 匹配需要逐行；
已把清单改成逗号连接一行，blind 归零）。

本次补齐的 8 个脚本：`setup-team.sh` / `close-helper.sh` / `ctx-budget.sh` / `hermes-isolated.sh` /
`orca-launch.sh` / `orca-pane-snapshot.sh` / `spawn-helper.sh` / `orca-fix-cli-impl.sh`。
README 的「门禁类脚本」措辞可保持，因为私有码现在自带权威说明。

## pi-coding-agent 派发没有平台原生通道 —— **已收口（2026-12-14 复测 pi 1.10.0 + pi-subagents 0.90.0）**

原结论（2026-11-22 实测 pi 1.5.2）：无 `delegate` 工具、不消费 `.pi/agents/*.md`，只能另起进程
`--no-skills --skill <白名单>` + 模板正文作 system prompt，漏注入即静默降级为「技能不存在」。
**该结论在 1.10.0 上已不成立**，实测推翻：

- 装 `npm:pi-subagents` 后**有原生 `subagent` 工具**，并**直接消费项目 `.pi/agents/*.md`**：
  在 `/tmp/pitest/.pi/agents/probe.md` 放一个 `name: probe` 的定义，主会话 `subagent({agent:"probe"})`
  即派发成功（子代理执行 `echo PI_SUBAGENT_OK` 原样回报，Mission `f7587d61`，4.3s，配额 1/64）。
  缺定义时的报错也很有用：会列出可用清单（builtin 13 / user agents / project agents）并指出最近的可替代 agent，
  不是静默失败。
- 因此「薄封装脚本」这个收口方向**不必做了** —— 规格已经是可执行能力，桥在扩展里。
- 落点纪律不变（实测确认）：项目 `<root>/.pi/agents/`、用户 `~/.pi/agent/agents/`；**不扫** `~/.pi/agents/`。
  本机 `~/.pi/agent/agents/` 现有 apt 的 5 个 agent 角色（ae/de/pde/reviewer/te），与契约一致
  （dir/dm/am/tm 是 pane 角色，不需要子代理定义）。`gen-role-agents.sh --check` rc=0。
- 保留仍需注意的点：扩展没装时会退回旧路径（另起 pi 进程 + 白名单），此时漏注入白名单仍是静默降级 ——
  所以矩阵 `required_extensions` 仍要求 `npm:pi-subagents`，A17 门继续守它。

## REA 通道可达 ≠ 后端就绪（2026-11-22 实测）

pi-coding-agent 侧 `mcp:rea` 修好后，AE 子代理能用 255 个 `mcp__rea__*` 工具；但该机的 REA **分析后端**未配置：
`binary_session` 报告 ghidra/ida/kuna `not_configured`、hopper 可执行文件缺失（`/opt/hopper/bin/Hopper`），
`list_documents` / `binary_overview` 均为 `target_required`（需先 `open_binary`）。
即：通道与工具面已就绪，真实取证要先装/指一个分析后端，否则 AE 只能做静态文件级取证（`inspect_binary` 等）。
建议在 AE 的验收标准里区分「通道可达」与「后端可用」，别把后者当前者的前置。

## `tdd` 引用的 `codebase-design` 不在任何落点 —— **已收口（2026-11-22 定案，2026-12-14 复核五落点全在）**

扫描全部已落地技能正文的交叉引用，唯一的悬空引用是 `tdd` → `codebase-design`
（`~/.codebuddy/skills/{grill-me,grill-with-docs,implement}` 的转发目标 `grilling` / `domain-modeling` /
`code-review` / `tdd` 都在）。`codebase-design` 只存在于上游源克隆 `~/.agents/skills-src/mattpocock-skills/skills/engineering/`，
当时 5 个 harness 的用户级落点与项目级落点均无（契约 `names` 当时是 10 个，它没进；截至 2026-12-06 为 12 个）。

影响：`tdd` 正文让它「call the Skill tool with "codebase-design" for the vocabulary」；Skill 工具会报未知技能，
直读 `SKILL.md` 也拿不到。已把降级要求写进点名表（`ops/optional-skills.md`）。
**已定（2026-11-22）**：选 ① 铺上它 —— 契约 `names` 当时 → 11，`scripts/install-third-party-skills.sh` 当时已铺到 5 个 harness 用户级落点、`--check` ALL_LINKED，CodeBuddy 侧 Skill 通道实测可直接加载 `codebase-design`；文档里「10 个」的口径已同步为 11（截至 2026-12-06 为 12 个）。

**2026-12-14 复核**：`~/.agents` / `~/.codebuddy` / `~/.claude` / `~/.opencode` / `~/.hermes` 五个用户级落点全部存在 `codebase-design/`，`--check` ALL_LINKED ⇒ 悬空引用已消除，本节仅留作历史判据记录，不再是待办。

## 硬规则的确定性分层与 debt 清单（2026-11-22）

一条约束的确定性 = **它最靠前那个执行者的确定性**，顺序是：

```
平台工具面（引擎拒绝） > 服务端 CI（不可绕过） > 本地 hook（可 --no-verify） > 门（跑了才有效）
                        > 数据 + 生成器（0，是放大器） > 散文 md（0，概率性）
```

载体不决定强弱，**消费者**决定：同一份 yml，被平台读 > 被 CI 读 > 被门读 > 没人读（=0）；
被门断言的 md 其确定性等于那道门。

`role_permissions:` 把每条硬规则的执行者登记在案，A8 门（`checks/24-hardrules.sh`）校验
①类型合法 ②声明的执行者**真在执行**（`pi_coding_agent_tools_exclude:` 会去读模板 tools 行、`ci_job_exists:`
会去读 `.gitlab-ci.yml`、`gate_exists:` 会去读 registry 级别）；无执行者（`enforced_by: none`）
一律 WARN 并计入 debt。

硬规则与 debt 的当前数量由 A8 门实测输出，不在文档里写死（2026-12-14 实测：17 条硬规则、
有执行者 13 / debt 4）。当前 4 条 debt 为：`apt-ae` 不改产品代码（write 路径无关）、
`apt-am` 不写产品代码、`apt-de` 不得 push/merge 在 pi 侧（pi 只有工具名 deny，无法表达
「bash 里禁某条命令」）、`apt-dm` merge/push 按授权范围（2026-11-30 审计认定为假执行者，
2026-12-14 改 `none` 计 debt）。
只读面在三侧都已是引擎级：pi `inheritSkills` 模板 tools、claudecode `.claude/agents/`、codebuddy `.codebuddy/agents/`
（后两者同一份 `role_tools` 生成，A6n / A6o 抓漂移，A8 的 `claudecode_agent_tools` / `codebuddy_agent_tools`
真去读定义文件的 tools 行）。debt 不是"已保证"，讲的时候不要按保证讲。
收口方向：① 把「不得改断言 / 不得 push」定义成 diff 级判据放进 CI（按路径 / 分支的机检），而不是继续写在 md 里；
② `apt-am` 目前没有任何引擎级约束 —— 若将来把它们也做成命名子代理，可复用同一套 `*_agent_tools` 执行者。
