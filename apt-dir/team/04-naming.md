# 命名约定

项目已有命名规范优先；新增件按本格式，历史件迁移须保留追溯。命名事实的机器可读副本是契约 `naming_contract`，两处不一致以契约为准。

- 文件名用简短 slug，需求、规格、工单以稳定标识互引；消息序号不得重用；旧件用 `apt-dir/scripts/migrate-naming.sh`（默认 dry-run，`--apply` 执行）迁移。
- 时间戳统一 `{YYMMDD}T{HHMM}`（10 位，日期与时刻用 `T` 分隔，例 `251204T1649`）；`NN` 是产物身份，`V{N}` 是同一身份版本，作废号不回收。
- **需求先行**：不管需求来自用户提交还是问题发现，DIR 先给 `prd{seq}`（唯一标识）；SPEC、工单、判据、调研、证据都挂同一个 `{seq}`。

## 产品文档（DIR / PDE）

| 产物 | 形式 | 目录 |
|---|---|---|
| PRD | `prd{seq}-{slug}-{YYMMDD}T{HHMM}-V{N}.md` | `docs/pd/prd/` |
| SPEC | `{seq}.spc-{slug}-{YYMMDD}T{HHMM}-V{N}.md` | `docs/pd/spec/` |

- PRD 与 SPEC 共用同一 `{seq}`（一个需求对应一个 SPEC；需求太大就拆成多条 `prd{seq}`，不拆 SPEC）；DIR 拟制 PRD 并记录用户批准的版本与时间，PDE 起草 SPEC、DIR 批准。
- 验收判据 `{seq}.ac{NN}`：写在 PRD 内，在同一 `{seq}` 自增不重用；`.ac` 是 PRD 验收空间，SPEC 判据逐条回指。

## 调研（AM）

| 产物 | 形式 | 目录 |
|---|---|---|
| 调研报告（含 Proposal） | `{seq}.ana{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.md` | `docs/analyst/` |

- 调研维度是**需求级**（2026-12-04 用户裁定）：AM 针对 `prd{seq}` 调研，`{seq}` 取自该 PRD，`.ana{NN}` 在同一 `{seq}` 内自增；AE 证据件作为报告输入，不另建工单级调研目录。

## 工单（DM）

| 产物 | 形式 | 目录 |
|---|---|---|
| 工单 | `{seq}.tck{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.md` | `docs/dev/tickets/` |

- `.tck{NN}` 只在同一 SPEC（同一 `{seq}`）内自增；`{seq}` 取自所属 SPEC（无独立 SPEC 的单票小改，沿用 DIR 指定的需求 `{seq}`）。
- 历史工单/工单期调研命名（`{seq}.{NN}-ticket-…`、`spc{seq}.tck{NN}.ana{NN}-…`）仅作追溯，不再新建。

## 证据与交接

- 证据：`{seq}.ev{NN}-{slug}-{YYMMDD}T{HHMM}`（目录或文件）。
- 集成交接：`docs/handoff/{seq}-integration-{YYMMDD}T{HHMM}-V{N}.md`，DIR 派 DM 时指定同一绝对路径；DM 单写、reviewer 只读。

## 保留字

- 仅 `ev` / `ac` / `tck` / `ana` / `spc`；带字母的段永不作票号。`NN` 从 01 起、同空间自增、作废不回收。
- 历史保留字 `tp` / `tc` / `tr` 随测试线 2026-11-26 移出而退役，见 `attic/2026-11-26-tm-te-attic/`。

## 序号空间（两套，别混）

| 空间 | 形式 | 谁分配 | 范围 |
|---|---|---|---|
| 需求序号 | `prd{seq}`、`{seq}.spc`、`{seq}.tck{NN}`、`{seq}.ac{NN}`、`{seq}.ana{NN}`、`{seq}.ev{NN}` | 人工按本文件 | 全项目自增，跨目录同号即同一需求 |
| 公告板序号 | `#000123` | `board-append.sh` | 全项目连续 |

- 两者不得互相顶替：`#000123` 永远不是票号，`089.tck02` 永远不是板序号；板序号空洞或重号即缺陷，`board-verify.sh` 必须报 `SEQ-GAP` / `SEQ-DUP`。收件箱见 [`../ops/comms.md`](../ops/comms.md)，机检见 [`09-check.md`](09-check.md)。
