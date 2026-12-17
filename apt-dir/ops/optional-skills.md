# 可选：第三方技能与 MCP 点名表

项目启用本适配器后才读取；通用工具口径见 [`../team/03-comms.md`](../team/03-comms.md)。本表约束**派发者**，不改写角色 `SKILL.md`：派发对应角色时，必须在 prompt 中按名写出下表技能/MCP。B 增强版另行把「必用技能 + 降级」写进每个角色 `SKILL.md` 并由 A6f 机检复核，两处不冲突：本表管派发点名，SKILL.md 管角色自带要求。

| 角色技能 | 派发者点名 / 角色使用 | 用途 |
|---|---|---|
| `apt-dir` | `grilling`（需要澄清时必用；`grill-me`、`grill-with-docs` 按需；`handoff` 仅用户显式触发） | 需求问穿、方案与文档交叉拷问、同角色跨 session 续接 |
| `apt-pde` | `to-spec` | SPEC 落笔 |
| `apt-dm` | `to-tickets`、`implement-spec`（`handoff` 仅用户显式触发） | 评估输入并拆成多张 ticket；`implement-spec` 在 to-tickets 之后按 task graph / frontier 编排整份 SPEC 的派活（merge/push 仍归 DM）；上下文将满时由同角色在后续 session 续接 |
| `apt-de` | `implement`、`tdd`、`code-review` | `implement` 单票完整闭环（内部调 `tdd` 红绿 + 末尾 `code-review` 作作者自检 + commit）；`tdd` 下位必用，红绿循环不得跳过；作者自检 rc/证据随票面回报，不写权威判词 |
| `apt-spec-reviewer` | 无必用（`handoff` 仅用户显式触发） | 按 SPEC 逐票独立评审、核验证据与门读数并写 `docs/dev/reviews/` 权威判词（`PASS/FAIL/INCONCLUSIVE`） |
| `apt-ae` | `research` | 按渠道一手取证、证据分级；领域工具按任务选择，不可用时标 `[SKILL_UNAVAILABLE]` 并采用可验证替代方法 |
| `apt-tm` | 无必用（`handoff` 仅在用户显式触发同角色跨 session 时使用） | readiness matrix、设备矩阵、纵向交付链、测试计划与报告 |
| `apt-te` | 无第三方必用（TM/TE 随 device 附加件或 Full 安装；lean 档删除 TE，由 TM 直接执行采集） | 按 READY 计划执行，给 testplan `PASS/FAIL/INCONCLUSIVE` 判词 |
| `apt-am` | 无必用（`handoff` 仅用户显式触发） | 拆调研任务、复核与汇总整合；同角色跨 session 续接 |

角色→技能的机器可读映射在契约 `third_party_skills.role_skills`（A6f 正向机检从此读，不写死在脚本里）。技能名与上游 mattpocock/skills 目录名一致；上游无 `to-prd`，SPEC 由 `apt-pde` 用 `to-spec` 落盘；Lean/Standard 默认档（未装 PDE）由 DIR 用 `to-spec` 直接落盘（`standard_spec_owner`）；lean 无 AE 时 AM 亲自扫描渠道。

## 仓内 vendored 技能

2026-11-19~2026-12-14 曾有 REA 配套技能 `reverse-engineer-anything/` 随仓分发（full 档，服务 `apt-ae` 的离线回退）。**2026-12-14 用户裁定彻底解耦 REA**：该目录、契约 `third_party_skills.vendored` 条目、`mcp_channels` 登记、安装链与门/测试引用均已移除；`apt-ae` 只保留 `research`（见 `apt-dir/CHANGELOG.md`）。契约 `vendored` 保留空表作为将来同类技能的登记位，A6m 门同时承担「禁止 REA 回流」护栏。

## Android 项目条件依赖（DM / DE）

只有 Android 项目启用。这两个角色开工前须确认 `android-cli`、Android skills 集合和 platform-tools；非 Android 项目不安装、不阻塞。

```bash
# 获取 Android 官方技能仓（也可由维护者集中准备）
gh repo clone android/skills
# 在克隆目录按上游说明把全部技能安装到目标 Android 项目
android skills add --all --project=<Android项目根>
# platform-tools 从官方页下载并配置 PATH 后验证
adb --version
```

- 来源：`https://github.com/android/skills`；真实技能 `android-cli` 位于 `devtools/android-cli/`。`android-skills` 是技能集合/插件名，**不存在名为 `android-skill` 的统一目录**。
- platform-tools 官方下载：`https://developer.android.com/tools/releases/platform-tools`；`adb` 不可用标 `[SKILL_UNAVAILABLE]` 并沿 DM 回报线协调安装。
