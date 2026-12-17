# apt

**APT（A Product-team Toolkit，原名 APDT）—— 多角色软件交付技能包。**

Lean（默认）/ Standard 分 3 阶段：**定义**（DIR 确认 AC；默认由 DIR 直接落 SPEC，装 `--with pde` 时交 PDE 落盘）→ **实施**（DM 拆票，DE 一票一 commit、code-review 作者自检）→ **评审交付**（`apt-spec-reviewer` 独立评审、DM 合流与推送）。调研和设备执行是阶段内条件动作。工作流只认 [`apt-dir/team/06-workflow.md`](apt-dir/team/06-workflow.md)。

## 安装

```bash
npm install -g billion-context --prefix=~/.local
bash apt-dir/scripts/init-project.sh <项目根>                  # lean（默认）：dir/dm/am/de/tm/spec-reviewer；standard：dir/dm/de/spec-reviewer（设备轨再加 --with device）
bash apt-dir/scripts/install-skills.sh <项目根> --profile lite # 单 agent 小改快路径
bash apt-dir/scripts/install-skills.sh <项目根> --profile full # 完整角色集 + evidence
bash apt-dir/scripts/install-skills.sh <项目根> --profile standard --with pde
bash apt-dir/scripts/install-skills.sh <项目根> --profile standard --with device
bash apt-dir/scripts/init-project.sh <项目根> --skip-skills    # 只建目录，之后按需装
bash apt-dir/scripts/init-project.sh <项目根> --with-comms     # 可选：建 inbox/ 与 locks/（收件箱适配器）
```

四档（lite / lean / standard / full）与 `--with` 组合、harness/运行平台探测见 [`QUICKSTART.md`](QUICKSTART.md)。Lite 只装单 agent 技能与断言守卫；Lean（默认）删除 PDE/AE/TE，职责分别并入 DIR/AM/TM；Lean/Standard/Full 的安装默认软链，`--copy` 建副本。细节见 [`apt-dir/OPS.md`](apt-dir/OPS.md)。

## 检查

```bash
bash apt-dir/bin/apt verify <项目根>            # 全部门（默认）
bash apt-dir/bin/apt verify --verbose <项目根>  # 显示每个 OK 项
bash apt-dir/scripts/check-apt.sh <项目根>      # 兼容转发壳，等价 apt verify
```

结构事实由 `apt-dir/apt_contract.yaml` 与 `harness_matrix.yaml` 驱动；规则归属、门与产物契约见 [`DESIGN.md`](DESIGN.md)。仓库自检还跑负控与单测：`bash apt-dir/checks/run-negative.sh`、`python3 tests/run_suite.py --all`；快速/慢集成分层可分别用 `--fast` / `--slow`。

## 深度阅读

| 主题 | 正典 |
|---|---|
| 协作原则与回报协议 | [`apt-dir/team.md`](apt-dir/team.md) · [`apt-dir/team/03-comms.md`](apt-dir/team/03-comms.md) |
| 拓扑、写权、角色形态 | [`apt-dir/team/01-org.md`](apt-dir/team/01-org.md) |
| 3 阶段工作流 | [`apt-dir/team/06-workflow.md`](apt-dir/team/06-workflow.md) |
| 派单模板与平台适配 | [`apt-dir/team/07b-dispatch.md`](apt-dir/team/07b-dispatch.md) |
| 命名与目录 | [`apt-dir/team/04-naming.md`](apt-dir/team/04-naming.md) · [`apt-dir/team/05-dirs.md`](apt-dir/team/05-dirs.md) |
| 脚本清单与版本维护 | 契约 `core_scripts` / `optional_scripts` / `version_sources` · [`apt-dir/CHANGELOG.md`](apt-dir/CHANGELOG.md) |

契约是机器事实源；本文与深文档冲突时以契约和对应正典为准。

## 许可证

[MIT](LICENSE) © 2026 aragornpangit。第三方原文见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。
