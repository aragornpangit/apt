# 命名约定

项目已有命名规范优先；没有时再采用本约定。

- 文件名应能识别产物类型、主题和版本，使用简短 slug，避免无意义编号堆砌。
- 需求、规格、工单和测试使用稳定标识互相引用；重命名时保留可追溯关系。
- 小修可原地更新；实质修订按项目版本策略处理，并标明替代关系。
- 新增件按本格式；历史件不因规则变化反复改名，需要迁移时一次性完成并保留追溯。
- 运行时消息与正式产物分开命名，消息序号不得重用。

## SPEC、工单与证据的编号（`{spec-seq}`、`{ticket-seq}`、`{evidence-seq}`）

- SPEC 用纯号 `{spec-seq}`（一条需求的「链」号）。有父 SPEC 的工单序号是两级复合值 **`{spec-seq}.{NN}`**：`.` 是层级分隔符（非小数点、非版本号），前半是所属 SPEC 号，后半是该 SPEC 下的第 NN 张工单。例 `089.02` ＝ SPEC-089 的第 2 张票。
- SPEC：`{seq}-spec-{slug}-{YYMMDD-HHMM}-V{N}.md`。
- 有父 SPEC 的票：`{seq}.{NN}-ticket-{slug}-{YYMMDD-HHMM}-V{N}.md`，票面「票号」写 `{seq}.{NN}`；`.` 只在编号段出现一次（扩展名 `.md` 除外），slug／时间戳仍用 `-`。
- 无父 SPEC 的票（门治理、取证、勘误、审计修复等）：`{seq}-ticket-{slug}-{YYMMDD-HHMM}-V{N}.md`，票号写 `{seq}`，不带 `.NN`；`{seq}` 是独立的全局工单序列，不与 SPEC 号共享计数。
- 历史件迁移（一次性，不适用于新项目）：`-NN` 子票已统一改为 `{seq}.{NN}-ticket-{slug}-{YYMMDD-HHMM}-V{N}.md`，与普通子票同空间；原 NN 已被占用时顺延到该 SPEC 的下一个空号，票面 H1 保留「原编号 `{seq}-{NN}`」以便追溯。
- `NN` 从 `01` 起、**只在同一 spec-seq 内自增**，不同 SPEC 各自从 01 计数；作废票的 NN 不回收、不重用。某 SPEC 的历史首票若无 NN，视作 `.01`，其后新票从 `.02` 起。
- 时间戳统一 `YYMMDD-HHMM`；历史件只有日期、没有 HHMM 的，迁移时用该文件 git 首次提交时间补齐。
- 证据单元用 `{seq}.ev{NN}-{slug}-{YYMMDD-HHMM}`（目录或文件）：`ev` 是证据空间，与工单 `.NN` 区分；`NN` 从 `01` 起、同一 SPEC 内自增。

## PRD 与验收项的编号（`{seq}.ac{NN}`）

- PRD 文件名：`{seq}-prd-{slug}-{YYMMDD-HHMM}-V{N}.md` → `docs/pd/prd/`。
- PRD 内每条验收项编号 `{seq}.ac{NN}`：`NN` 从 `01` 起、同一 `{seq}` 内自增，作废不回收、不重排；删除验收项时保留号并在 PRD 变更记录注明，避免下游引用悬空。
- `.ac` 是**验收空间**：E2E 用例与 E2E 测试报告的追溯矩阵只回指 `{seq}.ac{NN}`，不回指章节标题或自然语言描述（改标题不能断链）。
- SPEC 是 `.ac` 的下游：SPEC 的验收判据逐条写明承接了哪些 `{seq}.ac{NN}`，下游不再自造验收口径。

## 测试线的编号（`.tp{NN}` / `.tc{NN}` / `.tr{NN}`）

- **`.` 后的编号段只允许两类**：纯数字 `{seq}.{NN}` 只表示子票（既有语义，不变）；带字母的小写保留字 `{seq}.ev{NN}`（证据）、`{seq}.tp{NN}`（测试计划）、`{seq}.tc{NN}`（测试用例）、`{seq}.tr{NN}`（测试报告）一律按保留字解析，**永不当票号**。保留字集合只此五个（`ev` / `tp` / `tc` / `tr` / `ac`），新增必须同时改本节与机检正则。
- 测试件不另起号段，只**借用所属链号**：基于 SPEC 的与基于 PRD 的都用该 PRD/SPEC 共用的 `{seq}`（两者同号）。若某项目让一份 PRD 派生多个不同号 SPEC，则跨 ticket / 跨 SPEC 计划用各自 SPEC 号、E2E 计划用 PRD 号，号不重复。
- `tp` / `tc` / `tr` 是**三个独立计数空间**：同一 `{seq}` 下各从 `01` 起自增，互不占号；作废不回收、不重用。
- **`NN` 是产物身份，`V{N}` 是同一身份的第 N 版**：SPEC 升版导致计划重出 ⇒ `089.tp01-…-V2.md`，`NN` **不变**；只有确实另起一份不同范围的计划才增 `NN`。
- **测试报告按执行计身份**：一次执行（run）是一个独立证据事件，新号 `{seq}.tr{NN}`；只有对已发布报告的更正才升 `V`，不覆写原报告。
- **默认单 SPEC 跨 ticket**：计划与报告关联到 SPEC 的 `{seq}`，`cross-ticket` 是默认 tier；`e2e`（PRD 验收项）与 `cross-spec`（跨 SPEC）按需启用。`{NN}` 仍是产物身份。
- **层级写进 tier 段，不写进编号**：计划与报告的文件名带 `{tier}`，取值 `e2e` / `cross-ticket` / `cross-spec`；`e2e` 派生自 PRD 验收项 `{seq}.ac{NN}`，`cross-ticket` 是同一 SPEC 内跨 ticket，`cross-spec` 是跨 SPEC。同一 `{seq}` 允许并存多份计划（如 `tp01-e2e`、`tp02-cross-ticket`）。
- 文件名与目录：
  - 计划 `{seq}.tp{NN}-{tier}-{slug}-{YYMMDD-HHMM}-V{N}.md` → `docs/test/plan/`
  - 用例 `{seq}.tc{NN}-{slug}-{YYMMDD-HHMM}-V{N}.md` → `docs/test/case/`（可选：复杂用例单文件）
  - 报告 `{seq}.tr{NN}-{tier}-{slug}-{YYMMDD-HHMM}-V{N}.md` → `docs/test/report/`
  - `{seq}` 用 PRD/SPEC 共用的链号；PRD 版本 `V{N}` 写进文档头与追溯矩阵，不进文件名。slug 不重复 `{seq}`，只写主题，例 `089.tp02-cross-ticket-session-…`。
- **用例清单写在计划内**：计划必须含用例表（`{seq}.tc{NN}`、接缝 ID、前置、步骤、预期、证据形式、对应判据；E2E 层另含 `{seq}.ac{NN}`）；用例表是权威索引，`docs/test/case/` 的单文件只是复杂用例的补充，不另立清单。
- **接缝必须显式**：计划含接缝清单（模块/服务边界、API 契约、DB schema、共享状态、异步事件、设备、配置、测试数据），每条用例至少挂一个接缝 ID；没有接缝 ID 的用例不得入场。
- 用例代码与 id 对应：`tests/e2e/` 下的文件名必须含 `{seq}.tc{NN}` 片段，**前缀遵执行器约定**（如 pytest 要求 `test_` 开头）——号在文件名内即可，不要求位于首位；票面「验证方式」与报告只引用 `{seq}.tc{NN}`，不引用代码路径。
- 引用闭环：计划必须含用例清单；报告逐条引用计划中的 `{seq}.tc{NN}`，不得出现计划外用例；每份计划的 `{seq}` 必须有现存 SPEC（E2E 层为现存 PRD）；E2E 计划必须回指 PRD 验收项 `{seq}.ac{NN}`；报告必须写实跑集成 ref（SHA）。
- 体积分开：日志、截图、trace 放 `artifacts/test/{seq}.tr{NN}-{YYMMDD-HHMM}/`（不入库），报告只留命令、退出码、路径与大小。

- SPEC 的纯号只归 SPEC：有父 SPEC 的工单用 `{spec-seq}.{NN}`，不再占用纯 `{spec-seq}`；无父 SPEC 的工单用独立的全局工单序列 `{seq}`，与 SPEC 号不共享计数。有父票的票面须显式写「对应 SPEC：`{seq}`」建立追溯，不依赖同号隐式关联。
- 迁移完成后只向前生效：新增件按本格式，不再使用 `--v`、`-v` 或裸 `-NN` 写法；历史件已完成一次性改名，不再回溯。

可选 APDT 形式为 `<id>-<type>-<slug>-<YYMMDD-HHMM>-V<N>.md`；id 位数和版本形式可由项目覆盖。收件箱命名见 [`../ops/comms.md`](../ops/comms.md)。

机检对 `docs/test/**` 与 `tests/e2e/**` 按上述保留字与序号规则做文件名断言（见 [`09-check.md`](09-check.md)）；历史件不回溯。
