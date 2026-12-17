---
name: apt-lite
version: 9.7.0
description: 单 agent 快速档。何时使用：单人、小改动（≤5 文件）直接实现并验证，不需要多角色与流程时。边界：不做 SPEC/工单/交接件/多角色编排；不默认 push。
---

# 轻量开发（apt-lite）

一个 agent 完成「澄清 → 实现 → 验证 → 提交」。没有角色、工单、公告板、交接件。

## 三步

1. **澄清 + 计划**：目标、边界、验收、要改的文件，≤10 行；写进 `docs/dev/plan.md` 或 commit 说明。
2. **实现**：TDD 三律 —— 先写会红的测试并跑红 → 最小实现转绿 → 绿后自审 diff 与覆盖；遵守项目现有风格与测试方式。
3. **验证 + 提交**：
   - 跑受影响测试 + 一条关键回归；红绿必须真实发生，不跳过、不删断言。
   - 脚本路径：项目根用 `apt-dir/scripts/…`；worktree 内用 `$APT_SCRIPTS/…` 绝对路径。
   - 有基线时跑 `bash apt-dir/scripts/assert-guard.sh --base <base> --head HEAD`：rc=0 才算守住；rc=1 断言被净放松、rc=2 用法错（判据没跑成），都不得当通过。
   - 项目另装了完整 apt 时，可加跑 `bash apt-dir/bin/apt verify <项目根>` 全量门；lite 安装面不含 checks，故不强制。
   - `git commit` 到功能分支，显式列出改动路径；push 需用户明确授权，不 force push、不改共享分支。

## 不做

- 不建 SPEC/ticket/issue/handoff/board，不派子代理，不起 pane。
- 不 merge/push 他人分支，不覆盖他人改动，不改断言迁就实现。
- 超过 5 文件、跨模块、公共 API/数据迁移：升级到 Lean（默认：DIR/DM/AM/DE/TM/apt-spec-reviewer）或 Standard（DIR/DM/DE/apt-spec-reviewer；设备轨加 `--with device`）。

## 失败处置

- 测试红：修到绿，不加 `skip`/`xfail`。
- 判据没跑成（缺命令/缺基线/用法错）：补条件重跑或标未完成，不当通过。
- 需要独立复核：另开会话/人跑同一门，不引入角色编排。
