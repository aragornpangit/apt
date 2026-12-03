# 命名约定

项目已有命名规范优先；新增件按本格式，历史件迁移须保留追溯。命名事实的机器可读副本是契约 `naming_contract`，两处不一致以契约为准。

- 文件名用简短 slug，需求、规格、工单以稳定标识互引；消息序号不得重用；旧件用 `apt-dir/scripts/migrate-naming.sh`（默认 dry-run，`--apply` 执行）迁移。
- 时间戳统一 `YYMMDDHHMM`（12 位无分隔）；`NN` 是产物身份，`V{N}` 是同一身份版本，作废号不回收。

## 产品文档（DIR / PDE）

| 产物 | 形式 | 目录 |
|---|---|---|
| PRD | `prd{seq}-{slug}-{YYMMDDHHMM}-V{N}.md` | `docs/pd/prd/` |
| SPEC | `spc{seq}-{slug}-{YYMMDDHHMM}-V{N}.md` | `docs/pd/spec/` |

- PRD 与 SPEC 共用同一 `{seq}`；DIR 拟制 PRD 并记录用户批准的版本与时间，PDE 起草 SPEC、DIR 批准。
- 验收项 `{seq}.ac{NN}` 在同一 `{seq}` 自增不重用；`.ac` 是 PRD 验收空间，SPEC 判据逐条回指。

## 工单与工单期调研（DM）

| 产物 | 形式 | 目录 |
|---|---|---|
| 工单 | `spc{seq}.tck{NN}-{slug}-{YYMMDDHHMM}-V{N}.md` | `docs/dev/tickets/` |
| 工单期调研分析 | `spc{seq}.tck{NN}.ana{NN}-{YYMMDDHHMM}-V{N}.md` | `docs/dev/analyst/` |

- `.tck{NN}` / `.ana{NN}` 只在同一 SPEC 内自增；`{seq}` 取自所属 SPEC。
- 无独立 SPEC 的单票小改，沿用 DIR 指定的需求 `{seq}` 作为 `spc{seq}` 前缀。
- 历史工单命名（`{seq}.{NN}-ticket-…`）仅作追溯，不再新建。

## 证据与交接

- 证据：`{seq}.ev{NN}-{slug}-{YYMMDDHHMM}`（目录或文件）。
- 集成交接：`docs/handoff/{seq}-integration-{YYMMDDHHMM}-V{N}.md`，DIR 派 DM 时指定同一绝对路径；DM 单写、reviewer 只读。

- 继承关系：PRD 与 SPEC 共用 `{seq}`；ticket 的 `{seq}` 取自所属 SPEC；ana 继承父 ticket 的 `{seq}.tck{NN}`；integration 的 `{seq}` 由 DIR 派 DM 时指定同一需求号。本继承关系由 A13 门真扫产物文件名校验（断链即 FAIL）。

## 保留字

- 仅 `ev` / `ac` / `tck` / `ana`；带字母编号永不作票号。`NN` 从 01 起、同空间自增、作废不回收。
- 历史保留字 `tp` / `tc` / `tr` 随测试线 2026-11-26 移出而退役，见 `attic/2026-11-26-tm-te-attic/`。

## 序号空间（两套，别混）

| 空间 | 形式 | 谁分配 | 范围 |
|---|---|---|---|
| 需求/工单/验收序号 | `{seq}`、`spc{seq}.tck{NN}`、`{seq}.ac{NN}` | 人工按本文件 | 同一 SPEC 内自增 |
| 公告板序号 | `#000123` | `board-append.sh` | 全项目连续 |

- 两者不得互相顶替：`#000123` 永远不是票号，`spc089.tck02` 永远不是板序号；板序号空洞或重号即缺陷，`board-verify.sh` 必须报 `SEQ-GAP` / `SEQ-DUP`。收件箱见 [`../ops/comms.md`](../ops/comms.md)，机检见 [`09-check.md`](09-check.md)。
