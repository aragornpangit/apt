# harness 差异：claudecode

共性见 [`COMMON.md`](COMMON.md)，机器事实见 [`../harness_matrix.yaml`](../harness_matrix.yaml)。

- 项目技能目录为 `.claude/skills/`，用户级为 `~/.claude/skills/`；OpenCode 不使用该目录。
- 技能调用为 `/<技能名>`；无法调起时读取技能文件路径。
- 子代理使用平台原生机制，派发字段见 [`../team/07b-dispatch.md`](../team/07b-dispatch.md)。
- 启动档为 yolo：`claude --dangerously-skip-permissions`（启动屏显示 `bypass permissions on`）。首次进入新目录仍会问一次是否信任该文件夹，信任后不再逐次审批。
- **子代理继承父会话权限档**（Claude Code 实测 2.1.330）：父会话在 `bypassPermissions` 时，子代理同档（其自身 `permissionMode` 被忽略）；父会话在 `default` / `dontAsk` 时，子代理才用自身 `permissionMode`，且请求 `bypassPermissions` 会被父档覆盖。⇒ 只要主会话在 yolo，APT 派出的 DE / AE / reviewer / TE / PDE 子代理自动在 yolo，不需要额外配置。
- 若主会话不是 yolo（如用户手开 `claude` 而未带参数），需在 `~/.claude/settings.json` 写 `"permissions": {"defaultMode": "bypassPermissions"}`，否则子代理会退回 `default` 逐次审批。用户配置可能使实际权限与 argv 不一致，判断失败时以实际配置为准。
- 并发能力和环境变量以矩阵为准；上限不是并行目标。
