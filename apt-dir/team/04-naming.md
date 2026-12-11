# 命名约定

项目已有命名规范优先；新增件按本格式，历史件迁移须保留追溯。命名事实的机器可读副本是契约 `naming_contract`，两处不一致以契约为准。

- 文件名用简短 slug，需求、规格、工单以稳定标识互引；消息序号不得重用；旧件用 `apt-dir/scripts/migrate-naming.sh`（默认 dry-run，`--apply` 执行）迁移。
- 时间戳统一 `{YYMMDD}T{HHMM}`（10 位，日期与时刻用 `T` 分隔，例 `251204T1649`）；`NN` 是产物身份，`V{N}` 是同一身份版本，作废号不回收。
- **需求先行**：不管需求来自用户提交还是问题发现，DIR 先分配需求 `{seq}`（稳定标识，SPEC 名使用 `{seq}.ac{NN}`）；确认 AC 后再定稿 SPEC，SPEC、工单、判据、调研、证据都挂同一个 `{seq}`。

## 产品文档（DIR / PDE）

| 产物 | 形式 | 目录 |
|---|---|---|
| SPEC | `{seq}.ac{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.md` | `docs/pd/spec/` |
| 验收标准（AC 前置） | `{seq}.acc-{slug}-{YYMMDD}T{HHMM}-V{N}.yaml` | `docs/pd/acceptance/` |
| SPEC | `{seq}.spc-{slug}-{YYMMDD}T{HHMM}-V{N}.md` | `docs/pd/spec/` |
| AC/SPEC 变更单 | `{seq}.chg{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.yaml` | `docs/dev/changes/` |
| 测试计划（一份 YAML 两节：`readiness` 判定面 + `plan` 用例表） | `{seq}.tp{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.yaml` | `docs/test/plan/` |
| 测试报告 | `{seq}.tr{NN}-{slug}-{YYMMDD}T{HHMM}.md` | `docs/test/report/` |

- SPEC 与 SPEC 共用同一 `{seq}`（一个需求对应一个 SPEC；需求太大就拆成多条 `{seq}.ac{NN}`，不拆 SPEC）；DIR 起草 SPEC 并记录用户批准的版本与时间，PDE 起草 SPEC、DIR 批准。
- 验收判据 `{seq}.ac{NN}`：先在 acceptance_criteria 中交用户逐条确认，再写入 SPEC；在同一 `{seq}` 自增不重用。SPEC 判据逐条回指。首张 DE 开工后 AC/判定面冻结，语义变化必须走 `{seq}.chgNN`。

## 调研（AM）

| 产物 | 形式 | 目录 |
|---|---|---|
| 调研报告（含 Proposal） | `{seq}.ana{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.md` | `docs/analysisDpt/` |

- 调研维度是**需求级**（2026-12-04 用户裁定）：AM 针对 `{seq}.ac{NN}` 调研，`{seq}` 取自该 SPEC，`.ana{NN}` 在同一 `{seq}` 内自增；AE 证据件作为报告输入，不另建工单级调研目录。

## 工单（DM）

| 产物 | 形式 | 目录 |
|---|---|---|
| 工单 | `{seq}.tck{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.md` | `docs/dev/tickets/` |

- `.tck{NN}` 只在同一 SPEC（同一 `{seq}`）内自增；`{seq}` 取自所属 SPEC（无独立 SPEC 的单票小改，沿用 DIR 指定的需求 `{seq}`）。
- 历史工单/工单期调研命名（`{seq}.{NN}-ticket-…`、`spc{seq}.tck{NN}.ana{NN}-…`）仅作追溯，不再新建。

## 交付颗粒（DM）

稳定名称是 **`tckBundle`**，正式 ID 为 `{seq}.tckBundle{NN}`（如 `016.tckBundle01`）。它不是一个文件，也不占用新的 `NN` 或保留字；只含同一 SPEC 下的 1–5 张 ticket。评审开始后组成冻结；改变组成即视为新的交付状态。它是集成、全量测试、合流与 push 的交付单元，不是业务验收单元，不能新增或改写 `{seq}.ac{NN}`。

- 每张 ticket 仍有独立的 `{seq}.tck{NN}`、`candidate_commit`、`review_commit`、`merge_commit`；同一 `tckBundle` 共享一次 `push_remote` 目标和一份集成交付记录。
- 一个 `tckBundle` 只派一个 reviewer session，session 内逐票独立 PASS/FAIL/INCONCLUSIVE。遇到非 PASS 停止该 session，DM 核环境/条件并保留原判词后派新 session；任一票仍非 PASS 时整捆不得完成。
- 证据、review verdict、change-order 是控制产物，不是工作颗粒；acceptance_criteria YAML 是 AC 容器。

## 证据与续接

- 证据：`{seq}.ev{NN}-{slug}-{YYMMDD}T{HHMM}`（目录或文件）。
- Full 或 Standard `device` add-on（已有 READY plan 时也可只加 `te`）下，TE 只写 TL 分配的 `docs/dev/evidence/` 子目录，并对 testplan 给 PASS/FAIL/INCONCLUSIVE；原始证据必须随 ticket 的 `evidence_commit` 入库。
- `tckBundle` 集成交付记录：`docs/handoff/{seq}-integration-{YYMMDD}T{HHMM}-V{N}.md`，DIR 派 DM 时预分配同一绝对路径，文件由 DM 在交付后创建；DM 单写、reviewer 只读，每个交付单元一份。

- 继承关系：SPEC 与 SPEC 共用 `{seq}`；ticket 的 `{seq}` 取自所属 SPEC；ana 继承父 ticket 的 `{seq}.tck{NN}`；integration 的 `{seq}` 由 DIR 派 DM 时指定同一需求号。本继承关系由 A19 门真扫产物文件名校验（断链即 FAIL）。

## 保留字

- 仅 `ev` / `ac` / `acc` / `tck` / `ana` / `spc` / `chg` / `tp` / `tr`；带字母的段永不作票号。`NN` 从 01 起、同空间自增、作废不回收。
- 历史沿革：`tp` / `tc` / `tr` 曾随测试线 2026-11-26 移出而退役。2026-12-07 `apt-tl` 升为常驻 pane 并接回测试线编排后，`tp` / `tr` 重新启用；`tc`（独立用例文件）同日再退役——用例表并入计划正文，计划是用例的唯一索引，不再一用例一文件。同日 `vrg` 也退役：readiness 并入 testplan 的第 1 节，不再有独立的验证就绪矩阵文件（`docs/dev/verification/` 一并退役），testplan 因此带 `-V{N}` 升版段——补用例时 V1→V2。角色名 2026-12-10 由旧长名改为短名 `apt-tl`，旧名进契约 `naming.legacy_role_names`，安装器据此清理旧目录（不留别名、不留软链）。

## 序号空间（两套，别混）

| 空间 | 形式 | 谁分配 | 范围 |
|---|---|---|---|
| 需求序号 | `{seq}.ac{NN}`、`{seq}.acc`、`{seq}.spc`、`{seq}.tp{NN}`、`{seq}.chg{NN}`、`{seq}.tck{NN}`、`{seq}.ac{NN}`、`{seq}.ana{NN}`、`{seq}.ev{NN}` | 人工按本文件 | 全项目自增，跨目录同号即同一需求 |
| 公告板序号 | `#000123` | `board-append.sh` | 全项目连续 |

- 两者不得互相顶替：`#000123` 永远不是票号，`089.tck02` 永远不是板序号；板序号空洞或重号即缺陷，`board-verify.sh` 必须报 `SEQ-GAP` / `SEQ-DUP`。收件箱见 [`../ops/comms.md`](../ops/comms.md)，机检见 [`09-check.md`](09-check.md)。
