# W3 E1–E7 收益评估（2026-12-12）

判据：新总精简单 §4「只有在上述合并后仍需才做；每项给 before/after 耗时或条数，没收益就不做」。
以下读数在同一 worktree、同一台本机取，单位是墙钟秒 / 条目数。

| 项 | 动作 | before | after | 结论 |
|---|---|---|---|---|
| E1 门结果缓存 | 未做 | `check-apt.sh` 40–42s | `apt verify` 快档 28s（profile 分流，非缓存） | 缓存会让「改了判据仍拿旧绿」，与真门立场冲突；**不做** |
| E2 单测分片 / 删用例 | 未做 | 162 用例 | 162 用例（本组新增 1 条 legacy 兼容样本） | 红线「不许为快删用例」；**不做** |
| E3 A11 路径触发 | 未做 | 角色 SKILL.md 改动触发 A11 留档 | 同左 | 改了 3 处 SKILL.md，按 planM 口径用 A11-COVERED 空提交承担；加路径触发会削弱留档；**不做** |
| E4 版本单一来源 | 未做 | bump-version 同步 10 处 | 同左 | 已由 bump-version.sh 承担；**不做** |
| E5 对话产物排除 | **做** | `tar --exclude=.git` | `tar --exclude=.git --exclude=.worktrees --exclude=__pycache__ --exclude=.scratch --exclude='*.pyc'` | 负控副本不再被活树临时产物污染；**做**（零成本、消除假红源） |
| E6 负控分组（fast/false） | **部分做** | 64 条全跑 66s | fast 子集 23 门；默认/--full 仍全跑 ≥64 条 | 仅给 `apt verify` 快档筛选，负控条数不降；**做** |
| E7 A3 hermetic | 已由既有样本承担 | `docs/pd/acceptance` 由样本自建、只删自己建的目录 | 同左 | 不改已有样本（历史坑：回退到 `a20c1e7` 修复前）；**不做** |

补充：`apt verify --full` 仍跑全量门 + 单测 + 负控，耗时与本组前的 `check-apt.sh` + `unittest` + `run-negative.sh` 之和相当（约 5 分钟），不靠删断言提速。
