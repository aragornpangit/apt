# 通用工作流

主链：**用户 ↔ DIR → DM → DE（code-review 作者自检）/ apt-spec-reviewer（独立评审判词）→ DM 交付**；测试线旁挂 **DIR → TM（tm）→ TE**（Lean 默认无 TE，由 TM 直接执行采集；无 AE 由 AM 亲自取证；无 PDE 由 DIR 落 SPEC），device 轨 DIR 拿到 TM 的测试报告后才签收 AC；**纯软件轨 DIR 直接签收 AC，不需要 TM 报告**（证据 = `apt-spec-reviewer` 逐票判词齐全 + 合流后门通过；`software_track_ac_signoff.requires_tm_report: false`）。按任务插入 AM、PDE；不为常规工作串完整团队。

## 默认路径（3 阶段）

Lean 与 Standard 共用三个执行阶段。档位与 `--with` 选择属于安装，不占流程节点。

1. **定义**：DIR 确认目标、范围外与验收口径。小改动把 AC 写进 ticket；完整需求先落 `docs/pd/acceptance/` 的 AC 并交用户确认，SPEC 正文含 `## 需求` 节。装 `apt-pde` 时 SPEC 由 PDE 用 `to-spec` 落盘；**Lean/Standard 默认档（无 PDE）由 DIR 直接用 `to-spec` 落盘**（`standard_spec_owner: apt-dir`），落盘即完成、不再审批。
2. **实施**：DM 用 `to-tickets` 拆到 `docs/dev/tickets/`，整份 SPEC 多票时接着用 `implement-spec` 按 task graph / frontier 编排派活（每票仍由 DM 以显式 `--base` 建 worktree、按 SPEC 集成，merge/push 只归 DM）；DE 以 `implement` 作单票闭环（内部按 `tdd` 红绿，末段 `code-review` 仅作作者自检并留 rc/证据）并一票一 commit；作者自检不写权威判词。
3. **评审与交付**：DM 以同一 SPEC 下的全部 ticket 为评审集合（`review_set`），派一个未参与该 SPEC 任一票实现的 `apt-spec-reviewer`（初判 fresh context；返工重判优先复用原 session）逐票判 `PASS/FAIL/INCONCLUSIVE` 并把权威判词写入 `docs/dev/reviews/`；DE 的 `code-review` 只是作者自检。DM 可在部分票完成时做 **per-SPEC 早期集成冒烟**（跑 SPEC `smoke:`，`integration.early_smoke`；不替代 ③ 合流后门）。全票 PASS 后按四段次序收尾：**①（条件）SPEC 级终审** → **② merge** → **③ 合流后重跑门** → **④ push**（细节见下）。
   - **① SPEC 级终审（条件步骤）**：契约 `spec_delivery.final_review` 默认 `none`，只有命中触发条件（`cross_ticket_architecture` 跨票架构 / `shared_contract` 共享契约 / `high_risk` 高风险）才执行——全票 `PASS` 后、merge 前派一次新的 `apt-spec-reviewer` session（fresh context，未参与本 SPEC 任一票），输入换成 `main...<集成分支>` 全量 diff 加 SPEC，只查三件：架构与 SPEC 一致、跨票重复实现、`{seq}.ac{NN}` 判据覆盖。终审不改代码，发现问题退回责任票。**不设机检**（全量 diff 无法可靠机判）。未命中触发条件时跳过本步，直接进 ②。
   - **② merge**：DM 在该 SPEC 的 integration 分支（集成分支）上做一次 merge（不按单票 merge）。
   - **③ 合流后重跑门**：merge 之后、push 之前，**必须在集成分支上重跑** `bash apt-dir/bin/apt verify --full <项目根>`（全部门；维护仓另含单测 + 负控，消费仓另跑 `.apt/project-verify.sh`，默认 strict 语义：应执行却 SKIP 是证据缺口）；SPEC 写了 `smoke:` 的一并执行该命令并核对期望退出码。任一段 FAIL 就不得 push（`revert` 是四权之一，不自动执行，由 DM 按授权处置）。
   - **④ push**：只推 GitLab 远程，一次 push；ticket 从 `REVIEW` 统一转 `DONE`。

   为什么 ③ 不能省：全票 PASS 只证明各自票内的真值，跨票合并后的树是**新对象**——它可以编译失败、可以重复定义、可以让两条各自绿的判据互相抵消。只跑一次「合流前」的门等于用合流前的证据给合流后的树签收。

非 PASS 时保留既有判词，不覆盖旧判词。返工按下面的回路走，三步都要留痕（**票面置态下放给 DE**，DM 不再读判词正文代写）。**返工熔断**：同一票 `FAIL`/`INCONCLUSIVE` 累计满 2 轮（`rework_breaker.max_rounds: 2`）即熔断——票置 `BLOCKED`，DM 升级 DIR 裁决（改判据/拆票/降范围/接受风险），不得无界往返：

1. **DM 派 DE 修复**：判 `FAIL` 的票由 DM 派 DE（原 DE 新 session 或新 DE），仍在原 worktree 与原功能分支上改，一票一 commit；派单附判词路径。
2. **DE 置态并修复**：DE 收到修复派单后把票置 `REOPEN` 并写 `reopen_reason` 指回该条判词（`review_commit` 或 `evid` 路径）；修完更新 `candidate_commit`，把票改回 `REVIEW`。DE 不判自己修得对不对，也不得把票直接推进到 `DONE`。
3. **DM 复用原 apt-spec-reviewer 重判**：票回到 `REVIEW` 后 DM 优先复用原 `apt-spec-reviewer` session 重判（`same-session`，`reused_from` 指回上一版判词，判词按版本另存）；原 session 已回收或上下文不可续时才派新 session（fresh context，仍未参与该 SPEC 任一票实现）。上一轮判词保留，不覆盖、不回写。

判 `INCONCLUSIVE` 的票不置 `REOPEN`——那是环境/证据问题，不是实现缺陷（但计入熔断轮次）：DM 先核 `candidate_commit`、环境/设备/依赖与证据完整性，补齐条件后**优先让原 `apt-spec-reviewer` session 续跑重判**；原 session 已回收或上下文不可续时，才派新 `apt-spec-reviewer` session（fresh context）。

**`apt-spec-reviewer` 判词不得被 DM 改判；返工也不得由 DM 代 DE 提交**——DM 只有提交权，没有写权。改 SPEC 的评审集合即进入新的交付状态。

## device 轨（review_deliver 内的条件分支，不是阶段）

需要设备/性能/注入实验时，在 `review_deliver` 阶段内按 READY testplan、资源锁与证据目录执行：TM（由 DIR 派）按资源占用给 TE 设备窗口并派 TE（lean 档无 TE 时由 TM 直接执行并落 `docs/dev/evidence`），TE 只执行计划并给 testplan `PASS/FAIL/INCONCLUSIVE`，不判 ticket/AC。软件轨不需要 testplan，验证面唯一来源是 SPEC 的 `## 验证面` yaml 块（A14 分轨校验）。

取证回路按契约 `evidence_loop` 与 [`07-discipline.md`](07-discipline.md)「取证回路」执行，次序固定：**首轮取证前冻结判据与口径**（testplan `evidence_loop.criteria_freeze`）→ DIR 一次**授权窗口**覆盖 3 轮连拍（窗口内不逐轮裁决）→ 每轮开跑前跑 preflight → 判词只引用钉版量具（`sha256` + golden fixture 自证）→ 同一判定面同一理由累计 3 轮即**取证熔断**，停止重跑并升级 DIR 四选一（改判据 / 改方案 / 接受风险 / 挂账）。冻结后改判据必须升 SPEC 版本并作废此前读数；只改量具脚本、不改判据与产品码走快速通道。device 轨 testplan 缺 `evidence_loop` 声明由 A23 判红。

## 交付颗粒

工作颗粒固定为 **`{seq}.ac{NN}`、SPEC、ticket**。三者分别承载验收原子、产品目标与技术契约、实现判词；集成、测试、合流、push 与回滚的粒度是 SPEC（同一 SPEC 下的全部 ticket）。

角色主责颗粒：DIR 管 `{seq}.ac{NN}` 的最终闭环并签收用户批准的需求正文；DM 管 `{seq}.tck{NN}`，交付粒度为 SPEC；DE 管单张 `{seq}.tck{NN}`；`apt-spec-reviewer` 以同一 SPEC 的票集合为范围、以 `{seq}.tck{NN}` 为判词颗粒。SPEC 按档落盘（挂 PDE 归 `apt-pde`，Lean/Standard 默认 DIR 用 `to-spec`），不属于上述任一角色的主责颗粒。

evidence、review verdict 是控制产物，不是工作颗粒；acceptance_criteria YAML 是 AC 的版本化容器。评审开始后 `review_set` 冻结，变更即产生新的交付状态。权威 review verdict 由 `apt-spec-reviewer` 单写；作者 DE 的 `code-review` 自检不占 `docs/dev/reviews/`。

## 验收处置（条件化）

直通 PASS 以工单 commit 与 push 闭环，不要求额外的处置表。出现非 PASS、`ACCEPTED-RISK`、范围变化、`DEFERRED`/`MUST-NOW` 或用户要求审计轨迹时，DM 才落 `docs/handoff/{seq}-disposition-{YYMMDD}T{HHMM}-V{N}.tsv`，DIR 逐条裁决，DE 只核对证据。

- 状态只允许 `PASS / FAIL / OUT-OF-SCOPE / ACCEPTED-RISK / DEFERRED / MUST-NOW`。
- 只有 `FAIL` / `MUST-NOW` 阻断签收；`DEFERRED` 必须带 `owner + due + risk`。
- `OUT-OF-SCOPE` 必须有用户裁定与理由，不得改写为 PASS；`ACCEPTED-RISK` 必须写风险句。
- `PASS` 必须有可复核 evidence；不得删除非阻断行，也不得用局部 PASS 冒充整条 AC。

需要时运行 `bash apt-dir/checks/32-a13-disposition.sh`。

## 产物最小字段

- SPEC：已批准 SPEC（含需求正文）/调研引用、Proposal 取舍、方案、可测判据、测试接缝、`smoke`（**选填**：一条可执行集成命令 + 期望退出码，DM 可在部分票完成时做早期集成冒烟，并在 ③ 合流后、push 前执行；不写则记 `smoke: none` 并在 SPEC 里说明理由，由 DM 在 ③ 合流后重跑门时**显式接受**并写进交付回报（终审触发时由终审 session 接受）——「没写」不等于「不需要」）、范围外、依赖。
- ticket：目标、输入、判据、判定面、文件边界、依赖、状态、验证、`gitlab_issue`；状态取值 `REVIEW` / `REOPEN` / `DONE` / `BLOCKED`（均由 `apt-dir/artifacts/ticket.schema.yaml` 的 `status_values` 强制）；`REVIEW` 记 `candidate_commit` / `review_commit` / `evidence_commit`，`REOPEN` 记失败候选 `candidate_commit` + `reopen_reason`（指回判词），`BLOCKED` 记 `reopen_reason`（阻塞源），`DONE` 补 `merge_commit` / `push_remote`；硬件另记设备与退出证据。
- 验证计划：`seq`、`track`、`status`、SPEC 与 sha256、逐 AC 判定面、纵向交付链、WIP；device 轨再加设备矩阵。采集策略按 `apt-dir/policy.md` 因场景选择，不是必填协议。

字段可按项目模板调整；格式完整不能替代内容可验证。

## 循环

有未覆盖项时经 DIR 交 DM 开新 ticket；有新需求时回到定义阶段。发布后进入下一轮，循环复用同一交付与验收口径。
