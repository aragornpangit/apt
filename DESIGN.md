# APT 设计

> 本文只写设计立场、分层、角色形态、产物契约与门架构。现状事实以 `apt-dir/apt_contract.yaml` 和 `apt-dir/team/` 为准；状态看板在 BACKLOG / CHANGELOG，工作流在 [`team/06-workflow.md`](apt-dir/team/06-workflow.md)，角色职责在 [`team/01-org.md`](apt-dir/team/01-org.md) 与各 `SKILL.md`。

## 0. 三条设计立场

1. **AI 团队的瓶颈是上下文与证据，不是文档产量。** 能被机器判的规则一旦只写在散文里，就会漂移。
2. **契约 ⊃ 门 ⊃ 文档。** 规则只有三种合法归属：契约里可机读、门里可执行、或纯解释性文字；解释性文字不得是唯一载体。
3. **产物 = 接口。** 交付边界由产物定义，产物由 schema 定义，schema 由门校验；没有可重放证据的产物视为未完成。

## 1. 分层

```text
契约层  apt_contract.yaml            谁能做什么、产物落哪、阈值多少（唯一事实源）
门层    checks/<id>.sh + registry.yaml  把契约变成可执行判定 + 负控
角色层  角色 × SKILL.md + 条件加载文档    只装当前阶段需要的上下文
适配层  harness_matrix.yaml + ops/      平台差异只在这两层出现
```

上层不得推翻下层；下层不得复制上层的规则文本，只能引用 id。

## 2. 角色形态

形态由「是否持有跨任务状态」决定：DIR 持授权、DM 持 merge/push 权与集成 worktree、AM 持调研线编排、TM 持测试线编排（且需派 TE），故常驻 pane；PDE / DE / AE / TE / apt-spec-reviewer 是单任务子代理，派发即生、只回报派发者、结束即回收。完整拓扑、派发边与写权表见 [`team/01-org.md`](apt-dir/team/01-org.md)，派发机制见 [`team/07b-dispatch.md`](apt-dir/team/07b-dispatch.md)。

四个档位共用同一套安装选择，不占流程节点：`lite` 只装单 agent 技能与断言守卫；`lean`（DIR / DM / AM / DE / TM / apt-spec-reviewer）是默认面，删除 PDE/AE/TE，职责并入 DIR（落 SPEC）、AM（自扫渠道）、TM（自执行采集）；`standard`（DIR / DM / DE / apt-spec-reviewer）是四核心薄路径，`profile_addons` 允许叠加 `pde/am/ae/research/device`（device = TM+TE）；`full` 是完整角色集。Lean/Standard/Full 的执行路径只有一条：`定义 → 实施 → 评审交付` 3 阶段，调研、readiness、设备执行都是阶段内条件动作；Lean/Standard 默认无 PDE 时 SPEC 由 DIR 用 `to-spec` 直接落盘（`standard_spec_owner: apt-dir`），纯软件轨 AC 由 DIR 凭逐票判词与合流后门直接签收（不需 TM 报告）。

工作颗粒固定为 `{seq}.ac{NN}` / SPEC / ticket：AC 是验收原子，SPEC 是产品目标也是集成、全量测试、合流、push 与回滚的粒度，ticket 是实现判词颗粒。同一 SPEC 下全部 ticket 构成评审集合，由未参与实现的 `apt-spec-reviewer` 逐票判词（初判 fresh context，返工重判复用原 session 并另存判词）；交付粒度是 SPEC，不是单票。角色主责颗粒与判词口径见 [`team/01-org.md`](apt-dir/team/01-org.md) 与角色 `SKILL.md`。

## 3. 产物契约

产物类型以 `apt-dir/artifacts/*.schema.yaml` 与契约 `naming_contract` / `workflow_contract` 为准；权威写者与必备证据块见 [`team/01-org.md`](apt-dir/team/01-org.md) 的写权表。schema 字段分三类：**标识**（seq / version / 上级引用）、**内容**（业务字段）、**证据**（`cmd` / `exit` / `sha`）。已落地的门按对应 schema 校验必填并重放可执行证据；尚未落地的产物类型按 `harness/BACKLOG.md` D1 记为结构化校验债务。产物位置按项目约定（见 `team/05-dirs.md`），schema 只管形状不管路径。

## 4. 门架构

```text
apt-dir/checks/registry.yaml          id → 描述 / 级别 / 适用对象 / 负控样本
apt-dir/checks/<NN>-<id>-<slug>.sh    一道门一个文件
apt-dir/scripts/check-apt.sh          兼容转发壳（唯一实现 bin/apt）
apt-dir/checks/run-negative.sh        负控独立入口
```

每个 check 必须声明 `negative`：注入违规样本必须变红；无负控视为未实现。`block` 级变红即阻断，`warn` 必须在 registry 写明理由。新增 check 须同 PR 附负控运行记录。`check-apt.sh` 退出码 `0`=PASS / `1`=FAIL / `4`=INCONCLUSIVE；`4` 表示一段可执行检查都没真跑过，不得据此判 PASS。门禁类脚本的 `2` / `3` / `5` 以契约 `exit_codes` 为准。

## 5. 上下文经济

预算分两层：`skill_budgets`（SKILL.md 字节）与 `closure_budgets`（must-read 行数，按 pane / 子代理两档设上限）。数值只读契约，实测读数用 `check-closure.sh --verbose`。`skill_budgets` 只允许「删同等额度才可上调」；闭包按 must-read / on-demand 两档统计，纯路径提及不计入 must-read 但须被门识别为 on-demand。常驻 pane 超标靠**条件加载**解决，不靠调大预算。

## 6. 证据经济

每个产物的可重放块是命令 + 退出码 + SHA 三元组，门重放一次并记录；报告口径为「结论 + 证据路径/SHA + 残余」。测试按阶梯：DE 跑受影响测试 + 一条关键回归，`apt-spec-reviewer` 跑静态门 + 票面/影响面测试，每个 SPEC 在其 integration 分支上只跑一次完整套件。只有 exact `tree SHA + command + tool versions + config hash` 的成功结果可复用；失败、override、INCONCLUSIVE 与工具/config 漂移不得命中。评审按风险分层：票级独立评审始终必需，跨票架构 / 共享契约 / 高风险 SPEC 再加一次 SPEC 级终审。

## 7. 演进规则

契约 `version` 单调递增；破坏性变更须带迁移脚本。预算上调须在同 PR 给出「删掉/下沉了什么」。CHANGELOG 只记「为什么变」，不重述 diff。不引入外部 tracker / 数据库：事实源仍是 git + artifacts；不为「看起来工程化」增加文档数量，也不把流程细节塞回 SKILL.md。被拒机制与理由见 [`team/09-check.md`](apt-dir/team/09-check.md) 之外的历史记录（CHANGELOG / BACKLOG），本文不复述。
