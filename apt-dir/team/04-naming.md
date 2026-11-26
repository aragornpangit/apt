# 命名约定

项目已有命名规范优先；新增件按本格式，历史件迁移须保留追溯。

- 文件名用简短 slug，需求、规格、工单、测试以稳定标识互引；消息序号不得重用。
- 时间戳统一 `YYMMDD-HHMM`；`NN` 是产物身份，`V{N}` 是同一身份版本，作废号不回收。

## SPEC、工单与证据

- SPEC：`{seq}-spec-{slug}-{YYMMDD-HHMM}-V{N}.md`。
- 有父 SPEC 的票：`{seq}.{NN}-ticket-{slug}-{YYMMDD-HHMM}-V{N}.md`；例 `089.02` 是 SPEC-089 第 2 票，`.NN` 只在同一 SPEC 内自增。
- 无父 SPEC 的票：`{seq}-ticket-{slug}-{YYMMDD-HHMM}-V{N}.md`，使用独立全局工单序列。
- 证据：`{seq}.ev{NN}-{slug}-{YYMMDD-HHMM}`（目录或文件）。

## PRD 与验收项

- PRD：`{seq}-prd-{slug}-{YYMMDD-HHMM}-V{N}.md` → `docs/pd/prd/`；DIR 拟制，文件内记录用户批准的版本与时间。
- 每条验收项编号 `{seq}.ac{NN}`，同一 `{seq}` 自增且不重用。
- `.ac` 是 PRD 验收空间，不是 E2E 计划标记；SPEC 判据逐条回指承接的 `{seq}.ac{NN}`。

## 测试线（`.tp` / `.tc` / `.tr`）

- 保留字集合仅 `ev` / `tp` / `tc` / `tr` / `ac`；带字母编号永不作票号。
- 只有两类计划：
  - `cross-tickets`：默认，来源同号 SPEC，计划与报告使用该 SPEC 的 `{seq}`。
  - `cross-spec`：来源 PRD，文件名使用 PRD 的 `{seq}`，正文至少引用两个不同且现存的 SPEC。
- `tp` / `tc` / `tr` 是三个独立计数空间；报告一次执行一个新 `trNN`，只有更正已发布报告才升 V。
- 文件名：
  - 计划 `{seq}.tp{NN}-{tier}-{slug}-{YYMMDD-HHMM}-V{N}.md` → `docs/test/plan/`
  - 用例 `{seq}.tc{NN}-{slug}-{YYMMDD-HHMM}-V{N}.md` → `docs/test/case/`（可选）
  - 报告 `{seq}.tr{NN}-{tier}-{slug}-{YYMMDD-HHMM}-V{N}.md` → `docs/test/report/`
- 计划内用例表是权威索引，须含 `{seq}.tc{NN}`、接缝 ID、前置、步骤、预期、证据形式与上游判据；无接缝不得入场。
- 报告不得引用计划外用例，必须写实跑集成 SHA。
- `tests/e2e/` 仅沿用为通用自动化用例代码目录，文件名须含 `{seq}.tc{NN}`；它不是测试计划 tier。
- 日志、截图、trace 放主树 `artifacts/test/{seq}.tr{NN}-{YYMMDD-HHMM}/`，报告只留命令、退出码、路径与大小。

## 集成交接文件

- 路径：`docs/handoff/{seq}-integration-{YYMMDD-HHMM}-V{N}.md`，由 DIR 在派 DM（或用户点名 TM）时指定同一绝对路径。
- frontmatter：`seq`、`spec_version`、`status: READY`、完整 `merge_commit`。
- DM 先写同目录临时文件，再原子 `mv` 到最终路径；TM 被点名时只读。本文件是**跨线验收结论件（产物）**，不是通信渠道；
  同一目录下的普通 handoff 是**角色自己的续接件**（同角色跨会话），两者的用途别混（见 [`03-comms.md`](03-comms.md) / [`05-dirs.md`](05-dirs.md)）。

可选通用形式为 `<id>-<type>-<slug>-<YYMMDD-HHMM>-V<N>.md`；项目可覆盖位数与版本形式。收件箱命名见 [`../ops/comms.md`](../ops/comms.md)，机检见 [`09-check.md`](09-check.md)。

## 序号空间（两套，别混）

| 空间 | 形式 | 谁分配 | 范围 | 用途 |
|---|---|---|---|---|
| **工单/验收序号** | `{seq}`、`{seq}.{NN}`、`{seq}.ac{NN}` | 人工按本文件规则 | 同一 SPEC 内自增 | 产物身份与验收项编号 |
| **公告板序号** | `#000123` | `board-append.sh`（flock 内自增） | **全项目**，跨角色跨票连续 | 交接引用与压缩后补读 |

- 两者**不得互相顶替**：`#000123` 永远不是票号，`089.02` 永远不是板序号。
- 板序号出现空洞或重号即为缺陷，`board-verify.sh` 必须报 `SEQ-GAP` / `SEQ-DUP`。
