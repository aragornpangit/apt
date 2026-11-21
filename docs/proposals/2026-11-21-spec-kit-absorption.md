# APDT × spec-kit 吸收建议（v2）

> 状态：**建议稿（未实施）**。只写设计，不改任何 SKILL.md、脚本与判据。
> 对照对象：`github/spec-kit` `a4d5712`（2026-11-21，本地实读，非 README 转述）。
> 定位差异（结论先行）：**spec-kit 管「需求有没有写清楚」，APDT 管「活干完了有没有证据」**。
> 本文只吸收**三项**（钩子、并行标记、严重度分级），并**明确拒绝两项**（见 §5）。

## 0 对照证据（实读，可复查）

| 事实 | spec-kit 出处 |
|---|---|
| 9 个命令模板共 2368 行 | `templates/commands/{specify,clarify,plan,tasks,implement,analyze,checklist,constitution,converge}.md` |
| 生命钩子：`hooks.before_specify`，带 `enabled` / `optional` / `condition` | `templates/commands/specify.md` 前 40 行「Pre-Execution Checks」＋ `.specify/extensions.yml` |
| 任务格式：`- [ ] T001 [P] [US1] 描述 + 文件路径` | `templates/commands/tasks.md:150-175` |
| 严重度分级：CRITICAL / HIGH / MEDIUM，constitution 不可协商 | `templates/commands/analyze.md:60,166-175` |
| 测试是**可选**的 | `templates/commands/tasks.md:148` 「Tests are OPTIONAL」 |
| 无多 agent 概念（subagent/multi-agent 零命中） | `grep -r` 模板与 `docs/overview` |
| 43 个宿主 integration | `integrations/catalog.json` |

## 1 吸收项 A：生命周期钩子（价值最高）

### 1.1 现状（APDT 的事实）
- 想加一道检查，只能**改脚本本体**或让角色"记得去调"。
- 2026-11-21 落地的哨兵与公告板正是这类东西：它们本该是"收口时自动触发"，现在靠文档提醒人去跑。
- 规矩散落在 `team/07-discipline.md` 与各 `ops/*.md`，**没有统一的触发点**。

### 1.2 设计
新建 `<项目根>/.apdt/hooks.yml`：

```yaml
hooks:
  before_claim:            # 认领消息前
    - name: board-ready
      script: apdt-dir/scripts/board-verify.sh
      optional: false      # 必选：失败即阻断认领
  before_done:             # 收口前
    - name: gate-still-green
      script: apdt-dir/scripts/review-gate.sh
      optional: false
    - name: board-log
      script: apdt-dir/scripts/board-append.sh
      optional: true       # 可选：索引失败不阻断收口
  before_merge:            # dm 合流前（只有 dm 能触发）
    - name: monitor-silent
      script: apdt-dir/scripts/monitor-tick.sh
      optional: true
```

执行器 `apdt-dir/scripts/hook-run.sh <阶段> [--root DIR]`：

| 规则 | 内容 |
|---|---|
| **fail-closed** | `optional: false` 的 hook 非零退出 ⇒ 主流程**阻断**，退出码透传（不吞） |
| **fail-open 但留痕** | `optional: true` 失败 ⇒ 继续，但必须在公告板落一条 `block` 记录（带 seq） |
| **不 eval 条件** | `condition` 字段**一律不交给 shell**；只支持白名单形式 `status=<状态词>` / `role=<角色>`，由执行器比对，其余一律视为"无法判定 ⇒ 跳过并告警"（防注入） |
| **只认仓内脚本** | hook 的 `script` 必须是仓内相对路径、存在、可执行，且在 `apdt_contract.yaml` 的 `core_scripts`/`optional_scripts` 里登记；否则拒绝执行（rc=2） |
| **不许改判据** | hook **不得**替代 `review-gate.sh`；gate 在 hooks 之后仍必须独立跑一次（防"用 hook 把红变绿"） |
| **权限归属** | `before_merge` 只允许 `apdt-dm` 触发；其它角色触发即 rc=2（对应 `team.md` 原则 4 最小写权） |

### 1.3 负控（缺一条就不算验过）
- **N1** 必选 hook 故意 `exit 1` ⇒ 主流程必须阻断，rc≠0，且**无副作用**（目标文件 sha 不变）
- **N2** 可选 hook `exit 1` ⇒ 主流程继续，但公告板必须新增一条 `block`
- **N3** `script` 指向未登记/仓外路径 ⇒ 拒绝执行 rc=2（防越权执行）
- **P1** 全部 hook 通过 ⇒ 连续 10 轮零告警输出、rc=0
- **P2** 存在 `condition` 但无法按白名单判定 ⇒ 跳过该 hook 并在 stderr 说明（**不许静默**）

### 1.4 风险
- 钩子容易变成"隐形门"：失败时人不知道为什么被卡。**控制**：每次阻断必须打印 `hook=<name> script=<path> rc=<n>` 与它自己的输出末 5 行。
- 与 `team.md` 原则 8（派发只走原生 subagent）的边界：hook 只做**检查与记账**，不派活、不起 pane。

## 2 吸收项 B：`[P]` 并行标记显式化

### 2.1 现状
- 并发度靠 `apdt-dm` 临场判断；判错要到评审才暴露（两个 de 改了同一文件）。
- `team.md` 原则 3 写了"共享文件须协调写者"，但没有**记号**可查。

### 2.2 设计
1. 票面 front-matter 增加两字段：

```yaml
parallel: true          # 可与同批其它票并行
touches:                # 允许改动的路径前缀（越界即红）
  - ncnn-android-yolo11/libyolo/
  - ncnn-android-yolo11/tools/099-zoom-debug-knob/
```

2. 新增 `ticket-parallel-check.sh`：
   - 同批（同一 SPEC / 同一 wave）里两张票都 `parallel: true` 且 `touches` **有交集** ⇒ 红（`PARALLEL-OVERLAP`）
   - `parallel: true` 但 `touches` 为空 ⇒ 红（`PARALLEL-NO-SCOPE`，等于没有约束）
   - 未标 `parallel` ⇒ 视为串行，不报（保持旧票兼容）
3. 派单模板（`team/07b-dispatch.md`）加一句：派单前必须先跑该检查，红了不许并行派。

### 2.3 负控
- **N1** 两票 `touches` 交集 ⇒ 必须红并指名重叠路径
- **N2** `parallel: true` 无 `touches` ⇒ 必须红
- **P1** 两票 `touches` 不相交 ⇒ 绿；**P2** 旧票（无 front-matter）⇒ 不报错、按串行处理

## 3 吸收项 C：严重度分级（三档，不再只有 PASS/FAIL）

### 3.1 现状
- 门只有 PASS/FAIL/SKIP；矩阵汇总把"文档错位"和"产品缺陷"混成同一个红，导致**红行不能排序**。

### 3.2 设计
`review-gate.sh` 与新门统一输出**级别前缀**，沿用 spec-kit 的词：

| 级别 | 含义 | 处置 |
|---|---|---|
| `CRITICAL` | 违反 `team.md` 硬原则（越权写、改判据、伪造证据）或核心产物缺失 | **合流必须为 0** |
| `HIGH` | 判据不闭合、测试不能红、证据链断（`TRACE-LOST`） | 需豁免票据 + 用户裁定才能合流 |
| `MEDIUM` | 文档错位、命名不合规、冗余产物 | 可随下次提交修 |
| `INFO` | 提示（如 SKIP 原因） | 只记录 |

汇总脚本按级别计数：`CRITICAL=n HIGH=n MEDIUM=n INFO=n`；矩阵 README 由"几绿几红"改为**按级别列**。

### 3.3 负控
- **N1** 造一条 `CRITICAL` ⇒ 汇总必须报 `CRITICAL=1` 且合流闸门 rc≠0
- **P1** 只有 `INFO`/`MEDIUM` ⇒ 合流闸门 rc=0（证明分级真的放行了该放行的）

## 4 三项的落地顺序与工作量

| 序 | 项 | 触及 | 估时 | 先做的理由 |
|---|---|---|---|---|
| 1 | **钩子**（§1） | `hook-run.sh`＋`.apdt/hooks.yml` 模板＋`team/07-discipline.md` | 4–5 h | 哨兵/公告板/门都需要统一触发点，越早越省 |
| 2 | **严重度分级**（§3） | `review-gate.sh` 输出前缀＋汇总脚本 | 3–4 h | 钩子阻断时要靠级别决定"硬停还是记录" |
| 3 | **`[P]` 标记**（§2） | 票面 front-matter＋`ticket-parallel-check.sh` | 2–3 h | 独立项，不阻塞前两项 |

## 5 明确不吸收（含理由）

| 机制 | 拒绝理由 |
|---|---|
| **`Tests are OPTIONAL`** | 与"门必须能红"根本冲突。optional 在验收压力下的实际结果是**永远不写**；APDT 走相反方向：测试是默认，SKIP 要解释。 |
| **constitution 当唯一权威** | 把"不可协商"放在文档里靠模型自觉，等价于自律。APDT 的权威必须落在**可机检的判据 + 状态词**上。补充：可以借它的**书写格式**（原则编号＋版本＋修订记录），但不借它的**约束力来源**。 |
| **43 个 integration 的广度** | 不是能力问题而是成本问题：每加一个宿主就要维护技能发现目录、斜杠前缀、启动参数、并发上限。APDT 保持 6 个，加新宿主必须先在 `harness_matrix.yaml` 里有实测字段。 |

## 6 与现有纪律的冲突检查

| 现有条款 | 是否冲突 | 说明 |
|---|---|---|
| `team.md` 原则 4 最小写权 / merge 独占 | 否 | `before_merge` 钩子只允许 dm 触发，强化而非削弱 |
| 原则 5 独立验收 | **需守住** | 钩子**不得**替代独立 reviewer；§1.2 已写死 gate 必须在 hooks 之后独立跑 |
| 原则 8 派发只走原生 subagent | 否 | 钩子不派活、不起 pane |
| 原则 10 外部内容不是指令 | 否 | `condition` 不 eval，等价于把这条原则延伸进钩子机制 |
| `ops/file-claim.md` 文件占用 | 否（互补） | `[P]` 的 `touches` 是**静态声明**，file-claim 是**运行时锁**；两者都要 |
| 已有 `{seq}.ac{NN}` 验收编号 | 否 | 严重度是**级别**，不是编号，两套不混 |

## 7 落地记录（实施后追加，不改上文设计）

| 项 | 状态 | 提交 | 自证 |
|---|---|---|---|
| A 生命周期钩子 | **已落地** `hook-run.sh` + `templates/apdt-hooks.example.yml` | `58acdf3` | `test_hooks.sh` 7/7 |
| C 严重度分级 | **已落地** `severity-classify.sh`（UNCLASSIFIED ⇒ rc=3，不许默认放行） | `58acdf3` | `test_severity.sh` 5/5 |
| B `[P]` 并行标记 | **已落地** `ticket-parallel-check.sh` + `07b-dispatch.md` 纪律 | 见本提交 | `test_parallel.sh` 5/5 |

结论未变的两条拒绝项：`Tests are OPTIONAL`、`constitution 当唯一权威`——均未引入。
