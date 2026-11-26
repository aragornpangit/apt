# 目录与产物边界

1. 产物位置由任务或项目约定；只写明确分配的路径，不擅自创建平行目录。
2. 需求、调研、实现、评审和运行时消息可有不同负责人，但同一产物只设一个权威写者。
3. 实现者和评审者默认通过回报交付证据；需要落盘时写入任务指定位置。
   被点名的测试线写权与提交权分开：`tests/e2e/` 归 `apt-tm` 写，但提交仍由 `apt-dm` 做、评审仍由 `apt-reviewer` 做。
4. 临时文件、运行时通道和本地凭证不得混入正式交付物或提交。

没有既有约定时，可采用以下可选布局：

```text
docs/pd/prd/       产品需求
docs/pd/spec/      技术规格
docs/dev/tickets/  开发工单
docs/analyst/      调研报告、Proposal 与证据索引（AM 写入）
docs/human/human-arch/  人工编写的架构说明
docs/human/human-plan/  人工编写的计划
docs/handoff/      角色续接件（**同角色**跨 session 用：做到哪、下一步、未决项；模板见 03-comms.md）
                   ＋ 集成交接/验收结论件（`{seq}-integration-*.md`：DM 单写、TM 被点名时只读，字段由契约与 A6k 校验）
                   ※ 跨角色**通信**不走这里：走 `inbox/` + 门铃（ops/comms.md）或平台原生回报通道。
docs/test/plan/    测试计划（测试线旁路：TM 被点名时写入，含接缝清单与用例表）
docs/test/case/    测试用例（可选：复杂用例单文件；用例清单以计划内表格为准）
docs/test/report/  测试报告与隔离清单（TM 被点名时写入）
tests/e2e/         通用自动化用例代码目录（不是 E2E 计划层级；TM 被点名时写，DM 提交）
artifacts/test/    执行证据：日志/截图/trace（不入库，报告只链路径）
inbox/<role>/      启用收件箱适配器后的运行时消息
locks/             启用文件占用适配器后的锁目录
```

`apt-dir/scripts/init-project.sh <项目根>` 用于显式建立 APT 默认目录，不是角色加载步骤。通用项目检查不要求这些目录存在。
