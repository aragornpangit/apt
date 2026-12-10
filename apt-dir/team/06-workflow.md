# 通用工作流

主链：**用户 ↔ DIR → DM → DE / reviewer → DM 交付**；测试线旁挂 **DIR → TL（testleader）→ TE**，DIR 拿到 TL 的测试报告后才签收 AC。按任务插入 AM、PDE；不为常规工作串完整团队。

## 默认路径（3 阶段）

Standard 只保留三个执行阶段。档位与 `--with` 选择属于安装，不占流程节点。

1. **定义**：DIR 确认目标、范围外与验收口径。小改动把 AC 写进 ticket；完整需求先落 `docs/pd/acceptance/` 的 AC 并交用户确认，SPEC 正文含 `## 需求` 节。
2. **实施**：DM 用 `to-tickets` 拆到 `docs/dev/tickets/`，整份 SPEC 多票时接着用 `implement-spec` 按 task graph / frontier 编排派活（每票仍由 DM 以显式 `--base` 建 worktree、按 bundle 集成，merge/push 只归 DM）；DE 以 `implement` 作单票闭环（内部按 `tdd` 红绿）并一票一 commit。首张 DE 开工后 AC 冻结。
3. **评审与交付**：DM 把同一 SPEC 的 1–5 票组成 `{seq}.tckBundle{NN}`，派一个未参与实现的 reviewer session 逐票判 `PASS/FAIL/INCONCLUSIVE`。全票 PASS 后，每个 bundle 只跑一次完整集成门、一次 merge/push，并写一份集成交付记录；ticket 从 `REVIEW` 统一转 `DONE`。

非 PASS 时，reviewer 停止并保留既有判词。返工按下面的回路走，四步都要留痕：

1. **DM 置态**：判 `FAIL` 的票由 DM 改成 `REOPEN`，并在票里写 `reopen_reason` 指回该条判词（`review_commit` 或 `evid` 路径）。判 `INCONCLUSIVE` 的票不置 `REOPEN`——那是环境/证据问题，不是实现缺陷，DM 先核 `candidate_commit`、环境/设备/依赖与证据完整性，补齐条件后直接派新的 reviewer session。
2. **DM 重新派 DE 修复**：`REOPEN` 的票由 DM 派 DE（原 DE 新 session 或新 DE），仍在原 worktree 与原功能分支上改，一票一 commit。
3. **DE 回 `REVIEW`**：DE 修完更新 `candidate_commit`，把票改回 `REVIEW`。DE 不判自己修得对不对，也不得把票直接推进到 `DONE`。
4. **DM 才派新 reviewer**：票回到 `REVIEW` 后 DM 派新的 reviewer session（仍未参与该捆实现者）重判；上一轮判词保留，不覆盖、不回写。

**reviewer 判词不得被 DM 改判；返工也不得由 DM 代 DE 提交**——DM 只有提交权，没有写权。改 bundle 票集即进入新的交付状态。

## 完整模式（5 阶段）

复杂度确实需要时，在三个阶段内展开为五个阶段；条件产物仍按需生成，不另立默认节点。

1. **定义**：分配需求 `{seq}`，确认目标、范围外、约束和验收口径；需要取证时 DIR 派 AM/AE。`acceptance_criteria` 经用户 `CONFIRMED` 后才进入 SPEC。
2. **设计**：DIR 起草 AC / SPEC 并取得用户对该版本的显式批准；PDE 用 `to-spec` 起草 SPEC，`apt-testleader`（TL）从已确认 AC 起草 readiness。DIR 一次批准 SPEC 与 readiness，A14/A16 按产物触发。
3. **实施**：DM 按纵向交付链拆票并派 DE。软件轨直接实施；device 轨在 READY testplan、资源锁和证据目录明确后，由 TL 派 TE（TL 由 DIR 派，DM 不参与）。TE 只执行计划并给 testplan `PASS/FAIL/INCONCLUSIVE`，不判 ticket/AC。
4. **评审与集成**：一个 `tckBundle` 对应一个 reviewer session，逐票判词；遇到非 PASS 按默认路径里的返工回路处理——`FAIL` 置 `REOPEN` 并重派 DE 修复、`INCONCLUSIVE` 补齐条件后直接重派 reviewer。低风险 SPEC 不追加终审；跨票架构、共享契约或高风险 SPEC 才追加一次未参与本 SPEC 的终审。
5. **闭环交付**：exact 合流树通过后一次 push，bundle 内票统一 `DONE`；DIR 按 reviewer 证据逐条闭环 `{seq}.ac{NN}`。直通 PASS 以集成交付记录为准；只有非 PASS、风险接受、范围变化、延期或需要审计轨迹时才落验收处置表。

## 交付颗粒

工作颗粒固定为 **SPEC、`{seq}.ac{NN}`、SPEC、ticket、`tckBundle`**。前四者分别承载产品目标、验收原子、技术契约和实现判词；`tckBundle` 只承载集成、测试、合流与 push，同 SPEC 下 1–5 票。

角色主责颗粒：DIR 管 `{seq}.ac{NN}` 与 `{seq}.ac{NN}`；DM 管 `{seq}.tck{NN}` 与 `{seq}.tckBundle{NN}`；DE 管单张 `{seq}.tck{NN}`；reviewer session 以 `tckBundle` 为范围、以 `{seq}.tck{NN}` 为判词颗粒。SPEC 由 PDE 起草、DIR 批准，不属于上述任一角色的主责颗粒。

evidence、review verdict、change-order 是控制产物，不是工作颗粒；acceptance_criteria YAML 是 AC 的版本化容器。评审开始后 bundle 组成冻结，变更即产生新的交付状态。

## 验收处置（条件化）

直通 PASS 直接用 bundle 交付记录闭环，不要求额外的处置表。出现非 PASS、`ACCEPTED-RISK`、范围变化、`DEFERRED`/`MUST-NOW` 或用户要求审计轨迹时，DM 才落 `docs/handoff/{seq}-disposition-{YYMMDD}T{HHMM}-V{N}.tsv`，DIR 逐条裁决，reviewer 只核对证据。

- 状态只允许 `PASS / FAIL / OUT-OF-SCOPE / ACCEPTED-RISK / DEFERRED / MUST-NOW`。
- 只有 `FAIL` / `MUST-NOW` 阻断签收；`DEFERRED` 必须带 `owner + due + risk`。
- `OUT-OF-SCOPE` 必须有用户裁定与理由，不得改写为 PASS；`ACCEPTED-RISK` 必须写风险句。
- `PASS` 必须有可复核 evidence；不得删除非阻断行，也不得用局部 PASS 冒充整条 AC。

需要时运行 `bash apt-dir/checks/32-a13-disposition.sh`。

## 产物最小字段

- SPEC：用户需求、调研引用、问题、场景、方案、用户故事、`{seq}.ac{NN}`、范围外、开放问题、用户批准版本与时间。
- SPEC：已批准 SPEC（含需求正文）/调研引用、Proposal 取舍、方案、可测判据、测试接缝、`smoke`、范围外、依赖。
- ticket：目标、输入、判据、判定面、文件边界、依赖、状态、验证、`gitlab_issue`；状态取值 `REVIEW` / `REOPEN` / `DONE` / `BLOCKED`（均由 `apt-dir/artifacts/ticket.schema.yaml` 的 `status_values` 强制）；`REVIEW` 记 `candidate_commit` / `review_commit` / `evidence_commit`，`REOPEN` 记失败候选 `candidate_commit` + `reopen_reason`（指回判词），`BLOCKED` 记 `reopen_reason`（阻塞源），`DONE` 补 `merge_commit` / `push_remote`；硬件另记设备与退出证据。
- 验证计划：`seq`、`track`、`status`、SPEC 与 sha256、逐 AC 判定面、纵向交付链、AC 冻结、WIP；device 轨再加设备矩阵与实验协议。
- 集成交付记录：`seq`、`spec_version`、`status: READY`、bundle 内 ticket 与各票 `merge_commit`、共享 `push_remote`。

字段可按项目模板调整；格式完整不能替代内容可验证。

## 循环

有未覆盖项时经 DIR 交 DM 开新 ticket；有新需求时回到定义阶段。发布后进入下一轮，循环复用同一交付与验收口径。
