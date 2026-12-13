# 07R(P0) 实施留档：取消集成交付记录与首张 DE 后 AC 冻结

施工代理 buildM，worktree `/home/pxy/skills/apt-dev/apt/.worktrees/apt-p0-rebase-261213`，基线 HEAD `d651322`。依据 planM `msg_5493c75ee0a4` 放行范围：严格两项，不动 05、不恢复 reviewer、不增员、不改 `docs/test/reviews/`、不改 standard roles（pde+reviewer 另票）、不碰未提交回执 `docs/inbox/planDpt/27-builder2planner-261213T1108.md`、不 commit。

## 改动理由逐项

### 一、取消 integration 交付件（保留 integration 分支与每 SPEC 一次全量门）

| 文件 | 改动 | 理由 |
|---|---|---|
| `apt-dir/apt_contract.yaml` | 删 `naming_contract.integration_record`；删 `workflow_contract.spec_delivery.delivery.record` 与 `record_id_format`；改 `:654`、`:753` 注释 | 交付件不再存在，契约不得再给它命名模板或「一次交付记录」判据；merge/push/rollback=SPEC、integration 分支、full_suite、cache、ticket_state_until_complete=REVIEW、done_requires 等其余判据原样保留。 |
| `apt-dir/checks/16-a6i-workflow.sh:400-405` | 原正向断言改为反向断言：两处交付键都不得存在，且不得出现旧命名模板串 | 旧字段回潮必须被机检抓红；同时保留同条对 merge/push/rollback 的正向断言。 |
| `apt-dir/checks/16-a6i-workflow.sh:443-447` | 三条文档断言改为：流程/命名文档不得出现「集成交付记录」或旧文件名模板；派发/流程文档仍须点名 `SPEC`、`integration`、`review_set` | 文档口径同步反向判据；正向的 integration 分支与 review_set 冻结不动。 |
| `apt-dir/checks/91-naming.sh:244,263,271-276,310-323` | 删 `integration_record` 旧名映射、`docs/handoff` 扫描与 integration 谱系断言；新增独立的旧 integration 文件名扫描，命中即 FAIL | A19 不再承认第五种交付产物；旧文件出现在 `docs/handoff` 任何位置（即使有同号 SPEC）也必须红，正常树无文件则绿。 |
| `apt-dir/checks/registry.yaml` | A19 负控样本从「integration seq 无祖先」换成「旧 integration 文件出现即红」，expect_token 同步 | 负控随反向断言换口径，确保门真能抓回潮。 |
| `tests/test_apt.py:556-567` | 原三个交付记录字段/命名模板正向断言改为键不存在断言 | 单测锁住契约反向口径，旧字段回潮红。 |
| `tests/test_apt.py:1726` | 文档串去掉集成交付记录 SHA | 旧交付件词面清理。 |
| `tests/test_apt.py:2475-2513` | A19 用例改为：无 integration 文件的正向树绿；放入任一旧 integration 文件即红；ticket 孤儿负控保留 | 覆盖「旧文件回潮红 + 新口径正向绿」两条，且保持 ticket 谱系检查未弱化。 |
| `apt-dir/team/01-org.md`、`04-naming.md`、`06-workflow.md`、`07-discipline.md`、`07b-dispatch.md` | 删「写一份集成交付记录 / 预分配路径 / 记录字段」措辞；保留 review_set 评审开始后冻结、integration 分支、一次全量门、一次 merge/push、直通 PASS 闭环 | 角色文档与新契约一致，不误删不同概念的 review_set 冻结。 |
| `apt-dir/SKILL.md`、`apt-dm/SKILL.md`、`QUICKSTART.md` | 删预分配/补写集成交付记录的输出与步骤；保留一次集成门/merge/push | 技能入口与快速上手不得再指向不存在的交付件。 |
| `apt-dir/team/03-comms.md`、`apt-dir/scripts/worktree.sh:89`、`apt-dir/harness/BACKLOG.md` | 去掉集成交付记录路径/引用词面，改为直接交接 commit/证据 | 交付件删除后的连带引用同步；不改脚本行为。 |
| 历史 `apt-dir/CHANGELOG.md` | 不回改 | 历史留档不是现行口径，A6i/测试不扫历史叙述。 |
| `apt-dir/team/04-naming.md:44`（二次修正） | 「无独立集成交付记录」改为「交付不另立记录件」 | A6i 反向断言按字面扫「集成交付记录」，文档正文命中导致首轮 check-apt FAIL；修正后 rc=0。 |

### 二、取消「首张 DE 开工后 AC 冻结」

| 文件 | 改动 | 理由 |
|---|---|---|
| `apt-dir/team/01-org.md:44`、`04-naming.md:21`、`06-workflow.md:10,50`、`07-discipline.md:47` | 删除首张 DE 后 AC/判定面 FROZEN 口径；保留 SPEC sha 与 testplan 判定面双向一致、A14 在首张 DE 派工前就绪的硬判据 | 只取消时间点冻结，不取消结构一致性检查；A14 判据保持。 |
| `apt-dir/checks/33-a14-verification-readiness.sh:7,13-14,178` | 注释改新口径；删 `freeze_required` 读取 | AC 冻结不再是 A14 的就绪字段；SHA 一致性校验不动。 |
| `apt-dir/artifacts/test-plan.schema.yaml:35,54-58` | 删「独立 AC 冻结件」措辞与 `freeze_required` 键 | schema 与门同步；其他 required 不动。 |
| `apt-dir/templates/test-plan.yaml:3,45-49`、`apt-dir/templates/spec.md:52-57` | 删 ARMED/FROZEN 与 `ac_freeze` 块 | 模板不再产出无意义字段。 |
| `apt-te/SKILL.md:13` | 步骤 2 改为核对计划 `READY`、SPEC sha 与计划基线一致；删 `AC FROZEN` | TE 仍按已批准 testplan 判据执行，但不再拿已取消的冻结态当阻断条件。 |
| `tests/test_verification_readiness.py:89,129` | fixture 删 `first_de_ticket` | 与 schema/模板同步；SHA 不一致负控（`:301-307`）保留。 |
| `apt-dir/apt_contract.yaml:784` | 保留「首张 DE 派工前通过 A14」，不改 | A14 时点仍有效，取消的只是「开工后 AC 冻结」；`review_set.freeze: after_review_start` 保留。 |

### 三、验证

- `bash apt-dir/scripts/check-apt.sh`：真 rc 记入回报。
- `bash apt-dir/checks/run-negative.sh`：真 rc 与 ALL_PASS/blind 记入回报。
- 未跑全量单测（按施工约束由 buildM 串行执行）；仅以单测源码改动保证口径一致。

## 验证结果（真 rc）

- `bash apt-dir/scripts/check-apt.sh`：rc=0（`ALL_PASS`）。
- `bash apt-dir/checks/run-negative.sh`：rc=0（`ok=64 fail=0 pending=0 blind=0`），A19 回潮样本在 `91-naming.sh` 命中「集成交付记录产物已取消，禁止存在旧文件」。
- 按施工约束未跑全量单测；`tests/test_apt.py` 与 `tests/test_verification_readiness.py` 已按新口径改断言，待 buildM 串行执行。
