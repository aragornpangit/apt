## IR-0 两条前置协议（先于任何判据执行）

### IR-0a 判据变更协议

**判据只由 DIR 改。** 你觉得判据有问题时：

1. **按原判据跑出 A**，把 A 的读数原样贴出来（不许先修再跑）；
2. **另跑 B**，在输出里显式标 `PROPOSED-CRITERION: <一句话说明为什么怀疑> `；
3. **A 与 B 并列写**，读者自己判断。**不得用 B 替换 A，不得只报 B。**

**为什么**：判据是「什么算完成」的定义。执行者改判据 = 自己给自己出题、自己判卷。
（来源：2026-11-23 DM 怀疑判据时先改了 `master-intake.sh` 才报数字，导致「25」这个数无法解释。

### IR-0b 评审真值的唯一来源

**唯一真值 = `docs/dev/evidence/<票号>/review-<日期>.md` 报告文件本身。**

- 评审摘要、run id、信里的一句话、commit message 里的「PASS」—— **都不是合并依据**；
- **merge message 必须写报告文件路径**，不写 run id；
- **不落这个路径 = 视为无评审**（`tools/gate/master-intake.sh` 只认这个路径）。

**为什么**：2026-11-23 同一笔交付出现两份结论相反的评审 —— 摘要说「12 条全 PASS」、
完整报告说「FAIL（分支编译不过）」，DM 按摘要合了。代码最后证明是好的（master 三门全绿），
但**流程上「合并」这个动作建立在一句话上，而不是一份可复求的文件上**。

---

# 评审快速清单（按主语言取对应段）

每行格式：**规则 → 可执行判据**。能用工具判定的以工具退出码为准；工具不覆盖的才人工看。
项目自带规范与 lint 配置优先于本清单，冲突以项目为准并把偏差写进结论。

## Python（PEP 8；执行以 ruff / mypy 配置为准）

- 4 空格缩进、不用 tab；续行对齐或悬挂缩进 → `ruff` W191 / E101
- 行宽按 PEP 8 79 或项目配置 → `ruff` E501
- import 分组与排序 → `ruff` I001（isort）
- 命名：模块/函数 `snake_case`，类 `PascalCase`，常量 `UPPER_CASE` → `ruff` N801-N806（pep8-naming）
- `is None` / `is True`，不用 `==` → `ruff` E711 / E712
- 无未使用 import / 变量 → `ruff` F401 / F841
- 不用裸 `except:` → `ruff` E722
- 禁用可变默认参数 → `ruff` B006（bugbear）
- 类型注解可验证 → `mypy` / `pyright`

## Java（Google Java Style；执行以 checkstyle 配置为准）

- 缩进 2 空格（Google）、行宽 100 → `checkstyle` Indentation / LineLength
- 大括号 K&R 位置 → `checkstyle` LeftCurly / RightCurly
- 不用通配 import、无未使用 import → `checkstyle` AvoidStarImport / UnusedImports
- 命名 `UpperCamel` 类 / `lowerCamel` 方法 / `CONSTANT_CASE` 常量 → `checkstyle` TypeName / MethodName / ConstantName
- 公开 API 有 Javadoc（按项目要求） → `checkstyle` JavadocMethod
- 编译告警与静态缺陷 → `javac -Xlint:all` / `spotbugs`

## JavaScript（Airbnb；执行以 eslint 配置为准）

- 2 空格缩进、单引号、分号必写 → `eslint` indent / quotes / semi
- 只用 `const` / `let`，禁 `var` → `eslint` no-var / prefer-const
- 严格相等 → `eslint` eqeqeq
- 无未使用变量 → `eslint` no-unused-vars
- 对象浅拷贝用展开 → `eslint` prefer-object-spread
- 数组回调显式 return → `eslint` array-callback-return / arrow-body-style
- 命令 → `npx eslint .`

## TypeScript（Google TS Style；执行以 tsc + typescript-eslint 为准）

- 不用 `any`（项目显式允许处除外） → `@typescript-eslint/no-explicit-any`
- 公开 API 有显式返回类型 → `explicit-module-boundary-types`
- 禁用 `// @ts-ignore`；抑制必须用 `@ts-expect-error` 且写原因 → `ban-ts-comment`
- 命名：类型 `UpperCamel`，变量/函数 `lowerCamel`，常量 `CONSTANT_CASE`
- 命令 → `npx tsc --noEmit`，再 `npx eslint .`

## C++（Google C++ Style；执行以 clang-format / clang-tidy 为准）

- 每行 80 列、缩进与括号风格按项目 `.clang-format` → `clang-format --dry-run --Werror`
- 命名：类型 `UpperCamel`，变量 `snake_case`，成员尾下划线（按项目）
- 头文件中禁用 `using namespace`
- 用 `nullptr`、能 `const` 就 `const`；`auto` 只用于类型显而易见处
- 编译告警 → `-Wall -Wextra`；静态检查 → `clang-tidy`

## 判词输入三件套（IR-1/R1；2026-11-23 实跑落地）

凡判词以 commit / 文件 / 门读数为输入，**输入必须当场验**。缺任一 ⇒ 判词只能写 `TRACE-LOST`，不得写 PASS。

### IR-1a commit 可达（不是"存在"，是"可达"）

```bash
git cat-file -t <sha>                          # 必须是 commit/tree/blob，不能是空
git merge-base --is-ancestor <sha> <branch>    # rc=0 才算在分支上
```

**为什么是两条**：`cat-file` 只证明对象在库里；被 rebase 重写过的提交对象还在，但没有 ref 指向它。今晚实测过 `875a2ee3a` —— `cat-file -t` 是 commit，`branch -a --contains` 空（被 `e4d778529` 重写）。

### IR-1b 交付区间非空

```bash
git log --oneline <base>..<head> | wc -l       # 必须 > 0
git diff --stat <base>..<head>                 # 必须与票面"改动面"对得上
```

### IR-1c 门读数带命令

```bash
# 判词里的每个数字旁边必须有产生它的命令；只写读数不写命令 = 未写
bash <工具>/run_host_test.sh; echo "rc=$?"     # rc 必须显式取，禁接管道
```

**为什么**：015 那三份判词写着 `W=172dp GEOM_OK`、`[G1][G2][G3] OK`、`BUILD SUCCESSFUL`，而三个输入 commit 全部 `fatal: Not a valid object name`。**结论都写得很清楚，只是没有东西支撑它** —— 这种判词比没有判词更糟，因为它会被下游当依据引用（DIR 089 已裁定 N1–N8 含 BLOCKER 结论一并失效）。

### IR-1d 写入 `docs/` 的 sha 也过机检

```bash
bash tools/selfproof/selfproof.sh --baseline tools/selfproof/baseline.tsv --file <path>; echo "rc=$?"
```

pre-commit 已强制；`SELFPROOF_SKIP=1` 必须在消息里写 `SELFPROOF-SKIP: <原因>`，否则拒。

### IR-1e 集合统计必带 SUSPECT 护栏

```bash
./tools/selfproof/suspect-ratio.py <候选数> <不可达数>; echo "rc=$?"   # 比例 >20% ⇒ rc=1
```

**为什么**：今晚我把「DANGLING 1773 sha」当结论报出，真值 43 —— 错因是短 sha 与 `rev-list --all` 的 40 位全长直接比较（永远不等）。那错数看起来完全合理（88%），我当时只觉得"这仓历史真乱"。**护栏不是提醒审慎，是把"口径不一致"变成机器可判。**

### IR-1e 分支基线落后一格（可机检，DIR 104④）

```bash
# 分支落后 master 多少
git rev-list --count <branch>..master; echo "rc=$?"
# 若 >0 且评审项是「某个门红了」，先判这是不是基线问题
git merge-base --is-ancestor <fix-commit> <branch> && echo IN_BRANCH || echo NOT
```

**判据**：`<branch>..master` 计数 **> 0** ⇒ 分支基线落后。此时若某个门在分支上红、在 master 上绿，**责任不在被审的提交**——但也不等于「可以放过」：要求 rebase 后重跑，把「红」消掉再判 PASS。

**为什么**：235/236 两票的阻断项（`ticket-id-unique` 红）都是同一个成因——改名提交 `A`（只加新名不删旧名）落在 master，补删除的 `B` 也在 master，但分支是从 `A` 之前拉的。**分支没带 `B`，于是「改名前」的状态在分支上一直成立。** 靠人看出来很贵（要想到「去查 master 上有没有补的一笔」），靠两条命令很便宜。

**注意**：`git rev-list --count branch..master` 与 `--is-ancestor` 不是一回事。前者告诉你「落后几笔」，后者告诉你某个具体修复在不在分支里。两个都要跑。

### IR-1f NEGATIVE-CLAIM-SCOPE（DIR 120 命名）

任何「不存在 / 没有 / 从未 / 找不到」的结论，**必须同时给出三样**：

```bash
# 1) 检索命令原文 + 范围（refs / paths / 时间窗）
git log --all --oneline -S'<字符串>' -- <path>   # 范围=所有 refs + 该 path
# 2) 同一命令的阳性对照（证明这条命令在该范围内确实能命中东西）
git log --all --oneline -S'<一定存在的字符串>' -- <path>
# 3) 若范围覆盖不了结论范围 ⇒ 只能写范围限定版
echo "在 refs/heads/* 内未找到（不含 tag/stash/worktree 私有 ref）"
```

**为什么**：今晚三个实例都是同一形状 —— **用一个范围更窄的检查，去否定一个范围更宽的结论**：

| 实例 | 检查的范围 | 结论的范围 | 错在哪 |
|---|---|---|---|
| `git diff HEAD <tip>` 的 `-49` | 单次 diff 的加减号 | 「master 缺 49 行」 | **方向读反**（`-` 是「tip 有而 HEAD 无」） |
| `git log -S'X'` 在某范围查不到 | 那个范围 | 「X 从未存在」 | 范围没覆盖全仓 |
| `ls .worktrees/rev210*` | `.worktrees/` | 「rev210 不存在」 | **实际在 `/tmp/`** |

**判据只回答窄问题。** 宽问题（是否合入／是否存在／是否可复算）**必须先分解**：分解不了就写「**不可判 ＋ 缺什么**」，不许给全称结论。

### IR-1g 门必须给「正反两态」的证据（DIR 120）

一条门只有「拦住」的证据不够，还得有「**放行**」的证据 —— 否则你不知道它是「跟着内容变化」还是「恒 red」/「恒 green」。

```bash
bash tools/gate/<gate>.sh <未合的对象>; echo "rc=$?"   # 期望 rc=1
bash tools/gate/<gate>.sh <已合的对象>; echo "rc=$?"   # 期望 rc=0
```

**正例**：`reap-guard` 对 `.worktrees/238`（tip `e6d51035e` 未合）`REFUSE rc=1`，对 `.worktrees/063-m2`（tip 是 master 祖先）`OK rc=0`；238 合流后再跑一次应变 OK。

## 通用

- 先跑 `$APT_SCRIPTS/review-gate.sh`，拿到逐段退出码；它判 FAIL 的段不再人工复核。
- 静态门（类型检查 / lint）任一 FAIL ⇒ 直接判 FAIL 退回，不进入功能验收。
- 不为了过门改 lint / 类型检查配置，不加 `# type: ignore` / `eslint-disable` / `@ts-ignore`。
- 规范基线版本见 [`README.md`](README.md)；基线缺失标 `[BASELINE_MISSING]`，不联网猜。
- 联网只用于确认工具用法或上游版本，须记 URL + 访问日期，且不得作为实现证据。
