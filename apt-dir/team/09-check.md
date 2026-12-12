# 结构检查

单一入口（`apt-dir/bin/apt`，2026-12-12 W3 入口收敛后唯一 CLI）：

```bash
bash apt-dir/bin/apt verify <项目根>              # 全部门（默认档）
bash apt-dir/bin/apt verify --verbose <项目根>    # 显示每个 OK 项
bash apt-dir/bin/apt verify --runtime <项目根>    # 只跑开工门（日常快循环）
bash apt-dir/bin/apt verify --full <项目根>       # 全部门 + 单测 + 负控（合流前）
bash apt-dir/scripts/check-apt.sh <项目根>        # 兼容转发壳，等价 apt verify；不含判据
```

取消双速：默认档就是全部门，`--full` 只额外加单测与负控两段，不靠少跑门提速。

维护本仓时：

```bash
APT_SKILLS_DIR="$PWD" bash apt-dir/bin/apt verify "$PWD"
```

检查由契约与矩阵驱动，覆盖版本、脚本、预算、harness、权限和链接。按档或组合安装时，A2 / A6f / A6i / A6m
只校验实际安装的角色：优先读 `<target>/apt-dir/.apt-roles`（或 `APT_ROLES`），再回退 `.apt-profile`；
维护仓无安装标记 = 全量。`--with` 的 add-on 因此不会让 Standard 被误判为缺 Full 角色。A6i 校验 AC 用户确认链、
调研链、DIR 起草 SPEC→用户批准→PDE→DIR 批准 SPEC→DM，以及 DM 的 merge/push/回滚/发布四权和 Android 条件依赖。
原 A6k（测试线计划层级 / 用例闭环 / 报告 SHA）随测试线 2026-11-26 移出而退役；TM-only 历史件已删除。2026-12-07 `apt-tl` 常驻后**不恢复 A6k**：测试线的命名段（`tp`/`tr`；`tc` 与 `vrg` 同日退役——用例表并入计划正文，readiness 并入 testplan 第 1 节）、产物目录归属与派发边（DIR→TL、TL→TE）由 A6i 的「命名文档 docs/test」「归属 docs/test/*」「TE 由 tl 派发而非 DM 直派」三项守着，报告内容的实质验收仍靠 TL 收口与 DIR 签收，不设固定中文句子断言。
格式检查不替代实质验收；AC 最终闭环责任仍由 DIR 裁决，异常或审计需要时再落处置表。

门自己也要被检查：`apt-dir/checks/run-negative.sh` 逐条在仓库副本里注入违规，要求该门**按声明的方式失败**——rc 形态 + 每条 `expect_token`（该门为被注入规则打印的失败标识）都命中 + 注入真的改了副本，三者缺一即 FAIL；「红了但没命中」单列为 `blind`。样本声明由 A10（`96-gate-runtime.sh`）强制，自证在 `tests/test_negative_expect_token.sh`。

默认只输出失败与最终摘要，避免把机检结果大量注入模型上下文。相对链接必须从源文件目录解析，不通过删除 `../` 或猜测其他根目录兜底。

修改公开技能、脚本接口、契约、平台矩阵或文档链接后运行检查。内容是否正确由评审和测试验证，不用固定中文句子代替行为断言。
