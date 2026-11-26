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

检查由契约与矩阵驱动，覆盖版本、脚本、预算、harness、权限和链接。A6i 校验调研链、DIR 拟制 PRD→用户批准→PDE→DIR 批准 SPEC→DM，以及 DM 的 merge/push/回滚/发布四权和 Android 条件依赖。原 A6k（测试线计划层级 / 用例闭环 / 报告 SHA）随测试线 2026-11-26 移出而退役，历史件在 `attic/`。格式检查不替代实质验收。

默认只输出失败与最终摘要，避免把机检结果大量注入模型上下文。相对链接必须从源文件目录解析，不通过删除 `../` 或猜测其他根目录兜底。

修改公开技能、脚本接口、契约、平台矩阵或文档链接后运行检查。内容是否正确由评审和测试验证，不用固定中文句子代替行为断言。
