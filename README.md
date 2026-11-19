# apdt

可独立使用、也可组合成团队的多角色软件开发技能库。角色覆盖需求、产品文档、调研、开发协调、实现与独立评审。

通用协作原则见 [`apdt-dir/team.md`](apdt-dir/team.md)；可选完整团队拓扑见 [`apdt-dir/team/01-org.md`](apdt-dir/team/01-org.md)。

## 角色

- `apdt-dir`：需求入口、PRD 起草、任务协调与跨域裁决。
- `apdt-dm`：评估输入、工单拆分、开发安排与授权整合。
- `apdt-de`：指定 worktree 功能分支内的实现、测试与 commit（不 merge / push）。
- `apdt-reviewer`：以 ticket 为单位的独立评审（子代理，不参与被审实现）；静态门为 `apdt-dir/scripts/review-gate.sh`，规范基线在 `apdt-reviewer/references/`（Python / Java / JavaScript / TypeScript / C++，离线可读）。
- `apdt-am`：接调研需求后拆分任务（含 8 个渠道扫描）、并行派多个 AE、复核证据、汇总整合，并把含 Proposal 的报告写入 `docs/analyst/`。
- `apdt-ae`：单个取证单元（含指定渠道扫描）的一手来源、可复现结论和证据产物；REA 配套技能 `reverse-engineer-anything` 随仓分发（[`reverse-engineer-anything/`](reverse-engineer-anything/)，离线可读），MCP 未注册时直读其 `SKILL.md` 与 `references/`。
- `apdt-pde`：根据已批准 PRD 与调研报告使用 `to-spec` 起草 SPEC。
- `apdt-tm`：基于已批准 SPEC 做单 SPEC 跨 ticket 测试设计（计划内含接缝清单与用例表），派 `apdt-te` 子代理在集成 ref 上执行、回收并收口证据到 `docs/test/`；不判 PASS、不改产品代码。E2E / 跨 SPEC 层按需启用。
- `apdt-te`：TM 派发的单域执行子代理，产出退出码、日志与复现命令，只向 `apdt-tm` 回报。

角色数量和组合由任务决定，不要求固定组织、pane、目录或第三方工具。默认产品线是 DIR 按需派 AM 调研 → AM 汇总含 Proposal 的 `docs/analyst/` 报告 → DIR 写 PRD → PDE 写 SPEC → DIR 批准；默认开发线是 `apdt-dm` 收到已批准 SPEC 后用 `to-tickets` 拆 ticket 并创建 worktree → `apdt-de` 按 tdd/implement/code-review 实现和 commit → 独立 `apdt-reviewer` 审核 commit/diff → `apdt-dm` merge、push 并标记 ticket 完成。测试线默认单 SPEC 跨 ticket：`apdt-tm` 出计划（含接缝与用例清单）→ 多个 `apdt-te` 子代理在集成 ref 上按域执行 → TM 收口证据、回收 TE 派生资源、DIR 签收未覆盖项（`e2e_release_gate` 默认 advisory）；E2E / 跨 SPEC 层按需启用。启用多 pane 适配器时按 [`apdt-dir/ops/runtime.md`](apdt-dir/ops/runtime.md) 部署，可按需裁剪。

## 脚本分层

- 主流程保留：`install-skills.sh`、`check-apdt.sh`、`harness-matrix.sh`、`review-gate.sh`、`worktree.sh`、`init-project.sh`、`publish.sh`。
- 精简保留：`harness-detect.sh`、`runtime-detect.sh`（`apdt-dir/scripts/`）；仓级维护脚本 `scripts/install-third-party-skills.sh`、`scripts/fetch-style-baselines.sh`、`scripts/sync-mattpocock-codex-compat.sh`（不随安装分发）。
- 可选运行适配器：收件箱、helper、herdr/Orca 启动与回收、CodeBuddy 复核健康门、特定二进制兼容补丁；不作为角色开工前置，详见 [`apdt-dir/OPS.md`](apdt-dir/OPS.md)。

## 安装

```bash
bash apdt-dir/scripts/install-skills.sh <项目根>
bash apdt-dir/scripts/install-skills.sh <项目根> --copy
bash apdt-dir/scripts/install-skills.sh <项目根> --harness claude,codebuddy
```

默认使用软链，`--copy` 创建独立副本；`--harness` 只安装指定平台需要的落点。安装器负责技能落点与结构检查，不创建产品目录；维护日志和变更历史不进入核心安装。

显式安装项目技能并建立核心产物目录与可选收件箱：

```bash
bash apdt-dir/scripts/init-project.sh <项目根>
```

初始化不是技能加载步骤；它会安装项目技能、创建核心产物目录，并建立可接收件箱。角色加载后先按 `apdt-dir/team/02-runtime.md` 探测当前 harness 与其运行平台（herdr、Orca；都不是 harness）；默认使用 harness 原生 subagent，差异文档、收件箱、helper 和 herdr/Orca 适配器只在实际使用时读取 `apdt-dir/harness/` 或 `apdt-dir/OPS.md`。

## 检查

```bash
bash apdt-dir/scripts/check-apdt.sh <项目根>
bash apdt-dir/scripts/check-apdt.sh --verbose <项目根>
APDT_SKILLS_DIR="$PWD" bash apdt-dir/scripts/check-apdt.sh "$PWD"  # 维护本仓
```

默认只输出失败和摘要。结构事实由 `apdt_contract.yaml` 与 `harness_matrix.yaml` 驱动；不使用固定中文句子替代行为验证。

本仓用 `.gitlab-ci.yml` 强制跑这两条命令（`check-apdt.sh` 与 `tests/test_apdt.py`）——
契约与磁盘漂移（新增脚本未登记）曾直接进 master，把仓库自检带红，故设门禁。

## 静态门与路径

- `review-gate.sh` 的退出码是结论的一部分：`0`=PASS、`1`=FAIL、`4`=INCONCLUSIVE。
  **INCONCLUSIVE 表示一段可执行检查都没真跑过**（工具全缺、语言未识别），
  不得据此判 PASS；项目要求四段都要有证据时加 `--strict`（SKIP 一律算失败）。
- **worktree 内脚本一律用绝对路径**：`worktree.sh add` 输出 `APDT_SCRIPTS=`，
  或用 `bash <脚本目录>/apdt-paths.sh` 现取 `APDT_ROOT` / `APDT_SCRIPTS` / `APDT_SKILLS`。
  worktree 是独立 checkout，里面没有 `apdt-dir/`，相对路径必然失效；主工作树的 DM 在项目根可用 `apdt-dir/scripts/`。

## 可选运行配置

`.env.example` 提供本地适配器配置示例，`.env` 不提交。`publish.sh` 默认只推 `origin`，可用 `--remotes` 或 `APDT_PUSH_REMOTES` 显式选择其他 remote；发布频率和授权遵循项目策略。

Codex 默认保持受限沙箱。任何危险权限都需要用户显式选择，不能作为团队通信的默认前提。

## 维护

- 角色正文只写职责与完成条件；共享原则以 `team.md` 为唯一来源。
- 平台机器事实只改 `harness_matrix.yaml`；操作适配器只在对应任务中加载。
- 修改公开技能、脚本接口、契约、矩阵或链接后运行结构检查和相关测试。
- 回归测试：`python3 -m unittest discover -s tests -v`。
- 刷新评审规范基线：`bash scripts/fetch-style-baselines.sh`（五语言原文，带来源/日期/许可证），`--check` 只校验。
- 新增脚本必须登记进契约 `core_scripts` / `optional_scripts`；仓级维护脚本登记进 `repo_scripts`（A6d 校验），否则机检 A4/A6d 判 FAIL（CI 会拦）。
- 自动启动档必须登记进契约 `harness_authorizations`（`auto_mode_authorized` + `scope`），
  否则机检 A5 判 FAIL —— 危险档不能默认成合规项。
- CHANGELOG 仅用于维护，不属于运行时阅读清单。

## 许可证

[MIT](LICENSE) © 2026 aragornpangit。`apdt-reviewer/references/` 与 `reverse-engineer-anything/` 含第三方原文，按各自许可证分发，详见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。
