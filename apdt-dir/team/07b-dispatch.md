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
回报：<结果、证据、未决项；只报派发者；不带下级 pane / terminal 句柄>
约束：<时间、资源、安全或平台要求，按需>
```

回报里给**产物**，不给**观测通道**：commit SHA、diff、测试输出、报告路径可以逐级上送，下级的 pane id / terminal handle 不行 —— 拿到句柄就能读下级屏幕，等于绕过汇报线。上级若要「看到进展」，正确的产物是可复核证据，不是实时屏幕。

启用第三方技能适配器时，「角色与技能」行按 [`../ops/optional-skills.md`](../ops/optional-skills.md) 与契约 `third_party_skills.role_skills` 逐项写出本角色**必用**技能/MCP；点名即硬要求，不可用标 `[SKILL_UNAVAILABLE]` 并回报派发者，改用直读该技能 `SKILL.md` 绝对路径等可验证替代方法，不静默跳过。产物适配（`to-spec` / `to-tickets` / `grill-with-docs`）按契约 `artifact_adaptation` 写明落盘口径，压过技能正文里的外部 tracker / `.scratch/` 指令。条件加载技能（superpowers 单点 / `handoff`）只在可用 harness 追加，缺席时回退 [`07-discipline.md`](07-discipline.md) 的自带判据。

派发 `apdt-dir` / `apdt-dm` / `apdt-am` 三个需要第三方技能来源的派发者时，prompt 另附 10 个技能的上游来源：契约 `third_party_skills.source_url` 只登记 `.env` 变量占位符 `${APDT_MATTPOCOCK_SOURCE_URL}`（内网地址不入库），派发前用 `apdt_load_env`（`lib-apdt.sh`）从 `.env` 展开为实际 URL 再写入 prompt，让角色及其子代理上下文一并带上；该 URL 只作来源登记，不作为加载或 fetch 地址（落点仍以已解锁副本为准）。`apdt-dir`（grill-me / grill-with-docs）、`apdt-dm`（to-tickets）按点名表点名；`apdt-am` 无点名项，仅带来源链接，供向下游 `apdt-ae` 派发时透传。

调研线派发必须写清来源分工与汇合规则：派 `apdt-am` 时附 **需求摘要**（目标 / 用户场景 / 约束 / 范围外 / 已知竞品）、允许来源、时间与版本窗口、检索词脱敏要求；AM 据此建检索矩阵，把契约 `research_channels` 的 8 个渠道扫描拆成多个独立 AE 单元并行派发（GitHub / Stack Overflow / Reddit / Medium / Hacker News / X（Twitter）/ Facebook / Google），每单元写检索式、渠道、允许来源、时间/版本限制、证据产物和回报格式；AE 逐渠道留下检索式、命中数与阻挡原因并只向 AM 回报，AM 复核后分「现成可用 / 接近可借鉴 / 仅思路」三档，汇总整合成 `docs/analyst/` 报告（唯一写者 AM，必须含 Proposal）。

产品线派发必须保持上游链：DIR 根据用户需求与调研报告（含 Proposal）起草 PRD，PDE 只据已批准 PRD 用 `to-spec` 起草 SPEC，必须记录 Proposal 采纳或拒绝理由。DIR 审核批准 SPEC 后才把路径和版本交 DM；DM 不越过 SPEC 直接解释用户需求。

测试线派发必须同时给两层派生源与一个集成点：

```text
角色与技能：apdt-tm（无点名项；派 apdt-te 时透传执行纪律）
单元：<默认单 SPEC 跨 ticket；E2E / 跨 SPEC 按需>；SPEC 号与版本；PRD 验收项 {seq}.ac{NN} 列表
输入：已批准 SPEC 路径、PRD 路径、代码仓位置；执行阶段另附 apdt-dm 给出的集成 ref
边界：只写 docs/test/** 与 tests/e2e/**；不改产品代码、不改判据、不 merge/push
产物：docs/test/plan/{seq}.tp{NN}-{tier}-…（含接缝清单与用例表；docs/test/case/ 可选）、docs/test/report/{seq}.tr{NN}-{tier}-…
判据：每条用例挂接缝 ID，且能回指 SPEC 判据或 {seq}.ac{NN}；无回溯或无接缝的用例不得入场
验证：实跑 ref（SHA）+ 命令 + 退出码 + 日志路径；环境起不来写 [UNK]，不得当通过
回报：报告路径 + 三行结论 + 缺口票号与判据 ID；只报派发者
约束：TE 是 TM 的子代理，只向 TM 回报；TM 回收 TE 派生资源；e2e_release_gate 默认 advisory（未覆盖项交 DIR 签收）；重跑 3 次才算真失败
```

派 `apdt-te` 的单元额外写清：测试域、接缝 ID、用例 ID 列表、集成 ref、环境启动命令、资源配额（库 schema / 端口段 / 临时目录）与日志落点；未隔离就串行，不允许并发抢同一资源。

独立评审额外写明（由 `apdt-dm` 派未参与该 ticket 实现的临时子代理承担，**加载 `apdt-reviewer` 技能**、以 ticket 为单位审查）：

```text
你未参与本单元实现，只依据 ticket 票面判据、功能分支 commit/diff 和可复现证据逐项验收。
先读本地规范基线，再跑 `review-gate.sh`（规范基线 → 类型检查 → lint → 测试），最后做功能检查；静态门不过直接 FAIL。
按 ticket 为单位给出 PASS / FAIL 并挂证据；无证据不得判 PASS。
不得修改实现或判据；不执行 merge / push / 发布，只向派发者回报。
```

## 平台适配

- 优先使用平台原生命名子代理、技能注入和完成通知。
- 无法命名子代理时，可在 prompt 中明确角色并给出技能文件路径。
- pi 使用已安装的 `pi-agents/` 角色定义；未安装时用 `delegate` + 技能绝对路径回退，二者都不是全局唯一方式。
- 平台不支持子代理时报告能力缺口，在当前上下文完成可独立处理的部分，不伪造派发。
- 子代理加载 `apdt-reviewer` 的方式按 harness：cbc 用子代理 invoke；claude / codex 在 prompt 给出 `apdt-reviewer/SKILL.md` 绝对路径由子代理 `read`（codex 的 `apdt_skill_ref()` 对 `apdt-*` 返回裸名）；opencode 用单独一条纯 `@apdt-reviewer` 消息（带其他文本会 `skills=[]`，见 [`../harness/opencode.md`](../harness/opencode.md)）；pi 用 `pi-agents/apdt-reviewer.md` 命名 agent。调用前缀以 [`../harness_matrix.yaml`](../harness_matrix.yaml) 为准。
- 具体机制见 [`../harness/README.md`](../harness/README.md)，仅在实际使用时读取。
