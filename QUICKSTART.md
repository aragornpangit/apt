# apt 快速上手：Lite / Lean / Standard / Full

默认 Lean 薄路径（6 角色，删除 PDE/AE/TE：DIR 落 SPEC、AM 自扫渠道、TM 自执行采集）：定义 → 实施 → 评审交付。SPEC 默认由 DIR 直接落盘（装 `--with pde` 时交 PDE）；调研、issue、handoff、board 按需启用。档位见 [`README.md`](README.md)；工作流正典见 [`apt-dir/team/06-workflow.md`](apt-dir/team/06-workflow.md)。

## 1. 装

```bash
npm install -g billion-context --prefix=~/.local
bash apt-dir/scripts/init-project.sh <项目根>                  # Lean（默认）：dir/dm/am/de/tm/spec-reviewer
bash apt-dir/scripts/install-skills.sh <项目根> --profile lite # 单 agent、小改动
bash apt-dir/scripts/init-project.sh <项目根> --skip-skills    # Full：先建目录
bash apt-dir/scripts/install-skills.sh <项目根> --profile full # 或 --profile standard --with pde
bash apt-dir/scripts/install-skills.sh --user --harness all    # 可选：用户级发现根
bash apt-dir/scripts/init-project.sh <项目根> --with-comms     # 可选：收件箱/locks（默认不建）
```

## 2. 跑

1. **定义**：DIR 确认目标、范围外与 AC；小改动把 AC 写进 ticket，完整需求先落 `docs/pd/acceptance/` 交用户确认。
2. **实施**：DM 用 `to-tickets` 拆票、建 worktree；DE 一票一 commit，`code-review` 仅作作者自检；同一 SPEC 下全部票构成评审集合。
3. **评审与交付**：DM 派未参与实现的 `apt-spec-reviewer`（初判 fresh context；返工重判优先复用原 session，判词另存不覆盖）逐票独立判词；全票 PASS 后执行 merge → 合流后重跑门（`apt verify --full`，消费仓无项目脚本时只跑全部门）→ push。命中契约 `final_review.triggers` 时，在 merge 前条件增加一次 SPEC 级终审。


## 3. 查

```bash
bash apt-dir/bin/apt verify .             # 全部门（默认；改契约/矩阵/脚本时跑）
bash apt-dir/bin/apt verify --runtime .   # 只跑开工门（日常快循环）
bash apt-dir/bin/apt verify --full .      # 全部门 + 单测 + 负控（合流前；消费仓跑 .apt/project-verify.sh）
bash apt-dir/scripts/check-apt.sh .       # 兼容入口（等价 apt verify）；apt help 看其余子命令
```


## 4. 档位选择

| 需要 | 选择 |
|---|---|
| 单人、小改动（≤5 文件），不需要多角色流程 | Lite |
| 默认多角色交付（含调研与测试执行） | Lean（默认，6 角色，无 PDE/AE/TE） |
| 多票、跨模块、需要独立复核但不想常驻 AM/TM | Standard（4 核心） |
| SPEC 由 PDE 落盘、调研、PDE 草案 | Standard `--with pde` 或 `--with research` |
| 设备/性能执行与长时采集 | Standard `--with device`（TM/TE）或 Full |

`--with` 可组合：`pde` / `am` / `ae` / `research`（AM+AE）/ `device`（TM+TE）。无 `tm` / `te` 独立 add-on；Standard 只含 DIR/DM/DE/apt-spec-reviewer 四个核心角色；Lean 为默认六角色（dir/dm/am/de/tm/spec-reviewer），删除 PDE/AE/TE，职责并入 DIR/AM/TM，拒绝会重新引入这三个角色的 add-on（改用 `--profile standard/full`）。角色职责与判词只在各 `SKILL.md` 与 [`apt-dir/team/01-org.md`](apt-dir/team/01-org.md)。

## 5. 读什么

- 协作与回报协议：[`apt-dir/team.md`](apt-dir/team.md) · [`apt-dir/team/03-comms.md`](apt-dir/team/03-comms.md)
- 派单模板与平台适配：[`apt-dir/team/07b-dispatch.md`](apt-dir/team/07b-dispatch.md)
- 命名与契约：[`apt-dir/team/04-naming.md`](apt-dir/team/04-naming.md) · [`apt-dir/apt_contract.yaml`](apt-dir/apt_contract.yaml)
