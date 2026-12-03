# apt 三档：Standard 默认 / Lite 精简 / Full 重装

apt 是多角色交付技能包，但**默认是 Standard 薄路径**：DIR 定需求 → DM 拆票 → DE 实现 → reviewer 验一张门。
PRD、调研、GitLab issue、handoff、公告板都是按需项，不是开工前置。

| 档位 | 角色 | 步骤 | 适用 |
|---|---|---|---|
| **Lite**（精简） | `apt-lite`（单 agent） | 3 | 单人、小改（≤5 文件）、不需要角色编排 |
| **Standard**（默认） | `apt-dir` / `apt-dm` / `apt-de` / `apt-reviewer` | 5 | 多票、跨模块、需要独立复核 |
| **Full**（重装） | 7 角色 + 调研 + issue + handoff | 9 | 多人、外部交付、受监管 |

## 1. 装上

```bash
# Standard（默认，只装 dir/dm/de/reviewer 四个角色技能）
bash apt-dir/scripts/init-project.sh <项目根>          # 产物目录（可选）
bash apt-dir/scripts/install-skills.sh <项目根>

# Lite（单 agent 最小面：只装 apt-lite + review-gate/assert-guard + 基线）
bash apt-dir/scripts/install-skills.sh <项目根> --profile lite

# Full（7 角色全开 + REA + 全门禁）
bash apt-dir/scripts/install-skills.sh <项目根> --profile full
```

## 2. Standard 默认 5 步

1. **澄清**：DIR 确认目标、范围外、验收口径；小改动只写需求摘要。
2. **SPEC**：多票/跨模块时 PDE 起草、DIR 批准；单票小改直接开票。
3. **拆票 + worktree**：DM 用 `to-tickets` 拆到 `docs/dev/tickets/`，每票 `worktree.sh add <ticket> --base <ref>`。
4. **实施**：DE 一票一子代理，`tdd`（先红 → 最小实现 → 绿后自审）→ `commit`。
5. **验收**：DM 派未参与实现的 reviewer，跑 `review-gate.sh` + 票面判据；通过后 merge/push。

每票只产出：**ticket + commit + 评审结论**。没有 issue 号、board 序号、强制 handoff。

## 3. Lite 3 步

1. **澄清 + 计划**：目标/边界/验收/改动面，≤10 行；写进 `docs/dev/plan.md` 或 commit 说明。
2. **实现**：TDD 三律（先红 → 最小实现 → 绿后自审）。
3. **验证 + 提交**：`review-gate.sh --root .` + `assert-guard.sh`，通过后 commit；push 需明确授权。

Lite **没有角色、没有工单体系**；超过 5 文件或跨模块就升级到 Standard。

## 4. 角色

| Lite | Standard | Full |
|---|---|---|
| `apt-lite` | `apt-dir`（需求/裁决） | 全部 Standard 角色 |
| | `apt-dm`（拆票/合流） | `apt-am` + `apt-ae`（调研/逆向） |
| | `apt-de`（实现） | `apt-pde`（SPEC 起草） |
| | `apt-reviewer`（独立验） | `apt-dm-{n}`（多 SPEC 并行，实验） |

## 5. 检查

```bash
bash apt-dir/scripts/apt.sh check --runtime .   # 默认：9 道开工门（秒级）
bash apt-dir/scripts/apt.sh check .             # 全量：改契约/矩阵/脚本时
bash apt-dir/scripts/apt.sh check --id A6f .    # 单跑一道门（调试用）
bash apt-dir/scripts/apt.sh help                # 其余子命令：init / install / trace
```

`apt.sh` 是薄 CLI，只做路由；所有判据仍在 `check-apt.sh` / `apt-dir/checks/` 里。
`trace` 尚未实现（BACKLOG D3），调用会明确 rc=2 并给临时替代，不会假装成功。

**日常开发只用 runtime 面**（`apt.sh check --runtime` 或安装末尾默认检查，约 12s）；全量门（约 26s）、负控（约 28s）、83 项单测（约 9.5min）是**技能仓 CI** 的事，不在项目开发循环里。`install-skills.sh` 安装末尾默认跑 runtime 面；需要复现旧全量行为时显式 `APT_INSTALL_CHECK_ARGS=--full`。

`review-gate.sh` 退出码：`0` PASS、`1` FAIL、`4` INCONCLUSIVE（**不得当 PASS**）。

## 6. 什么时候升档

- 单人、≤5 文件、单仓 → **Lite**。
- 多票、跨模块、需要独立复核 → **Standard**（默认）。
- 多人协作、需要 PRD/调研/外部 issue/多 SPEC 并行 → **Full**。

## 7. 读什么

- 协作原则：[`apt-dir/team.md`](apt-dir/team.md)
- 文档命名：[`apt-dir/team/04-naming.md`](apt-dir/team/04-naming.md)（机器可读副本在契约 `naming_contract`）
- 默认/完整流程：[`apt-dir/team/06-workflow.md`](apt-dir/team/06-workflow.md)
- 契约（唯一事实源）：[`apt-dir/apt_contract.yaml`](apt-dir/apt_contract.yaml)
- Lite 正文：[`apt-lite/SKILL.md`](apt-lite/SKILL.md)
- 其余 `apt-dir/team/*`、`apt-dir/ops/*` 都是按需参考，不必开工前通读。
