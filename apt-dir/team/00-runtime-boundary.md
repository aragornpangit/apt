# 运行时边界（单一出处）

本文件是「角色在什么运行时里、能不能起进程、脚本从哪来」的**唯一载体**。各角色 `SKILL.md`
只许一行指针，**不许复述**；分散复述会随平台演进漂移。

## 1. 两轴探测（加载角色技能后第一件事）

- `$APT_SCRIPTS/harness-detect.sh` 判 **harness**，`$APT_SCRIPTS/runtime-detect.sh` 判**运行平台**
  （herdr / orca / none）。成员一律以 `apt-dir/harness_matrix.yaml` 的 `harnesses:` / `runtimes:` /
  `ades:` 为准，**不在文档里写死数量**。除这两次探测外不运行任何初始化脚本。
- 判不出就**报告派发者**并标 `[UNK]`：不猜默认值、不降级。
- **常驻角色默认运行平台＝herdr**（2026-12-27 用户令；契约 `default_runtime: herdr`、
  `default_runtime_roles`）：`apt-dir` / `apt-dm` / `apt-am` / `apt-tm` 默认部署在 herdr pane，
  建 pane/部署（`setup-team.sh`）、身份寻址（pane `label`）与门铃（`herdr agent prompt`）默认走 herdr。
  `runtime-detect.sh` 本身仍只报环境事实（bare run 无标记输出 `none`）；常驻角色部署默认取 herdr，
  显式 `APT_PLATFORM` 或环境事实判为 Orca 时按 Orca 规则执行，双命中 `unknown` 仍 fail-closed。
- **两个脚本一律用绝对路径**。相对路径 `apt-dir/scripts/...` 只在项目根成立；DE / apt-spec-reviewer 的
  工作目录是 `<主工作树>/.worktrees/<ticket>` 或评审 worktree（独立 checkout，没有 `apt-dir/`），相对路径必失效。
- `$APT_SCRIPTS` 来源二选一：派发 prompt 里 `worktree.sh add` 打印的 `APT_SCRIPTS=`；或自行跑
  `bash <任意能定位到的>/apt-paths.sh`（输出 `APT_ROOT` / `APT_SCRIPTS` / `APT_SKILLS`）。

## 2. 谁能起进程、谁不能

- **常驻角色**（dir / dm / am / tm，默认运行平台 herdr）：一个角色一个 pane，以稳定角色标签识别（herdr `label`、Orca
  `paneTitle`；Orca 会话身份另看 `orcaSessionId`），**不以 tab 为判据**；判为 herdr / orca 时把 pane
  级名字改为本角色名。每次发送前对当前平台**实时现查当次地址**（herdr `pane_id`、Orca terminal
  `handle`），仅本次有效、不缓存，命中不唯一即停。
- **被派发角色**（pde / de / ae / te / spec-reviewer）：`run_id` 形如 `apt-de{n}`、`apt-spec-reviewer{n}` 的**子代理**。`apt-tm` 自 2026-12-07 起是常驻 pane（`run_id apt-tm`）。
  **不建 pane**（禁 `orca terminal create` / `orca agent launch` / `herdr pane create`），
  **不自我派生同名 agent**，只向派发者回报，结束即回收。
- **派发只走 subagent**（`team.md` 原则 8）：一律用 harness 原生 subagent 或命名 agent；不可用标
  `[UNK]` 回报，**不降级为 pane**。采用 herdr / Orca 适配时只派生 helper（本体分身，非角色；两平台皆可，
  见 [`../ops/helper.md`](../ops/helper.md)）或常驻终端，**派生即产生回收责任**：完成、失败、放弃都要收尾
  （见 [`07-discipline.md`](07-discipline.md)）。

## 3. 平台细节按需读（本文件不发命令）

| 需要的事 | 读哪里 |
| --- | --- |
| 平台适配总纲、pane 生命周期 | [`02-runtime.md`](02-runtime.md) |
| herdr 的 pane 三步与回收 | [`../ops/runtime.md`](../ops/runtime.md) |
| Orca 的 `terminal send --enter --wait-submit` | [`../harness/orca.md`](../harness/orca.md) |
| 投递后的「回执三步」复核 | [`03-comms.md`](03-comms.md) |
| 启动命令 / 技能目录 / 并发上限 | [`../harness_matrix.yaml`](../harness_matrix.yaml) |

## 4. Android 项目的前置确认

目标仓是 Android 项目时，**开工前**确认 `android-cli`、Android skills 集合与 platform-tools（含
`adb`）已按 [`../ops/optional-skills.md`](../ops/optional-skills.md) 装好；缺失标 `[SKILL_UNAVAILABLE]`
回报派发者（dir / dm 还要负责协调安装），**不静默跳过**。
