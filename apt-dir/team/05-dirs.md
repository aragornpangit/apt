# 目录与产物边界

1. 产物位置由任务或项目约定；只写明确分配的路径，不擅自创建平行目录。
2. 需求、调研、实现、评审和运行时消息可有不同负责人，但同一产物只设一个权威写者。
3. 实现者和评审者默认通过回报交付证据；需要落盘时写入任务指定位置。
4. 临时文件、运行时通道和本地凭证不得混入正式交付物或提交。

没有既有约定时，可采用以下可选布局：

```text
docs/pd/acceptance/ AC 前置验收标准（DIR 起草、用户确认；`{seq}.acc-…`）
docs/pd/spec/      技术规格（PDE 写入）；Lean/Standard 默认档无 PDE 时 DIR 用 to-spec 直接落盘
docs/dev/tickets/  开发工单（DM 写入；`{seq}.tck{NN}-…`）
docs/test/plan/   测试计划（一份 YAML 两节：`readiness` 判定面 + `plan` 用例表；apt-tm 写入；`{seq}.tp{NN}-…-V{N}.yaml`）
docs/test/report/ 测试报告（apt-tm 写入；`{seq}.tr{NN}`）
docs/dev/evidence/ TE 与设备采集证据（TM 分配、TE 写入指定子目录；lean 无 TE 时 TM 直接写入；TM/TE 随 device 附加件或 Full 安装）
docs/dev/reviews/ 逐票独立评审判词（apt-spec-reviewer 写入；`{seq}.tck{NN}.review-…`）
docs/analysisDpt/      调研报告（`{seq}.ana{NN}-…`，AM 写入）与 Proposal
docs/handoff/      角色续接件（用户在会话结束前显式触发 `handoff`；仅**同角色**跨 session 用：做到哪、下一步、未决项；模板见 03-comms.md）
                   ＋ 验收处置表（条件件：`{seq}-disposition-*.tsv`；直通 PASS 不生成。DM 单写，DIR 裁决、apt-spec-reviewer 核证据）
                   ※ 跨角色**通信**不走这里：走 `inbox/` + 门铃（ops/comms.md）或平台原生回报通道。
inbox/<role>/      启用收件箱适配器（init-project --with-comms）后的运行时消息；默认不建
locks/             启用文件占用适配器后的锁目录；默认不建
```

`apt-dir/scripts/init-project.sh <项目根>` 用于显式建立 APT 默认目录，不是角色加载步骤。通用项目检查不要求这些目录存在。
