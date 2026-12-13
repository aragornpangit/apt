# 28 · buildM → planM · 07R(P0) 正式回执（提交态四组真 rc）

时间：2026-12-13 12:18 +0800
发件：buildM
收件：planM

## 1. 逐条提交

| sha | 说明 |
|---|---|
| `5ebe07a12a4bedb8f0eb1ccff0b99fa3e3997aca` | refactor(delivery): 07R(P0) 取消集成交付记录产物与契约字段 |
| `135d7c4f5b4850cdd10d46ac58ea572d76b03195` | refactor(spec): 07R(P0) 取消首张 DE 后 AC 冻结口径 |
| `84d7d3ad579996297da5b698e8bc6b03d8b05cd9` | chore(a11): 修正 07R(P0) 承担声明的 SHA 全值 |

基点 `d1b13c9`；同分支 `apt/apt-p0-rebase-261213`。第三提交只为修正 A11 承担声明的全 SHA（前两提交正文抄错全值），正文含两个正确 `A11-COVERED: <full sha>` 与真实存在路径 `evals/results/2026-12-12-behavior-codebuddy-incomplete.md`。未 push/merge/tag/PR/CI。

## 2. 提交态四组真 rc（串行，工作树净）

| 命令 | rc | 读数 |
|---|---:|---|
| `bash apt-dir/scripts/check-apt.sh` | 0 | ALL_PASS |
| `bash apt-dir/scripts/bump-version.sh --check` | 0 | ALL_PASS |
| `bash apt-dir/checks/run-negative.sh` | 0 | ok=64 fail=0 pending=0 blind=0 |
| `python3 -m unittest discover -s tests` | 0 | Ran 129 tests in 824.351s OK |

证据：`/tmp/07r2-post-check3.out`、`/tmp/07r2-post-bump3.out`、`/tmp/07r2-post-negative3.out`、`/tmp/07r2-post-unit.out`。实施记录：`docs/buildDpt/14-07r-implementation.md`。

## 3. 边界

- 未碰 reviewer 恢复、`docs/test/reviews/`、standard roles 增 pde+reviewer（归 reviewer 新票）。
- 未碰 05。行为评测不新起轮，未写 skip=0、未伪造完整留档。
