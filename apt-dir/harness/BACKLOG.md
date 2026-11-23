# 各 harness 改善清单（BACKLOG）

> 来源：六 harness 端到端实测（历史测试报告已清理，不随安装分发）。
> 只留未收口项；`DONE` 项已融进仓，见 CHANGELOG。每项必须写「判据」。
> O5（OpenCode v2 `@<skill-id>`）已于 5.19.11 收口，三条判据与证据见 CHANGELOG。

| # | 项 | 判据 | 状态 |
|---|---|---|---|
| X3 | codex `spawn_agent` 载荷不送达（0.166 历史复测失败；0.167 未复测；本机现为 0.170.0，尚未做功能复测） | 用当前版本执行最小载荷派发→wait_agent→核对完整 prompt 与回报并留证据；通过前不改判 | **WATCH**（待复测；当前记 `[SUBAGENT_UNAVAILABLE]` 并由本 pane 代行） |

## 运行适配器私有退出码未统一文档化（2026-11-22 审计遗留）

门禁类脚本的退出码由契约 `exit_codes` 统一（0/1/2/3/4/5）。运行适配器另有私有码，
但并非每个都写进了自己的 usage 头：`send-msg.sh`、`orca-resolve.sh`、`orca-reap.sh`、
`setup-team.sh` 等至少一处 `exit 4/5` 未在头部声明含义。
处置：逐脚本补 usage 头的「退出码」段（`board-append` / `monitor-tick` / `switch-model` 已有）；
补完前不要把契约表当成全仓口径（README 已收窄为「门禁类脚本」）。

## pi-coding-agent 派发没有平台原生通道（2026-11-22 实测 pi 1.5.2）

pi 本版本无 `delegate` 工具、也不自动消费 `.pi/agents/*.md` 的 `inheritSkills/skills` frontmatter：
子代理派发只能「另起 pi 进程 + `--no-skills --skill <白名单>` + 模板正文作 system prompt」
（`harness/pi-coding-agent.md` 已按实测改写）。后果：pi-coding-agent 侧的派发是**调用方按规格手工执行**，漏注入白名单
即静默降级为「技能不存在」。可选收口方向：给 pi-coding-agent 加一个薄封装脚本（读 `.pi/agents/<role>.md`
的 frontmatter 自动拼 `--no-skills --skill …` 与 `-p`），把「规格」变成「可执行命令」。

## REA 通道可达 ≠ 后端就绪（2026-11-22 实测）

pi-coding-agent 侧 `mcp:rea` 修好后，AE 子代理能用 255 个 `mcp__rea__*` 工具；但该机的 REA **分析后端**未配置：
`binary_session` 报告 ghidra/ida/kuna `not_configured`、hopper 可执行文件缺失（`/opt/hopper/bin/Hopper`），
`list_documents` / `binary_overview` 均为 `target_required`（需先 `open_binary`）。
即：通道与工具面已就绪，真实取证要先装/指一个分析后端，否则 AE 只能做静态文件级取证（`inspect_binary` 等）。
建议在 AE 的验收标准里区分「通道可达」与「后端可用」，别把后者当前者的前置。

## `tdd` 引用的 `codebase-design` 不在任何落点（2026-11-22 实测）

扫描全部已落地技能正文的交叉引用，唯一的悬空引用是 `tdd` → `codebase-design`
（`~/.codebuddy/skills/{grill-me,grill-with-docs,implement}` 的转发目标 `grilling` / `domain-modeling` /
`code-review` / `tdd` 都在）。`codebase-design` 只存在于上游源克隆 `~/.agents/skills-src/mattpocock-skills/skills/engineering/`，
5 个 harness 的用户级落点与项目级落点均无（契约 `names` 是 10 个，它没进）。

影响：`tdd` 正文让它「call the Skill tool with "codebase-design" for the vocabulary」；Skill 工具会报未知技能，
直读 `SKILL.md` 也拿不到。已把降级要求写进点名表（`ops/optional-skills.md`）。
**已定（2026-11-22）**：选 ① 铺上它 —— 契约 `names` → 11，`scripts/install-third-party-skills.sh` 已铺到 5 个 harness 用户级落点、`--check` ALL_LINKED，CodeBuddy 侧 Skill 通道实测可直接加载 `codebase-design`；文档里「10 个」的口径已同步为 11。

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

当前 13 条硬规则：**有执行者 5 条**（3 × pi_coding_agent_tools 只读面、1 × 门、1 × CI），**debt 8 条** —— 主要是
「de 不得改断言 / 不得 push」「pde/am/tm 不写产品代码」「dm 按授权 merge/push」「dir 未批 SPEC 不得进实现」
「reviewer INCONCLUSIVE 不得判 PASS」。debt 不是"已保证"，讲的时候不要按保证讲。
收口方向：① 把 pi-coding-agent 的工具面收窄**同样应用到 cbc**（`--tools` 由契约 `role_tools` 生成）；
② 把「不得改断言 / 不得 push」定义成 diff 级判据放进 CI（按路径 / 分支的机检），而不是继续写在 md 里。
