# 纪律进阶（按需）

> 本页是 [`07-discipline.md`](07-discipline.md) 的按需展开：生命周期钩子、严重度分级、superpowers 同构判据。
> 只有要配置钩子、读门的分级输出、或 claudecode 装了 superpowers 时才读；日常开工不加载本页。

## 与 superpowers 方法论的同构判据（apt 自带）

下列判据与 superpowers 核心原则同构，已内建在本纪律里，**不依赖任何外部 plugin**；仅 claudecode 装了 superpowers 时才按 [`../ops/optional-skills.md`](../ops/optional-skills.md) 追加点名对应技能。

- **先找根因再改**（`systematic-debugging`）：bug / 回归先定位根因，不做症状修补。
- **先探测已有隔离**（`using-git-worktrees`）：进入工作区先看现成隔离，不与 harness 既有机制对抗。
- **独立上下文精确派发**（`dispatching-parallel-agents`）：子代理只收本单元必需的指令与上下文，不继承派发会话历史。
- 上述三条与 [`07-discipline.md`](07-discipline.md)「并行与派发」第 1 条、本节第 3 条共同构成 apt 的方法论底座；外部技能只是该底座在某 harness 上的可选实现，缺席时用本节判据继续工作。

## 生命周期钩子（把"记得跑"变成"到点必跑"）

检查散落在各处、靠人记着跑，等于没有检查。项目根放 `.apt/hooks.yml`（模板见
`apt-dir/templates/apt-hooks.example.yml`），四个阶段由 `hook-run.sh` 统一执行：

| 阶段 | 什么时候跑 | 典型钩子 |
|---|---|---|
| `before_claim` | 认领消息前 | 公告板连续性、环境自检 |
| `before_done` | 收口前 | `review-gate.sh`、公告板记账 |
| `before_merge` | dm 合流前（**只归 dm**） | 哨兵静默检查、合流前置 |
| `after_review` | 独立评审后 | 严重度汇总、证据归档 |

纪律：

- **必选钩子（`optional: false`）失败 = 阻断**，退出码透传，不许吞。
- **可选钩子失败 = 继续，但必须落一条 `block` 到公告板**；否则它等于没装。
- **`condition` 不交给 shell**：只认 `role=` / `status=`，其余"无法判定 ⇒ 跳过并告警"。
- **钩子不许替代 `review-gate.sh`**：gate 必须在钩子之后独立跑一次——防"用钩子把红变绿"。
- **只执行仓内脚本**：`.apt/hooks/*` 属项目自带件；引用技能仓脚本必须已在契约登记，否则 rc=2。

## 严重度分级（不再只有 PASS/FAIL）

门输出交给 `severity-classify.sh` 分四档，**合流闸门只看 CRITICAL**：

| 级别 | 含义 | 处置 |
|---|---|---|
| `CRITICAL` | 越权写、改判据、伪造、证据链断（`TRACE-LOST`） | 合流必须为 0 |
| `HIGH` | 判据不闭合、不能红、strict 下的证据缺口 | 需豁免票据 + 用户裁定 |
| `MEDIUM` | 文档错位、命名、未登记、超预算 | 可随下次提交修 |
| `INFO` | PASS/SKIP 原因 | 只记录 |

**无法归类的行记 `UNCLASSIFIED` 并 rc=3**——不许默默算成 INFO，否则等于"看不出来的一律放行"。

### 接线状态（2026-11-21）

- **已接线**：`msg-take.sh` 认领前跑 `before_claim`；`msg-done.sh` 收口前跑 `before_done`。
  必选钩子失败 ⇒ 认领/收口**都不发生**（消息留在原处，可重试），退出码透传。
- **未配置 `.apt/hooks.yml` ⇒ rc=0，行为与旧版完全一致**（兼容优先，旧项目不装也照常跑）。
- `before_merge` / `after_review` 仍由 `apt-dm` 显式调用——合流是独占动作，不做隐式触发。

### 门的严重度（review-gate 输出）

| 输出标记 | 含义 | 是否阻断 |
|---|---|---|
| `[CRITICAL]` | 真实失败（该跑跑了且没过） | 是（GATE FAIL） |
| `[HIGH]` | strict 下的 SKIP：证据缺口（该跑没跑成） | 是（strict 判 FAIL，但可与真实失败区分） |
| `[INFO]` | PASS / 非 strict 的 SKIP / N/A | 否 |

每份门输出末尾有 `SEVERITY CRITICAL=n HIGH=n MEDIUM=0 INFO=n`；`--json` 里是 `severity` 段。
**分级只增加信息，不改判定口径**——退出码与 GATE PASS/FAIL 的语义一字未动（有自证钉住）。

### 项目级门配置 `.apt/gate.yml`

工具缺失不该靠"记得加参数"来绕过——那是会忘的。把豁免写进项目、进 git：

```yaml
allow_skip: [typecheck, lint]   # 只对这些段的 SKIP 生效
# strict: false                 # 整门放宽（等价 --no-strict，能不用就不用）
```

| 规则 | 说明 |
|---|---|
| 优先级 | **命令行 > 项目配置 > 内置默认（strict）**；`--strict` 可覆盖文件里的 `strict: false` |
| 作用域 | `allow_skip` **只放过 SKIP**；该段真的 FAIL 仍是 `[CRITICAL]` + `GATE FAIL` |
| 可审计 | 每次跑门会打印 `CONFIG <路径>（strict=…，allow_skip=…）`，被豁免的段在 note 里留痕 |
| 拼错即报错 | 未知键（如 `strcit`）或未知段名 ⇒ **rc=2**，不许静默把门关掉 |

模板：`apt-dir/templates/apt-gate.example.yml`。
