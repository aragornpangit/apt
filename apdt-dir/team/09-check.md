# 结构检查

单一入口：

```bash
bash apdt-dir/scripts/check-apdt.sh <项目根>
bash apdt-dir/scripts/check-apdt.sh --verbose <项目根>  # 显示每个 OK 项
```

维护本仓时：

```bash
APDT_SKILLS_DIR="$PWD" bash apdt-dir/scripts/check-apdt.sh "$PWD"
```

检查内容由 `apdt_contract.yaml` 与 `harness_matrix.yaml` 驱动，包括 frontmatter、版本、脚本分层、技能预算、harness 键集合、产品与调研流程、评审基线与安全边界（A6h）和严格相对链接。A6i 校验 AM→多个 AE→含 Proposal 的 `docs/analyst/` 报告→DIR 写 PRD→PDE 写 SPEC→DIR 批准→DM 开发的链路；A6h 校验五份规范基线齐备且带来源/日期/许可证。A6k 校验测试线：`apdt-tm` 必须是 pane、TE 由 TM 派发、tm/te 关键词与权限边界、计划含用例清单、报告用例回指计划、测试件文件名与用例引用闭环；`docs/test/case` 可选；接缝 ID 是设计纪律，不纳入机检；无 `docs/test` 的项目 SKIP。通用项目不强制 APDT 专属目录；显式声明的目录或适配器才检查。

默认只输出失败与最终摘要，避免把机检结果大量注入模型上下文。相对链接必须从源文件目录解析，不通过删除 `../` 或猜测其他根目录兜底。

修改公开技能、脚本接口、契约、平台矩阵或文档链接后运行检查。内容是否正确由评审和测试验证，不用固定中文句子代替行为断言。
