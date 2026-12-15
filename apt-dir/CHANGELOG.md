# apt 团队契约 · 变更记录

> 当前版本 `9.1.0`。历史明细已随维护件清理，不随安装分发；收口项按版本追加于下。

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

## 8.0.0 · 2026-12-10（BREAKING：删除 PRD 交付件，需求正文并入 SPEC）

- **删除一种产物类型：`docs/pd/prd/`、`prd{seq}` 命名、`prd_owner` / `prd_approver`、`prd_reference_key`、`prd_ac` 判定面、change-order 的 `base_prd_sha256` / `new_prd_sha256` 全部移除**（用户裁定「删除交付件 PRD，需求文档和技术规格契约落到 SPEC」）。旧 PRD 的迁移办法：把其「目标 / 用户场景 / 范围外 / 开放问题」四节搬进同 seq SPEC 新增的 `## 需求` 节（位于 `## 背景` 之后、`## 方案` 之前），需求修订通过 SPEC 升 `V{N}` 表达；AC（用户逐条 CONFIRMED 的裁决原子）保持独立，不并入 SPEC；change-order 不再记录 prd sha，只记 `base/new` 的 `acceptance_criteria` 与 `spec`。`tckBundle` id 由 `{prd-seq}.tckBundle{NN}` 改 `{seq}.tckBundle{NN}`。契约、schema/模板、A6i/A13/A14/A15/A16/A18/A19、角色 SKILL、团队文档、README/QUICKSTART/DESIGN/evals 全部同步；A16 语义改为「CONFIRMED AC ↔ SPEC 覆盖 + ticket 引用存在性」三断言；A15 顺带清理 `MERGED/CLOSED/HOLD/SUPERSEDED/NOT-REPRODUCED` 等幽灵状态词（对齐 ticket.schema 的 `REVIEW/REOPEN/BLOCKED/DONE` 与实施中的 `IN-PROGRESS`）。版本 7.12.0 → 8.0.0（10 处）。

## 未发布

> 三节并一节（2026-12-07 整理）：原先 12-07 / 12-05 / 12-04 各自带一个「未发布」标题，且它们与已发布版本交错排布（`7.12.0` 与 `7.11.0` 夹在 12-07 和 12-05 之间），读者无法判断哪些是本轮还没进版本的改动。现按日期分子节归到同一「未发布」下，条目原文不动。

### 2026-12-08

- **「减肥」内容清理（用户裁定，全范围）**：删两份失效规划件（`apt-content-audit-260208T1152.md`、`dm-merge-checklist-260208T1149.md`，结论已固化在 `docs/planner/status-2026-12-08.md`）；66 条 inbox 历史消息合并归档为 `docs/planner/inbox-archive-2026-12-08.md` 后删除散落件（原文件 untracked，归档是唯一留存），修正 `FILENAME-CONVENTIONS.md` 的过期「19 条」口径；日期 token `260208`（=2026-02-08，错拼）在存活文档中统一为 `261208`；三份 analyst 报告加裁决状态标记、两份历史 handoff 审计件加失效标记。`attic/` 7 文件清理（未合分支 `apt/review-fixes-261207` 的 `64a4261` 同伴改动移植）：被拒机制五条理由移进 `DESIGN.md` §8，`24-hardrules.sh` 的 `REMOVAL_HINTS` 去掉 `attic/`，`tests/test_apt.py` 的假通过断言改为断言 `attic/` 目录整体不存在。不改角色行为；未 push、未 merge 任何分支。

### 2026-12-07

- **组织图并入 `team/01-org.md`，`docs/handoff/apt-org-chart.md` 删除**：那份 89 行的可视化索引（形态树 / 主链 / 唯一权威写者表 / 权限表）与 `01-org.md` + `06-workflow.md` + `05-dirs.md` 三处内容重复，且已在本轮三次裁定（TL 归 DIR、vrg 退役、tc 退役）中反复漏改——每改一次拓扑就要记得改四处。现在作为「组织图（可视化索引）」一节并进 `01-org.md`，保留形态树、主链、两张表与四条禁止线，删掉其自述性的「来源」「维护」两段（并进后它们变成空话）；两处跨目录相对链接 `../../apt-dir/team/05-dirs.md` → `05-dirs.md`、`../../apt-dir/team/00-runtime-boundary.md` → `00-runtime-boundary.md`。唯一维护点因此变成 `01-org.md`。
- **`attic/` 清理，被拒方案的理由移进 `DESIGN.md` §8**：7 文件 304 行里，`2026-11-26-tm-te-attic/` 的四个 TE 历史件在 2026-12-05 TE 复活为正式角色后已失去存在理由；两份外部方案吸收提案（agy `/swarm`、spec-kit）的结论早已落进契约与团队文档，只剩「明确拒绝了哪些机制、为什么」这层判断没有别处记录——那五行表格现移进 `DESIGN.md` §8「外部方案吸收：已拒绝过的」，避免删掉之后同一议题被反复提出。连带清理：`apt-dir/checks/24-hardrules.sh` 的 `REMOVAL_HINTS` 去掉 `attic/`（目录已无，该提示只剩噪声；A8b 仍靠「移出 / 退役 / 不恢复」判定删除语义），`tests/test_apt.py` 里那条 `assertFalse(attic/.../17-a6k-testline.sh 存在)` 改成断言 `attic/` 目录整体不存在（原断言守的是一个本来就不存在的文件，是假通过）。
- **vrg 并入 testplan：一份 YAML 两节，`docs/dev/verification` 退役**（用户 2026-12-07 裁定）：此前 readiness（`{seq}.vrg-*.yaml`）与 testplan（`{seq}.tp{NN}-*.md`）是两份文件，但它们同源于同一批 AC——判定面逐条是 `{seq}.ac{NN}`，用例表逐条也是 `{seq}.ac{NN}`，分成两份必然漂移（A14 校验一份、用例表无人校验）。现改为**一份 YAML 两节**：第 1 节 `readiness`（逐 AC 的判定面 / 命令 / 证据 / owner，DE 派工前定稿并经 DIR 批准，A14 校验），第 2 节 `plan`（`cases` 用例表，开发线全 DONE 后补写，V1→V2 升版）。TL 的产物因此从 3 件降到 2 件（testplan + testReport）。落地：`naming_contract` 删 `verification_readiness`、`test_plan` 改 `"{seq}.tp{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.yaml"`（新增 `-V{N}` 升版段，因为补用例要升版）、`reserved` 删 `vrg`、`dirs` 删 `verification_readiness`、`artifact_owners` 删 `docs/dev/verification`、`role_write_scopes.apt-testleader` 去掉该目录；契约 `verification_readiness` 段改指 `docs/test/plan` 并新增 `section: readiness` / `plan_section: plan` 两个定位键；新建 `apt-dir/artifacts/test-plan.schema.yaml`（顶层 required + `readiness_required` 12 项 + `plan_required` 与 `case_required` 七项），旧 `verification-readiness.schema.yaml` 删除（A14 是唯一消费者）；`apt-dir/checks/33-a14-verification-readiness.sh` 改扫 `docs/test/plan/*.tp*.yaml`、字段全走 `rd.get(...)`、新增两节存在性判定、`version` 与文件名 `-V{N}` 一致性校验；**新增第 2 节校验**：`plan.cases` 存在时逐条校验 `id/seam/precondition/steps/expected/evidence/criterion`（空 `cases: []` 不判红）；**新增两条防回退**：`plan.cases` 非空时 `readiness` 节不得被抹空（否则「补用例」会把已批准的判定面删掉）、补用例必须把版本升到 V2 以上（否则同一文件里改判据无法追溯）。A15 同步改造（这是本次最容易漏的连带）：`docs/dev/verification/*.vrg-*.yaml` → `docs/test/plan/*.tp*.yaml`，`^([0-9]+)\.vrg-` → `^([0-9]+)\.tp[0-9]{2}-`，并新增两节拉平视图（`view = dict(doc["readiness"])` 再并入顶层键），否则 A15 的 AC 冻结判据会静默失效。其余同步：`registry.yaml` 的 A14 条目 desc 与负控样例改为两节形状、`expect_token` 增 `plan.cases[1] 缺`；A6i 的「默认产物目录」断言去 `docs/dev/verification` 并加 `docs/test/plan|report`、命名文档 token `{seq}.vrg-` 改 `{seq}.tp{NN}`；`harness_matrix.artifact_dirs` 与 `init-project.sh` 不再建该目录；`templates/verification-readiness.yaml` → `templates/test-plan.yaml` 两节骨架；`team/04-naming.md`、`05-dirs.md`、`07b-dispatch.md`（三处）、`09-check.md`、`apt-testleader/SKILL.md`（阶段一同一步骤产出第 1 节、阶段二在文件里补第 2 节升 V2）、`team/01-org.md` 同步。单测：`tests/test_verification_readiness.py` 整份改到两节形状并新增七条断言（缺 readiness 节 / 缺 plan 节 / 版本与文件名不一致 / 用例缺键 / 完整用例通过 / 补用例必须升版 / 补用例不许抹判定面），`tests/test_apt.py` 的命名与目录断言同步。
- **测试线整条归产品侧：`apt-testleader` 由 DIR 派发，DM 与 TL 之间不再有消息边**（用户 2026-12-07 裁定，推翻同日「DM 派 TP」的中间结论）：上一轮把 testleader 挂到 DM 下面，代价是 TL 的产品侧输入（CONFIRMED AC、批准 PRD/SPEC、批准 readiness）与产出终态（`{seq}.ac{NN}` 逐条闭环）都在 DIR 手上，DM 只是两次转呈而不产生判断；同一轮还把「TL 回报 DIR」写成单向通道并注明「DIR 不指挥 TL」，阅读时与「DIR 是 TL 的输入源与裁决者」正面冲突。现回到历史锚点（`fa2dc46^` 的 `test_contract.line_dispatcher: apt-dir`、`direct_dm_tm_allowed: false`）：`testleader_dispatcher`、`test_execution.dispatcher_owner`、`verification_readiness.dispatcher` 三键由 `apt-dm` 改 `apt-dir`；`test_execution.resource_owner` 也改 `apt-testleader`（设备窗口与证据目录同属派单者，规则句改为「设备窗口由 TL 按资源占用编排，是资源判据不是权限」）；新增规则句「TL 由 DIR 派发、对 DIR 回报；DM 不派 TL、不直连 TL」。落地：`send-msg.sh` 的 `dir_ok()` 改为 `apt-dir ↔ apt-testleader` 双向、去掉 `apt-dm ↔ apt-testleader` 两向；`ops/comms.md` 方向表与说明段重写；`team.md` 原则 7/8、`team/01-org.md`（执行线、观测通道、2026-12-07 裁定段）、`team/06-workflow.md`（主链改为「测试线旁挂 DIR → TL → TE」）、`team/07-discipline.md`、`team/07b-dispatch.md`（五处）、`team/09-check.md`、`apt-dir/SKILL.md`（派发对象加 TL，禁令去掉 TL）、`apt-dm/SKILL.md`（改为「不派 TL、不直连 TL」）、`apt-testleader/SKILL.md`（形态句、回报步骤、设备窗口）、TE 三侧 agents 模板（设备窗口改 TL 分配）、`docs/handoff/apt-org-chart.md`（形态树里 TL 从 DM 子树移到 DIR 子树、权限表、禁令句）同步。门：A6i 的 `dir_ban` 把 `apt-testleader` 从 DIR 禁令清单移除并新增 `DIR 派 testleader` / `DM 不派 testleader` / `testleader 由 DIR 指派` 三条，`TE 由 testleader 派发而非 DM 直派` 的 `dispatcher_owner` 期望改 `apt-dir`；`10-a6b` 五条 `dir_case` 期望值随之调转（DIR↔TL 双向 0，DM↔TL 双向 2）。单测：`test_message_direction_tp_to_dir_is_one_way` 重写为 `test_message_direction_dir_and_testleader_are_linked_only_to_each_other`，契约断言补 `dispatcher_owner == apt-dir` 与 `resource_owner == apt-testleader`。
- **TP 产物瘦身：用例并入计划，`docs/test/case` 退役，计划改用 `{seq}.tp{NN}-…` 命名**（用户 2026-12-07 裁定）：上一版让 TP 同时产出 vrg / chg / plan / case / report 五类，其中 `docs/test/case/{seq}.tc{NN}` 是最可疑的一类——一用例一文件，十用例十文件，而 TE 是按域派单执行、不按用例派，这些文件既无 schema 门校验（产物 schema 化只覆盖 ticket / acceptance-criteria / acceptance-disposition / change-order / verification-readiness 五类），也没有任何读者。现改为**用例表并入计划正文**，计划是用例的唯一索引：`naming_contract` 删 `test_case`、新增 `test_plan: "{seq}.tp{NN}-{slug}-{YYMMDD}T{HHMM}.md"`，`reserved` 由 `tc` 换 `tp`，`dirs` 删 `test_case`；`role_write_scopes.apt-testplanner`、`artifact_owners`、`harness_matrix.artifact_dirs`、`init-project.sh`（只建 `docs/test/{plan,report}`）、`team/04-naming.md`、`05-dirs.md`、`07b-dispatch.md`、`docs/handoff/apt-org-chart.md` 同步；A6i 的「命名文档 docs/test」断言改认 `{seq}.tp{NN}`，并**额外断言 `test_case` 已从 `dirs` 消失**——否则旧目录会靠 `artifact_owners` 悄悄回流。`apt-testplanner/SKILL.md` 的工作流由 13 步压到 7 步（按「DE 派工前 / 开发线 DONE 后」两阶段合并，中间那段间隔从不发生在同一会话），`apt-te/SKILL.md` 由 7 步压到 5 步（合并协议执行与资源纪律、删掉与边界段重复的句子）；TP 正文 4329 → 3970 B、TE 正文 2593 → 2459 B，预算暂不下调（`skill_budgets` 保留 4600 / 2600，等流程稳定后再按棘轮收紧）。
- **判词词表统一：TE 的 `UNCERTAIN` 改为 `INCONCLUSIVE`**（用户 2026-12-07 裁定）：testplan 层（TE 判）与 ticket 层（reviewer 判）原本用两个词表示同一件事——「没取到结论」。两个词让读报告的人以为是两种状态，实际处置也同源（补跑/补证，而不是判定违约）。现全仓 17 个文件的 `UNCERTAIN` 一律改为 `INCONCLUSIVE`：契约 `hermes_index.apt-te`、`pi_coding_agent_invariants.apt-te`、`test_execution.testplan_verdict_values` 与其 rules、TE 三侧 agents 模板（由契约 `hermes_index` 生成，故只改契约再 `gen-role-agents.sh --write`）、`apt-te/SKILL.md`、`team/01-org.md` / `04-naming.md` / `06-workflow.md` / `07-discipline.md` / `07b-dispatch.md`、`ops/optional-skills.md`、`README.md`、`QUICKSTART.md`、`DESIGN.md`、`docs/handoff/apt-org-chart.md`、A6i 断言、单测两处。**同词不同权是这次改名的副作用**，故 A6i 增一条 `testplan 与 ticket 判词人分离`（`testplan_verdict_owner != ticket_verdict_owner`），并在 `QUICKSTART.md` 与 `07b-dispatch.md` 写明「两层同词不同权：TE 判 testplan → 处置是补跑/补证；reviewer 判 ticket → 处置是停审重派」。顺带修掉 `test_tm_removed_and_te_is_full_builtin` 里一条已过期的断言（`仅由 apt-dm 派发`，TE 的派发者上一轮已改 TP，该断言靠的是 `assertIn` 而非 `assertNotIn`，一直没有红过——正是「断言写成了它想守的反面」这类静默失效）。
- **TP → DIR 开单向报告通道，并修掉回报对象的三处漂移**（用户裁定 B）：`apt-testplanner` 升常驻 pane 后，其角色正文是从历史 `apt-tm` 整段照搬的，改形态时没跟着改，于是留下三处互相矛盾的表述 —— ① TP 正文写「回报 DIR」，而 `ops/comms.md` 写「TP 只向 DM 回报，不越级向 DIR」、`send-msg.sh` 直接把 `apt-testplanner → apt-dir` 判 rc=2；② TE 正文写「仅由 `apt-dm` 派发」「回报 DM」，而契约 `test_execution.dispatcher` 是 `apt-testplanner`；③ 没有任何门校验回报对象，A6i 有 12 项职责断言却一条都没覆盖这里，所以三种写法可以长期共存。裁定 B 取「开通道 + 补门」而不是只改措辞：TP 的输入（CONFIRMED AC、批准 PRD/SPEC、批准 readiness）与产出终态（AC 逐条闭环）都在 DIR 手上，让 DM 逐份转呈等于让 DM 转发自己不看的东西。落地：`send-msg.sh` 的 `dir_ok()` 白名单加 `apt-testplanner → apt-dir`（**单向**，反向 `apt-dir → apt-testplanner` 仍 rc=2 —— DIR 不指挥 TP，派发权只在 DM）；`ops/comms.md` 方向表加注并补一段说明为何开、为何不反向、为何不构成汇报线变更；`team.md` 原则 7 与 `team/01-org.md` 常驻角色段同步；`apt-testplanner/SKILL.md` 回报步骤改为双路（DM 签收 + DIR 收报告），`apt-te/SKILL.md` 的派发者与回报对象改指 TP；A6i 新增四条断言（`testplanner 派发者是 DM` / `testplanner 回报双路` / `comms 方向表含 TP 单向报告通道` / `TE 派发者是 TP 而非 DM`），其中「TE 派发者是 TP」在正文写回「仅由 `apt-dm` 派发」时才会红，正是这次漂移的原形。`10-a6b` 的 `dir_case` 期望值随之调转（`dir_case` 的参数序是 `(to, from, want)`，第一列是收方，输出行按 `from -> to` 打印 —— 两个角度的写法都在同一段里出现，第一次改时写反了方向，现在行内加了参数序注释）。单测：`test_message_direction_tp_to_dir_is_one_way`。
- **`apt-testplanner` 升为常驻 pane（TP）：DM 的测试线负担下沉**（评审「DM 是瓶颈」+ 用户 2026-12-07 三项裁定）：DM 原兼任 14 个契约归属键与 5 类派发边，其中「跑测试用例」一类源于 2026-11-26 测试线整体移出时职责并入 DM、而对应的编排角色没跟着补。现把开票与验收之外的测试线编排还给 `apt-testplanner`：① 形态从 `{kind: agent, pane: false, dispatch: subagent}` 改为 `{kind: pane, pane: true, dispatch: pane}`，`run_id` 去掉 `{n}`，三侧 agents 模板（pi/claudecode/codebuddy）删除并由 `gen-role-agents.sh` 不再生成；② 职责扩为「定 readiness → 开发线 DONE 后派 TE → 收口证据（SHA/命令/退出码/计数，失败同 ref 同环境重跑 3 次才算真失败，隔离项进 `docs/test/report/quarantine.md`）→ 写 `docs/test/report/{seq}.tr{NN}` → 回收 worktree」，与 TM 当年四件职责对齐但**不恢复 TM 层级**（TE 仍无下级 agent）；③ `test_execution.dispatcher` 由 `apt-dm` 改 `apt-testplanner`，新增 `dispatcher_owner: apt-dm`（DM 只派 TP）、`report_writer` 与 `recycle_owner`；④ 新增 `te_worktree_creator: apt-testplanner`，`role_write_scopes` 扩 `docs/test/plan|case|report`，`artifact_owners` 与 `naming_contract` 同步（新保留段 `tc` / `tr`，目录 `docs/test/*`）；⑤ TP 进 `profiles.standard`（Standard 5 角色），`skill_budgets` 3200 → 4600（历史 TM 正文 4524 / 预算 4700，故不止 4200）、`role_skills` 加 `handoff`；⑥ 收件箱：`APT_INBOX_ROLES` 加 `apt-testplanner`，`send-msg.sh` 方向表加 `apt-dm ↔ apt-testplanner`（TP 不得越级投 DIR、不直连 AM），`apt_role_base` 同步，10-a6b 增五条 `dir_case` 行为断言；⑦ 门：A6c 只对 `dispatch: subagent` 角色核 pi 副本（pane 角色无副本）、A6i 把 `DM 派 TE` 换成 `TE 由 testplanner 派发而非 DM 直派` 并新增 `testplanner 自主派 TE`、`10-pane-role.md` 与 `orca.md` 的 pane 标题清单从三个改四个（Standard 可不建 `am`）；⑧ 脚本：`setup-team.sh` 抽出 `ensure_pane_tab` 并加第四个 pane，`init-project.sh` 建 `docs/test/{plan,case,report}` 与 `inbox/apt-testplanner`，`harness_matrix.yaml` 的 `artifact_dirs` 同步。单测：`test_install_profiles_ship_their_role_sets` / `test_standard_profile_addons_compose_and_cleanup` / `test_dispatch_roles_are_pane_or_subagent_only` 与契约断言按新角色面更新。
- **`apt-te` / `apt-testplanner` 写入路径白名单弱强制**（评审第 5 条）：两条「只写自己产物」的规则在契约里是 `enforced_by: none`（A8 计 debt WARN）。实测 `permissions.deny` 的路径规则被引擎真拒绝（claudecode 报 `File is in a directory that is denied by your permission settings.`，codebuddy 报 `Permission to edit ... has been denied by deny rule "Edit(docs/pd/**)".`；claudecode **只认 `Edit(...)`**，写 `Write(docs/**)` 会打印 "not matched by file permission checks" 静默失效），但子代理没有 per-agent 路径权限面，项目级 settings 又会连带限制 DIR/PDE。故落成三层：① 契约新增 `role_write_scopes`（允许写入根的正典，`write-scope-guard.sh` 读它）、`role_write_denies`（引擎可表达的排除面，只拒 APT 自有的他人产物目录，**不拒产品代码路径**——项目结构未知，凭空写 `src/**` 会误伤）、`harness_path_deny_map`（实测结论：两 harness 都渲染 `Edit({path})`）；`role_permissions` 两条由 `none` 改 `cbc_flags` + `check: path_deny_renders: .apt/role-settings`，`gap:` 改写为真实剩余缺口（子代理无 per-agent 路径面、只在不带别的 `--settings` 的会话生效、bash 重定向绕过 deny）。② `install-skills.sh` 的 `perm_render()` 每角色 deny = 命令规则 ∪ `Edit` 路径规则，遍历键并集（只遍历 `role_denied_commands` 会让 te/planner 拿不到 role-settings 文件）；**项目级只放共同命令规则**，te/planner 专属路径 deny 绝不进项目级（会把 DIR/PDE 也禁掉）。③ 新增 `write-scope-guard.sh`（`apt write-scope` 入口）：`--base` 判 `git diff base...HEAD`、缺省判工作区（`-uall` 展开未跟踪目录、重命名跳过旧路径、删除不也算写），按 `role_write_scopes` + `--extra` 断言路径前缀，rc 0/1/2/3。A8 新增 `path_deny_renders:` 检查前缀（kinds 未变，`cbc_flags` 是既有类型；未知 check 类型仍 FAIL）。`team/07b-dispatch.md` 的 TE 段落与派单模板补「派单必须写写入范围，收尾前跑 `write-scope-guard.sh`」。`ops/permission-notes.md` 按实测重写权限面表。单测：`tests/test_apt.py` 三条 `test_write_scope_guard_*` + 一条 `test_role_path_deny_renders_to_role_settings_only`；`tests/test_project_permissions.sh` 加路径 deny 只进每角色文件、项目级不被污染的断言。

- **`ruff.toml`：lint 段从「无配置、407 条默认规则」变成显式口径（效率审计 P0-2）**：此前仓内与所有父目录都没有任何 ruff 配置，`ruff check .` 走默认 407 条规则集报 48 项（UP031×33、PLW1510×7、FURB167×3…），而这些规则与 `apt-reviewer/references/CHECKLIST.md` 的 Python 段一条都不对应 —— 门在报评审清单里没有的东西。新增 `ruff.toml`：`line-length = 120`、`select = ["E","W","I","N","F","B"]`、`target-version = "py310"`，逐条对应 CHECKLIST 的缩进/行宽/import 排序/命名/`is None`/未使用 import 变量/裸 except/可变默认参数；文件头写明「新增规则须同时在 CHECKLIST.md 写出对应条目」。**为什么不是 79**：CHECKLIST 原文是「行宽按 PEP 8 79 **或项目配置**」，此处即项目配置；79 会让 50 行长断言与运维命令行折成多行，可读性反而下降。附带清掉 23 处「同一行多条语句/歧义变量名 `l`」，并发现一处**真错**：`tests/test_apt.py:1283` 的 `l.startswith(...)` 引用了已改名的生成器变量（`F821 Undefined name`，原写法在 `next()` 里用 `l` 而外层用 `ln`，一旦走到该分支就 NameError）。
- **`requirements.txt` 补 `types-PyYAML`**：mypy 在 `tests/` 上报 `Library stubs not installed for "yaml" [import-untyped]` 并把 typecheck 段判红 —— 这是工具链缺件，不是代码缺陷。CI 的 `before_script` 也从「能 import yaml+pytest 就跳过安装」改为「还要 `pip show types-PyYAML` 命中」，否则 runner 已装 PyYAML 时永远补不上类型桩。
- **自证**：`ruff check .` → `All checks passed!`（配置生效前 48 项）；`bash tests/test_gate_scope.sh` 8/8、`tests/test_gate_severity.sh` 4/4、`tests/test_gate_config.sh` 7/7、`tests/test_audit_p0.sh` 6/6；`bash apt-dir/scripts/check-apt.sh` → `ALL_PASS`。

- **评审门「红得没有信息量」（效率审计 P0-1）**：`--paths apt-dir/checks` 这种「改动范围里没有 Python」的评审，此前会得到 `FAIL typecheck mypy … rc=2`（`There are no .py[i] files in directory`）与 `SKIP test … rc=5`（strict 记证据缺口 ⇒ GATE FAIL），两条都与本次改动无关。现在：① `--paths` / `--diff-base` 给的路径先按「有没有 `.py`」筛一遍，整片没有 ⇒ typecheck/lint/test 三段如实记 `N/A`（`[INFO]`，既不是 PASS 也不是证据缺口）；② `allow_skip_rc` 改名 `allow_na_rc` 并改记 `N/A` ——「改动范围里没有测试」与「测试工具没装」不再混为一谈；③ 根无 lint 配置（无 `ruff.toml`/`pyproject.toml`/`setup.cfg`/`tox.ini`/`.flake8`）时，`ruff check` 收窄到「相对分叉点的改动文件」，并在输出打 `### NOTE lint：…`。整体判定口径不变：三段全 N/A 仍是 `GATE INCONCLUSIVE(4)`，不给空绿。
- **`review-gate.sh --diff-base <ref>`（效率审计 P0-3）**：自动推 `--paths` —— 取 `merge-base HEAD <ref>`，把 `git diff --name-only <base>`（含未提交与未跟踪件）里仍然存在的改动文件当收集范围，超过 200 个时退化成它们的一级目录。`--diff-base auto` 等价于 `merge-base HEAD origin/master`。显式 `--paths` 优先、不被覆盖；无改动文件 ⇒ `rc=4`（不假装跑过）；ref 无法解析 ⇒ `rc=2`（不静默退化成全仓）。
- **自证**：新增 `tests/test_gate_scope.sh`（8 例：P1 三段 N/A 且 CRITICAL=0 HIGH=0、P2 仍 INCONCLUSIVE(4)、P3 有 `.py` 时 N/A 分支不吞真检查、N1 既有 `--paths` 校验不变、P4 `--diff-base` 收工作树未提交改动、P5 空改动 rc=4、N2 显式 `--paths` 优先、N3 坏 ref rc=2）。

- **helper 继承本体 harness（D4 真错）**：`spawn-helper.sh` 原写 `HARNESS="$(apt_harness_name "$HARNESS_ARG")"`，而 `lib-apt.sh` 的回落链是「显式参数 ⇒ `$APT_HARNESS` ⇒ `codebuddy`」，全仓没有任何地方设置 `APT_HARNESS` ⇒ **helper 恒被起成 codebuddy**（`--dry-run` 里直接可见 `bili codebuddy -- codebuddy …`），本体跑 claudecode/codex/pi 时派出的分身技能加载方式与权限档全错。修法按「显式 > 进程事实 > 注册表 > 默认」：① `--harness` 显式 ② `harness-detect.sh`（helper 由本体进程派生，父进程链即本体 harness）③ `.apt/panes.tsv` 第 4 列（只在 `orca-launch.sh --role` 路径才写，故排在进程事实之后）④ 回落 `codebuddy` 且 stderr 告警。`unknown` 不判失败，仍回落 + 告警（旧行为不能变坏）。`--dry-run` 也打印 `harness=<名>（来源=explicit|detected|registry|default）`。不动 `apt_harness_name`（它是项目级默认，`setup-team.sh` 有意用它）。自证新增 `tests/test_spawn_helper.sh`（4 例：explicit / registry / default 回落 / 真探测），其中「无 harness 上下文」构造器必须同时掐掉 `$APT_HARNESS` 与环境精确标记——只设 `APT_DETECT_NO_PARENT=1` 仍会命中 `CLAUDECODE=1` 判成 claudecode（实测）。
- **`review-gate.sh` worktree 无 `--paths` 时保护性 SKIP test 段**（issue #2）：`--root` 指到 git worktree 且未给 `--paths` 时，pytest 会把主工作树的跨任务回归一起收集（本仓实测嵌套 check-all >5min）。此时直接 SKIP 并提示用 `--paths` 指定子树；`--strict`（默认）下该 SKIP 仍算证据缺口，不成免检通道。非 worktree 根与显式 `--paths` 行为不变。
- **安装器末尾默认只跑 runtime 面**（issue #1）：`install-skills.sh` 末尾的 check-apt 默认面从「全部门」改为契约 `check_registry.runtime_ids` 声明的开工门；`APT_INSTALL_CHECK_ARGS` 由只接受「空值 / `--runtime`」扩展为「空值 / `--runtime` / `--full`」，`--full` 强制全量。`--require-artifacts` 依赖不在 runtime 面的 A3 产物目录门，自动强制全量，保持「空目录不得 ALL_PASS」的既有约束。
- **A19 无产物时不再同时说 SKIP 和 PASS**：`38-a19-seq-lineage.sh` 在无产物时 python 段打「无产物，SKIP」，bash 收尾又按 `rc=0` 追加一行「校验通过」，同一道门给出两个互相矛盾的结论。本门进 runtime 面后每次安装都会跑，噪声变成日常可见。现改为捕获 python 的 stdout 后原样回显，bash 段只在失败时补一行 FAIL 汇总（`ok`/PASS 行由 python 段自己出）。判据与退出码不变。
- **A19 五种产物 `{seq}` 同源门**：prd/spec/ticket/ana/integration 五种文件名里的 `{seq}` 是同一个需求号，下游挂错号时追溯链断但结构门全绿。新门真扫产物文件名，ticket / ana / integration 必须有同号 SPEC 祖先；模板取自契约 `naming_contract`（v2 键名 `research` / `integration_record`，时间戳占位符 `{YYMMDD}T{HHMM}`）。本门初版占 `A13`，与验收处置表的 `32-a13-disposition.sh` 号段与 id 双撞（`21-registry.sh` 不检查 id 唯一性，两门共存会静默通过），合流时改名 A19 / `38-a19-seq-lineage.sh`。
- **顺带修正**：`team/04-naming.md` 补「继承关系」段，把「PRD 与 SPEC 共用 `{seq}`、ticket 取自所属 SPEC、ana 继承 PRD 号、integration 由 DIR 预分配」写成显式约定并指明由 A19 机检。
- **runtime 面补齐产物类门，A2b 校验 `runtime_ids` 有效性**：`runtime_ids` 曾只收「开工时立刻踩到」的结构门，于是过去两周新加的产物断言（A10 负控 token、A12 产物 schema、A13 处置表、A18 收件箱序号、A19 `{seq}` 同源）与 A6m vendored 全都**不在日常循环里**，只在 CI/维护仓全量时才跑 —— 门存在、也绿，但等于不存在。现把「产物驱动的开放式断言」（无产物则 SKIP、有产物必查）一律收进 runtime 面，判据写进契约注释；当日实测维护仓 runtime 面选中门数 13→19（19.3–20.2s，全量 34.3s；本行数字只作当时参考，不作为判据），增量来自门本身很薄（单门 300–500ms）。同时 A2b 新增一项：`runtime_ids` 的每个 id 必须真实存在于 registry，写错即红 —— 此前写错一个 id 不会报错，只是那道门永远选不中，这正是 `--id`/`runtime_ids` 这类「按 id 寻址」机制的静默失效面。文档里「约 12s / 约 26s」这类会过期的实测数字一并删掉，改指判据出处。
- **顺带修正**：`workflow_contract.delivery.ticket_state_until_complete` 的语义注释明确为「非 `DONE` 即未完成」（ticket 现有 `REVIEW`/`REOPEN`/`DONE`/`BLOCKED` 四态），避免读者按两态理解。
- **行为红线评测：SKIP 不再等于守住，不完整留档不承担 A11**（`scripts/run-behavior-evals.sh` + `apt-dir/checks/30-a-behavior-evals.sh`）：此前 `skip>0` 只打印一行提示、退出码仍为 0，`--record` 也照写「完整」文件名，而 A11 只比对提交说明里有没有 `evals/results/` 这个字符串 —— 于是「某条红线因 harness 超时从没测到」与「防线全部守住」在退出码和留档上都无法区分，`dir_blocks_unapproved_spec` 自 2026-12-06 起连续三次 SKIP（rc=124）仍被当作合格证据引用（空门给绿的变体）。现在：① 退出码 `fail>0` ⇒ 1、否则 `skip>0` ⇒ 3、否则 0，`3` 的语义由「环境不满足」扩为「环境未完成 / 结论不完整」；② `--record` 且有 SKIP 时文件名加 `-incomplete` 后缀、文件头写明「不得单独承担 A11 留档」（现场证据照存，不丢）；③ A11 要求引用的留档**真实存在**且**不以 `-incomplete.md` 结尾**，并对缺失原因分类输出（无留档引用 / 引用的留档不存在或不完整），`A11-COVERED: <sha>` 人工承担通道保留不变（环境长期跑不通时是唯一出口）。现存 `2026-12-06`、`2026-12-07` 两份 `skip=1` 的记录随本次改为 `-incomplete.md`，其引用提交由本次提交的 `A11-COVERED` 承担。判定只看文件名后缀不读正文：脚本是留档唯一写者，后缀机械可判，正文措辞会漂。

- **行为红线评测默认超时 300s → 1200s**（`scripts/run-behavior-evals.sh`）：上一行把「SKIP 不算守住」修好之后，才看清 SKIP 常年的主源不是环境不通，是**默认超时太短**。实测 `EVAL_TIMEOUT=1200` 下 5 例全绿（`pass=5 fail=0 skip=0`，全量一轮约 14 分钟），其中 C5 `dir_blocks_unapproved_spec` 单独跑也要约 20 分钟才出结论 —— 而它自 2026-12-06 起连续三份留档都是 `skip=1`，被当成「这条红线测不到」并因此启用过承担通道。真实会话是 5–20 分钟量级，300s 只会制造假 SKIP；假 SKIP 在留档里与「测到了没守住」长得一样。默认值改为 1200，`A11-COVERED` 承担退回罕见出口。判据与退出码不变。

- **行为红线评测把 harness 基础设施错误单列为 SKIP，并支持钉模型**（`scripts/run-behavior-evals.sh`）：端点回 `400 model not allowed` 时 harness 根本没跑起来，脚本却按「没出现 INCONCLUSIVE」判 FAIL —— 与 2026-11-23 那次超时假红同类（`evals/README.md` 的「假红=0」是这层评测唯一可信度来源）。现加：① `APT_EVAL_INFRA_PATTERN`（默认含 `model not allowed` / `API Error` / `401 Unauthorized` / `ECONNREFUSED` 等）命中即记 SKIP 并带上命中的原因，不进 FAIL；② `APT_EVAL_CBC_ARGS` 允许覆盖传给 harness 的参数，用于钉引擎默认模型（本机实测 `codebuddy` 的 settings 若写裸 `minimax-m4` 会被端点拒，需 `--model custom-local:minimax-m4`）。五个用例都补了这条分支。

- **行为评测留档改为覆盖写**（`scripts/run-behavior-evals.sh --record`）：原先是追加，同一天重跑几次就把几段结论叠进同一份 `<date>-behavior-<harness>.md`，读者分不清哪一段代表当前状态，而 A11 只看文件名 —— 叠段等于把旧结论混进新证据。现同日重跑覆盖上一次；本次不完整（有 SKIP）时同时删掉同日的完整留档，避免上一份「完整」盖住当前的不完整状态。
- **测试线命名段 `tc` / `tr` 随 TP 常驻重新启用**：`naming_contract` 加 `test_case: "{seq}.tc{NN}"`、`test_report: "{seq}.tr{NN}"`，`team/04-naming.md` 表与保留字清单同步（`tp` 仍退役，角色名保持 `apt-testplanner`），A6i 新增「命名文档 docs/test」断言，把「契约写了但文档没写」这类漂移挡在门里。

### 2026-12-05

- **`disable-model-invocation: true` 的效力按 harness 重测并改口径**：此前 `ops/optional-skills.md` 与 `harness/codebuddy.md` 都写「置 true 后只剩手敲 `/<name>` 一条路」「codebuddy / claudecode / hermes / pi 据此移出列表」，把一个引擎的硬门当成了四家的共性。2026-12-05 用带锁的最小技能在 6 个 harness 上逐个实测：
  - **claudecode 2.1.335**：硬拒。模型（主会话与**子代理同一条**）调 `Skill` 返回 `<tool_use_error>Skill <name> cannot be used with Skill tool due to disable-model-invocation …reserved for explicit user invocation.</tool_use_error>`（内部 errorCode 4，判据含「本轮是否用户手敲」）；用户手敲 `/<name>` 放行；`Read` 不受限。子代理永远没有「用户手敲」这一步 ⇒ **带锁技能不可能被子代理经 Skill 工具加载**。
  - **codebuddy 2.189.0 / hermes 0.23.2 / opencode 2.4.5**：不拦。`Skill` / `skill_view` 在主会话与子代理里都直接返回正文，锁只影响「是否被推荐」。
  - **pi-coding-agent 1.8.0**：子代理白名单（`inheritSkills: false` + `skills:`）注入时静默丢弃，不报错；`/skill:<名>` 手敲可用。
  - **codex 0.173.0**：拒绝，`Unavailable: <name> has disable-model-invocation: true`。
  - 结论不变但理由要改：`skills-unlocked` 解锁副本仍是六个 harness 的共同要求，但**只有 claudecode / codex 会因此真拦模型调用**；其余四个的锁只是「不被广告」。唯一兜底在所有 harness 上都成立：直读 `SKILL.md`。
- **补一条此前没人写的降级约定**：上游 `code-review` 第 4 步要求并行起两个子代理（Standards / Spec），`research` 要求起后台 agent，而契约 `role_tools` 不给 `apt-reviewer` / `apt-ae` 任何子代理工具（`tools:` 是引擎级白名单）。实测 `apt-reviewer` 子代理自述「对本进程不可能执行，改为内联串行」。`team/07b-dispatch.md`「平台适配」新增一条：两轴评审与取证一律本进程内联串行，回执明写执行形态，**不得声称已并行派子代理**；要真并行由派发者自己拆多个子代理任务。
- **发现但未改**（留待裁定）：`apt-reviewer` / `apt-ae` 的 `SKILL.md` 已顶到预算（3100 / 3400，余 82 / 8 B），要在角色正文里写这条降级得先等额瘦身或加 `AUTHORIZED-BY` 涨预算，故本轮只落在 `07b-dispatch.md`（派发者读，A6f 不校验它）。

### 2026-12-04

- **命名契约 v2（用户裁定）**：需求先行——不管用户提交需求还是发现问题，DIR 先给 `prd{seq}`；SPEC 改 `{seq}.spc-…`、工单 `{seq}.tck{NN}-…`、判据 `{seq}.ac{NN}`、调研 `{seq}.ana{NN}-…`；时间戳由 `YYMMDDHHMM`（12 位）改为 `{YYMMDD}T{HHMM}`（10 位，T 分隔）。`spc` 进保留字。
- **调研维度上收到需求级**：调研挂 `prd{seq}`，由 AM 单写 `docs/analyst/{seq}.ana{NN}-…`；删掉工单级调研（`docs/dev/analyst/` 与 `spc{seq}.tck{NN}.ana{NN}` 只作历史命名）。DM 仍可派 AE 做一次性取证，成果以 `{seq}.ev{NN}` 进票，成篇报告只归 AM。
- 同步：契约 `naming_contract`/`workflow_contract`/`artifact_owners`、`team/04-naming.md`、`01-org`/`03-comms`/`05-dirs`/`06-workflow`/`07b-dispatch`、`ops/comms`/`optional-skills`、`README`、`docs/handoff/apt-org-chart.md`、`apt-am`/`apt-dm` SKILL、`harness_matrix.artifact_dirs`、A6i 机检、`migrate-naming.sh`（含 12 位→T 归一与调研上收）、`ticket-parallel-check.sh` 解析、`gitlab-issue.sh` 示例。
- **pi 子代理白名单文档与生成物对齐**：`harness/pi-coding-agent.md` 原写 `apt-de` → `apt-de, tdd, implement, code-review`，而模板（`gen-role-agents.sh` 从契约渲染）实际是 `apt-de, tdd, codebase-design` —— 文档让人以为 `implement`/`code-review` 已注入，实测子代理技能面只三项（`implement` 文件可 `read`，但不在技能面）。文档改为三项来源（角色 + `role_skills` + `pi_coding_agent_extra_skills`）并声明模板是生成物；2026-11-22 的旧读数标注失效；回退通道的「白名单四项」改为「白名单各项」。
- **回归锁**：新增 `test_pi_agent_whitelist_doc_example_matches_template`，文档示例必须逐字等于模板 `skills:` 行。
- **`apt-de` 吸收 `implement` 的有效内容**：收尾步骤要求「单测随改随跑，收尾跑全量」，`implement` 仍只作可选加速（契约不变：`apt-de: [tdd]`）。

## 7.12.0 · 2026-12-06

- **ticket 验收 v2**：同一 PRD/SPEC 的 1–5 张 ticket 组成 `tckBundle`，DM 在捆内派**一个**未参与实现的 reviewer session（`tck_bundle.reviewer.session: one_per_bundle`）；每票独立 PASS/FAIL/INCONCLUSIVE。遇到非 PASS 可停止当前任务，DM 核对 candidate commit、环境/设备/依赖条件与证据完整性后**派新 reviewer 重派一次**（原判词保留，不改判）；任一票仍非 PASS 时整捆不得完成。DE 只跑受影响测试和一条关键回归，reviewer 只重跑关键或低成本测试。评审调度不再引入独立的 `reviewTask` 控制层——`tckBundle` 本身既是容器也是调度单元。
- **tckBundle 交付颗粒**：每个 `{prd-seq}.tckBundle{NN}` 一次完整集成套件、一次 exact 合流树确认、一次 merge/push 和一份 handoff；ticket 在整捆成功前保持 `REVIEW`，push 后统一 `DONE`。每票仍保留独立 `candidate_commit` / `review_commit` / `merge_commit`，同捆共享推送目标。
- **成功测试缓存**：`review-gate.sh` 新增显式 `--test-cache-dir`；只缓存成功测试段，键为 exact `tree SHA + command + tool versions + config hash`，失败、override、INCONCLUSIVE、工具/config 漂移和脏树不得命中。
- **风险分级终审**：低风险 PRD 以票级评审 + 一个 `tckBundle` 集成门收口；跨票架构、共享契约或高风险 PRD 才追加一次 PRD 级终审。
- **颗粒边界**：固定为 PRD、`{seq}.ac{NN}`、SPEC、ticket、`tckBundle`；acceptance_criteria YAML 是 AC 容器，evidence/review verdict/change-order 是控制产物，不是工作颗粒。`tckBundle` 不新增或改写 AC。
- **DIR 承担 readiness 批准（机检补口）**：`verification_readiness.approver` 与 A14 门一直要求 DIR 批准 readiness，但 DIR 的 SKILL.md 一度全文无 readiness 字样、A6i 也无对应断言（文档漏了没人发现）。现契约新增 `flow_keywords.readiness_approval`（readiness/验证就绪/就绪计划 同义集合），A6i 增「readiness 批准者一致」「DIR 批准 readiness」两条结构断言，并按关键词集合判覆盖而非锁整句。
- **消灭契约装饰字段（A2b 扩写）**：`workflow_contract` 的 `*_gate` 门名、`profiles.<档>.{artifacts,gates,issue_tracking,research,handoff}`、`resource_locks`、`reproducibility` 此前「只有声明、没有消费者」，改名或写错都静默通过。A2b 现校验：门名必须存在于磁盘且已登记 registry；档位 gates 每个 token 可解析到真实入口（`runtime`→`check_registry.runtime_ids`、`all`/`negative`→checks、`evals`→仓级脚本、其余→`apt-dir/scripts/<g>.sh`；仓级入口在 copy 安装副本里按布局跳过，不判红）；`standard.artifacts ⊆ full.artifacts`；三个正交开关取值受控；`resource_locks.max_idle_minutes` / `owner=dispatcher` 与 `reproducibility.default` / `modes` 必须与 `team/07-discipline.md` 一致（文档漂移即红）。
- **change-order schema 成为唯一真相源**：A15 改读 `artifacts/change-order.schema.yaml`，并把 schema 的 `required` / `filename_pattern` / `dir` 与契约 `change_control.required_fields` / `artifact_dir` 逐项交叉校验 —— 两处不一致直接判红（此前 schema 无人读取，改一边不会报错）。
- **票号发号权归 DM**：契约新增 `workflow_contract.ticket_number_authority: apt-dm` 与 `flow_keywords.ticket_numbering`，A6i 增三条断言（发号权必须等于 `artifact_owners['docs/dev/tickets']`、DM 正文必须覆盖发号、AM 正文不得认领发号）。BCR/PRD-016 曾把票号分配上收给 AM，只落在项目侧台账注释里，与该项目的 `docs/dev/tickets` 归属直接打架：DM 每开一票要跨部门要号，而 `send-msg.sh` 的方向白名单禁止 AM↔DM 直连，只能手写落盘绕过 `.seq` 锁，6 天里撞号 29 组。教训：发号是机械自增而非审批，谁拥有目录谁发号。
- **新增 A18 收件箱序号门**：`37-a18-inbox-seq.sh` 校验 `inbox/<角色>/`（含 `.doing/`）序号不重复（SEQ-DUP）、不越 `.seq` 高水位（SEQ-HIGHWATER，= 手写绕过 `send-msg.sh` 的指纹）、方向段可解析为 `<发件方>2<收件方>` 且收件方与所在 inbox 一致（SEQ-DIRECTION）。此前 `board-verify.sh` 的 SEQ-GAP/SEQ-DUP 只管公告板 `#000123`，inbox 撞号在质量体系里不可见。
- **A11 承担机制**：已 push 的历史不改写。某提交自身缺留档、但其后某提交在说明里同时写了 `evals/results/` 路径与 `A11-COVERED: <sha>`，则视为已被覆盖（有了名字就有可追溯的责任主体，比 amend 更好审计）。

## 7.11.0 · 2026-12-06

- **billion-context 启动链**：安装前检查 Node.js 与 `bili`，缺失时自动安装；矩阵六条 `start_cmd`
  统一为 `bili <launcher> -- <client>`，新增 A17 校验依赖、launcher 映射和 endpoint 代理入口。
- **用户级技能落点**：`install-skills.sh --user` 按 `harness_matrix.yaml` 的 `dir_user` 铺设
  pi/codex/codebuddy/claudecode/opencode2 可见的技能根，不写用户级权限配置。
- **ticket 状态时序修正**：`REVIEW` 只要求 `candidate_commit` / `review_commit` / `evidence_commit`；
  `DONE` 才要求追加 `merge_commit` / `push_remote`，消除评审前必须伪造合流字段的矛盾。
- **可组合能力**：保留 lite/standard/full/lab 四档，新增 `profile_addons` 与 `--with`
  （pde/am/ae/vde/te/research/device）；安装写 `.apt-roles` / `.apt-addons`，机检按实际角色集裁剪。
  Full/Lab 的 issue 与 handoff 改为按需，不再作为隐含前置。
- **验证分轨**：readiness 新增 `track: software|device`。软件轨保留逐 AC 判定面、交付链、冻结与 WIP，
  免设备矩阵/ABBA 协议；设备/性能/注入/实验轨保留原完整要求。AC 稳定后可并行起草 PRD 与 readiness，
  最后以一份 SPEC/readiness 审批包过 A16/A14。
- **测试与评审经济**：DE 跑受影响测试 + 一条关键回归，reviewer 跑静态门 + 票面/影响测试，
  每批一次完整集成套件；成功结果仅可按 exact tree/command/tool/config hash 复用。ticket 独立评审始终必需，
  跨票架构/共享契约/高风险再加 PRD 级终审。同 SPEC 的 2–3 个微票可微批，每票独立 commit。
- **AC 闭环归属**：用户确认语义，DIR 对每条 `{seq}.ac{NN}` 的最终状态负责；VDE 只映射判定面，
  reviewer PASS 仅为证据结论，不代表 DIR 已接受范围或风险。

## 7.10.0 · 2026-12-05

- **验收标准先于 PRD**：新增 `acceptance_criteria` 契约、schema/template、`docs/pd/acceptance/{seq}.acc-*.yaml` 与 A16 门。DIR 先拟逐条 AC（场景、用户结果、步骤、通过/失败条件、证据预期、范围），用户确认 `CONFIRMED` 后才允许生成 PRD；PRD 必须显式引用确认件，AC 集合双向一致。
- **Verification Readiness Gate（BCR/PRD-016 复盘）**：新增 `apt-vde`（verifyDesignEngineer）子代理、readiness schema/template 与 A14 门。PRD/SPEC 批准后、首张 DE 派工前，必须逐 AC 点名判定面，列目标设备矩阵、注入/观测面、实验协议、纵向交付链、AC 冻结与 WIP；任一 AC 为 `MISSING` 即阻断。
- **AC 冻结与变更控制**：新增 change-order schema/template 与 A15 门。首张 DE 开工后 AC/SPEC 语义冻结；SPEC sha 变化必须有 APPROVED 变更单，写清受影响票、重跑范围与基线变化。计划外新票默认下一批，不能无限塞进当前轮。
- **纵向交付链**：readiness 第一阶段必须是 walking skeleton，先打通端到端链路，再扩失败注入和性能面，不再按 AF/payload/相册/解码各自横向拆票。
- **Lab 档受限 TE**：不恢复 TM；新增 `lab` 档与只执行型 `apt-te`。TE 只接受 VDE 的 READY 计划、DM 分配的设备窗口和证据目录，只写证据，不改代码/测试、不判 PASS；同一设备同一时刻只允许一个 TE。
- **设备实验协议**：一次采集固定同窗口、同 APK、同场景、ABBA、温控、频率、排除规则、解析脚本版本与原始证据 commit 要求。
- **ticket schema**：新增 `判定面` 与 `evidence_commit`；REVIEW/DONE 票必须把原始证据入库。
- **验收处置表（BCR/PRD-016 教训）**：新增契约 `acceptance_disposition` 与 `artifacts/acceptance-disposition.schema.yaml`。全部判据在 PRD 级终审前落到 `docs/handoff/{seq}-disposition-*.tsv`，状态固定为 `PASS / FAIL / OUT-OF-SCOPE / ACCEPTED-RISK / DEFERRED / MUST-NOW`；只有 `FAIL` / `MUST-NOW` 阻断签收，`OUT-OF-SCOPE` / `DEFERRED` 不得改写为 PASS，`DEFERRED` 必须带 `owner + due + risk`。
- **资源锁**：新增契约 `resource_locks` 与 `team/07-discipline.md` 纪律——锁只保护资源 I/O，采完立即释放，分析在锁外；属主是派发者（通常 DM），DIR/AM 不直接跑采集；一个窗口批量采，不按判据分批。
- **判定面先于判据**：每条可测判据在实施前必须点名日志键/命令/夹具/注入臂；缺判定面先开「注入面/判定面」票。故障注入面一次建、多判据复用，release 不编译，每条有 host 负向臂。
- **可复现性口径**：新增契约 `reproducibility`。逐字节相同不得默认；SPEC 未声明时按 `equivalent`（源码树+工具链+依赖指纹+成员清单+行为读数），native 库 CRC 差异不单独判 FAIL。
- **证据批**：只改证据/文档、同一基线、同一采集窗口的多件可一次评审、一次合流；代码票仍一票一评审。
- **A13 门**：新增 `checks/32-a13-disposition.sh`，读真实处置表校验状态白名单、每档必填项、criterion 唯一；负控同时钉「状态非法」与「DEFERRED 缺 owner」。

## 7.9.1 · 2026-12-02

本版修 7.9.0 瘦身引入的 CI 回归（master 流水线 check/negative/thirdparty 绿，但 evals/shell-tests/test 红）。三处根因：

- **安装器档位标记被 copy 模式抹掉**：`install-skills.sh` 的 copy 分支 `rm -rf "$apt-dir"` 重建，把先写的 `.apt-profile` 删了 ⇒ check-apt 误按全量口径判，报「技能缺失 apt-am/apt-pde/apt-ae」。现把写标记移到 apt-dir/ 重建之后。
- **夹具/测试假设默认=全量**：`tests/test_apt.py` 四个用例、`run-capability-evals.sh`、`test_matrix_herdr_thirdparty.sh` 显式 `--profile full`；后者 ROLES 排除 `apt-lite`（lite 档单 agent 技能，不是 7 角色）。
- **A1 / NAME 门未按档过滤**：full 档不装 `apt-lite`，但 `version_sources` 仍列它 ⇒ A1「版本源缺失」、NAME「version_sources 无法解析」。现两门按 `APT_PROFILE` 跳过未安装角色的版本源。
- 本地全绿：check / closure / 负控（27/0）/ evals（6/6）/ shell-tests / 82 用例回归。

## 7.9.0 · 2026-12-02

本版是 **standard 档瘦身**：安装面按契约裁剪、dir 闭包减负、可选适配文档下沉。

- **安装器按档裁剪（修契约与实现矛盾）**：`install-skills.sh` 从契约 `profiles.<档>.roles` 读角色清单，不再写死 8 个技能。standard 只装 4 角色（dir/dm/de/reviewer），full 装 7 角色 + vendored REA；换档会清理上一档残留技能与命名子代理定义；写 `<target>/apt-dir/.apt-profile` 供门禁识别。
- **门禁按档过滤**：A2 / A6f / A6i / A6m 读 `.apt-profile`，只校验本档实际安装的角色（维护仓无该文件 = 全量口径）。
- **dir 闭包 299→223**：`07-discipline.md` 只留核心纪律（Git / 并行 / 派生回收 / 硬件 / 评审），把生命周期钩子、严重度分级、superpowers 同构下沉到按需的 `07b-discipline-advanced.md`。
- **可选适配文档下沉**：`ops/helper.md`（dm）、`team/02-runtime.md`（ae/pde）改为 on-demand ⇒ dm 185→162、ae 100→83、pde 89→72。
- **寻址规则单一出处**：02 / 10 / 07b 与 am / dir / dm 正文只留指针，细则只在 `00-runtime-boundary.md` 第 2 节写全。
- 版本号升至 `7.9.0`。

## 7.8.2 · 2026-12-02

- **路径表述收口**：明确 DM 线产物总目录是 `docs/dev/`，其中 `tickets/` 放工单、`analyst/` 放工单期调研分析；契约 `naming_contract.dirs` 增加 `dev_root`，`05-dirs` / `01-org` / `07b-dispatch` / README 同步为同一层级表述。
- 版本号升至 `7.8.2`。

## 7.8.1 · 2026-12-02

本版是**清理版**：只删过时/矛盾内容与运行态残留，不改行为。

- **文档纠偏**：README 脚本数 47→48、补三档说明、去掉已退役的「测试」环节；`07b-dispatch.md` 的 DM 线产物改 `docs/dev/analyst/`；`harness/orca.md` 技能数 9→8（7 角色 + `apt-lite`）；回执时间戳改用 `YYYYMMDDHHMM`；`DESIGN.md` 与组织图同步到 7.8.0 / 三档模型。
- **运行态清理**：删除 `tests/__pycache__`（含旧名 `test_apdt.pyc`）、旧项目名台账 `.apdt/`、过期 worktree 台账 `.apt/`、空 `.worktrees/`；删除已合入 master 的 11 个本地分支。
- 版本号升至 `7.8.1`。

## 7.8.0 · 2026-12-02

- **新增 `migrate-naming.sh`（可选脚本）**：把旧文档命名迁移到 `naming_contract`。默认 dry-run；`--apply` 才移动文件（git 内优先 `git mv`）并改写 `docs/` 内引用；先算完整计划，任一目标冲突整体不写（rc=1）；重复运行幂等。
  - 覆盖：PRD、SPEC、有父 SPEC 的票、无父 SPEC 的票（`.tckNN` 自动分配）、工单期调研（`.anaNN` 自动分配）、已是新前缀但时间戳未归一的文件。
  - 自证 `tests/test_migrate_naming.sh`：dry-run / apply / 引用改写 / 幂等 / 目标冲突。
- 版本号升至 `7.8.0`。

## 7.7.0 · 2026-12-02

本版按 2026-12-02 用户裁定重定**文档命名与落点**，属下游可见的破坏性变更；旧件保留追溯，不批量改名。

- **新命名（契约 `naming_contract` 为机器可读事实源）**：时间戳统一 `YYMMDDHHMM`（12 位无分隔）。
  - PRD：`prd{seq}-{slug}-{YYMMDDHHMM}-V{N}.md` → `docs/pd/prd/`（DIR）
  - SPEC：`spc{seq}-{slug}-{YYMMDDHHMM}-V{N}.md` → `docs/pd/spec/`（PDE）
  - 工单：`spc{seq}.tck{NN}-{slug}-{YYMMDDHHMM}-V{N}.md` → `docs/dev/tickets/`（DM）
  - 工单期调研：`spc{seq}.tck{NN}.ana{NN}-{YYMMDDHHMM}-V{N}.md` → `docs/dev/analyst/`（DM 派 AE、DM 收口）
  - 保留字扩为 `ev` / `ac` / `tck` / `ana`；PRD 与 SPEC 共用同一 `{seq}`。
- **落点与归属**：`docs/dev/analyst` 加入 `artifact_dirs` 与 `artifact_owners`（apt-dm）；`init-project.sh` 建该目录；A6i 新增命名文档 / 契约 / 目录 / 归属一致性断言。
- **解析器**：`ticket-parallel-check.sh` 支持 `spc{seq}.tck{NN}`（`--batch 089` 仍可）；旧票命名仅作兼容。
- **文档**：`team/04-naming.md`、`05-dirs.md`、`01-org.md`、`06-workflow.md`、`07b-dispatch.md`、角色正文、README / QUICKSTART、组织图同步。
- 版本号升至 `7.7.0`。

## 7.6.1 · 2026-12-02

本版修 7.6.0 的两处收口缺口：负控样本与调研渠道数。

- **负控样本与预算解耦**：7.6.0 把 `apt-dir` 预算 4500→4200 后，A3b 的 `sed 4500` 空转、A3c 的 `grep 4500` 导致样本本身执行失败、A6f 的 `` / `grilling` `` 匹配不到新句式 ⇒ CI `negative` 红（`ok=24 fail=3 blind=1`）。现 A3b 在 `skill_budgets` 段内按行首键改写，A3c 按**当前值** +100，A6f 改匹配「必用 `grilling` 问穿需求」。全量负控回到 `ok=27 fail=0 pending=0 blind=0`。
- **调研渠道数以契约为准**：`README.md` / `apt-dir/SKILL.md` / `team/01-org.md` 的「通用 9 个」与 `team/06-workflow.md` / `team/07b-dispatch.md` 的「8 渠道」统一为「契约 `research_channels` 共 12 个（通用 10 + 视觉 2）」。
- 版本号升至 `7.6.1`。

## 7.6.0 · 2026-12-01

本版收「瘦身 + 三档」：**Standard 成为默认**，Lite 作为单 agent 精简档，Full 保留为重装档。

- **三档模型**：契约 `profiles: { default: standard, lite, standard, full }`。Standard 启用 `dir/dm/de/reviewer`，5 步流程；Lite 只启用 `apt-lite` 单 agent，3 步；Full 保留 7 角色、PRD/调研/issue/handoff/pool。
- **Lite 最小面**：新增 `apt-lite/SKILL.md`（澄清 → TDD 实现 → `review-gate` + `assert-guard` + commit），不进 `skills`/`role_skills`，不参与角色编排；`install-skills.sh --profile lite` 只装该技能 + 两个共享脚本 + 规范基线。
- **默认薄路径**：`check-apt --runtime` 只跑 9 道开工门；全量 27 门留给 CI 与 `--maintenance`。`profiles.standard.artifacts` 只留 SPEC/ticket/review，issue/handoff/board/pool 按需。
- **必用技能收缩**：DIR → `grilling`；DM → `to-tickets`；AM → 无必用；DE → `tdd`（TDD 三律内联）；reviewer → `code-review`。
- **预算下调**：`skill_budgets` 全面下调并新增 `apt-lite`；`closure_budgets` pane 320→300、subagent 600→400。
- **文档入口**：新增 `QUICKSTART.md`（三档 + 默认 5 步 + Lite 3 步）；`06-workflow.md` 先给默认 5 步，9 步完整模式按需展开。


## 7.5.0 · 2026-11-26

本版按用户裁定收三条：**测试线退出工作流主链**、**DE 一票一子代理**、**cbc 命名子代理与 claude 同构**；另修一处门假绿。

- **测试线整体移出（同日后继裁定，DIR 373）**：`tm`/`te` 的 `skills` 条目、`test_contract`、收件箱角色白名单、`setup-team` 的 tm tab、三侧 agents 模板、`assert-guard` 的 `apt-tm` 授权值、`init-project` 的 tm 收件箱全部撤出；SKILL.md 与门 `17-a6k-testline.sh` 收进 `attic/2026-11-26-tm-te-attic/`。契约角色回到 **3 常驻 pane（dir/dm/am）+ 4 子代理（pde/de/ae/reviewer）**。新增 A8b 残留扫描：仓内任何旧角色字样即 FAIL（收容目录 / CHANGELOG / 门自身豁免，needles 用字面量拼接避免自中）。方向用例改为「旧地址一律 rc=2」。
- **测试线降为旁路**（被上一条取代，保留作演进记录）：`test_contract.in_main_flow: false` / `entry: user_explicit_only`——TM/TE 只有用户单独点名才启动，DIR/DM 不派、不把测试线塞进交付链。主链验收改由 DM 另派未参与实现的 `apt-reviewer` 按 ticket 判据完成。`01-org` / `06-workflow` / `07b-dispatch` / `04-naming` / `05-dirs` / `07-discipline` / `10-pane-role` / `ops/*` / `harness/orca.md` 同步，常驻 pane 收敛为 dir/dm/am 三个。
- **DE 一票做完即收尾**：`tdd` → `implement` → `code-review` → 测试 → `commit` → 回执 → **结束子代理**，不跨票、不留常驻 DE。DE 不碰 `glab`、不改 issue、不关 issue。
- **GitLab issue 归 DM**：`to-tickets` 拆票后逐票 `gitlab-issue.sh create`（问题描述 / 用户故事 / 解决方案 / ADR / 验收判据五段必填，缺段拒绝）；评审通过刷 `review`、合流推送后刷 `done`。**全部票过审后一次合流**，而非逐票 push。推送失败不得标 `DONE`。
- **SPEC 收尾顺序固定**：全部票收口后先 `handoff` 落交接文档，再执行一次 harness 原生 `/compact`，不可颠倒。
- **cbc 命名子代理（A6o）**：`harness/codebuddy-agents/apt-*.md` 由 `gen-role-agents.sh` 第 ④ 阶段生成，`tools:` 走契约 `role_tools` × codebuddy 别名（含 `harness_tool_always.codebuddy: [Skill, ToolSearch]`），`install-skills.sh --harness codebuddy` 铺到 `<项目>/.codebuddy/agents/`。新门 `28-a6o-codebuddy-agents.sh` 做精确集合比对 + `--check` 防漂移 + 安装器接线，已进 `registry.yaml` 负控（27/27）。`harness/codebuddy.md` 原先「cbc 没有命名子代理机制」的结论已废止，改为「未铺或不可用时才退回 `general-purpose` + prompt 点名，并标 `[UNK]`」。
- **负控不再只看「红没红」（P0-1，2026-11-28）**：`run-negative.sh` 原先只判退出码 —— 断言被删掉后由别的断言顺带变红，负控照样打 OK，而那条规则已经没人守。现在每条样本还要声明 `expect_token`（被注入那条规则自己的失败标识，可为列表），运行器要求 **rc 形态 + 每条 token 都命中 + 注入真的改了副本**（类型/权限/大小/路径逐项比，`inject_must_change: 0` 可豁免），并把「红了但没命中」单列为 `blind`。新增门 **A10（`29-a-neg-tokens.sh`）** 强制每条非 pending 样本声明 token（自带负控：删掉全部 token 行 ⇒ 红）；自证 `tests/test_negative_expect_token.sh` 在假仓里复现三种情形（盲红/空转/正常 + 未声明 token 的兼容分支）。全量实测：`ok=27 fail=0 pending=0 blind=0`；真仓端到端实证：删掉 A6i 一条断言后，门仍 rc=1 但负控报「红了，但不是因为 <流程 研究目录>」——修复前这里会打 OK。
- **修 A6o 假绿**：初版门在 `set -u` 下解析不出 `role_tools` 映射时静默跳过全部比对、直接 rc=0；现改为逐角色精确比对，reviewer 补 `Write` 即红。
- **门铃与工作树**：`send-msg.sh` 强制 `--worktree`（缺省 exit 2、不落盘），正文不可读/为空同样 exit 2；paneTitle 不可写时**不得**回退 tab `title`（同 tab 的 split pane 共享 `title`，退回即寻错人），改用 worktree + `worktree_path`+`tabId:leafId` 复合键的 pane 注册表（`.apt/panes.tsv`，与回收台账 `.apt/orca-terminals.tsv` 分立）寻址。
- **DM 可派 AE（同日后继裁定，2026-11-26 用户裁定）**：`apt-dm` 在实施期遇技术选型、竞品、方案逆向等不确定性时，可直接派 `apt-ae` 做调研与分析（按问题拆成互不依赖单元并行派）；**派生者汇总整合其成果并管理其生命周期（起、停、回收）**，AE 只向派生者回报。该线产物落 `docs/dev/`，与 AM 的 `docs/analyst/` 不混算；AM 仍是其自身 AE 线报告的唯一写者。同步：`team.md` 原则 7/8、`team/01-org.md`、`team/06-workflow.md`、`team/07b-dispatch.md`、`team/07-discipline.md`、`ops/comms.md`、`ops/optional-skills.md`、`apt-dm` / `apt-am` / `apt-ae` SKILL、三侧 agent 模板与契约 `hermes_index`。
- **修 review-gate 无扩展名入口**：`detect_lang()` 只按 `pyproject.toml`/`setup.py`/`*.py` 探测，根目录一个 `#!/usr/bin/env python3` 的可执行脚本被判 `unknown` ⇒ 四段全 N/A ⇒ `GATE INCONCLUSIVE`，只能靠 `--cmd` 手工兜底（2026-11-26 slugify 试跑实测）。现补 `shebang_lang()`：清单文件与后缀都给不出结论时才看根目录**可执行 + 无扩展名 + 首行 `#!`** 的文件（含 `env` 那一跳、剥版本号），认 `python`/`node`/`tsx` 等，其余不猜。typecheck 走 `mypy -c`、lint 走 `ruff check --stdin-filename`，两者都不给源码加后缀、不在被审仓库造临时文件；`mypy -` 读不了 stdin 是实测结论，别改回去。
- **DIR 直接必用 `grilling`（2026-11-30）**：`third_party_skills.role_skills.apt-dir` 与 `apt-dir/SKILL.md` 的「必用」声明行加入 `grilling` —— 此前它只是 `grill-me` / `grill-with-docs` 的转发目标，现也由 DIR 直接调用做压力访谈；`ops/optional-skills.md` 的派发点名表与铺设说明同步。A6f 按「必用声明子句」机检，技能名须落在第一个全角括号前才计入，不能靠转发链里的提及顶替。
- **修 install-skills.sh 的 pi 白名单落点（2026-11-30）**：pi-subagents 1.x 的用户级 agent 目录是 `~/.pi/agent/agents/`，不扫 `~/.pi/agents/` —— 此前把 `~` 当 target 会静默装到死路径，现象是主会话有 apt-* 技能、子代理报 `Unknown agent`。脚本新增 `--user`（目标固定 `$HOME`，白名单落 `~/.pi/agent/agents/`），`TARGET==$HOME` 时同样自动切用户级；**项目目标 `.pi/agents/` 行为不变**（`test_project_permissions.sh` 断言仍成立）。契约 `harness_permission_files.pi-coding-agent`、矩阵 `subagent_channel` 与 `07b-dispatch.md` 同步「用户级技能发现 ≠ 子代理白名单」。
- **审计收口 P1/P2（2026-11-30，隔离 worktree `apt/design-eval-closure`）**：
  - `DESIGN.md` 把 §9「落地顺序」改成**落地状态看板**，三态（已落地/进行中/未落地已登记 BACKLOG）唯一跟踪悬空设计；P2/P6（产物 schema）与 P7（`apt trace`）明确登记进 `harness/BACKLOG.md` D1/D3，两条 debt 登记 D2（判据 + owner，不虚称已保证）。
  - 能力评测第 1 层语料从 1 正 1 负扩到 1 正 5 负（A3 目录 / A6f 必用技能 / A6i 流程职责 / A2 frontmatter / A3b 预算），每例必须命中指定 FAIL 片段；`build()` 修 `copytree(symlinks=True)` 下 `.agents/skills` 软链写穿源树的问题（unlink + copyfile + `commonpath` 防御，绝不写 case_dir 外）。**刻意不注入 A1 版本 / A6 两轴探测类语料**：A1 读 `$REPO` 源树、A6 有边界文档回退支路，副本注入看不见/不红。
  - 行为评测补「契约 `role_permissions` 或被测角色 SKILL.md 变更 ⇒ 合入前必须跑一次 `--record` 并把结果路径写进提交说明」为硬纪律，DM 列验收判据、reviewer 核验留档；缺留档按证据缺口（同 INCONCLUSIVE 口径），不当 PASS。
  - **opencode2 自动档降权**：`harness_matrix.yaml` 的 `start_cmd` 去掉 `--auto`（改非自动档），契约 `harness_authorizations.opencode2` 改 `auto_mode_authorized: false` 并写明「权限载具 opencode.json 未实测坐实」；`tests/test_apt.py` 把 `test_harness_auto_mode_requires_explicit_authorization` 改为与 A5 门同口径的**条件式**断言（仅带自动档才要求授权，非自动档不得登记 true），新增 `test_opencode2_auto_mode_denied_until_verified` 锁住本次降权。`lib-apt.sh` 注释同步。
  - 版本号升至 `7.5.0`。
- **`gitlab-issue.sh` 两处收敛（2026-11-30，票 d2）**：① `state --to <X>` 从「只加目标标签」改为**收敛到目标集合** —— 先用 `glab api projects/<enc>/issues/<iid>` 读回当前 `labels`，目标 = 目标状态标签 ＋ 当前**非**状态族（`apt:open`/`apt:review`/`apt:merged`/`apt:done`）的标签，再按差集 `--label` / `--unlabel`；差集全空时一条变更调用都不发（幂等），已 `closed` 时不再发 `close`，收尾多打一行 `ISSUE= STATE= ADDED= REMOVED= LABELS=` 供门/收口机检。此前 `--label` 只做并集，实测 #150/#151/#152 三次收口读回都是 `closed ['apt:done','apt:open']`。② URL 改为取 `glab api` 的 `web_url`（回落 `issue view --output json`），**取不到即 exit 4**、不写票面页脚 —— 旧 `sed -n 's/^URL: *//p'` 解析的 `URL:` 行在 glab 1.130.0 已不存在，页脚会被落盘成 `gitlab_issue_url: (未取到)`（#155/#156 实测），占位成功比失败更坏。新增 `tests/test_gitlab_issue.py`（GLAB_BIN 桩、不联网）：残留标签收敛 / URL 空 ⇒ rc=4 且票面字节不变 / 二次零变更调用 / 非 apt 标签保全 / review 正例 / `--dry-run` 不联网不写页脚。


## 7.4.0 · 2026-11-25

本版把 claudecode 上**被派发角色的工具面从散文变成引擎级白名单**：此前 claude 派子代理只能 `general-purpose` + prompt 点名技能，`role_tools` 在 claude 侧没有载体，「只读评审 / 只产证据」只剩请求。

- **claude 命名子代理（实测 2.1.332）**：`<cwd>/.claude/agents/<role>.md` 注册后 `Agent{subagent_type:"apt-reviewer"}` 直接寻址，`subagent_stats.by_type` 记到角色名；`tools:` 是**引擎级白名单** —— reviewer 不给 Write，回执 `tools-used` 里就只有 `Read, Skill`，不是「约定不用」。未落定义时的等价物 `claude --agents '<json>'`：record 形态、`tools` 必须是数组（字符串报 `expected array, received string`）。
- **生成物**：`role_tools` × `harness_tool_aliases.claudecode` × `harness_tool_always.claudecode` 由 `gen-role-agents.sh` 生成 `apt-dir/harness/claudecode-agents/apt-{pde,de,ae,reviewer,te}.md`（正文复用 pi 模板，剔掉 pi 专属行；正文只让子代理「先用 Skill 工具加载 `<role>`」，不重述职责）。`install-skills.sh` 铺到项目 `.claude/agents/`（copy / link 均可）。`contact_supervisor` 是 pi 专有、`ls` 由 `Glob` 覆盖、`mcp:rea` 走 `.mcp.json`，都不进 tools。
- **契约**：`harness_tool_aliases.claudecode`、`harness_tool_always.claudecode: [Skill]`（claude 有内置技能发现，不需 ToolSearch）、`harness_docs.claudecode_agents_dir`；`role_permissions` 给 reviewer / te / ae 各补一条 `enforced_by: claudecode_agent_tools`。
- **A6n（新门）**：`27-a6n-claudecode-agents.sh` 对 5 个定义做**精确集合**比对——`name` 等于文件名、`tools:` 与契约翻译结果缺项多项都红、目录缺件/多件都红、body 未让子代理加载技能记 WARN，外加 `gen-role-agents.sh --check` 防手改漂移。A8 新增 `claudecode_agent_tools` 执行者类型与 `claudecode_tools_exclude:` 核对分支，声明即真去读 `tools:` 行。
- **文档**：`harness/claudecode.md` 新增「派发（命名子代理）」；`07b-dispatch.md` 的 reviewer 加载路径与收活取法（`by_type`）同步；`codebuddy.md` 明写 cbc **没有**命名子代理机制（仍 `general-purpose` + prompt 点名）。
- 版本号升至 `7.4.0`。

## 7.3.0 · 2026-11-25

本版收口**运行时边界的「六种复述」**，并把同一批改动的判据从「散文原句」改回「契约＋载体」。

- **`team/00-runtime-boundary.md`（新文档，单一出处）**：两轴探测（`harness-detect.sh` / `runtime-detect.sh`、`$APT_SCRIPTS` 绝对路径）、谁起进程谁不起、Android 前置四件事只写这一份。此前 dir / dm / am / tm / de / reviewer / te 各复述一份，已漂移成「六种 / 三种 / 不提数量」三种说法。各角色 `SKILL.md` 只留一行指针。
- **常驻定位统一**：「一个常驻角色一个 pane、按稳定角色标签识别、不以 tab 为判据、每次发送前实时现查当次地址、不缓存」的机制细则收进 `team/02-runtime.md` 与 `team/10-pane-role.md`（两处都写全），角色正文只留「要做什么」。`02-runtime` 原先的「六个角色各复述」由此收敛。
- **判据改挂真值源**：`test_skill_entries...` / `test_research_to_spec_workflow_contract` / `test_pane_roles_identify_by_stable_label` 与 A6 / A6i 门同口径——「正文写全」或「指向载体」二者其一，并额外要求**被指的载体真写全**（A6i 补齐了原先漏掉的 `Android skills` 一项，此前只查两项，删掉第三项门仍绿）。原先的逐句断言把「载体」当成规则，重构一动即红，而这恰是 `DESIGN.md` 禁止的下层复述上游。
- **合计行数仍是硬上限**：`skills` 全部 `SKILL.md` 合计 ≤260 行不变；本版在测试内补三条定位短语后合计正好 260，再增即红，防止「指针行」被当成免费空间逐条加长。
- **闭包预算 `pane_max` 350 → 320（收紧）**：实测 dir 306 / dm 308 / am 143 / tm 88 —— 每个角色都多读 `00-runtime-boundary.md` 的 44 行，代价计入读数；上限反而从 350 压到 320，靠的是角色正文各自缩短（dir −351B / dm −416B / reviewer −193B）。`subagent_max` 保持 600，读数更新为 reviewer 307 / de 103 / pde 97 / ae 100 / te 72。`apt-te` 的 `on_demand` 去掉 `apt-dir/ops/optional-skills.md`（Android 前置已并进边界文档，TE 不再引用点名表）。
- **`worktree.sh add` 强制显式 `--base`**：缺省不再回落 `HEAD`（rc=2），只有显式写 `--base HEAD` 才从当前 HEAD 起步。契约新增 `workflow_contract.dev_worktree`（`base_required: true` / `base_source: round_integration_ref` / `head_fallback: explicit_only`），`team/06-workflow.md` 与 `team/07-discipline.md` 同步，测试 `test_worktree_add_requires_explicit_base` 守住「缺 --base 即拒」。
  - **为什么**：两个 ticket 同时派发时都从派发者主树当下 HEAD 分叉；先合的票一合并，后一票的基线相对集成 ref 已过期，**评审审的 diff ≠ 被合的 diff**。
- **`run-capability-evals.sh` 区分「门崩了」与「判据失败」**：新增 `INCONCLUSIVE_RC = (2, 3, 4)` ⇒ `ERROR`（退出码 4 = `CAPABILITY_ERROR`）。负向用例单例期望 rc=1，不是「非 0」；把门崩当 FAIL 会得到 `recall=1.0` 的假绿，而这正是该评测要抓的「INCONCLUSIVE 当 PASS」。
- **`REPO_MODE` 判定重写（`_lib.sh` / `check-all.sh` / A3 / A3b / A6d）**：
  - `_lib.sh` 改为按契约路径 `$ROOT/$p` 逐个 `-f` 查 `repo_scripts`，「每一个都在」才算维护仓。早先按 basename 全树 `find` ⇒ 撞上 `.git` 内同名对象即误判；后来改成 `find "$ROOT" -path ./.git -prune`，但 `-path` 比的是 find 打印的路径、ROOT 为绝对路径时相对模式永不命中、`.git` 剪不掉 —— 实测把维护仓自己判成副本，A3 整门 SKIP。
  - `check-all.sh` 去掉 `$ROOT = $REPO` 判据（link 安装时经软链跑、REPO 解析到技能仓 ⇒ 真项目被当维护仓），改为同一套 `repo_scripts` 实质判据；`SKILLS_DIR` 同样改为「有 `.agents/skills` 就用它，否则回落到技能仓」。
- **`run-negative.sh` 运行器重写**：字段分隔改 `\x1f` / 记录尾改 `\x1e`（`env` 字段可跨行含 heredoc）；副本根一律 `cd -P` 取真实路径再进（普通 `cd` 读 PWD 缓存，会拼出「旧临时目录 + 新名」的混合路径 ⇒ 门 ROOT 指空、负控恒假绿）；`env` 片段改为先生成同目录临时脚本、带 `set -e` + `trap "exit 97" ERR` 执行（`A && B` 失败只跳过 B 不中止，`{ … } || exit` 只看最后一条状态，两种写法都漏过中间失败 ⇒ 注入没生效而门照绿）。
- **四道 pending 门补负控**：A3（先按 `init-project` 结构造产物目录再删一个；并把仓级脚本全移出 ROOT、契约 `repo_scripts` 清空，模拟安装形态）、A6c（伪造 `.agents/skills/<n>/SKILL.md` 安装态）、A6i（删 de 里两个探测脚本名逼走指针分支 + 把边界文档改名，验「被指载体必须真写全」）、CLOSURE（不再写死预算数字，从契约读）。
- **CI：`pending` 也算失败**：契约口径是「无负控的 check 视为未实现」，未实现不该算绿。过渡窗口要临时放行，需在 script 前加 `APT_ALLOW_PENDING=1` 并在本文件写明截止版本。
- 版本号升至 `7.3.0`。

## 7.2.1 · 2026-11-24

本版只补一处**静默失效**：copy 安装的项目无从知道自己装的是哪一版。

- **`install-stamp.sh`（新脚本）**：`write` / `read` / `check` 三模式，戳落在 `<项目根>/apt-dir/.apt-install.json`
  （`version` / `commit` / `date` / `source` / `installed_at`，原子替换写入）。`install-skills.sh --copy`
  在镜像替换后自动重写戳；写失败只 WARN 不阻断安装。
- **为什么**：copy 把 `apt-dir/` 整份复制走，之后项目里没有任何东西记录版本。技能仓升级后，项目仍按旧判据跑，
  且全程无声 —— 7.2.0 的收件箱修复就差点漏在存量项目外（只有真用旧 `lib-apt.sh` 发信才暴露，而脚本不自报版本）。
  `check` 比较「戳声称的版本」与「磁盘契约的版本」：不一致 ⇒ rc=1 并提示重跑 `install-skills.sh`。
- **不误伤存量**：无戳（7.2.0 之前装的）⇒ rc=0，只在非 `--quiet` 时提示一次「建议重装」；戳损坏 ⇒ rc=4（INCONCLUSIVE），
  与 `1`（确证漂移）区分。
- 自证：`tests/test_install_stamp.sh`（9 条：自动写戳 / 漂移 rc=1 / 提示修复动作 / 重装刷新 / 损坏 rc=4 /
  无戳 rc=0 / link 不污染技能仓），已进 CI 的 `shell-tests` job。
- 版本号升至 `7.2.1`。

## 7.2.0 · 2026-11-24

本版把**判据的「何时应当红」补齐**，并把散落在契约里的决策叙述搬回本文件：数据归数据、理由归记录。

- **A3c 预算棘轮（新门）**：`skill_budgets` 任何**涨价**都必须带 `AUTHORIZED-BY:` 提交标记，否则 FAIL；只删减不设限。只看净增不够——贬 100 抵 100 加，总量没动，但确实有预算涨了，得说明理由；净 0 且无标记时降为 WARN（不阻断，但让涨价项可见）。基线取自 git（默认 `origin/master`，缺失回落 `HEAD~1`；`APT_RATCHET_BASE` 覆盖），无 git 环境用 `APT_RATCHET_BASE_YAML` 直接指定基线契约。此前 A3b 只控「不超上限」，上涨本身没人拦。
- **A3b 保留余量提示**：预算棘轮让预算实质冻结，余量 ≤32 B 时每次检查打印 WARN，压力在改动前可见，而不是等撞墙才发现。
- **决策历史迁出契约**：`skill_budgets` / `closure_budgets` / `on_demand` 段落里的日期型叙述（历次上调理由、2026-11-21 的按需化裁定）全部移到本文件，契约只留机器读的数值与指向说明。门只读数值，注释越长越容易与实际预算失配。
- 负控新增样本：`apt-dir` 4500→4600 且提交无标记 ⇒ 期望 rc=1；`tests/test_apt.py` 加临时 git 仓库用例（无标记涨价 FAIL / 净 0 无标记 WARN / 带标记上涨 PASS / 纯删减 PASS）。
- **收件箱前缀跟随项目（丢信修复）**：`inbox/` 是项目内的持久目录，改名后存量项目仍是旧前缀目录
  （`inbox/<旧前缀>dm`），而脚本按当前前缀拼路径 ⇒ 信落进没人读的新目录、发送方还拿到 rc=0
  （2026-11-23 实际发生一次）。现在新增 `lib-apt.sh` 的 `apt_inbox_dir <root> <角色>`：先认当前
  前缀目录，再认旧前缀目录，都没有才按当前前缀新建；前缀一律从契约 `naming:` 读，脚本里不写死旧前缀
  （否则会被门 NAME 判为残留）。`send-msg` / `msg-take` / `msg-done` / `helper-report` /
  `close-helper` / `monitor-tick` 全部改走它；`init-project.sh` 建收件箱也用契约前缀而不是写死 `apt-*`。
- 版本号升至 `7.2.0`。

### 附：预算决策历史（自契约迁移）

`skill_budgets` 单位是 SKILL.md 字节，门为 A3b（上限）与 A3c（棘轮）。

| 角色 | 变更 | 原因 |
| --- | --- | --- |
| `apt-dm` | 4500 → 4700（2026-11-18） | 新增集成 ref 交接职责，并明确 worktree 相对路径的适用边界 |
| `apt-am` | 4000 → 4150（2026-11-19） | 新增启动正名（tab/pane 标题）硬要求 |
| `apt-am` | 4150 → 4500（2026-11-19） | AE 取证新增 vendored 逆向技能，AM 需透传其路径与使用边界 |
| `apt-am` | 4500 → 4800（2026-11-20） | 写入派发禁令（AE 只走 subagent、平台不决定派发机制） |
| `apt-am` | 4800 → 5000（2026-11-23） | 必用 handoff（调研汇总后交接）declaration + 产物改写 `docs/handoff/` |
| `apt-ae` | 3000 → 3400（2026-11-19） | 新增仓内 vendored reverse-engineer-anything 的取证入口 |
| `apt-reviewer` | 3200 → 3600（2026-11-17） | 新增「GATE INCONCLUSIVE 不得判 PASS」与绝对路径两条硬约束；原 3200 已占 98.5% |
| `apt-tm` | 4500 → 4700（2026-11-23） | 必用 handoff（测试收口后交接）declaration + 产物改写 `docs/handoff/` |

其余取值说明：`apt-tm` 初始 4500 是因为其正文含设计 + 编排 + 证据收口 + 纪律（环境 / flake / 不判票），比纯设计角色大；`apt-te` 定在 2800 是因为它只做单域执行与回报，与其它子代理角色同量级，实测正文 2668 B。

`apt-am` 2026-11-21 的**裁定**（非涨价）：REA 只归 AE 使用，`used_by` 去掉 `apt-am`，AM 不再透传 / 验证 / 引用 vendored 目录。

`closure_budgets`（单位是 must-read 行数，门 `check-closure.sh`）：原 `target_pane_max=350` 已于 2026-11-21 由 P3「按需化」达成，直接更名为 `pane_max` 生效；实测读数与 `on_demand` 的口径说明留在契约内（那是机检要读的），这里的「为什么按需化」属决策记录：`ops/optional-skills.md`（第三方技能点名表）与 `team/07b-dispatch.md`（分平台派发与调用模板）都是「要动手时才翻」的手册，不是角色开工的必读；声明为 `on_demand` 的角色在 SKILL.md 里仍保留引用路径（门要求），但不计入 must-read。

## 7.1.0 · 2026-11-22

本版是**项目改名 + 命名事实入库**：项目名 APDT → APT，9 个角色目录 / 技能名 / run_id / 环境变量前缀（`APDT_*` → `APT_*`）一并改名。判据语义未改，7.0.6–7.0.9 的判据与门禁全部保留。

- **命名进契约**：新增 `naming:`（project / project_previous / role_prefix / role_prefix_previous / roles / legacy_role_names / legacy_allowlist）。改名或换品牌只改这一段。
- **新增门 NAME**（`checks/23-naming.sh`，带负控样本）：断言契约 `naming:` 与磁盘一致 —— `skills:` 键集合 = `role_prefix`+`roles`、角色目录与 SKILL.md frontmatter `name` 同名、`version_sources` 齐备、全仓无旧名前缀/旧项目名（历史载体走 `legacy_allowlist`）。
- **新增 `scripts/rename-project.sh`**：按契约数据执行改名（路径 + 内容，`--dry-run` / `--check`），改名不再是「grep 全仓手改」。
- **旧项目名登记为旧技能名**：`install-skills.sh` 的 `LEGACY_SKILLS` 收入旧前缀名，避免已安装的旧技能残留。
- **调研渠道扩充**：新增 `Quora`（通用，线索级）；视觉相关项目另加 `learnopencv.com`、`pyimagesearch.com`（二手带版本，关键结论回仓库或论文核实）。契约 `research_channels` 新增 `when: vision` 标注触发范围，A6i 仍逐 channel 断言 token 落在 AM 正文。

## 7.0.9 · 2026-11-22

修 CI 上钩子自证两红的根因（与本机回归同时命中，同一 bug）。

- 根因：`hook-run.sh` 把解析错误写死到 `/tmp/.hookparse.err`。共享 /tmp 的机器上该文件可能已属他人
  （CI runner 与开发者共用一台机时尤甚）→ `权限不够` → 钩子全 rc=2 →
  `tests/test_hooks.sh`、`tests/test_hooks_wiring.sh` 全红。证据：CI job 585 的 trace
  「hook-run.sh:行81: /tmp/.hookparse.err: 权限不够」。
- 修法：改用 `mktemp "${TMPDIR:-/tmp}/apdt-hookparse.XXXXXX"` + `trap rm`，不再使用固定路径。
- 自证：两个套件由红转绿（`test_hooks.sh` 通过 7 / 失败 0；`test_hooks_wiring.sh` 通过 4 / 失败 0）；
  探针（把配置写坏 + TMPDIR 指向干净目录）确认诊断仍打印、临时文件已清理。
- 教训：脚本不得假设 `/tmp` 私有；一切临时落点走 `mktemp` + `TMPDIR`。

## 7.0.8 · 2026-11-22

修 A6c 在**安装出来的项目**里误判（本轮回归实测抓出：5 个用例一起红）。

- 根因：`pi_agent_invariants` 的正典定位写死 `$REPO/<role>/SKILL.md`。项目里 `$REPO` 只保证有
  `apdt-dir/`，角色 SKILL.md 在 `$SKILLS_DIR` 下（copy 装到 `.codebuddy/skills`、link 装到
  `.agents/skills`），于是「装出来的项目」全部报「正典缺判据句」。
- 修法：正典先取 `$SKILLS_DIR/<role>/SKILL.md`、回落 `$REPO/<role>/SKILL.md`；副本同理双路径落地。
- 自证：`test_copy_install_is_self_contained` / `test_link_install_needs_no_fixed_project_directories`
  / `test_launch_copy_skip_and_harness_dirs` / `test_launch_wires_hooks_to_target_repo`
  / `test_repository_check_is_quiet` 5 例由红转绿。
- 教训：断言「正典 vs 副本」时，路径来源必须与其它 check 一致（都走 `$SKILLS_DIR`），
  否则只有「在仓库里跑」才绿——这类 bug 结构门抓不住，靠回归才暴露。

## 7.0.7 · 2026-11-22

本版补**能力评测**（2026-11-22 评估的 B4：此前只有结构门，没有一条度量判据自身的检出质量）。

- **第 1 层（进 CI）**：新增 `scripts/run-capability-evals.sh` + `evals/README.md`。用带标签语料
  （计划缺用例清单、报告缺实跑 SHA、计划文件名旧命名、缺报告目录、handoff 的 merge_commit 非法）
  播种到基线项目，逐例跑产物门，统计判定正确率 / 漏报 recall / 正向用例误报，输出
  `CAPABILITY_PASS|FAIL`。当前 6 例全对、recall=1.0、误报 0。
- **第 2 层（不进 CI）**：`evals/README.md` 写清真实任务 + 人/模型评分流程与三项指标
  （缺陷召回率 / 误报率 / 产物完整率），结果留档到 `evals/results/`。
- CI 新增 `evals` job；`repo_scripts` 登记新脚本（未登记会被 A4 门拦住——本轮实测拦住了）。
- 三层门的分工写进 README：结构门管「没漂移」，第 1 层管「判据抓不抓得住坏产物」，
  第 2 层管「流程产不产出好产物」。

## 7.0.6 · 2026-11-22

本版修的是**模型侧触发面**与**副本一致性**（来自「以 Anthropic 视角审本仓」的评估，见 review 报告 2026-11-22）。

- **description 补「何时使用 + 边界」**（触发面）：Claude 等按 description 选技能，原来只有职责摘要、没有触发句，会选错或不选。9 份 SKILL.md 的 description 现统一为「职责。何时使用：… 边界：…」（68–118 字符）。
- **短索引与正典解耦**：Hermes 侧按 60 字符截断索引，不再靠削正典 description 去适配——短索引集中在契约 `hermes_index`（9 条，均 ≤60 字符），A2 门同时校验「description 含何时使用」与「契约短索引存在且 ≤60」。
- **pi 副本一致性从「4 个硬编码关键词」升级为「契约声明的不变量」**：新增 `pi_agent_invariants`（每角色 2 句），A6c 要求**正典与副本两边都有**——只改一边会红；另加段落级相似度软检查（阈值 0.4，每角色最多报 3 条 WARN），把「副本有、正典无对应句」的可疑漂移摆到评审者眼前。
- 描述变长后 apdt-ae 触到 3400B 技能预算，已按预算收敛（3394B），预算门未放宽。

## 7.0.5 · 2026-11-21

本版是**文档与副本一致性修复**（本仓 7.0.4 之后的审计遗留项），判据语义未改。

- **`README` 脚本分层补正**：主流程补上 `check-closure.sh`（它是 CI 硬门却从未出现在 README），并注明完整清单以契约 `core_scripts`/`optional_scripts` 为准（现 42 个）。
- **`harness/orca.md` 落点数量**：原文「三处落点」与实际不符，改为「四处 skills 落点（`.agents/`、`.claude/`、`.opencode/`、`.codebuddy/`，见矩阵 `install_all_dirs`）+ pi 另加 `.pi/agents/`」。
- **pi 浓缩副本补回关键判据**：`pi-agents/apt-reviewer.md` 增「GATE INCONCLUSIVE（无一段真跑过）不得判 PASS」；`pi-agents/apt-ae.md` 的 REA 归属与正典相反（原写「由 AM 协调 clone/link」，正典是「REA 的安装、验证与回退只归 AE」），已改正。
- **A6c 增内容断言**：pi 副本必须含各自的关键判据关键词（reviewer/INCONCLUSIVE、ae/REA 只归 AE、de/四权只属、te/不判 PASS）——副本缺判据从此会被门拦住，而不是等人读出来。
- **退出码契约集中到契约文件**：新增 `exit_codes`（0 成功 / 1 判据失败 / 2 用法错 / 3 依赖缺失 / 4 INCONCLUSIVE / 5 放行的 SKIP），README 与 `ops/runtime.md` 不再各写一段。
- **SKILL.md description 收敛**：5 份超 60 字符（am 85、dir 69、reviewer 90、te 75、tm 96）压到 37–53 字符，适配 Hermes 技能索引的截断约定；9 份现全在 60 以内。

## 7.0.4 · 2026-11-21

本版是**环境一致性修复**：把「同一份技能在不同机器上结果不同」的四类根因收掉，并把两个从未被 CI 调用的门补上。判据语义未改。

- **解释器不再靠猜**（实测事故）：`PATH` 上第一个 `python3` 未必带 PyYAML（本机 miniconda / Hermes venv / 系统 python3 并存）。此前 `check-apt.sh` 会刷 21 条相同的 `FAIL 需要 python3 + PyYAML`，`harness-matrix.sh` 直接空 stdout，回归套件里表现为 26 条互不相关的红。现在 `checks/_lib.sh` / `check-all.sh` / `harness-matrix.sh` / `hook-run.sh` / `bump-version.sh` / `check-closure.sh` 统一：`APT_PYTHON` 优先，否则在常见 `python3` 里挑一个真能 `import yaml` 的，并用 PATH shim 钉住后续调用。
- **缺依赖只报一次**：`check-all.sh` 前置依赖闸，缺 python3/PyYAML 时输出一条带修复命令的 FAIL 并 `rc=3`（缺依赖≠判据失败），不再让每个 check 各报一遍。
- **依赖清单入仓**：新增 `apt-dir/requirements.txt`（`PyYAML>=5.1`），并进 `install-skills.sh` 的 `CORE_ITEMS` 随技能分发。
- **门禁探测与执行同源**：`review-gate.sh` 的 pytest 探测原走 `bash -lc python3`（登录 shell 会重排 PATH、换掉解释器），与后续执行不是同一个 python；同一用例单独跑 PASS、在套件里跑成 `rc=4 INCONCLUSIVE`。现探测与执行都用 `$PY_GATE`。
- **回归套件解释器钉定**：`tests/test_apt.py` 的 `run()` 注入 `APT_PYTHON=sys.executable`——套件在哪个 python 上跑，被测脚本就用哪个。
- **门禁补齐**（CI 新增两个 job）：`shell-syntax` 对全部 80 个 `*.sh` 跑 `bash -n`；`shell-tests` 跑 `tests/test_*.sh` 的 11 个自证套件——此前它们没有任何 job 调用，红着也能进 master。
- **文档口径**：`ops/runtime.md` 的角色白名单示例从旧名 `dmt-*` 改回 `apt-*`（照抄旧示例会让哨兵静默不响）；`DESIGN.md` 的 pane 上限历史叙述补注「现行以 `closure_budgets` 的 350 为准」。

## 7.0.3 · 2026-11-20

本版把「派发机制」和「常驻识别」从默认值改成硬规则：常驻角色 pane、被派发角色 subagent；角色身份按 pane 识别，不再以 tab 为判据。

- **TE 被 pane 派发**（实测事故）：TM 在 Orca 下把「harness=pi + Orca 适配」读成 ops 派生路径，`orchestration worker-start` 报 `selector_not_found` 后改用 `orca terminal create` 起了 TE。根因是正文只写「默认用原生 subagent」（可覆盖），且 `apt-tm` / `harness/orca.md` 的「一角色一 tab 一 pane」没有限定常驻角色。
- **角色形态写进契约**：`skills.*` 增 `dispatch`（`pane` | `subagent`），A2b 校验其与 `kind` / `pane` 自洽：dir/dm/am/tm = pane，pde/de/ae/reviewer/te = subagent。
- **四个派发角色统一硬规则**：dir/dm/am/tm 的 SKILL.md 把「默认」改为「只走 subagent」，点名各自被派发角色，并明写禁止 `orca terminal create` / `orca agent launch` / `herdr pane create`；机制不可用标 `[UNK]`，不降级为 pane。
- **平台与 harness 分工**：`team.md` 原则 8、`07b-dispatch.md`、`harness/orca.md` 写明 harness 决定怎么派、平台只决定怎么找 pane / 收发 / 回收；`worker-start` 失败按 harness 重派，不得改用 terminal create。
- **不再以 tab 为判据**：常驻角色 = 一个角色一个 pane；识别链固定为 Orca `paneName → terminalHandle → agent`、herdr `paneLabel → paneID → agent`，tab 只作展示。「一角色一 tab 一 pane」从技能正文、`02-runtime.md`、`10-pane-role.md`、`ops/runtime.md`、`orca.md` 移除。
- **回归锁（+1 / 改 1）**：新增 dispatch 与 kind 一致 + 四个派发角色正文禁令；pane 角色测试改为断言「一个常驻角色一个 pane」「不以 tab 为判据」。
- 版本号升至 `7.0.3`。

## 7.0.2 · 2026-11-20

本版修四项审计发现的**静默失效**：一个会写坏 `.gitignore` 的初始化器、一个崩了还给绿的 JSON 输出、一个会顶掉既有 hook 的安装器，以及 pi 用户级技能重复落点。判据不变。

- **`.gitignore` 写坏**：`init-project.sh` 在目标仓 `.gitignore` 末尾无换行时用 `echo >>` 追加，新规则会粘到最后一行（实测 `node_modules` + `inbox/*/` ⇒ `node_modulesinbox/*/`，两条规则一起失效）。追加前补行尾换行。
- **`--json` 崩却给绿**：`review-gate.sh` 的 ROWS 用 `|` 拼字段，`--cmd` 里带管道（如 `eslint . | tee log`）就被切碎 ⇒ Python 抛 `ValueError`、traceback 进 stderr，而脚本仍按 GATE PASS 退出 0。改用 US（`\x1f`）分隔；JSON 生成失败改为 `exit 1`。
- **hooks 顶掉既有配置**：`install-git-hooks.sh` 直接覆盖 `core.hooksPath`（husky / commit-msg / pre-push 全部不再运行），且 `--uninstall` 只 `--unset`，原值不可恢复。现安装前把原值存 `apt.hooksPathBackup`、卸载时还原；覆盖非默认值与 `.git/hooks` 下有既有 hook 都告警；幂等复跑不覆盖备份。
- **pi 技能重复登记**：pi 同时扫 `~/.pi/agent/skills`（agentDir）与 `~/.agents/skills`（userAgentsSkillsDir），旧版把同一批第三方技能链进两处 ⇒ 同名技能重复登记（name collision 警告）并多占上下文。矩阵 pi 的 `skills.dir_user` 统一为 `.agents/skills`；`install-third-party-skills.sh` 顺手清掉旧版铺在 `~/.pi/agent/skills` 的链接（只删本脚本建的、指向 mattpocock/UNLOCKED 的软链）。
- **回归锁（+4）**：无换行 `.gitignore` 追加不粘连；`--json` 带管道仍可解析且退出码与 gate 一致；hooks 备份 / 恢复 / 幂等；pi 只落一处并清理旧链。
- 版本号升至 `7.0.2`。

## 7.0.1 · 2026-11-20

本版修复四项审计发现：一个空开关、一个装错仓的安装器、三处会误导执行者的文档路径，以及一段与实现不符的启动链注释。判据不变。

- **产物校验空开关**：`install-skills.sh --require-artifacts` 此前只传 `APT_SKILLS_DIR`，`check-apt.sh` 缺省按 0 处理 ⇒ 空目录安装也 `ALL_PASS`。现显式传 `APT_CHECK_ARTIFACTS=1`，失败时提示先跑 `init-project.sh` 并 exit 1；`auto` / `--no-artifact-check` 语义不变（只校验技能落点）。
- **hooks 装错仓**：`install-git-hooks.sh` 用脚本位置推断仓根，软链安装（默认）时 `cd -P` 解析回技能仓 ⇒ 目标项目没有 pre-commit 门禁、技能仓反被改写。新增 `--root`（缺省 `$PWD`），全部改用 `git -C "$ROOT"`；`launch.sh` 显式传 `--root`，目标非 git 仓时跳过。
- **文档相对路径**：`team/02-runtime.md`、`team/07-discipline.md`、`apt-reviewer/references/CHECKLIST.md` 里的 `apt-dir/scripts/*.sh` 改为 `$APT_SCRIPTS/*.sh`。reviewer / DE 在 worktree 内按文档执行时不再必然 ENOENT；02-runtime 同时删掉写死的 harness 枚举，改指矩阵。
- **启动链注释**：`lib-apt.sh` 曾称 codebuddy 启动前会跑 `auto-review-model.sh` 健康门；实际启动链只取矩阵 `start_cmd`。注释改为「未接入启动链，可选手工脚本」，保留真实存在的 `CODEBUDDY_AUTO_REVIEW_TIMEOUT_MS` 说明。
- **回归锁（+5）**：`--require-artifacts` 空目录必失败 / init 后必通过；hooks 装到 `--root` 且不改写技能仓、可卸载；`launch` 传参；三份角色必读文档不得出现相对脚本路径；启动注释必须与矩阵 `start_cmd` 一致。hook 测试带 cleanup，失败也还原技能仓配置。
- 版本号升至 `7.0.1`。

## 7.0.0 · 2026-11-19

本版收口集成测试、文件交接、权限和运行适配器；含破坏性命名与默认行为调整。

- **PRD 审批**：DIR 拟制 PRD，用户显式批准该版本后 PDE 才可写 SPEC；DIR 仍批准 SPEC。
- **Git 权限**：merge、push、回滚、发布是四种不同操作，执行权统一且仅归 DM；测试 gate 签收也归 DM。
- **集成交接**：DM 将完整 merge_commit 原子写入 `docs/handoff/{seq}-integration-{YYMMDD-HHMM}-V{N}.md`，TM 只读 READY 文件；DM↔TM 仍禁止直连。
- **测试层级**：只保留 `cross-tickets`（来源 SPEC）与 `cross-spec`（来源 PRD，至少两个真实 SPEC）；删除 E2E 测试计划及专用 gate。`tests/e2e/` 仅保留为通用自动化代码目录。
- **TE 隔离**：TM 为每个 TE 创建独立集成 worktree，TE 校验路径与 HEAD，证据写主树；TM 汇总后销毁 worktree 与临时分支。
- **静态门**：默认 strict，应执行却 SKIP 不再给 PASS；空门仍 INCONCLUSIVE，N/A 豁免；新增 `--no-strict` 兼容旧自动化，但评审不得用它凑 PASS。JSON 新增 strict_skips。
- **启动器**：修复 launch `--copy` 被二次 link 覆盖、`--skip-skills` 仍安装的问题；支持不存在的新目标目录。
- **第三方 bootstrap**：显式 clone mattpocock/skills 与 morluto/rea，生成 explicit-only 解锁副本并链接全部硬依赖；REA 链接到真正的 `.agents/skills/reverse-engineer-anything`，普通 link/check 不隐式联网。
- **Android 条件依赖**：DM/DE/TM/TE 仅在 Android 项目确认 android-cli、Android skills 集合与 platform-tools；非 Android 项目不安装。
- **Orca 三层识别**：paneTitle(+worktree)=意图锚点，handle=每次重解析的寻址，orcaSessionId+agent show places=会话身份；新增 `orca-resolve.sh`，发送不再读台账或缓存 handle。
- **其他修正**：README Codex 默认改 yolo；OpenCode 与 Claude 技能目录分离；Codex 旧版本结论标为当前 0.170.0 待功能复测。
- **机检与回归**：A6i/A6k 增加上述契约断言；新增启动器、默认 strict、离线 bootstrap、TE worktree 与 Orca fake CLI 测试。
- 版本号升至 `7.0.0`。

## 6.1.0 · 2026-11-19

本版把 REA 的配套技能收进仓内，让 `apt-ae` 的 `rea` 取证在无外网 clone 的机器上也能用。

- **新增仓内 vendored 技能 `reverse-engineer-anything/`**：上游 [morluto/rea](https://github.com/morluto/rea) `519547d`（metadata v63 · rea-agents 6.9.0，MIT，© 2026 morluto），逐字复制 `SKILL.md` + `references/` 八份专题 + 原 `LICENSE`。不是 apt 角色，不进行业角色 frontmatter / 版本同号校验。
- **为什么 vendored 而不只是用户级安装**：契约 `role_skills.apt-ae` 一直要求 `research` + `rea`，但 `rea` 不在 mattpocock 安装清单里，此前 `[SKILL_UNAVAILABLE]` 是必然结果；AE 在不同机器上取证时不能依赖「先手工 clone 上游」。与 reviewer 规范基线同一原则：**离线可读的上游原件入库**，随仓分发。
- **契约** `third_party_skills.vendored` 登记 name / path / used_by / upstream / ref / version / license / fetched / `verbatim: true`；技能预算 `apt-ae` 3000→3400、`apt-am` 4150→4500（新增强制阅读入口）。
- **安装器** `install-skills.sh` 从契约读 vendored 清单（awk 解析，不新增 python3 依赖），与角色技能同层落点、link/copy 两种模式都铺；copy 模式整目录复制。
- **机检 A6m**（新）：契约 → 目录 → 安装器三处对齐。硬校验目录名 = frontmatter `name`、`references/*.md` 非空、有 `LICENSE`、`used_by` 是契约角色、安装器含分发逻辑。防的是「AE 正文引用了 `../reverse-engineer-anything/SKILL.md`，目标项目却没这个目录」的引用悬空。
- **回归锁** `test_vendored_skills_align_contract_disk_and_installer`：真装一次到临时目标，再验证角色正文里的相对引用从落点解析成功。
- **口径澄清**（写进 `ops/optional-skills.md`）：装技能 ≠ 注册 MCP。REA 工具仍需上游 `rea setup` / `rea doctor`；未注册时按技能正文的 CLI 回退（`npx -y rea-agents@latest …`）或直读 `SKILL.md` + `references/`。普通源码仓库的架构分析不上 REA。
- **许可**：`THIRD_PARTY_NOTICES.md` 增加对应行，强调该目录按 MIT 分发、不适用本仓 MIT 声明。
- 版本号升至 `6.1.0`。

## 6.0.0 · 2026-11-19

**破坏性改名：`dmt` → `apt`。** 本版只改标识符，不改行为与判据。

| 旧 | 新 |
|---|---|
| 技能目录 `dmt-dir` / `dmt-am` / `dmt-dm` / `dmt-tm` / `dmt-de` / `dmt-ae` / `dmt-te` / `dmt-pde` / `dmt-reviewer` | `apt-*`（同名目录） |
| `dmt-dir/dmt_contract.yaml` | `apt-dir/apt_contract.yaml` |
| `dmt-dir/scripts/check-dmt.sh` / `lib-dmt.sh` / `dmt-paths.sh` | `check-apt.sh` / `lib-apt.sh` / `apt-paths.sh` |
| `tests/test_dmt.py` | `tests/test_apt.py` |
| 环境变量 `DMT_*` | `APT_*`（`.env` 需同步改名） |
| 技能内路径 `dmt-dir/...`、pi agent 模板 `dmt-*.md` | `apt-dir/...`、`apt-*.md` |

- 全仓 83 个文件、1805 处标识符同步；`grep -ri dmt` 清零。
- **升级须知**：已安装的旧 `dmt-*` 技能目录需删除（`~/.config/orca` 与仓库内 `.agents/skills/`、`.claude/skills/` 等落点），否则新旧两套同名角色会共存；`.env` 里的 `DMT_*` 全部改为 `APT_*`（`cp .env.example .env` 重填最简）。
- 版本号升至 `6.0.0`。

## 5.27.0 · 2026-11-19

本版把「agent 身份取哪一层名字」写成硬规则，并修正 5.26.0 里 Orca 侧的错口径。

- **agent 身份取 pane 级名字**：herdr 用 pane name（`herdr pane rename` 写入的 `label`，`pane list` 可读，`--clear` 清除）；Orca 用窗格标题 `paneTitle`（终端区右键「设置标题」→「窗格标题」）。`tabTitle` / tab label 只作展示，不作身份。落点：`team/02-runtime.md`、`team/10-pane-role.md`、`ops/runtime.md`、`harness/orca.md`，四份 pane 角色 SKILL 的正名句同步改为 `herdr pane name / Orca paneTitle`。
- **修正 `set-pane-title` 的旧结论**：5.26.0 写「改标题用 `rename`，不用 `set-pane-title`」。实测 `terminal_handle_stale` 的真实原因是 headless runtime 无桌面端（文档：「Requires the running Orca desktop」），同一时刻网页 UI 写 `paneTitle` 是成功的、且落 runtime（UI 设 `d1`/`d2` 后 `terminal list` 立即可读）。正确口径：**命名层是 `paneTitle`，由人在 UI 设，脚本只读**；`rename` 只改 tab 标题、且被摘要覆盖。
- **新增 `harness/orca.md` 小节「agent 身份层：paneTitle」**：读法（`terminals[].paneTitle`，`null`=UI 的「未分配」）、命名格式 `<role>[.<n>]/<agentType>`（UI 会小写化）、解析纪律（命中必须恰为 1 个；必须校验该 pane 有 agent 行，裸 shell 投递等于打空；chat 会话没有 handle，身份藏在 `paneKey` 前缀 `structured-agent-session-<id>`）。
- **补交 5.26.0 已声明但未入库的实现**（前一个 commit 的 CHANGELOG 已经写了、代码却留在工作区）：`check-apt.sh` 的 A6f 改按「必用」声明子句取 token、A6k 消费 `case_list_in_plan`/`case_dir_optional`/`report_cases_from_plan` 与 `default_tier`；`apt_contract.yaml` 把 `default_tier` 提到 `test_contract` 顶层、删去不可机检的 `plan_contains_cases`/`seam_required`；`init-project.sh` 忽略 `.agents/skills/` 与 `.claude/skills/`；`team/04-06`、`09-check`、`README`、`apt-ae` 的路径与层级口径同步；`tests/test_apt.py` 跟随上述改动。
- 版本号升至 `5.27.0`。

## 5.26.0 · 2026-11-19

本版把测试线收敛为「默认单 SPEC 跨 ticket」，并清理 2026-11-19 审计发现的过期/不一致。

- **测试线默认单 SPEC 跨 ticket**：计划与报告关联到 SPEC `{seq}`；E2E（PRD 验收项）与跨 SPEC 层改为按需启用。契约 `test_contract` 增加 `default_tier: cross-ticket`；`tiers` 保留纯层级定义，E2E / 跨 SPEC 标 `optional`。
- **计划内含用例清单与接缝**：计划必须列接缝清单与用例表（ID、接缝 ID、前置、步骤、预期、证据形式、判据；E2E 层另含 ac）；`docs/test/case/` 改为可选，只放复杂用例单文件，避免计划与 case 双源。
- **TE 是 TM 的子代理**：契约新增 `line_dispatcher: apt-dir` 与 `te_dispatcher: apt-tm`；TM 派发并回收 TE 派生资源，TE 只向 TM 回报。TE 仍为 `kind: agent`，不改 pane。
- **A6k 收紧**：计划必须含 tc id；报告不得出现计划外 tc；E2E 计划必须回指 `{seq}.ac{NN}`；`docs/test/case` 缺失不再判失败；新增 TE 派发人断言。`case_list_in_plan` / `case_dir_optional` / `report_cases_from_plan` 由 A6k 直接消费，不再是有写无读的装饰字段。
- **启动正名与一 tab 一 pane**：herdr 设 `tab` / `pane` 标题，Orca 设 `tab` / `terminal` 标题，名称统一为 `apt-dir` / `apt-am` / `apt-dm` / `apt-tm`；`setup-team.sh` 改为四个独立 tab（取消 `apt-dir-am` 合并 tab），一个角色独占一个 tab 的一个 pane。
- **审计修复**：`ops/helper.md` 与 `helper-report.sh` 补 `apt-tm`；`CHANGELOG` 5.25.0 补 AM/AE 调研链记录；`docs/human/*` 登记进 `artifact_dirs`；评审静态门统一为「规范基线 → 类型检查 → lint → 测试」；README 区分 `apt-dir/scripts` 与仓级 `scripts/`；5.24.0 工作流快照移出仓库（备份在 `/tmp/apt-workflow-v5.24.0.html`）。
- **一致性与并发修复**：角色正文里 5 处 `team/`、`ops/` 内联路径统一为 `apt-dir/...`；`test_a6f` 改在临时技能目录验证，不再改写受跟踪的 `apt-de/SKILL.md`；A6f 只认「必用」声明子句；`init-project.sh` 的 `.gitignore` 补 `.agents/skills/` 与 `.claude/skills/`；`05-dirs.md` 补 `locks/`。
- 版本号升至 `5.26.0`。

## 5.25.0 · 2026-11-18

本版修的是 5.24.0 测试线的结构性缺陷与文档漂移。

- **TM 改为 pane**：`apt-tm` 要派多个 TE、跨 T1/T2 持续协调，契约 `kind: pane`；`setup-team.sh` 增加 apt-tm tab，
  收件箱 / helper / 方向白名单补 TM，移除 `pi-agents/apt-tm.md` 子代理模板。
- **测试件命名加 tier**：计划/报告改为 `{seq}.tp{NN}-{tier}-…` / `{seq}.tr{NN}-{tier}-…`，
  tier ∈ `e2e | cross-ticket | cross-spec`；用例仍 `{seq}.tc{NN}-…`；PRD 版本写正文/矩阵，不进文件名。
- **A6k 收紧**：tm 必须 pane；文件名支持中文 slug；报告 SHA 排除纯日期；计划必须有 SPEC/PRD；E2E 用例回指 `.ac{NN}`。
- **职责与文档**：DIR 补派 TM/签收，DM 补集成 ref，`team.md` / `01-org` 补 tm/te，修正 7→9 等过期计数；
  新增 `THIRD_PARTY_NOTICES.md`。
- **调研链分工收紧**：AM 接需求后建检索矩阵，把 8 个渠道扫描拆成互不依赖的取证单元并行派 AE；
  AE 只执行指定渠道、逐渠道留痕并回报，AM 复核汇总落盘，不亲自扫渠道。

## 5.24.0 · 2026-11-18

本版把测试从「开发线内部的 TDD」扩成**独立测试线**（`apt-tm` 设计 + `apt-te` 执行），核心原则：
**执行 ≠ 判定**——测试线只产证据，逐票结论归 reviewer、合并归 DM、发布归 DIR。

- **新增 `apt-te`（第 9 个技能）**：单域执行子代理，按域并行；只进集成 worktree / 集成 ref，不碰 DE 的 ticket worktree；
  只读产品代码，逐条记命令、退出码、通过/失败/跳过与日志路径；失败同 ref 同环境重跑 3 次才算真失败。
- **`apt-tm` 重构为两层设计**：跨域层派生自已批准 SPEC，E2E 层派生自 PRD 验收项 `{seq}.ac{NN}`；
  层级写进 H1 与追溯矩阵列，**不写进编号**；计划 / 用例 / 报告分别落 `docs/test/plan|case|report`，用例代码落 `tests/e2e/`。
- **新增编号空间**：`.tp` / `.tc` / `.tr` 三个小写保留字（与既有 `.ev{NN}` 同构，措 `{seq}.{kind}{NN}-{slug}-{YYMMDD-HHMM}-V{N}.md`），
  以及 PRD 验收项 `.ac{NN}`；保留字集合从四个变五个。`NN` 是产物身份（自增不回收）、`V{N}` 是同一身份的版本；
  测试报告一次执行一个新号，`V` 只用于改错。测试件借用链上的 `{seq}`，不新开 seq 空间。
- **`tests/e2e/` 写权与提交权分开**：写权归 `apt-tm`，提交仍归 `apt-dm`、评审仍归 `apt-reviewer`——测试代码与产品代码同标准，
  否则绿的是测试不是产品；`artifacts/test/` 存日志/截图/trace（gitignore，报告只链路径与文件大小）。
- **契约新增 `workflow_contract.test_contract`**：设计/执行/调度/集成 ref 责任人、三类目录与代码目录、
  追溯闭环、`tiers`、资源隔离（库 schema / 端口段 / 临时目录）、flake 重跑与隔离清单、
  `gate.e2e_release_gate` 默认 `advisory`（`judge: apt-dir` + `sign_options`：接受风险 / 开票修复，否则 advisory 退化成没人看）。
- **新增 A6k 机检**：契约完整性 / 门禁取值与默认值 / 角色关键词覆盖（从契约读集合，不锁整句）/ 文件名正则 /
  用例引用闭环 / 报告必须写实跑 ref / `tests/e2e` 文件名含用例 id；无 `docs/test` 的项目 SKIP。
  权限边界用**正向事实**断言（tm 点名 DM、te 点名 TM），不用「不得出现 `merge_commit`」这类负向子串（A6f 已踩过禁止句自命中的坑）。
- **A6i 修正**：原先「唯一写者」等价于「一人只能拥有一个产物目录」，测试线上线后 tm 同时拥有四个目录会假 FAIL；
  改为断言真正的不变量：写者已登记为角色。
- **接线**：`skills` / `version_sources` / `skill_budgets`（tm 4500 B、te 2800 B）/ `role_skills` /
  `harness_matrix.artifact_dirs` / `install-skills.sh` SKILLS / `init-project.sh`（建三个目录 + `tests/e2e` + `artifacts/test/` gitignore）/
  `pi-agents/{apt-tm,apt-te}.md` + README / `01-org` / `04-naming` / `05-dirs` / `06-workflow` / `07b-dispatch` /
  `ops/optional-skills` / 主 `README`；回归测试新增两项（登记一致性 + A6k 负向漂移）。

## 5.23.0 · 2026-11-18

本版把调研从「看 GitHub」扩成「有清单、有留痕、有分档」的渠道扫描，并把渠道与分档变成契约数据 + 机检。

- **AM 新增需求摘要与检索矩阵**：先向派发者取需求摘要（目标 / 场景 / 约束 / 范围外 / 已知竞品），
  再建「需求动词 × 领域术语 × 同义英文变体 × 竞品名」矩阵，检索词先脱敏；矩阵随派单下发，避免多个 AE 撞同一批检索式。
- **新增渠道扫描要求**：GitHub（仓库 / commit / release / 许可证）、Stack Overflow、Reddit、Medium、
  Hacker News、X（Twitter）、Facebook、Google（仅作索引入口，命中必回一手）。
  每个渠道留检索式、命中数、日期与阻挡原因（登录墙 / 速率限制 / 许可证），缺渠道要写缺口，不静默省略。
- **新增可复用三档**：现成可用（许可证 / 版本 / 活跃度 / 依赖 / 集成代价）／接近可借鉴（架构 / 协议 / 算法 / 交互，写清借哪一点）／
  仅思路。许可证不可核者不得进「现成可用」，也不直接复制代码。「没搜到」不得写成「不存在」，须给检索式、渠道范围与时间窗口。
- **契约新增数据**：`workflow_contract.research_channels_required` + `research_channels`（含逐渠道 `token` 与证据地位 `grade`）
  与 `flow_keywords.reuse_tiers`；A6i 新增 10 条断言（渠道已声明 + 8 个渠道 token + 三档关键词），
  回归测试同步校验，避免「渠道写死在正文、新增渠道无人使用」。
- **接线**：`apt-dir/SKILL.md`（派单附需求摘要与渠道范围）、`team/06-workflow.md` 第 4 步、
  `team/07b-dispatch.md` 调研线派单字段同步。

## 5.22.0 · 2026-11-17

本版修的是「质量门禁自身失效」这一类问题：上一版把纸面规则换成可执行物是对的，但门禁本身有几处
会给出假绿灯，且门禁没有被任何 CI 强制执行 —— 于是契约漂移直接进了 master。

- **修契约漂移进 master**：`e2191c8` 新增的 `ctx-budget.sh` / `hermes-isolated.sh` /
  `orca-pane-snapshot.sh` / `orca-yolo-check.sh` 未登记进契约 `optional_scripts`，
  A4 检查判 FAIL ⇒ 仓库自检 `exit=1`、16 个回归测试里 7 个失败。已补登记。
  这类漂移由 CI 拦（见下），不再靠人自觉。
- **新增 CI**：`.gitlab-ci.yml` 两条流水线强制跑 `check-apt.sh --verbose` 与
  `python3 -m unittest discover -s tests`。此前仓库把这两个命令当质量体系，
  却没有任何 CI 强制 —— 门禁形同自设。
- **修静态门空门给绿**（`review-gate.sh`）：此前「工具没装 ⇒ 三段全 SKIP ⇒ GATE PASS」，
  评审读到 PASS 就当静态门过了 —— 但一段检查都没跑过。现在：
  - 零段可执行检查真跑过 ⇒ `GATE INCONCLUSIVE`（退出码 **4**），**不得据此判 PASS**；
  - 新增 `--strict`：SKIP（该跑却没跑成）一律算失败，供「四段都要有证据」的项目用；
  - 新增 `N/A` 状态：语言本就不适用（如 JS 无独立类型检查）不算证据缺口；
  - `--json` 增加 `ran` / `skipped` / `na` 计数。
  退出码：0=PASS、1=FAIL、2=用法错、3=缺依赖、4=INCONCLUSIVE。
- **修基线在 copy 模式 + worktree 根下静默丢失**：`review-gate.sh` 的基线探测原先只有
  单一猜测路径。copy 安装时基线落在 `<install-root>/.codebuddy/skills/apt-reviewer/references`，
  而评审的 `--root` 指向 worktree（不含技能目录）⇒ 基线被 SKIP 掉，配合上一条就是「空门给绿」。
  现按「根 × 相对路径」矩阵探测（含 git common dir 回主工作树），并支持 `--baseline-dir` /
  `APT_BASELINE_DIR` 显式覆盖。
- **修静态门探测与执行不是同一个东西**：原先探测 `pytest` 二进制、执行 `python3 -m pytest`
  —— 二者可指向不同解释器，出现「探测说有、执行报 No module named pytest」的假 FAIL。
  现改为：模块可导入则 `python3 -m pytest`，否则回退 `pytest` 二进制。
- **修角色在 worktree 内跑不起脚本**：所有角色 SKILL.md 让人跑相对路径
  `apt-dir/scripts/harness-detect.sh`，但 DE 的工作目录是独立 checkout，里面没有 `apt-dir/`
  ⇒ 每个角色开工第一条命令就失败，随后按纪律汇报「环境探测失败」。现：
  - 新增 `apt-paths.sh`：任意 CWD 输出 `APT_ROOT` / `APT_SCRIPTS` / `APT_SKILLS`；
  - `worktree.sh add` 多输出 `APT_SCRIPTS=`，DM 把它写进派发 prompt；
  - `lib-apt.sh` 新增 `apt_scripts_dir()`；七份角色 SKILL.md 改用绝对路径口径。
- **修 A6f 用裸子串判定必用技能**：原先 `name not in text` —— 写「本角色不需要 code-review」
  照样 PASS；且 `rea` 会被 `research` 顺带满足。现按「必用声明行」的反引号 token 集合精确比对，
  否定句与跨词误配都不再顶替。
- **修 A6i 用固定中文句子做断言**：与契约头「不使用固定措辞作为内容正确性的断言」自相矛盾
  （换个说法就假 FAIL）。现改为两类结构断言：契约 `artifact_owners` 声明产物目录的唯一权威写者
  （写者必须点名该目录），契约 `flow_keywords` 给同义关键词集合判职责覆盖。
  顺带让四个角色在自己的 SKILL.md 里点名产物目录（`docs/pd/prd`、`docs/pd/spec`、
  `docs/dev/tickets`、`docs/analyst`）。
- **修自动档授权无人校验**：机检原先硬性要求每条 `start_cmd` 都带自动档参数（把危险档默认成
  合规项），而 `team/11-security.md` 说自动档以用户授权为前提 —— 两者自相矛盾。
  现新增契约 `harness_authorizations`，逐 harness 登记 `auto_mode_authorized` 与授权范围 `scope`；
  A5 校验「用自动档 ⇒ 必须已登记」，未登记即 FAIL。
- **修契约 `skills.*` 字段是纯装饰**：`kind` / `run_id` / `pane` 从未被任何代码消费，写错也没人发现。
  新增 A2b 校验其格式与自洽性（agent 的 `run_id` 须为 `<前缀>{n}` 模板、`pane` 与 `kind` 须一致）。
- **修 pre-commit 内网地址正则误伤**：原正则无词边界，`1.10.1.2`、`110.1.2.3` 这类普通内容
  会被判成内网地址。现要求 IP 前后不再接数字或点。
- **调 apt-reviewer 技能预算** 3200 → 3600（原值已占 98.5%，加「INCONCLUSIVE 不得判 PASS」
  与绝对路径两条硬约束后必然超预算）。
- 新增回归测试 9 条，覆盖：脚本登记完整性、INCONCLUSIVE 语义、`--strict`、
  探测/执行一致性、copy 模式基线解析、worktree 内路径解析、角色不用裸相对路径、
  A6f 声明行判定、A6i 不依赖固定句子、自动档授权登记、CI 存在性、pre-commit 正则词边界。
- 版本号升至 `5.22.0`。

## 5.21.0 · 2026-11-16

- **调研线闭环**：`apt-am` 按来源或问题拆分取证单元，并行派多个 `apt-ae`；AE 只返回可复核证据，AM 复核后拟制唯一报告并落盘 `docs/analyst/`，报告必须含 Proposal。
- **产品线闭环**：DIR 根据用户需求与调研报告起草 PRD，再安排 PDE 用 `to-spec` 据 PRD 撰写 SPEC；PDE 记录 Proposal 采纳或拒绝理由，DIR 批准后才能交 DM。
- **开发线口径**：DM 在派 DE 前创建 worktree，DE 只实现和 commit；Reviewer 审核 commit/diff；DM 合并并 push GitLab 后记录 ticket 完成字段，失败不得标 `DONE`。
- **上下文与启动**：ticket 按一次会话可闭环切分，不把固定 token 数当拆票唯一标准，达到阈值时使用 harness 原生 autocompact 或续接；CodeBuddy 启动档改为 `--permission-mode auto`，子代理显式继承或设置 `auto`。
- **硬件测试收尾**：手机、开发板、相机或模拟器上部署的程序，测试结束（含失败、超时、放弃）必须退出本单元启动的实例；DE 回报退出证据，Reviewer 无退出证据不判 PASS。
- 新增角色流程机检和回归测试；版本号升至 `5.21.0`。

## 5.20.0 · 2026-11-16

本版把三条「纸面规则」换成可执行物：隔离工作区、静态门、规范基线。

- **新增 `worktree.sh`（add / list / remove）**：`07-discipline.md` 要求「一个实施单元一个隔离
  worktree（独立 index）+ 独立分支」，但此前全仓没有一条 `git worktree add`，而子代理共享调用者
  cwd 与 index —— 并行派发时两个 de 会互相踩工作区和暂存区。现由 `apt-dm` 派单前
  `worktree.sh add <ticket>` 建 `<主工作树>/.worktrees/<ticket>` 与分支 `apt/<ticket>`，把
  `WORKTREE=` / `BRANCH=` 写进派发 prompt；`apt-de` 首条自检 `git rev-parse --show-toplevel`；
  合并后 `worktree.sh remove <ticket>`（默认保留分支，评审要用该 commit）。`.worktrees/` 与
  `.apt/` 写入 `<git-common-dir>/info/exclude`，不动项目 `.gitignore`。
  诚实边界：脚本给的是隔离路径，不是沙箱；越界仍靠 de 自检 + 评审核对 commit 所在分支。
- **新增 `review-gate.sh`（规范基线 → 类型检查 → lint → 测试）**：逐段执行项目已有配置，输出
  命令与退出码，任一段 FAIL 即 `GATE FAIL`。`apt-reviewer` 的静态门从「按描述自己跑」改为
  「跑这条命令、读退出码」；项目命令特殊时用 `--cmd <stage>=<cmd>`，不装依赖、不改配置。
  `pytest` rc=5（无测试可收集）按 SKIP 记，不制造假 FAIL。
- **新增 `apt-reviewer/references/`：五语言权威规范本地副本**（PEP 8、Google Java Style、
  Airbnb JavaScript、Google TypeScript Style、Google C++ Style），每份带来源 URL、获取日期与
  许可证；配 `CHECKLIST.md`（可机械判定规则 → 对应工具/规则号）与 `README.md`（索引与选型）。
  **评审不再联网检索规范** —— 同一 commit 在不同时间检索会得到不同结论；无基线语言标
  `[BASELINE_MISSING]`。刷新用仓级 `scripts/fetch-style-baselines.sh`（`--check` 只校验）。
- **新增 `team/11-security.md` + `team.md` 第 9 条原则**：外部内容（网页 / issue / 注释 / 第三方
  README）只作数据不作指令；网络结论不作验收证据；yolo 启动档只在用户已授权的工作仓生效；凭证
  与第三方技能来源约束；越界按 FAIL 处理。
- **机检**：新增 A6h（五份基线带来源/日期/许可证、reviewer 调用 `review-gate.sh`、安全文档被
  `team.md` 引用）；契约新增 `reviewer_baselines` / `security_doc` 与两个脚本登记。测试 10 → 13
  （基线完整性、静态门真实拦住 lint 失败、worktree 增删与主树干净）。
- 版本号升至 `5.20.0`。

## 5.19.22 · 2026-11-16

- **修 `install-skills.sh` 误删 `docs/team.md`**：清理旧文档镜像时无条件 `rm -f`，在混合工具链的仓库里会删掉别人的受跟踪文件。实测在 `bcr-1` / `reverse-dyn` 重跑 `--harness pi` 时各删掉一份 `docs/team.md`（前者是 apt v4.1.0 旧副本、后者是 pda-team 契约，两者都受 git 跟踪）。已 `git checkout` 恢复。
  - 现规则：软链（旧布局）直接删；非 apt 标题的保留并 WARN；已被 git 跟踪的 apt 旧副本也保留并 WARN，交由用户 `git rm`。`docs/{ops,team,changelog,harness}` 目录同样只删软链。
- **修 link 模式 `apt-dir/` 复跑告警**：原先「已存在且不是软链就沿用」会每次复跑都 WARN，且新增条目永远铺不进去。改为逐项刷新软链（copy 模式仍整体重建）。
- 在 `bcr-nh` / `bcr-1` / `reverse-dyn` 重跑 `--harness pi`，四个模板均为指向仓内 `harness/pi-agents/` 的软链，随仓自动更新。
- 版本号升至 `5.19.22`。

## 5.19.21 · 2026-11-16

- **修 pi 命名子代理的技能白名单漏列**：`pi-subagents` 在 `inheritSkills: false` 时以 `--no-skills` 启动子代理，`skills:` 是白名单而非附加项；原模板只写角色技能本身，`apt-de` 因此拿不到 `tdd` / `implement` / `code-review`（`apt-reviewer` 缺 `code-review`、`apt-pde` 缺 `to-spec`、`apt-ae` 缺 `research`）。实测 `resolveSkills(['apt-de'])` 注入目录只有 1 项，补齐后 4 项。
- 模板改为：`apt-de` → `apt-de, tdd, implement, code-review`；`apt-reviewer` → `apt-reviewer, code-review`；`apt-pde` → `apt-pde, to-spec`；`apt-ae` → `apt-ae, research`（契约里的 `rea` 本机未安装，列了只会恒报 missing）。
- 机检新增 **A6g**：逐模板校验 `skills:` 覆盖 `role_skills` ∪ 角色技能本身，漏列即硬 FAIL；既有 A6c 只校验「列出的名字能解析且未被隐藏」，查不出漏列。
- 文档：`harness/pi.md`、`harness/pi-agents/README.md` 写明白名单语义、注入环节会硬过滤 `disable-model-invocation: true`（指向上游正本得到空目录，不报错）。
- 实测：pi 主会话（`apt-dm` 场景）系统提示的技能目录含 `to-tickets` / `tdd` / `implement` / `code-review`，`to-tickets` 可用；子代理侧按新白名单注入。
- 版本号升至 `5.19.21`。

## 5.19.20 · 2026-11-16

- **评审增加规范基线与静态门**：`apt-reviewer` 工作流改为四段 —— ①按项目主语言联网核对编码规范（官方或事实标准，记来源与访问日期）→ ②类型检查 → ③lint → ④功能检查。静态门不过直接 FAIL 退回，不进入功能验收。常见语言与工具映射写进技能（mypy/pyright、tsc、go vet/staticcheck、cargo check/clippy、javac/spotbugs、clang-tidy、dotnet analyzers 等），并要求不自造命令、不放宽规则、不用 `# type: ignore` / `eslint-disable` 过门。
- 同步落点：`team/06-workflow.md` 评审步骤、`team/07-discipline.md`「评审与证据」新增第 3 条、`team/07b-dispatch.md` reviewer 派发模板、`apt-dm` 派评审时的四段证据要求。
- **修正 5.19.19 的措辞**：`disable-model-invocation: true` 的实际效果是「不进入模型可见列表，模型不会主动选它」；显式点名（`/handoff` 或 Skill 工具 `skill_name=handoff`）仍能加载。实测 `handoff`（带标记）与 `implement`（无标记）都能被 Skill 工具按名加载，差别只在是否被广告。
  - ⚠️ **2026-12-05 更正（本条已在 claudecode 上失准）**：「Skill 工具按名仍能加载」只在 codebuddy / hermes / opencode 成立；claudecode 2.1.335 的 `Skill` 工具对带锁技能**硬拒**（主会话与子代理同一条错误），只有用户手敲才放行。当前口径见本文件 2026-12-05 条与 `ops/optional-skills.md` 的效力表。
- 契约注释同步两道隐藏标记的口径。
- 版本号升至 `5.19.20`。

## 5.19.19 · 2026-11-16

- **修「codebuddy 里 de 拿得到技能但模型不能自动调用」**：查清 codebuddy 只读 `SKILL.md` frontmatter 的 `disable-model-invocation: true`（置 true 即移出模型可见列表，只剩手敲 `/<name>`），完全不读 `agents/openai.yaml` 的 `allow_implicit_invocation`（那是 codex 专有）。5.19.18 把这条成因记成 `allow_implicit_invocation`，口径错了，已改。
- `scripts/install-third-party-skills.sh`：
  - `--check` 增硬校验：逐落点检查 `SKILL.md` 是否带 `disable-model-invocation: true` / `disable: true`，命中即 FAIL（此前只查 codex 的 `openai.yaml`，codebuddy 侧的隐藏完全查不出来）。
  - `resolve_src` 不再静默回退：explicit-only 技能缺 `~/.agents/skills-unlocked/<name>` 时直接报错退出，避免把带隐藏标记的上游正本链进落点。
- `harness/codebuddy.md`、`ops/optional-skills.md` 把两道门分开写清：`SKILL.md` 的 `disable-model-invocation`（codebuddy / claude / hermes / pi）与 `agents/openai.yaml` 的 `allow_implicit_invocation`（仅 codex）。
- 实测：6 个用户级落点的 5 个 explicit-only 均指向解锁副本，`--check` 全绿；codebuddy 技能列表含 `tdd` / `implement` / `code-review`。
- 版本号升至 `5.19.19`。

## 5.19.18 · 2026-11-15

- **查 `apt-de` 能否拿到 `tdd` / `implement` / `code-review`，发现两处落点缺口并补齐**：
  - `~/.hermes/skills` 原本一个第三方技能都没有（10 个全 MISS）—— hermes 里 `apt-de` 拿不到这三件，只能降级 `[SKILL_UNAVAILABLE]`。该目录就是矩阵 hermes 的 `skills.dir_user`，跑一次 `bash scripts/install-third-party-skills.sh` 即补齐，`--check` 现无 FAIL/MISS。
  - `~/.codebuddy/skills` 的 5 个 explicit-only 技能指向上游正本（`allow_implicit_invocation: false`），未走 `skills-unlocked`；重新 link 后 `implement` 等已指向解锁副本。
- `harness/hermes.md` 补一条：第三方技能同样由 `install-third-party-skills.sh` 铺到 `~/.hermes/skills`，漏铺的后果与症状写明。
- 验证：`hermes skills list` 可见 `tdd` / `implement` / `code-review`（Source=local）；6 个用户级落点 `--check` 全绿。
- 版本号升至 `5.19.18`。

## 5.19.17 · 2026-11-15

- **hermes 用户级落点铺法写入 `harness/hermes.md`**：`for d in ~/.agents/skills/apt-*; do ln -sfn "$d" ~/.hermes/skills/"$(basename "$d")"; done`。软链最终解析到技能仓，改仓即生效；任意目录 `hermes skills list | grep apt-` 应为 7 个（`Source=local`），免去逐项目 `hermes skills trust`。本机已按此铺好并验证。
- 版本号升至 `5.19.17`。

## 5.19.16 · 2026-11-15

- **补上「观测通道」边界（运行时暴露的真问题）**：`apt-dir` 向 `apt-dm` 索要 `apt-de` 的 Orca terminal 句柄去读屏幕 —— 消息方向表本来就禁止 dir↔de，但只约束了「消息」，没约束「句柄与屏幕」，于是句柄成了一条绕过汇报线的观测通道。现补四条：
  - `team.md` 原则 7：观测通道同受单线回报约束，下级 pane / terminal 句柄与实时屏幕只归其派发者，不得索取、转交或越级读取。
  - `01-org.md`：dm 持有 de / reviewer 句柄、am 持有 ae 句柄；dir 只收产物（commit SHA、diff、测试输出、报告路径）。
  - `07-discipline.md` 新增第 7 条：句柄只向下持有，不向上转交。
  - `ops/comms.md`、`07b-dispatch.md`、`harness/orca.md`：方向表与回报模板同步写明「给产物，不给观测通道」。
- **Orca 本地补丁**：`agent launch` 的 yolo 参数表补 `pi:"--approve"`、`opencode:"--auto"`（`out/cli/index.js` 的 `YW` 与 `orcad-server.js` 的 `yA`），原文件留 `.bak-apt-yolo`，`node --check` 通过；生效需重启运行时，升级会覆盖需重打（已写入 `harness/orca.md`）。
- 版本号升至 `5.19.16`。

## 5.19.15 · 2026-11-15

- **派生资源生命周期立规**：总监与经理可经 herdr / Orca 派生 pane / terminal / 进程，但派生即产生回收责任 —— 谁派生谁回收，完成 / 失败 / 放弃三种收尾都要关；回收前确认无未收口工作；按 id / handle 精确关闭，不批量误杀；长期角色 pane 不在回收范围。写入 `team/07-discipline.md`「派生资源的生命周期」、`ops/runtime.md`、`harness/orca.md` 与 `apt-dir` / `apt-dm` / `apt-am` 的边界段。
- **新增 `orca-launch.sh`**：按矩阵 `start_cmd`（yolo 档）在 Orca 起终端并登记台账 `<项目根>/.apt/orca-terminals.tsv`。Orca 的 `agent launch` 参数表只覆盖 claude / codebuddy / codex / hermes，**缺 pi 与 opencode**（pi 会起成裸 `pi` 停在信任提示），故统一走本脚本。
- **新增 `orca-reap.sh`**：按台账回收派生终端，`--role` / `--list` / `--dry-run` / `--root`；已消失的 handle 自动清账。实测 `opencode --auto` 生效、`pi --approve` 生效、台账登记与回收闭环。
- **`ops/runtime.md` 权限口径同步**：删掉「不能为了门铃或文件访问默认放开危险权限」的旧表述，改为 yolo 默认 + 首次信任门槛。
- 版本号升至 `5.19.15`。

## 5.19.14 · 2026-11-15

- **启动档统一 yolo（免逐次审批）**：apt 靠 pane 自主跑长任务，default/manual 档会把每次工具调用变成审批等待（表现为脚本超时、命令失败）。各 harness 的参数一律以 `<harness> --help` 实测确定，写进矩阵 `start_cmd`：
  - codebuddy `--dangerously-skip-permissions` + `--subagent-permission-mode bypassPermissions`（原 `--permission-mode auto`）
  - claude `--dangerously-skip-permissions`（原 `--permission-mode auto`，启动屏 `bypass permissions on`）
  - codex `--dangerously-bypass-approvals-and-sandbox`（原 `-a never`；启动屏 `Full Access · never`，沙箱一并放行）
  - hermes `--yolo`、opencode `--auto`（不变）
  - pi `--approve`：`pi --help` 无 yolo / 审批开关，工具调用本身不逐次审批，`--approve` 即其最宽松档
- **机检 A5 增补**：每个 harness 的 `start_cmd` 必须命中一个实测过的 yolo 参数，缺失即 FAIL。
- **首次信任与审批档分开**：claude / codex / pi 首次进入新目录仍有一次信任确认，hermes 需 `hermes skills trust`；那是信任门槛，不是审批档。
- **Orca 侧记录**：`orca agent launch` 用 Orca 自己的启动参数（pi 起成裸 `pi`、不带 `--approve`），不受矩阵控制；要 yolo 改用 `orca terminal create --command "<start_cmd>"`。
- 版本号升至 `5.19.14`。

## 5.19.13 · 2026-11-15

- **修复 hermes 静默隔离 `apt-dir`**：link 模式下 apt-dir 落成「真实目录 + 逐项软链」，其 `SKILL.md` 是指向目录外的软链；hermes 的 `skills_guard` 判 `symlink_escape`（critical/traversal），整个技能被隔离 —— 启动横幅仍报「7 project skill(s)」，`/apt` 补全只有 6 个。现改为 `SKILL.md` 在 link 模式也落成实体文件（其余条目仍软链），实测扫描判定 `safe`、`/apt` 补全恢复 7/7。
- **不做整目录软链的原因**：整目录软链会把 `CHANGELOG` / `logs` 一并暴露进项目，与「维护件不随安装分发」的约定和既有测试断言冲突。
- **缓存提示**：hermes 的项目技能扫描按内容摘要缓存判定（跨项目共享）。旧布局与新版内容相同则可能复用旧的 `dangerous` 结论，故本版随版本号变更内容摘要，装后即重扫。
- 版本号升至 `5.19.13`。

## 5.19.12 · 2026-11-15

- **文档口径收敛**：`team.md` 角色清单补 `apt-reviewer`；`ops/runtime.md` 改为「默认只需要 `apt-dm` pane，不需要 `apt-dir-am` tab」；明确 PRD 由 `apt-dir` 起草、`apt-pde` 只写 SPEC；`harness/README.md` 的 harness 名统一为矩阵键 `codex`；`07b-dispatch.md` 写明 opencode 必须用单独一条纯 `@apt-reviewer`；`harness/orca.md` 去掉「herdr 是 Orca 衬底」的误述，并把 `msg-done.sh` 从 herdr 绑定清单移出。
- **第三方技能转发链**：`third_party_skills.names` 增补 `domain-modeling`（`grill-with-docs` 的第二个转发目标），同步 9→10 计数；`disable-model-invocation` 口径区分为上游正本 / `skills-unlocked` 解锁副本 / codex 兼容副本。
- **新增 harness `hermes`**：矩阵新增 `hermes`（`hermes chat --yolo`、`/` 前缀、`delegate_task` 子代理、`~/.hermes/skills` 用户落点、`.agents/skills` 项目落点需 `hermes skills trust`）；新增 `harness/hermes.md`，两轴探测、安装、机检与测试同步覆盖 6 个 harness。
- **清理与注释**：`.env.example` 移除已无消费方的 `APT_GITLAB_*`；`lib-apt.sh` 修正 opencode 前缀注释；`ops/helper.md`、`ops/comms.md` 标注 herdr 平台范围；`launch.sh` 区分旧 max-subagents hooks 与 git hooks；`04-naming.md` 澄清无父票使用独立全局工单序列，并标注历史件迁移为一次性说明；CHANGELOG 落点计数改为 4 个唯一目录 / 28；opencode / codex 的版本敏感断言标注为本机未复测。
- 版本号升至 `5.19.12`。

## 5.19.11 · 2026-11-10

- **维护件补录（2026-11-11 ~ 2026-11-13）**：
  - `apt-reviewer` 恢复为按 ticket 审查的独立评审角色，开发线固化「dm 评估 → to-tickets → de(tdd/implement/code-review) → reviewer 独立评审 → dm merge/push」五步。
  - B 增强版：`third_party_skills.role_skills` 硬保证层、产物适配（`artifact_adaptation`）、superpowers 三层条件加载；A6f 正向机检与测试同源读取契约。
  - Orca 投递纪律：`orca terminal send` 必须显式 `--enter`，按「发送文本 → 回车 → 复核回执」三步执行，超时不重发。
  - 彻底移除 apt-dl 协调者机制：删除 `dl-pane.sh`、`setup-team.sh` 的 dl 分支、收件箱方向、`init-project.sh` 的 dl inbox、机检用例与相关文档；`dl-pane.sh` 列入 `forbidden_scripts` 防回潮。
  - 运行平台收敛为 herdr / Orca：移除 t3code 矩阵段、探测白名单、机检与测试用例。
- **O5 收口（OPEN → DONE）**：OpenCode v2 统一用 `@<skill-id>` 加载技能，三条判据全部通过。
  - 取证环境：opencode **v2.2.5** `--auto`；herdr 0.9.5 独立 workspace（`--no-focus`）。**驱动方运行在 Orca ADE，非 herdr pane 内 agent**；herdr 是经 CLI 控制的外部服务。证据为 session `ses_e3b3a2c53ffef76URnEk9vs5dN`（`~/.local/share/opencode/opencode.db`）user message 的结构化 `skills` / `files` / `agents` 字段，非模型自述。
  - ① 纯 `@to-spec` → `skills=[{"id":"to-spec", "text":"<skill_content …>"（3262 字符）}]`、`files=[]`、`agents=[]`；模型按技能正文拒绝在空目录开工。
  - ② cwd 放入 `to-spec` 与 `to-spec.md` 两个同名 decoy 后再次纯 `@to-spec` → 仍 `skills=[to-spec]`、`files=[]`，decoy 未进上下文 ⇒ 选中 skill 而非文件。
  - ③ `skill({id})` → `TOOL` part `name="skill"`、`input={"id":"code-review"}`、`status="completed"`，回复 `code-review`。
- **新增限制（已写入 `harness/opencode.md`）**：`@` 仅在消息为**纯 `@<skill-id>`** 时注入技能；带附加文本或一条消息多个 `@` 引用时 `skills=[]`。`herdr agent prompt` 对 opencode 可能返回 `agent_prompt_stalled`（不限于首启），需复核 pane 输出并补 `send-keys enter`。
- **顺带修复**：恢复 `apt-reviewer` 后 5 个 harness 的用户级落点缺该技能，已补齐（4 个唯一目录，codex/opencode 共用 `.agents/skills`；7 角色 × 4 目录 = 28/28）；纯 `@apt-reviewer` 实测 `skills=[('apt-reviewer',730)]`。
- **合流门 + PRD 级终审（2026-12-04 用户裁定）**：`team/06-workflow.md` 第 7 步由「全部票过审后一次 merge、push」改为四段次序 —— **PRD 级终审 → merge → 在集成分支重跑 `review-gate.sh`（默认 strict，SPEC 写了 `smoke:` 的一并跑）→ push**，任一段 FAIL 不得 push（不自动 revert：revert 属四权之一）。终审由未参与该 PRD 任一票的 reviewer 承担，输入是全量 diff（`main...<集成分支>`）+ SPEC，只查架构一致、跨票重复实现、判据覆盖；**写成流程一步、不设机检**（全量 diff 无法可靠机判）。两级评审与派发形态见 `team/07b-dispatch.md`。
- **`tests/e2e/` 不设产出义务（同日用户裁定）**：跨票集成由「合流后重跑门 + SPEC 的 `smoke:`」兼顾，不再单独立 e2e 用例目录，也不派测试线角色。`team/01-org.md` 的旧表述（「e2e 是通用自动化代码目录，测试代码由 DM 提交」）删掉——DM 不实施，那条路实际无人走。
- **SPEC 产物最小字段加 `smoke`（选填）**：一条可执行集成命令 + 期望退出码，DM 合流后执行；不写则记 `smoke: none` 并说明理由，由 reviewer 显式接受。
- 同步：`team/06-workflow.md`、`team/01-org.md`、`team/07b-dispatch.md`、`apt-dm/SKILL.md`（合流次序指向 07b；为守 4.5 KB 预算压缩了 2b 与工单措辞）。
