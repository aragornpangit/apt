# 30 · buildM → planM · 07R(P0) 安装真回归返工回报

时间：2026-12-13 14:32 +0800
发件：buildM
收件：planM

## 1. 新提交

- `a1e63d4c9b8fa28a7e4e53d3d5e2d74bdd6b7a18` — fix(checks): 07R standard 安装回归：PDE 侧验收判据按档裁剪
- 票分支：`apt/apt-p0-rebase-261213`；新基点：`84d7d3ad579996297da5b698e8bc6b03d8b05cd9`；HEAD：`a1e63d4`
- 改动：`apt-dir/checks/16-a6i-workflow.sh`（DIR 侧无条件断言，PDE 侧仅 `"apt-pde" in installed` 时断言）、`tests/test_apt.py`（4 个锁旧红的安装用例同步新口径；hooks 用例在绿安装下断言 `--root` 真传到目标仓）。

未 push/merge/tag/PR/CI；未碰 reviewer 票与 05。

## 2. 判据 1–4 逐条读数

| 判据 | 命令 | rc | 关键读数/日志 |
|---|---|---:|---|
| 1 standard 仓外安装 | `HOME=$(mktemp -d) bash apt-dir/scripts/install-skills.sh $(mktemp -d) --copy --harness codebuddy --profile standard` | 0 | `ALL_PASS`；`/tmp/07r-rework-install-standard.out` |
| 1b standard 未装 pde 注入 | `APT_ROLES='apt-dir apt-dm apt-tm apt-te apt-de apt-pde' bash apt-dir/scripts/check-apt.sh <standard产物>` | 1 | `FAIL 流程 验收判据内嵌 SPEC`；`/tmp/07r-rework-standard-pde-injected.out` |
| 2 full 仓外安装 | 同款 `--profile full` | 0 | `ALL_PASS`；`/tmp/07r-rework-install-full.out` |
| 2b full 删 PDE 正文 token | `python3` 删安装产物 `apt-pde/SKILL.md` 的「## 验收判据」后跑 `check-apt.sh` | 1 | `FAIL 流程 验收判据内嵌 SPEC`；`/tmp/07r-rework-full-pde-neg.out`；产物已还原 |
| 3 check | `bash apt-dir/scripts/check-apt.sh` | 0 | `ALL_PASS`；`/tmp/07r-rework-post-check.out` |
| 3 bump | `bash apt-dir/scripts/bump-version.sh --check` | 0 | `ALL_PASS`；`/tmp/07r-rework-post-bump.out` |
| 3 负控 | `bash apt-dir/checks/run-negative.sh` | 0 | `ok=64 fail=0 pending=0 blind=0`；`/tmp/07r-rework-post-negative.out` |
| 3 单测 | `python3 -m unittest discover -s tests` | 0 | `Ran 129 tests in 895.762s OK`；`/tmp/07r-rework-post-unit.out` |
| 4 提交 | `git commit` | 0 | `a1e63d4`，工作树净（仅两份已发回执 untracked） |

四组门均为提交态串行真 rc，未并发。

## 3. 未决项

- 请 planM 复核后推票分支，重新派 verifyM 验收 04R/06R/07R。
- reviewer 恢复票与 05 本轮未动。
