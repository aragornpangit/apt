# 结构检查

单一入口：

```bash
bash apt-dir/scripts/check-apt.sh <项目根>
bash apt-dir/scripts/check-apt.sh --verbose <项目根>  # 显示每个 OK 项
```

维护本仓时：

```bash
APT_SKILLS_DIR="$PWD" bash apt-dir/scripts/check-apt.sh "$PWD"
```

检查由契约与矩阵驱动，覆盖版本、脚本、预算、harness、权限和链接。按档安装时，A2 / A6f / A6i / A6m 只校验本档实际安装的角色（读 `<target>/apt-dir/.apt-profile`；维护仓无该文件 = 全量）。A6i 校验调研链、DIR 拟制 PRD→用户批准→PDE→DIR 批准 SPEC→DM，以及 DM 的 merge/push/回滚/发布四权和 Android 条件依赖。原 A6k（测试线计划层级 / 用例闭环 / 报告 SHA）随测试线 2026-11-26 移出而退役，历史件在 `attic/`。格式检查不替代实质验收。

门自己也要被检查：`apt-dir/checks/run-negative.sh` 逐条在仓库副本里注入违规，要求该门**按声明的方式失败**——rc 形态 + 每条 `expect_token`（该门为被注入规则打印的失败标识）都命中 + 注入真的改了副本，三者缺一即 FAIL；「红了但没命中」单列为 `blind`。样本声明由 A10（`29-a-neg-tokens.sh`）强制，自证在 `tests/test_negative_expect_token.sh`。

默认只输出失败与最终摘要，避免把机检结果大量注入模型上下文。相对链接必须从源文件目录解析，不通过删除 `../` 或猜测其他根目录兜底。

修改公开技能、脚本接口、契约、平台矩阵或文档链接后运行检查。内容是否正确由评审和测试验证，不用固定中文句子代替行为断言。
