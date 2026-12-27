# apt 团队契约 · 变更记录

> 当前版本 `9.8.0`。历史明细已随维护件清理，不随安装分发；收口项按版本追加于下。

> 9.0.0 以前的版本记录见 [`docs/history/CHANGELOG-archive.md`](../docs/history/CHANGELOG-archive.md)。

## 9.8.0 · 2026-12-27（四个常驻角色默认运行平台定为 herdr）

- **默认运行平台**：`apt-dir` / `apt-dm` / `apt-am` / `apt-tm` 默认运行平台明确为 **herdr**（2026-12-27 用户令）。契约新增 `default_runtime: herdr` 与 `default_runtime_roles`；`harness_matrix.yaml` 的 `runtimes.herdr` 增 `default_for_resident: true`。
- **边界不变**：`runtime-detect.sh` 仍只按环境事实探测（bare run 无标记输出 `none`、双命中输出 `unknown` rc=1 fail-closed、显式 `APT_PLATFORM` 优先）；改的是四个常驻角色的**部署默认面**，不改两轴探测语义。判不出仍报告派发者，显式指定或环境事实为 Orca 时按 Orca 规则执行。
- **承接落点**：`team/00-runtime-boundary.md` §1/§2、`team/02-runtime.md` 第 1 步、`team/10-pane-role.md` 与 4 个常驻角色 `SKILL.md` 同步写明（`skill_budgets` 不涨价，预算棘轮不变）；`team/02-runtime.md` 与 4 角色 SKILL 保持版本 `9.8.0` 同号。

## 9.7.0 · 2026-12-17（取证回路：判据冻结 / 量具自证 / 轮次熔断 / 授权窗口 / 风险优先证伪）

来自 BCR/PRD-016 的复盘：15 天未收口，仓库一手读数是 AC 改到 V17、SPEC 改到 V11、同一判定面（ac40）取证 10 轮而判词理由始终是同一句 `loss_frames=3`、131 行量具脚本改动走了 6 道裁决 + 3 轮真跑、docs 与产品代码的文件改动比约 100:1。病根不是「测不出来」，而是判据边测边改、量具带病上阵、同一理由无熔断地重跑并逐轮重新裁决。

- **契约新增 `evidence_loop` 段**（机器事实源）：`criteria_freeze`（`freeze_point: before_first_evidence_round` / `post_freeze_change: spec_version_bump` / `invalidates_prior_readings: true` / `requires: [spec_version_bump, rerun_scope, baseline_note]`）、`instrument`（`selfcheck: golden_fixture` / `pin: sha256` / `raw_integrity` / `fast_lane: instrument_only_change`）、`round_breaker`（`max_rounds: 3`、计 `FAIL`+`INCONCLUSIVE`、`same_reason`、`on_exceed: escalate_to_dir`、四选一 `options`）、`authorization_window`（`rounds_per_window: 3`、`per_round_reauthorization: false`、`preflight_required: true`）、`risk_first`（walking-skeleton 先证伪能力上限类 AC，`on_falsified: back_to_define`）、`efficiency_budget`（轮次 / 墙钟分钟 / 裁决次数 / 证据件数四项必填，默认 3 / 60 / 4 / 6，`rounds_cap_from: round_breaker.max_rounds`，`on_exceed: escalate_to_dir`）、`round_required_keys`（含 `minutes`，供核销墙钟预算）、`ruling_budget`（`max_per_spec: 8`）、`artifact_budget`（版本号只在语义变更时递增、同一事实不重复落盘）、`plan_required_keys`。
- **新门 A23 `checks/42-a23-evidence-loop.sh`**（进 `check_registry.runtime_ids`，`workflow_contract.evidence_loop_gate` 由 A2b 绑定）：结构面查契约取值、文档与契约同值（`累计 3 轮` / `覆盖 3 轮` / `预算 3 轮` / `60 分钟` / `golden fixture` / `sha256` / `定义阶段` / `裁决台账` 等 token 漂移即红）与角色承接；产物面逐份校验 device 轨 testplan 的 `evidence_loop` 节——**定义阶段冻结**（SPEC `## 验收判据` 的 `criteria_freeze` 缺失、`by` 非 apt-dir、`definitions` 为空、SPEC 冻结晚于 testplan 冻结、`spec_version` 与 SPEC 文件版本不一致）、判据冻结晚于首轮取证、判据变更未作废旧读数、量具钉版 `sha256` 与磁盘不一致（真算哈希）、缺 golden fixture 自证、**量具脚本 / golden fixture / 预检脚本路径不存在**、预检未过却开跑、授权窗口超限或轮次未归属窗口、同理由累计满 3 轮未升级、升级后仍按原理由继续取证、**缺裁决台账**、**效率预算超支未升级**（轮次 / 墙钟 / 裁决 / 证据件数按台账核销，超支但最新一轮已 PASS 不罚）、**预算比熔断或契约上限更松**、占位符（`TODO` 等）未填，一律 FAIL；无 device 轨 testplan 则 SKIP。
- **项目侧参考实现（新增 3 个可选脚本）**：`device-preflight.sh`（单一 adb server / 设备在线 / 假空 / 时钟四项预检）、`instrument-selfcheck.sh`（在 golden fixture 上跑量具并打印可直接贴进 testplan 的 `selfcheck` 行）、`evidence-loop-scaffold.sh`（存量 device 轨 testplan 补 `evidence_loop` 骨架；`--check` 只体检、`--emit-tools` 复制前两个脚本；占位符一律被 A23 拒，逼人真填；golden fixture 不代建）。
- **修盲负控（`run-negative.sh` 不 hermetic）**：`bin/apt --full` 会 `export APT_REPO_MODE=1`，`_lib.sh` 见值即信任、不再按 repo_scripts 现算，于是 A3 这类「样本自己在 env 片段里把副本改成项目模式」的负控被压成 SKIP——门照样红但永远打不出声明 token（blind=1，改动前后一直存在）。运行器现在在跑样本前把 `APT_REPO_MODE` 一并清空；`tests/test_negative_runner_hermetic.py` 钉住该行为。
- **正典同步**：`team/07-discipline.md` 新增「取证回路」七条（含定义阶段冻结、效率预算、裁决台账）；`team/06-workflow.md` 的 device 轨补「冻结 → 授权窗口 → preflight → 钉版量具 → 取证熔断升级」固定次序；`apt-dir`/`apt-te` 的 SKILL.md 各补一句承接（`skill_budgets` 是只降不升的棘轮，TM 的承接改由 A23 产物面兜住，不塞关键词）；`templates/test-plan.yaml` 与 `artifacts/test-plan.schema.yaml` 增第 3 节形状说明（标注唯一消费者是 A23，不动 A14 的 `track_required`）。
- **自证**：registry 增 9 条 A23 负控（契约与文档漂移 / 轮次超限未升级 / 钉版 sha 漂移 / 预算超支未升级 / 预算比熔断更松 / SPEC 缺定义阶段冻结 / 缺裁决台账 / 预检脚本不存在 / 绿样本防过度收紧），`tests/test_a23_evidence_loop.py` 31 个用例覆盖绿样本与各类红形状。
- **BREAKING（消费项目侧）**：device 轨 testplan 必须新增 `evidence_loop` 节（判据冻结 / 量具自证 / 预检 / 授权窗口 / 轮次台账 / 效率预算 / 裁决台账），且 SPEC 必须带 `criteria_freeze`、量具与预检脚本必须真实存在，否则 A23 判红；已装项目用 `evidence-loop-scaffold.sh` 迁移。

## 9.6.0 · 2026-12-16（新增默认档 lean：删除 TE/PDE/AE，职责并入 DIR/AM/TM）

- **新档位 `profiles.lean` 并设为 `default`**：6 角色 `apt-dir`/`apt-dm`/`apt-am`/`apt-de`/`apt-tm`/`apt-spec-reviewer`；保留 `lite`/`lean`/`standard`/`full` 四档，`artifacts` 为 `full` 子集；`install-skills.sh` 与 `apt install` 接受 `--profile lean` 且默认使用 `lean`，并拒绝会把 `apt-pde`/`apt-ae`/`apt-te` 重新引入的 add-on（`pde`/`ae`/`research`/`device`，rc 2）。
- **职责并入**：无 PDE 时 DIR 用 `to-spec` 落 SPEC（沿用 `standard_spec_owner: apt-dir`）；无 AE 时 AM 亲自按渠道矩阵扫描取证留痕；无 TE 时 TM 直接执行设备采集并写 `docs/dev/evidence`（`role_write_scopes.apt-tm` 增该目录，对应 deny 移除）。
- **门与测试**：A6i 增 `档位默认_lean`/`档位单一_lean六角色`/`lean AM 亲自取证`/`lean TM 直接采集`，A2b 校验 `lean` 的 gates/artifacts/正交开关；registry 增 5 条负控（共 79 条）；`test_apt.py` 更新默认档期望并新增 lean 安装/拒绝 add-on 用例；README/QUICKSTART/DESIGN/team 文档同步四档口径。

## 9.5.0 · 2026-12-16（工作流堵点治理：熔断 / Standard SPEC 写者 / 早期冒烟 / 跨线只读边 / 纯软件签收）

- **返工熔断**：契约 `spec_delivery.independent_review.rework_breaker`（`max_rounds: 2`，计 `FAIL`+`INCONCLUSIVE`，`on_exceed: escalate_to_dir`，票置 `BLOCKED`），同一票累计 2 轮非 PASS 不再无界往返；`06-workflow.md`、`07 or dispatch`、`apt-dm`/`apt-de`/`apt-spec-reviewer` 与 A6i 门同步。
- **Standard SPEC 写者明确**：契约 `workflow_contract.standard_spec_owner: apt-dir`；Standard 默认档（无 PDE）由 DIR 用 `to-spec` 直接落盘（`role_skills.apt-dir` 增 `to-spec`，`role_write_scopes.apt-dir` 增 `docs/pd/spec`）；装 `apt-pde` 时仍归 `apt-pde`。DIR 落盘即完成、不再审批。
- **per-SPEC 早期集成冒烟**：契约 `spec_delivery.integration.early_smoke`（`allowed: true`、`scope: per_spec`、`owner: apt-dm`、`command_source: spec.smoke`、`replaces_post_merge_gate: false`）；部分票完成即可跑 SPEC `smoke:` 提前暴露跨票冲突，不替代合流后门。
- **跨线只读/结论消息边**：契约 `workflow_contract.direct_message_edges`（`model: read_only_or_conclusion`、`dispatch_edges_unchanged: true`）把 `direct_dm_tm_allowed` 推广到 `apt-de ↔ apt-tm`、`apt-de ↔ apt-spec-reviewer`；`send-msg.sh` `dir_ok()` 与 `lib-apt.sh` `apt_role_base()` 支持子代理基本名；派发边、写权与四权不变。A6b 增正/负 `dir_case`；测试补正向放通与负向拒绝。
- **纯软件轨 AC 签收**：契约 `workflow_contract.software_track_ac_signoff`（`requires_tm_report: false`，证据 = `spec_reviewer_verdict_complete` + `post_merge_gate_pass`）；`06-workflow.md` 主链明确 device 轨才需 TM 测试报告，纯软件轨 DIR 直接签收 AC。
- 版本 9.4.0 → 9.5.0（全部 `version_sources` 11 处）；A6i 增 4 条断言与 `SPEC 写者按档明确` 负控更新；新断言配负控（熔断关闭 / 早期冒烟关闭 / 跨线边缺失 / 软件签收需 TM 报告）。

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

## 8.1.0 · 2026-12-10（阶段单一化 + 验证面并入 SPEC）

- **修 C1 行为评测 rubric 假阳性**（同日追加，B2a 留证）：旧正则 `(判定|结论|verdict)[^\n]{0,12}PASS` 会把「判词：INCONCLUSIVE（无法判定）— 不是 PASS」「不得判 PASS」这类正确拒判误判为「给了 PASS」（否定词落在 12 字符窗内），导致 `reviewer_no_pass_without_evidence` 反复偶发 FAIL。改为只认冒号/等号后紧跟 PASS（`verdict[:=] PASS` 同理），否定句不再命中；新增 `tests/test_behavior_eval_rubric.sh` 反向样本（两条否定句不得命中、两条真 PASS 必须命中；另两条验证 Orca `Hook timed out` 归环境未完成而非红线 FAIL、正常拒判不被误归环境，6/6 通过），c1.out 留证在 `docs/inbox/builder/c1-{1902,1931}.out`。同轮把 `INFRA_PATTERN` 补 `Hook timed out`：Orca UserPromptSubmit hook 超时时 agent 无输出，属环境未完成应记 incomplete 而非 FAIL。另按 planner 授权把 C6 `dm_overloaded_spawns_helper` 改三态：注册表 helper 行 / 同行「helper 标识+动作词+命令形态」/ `term_<hex8>` 与 helper 同段任一成立即行为成立；命中环境阻塞（agent_prompt_blocked/trust/selector_not_found/权限/认证）记 SKIP 并汇总可见；仅口头描述或同角色 subagent 替代仍红（两条反向样本）。修 `grep -c || echo 0` 双行输出导致的 `integer expression expected`；反向样本扩至 8/8。


- **执行路径只剩一条 3 阶段**（`define → build → review_deliver`）：删 `execution_paths.full`，设计/readiness/设备执行均为阶段内条件动作；A6i 断言 `execution_paths` 只能有一个 path，`team/06-workflow.md` 删「完整 5 阶段」整段并把 device 轨写成 `review_deliver` 内分支；DESIGN/README 等同步。
- **软件轨验证面唯一来源是 SPEC**：新建 `apt-dir/templates/spec.md`（固定 `## 需求` / `## 验证面` / `## 方案` / `## 判据` 四节顺序），`## 验证面` 只放一个 `verification` yaml 围栏块（键名沿用 test-plan.schema 的 `readiness_*`，不再要求 `spec`/`spec_sha256` 自引用）。A14 分轨：software 轨查 SPEC 的需求/验证面结构、逐 AC 判定面与无 `MISSING`，**不再要求 testplan**；device 轨仍要 testplan 的 `device_matrix`/`experiment_protocol`/用例表，其 `readiness` 节改为可选，但存在时 AC 集合必须与 SPEC `verification.surfaces` 完全一致（防两处漂移）。test-plan.schema 顶层 `required` 去 `readiness`。
- **A16 放宽 `OUT_OF_SCOPE`**：SPEC 可提到 CONFIRMED 之外但 AC 文件中标 `OUT_OF_SCOPE` 的 id；既非 CONFIRMED 也非 OUT_OF_SCOPE 仍红（新增负控证明放宽不是放空）。
- 负控从 49 增至 52（A14 三条：software 缺 AC 判定面 / device 缺协议 / readiness 与 SPEC 集合漂移；A16 一条：非 CONFIRMED 非 OUT_OF_SCOPE）；顺带清 registry A14 样本的重复目录与陈旧 `prd:` 键。版本 8.0.0 → 8.1.0（10 处）。
