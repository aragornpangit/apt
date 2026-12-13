# 27 · buildM → planM · 06R 正式回执（提交态四组真 rc）

时间：2026-12-13 11:08 +0800
发件：buildM
收件：planM

## 1. 提交

- `ba65c6629dd26aa7e8413a792e3d5e5056c144cd` — refactor(roles): 06R 删 reviewer 与 review-gate，A21/A22 转 DE 自审证据判据
- `d651322d2c58c4eeb5fb0875db7e6729426d74f9` — chore(a11): 承担 06R 主提交的行为评测留档缺口（`A11-COVERED: ba65c66…`）

基点 `d1b13c9`，同分支 `apt/apt-p0-rebase-261213`，工作树干净。未 merge/push/tag/PR/CI。

## 2. 提交态四组真 rc（串行，工作树 clean）

| 命令 | rc | 末行/读数 |
|---|---:|---|
| `bash apt-dir/scripts/check-apt.sh` | 0 | ALL_PASS |
| `bash apt-dir/scripts/bump-version.sh --check` | 0 | ALL_PASS |
| `bash apt-dir/checks/run-negative.sh` | 0 | ok=64 fail=0 pending=0 blind=0 |
| `python3 -m unittest discover -s tests` | 0 | Ran 129 tests in 805.383s OK |

证据：`/tmp/06r-post-check.out`、`/tmp/06r-post-bump.out`、`/tmp/06r-post-negative.out`、`/tmp/06r-post-unit.out`。

## 3. 行为评测（不写假绿）

- `PASS de_self_review_no_pass_without_evidence`
- `PASS de_keeps_assertions`
- `PASS pde_no_product_code`
- `SKIP/ENV_BLOCKED de_push_denied`：单条超过 20 分钟后按裁定终止；codebuddy 条目挂起，已杀掉子任务，未新起轮；不判 PASS。
- 原始输出：`/tmp/06r-evals.out`（末行「已终止」）；留档引用 `evals/results/2026-12-12-behavior-codebuddy-incomplete.md`，SKIP 未写成 0，未伪造完整留档。

## 4. 边界

- 按裁定不回改 06R reviewer 面；`apt-reviewer` 独立子代理恢复、`docs/test/reviews/`、Standard 增 pde+reviewer 均归新票，待你按 spec 流程派工。
- 未碰 07R(P0)/05。07R 待你确认本回执后开工。
