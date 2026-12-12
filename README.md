# apt

**APT（A Product-team Toolkit，原名 APDT）—— 多角色软件交付技能包。**

默认 3 阶段：DIR 定义 AC → DM 拆票 → DE 实现 → reviewer 逐票判词 → DM 按 SPEC 交付；SPEC、调研、设备执行按需插入。角色职责见 [`apt-dir/team/01-org.md`](apt-dir/team/01-org.md) 与各角色 `SKILL.md`，工作流只认 [`apt-dir/team/06-workflow.md`](apt-dir/team/06-workflow.md)。

## 安装

```bash
npm install -g billion-context --prefix=~/.local
bash apt-dir/scripts/init-project.sh <项目根>                  # standard：dir/dm/tm/de/reviewer
bash apt-dir/scripts/install-skills.sh <项目根> --profile full # 完整角色集 + TE + evidence
bash apt-dir/scripts/install-skills.sh <项目根> --profile standard --with pde
bash apt-dir/scripts/init-project.sh <项目根> --skip-skills    # 只建目录，之后按需装
```

两档与 `--with` 组合、harness/运行平台探测见 [`QUICKSTART.md`](QUICKSTART.md)。安装默认软链，`--copy` 建副本；产物目录由 `init-project.sh` 建。安装末尾只跑契约 `runtime_ids` 声明的秒级开工门。细节见 [`apt-dir/OPS.md`](apt-dir/OPS.md)。

## 检查

```bash
bash apt-dir/bin/apt verify <项目根>            # 全部门（默认）
bash apt-dir/bin/apt verify --verbose <项目根>  # 显示每个 OK 项
bash apt-dir/scripts/check-apt.sh <项目根>      # 兼容转发壳，等价 apt verify
```

结构事实由 `apt-dir/apt_contract.yaml` 与 `harness_matrix.yaml` 驱动；规则归属、门与产物契约见 [`DESIGN.md`](DESIGN.md)。仓库自检还跑负控与单测：`bash apt-dir/checks/run-negative.sh`、`python3 -m unittest discover -s tests`。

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
