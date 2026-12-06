# 权限与自动复核排查

本页是权限适配器的故障排查参考，不要求角色采用自动批准模式。

- `agent_status` 就绪不代表权限可用。命令反复失败或等待审批时，检查实际进程参数和平台配置。
- `apt_pane_auto_mode <pane>` 可辅助识别已知参数；rc=0 自动、rc=1 非自动、rc=2 无法判断。argv 不能覆盖用户配置时应以实际配置为准。
- 自动复核服务可能超时或限流，表面上是脚本失败。应区分脚本退出码、审批结果和服务错误，保留原始输出。
- `auto-review-model.sh` 是可选健康检查；本地或自定义复核端点通过项目环境配置，不硬编码到角色技能。
- 权限不足时报告具体能力缺口，由用户选择调整环境或授权。不得在未获工作仓授权时默认开启跳过权限、危险沙箱或全量网络/文件访问；契约 `harness_authorizations` 已登记自动档的 harness 仍受角色财产边界约束。
- 修改权限后重跑失败的最小命令，再恢复任务；不要用重复发送或嵌套代理掩盖问题。

## 角色权限面：落点与实测

**一律项目级**（契约 `enforcement_scope: project`）：权限随项目走，不污染用户全局配置；用户级只放第三方**技能**。

`install-skills.sh` 按契约 `role_denied_commands` / `harness_permission_files` 渲染进目标项目：

| harness | 项目级载具 | 内容 | 实测 |
|---|---|---|---|
| codebuddy | `.codebuddy/settings.json` | `permissions.deny`（并集） | ✅ 引擎拒绝：`git push` 报 deny rule，`git status` 照常 |
| codebuddy | `.apt/role-settings/<role>.json` | 每角色一份，派发时 `--settings` 指定 | ✅（同 deny 语法） |
| claudecode | `.claude/settings.json` | `permissions.deny` | ✅ 引擎拒绝 |
| pi-coding-agent | `.pi/agents/<role>.md` | `tools:` / `skills:` 白名单（不列=看不见） | ✅（命令级 deny 表达不了，见 [`../harness/pi-coding-agent.md`](../harness/pi-coding-agent.md)） |
| codex | —（沙箱与审批是 CLI/profile 级） | 无项目级载具 | 未验证 |
| opencode2 | `opencode.json`（permission 概念） | — | 未验证 |
| hermes | —（审批在 profile） | 无项目级载具 | 未验证 |

派发 Agent 时的参数（`--tools` / `--disallowedTools`）由契约生成，见 [`../harness/codebuddy.md`](../harness/codebuddy.md) 的生成块。
自证：`bash tests/test_project_permissions.sh`（含「用户级未被写入」断言）。
