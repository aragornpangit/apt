## IR-0 前置协议（先于任何判据执行）

### IR-0a 判据变更协议

**判据只由 DIR 改。** 你觉得判据有问题时：

1. 按原判据跑出 A，原样贴读数（不许先修再跑）；
2. 另跑 B，显式标 `PROPOSED-CRITERION: <为什么怀疑>`；
3. A 与 B 并列写，不得用 B 替换 A、不得只报 B。

**为什么**：判据定义「什么算完成」；执行者改判据 = 自己出题自己判卷。

### IR-0b 评审真值

唯一真值 = 本票的 review verdict 文件（`docs/dev/reviews/{seq}.tck{NN}.review-*.yaml`，
schema 见 `apt-dir/artifacts/review.schema.yaml`）。摘要、消息、commit message 里的
「PASS」都不是合并依据；转 DONE 前由 A21 机检判词齐备且 candidate_commit 与票面一致。

---

# 评审快速清单（按主语言取对应段）

每行格式：**规则 → 可执行判据**。工具能判的以退出码为准；项目规范优先，冲突写进结论。

## Python（ruff / mypy 配置为准）
- 4 空格、无 tab → `ruff` W191/E101；行宽 → E501
- import 排序 → I001；命名 → N801-N806；`is None` → E711/E712
- 无未用 import/变量 → F401/F841；禁裸 except → E722；禁可变默认 → B006
- 类型 → `mypy` / `pyright`

## Java（checkstyle + javac）
- 2 空格、行宽 100 → Indentation/LineLength；大括号 K&R → LeftCurly/RightCurly
- 禁通配/未用 import → AvoidStarImport/UnusedImports；命名 → TypeName/MethodName/ConstantName
- 公开 API Javadoc → JavadocMethod；告警 → `javac -Xlint:all` / `spotbugs`

## JavaScript（eslint）
- 2 空格、单引号、分号 → indent/quotes/semi；禁 var → no-var/prefer-const
- 严格相等 → eqeqeq；无未用变量 → no-unused-vars；浅拷贝 → prefer-object-spread
- 命令 → `npx eslint .`

## TypeScript（tsc + typescript-eslint）
- 禁 any → no-explicit-any；公开 API 显式返回类型 → explicit-module-boundary-types
- 禁 `@ts-ignore`；抑制须 `@ts-expect-error` + 原因 → ban-ts-comment
- 命令 → `npx tsc --noEmit`，再 `npx eslint .`

## C++（clang-format / clang-tidy）
- 行宽 80、缩进按 `.clang-format` → `clang-format --dry-run --Werror`
- 命名类型 UpperCamel / 变量 snake_case；禁头文件 `using namespace`
- 用 `nullptr`、能 const 就 const；告警 → `-Wall -Wextra`、`clang-tidy`

---

# 判词输入三件套（IR-1a~1g，已自动化）

**一条命令跑完**：`bash "$APT_SCRIPTS/review-verify.sh" --root <项目根>`（输出只列失败项 + 通过计数）。
门读数配套：`bash "$APT_SCRIPTS/check-apt.sh" --root <项目根>`（静态门）；自审产物必含逐条 cmd 与 rc。
两者都通过才写 PASS；任一 FAIL 只能写 TRACE-LOST / INCONCLUSIVE。
独立评审对已带 `cmd`+`rc` 且全绿的 DE `gate_readings` 不重复跑同一静态门，只抽核证据路径；缺失、失败或低成本项才复核。

| 项 | 机检内容（实现见 `apt-dir/scripts/review-verify.sh`） |
|---|---|
| IR-1a | candidate_commit 可达：`git cat-file -t` + `git merge-base --is-ancestor` 两条都要过 |
| IR-1b | 交付区间非空：`git rev-list --count <base>..HEAD` > 0；**仅 `review-verify.sh --base REF` 时执行，A22 门链不覆盖**，需 DE 手动带 `--base` 跑 |
| IR-1c | 门读数带命令：`gate_readings` 每条都含 `cmd` + `rc`，rc 显式取、不接管道 |
| IR-1d | 证据路径存在：逐 AC 判词的 `evidence` 指向真实文件（替代已退役的 selfproof 工具） |
| IR-1e | 集合护栏：票面每个 acNN 都有判词；`finding_trace` 三列齐备；短 sha 不与全长混比 |
| IR-1e2 | 基线落后：`git rev-list --count HEAD..master` 为 0；>0 须先 rebase 再判 PASS |
| IR-1f | 否定式结论：范围必须覆盖结论范围；范围不足写限定版，不给全称结论 |
| IR-1g | 门给正反两态证据：结论 PASS ⇒ 全部 rc=0；FAIL/INCONCLUSIVE ⇒ 至少一条 rc≠0 |

**为什么自动化**：曾经判词写着漂亮的读数，输入 commit 却全部 `fatal: Not a valid object name`；
结论清楚但无支撑，比没有判词更糟（会被下游当依据引用）。机检把「不可判」变成 FAIL。

## 通用

- 静态门（类型检查 / lint）任一 FAIL ⇒ 直接判 FAIL 退回，不进入功能验收。
- 不为过门改 lint / 类型配置，不加 `# type: ignore` / `eslint-disable` / `@ts-ignore`。
- 规范基线见 `README.md`；缺失标 `[BASELINE_MISSING]`，不联网猜。
- 联网只用于确认工具用法或上游版本，记 URL + 日期，且不作为实现证据。
