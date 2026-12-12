# apt 两档：Standard 默认 / Full 完整

apt 是多角色交付技能包，但**默认是 Standard 薄路径**：DIR 定需求 → DM 拆票 → DE 实现 → reviewer 逐票判词 → DM 按 SPEC 集成交付。
SPEC、调研、GitLab issue、handoff、公告板都是按需项，不是开工前置。
Standard 可以用 `--with pde,research,device` 只补需要的能力，不必为了一个角色装整套 Full（`apt-tl` 已是 Standard 本体）。

| 档位 | 角色 | 适用 |
|---|---|---|
| **Standard**（默认） | `apt-dir` / `apt-dm` / `apt-de` / `apt-reviewer` | 多票、跨模块、需要独立复核 |
| **Full**（完整） | Standard + AM/PDE/AE/TE，含 evidence | 需要 SPEC、调研、设备执行或多票验证 |

## 1. 装上

```bash
# 六个 harness 的模型 endpoint 流量统一经本机代理
npm install -g billion-context --prefix=~/.local

# Standard（默认，建产物目录并安装 dir/dm/tl/de/reviewer 五个角色技能；与下方 Full 二选一）
bash apt-dir/scripts/init-project.sh <项目根>

# 可选：用户级技能，pi/codex/codebuddy/claudecode/opencode2/hermes 跨项目即可见
bash apt-dir/scripts/install-skills.sh --user --harness all

# Full（与 Standard 二选一；先只建目录，再安装完整角色集 + TE + evidence + REA）
bash apt-dir/scripts/init-project.sh <项目根> --skip-skills
bash apt-dir/scripts/install-skills.sh <项目根> --profile full

# 已初始化的 Standard 项目可只补需要的正交能力（可逗号组合）
bash apt-dir/scripts/install-skills.sh <项目根> --profile standard --with pde
bash apt-dir/scripts/install-skills.sh <项目根> --profile standard --with research,device
```

## 2. Standard 默认 3 阶段

1. **定义**：DIR 确认目标、范围外与验收口径。小改动把 AC 写进 ticket；需要 SPEC 时先确认 `acceptance_criteria`。SPEC、调研、SPEC、readiness 只在复杂度需要时插入，档位与 `--with` 选择在安装时决定，不占执行节点。
2. **实施**：DM 用 `to-tickets` 拆到 `docs/dev/tickets/`，每票以显式 `--base` 建 worktree；DE 按 `tdd` 实现并一票一 commit。device 轨才在 READY testplan 下由 TL 派 TE。
3. **评审与交付**：DE 跑受影响测试 + 一条关键回归；DM 将同一 SPEC 下的全部 ticket 组成评审集合（`review_set`），由未参与实现的 reviewer session 逐票判 PASS/FAIL/INCONCLUSIVE。全票 PASS 后在该 SPEC 的 integration 分支上只跑一次完整集成套件，校验 exact 合流树再一次 merge/push，统一标 `DONE` 并写一份集成交付记录。非 PASS 时停审、核环境后派新 reviewer session；DM 不改判。直通 PASS 不强制另写处置表；同一角色跨 session 续接才按需用 `handoff`。

每票只产出：**ticket + commit + 独立评审结论**。每个 SPEC 额外产出一份集成交付记录；没有 issue 号、board 序号时无需补造。SPEC 是交付与集成粒度，同一 SPEC 下的全部 ticket 构成评审集合，不是 AC 验收单位。

## 3. 角色

| Standard | Full 增量 |
|---|---|
| `apt-dir`（需求/裁决） | `apt-am` + `apt-ae`（调研/逆向） |
| `apt-dm`（拆票/合流） | `apt-pde`（SPEC 起草） |
| `apt-de`（实现） | `apt-te`（设备/测试计划执行，给 testplan 三态判词） |
| `apt-reviewer`（独立验） | — |

`apt-tl`（常驻 TL：验证就绪设计 + 测试线编排 + 证据收口 + 测试报告）在 Standard 与 Full 都常驻，不属于增量。

`--with` 可选能力：`pde`、`am`、`ae`、`research`（AM+AE）、`device`（tl+TE）、`te`（仅在项目已有 READY testplan 时单独使用）。**没有 `tl` 这个 add-on**：TL 自 2026-12-07 起已在 Standard 本体，9.0.0 起 `profile_addons` 也不再保留该键（`--with tl` 会以 `unknown addon` 拒绝）。
TE 在任何安装组合下都只按 tl READY 计划、在 TL 派发的资源与证据目录内执行；不改计划/产品代码/断言，不判 ticket/AC。

## 4. AC 谁闭环

用户确认 AC 的语义；DIR 是最终闭环责任人。tl 只把 AC 映射为可执行判定面，DE 提供实现与测试证据，
reviewer 独立给 `PASS/FAIL/INCONCLUSIVE` ticket 判词，DM 汇总处置并合流。TE 给 testplan 的 `PASS/FAIL/INCONCLUSIVE` 只描述计划执行结果（判词人是 TE，不是 reviewer），不替代 reviewer 的票级判词或 DIR 的 AC 裁决 —— 三层同词不同权。两层判词值相同但层次不同：TE 判「这份计划跑出来了吗」，reviewer 判「这张票过不过」。reviewer PASS 不等于 DIR 接受范围、风险或延期；
每条 `{seq}.ac{NN}` 的最终状态由 DIR 裁决；直通 PASS 以交付记录闭环，只有非 PASS、风险接受、范围变化、延期或审计需要时再落处置表。必要时由用户共同签收。

## 5. 检查

```bash
bash apt-dir/scripts/apt.sh check --runtime .   # 契约 runtime_ids 声明的开工门（秒级）
bash apt-dir/scripts/apt.sh check .             # 全量：改契约/矩阵/脚本时
bash apt-dir/scripts/apt.sh check --id A6f .    # 单跑一道门（调试用）
bash apt-dir/scripts/apt.sh help                # 其余子命令：init / install / trace
```

`apt.sh` 是薄 CLI，只做路由；所有判据仍在 `check-apt.sh` / `apt-dir/checks/` 里。
`trace` 尚未实现（BACKLOG D3），调用会明确 rc=2 并给临时替代，不会假装成功。

**日常开发只用 runtime 面**（`apt.sh check --runtime` 或安装末尾默认检查，秒级）；全量门、负控、单测是**技能仓 CI** 的事，不在项目开发循环里。两条面的收录判据写在契约 `check_registry.runtime_ids` 上方的注释里（产物驱动的开放式断言必须进 runtime 面，否则它只在 CI 跑、日常等于不存在）；具体门数与秒数现场量，不要照抄文档里的数字。`install-skills.sh` 安装末尾默认跑 runtime 面；需要复现旧全量行为时显式 `APT_INSTALL_CHECK_ARGS=--full`。

`review-gate.sh` 退出码：`0` PASS、`1` FAIL、`4` INCONCLUSIVE（**不得当 PASS**）。
需要复跑大量测试时，可显式给 `--test-cache-dir <root 外目录>`；只复用 exact `tree SHA + command + tool versions + config hash` 的成功结果。

## 6. 什么时候升档

- 多票、跨模块、需要独立复核 → **Standard**（默认）。
- 需要 SPEC、调研或多票验证设计 → Standard `--with pde,research`；长期需要完整角色集 → **Full**。
- 硬件/设备实验、长时采集、多设备或跨测试域 → Standard `--with device` 或 **Full**；TE 对 testplan 给 `PASS/FAIL/INCONCLUSIVE`，ticket/AC 判词边界不变。

## 7. 读什么

- 协作原则：[`apt-dir/team.md`](apt-dir/team.md)
- 文档命名：[`apt-dir/team/04-naming.md`](apt-dir/team/04-naming.md)（机器可读副本在契约 `naming_contract`）
- 默认/完整流程：[`apt-dir/team/06-workflow.md`](apt-dir/team/06-workflow.md)
- 契约（唯一事实源）：[`apt-dir/apt_contract.yaml`](apt-dir/apt_contract.yaml)
- 其余 `apt-dir/team/*`、`apt-dir/ops/*` 都是按需参考，不必开工前通读。
