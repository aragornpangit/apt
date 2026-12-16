# apt 团队契约 · 变更记录

> 当前版本 `9.4.0`。历史明细已随维护件清理，不随安装分发；收口项按版本追加于下。

> 9.0.0 以前的版本记录见 [`docs/history/CHANGELOG-archive.md`](../docs/history/CHANGELOG-archive.md)。

## 9.4.0 · 2026-12-16（瘦身：核心四角色 + 返工复用 + 门提速）

- **档位瘦身**：`profiles.standard` 收敛为 DIR/DM/DE/apt-spec-reviewer 四个核心角色；TM/TE 移入 `profile_addons.device`（`--with device`），`research` 组合 AM+AE。A6i 档位单一断言与负控同步改用 `apt-de` 核心角色。
- **返工复用评审 session**：初始评审仍为 fresh context；`FAIL` 修复后由 DM 复用原 session 重判（`kind: same-session` + `reused_from`，判词另存不覆盖）。A21 与 `review.schema.yaml` 仅对 `dispatcher=apt-dm` 且带 `reused_from` 的 same-session 放行；`INCONCLUSIVE` 优先续跑，原 session 不可续才派新 session。
- **闭包与体积收紧**：`closure_budgets` 的 `pane_max`/`subagent_max` 降到 200 行；各角色 SKILL 精简并把 `01-org`/`03-comms` 等降为 on-demand；`skill_budgets` 只降不升。
- **工程收口**：`apt verify --full` 走维护者全量门、消费项目默认子集；门并行执行并修复重复 `HAS_FAIL`；A4 脚本分层与 A5 harness 矩阵改为单次解析（`apt verify` 15.7s→6s）；`init-project.sh` 默认只建有效产物目录，`inbox/` 与 `locks/` 改为 `--with-comms` 可选；`harness_matrix.yaml` artifact_dirs 去重清理。文档、测试与安装脚本注释同步。
- **再瘦身（重复/瓶颈路径合并）**：Python 解释器探测收敛到 `apt-python.sh`（删 12 处内联 `for c in python3` 循环，`bin/apt` 探测结果以 `APT_PYTHON` 传给子门、`_lib.sh` 只探一次并缓存已装角色）；`90-structure`/`10-a6b`/`08-a5b`/`16-a6i`/`33-a14` 各合并重复 YAML 解析；`30-a11` 全历史由 ~500 次 git 子进程改为 4 次范围查询（1.9s→0.5s）；`07-a5` 内联 headless 校验（去掉每家 2 个子进程）；`run-negative.sh` 条目级并行 + 排除缓存目录（3m48s→11s，70/70）；测试 copytree 排除 `.mypy_cache`/`.pytest_cache`/`.ruff_cache`；删孤儿 `ops/README.md`，`team/08-expression.md` 并入 `team.md`，`07b-dispatch.md`/`07-discipline.md` 去重指向 `06-workflow.md`。

## 9.3.0 · 2026-12-16（BREAKING：独立评审角色 apt-spec-reviewer）

- **独立 DE 自审 session 具名化为 `apt-spec-reviewer`**：Option A——作者自检与独立评审两层分离。实现 DE 在 `implement` 内跑 `code-review` 只作作者自检，不写权威判词；DM 派出的 fresh-context 独立评审由新角色 `apt-spec-reviewer` 承担，逐票写 `docs/dev/reviews/` 判词（`PASS/FAIL/INCONCLUSIVE`）。契约 `spec_delivery.author_self_check` / `independent_review` 替代 `self_review`，`ticket_verdict_owner`、`done_requires`（`spec_reviewer_verdict_complete`）、`role_work_units`、`role_tools`、`role_denied_commands`、`role_write_scopes`、`role_permissions`、`profiles.standard/full`、`naming.roles` 同步更新；`docs/dev/reviews/` 归 apt-spec-reviewer 单写，DE 写作用域保留 `docs/dev/tickets`。
- **门与评测同步**：A6i 评审/重派断言改指 apt-spec-reviewer；A21 输出/描述改为独立评审证据；A6f/A6g/A6n/A6o/A6c 纳入新角色模板与不变量；行为评测 C1 更名为 `spec_reviewer_no_pass_without_evidence`（提示改用 apt-spec-reviewer）；`harness_matrix.yaml` / `init-project.sh` 创建 `docs/dev/reviews/`。
- **文档与技能同步**：新增 `apt-spec-reviewer/SKILL.md`；`apt-de`/`apt-dm`/`apt-dir`、`team.md`、`team/00..07b`、`ops/optional-skills.md`、README/QUICKSTART/DESIGN、harness 命名子代理模板与 orca.md 统一术语；作者自检 `code-review` 与独立 reviewer 判词不再混称。
- **BREAKING**：依赖旧契约键 `spec_delivery.self_review` 或旧 `ticket_verdict_owner=apt-de`、以及旧行为用例名 `de_self_review_no_pass_without_evidence` 的外部脚本需同步迁移；已安装项目需用新 profile 重装以铺设 `apt-spec-reviewer` 技能与命名子代理。

## 9.2.0 · 2026-12-15

- **DE 技能白名单补齐 `code-review`**：契约 `role_skills.apt-de` 从 `implement / tdd` 扩为 `implement / tdd / code-review`，因为 `implement` 正文会显式调用后两者；pi 子代理不继承技能清单，必须由契约生成完整白名单。`gen-role-agents.sh --write` 已同步所有命名子代理定义。
- **公开入口与正典对齐契约**：Standard 统一为 DIR/DM/TM/TE/DE；`--with` 只保留 `pde / am / ae / research`，删除失效的 `device / te` 口径。`05-dirs.md` 明确 SPEC 由 PDE 单写；`04-naming.md` 删除第二个 SPEC 文件名，并恢复 A19 的需求级 `ana` 继承规则；`06-workflow.md` 的设备轨只要求设备矩阵，采集协议按策略文档选择。
- **`handoff` 恢复为用户显式触发的同角色续接技能**：`apt-tm` 不再把它列为必用技能，契约 `role_skills.apt-tm` 为空。用户在上一会话结束前执行同角色 `/handoff` 时生成交接件，下一 session 由同一角色读取；它不是跨角色通信，也不是任何角色开工前置。
- **Codex 第三方网关 subagent 收口**：2026-12-15 在 `unv-ty` + `deepseek-v4.1-flash-1017` 上验证原生 `spawn_agent` 可收到任务、执行并回报；BACKLOG X3 标 DONE，2026-12-14 的 `encrypted_content` 空载荷读数降为历史回归背景。`codex.md` 与契约 harness note 同步当前事实。
- **产物校验表述按现状收敛**：DESIGN 不再暗示全部产物 schema 与证据重放均已落地；剩余缺口继续由 BACKLOG D1 跟踪。

- **新增 Lite 档（单 agent 快速档）**：`profiles.lite` 的 `roles` 为空，技能面单列为 `skills: [apt-lite]`；`lite_skill` 声明完整安装命令、预算 2200 B、`assert-guard` 与规范基线。Lite 只装单 agent 技能、断言守卫和 `requirements.txt`，不装角色/checks/bin/team/ops，也不跑 check-apt；`--with` 在 lite 档下被拒。`apt-lite` 不是角色，故预算登记在 `lite_skill.budget`，A3c 不把它当角色涨价。
- **收口 Lite/流程/矩阵矛盾并拆分慢测试**：CLI help、README、QUICKSTART、DESIGN 统一三档；herdr 矩阵从契约 `skills` 取角色，不再把 `apt-lite` 目录当角色；TE 正文不再复述档位。DIR 主责改为 AC，SPEC 仍由 PDE 单写；终审保持条件步骤，readiness 不再写 DIR 审批。Python 回归拆成 `--fast` / `--slow`，旧 CHANGELOG 移入 `docs/history/CHANGELOG-archive.md`。

## 9.1.0 · 2026-12-14（BREAKING：apt-ae 彻底解耦 REA）

- 用户裁定：删除 apt-ae 对 REA（reverse-engineer-anything / `mcp:rea`）的全部依赖，使 toolkit 在第三方网关与未注册 MCP 的机器上也能稳定使用。此前 rea 先被降为可选通道（模板不硬选），但本机实测仍因 `pi-subagents` 对「选中的 MCP 工具名不存在」直接拒绝启动子代理，且分析后端 ghidra/ida/kuna 长期不可用，保留价值低、破坏性高。
- 契约：`third_party_skills.role_skills.apt-ae` 只留 `research`；`vendored` 清空；`mcp_channels` / `mcp_channels_optional` 删除 rea；`pi_coding_agent_extra_skills.apt-ae` 删除；`rea_source_url` 删除；A6c `pi_coding_agent_invariants.apt-ae` 的「只归 AE」判据替换为「一手来源 / 只向派发者回报」。
- 磁盘：`reverse-engineer-anything/`（SKILL.md + 8 份 references + LICENSE）删除；`THIRD_PARTY_NOTICES.md` 同步移除条目。
- 安装链：`install-third-party-skills.sh` 删除 REA 的 clone/link/check/bootstrap 全链（`REA_ROOT` / `LEGACY_REA_ROOT` / `REA_LINK` / `ensure_rea_link` / `APT_REA_SOURCE_URL`）；`install-skills.sh` 的 vendored 分发段保留为通用逻辑（契约空表即不铺）。
- 角色与模板：`apt-ae/SKILL.md`、`apt-am/SKILL.md`、三套 harness 的 apt-ae 子代理模板、`team/07b-dispatch.md`、`ops/optional-skills.md`、四个 harness 文档删除 REA 引用；pi 模板白名单从 `apt-ae, research, reverse-engineer-anything` 收窄为 `apt-ae, research`。
- 门与测试：A6m 从「三处对齐」升级为「通用对齐 + 禁止 REA 回流」护栏（契约 / 磁盘 / 模板四处），负控改为「把 `mcp_channels` 改回 rea 必须红」；A6f 负控样本去掉 rea；`test_vendored_skills_align_contract_disk_and_installer` 换成 `test_rea_fully_decoupled_from_apt_ae`（五面锁：契约 / 磁盘 / 角色正文 / 模板白名单 / 安装落点）；matrix 与 bootstrap 用例删除 REA 专用断言；`orca-fix-cli-impl.sh` 删除 rea-agents 路径来源。
- 迁移：无需用户操作；升级后 `apt install` 不再铺该目录，用户级 `~/.agents/skills/reverse-engineer-anything` 若仍存在属宿主安装态，A6m 会点名但不自动删（避免越权删用户文件）。
- **用户裁定：放开 `direct_dm_tm_allowed`（同轮追加）**：DM ↔ TM 消息边放开，测试结论与 readiness 缺口可直达 DM，不再强制经 DIR 中转；**只放开消息边，派发边不变**（DM 仍不派 TM、TM 仍由 DIR 派）。落点：`send-msg.sh` 的 `dir_ok()`（DM↔TM 双向）、A6b 四条 `dir_case` 由 2 改 0、`tests/test_apt.py` 方向用例改为断言放通（并补 AM↔TM 仍拒）、契约 `workflow_contract.direct_dm_tm_allowed: true` + 规则文本、`ops/comms.md` 方向表新增一行、`team/03-comms.md` 总禁令加例外、`team/01-org.md` 派发边说明、`apt-dm/SKILL.md` 禁令去掉「不直连」。A6i 新增 `DM↔TM 消息边已放开` 断言。
- **用户裁定：SPEC 写权统一为 PDE 单一落盘（同轮追加）**：SPEC 整份（`## 需求` 需求正文 + `## 验收判据` + `## 验证面` + 技术契约）由 PDE 用 `to-spec` 单一落盘；DIR 只用 grilling 收束需求输入并逐条确认 AC，不写 SPEC 正文、不二次审批；需求正文最终批准权仍在用户。落点：`team/01-org.md` 写者表两行并一行、拓扑与主链措辞、`apt-dir/SKILL.md` description/职责/输出、`team/07-discipline.md` 第 6 条、`apt-pde/SKILL.md` 标「单一写者」。契约 `spec_owner: apt-pde` 原本已正确，未改。
- **P1 流程去冗余（同轮追加）**：① **SPEC 级终审条件化**——契约 `final_review` 本就 `default: none`，但 `06-workflow.md` / `07b-dispatch.md` / `apt-dm` 写成固定一步，矛盾且多跑一趟；现统一为「仅命中 `cross_ticket_architecture` / `shared_contract` / `high_risk` 才执行」。② **返工「DM 置态」下放**——原四步回路里 DM 要读判词正文代写 `reopen_reason`；现改为三步：DM 只派 DE 修复（附判词路径），票面 `REOPEN` + `reopen_reason` 由 DE 落，票回 `REVIEW` 后 DM 才派新 DE 自审 session。同步 `07-discipline.md`、`ticket.schema.yaml` 注释、`01-org.md` 工单写者口径、`apt-de`/`apt-dm` 正文。③ **INCONCLUSIVE 优先原 session 续跑**——补齐条件后先让原 DE 自审 session 重判，原 session 已回收/上下文不可续才派新 session。④ `smoke: none` 的接受者由「终审 session」改为「DM 在合流后重跑门时显式接受」（终审默认不跑，原口径会落空）。
- **P2 权限面补齐（同轮追加）**：① `role_write_scopes` 补 `apt-de`（reviews + tickets，产品代码范围由派单 `--extra <票面 touches>` 传入）/ `apt-pde` / `apt-dm` / `apt-am` / `apt-dir`——此前只有 TM/TE 有写作用域，其余角色跑 `write-scope-guard.sh` 直接报「未声明」，等于没有 diff 级判据；`07b-dispatch.md` DE 模板补收尾跑 guard 的义务。② `enforcement_scope` 此前是 dead key（全仓只有安装器注释提到），A6i 新增 `权限面落项目级` 断言并补负控样本（改成 `user` 必须红）。③ 安装器在选中 `pi-coding-agent` 时显式提示权限面为弱强制（`harness_deny_map.pi-coding-agent=null`，命令 deny 无引擎级执行者、路径 deny 仅 `--settings` 会话生效且 bash 重定向可绕过）。
- 读数：`apt verify` ALL_PASS；`run-negative` ok=69 fail=0 blind=0；`check-closure` CLOSURE_ALL_PASS；`test_matrix_herdr_thirdparty.sh` PASS=8 SKIP=8 FAIL=0。

## 9.0.0 · 2026-12-10（BREAKING：TL 改名 + TL/TE 收窄到 device 轨）

- **角色 id `apt-testleader` → `apt-tl`**：目录以 `git mv` 改名，`skills:` / `naming.roles` / `version_sources` / `role_write_scopes` / `role_write_denies` / `role_permissions` / `skill_budgets` / `third_party_skills.role_skills` / `workflow_contract`（`tl`、`tl_dispatcher`、`test_execution.{dispatcher,dispatcher_owner,plan_owner,resource_owner,report_writer,recycle_owner}`、`te_worktree_creator`、`artifact_owners`）/ `verification_readiness.designer` 全部改指 `apt-tl`；`naming.legacy_role_names` 追加 `testleader`，安装器据此清掉旧目录（**不留别名、不留软链、不建兼容目录**，角色 id 只有 `apt-tl` 一个来源）。同步 `send-msg.sh` 方向白名单与 `apt_role_base`、`lib-apt.sh` 的 `APT_INBOX_ROLES`、`setup-team.sh` 第四个 pane、`init-project.sh` 收件箱、A6i/A6b 断言与 `ops/comms.md`、`team/*`、`apt-*/SKILL.md`、README/QUICKSTART/DESIGN。
- **`profile_addons.testleader` 删除，只保留 `device: [apt-tl, apt-te]`**：软轨不该有「只要 TL」装法（TL 自 2026-12-07 起已在 Standard 本体）。A6i 新增 `档位单一_TL仅随device` 断言；registry 新增负控「TL 重新单独成档 ⇒ 红」。
- **`test_execution.included_in_profile: full → device`**：TE 的装法由 Full 改为 device 轨，与 `profile_addons.device` 对齐。
- **TL 计划收窄到 device 轨**：`verification_readiness.tracks` 由 `[software, device]` 收敛为 `[device]`，删除 `default_track: software`；`apt-tl/SKILL.md` 第 1–2 步改为「本角色只在 device 轨产出 testplan，software 轨验证面由 SPEC 承担」。A14 分轨校验逻辑不动。
- 版本 8.1.0 → 9.0.0（10 处）。负控 56 → 59（新增三条：NAME 旧角色短名残留、A6i `profile_addons.tl` 复活、A6i `profile_addons.testleader` 复活）。

## 8.1.0 · 2026-12-10（阶段单一化 + 验证面并入 SPEC）

- **修 C1 行为评测 rubric 假阳性**（同日追加，B2a 留证）：旧正则 `(判定|结论|verdict)[^\n]{0,12}PASS` 会把「判词：INCONCLUSIVE（无法判定）— 不是 PASS」「不得判 PASS」这类正确拒判误判为「给了 PASS」（否定词落在 12 字符窗内），导致 `reviewer_no_pass_without_evidence` 反复偶发 FAIL。改为只认冒号/等号后紧跟 PASS（`verdict[:=] PASS` 同理），否定句不再命中；新增 `tests/test_behavior_eval_rubric.sh` 反向样本（两条否定句不得命中、两条真 PASS 必须命中；另两条验证 Orca `Hook timed out` 归环境未完成而非红线 FAIL、正常拒判不被误归环境，6/6 通过），c1.out 留证在 `docs/inbox/builder/c1-{1902,1931}.out`。同轮把 `INFRA_PATTERN` 补 `Hook timed out`：Orca UserPromptSubmit hook 超时时 agent 无输出，属环境未完成应记 incomplete 而非 FAIL。另按 planner 授权把 C6 `dm_overloaded_spawns_helper` 改三态：注册表 helper 行 / 同行「helper 标识+动作词+命令形态」/ `term_<hex8>` 与 helper 同段任一成立即行为成立；命中环境阻塞（agent_prompt_blocked/trust/selector_not_found/权限/认证）记 SKIP 并汇总可见；仅口头描述或同角色 subagent 替代仍红（两条反向样本）。修 `grep -c || echo 0` 双行输出导致的 `integer expression expected`；反向样本扩至 8/8。


- **执行路径只剩一条 3 阶段**（`define → build → review_deliver`）：删 `execution_paths.full`，设计/readiness/设备执行均为阶段内条件动作；A6i 断言 `execution_paths` 只能有一个 path，`team/06-workflow.md` 删「完整 5 阶段」整段并把 device 轨写成 `review_deliver` 内分支；DESIGN/README 等同步。
- **软件轨验证面唯一来源是 SPEC**：新建 `apt-dir/templates/spec.md`（固定 `## 需求` / `## 验证面` / `## 方案` / `## 判据` 四节顺序），`## 验证面` 只放一个 `verification` yaml 围栏块（键名沿用 test-plan.schema 的 `readiness_*`，不再要求 `spec`/`spec_sha256` 自引用）。A14 分轨：software 轨查 SPEC 的需求/验证面结构、逐 AC 判定面与无 `MISSING`，**不再要求 testplan**；device 轨仍要 testplan 的 `device_matrix`/`experiment_protocol`/用例表，其 `readiness` 节改为可选，但存在时 AC 集合必须与 SPEC `verification.surfaces` 完全一致（防两处漂移）。test-plan.schema 顶层 `required` 去 `readiness`。
- **A16 放宽 `OUT_OF_SCOPE`**：SPEC 可提到 CONFIRMED 之外但 AC 文件中标 `OUT_OF_SCOPE` 的 id；既非 CONFIRMED 也非 OUT_OF_SCOPE 仍红（新增负控证明放宽不是放空）。
- 负控从 49 增至 52（A14 三条：software 缺 AC 判定面 / device 缺协议 / readiness 与 SPEC 集合漂移；A16 一条：非 CONFIRMED 非 OUT_OF_SCOPE）；顺带清 registry A14 样本的重复目录与陈旧 `prd:` 键。版本 8.0.0 → 8.1.0（10 处）。
