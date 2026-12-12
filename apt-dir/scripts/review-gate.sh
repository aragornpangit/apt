#!/usr/bin/env bash
# review-gate.sh —— 评审静态门的可执行实现（规范基线 → 类型检查 → lint → 测试）。
#
# 为什么要有这个脚本：评审结论不能靠「模型说跑过了」。本脚本把四段门变成真实命令 +
# 退出码 + 可复现输出，评审者只需读结果；任一段 FAIL 即判 FAIL 退回。
# 设计约束：只跑项目已有配置，不自造命令、不安装依赖、不改配置、不降规则。
#
# 用法：
#   bash review-gate.sh [--root <dir>] [--lang python|java|javascript|typescript|cpp|auto]
#                       [--paths <p1[,p2...]>]... [--json] [--cmd <stage>=<command>]...
#                       [--diff-base <ref>]
#                       [--timeout <sec>] [--baseline-dir <dir>] [--strict]
#                       [--baseline-diff [--baseline-ref=<ref>]]
#                       [--require-evidence]
#                       [--test-cache-dir <dir>]
#   --cmd 可覆盖某段命令（如 --cmd lint="npx eslint src"），主要用于项目自定义命令与自测。
#   --require-evidence 评审侧强制模式：被 --cmd 覆盖的段不算内置证据，判 INCONCLUSIVE(4)。
#           用法：reviewer 复核实现者产出的门结果时带上它 —— 防止四段全用 `--cmd true`
#           桩命令得到 GATE PASS 却无任何真实检查（2026-12-04 审计 P0-1）。
#           普通 --cmd 仍合法（项目自定义命令），但输出/JSON 会标 OVERRIDE 来源。
#   --lang 缺省 auto：按清单文件推断主语言；多语言仓库用 --lang 逐个跑。
#   --paths（别名 --lang-path）把「语言探测」与「python 段的收集范围」限定到 --root 下的子树；
#           可重复，也可逗号分隔。用于「产品是 java/cpp、代码在 tools/**/*.py」的仓（票 170）：
#           不给 --paths 时，pytest 会把全仓 .py 交给收集器，把脚本式测试（import 期 sys.exit）
#           当成用例 ⇒ 门从「永远 INCONCLUSIVE」变「永远 FAIL」。
#           无 --paths 且 --root 是 git worktree 时，test 段直接 SKIP 并提示 --paths，
#           避免 pytest 收集跨任务回归；--strict 下该 SKIP 仍算证据缺口（issue #2）。
#   --diff-base <ref>（2026-12-07 效率审计 P0-3）自动推 --paths：取 merge-base HEAD <ref>，
#           把 `git diff --name-only <base>`（含未提交与未跟踪）里仍然存在的改动文件当收集范围
#           （>200 个时退化成它们的一级目录）。显式 --paths 优先，不会被覆盖。`--diff-base auto`
#           等价于拿 merge-base HEAD origin/master。省掉「评审要人手猜 --paths」这一步。
#   --diff-base 只推收集范围，不改判定口径：改动面里没有 .py 时 typecheck/lint 记 N/A
#           （见下方「无可检查对象」段），不是伪造 PASS。
#   --baseline-dir 指定规范基线目录；缺省按候选顺序探测（见下方 BASELINE 段）。
#   --test-cache-dir 显式启用测试结果缓存；仅当工作树干净且 key 的 tree SHA、命令、
#           工具版本、测试/构建配置哈希完全一致时复用成功结果。失败、SKIP/INCONCLUSIVE、
#           --cmd 覆盖、工具漂移、配置漂移与 dirty tree 永不写入或命中缓存。
#   --strict 把「该跑却没跑成」的 SKIP 也算失败（默认）；--no-strict 恢复旧的宽松判定。
#   --baseline-diff 独立模式（票 d52 / DIR 137 §一）：只判「本票新增」的体例违规，不跑四段门。
#           从 --baseline-ref（缺省 git merge-base HEAD origin/master）导出基线树，跑同一
#           mypy/ruff 命令，指纹落 <root>/docs/test/baselines/<lang>-<sha>.fp（入库、可复现），
#           再跑本树同命令，逐 scope 出 `### BASELINE_LINT …ok=yes|no`；new_fp > 0 时逐条点名
#           `### BASELINE_LINT_NEW`。任一 scope new_fp>0 ⇒ rc=1；全 0 ⇒ rc=0；有 scope 判不了
#           （工具缺失/输出不可解析）⇒ rc=4（不给「部分绿」：摘掉 mypy 就等于拿到该 scope 的
#           全部新增豁免）。
#           信任链（DIR 154 §二，d52-fix1）：**每次运行都重算基线**并与入库 .fp 逐条比对，
#           不以「.fp 自哈希自洽」为由信任存件 —— 重算≠存件 ⇒ `### BASELINE_FP_MISMATCH` + rc=1；
#           结构校验（文件名 sha / 头 sha / 段 count / 段 fpsha256）不符 ⇒ `### BASELINE_FP_TAMPERED`
#           + rc=1；当前 `ruff|mypy --version` 与 .fp 头记录不符 ⇒ `### BASELINE_TOOL_DRIFT` + rc=1
#           （不得静默用旧基线）。三者都不提供「跳过验证」的开关；要重生基线就删掉该 .fp 重跑
#           （头里留了生成命令与工具版本）。基线 sha 变化时只清**本 lang、本 sha** 的中断遗留件
#           （`### BASELINE_FP_STALE`），其它 sha 的入库件保留并报 `### BASELINE_FP_KEPT`
#           （并行 MR 基线禁删，DIR 154 §三-1）。
#           P2 收口（票 d59 / DIR 156 §二）：①**base 身份可机读且不受输入摆布** —— 每次运行都打
#           `### BASELINE_BASE ref=<ref> commit=<sha>`；解析出的 commit == HEAD 就是「自证绿」通道
#           （base_fp 必然 == head_fp ⇒ new_fp=0 ok=yes），一律 rc=2 且**不写** .fp；②`KEPT` 件也要
#           过结构校验（不看 want_sha），伪造/手写件 ⇒ `### BASELINE_FP_FOREIGN_INVALID` + rc≠0；
#           ③STALE 清理在**验证路径**也跑（canonical .fp 在场时本 sha 的 .fp.tmp/.fp.orig/.fp.bak
#           同样清并报），他 sha 件一律不删；④base/head 的 pyproject.toml|ruff.toml|.ruff.toml
#           sha256 不同 ⇒ `### BASELINE_CONFIG_DRIFT` + 判红（配置漂移会让新增违规被吞成 new_fp=0）；
#           ⑤成功与失败路径末尾都恰打一行 `### BASELINE_DIFF_RESULT rc=<n>`（多 scope 失败也只 1 行）。
#           与 --strict 可同时给（本模式没有可 SKIP 的段，--strict 不影响本模式判定）。
#           使用分工（2026-12-03 审计提速）：日常单票只跑四段门（默认模式，秒级）；
#           `--baseline-diff` 只在准备合流时由 reviewer 跑一次，确认「本票没有新增体例违规」。
#           不要每票都跑全模式——它要导出基线树并对两棵树各跑一遍 ruff/mypy。
#           基线树按完整 base_commit 缓存在 git common dir（输出 `### BASELINE_CACHE ... hit=`）；
#           缓存只省「导出文件树」，指纹重算/存件校验/配置漂移仍每次执行。诊断时设
#           `APT_BASELINE_CACHE=0` 强制重导（判定不变）。
#
# 输出：每段一行 PASS|FAIL|SKIP|N/A <stage> <command> rc=<n>；末行 GATE PASS|GATE FAIL|GATE INCONCLUSIVE。
#
# 退出码：0=GATE PASS（至少一段可执行检查真的跑过且全过）；
#         1=GATE FAIL（有段 FAIL；--strict 下 SKIP 也算 FAIL）；
#         2=用法错；3=缺依赖；
#         4=GATE INCONCLUSIVE（一段可执行检查都没真跑过 —— 全部 SKIP/N/A，
#           **不能据此判 PASS**，评审必须回报局限而不是给通过结论）。
#
# 为什么需要 INCONCLUSIVE（2026-11-17 修）：此前「工具没装 ⇒ 三段全 SKIP ⇒ GATE PASS」
# 会让空门给绿。评审纪律要求「无证据不判 PASS」——没跑过的检查不构成证据，
# 空门必须显式报「无法判定」，不能与真跑过且全过混为一谈。
set -u

ROOT="$PWD"; LANG_SEL="auto"; JSON=0; TIMEOUT=900; STRICT=1; STRICT_CLI=""; BASELINE_DIR_OVERRIDE=""
BASELINE_DIFF=0; BASELINE_REF=""; REQUIRE_EVIDENCE=0
DIFF_BASE=""; DIFF_BASE_SET=0
TEST_CACHE_DIR=""
declare -A OVERRIDE=()
declare -a SCOPE_PATHS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2:?missing dir}"; shift ;;
    --lang) LANG_SEL="${2:?missing lang}"; shift ;;
    --paths|--lang-path) _paths="${2:?missing paths}"; shift
           IFS=',' read -r -a _items <<< "$_paths"
           for _it in ${_items[@]+"${_items[@]}"}; do
             _it="$(printf '%s' "$_it" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's:/*$::')"
             [ -n "$_it" ] && SCOPE_PATHS+=("$_it")
           done
           unset _paths _items _it ;;
    --json) JSON=1 ;;
    --strict) STRICT=1; STRICT_CLI=1 ;;
    --no-strict) STRICT=0; STRICT_CLI=0 ;;
    --baseline-dir) BASELINE_DIR_OVERRIDE="${2:?missing dir}"; shift ;;
    --baseline-diff) BASELINE_DIFF=1 ;;
    --baseline-ref) BASELINE_REF="${2:?missing ref}"; shift ;;
    --baseline-ref=*) BASELINE_REF="${1#--baseline-ref=}" ;;
    --diff-base) DIFF_BASE="${2:?missing ref}"; DIFF_BASE_SET=1; shift ;;
    --diff-base=*) DIFF_BASE="${1#--diff-base=}"; DIFF_BASE_SET=1 ;;
    --test-cache-dir) TEST_CACHE_DIR="${2:?missing dir}"; shift ;;
    --require-evidence) REQUIRE_EVIDENCE=1 ;;
    --timeout) TIMEOUT="${2:?missing seconds}"; shift ;;
    --cmd) k="${2:?missing stage=command}"; shift
           OVERRIDE["${k%%=*}"]="${k#*=}" ;;
    -*) echo "unknown arg: $1" >&2; exit 2 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
  shift
done
ROOT="$(cd -P "$ROOT" 2>/dev/null && pwd -P)" || { echo "review-gate: 目录不存在" >&2; exit 2; }
if [ -n "$TEST_CACHE_DIR" ]; then
  case "$TEST_CACHE_DIR" in
    /*) ;;
    *) TEST_CACHE_DIR="$PWD/$TEST_CACHE_DIR" ;;
  esac
  mkdir -p "$TEST_CACHE_DIR" 2>/dev/null \
    || { echo "review-gate: --test-cache-dir 无法创建：$TEST_CACHE_DIR" >&2; exit 3; }
  TEST_CACHE_DIR="$(cd -P "$TEST_CACHE_DIR" && pwd -P)" \
    || { echo "review-gate: --test-cache-dir 不存在：$TEST_CACHE_DIR" >&2; exit 3; }
  case "$TEST_CACHE_DIR" in
    "$ROOT"|"$ROOT"/*)
      echo "review-gate: --test-cache-dir 必须在 --root 之外：$TEST_CACHE_DIR" >&2
      exit 2
      ;;
  esac
  command -v sha256sum >/dev/null 2>&1 \
    || { echo "review-gate: --test-cache-dir 需要 sha256sum" >&2; exit 3; }
fi
# 项目级门配置：<root>/.apt/gate.yml（优先级：命令行 > 项目配置 > 内置默认）
#   strict: true|false           —— 等同于 --strict / --no-strict
#   allow_skip: [typecheck, lint] —— 这些段的 SKIP **不算**证据缺口（该段工具本机未装时才需要）
# 纪律：allow_skip 只影响 SKIP，**绝不放过 FAIL**（FAIL 永远是 CRITICAL，有负控钉住）；
#       未知键一律 rc=2 报错，避免打错一个字母就静默把门关掉。
ALLOW_SKIP=" "
GATE_CONF="$ROOT/.apt/gate.yml"
# 解释器解析（只用于读 gate.yml，不动 test 段的 python3 -m pytest 探测）：
# APT_PYTHON 优先，否则挑一个真能 import yaml 的 python3 —— 多解释器机器上 PATH 第一个
# python3 常常没有 PyYAML，此前会误报「需要 PyYAML」把整个门判成 rc=2。
PY_GATE="${APT_PYTHON:-}"
if [ -z "$PY_GATE" ] || ! "$PY_GATE" -c 'import yaml' >/dev/null 2>&1; then
  for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY_GATE="$c"; break; fi
  done
fi
PY_GATE="${PY_GATE:-python3}"
[ -n "${APT_PYTHON:-}" ] && PY_GATE="$APT_PYTHON"
if [ -f "$GATE_CONF" ]; then
  parsed="$(GATE_CONF="$GATE_CONF" "$PY_GATE" - <<'PYEOF' 2>&1
import os,sys
try:
    import yaml
except ImportError:
    print("ERR 需要 PyYAML 才能读 .apt/gate.yml", file=sys.stderr); sys.exit(3)
p=os.environ['GATE_CONF']
try:
    d=yaml.safe_load(open(p,encoding='utf-8')) or {}
except Exception as e:
    print(f"ERR gate.yml 无法解析：{e}", file=sys.stderr); sys.exit(3)
if not isinstance(d,dict):
    print("ERR gate.yml 顶层必须是映射", file=sys.stderr); sys.exit(3)
known={'strict','allow_skip'}
unknown=sorted(set(d)-known)
if unknown:
    print("ERR gate.yml 未知键：" + ", ".join(unknown), file=sys.stderr); sys.exit(3)
strict=d.get('strict', None)
allow=d.get('allow_skip', []) or []
if not isinstance(allow,list) or any(not isinstance(x,str) for x in allow):
    print("ERR allow_skip 必须是字符串列表", file=sys.stderr); sys.exit(3)
bad=[x for x in allow if x not in ('baseline','typecheck','lint','test')]
if bad:
    print("ERR allow_skip 含未知段：" + ", ".join(bad), file=sys.stderr); sys.exit(3)
print(f"strict={'' if strict is None else ('1' if strict else '0')}")
print("allow=" + " ".join(allow))
PYEOF
)"; prc=$?
  if [ "$prc" != "0" ]; then echo "review-gate: $parsed" >&2; exit 2; fi
  while IFS= read -r line; do
    case "$line" in
      strict=*) v="${line#strict=}"; [ -n "$v" ] && [ -z "$STRICT_CLI" ] && STRICT="$v" ;;
      allow=*)  ALLOW_SKIP=" ${line#allow=} " ;;
    esac
  done <<< "$parsed"
  [ "$JSON" = "1" ] || echo "CONFIG $GATE_CONF（strict=$STRICT，allow_skip=${ALLOW_SKIP# }）"
fi
[ -d "$ROOT" ] || { echo "review-gate: 目录不存在：$ROOT" >&2; exit 2; }

# --paths 必须是 --root 下的相对路径且真实存在（写错就 exit 2，不静默退化成全仓收集）。
for _p in ${SCOPE_PATHS[@]+"${SCOPE_PATHS[@]}"}; do
  case "$_p" in /*) echo "review-gate: --paths 必须是相对 --root 的路径：$_p" >&2; exit 2 ;; esac
  [ -e "$ROOT/$_p" ] || { echo "review-gate: --paths 不存在：$_p（root=$ROOT）" >&2; exit 2; }
done
unset _p

# ---------- P0-3（2026-12-07 审计）：--diff-base 自动推 --paths ----------
#
# 问题：评审实际只关心「相对 base 改了什么」，但 --paths 要人手填；不填时 worktree 下 test 段
# 直接 SKIP、根目录下又收集整仓（48 项既有 lint 噪音把改动的问题淹没）。
# 做法：给一个 base ref（分支名/tag/sha 都行），用 merge-base HEAD <ref> 取分叉点，
# `git diff --name-only <base>`（对比工作树，含未提交与未跟踪件）取改动文件，
# 只保留仍然存在的路径推成 SCOPE_PATHS。
# 已经显式给了 --paths 时不覆盖（人手指定优先级更高）。
# 改动文件太多时退化成它们的一级目录，避免命令行过长。
if [ "$DIFF_BASE_SET" = 1 ] && [ "${#SCOPE_PATHS[@]}" -eq 0 ]; then
  _db_ref="$DIFF_BASE"
  case "$_db_ref" in ""|auto|AUTO)
    _db_ref="$(git -C "$ROOT" merge-base HEAD origin/master 2>/dev/null || true)"
    [ -n "$_db_ref" ] || _db_ref="HEAD~1"
    ;;
  esac
  _db_base="$(git -C "$ROOT" merge-base HEAD "$_db_ref" 2>/dev/null || true)"
  if [ -z "$_db_base" ]; then
    echo "review-gate: --diff-base 无法解析基准（ref=$DIFF_BASE，root=$ROOT）" >&2
    exit 2
  fi
  _db_files=()
  # 用 `<base>`（对比工作树）而不是 `<base>...HEAD`：评审时改动常常还没 commit，
  # 只看已提交会得到空集（实测：只改了工作树的 review-gate.sh ⇒ 「无改动文件」rc=4）。
  # untracked 也一起收（新文件同样要检查），但排除 .gitignore 命中的构建产物。
  # 用 process substitution 而不是管道：管道会让 while 落进子 shell，数组追加丢失。
  while IFS= read -r _f; do
    [ -n "$_f" ] || continue
    [ -e "$ROOT/$_f" ] || continue          # 删除的文件没有可检查对象
    _db_files+=("$_f")
  done < <(
    {
      git -C "$ROOT" diff --name-only "$_db_base" 2>/dev/null || true
      git -C "$ROOT" ls-files --others --exclude-standard 2>/dev/null || true
    } | sort -u
  )
  if [ "${#_db_files[@]}" -eq 0 ]; then
    echo "review-gate: --diff-base $DIFF_BASE 相对 $(printf '%.12s' "$_db_base") 无改动文件" >&2
    exit 4
  fi
  if [ "${#_db_files[@]}" -gt 200 ]; then
    while IFS= read -r _d; do
      [ -n "$_d" ] && SCOPE_PATHS+=("$_d")
    done <<< "$(printf '%s\n' "${_db_files[@]}" | awk -F/ 'NF>1{print $1} NF==1{print $0}' | sort -u)"
  else
    SCOPE_PATHS=(${_db_files[@]+"${_db_files[@]}"})
  fi
  unset _db_ref _db_files _f _d
  [ "$JSON" = "1" ] || echo "DIFF_BASE ${DIFF_BASE}（merge-base $(printf '%.12s' "$_db_base")，收集 ${#SCOPE_PATHS[@]} 项）"
  unset _db_base
fi

DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

# ---------- BASELINE：规范基线目录探测 ----------
#
# 基线是 apt-devreviewer/references/ 的本地副本（离线可读，评审不联网检索规范）。
# 难点：安装布局有两种，评审的 --root 又是第三个位置：
#   · 技能仓本体：<repo>/apt-dir/scripts/review-gate.sh ⇒ 基线在 <repo>/apt-devreviewer/references
#   · link 安装：$DIR 经 cd -P 解析回仓内真实路径 ⇒ 同上
#   · copy 安装：<target>/apt-dir/scripts/review-gate.sh ⇒ 基线在 <target>/.codebuddy/skills/apt-devreviewer/references
#   · --root <worktree>：worktree 里没有装好的技能目录 ⇒ 要回主工作树找
# 故按「根 × 相对路径」矩阵探测，不用单个猜测路径（2026-11-17 修：copy 模式 +
# worktree 根曾静默 SKIP 掉基线 ⇒ 空门给绿）。
# 显式覆盖优先：--baseline-dir > APT_BASELINE_DIR 环境变量。
MAIN_ROOT=""
if common="$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"; then
  case "$common" in */.git) MAIN_ROOT="${common%/.git}" ;; esac
fi
BASE_RELS="apt-devreviewer/references \
.codebuddy/skills/apt-devreviewer/references \
.agents/skills/apt-devreviewer/references \
.claude/skills/apt-devreviewer/references \
.hermes/skills/apt-devreviewer/references \
.opencode/skills/apt-devreviewer/references \
.pi/agent/skills/apt-devreviewer/references"
BASELINE_DIR=""
if [ -n "$BASELINE_DIR_OVERRIDE" ]; then
  [ -d "$BASELINE_DIR_OVERRIDE" ] || { echo "review-gate: --baseline-dir 不存在：$BASELINE_DIR_OVERRIDE" >&2; exit 2; }
  BASELINE_DIR="$(cd -P "$BASELINE_DIR_OVERRIDE" && pwd -P)"
else
  for base_root in "${APT_BASELINE_DIR:-}" "$ROOT" "$DIR/../.." "$MAIN_ROOT" "${HOME:-/nonexistent}"; do
    [ -n "$base_root" ] || continue
    [ -d "$base_root" ] || continue
    for rel in $BASE_RELS; do
      cand="$base_root/$rel"
      if [ -d "$cand" ]; then BASELINE_DIR="$(cd -P "$cand" && pwd -P)"; break 2; fi
    done
  done
fi

# 有没有该后缀的源文件（限期向下找 3 层）：只看根目录会把 src/ 布局误判成 unknown
# —— 2026-11-21 实跑暴露：src/tokens.py + tests/test_tokens.py 的普通项目被判「语言未识别」，
# 三段全 N/A ⇒ GATE INCONCLUSIVE，其实是门自己看不见代码。
has_ext() { # $1=后缀（如 py）
  compgen -G "$ROOT/*.$1" >/dev/null 2>&1 && return 0
  [ -n "$(find "$ROOT" -maxdepth 3 -name "*.$1" -not -path '*/.git/*' -print -quit 2>/dev/null)" ]
}

# 无扩展名入口的 shebang 探测（2026-11-26 修）：只看后缀与清单文件时，
# 根目录一个 `#!/usr/bin/env python3` 的可执行脚本（如 `slugify`）判不出语言 ⇒
# `unknown` ⇒ 四段全 N/A ⇒ 空门 INCONCLUSIVE，只能靠 --cmd 手工兜底；
# 而「入口无扩展名」恰恰是不少需求自己要求的形态，不能为凑门去加后缀。
# 只看根目录（非递归）的**无扩展名可执行文件**，第一行必须是 #!；解释器按 basename 归类，
# 版本号与 `.exe`/`.cmd` 后缀剥掉。`#!/usr/bin/env python3` 取到的是 env —— 所以 env 之后
# 那一跳要再取一次；`/bin/sh`、perl 等不猜，宁可 unknown 也不瞎判。
shebang_lang() { # 输出 python/javascript/typescript，认不出输出空
  local f first interp
  for f in "$ROOT"/*; do
    [ -f "$f" ] && [ -x "$f" ] || continue
    case "${f##*/}" in *.*) continue ;; esac     # 有扩展名 ⇒ 归 has_ext/清单文件管
    first="$(head -n 1 "$f" 2>/dev/null)"
    case "$first" in '#!'*) ;; *) continue ;; esac
    interp="${first#\#!}"
    interp="${interp# }"
    interp="${interp%% *}"
    interp="${interp##*/}"
    if [ "$interp" = env ]; then                  # #!/usr/bin/env python3
      interp="${first#* }"
      interp="${interp%% *}"
      interp="${interp##*/}"
    fi
    interp="${interp%.exe}"; interp="${interp%.cmd}"
    interp="${interp%%[0-9.]*}"
    case "$interp" in
      python) echo python; return ;;
      node|nodejs|bun|deno) echo javascript; return ;;
      tsx|ts-node) echo typescript; return ;;
    esac
  done
}

detect_lang() {
  if [ -f "$ROOT/pyproject.toml" ] || [ -f "$ROOT/setup.py" ] || has_ext py; then echo python; return; fi
  if [ -f "$ROOT/tsconfig.json" ]; then echo typescript; return; fi
  if [ -f "$ROOT/package.json" ]; then echo javascript; return; fi
  if [ -f "$ROOT/pom.xml" ] || [ -f "$ROOT/build.gradle" ] || [ -f "$ROOT/build.gradle.kts" ]; then echo java; return; fi
  if [ -f "$ROOT/CMakeLists.txt" ] || has_ext cpp || has_ext cc; then echo cpp; return; fi
  # 清单文件与后缀都没给结论时才看 shebang：优先级不变，不会把 java/cpp 仓抢成 python。
  local sh_lang; sh_lang="$(shebang_lang)"
  if [ -n "$sh_lang" ]; then echo "$sh_lang"; return; fi
  echo unknown
}

# 子目录 Python 面探测（票 170）：**只在主语言未识别时**回退，不改既有优先级
# （根有 build.gradle / build.gradle.kts / pom.xml / CMakeLists.txt 的仓仍判 java/cpp，
#  不会被误判成 Python 仓）。原因：本仓产品是 Android(Java/C++)、工具在 tools/**/*.py，
# 只看仓库根 ⇒ 永远 unknown ⇒ 四段全 SKIP/N/A ⇒ 空门 INCONCLUSIVE（167 实证 0 段真跑）。
has_py_files() { # dir
  [ -d "$1" ] || return 1
  [ -n "$(find "$1" -name '*.py' -not -path '*/node_modules/*' -not -path '*/__pycache__/*' -print -quit 2>/dev/null)" ]
}

detect_lang_sub() {
  local p
  if [ "${#SCOPE_PATHS[@]}" -gt 0 ]; then
    for p in "${SCOPE_PATHS[@]}"; do
      case "$p" in *.py) echo python; return ;; esac   # 允许直接把单个 .py 当范围
      if has_py_files "$ROOT/$p"; then echo python; return; fi
    done
    return
  fi
  if has_py_files "$ROOT/tools"; then echo python; fi
}

LANG_SUB=0
ROOT_LANG="$(detect_lang)"   # 主语言（只看仓库根，既有优先级不变）
if [ "$LANG_SEL" = "auto" ]; then
  LANG_SEL="$ROOT_LANG"
  if [ "$LANG_SEL" = unknown ]; then
    _sub="$(detect_lang_sub)"
    if [ -n "$_sub" ]; then LANG_SEL="$_sub"; fi
  fi
fi
# Python 面只在子目录（根无 pyproject.toml/setup.py/根级 *.py）⇒ 标 LANG_SUB：
# 此时「整个 --root」并不是一个 pytest 工程，收集范围必须由 --paths 明示。
if [ "$LANG_SEL" = python ] && [ "$ROOT_LANG" != python ]; then LANG_SUB=1; fi
case "$LANG_SEL" in python|java|javascript|typescript|cpp) ;; unknown) LANG_SEL="unknown" ;;
  *) echo "review-gate: 不支持的语言 '$LANG_SEL'" >&2; exit 2 ;; esac

TIMEOUT_CMD=()
command -v timeout >/dev/null 2>&1 && TIMEOUT_CMD=(timeout "$TIMEOUT")

# python 段的收集范围（票 170）：--paths 给出 ⇒ 探测与收集同时限定到该子树；
# 未给 --paths 且 Python 面只在子目录里探到（LANG_SUB=1）⇒ test 段如实 SKIP，
# 不默认收集整个子树（那会把 034-09 这类脚本式测试当 pytest 用例 ⇒ 永久 FAIL）。
PY_SCOPE=""
[ "${#SCOPE_PATHS[@]}" -gt 0 ] && PY_SCOPE="${SCOPE_PATHS[*]}"

# Python 段的收集范围要与「有没有 .py」对齐（2026-12-07 审计 P0-1）：
# --paths / --diff-base 给的路径可能整片没有 Python（`apt-dir/checks`、`x.sh`），
# 直接喂给 mypy/ruff/pytest 会得到 "There are no .py[i] files"、"not found: x.sh" 这类
# 与改动无关的红。这里先算一遍 PY_PATHS：.py 文件原样留，目录按有无 .py 决定，其余丢弃。
# 给了范围但其中一片 .py 都没有 ⇒ PY_SCOPE_NONE=1，三段如实记 N/A（不是 PASS，也不是证据缺口）。
PY_PATHS=()
if [ "${#SCOPE_PATHS[@]}" -gt 0 ]; then
  for _sp in "${SCOPE_PATHS[@]}"; do
    case "$_sp" in
      *.py) [ -f "$ROOT/$_sp" ] && PY_PATHS+=("$_sp") ;;
      *) has_py_files "$ROOT/$_sp" && PY_PATHS+=("$_sp") ;;
    esac
  done
  unset _sp
fi
PY_SCOPE_NONE=0
PY_SCOPE=""
if [ "${#SCOPE_PATHS[@]}" -gt 0 ]; then
  if [ "${#PY_PATHS[@]}" -gt 0 ]; then PY_SCOPE="${PY_PATHS[*]}"; else PY_SCOPE_NONE=1; fi
fi

# 无 --paths 保护（issue #2）：git worktree 里的 --root 不是独立 Python 包，全仓 pytest
# 会收集到主工作树的跨任务回归（本仓实测嵌套 check-all >5min）。此时默认 SKIP test 段，
# 提示正确用法；--strict（默认）会把该 SKIP 算证据缺口，不会变成免检通道。
# 普通项目根（非 worktree）与显式 --paths 的行为不变，不误伤单包 Python 工程。
WORKTREE_ROOT=0
if [ "${#SCOPE_PATHS[@]}" -eq 0 ]; then
  _git_dir="$(git -C "$ROOT" rev-parse --path-format=absolute --git-dir 2>/dev/null || true)"
  case "$_git_dir" in
    */.git/worktrees/*) WORKTREE_ROOT=1 ;;
  esac
fi

# 根目录无扩展名的 python 入口（shebang 探到的那几个）：mypy / ruff 都按后缀选文件，
# 直接对目录跑会报 "There are no .py[i] files"（假 FAIL），`ruff check .` 则会静默漏掉它们（假绿）。
# 认出来的入口一律用 `-` 从 stdin 喂源码，名字由调用方定，不在被审仓库里造临时文件。
PY_ENTRIES=()
if [ "$LANG_SEL" = python ]; then
  for _f in "$ROOT"/*; do
    [ -f "$_f" ] && [ -x "$_f" ] || continue
    case "${_f##*/}" in *.*) continue ;; esac
    case "$(head -n 1 "$_f" 2>/dev/null)" in
      '#!'*python*) PY_ENTRIES+=("$_f") ;;
    esac
  done
  unset _f
fi
# 根目录无扩展名的 python 入口（shebang 探到的那几个）：mypy / ruff 都按后缀选文件，
# 直接对目录跑会报 "There are no .py[i] files"（假 FAIL），`ruff check .` 则会静默漏掉它们（假绿）。
#   ruff  读 stdin：`ruff check --stdin-filename <名字> -`
#   mypy  不读 stdin（`mypy -` 报 Cannot read file，实测 2.4.1），只能 `-c <源码>`
# 两者都**不在被审仓库里造临时文件**，也不给源码加 `.py` 后缀。
run_py_entries() { # $1=mypy|ruff  $2=stdin-filename（ruff 用）
  local tool="$1" name="$2" e rc=0
  for e in "${PY_ENTRIES[@]}"; do
    if [ "$tool" = mypy ]; then
      ( cd "$ROOT" && PATH="$GATE_PATH" mypy -c "$(cat "$e")" ) || rc=1
    else
      ( cd "$ROOT" && PATH="$GATE_PATH" ruff check --stdin-filename "$name" - ) < "$e" || rc=1
    fi
  done
  return $rc
}

# 根有没有 lint 配置（2026-12-07 审计 P0-1 第三点）：没有配置时 `ruff check .` 用默认规则集，
# 既有噪音几十条与本次改动无关。这不是门能自己消除的 —— 要么给仓配 lint 配置（P0-2 的
# ruff.toml），要么用 --diff-base / --paths 把收集范围收到改动面。这里只把事实打进 note。
lint_config_present() {
  local f
  for f in ruff.toml .ruff.toml pyproject.toml setup.cfg tox.ini .flake8; do
    [ -f "$ROOT/$f" ] && return 0
  done
  return 1
}

ROWS=(); FAILS=0; SKIPS=0; NAS=0; STRICT_SKIPS=0; RAN=0
SEV_CRIT=0; SEV_HIGH=0; SEV_INFO=0
# 严重度分级（2026-11-21 吸收 spec-kit 的 analyze 分级）：
#   CRITICAL = 真实失败（该跑跑了且没过，必须修才能合流）
#   HIGH     = strict 下的 SKIP（证据缺口：该跑没跑成）
#   INFO     = PASS / 非 strict 的 SKIP / N/A（知情即可）
# 分级**只增加信息，不改判定**：退出码与 GATE PASS/FAIL 的口径一字未动。
emit() { # stage status cmd rc note
  local stage="$1" st="$2" cmd="$3" rc="$4" note="${5:-}"
  # 默认 strict：SKIP 是证据缺口，最终门判 FAIL；保留 SKIP 状态以区别于工具真实 FAIL。
  local lvl="INFO" allowed=0
  case "$ALLOW_SKIP" in *" $stage "*) allowed=1 ;; esac
  if [ "$STRICT" = 1 ] && [ "$st" = SKIP ] && [ "$allowed" = 0 ]; then
    STRICT_SKIPS=$((STRICT_SKIPS + 1)); note="strict：SKIP 是证据缺口${note:+（$note）}"
    lvl="HIGH"
  elif [ "$st" = SKIP ] && [ "$allowed" = 1 ]; then
    note="${note:+$note；}allow_skip 已声明本段缺工具（项目级豁免）"
  fi
  case "$st" in
    FAIL) FAILS=$((FAILS + 1)) ;;
    SKIP) SKIPS=$((SKIPS + 1)) ;;
    N/A)  NAS=$((NAS + 1)) ;;
  esac
  [ "$st" = FAIL ] && lvl="CRITICAL"
  case "$lvl" in
    CRITICAL) SEV_CRIT=$((SEV_CRIT + 1)) ;;
    HIGH)     SEV_HIGH=$((SEV_HIGH + 1)) ;;
    *)        SEV_INFO=$((SEV_INFO + 1)) ;;
  esac
  # 字段用 US（\x1f）分隔，不用 `|`：--cmd 里带管道（如 --cmd lint="eslint . | tee log"）时，
  # `|` 会把一行切成 5 段以上 ⇒ --json 抛 ValueError 并输出 traceback（2026-11-20 修）。
  ROWS+=("$stage"$'\x1f'"$st"$'\x1f'"$cmd"$'\x1f'"$rc"$'\x1f'"$note"$'\x1f'"$lvl")
  [ "$JSON" = 1 ] && return 0
  if [ -n "$note" ]; then printf '%s %-11s %s rc=%s（%s）  [%s]\n' "$st" "$stage" "$cmd" "$rc" "$note" "$lvl"
  else printf '%s %-11s %s rc=%s  [%s]\n' "$st" "$stage" "$cmd" "$rc" "$lvl"; fi
}

mark_last_source() { # source
  [ "${#ROWS[@]}" -gt 0 ] || return 0
  local last="${ROWS[${#ROWS[@]}-1]}"
  ROWS[${#ROWS[@]}-1]="$last"$'\x1f'"$1"
}

# 探测与执行必须看到同一个 PATH：两者都跑在 `bash -c` 里，且 PATH 都被显式钉成
# 同一个值（GATE_PATH）——若探测用外层 PATH 而执行用别的 PATH，会出现
# 「探测说有、执行找不到」的真 FAIL。
#
# 2026-11-23 修（回归测试抓出）：原先两处都用 `bash -lc`（登录 shell 会读 profile），
# 而登录 shell 会把 `~/.local/bin` 加回 PATH（见 ~/.bash_profile）——
# 于是调用方给的「干净 PATH」被冲掉：本该判 INCONCLUSIVE 的场景（工具全缺）反而找到
# ruff/mypy/pytest，出了假 PASS + 假 strict FAIL。
# 修法：**不用登录 shell**（`bash -c` 不读任何 profile），PATH 原样传给探测与执行。
# 于是「探测与执行同 PATH」仍成立（两边都是调用方给的 PATH），profile 也不再偷偷换工具集。
# 副作用是 profile 里的环境（如 conda activate）不再生效——但调用方本就在已激活的 shell 里，
# PATH 里已有对应路径，不需要再走一遍 profile。
GATE_PATH="$PATH"
has() { PATH="$GATE_PATH" bash -c "command -v -- '$1' >/dev/null 2>&1"; }

run_stage() { # stage cmd...
  local stage="$1"; shift
  local cmd="$*"
  local log; log="$(mktemp)"
  ( cd "$ROOT" && PATH="$GATE_PATH" ${TIMEOUT_CMD[@]+"${TIMEOUT_CMD[@]}"} bash -c "$cmd" ) >"$log" 2>&1
  local rc=$?
  if [ "$rc" -eq 0 ]; then
    RAN=$((RAN + 1)); emit "$stage" PASS "$cmd" "$rc"; rm -f "$log"; return 0
  fi
  # allow_na_rc：某些工具用非零码表达「没有可检查对象」（如 pytest rc=5 无测试），
  # 那不是失败，也不是证据缺口 —— 按 N/A 记（2026-12-07 审计 P0-1：此前记 SKIP，strict
  # 下 SKIP 算证据缺口 ⇒ 「改动范围里没有测试」被记成 HIGH 并判 FAIL，与「工具没装」混为一谈）。
  if [ -n "${ALLOW_NA_RC:-}" ] && [ "$rc" = "$ALLOW_NA_RC" ]; then
    emit "$stage" N/A "$cmd" "$rc" "rc=$rc 表示无可检查对象"; rm -f "$log"; return 0
  fi
  RAN=$((RAN + 1)); emit "$stage" FAIL "$cmd" "$rc"
  echo "--- $stage 输出（末 30 行）---" >&2
  tail -n 30 "$log" >&2
  rm -f "$log"
  return 1
}

# ---------- exact successful test cache（2026-12-06 /btw 验收 v2） ----------
# 缓存只替代「完全相同候选树上的成功测试执行」这一件事，不替代评审判词。
# 命中条件刻意收窄：
#   · 工作树干净，tree SHA 由 git 计算；
#   · 测试命令逐字一致；
#   · 相关工具文件与 --version 指纹一致；
#   · 测试/构建配置与锁文件摘要一致。
# 任何一项算不出来、漂移或不是成功测试，都退回真实执行；失败结果永远不落缓存。
test_cache_tool_names() { # primary-tool
  {
    printf '%s\n' "$1"
    case "$LANG_SEL" in
      python) printf '%s\n' python3 python pytest mypy ruff ;;
      java) printf '%s\n' java javac mvn gradle ;;
      javascript) printf '%s\n' node npm npx ;;
      typescript) printf '%s\n' node npm npx tsc eslint ;;
      cpp) printf '%s\n' ctest cmake make ninja gcc g++ clang++ clang-format ;;
    esac
  } | sed '/^$/d' | sort -u
}

test_cache_tool_fingerprint() { # primary-tool
  local tool path real hash ver
  while IFS= read -r tool; do
    path="$(PATH="$GATE_PATH" command -v -- "$tool" 2>/dev/null || true)"
    if [ -z "$path" ]; then
      printf '%s\tMISSING\n' "$tool"
      continue
    fi
    real="$(readlink -f "$path" 2>/dev/null || printf '%s' "$path")"
    hash="$(sha256sum "$real" 2>/dev/null | awk '{print $1}')"
    ver="$(PATH="$GATE_PATH" "$tool" --version 2>&1 | head -n 1 || true)"
    printf '%s\t%s\t%s\t%s\n' "$tool" "$real" "$hash" "$ver"
  done < <(test_cache_tool_names "$1") | sha256sum | awk '{print $1}'
}

test_cache_config_digest() {
  local path rel hash
  while IFS= read -r -d '' path; do
    rel="${path#"$ROOT"/}"
    hash="$(sha256sum "$path" | awk '{print $1}')"
    printf '%s\t%s\n' "$rel" "$hash"
  done < <(
    find "$ROOT" -maxdepth 4 \
      \( -name .git -o -name node_modules -o -name .venv -o -name venv \
         -o -name build -o -name target -o -name dist -o -name __pycache__ \) -prune -o \
      -type f \( \
        -name 'pyproject.toml' -o -name 'setup.cfg' -o -name 'setup.py' \
        -o -name 'pytest.ini' -o -name 'tox.ini' -o -name 'requirements*.txt' \
        -o -name 'poetry.lock' -o -name 'uv.lock' -o -name 'Pipfile*' \
        -o -name 'package.json' -o -name 'package-lock.json' -o -name 'yarn.lock' \
        -o -name 'pnpm-lock.yaml' -o -name 'tsconfig*.json' \
        -o -name 'eslint.config.*' -o -name '.eslintrc*' \
        -o -name 'pom.xml' -o -name 'build.gradle' -o -name 'build.gradle.kts' \
        -o -name 'settings.gradle' -o -name 'settings.gradle.kts' \
        -o -name 'gradle.properties' -o -name 'mvnw' -o -name 'gradlew' \
        -o -name 'maven-wrapper.properties' -o -name 'gradle-wrapper.properties' \
        -o -name 'gradle-wrapper.jar' \
        -o -name 'CMakeLists.txt' -o -name 'Makefile' -o -name 'makefile' \
        -o -name '.clang-format' -o -name '.clang-tidy' \
        -o -name 'gate.yml' -o -name '.python-version' -o -name '.nvmrc' \
        -o -name '.java-version' \
      \) -print0 2>/dev/null | sort -z -u
  ) | sha256sum | awk '{print $1}'
}

test_cache_key() { # command primary-tool; 输出 "OK <key>" 或 "BYPASS <reason>"
  local cmd="$1" tool="$2" tree status tool_fp config_hash
  tree="$(git -C "$ROOT" rev-parse HEAD^{tree} 2>/dev/null)" || {
    echo "BYPASS not_git"; return 1;
  }
  status="$(git -C "$ROOT" status --porcelain --untracked-files=normal 2>/dev/null)" || {
    echo "BYPASS git_error"; return 1;
  }
  if [ -n "$status" ]; then echo "BYPASS dirty_tree"; return 1; fi
  tool_fp="$(test_cache_tool_fingerprint "$tool")"
  config_hash="$(test_cache_config_digest)"
  key="$(printf '%s\0' "$tree" "$cmd" "$tool_fp" "$config_hash" | sha256sum | awk '{print $1}')"
  echo "OK $key"
}

test_cache_meta() { # tree command primary-tool
  local tree="$1" cmd="$2" tool="$3" tool_fp config_hash
  tool_fp="$(test_cache_tool_fingerprint "$tool")"
  config_hash="$(test_cache_config_digest)"
  printf 'tree_sha=%s\ncommand=%s\ntool_versions=%s\nconfig_hash=%s\n' \
    "$tree" "$cmd" "$tool_fp" "$config_hash"
}

test_cache_store() { # key command primary-tool log
  local key="$1" cmd="$2" tool="$3" log="$4" dest
  dest="$TEST_CACHE_DIR/$key"
  mkdir -p "$dest" || return 1
  test_cache_meta "$(git -C "$ROOT" rev-parse HEAD^{tree} 2>/dev/null)" "$cmd" "$tool" > "$dest/meta.tmp" || return 1
  cp "$log" "$dest/test.log.tmp" || return 1
  mv "$dest/meta.tmp" "$dest/meta" || return 1
  mv "$dest/test.log.tmp" "$dest/test.log" || return 1
  : > "$dest/.complete"
}

run_test_stage() { # primary-tool command
  local tool="$1" cmd="$2" key dest log rc=0 cache_result bypass_reason tree
  if [ -z "$TEST_CACHE_DIR" ]; then
    run_stage test "$cmd"
    return $?
  fi
  cache_result="$(test_cache_key "$cmd" "$tool")" || true
  case "$cache_result" in
    "OK "*) key="${cache_result#OK }" ;;
    "BYPASS "*)
      bypass_reason="${cache_result#BYPASS }"
      echo "### TEST_CACHE result=bypass reason=${bypass_reason:-unknown}"
      run_stage test "$cmd"
      return $?
      ;;
    *) echo "### TEST_CACHE result=bypass reason=key_error"; run_stage test "$cmd"; return $? ;;
  esac
  dest="$TEST_CACHE_DIR/$key"
  tree="$(git -C "$ROOT" rev-parse HEAD^{tree})"
  if [ -f "$dest/.complete" ] && [ -f "$dest/test.log" ] \
     && cmp -s "$dest/meta" <(test_cache_meta "$tree" "$cmd" "$tool"); then
    RAN=$((RAN + 1))
    emit test PASS "$cmd" 0 "exact cache hit: $dest/test.log"
    mark_last_source CACHE
    echo "### TEST_CACHE result=hit key=$key"
    return 0
  fi

  echo "### TEST_CACHE result=miss key=$key"
  log="$(mktemp)"
  ( cd "$ROOT" && PATH="$GATE_PATH" ${TIMEOUT_CMD[@]+"${TIMEOUT_CMD[@]}"} bash -c "$cmd" ) >"$log" 2>&1
  rc=$?
  if [ "$rc" -eq 0 ]; then
    RAN=$((RAN + 1))
    emit test PASS "$cmd" "$rc"
    test_cache_store "$key" "$cmd" "$tool" "$log" \
      && echo "### TEST_CACHE stored key=$key" \
      || echo "### TEST_CACHE store=failed key=$key"
    rm -f "$log"
    return 0
  fi
  if [ -n "${ALLOW_NA_RC:-}" ] && [ "$rc" = "$ALLOW_NA_RC" ]; then
    emit test N/A "$cmd" "$rc" "rc=$rc 表示无可检查对象"
    echo "### TEST_CACHE not_stored reason=no_tests"
    rm -f "$log"
    return 0
  fi
  RAN=$((RAN + 1))
  emit test FAIL "$cmd" "$rc"
  echo "### TEST_CACHE not_stored reason=failure"
  echo "--- test 输出（末 30 行）---" >&2
  tail -n 30 "$log" >&2
  rm -f "$log"
  return 1
}

# --cmd 覆盖段的统一入口（2026-12-04 审计 P0-1）：
#   · 普通模式：照常跑项目自定义命令并计入 RAN，但给 note 标 OVERRIDE，消费方能看出该段
#     没跑内置工具；
#   · --require-evidence：评审侧强制模式，覆盖段按 SKIP 计（RAN 不增）⇒ 整体 INCONCLUSIVE，
#     杜绝「四段 --cmd true 全绿、评审拿不到任何真实证据」。
# 失败行在两种模式下都必须保留 —— FAIL 永远优先于 INCONCLUSIVE，不能被强制模式掩盖。
override_run_stage() {
  local stage="$1"; shift
  local cmd="$*"
  if [ "$REQUIRE_EVIDENCE" = 1 ]; then
    skip_stage "$stage" "$cmd" "--cmd 覆盖（--require-evidence 下不算内置证据）"
    return 0
  fi
  local rc=0
  run_stage "$stage" "$cmd" || rc=$?
  # 在已 emit 的行上追加来源标记（第 7 字段）：重 emit 会让计数翻倍，故只改 ROWS 最后一行。
  # 第 6 字段是严重度，不能覆盖 —— 否则 OVERRIDE 会吃掉 CRITICAL/INFO。
  mark_last_source OVERRIDE
  [ "$JSON" = 1 ] || echo "  ↳ OVERRIDE（该段用 --cmd 项目命令，非内置工具）" >&2
  return "$rc"
}

override_stage() {
  local stage="$1" hint="$2"
  if [ -n "${OVERRIDE[$stage]+set}" ]; then
    override_run_stage "$stage" "${OVERRIDE[$stage]}"
  else
    skip_stage "$stage" - "$hint"
  fi
}

# 该语言本就不适用这一段（不是证据缺口）⇒ N/A，--strict 下也不算失败。
na_stage() { emit "$1" "N/A" "${2:--}" 0 "${3:-该语言无此检查}"; }
skip_stage() { emit "$1" SKIP "${2:--}" 0 "${3:-}"; }

# ---------- baseline-diff 模式（票 d52 / DIR 137 §一）----------
#
# 为什么要有这个模式：既存欠账（如 bcr-nh 的 6729 条 ruff + 1 条 mypy abort）让 `--strict`
# 恒 rc=1，门「永远红」⇒ 新增违规与既存欠账混在一起看不出来，评审只能靠自觉贴证据。
# 本模式只判「本票新增」：
#   1) 从 --baseline-ref（缺省 git merge-base HEAD origin/master）用 git archive 导出基线树
#      （不在被审仓里造目录）；
#   2) 在基线树上跑同一 mypy / ruff 命令，指纹（规则码:相对路径:消息，去行号列号）排序后
#      落 <root>/docs/test/baselines/<lang>-<sha>.fp（一行一条发现、保留重复；入库可复现）；
#   3) 在本树跑同一命令，new_fp = 本树 − 基线、removed_fp = 基线 − 本树；
#   4) 逐 scope 一行 `### BASELINE_LINT …ok=yes|no`，new_fp>0 时逐条 `### BASELINE_LINT_NEW …`。
# 退出码：任一 scope new_fp>0 ⇒ 1；全 0 ⇒ 0（head_fp 仍 >0 也是 0）；一个 scope 都判不了 ⇒ 4
#（空门不得给绿，口径同本脚本的 INCONCLUSIVE）。
# 边界：不改 mypy/ruff 配置、不清理既存欠账；`.fp` **不是**豁免通道 ——
# 信任链（DIR 154 §二，d52-fix1）：**每次运行都重算基线**，与入库 .fp 逐条比对（多重集，
# cmp 级），重算≠存件 ⇒ `### BASELINE_FP_MISMATCH` + rc=1。**“自哈希自洽”不是信任依据**：
# 伪造者可以连同 count/fpsha256 一起重算来自证（评审 d7e63e02 的 logs/bypass.out 利用路径），
# 所以结构校验（文件名 sha / 头 sha / 段 count / 段 fpsha256）只当第一道粗筛：
# 不符 ⇒ `### BASELINE_FP_TAMPERED` + rc=1。工具版本漂移（当前 `--version` ≠ .fp 头）⇒
# `### BASELINE_TOOL_DRIFT` + rc=1（不得静默用旧基线）。两者都不给“跳过验证”开关：
# 要重生就删掉该 .fp 重跑（头里留了生成命令与工具版本）。
bd_scopes() {  # 本模式覆盖的 scope（票 §3 判据只到 python 的 ruff/mypy）
  case "$LANG_SEL" in python) echo "ruff mypy" ;; esac
}

bd_cmdtext() { # $1=scope -> 命令原文（写进 .fp 头与输出，评审可复跑）
  case "$1" in
    ruff) printf 'ruff check --no-cache --output-format=json %s' "${PY_SCOPE:-.}" ;;
    mypy) printf 'mypy --show-error-codes --no-pretty --no-color --no-error-summary --no-incremental --cache-dir=<tmp> %s' "${PY_SCOPE:-.}" ;;
  esac
}

# 跑同一命令：ruff 用 JSON 输出（默认 full 格式带源码片段，没法逐条提指纹），
# --no-cache 保证不在被审仓里落 .ruff_cache / .mypy_cache（评审树必须干净）。
# 基线与本树各给一份 mypy 缓存目录，避免跨树污染。rc 由调用方判（有发现时本来就非零）。
bd_run() { # $1=scope $2=tree $3=log $4=tag
  case "$1" in
    ruff)
      ( cd "$2" && PATH="$GATE_PATH" ${TIMEOUT_CMD[@]+"${TIMEOUT_CMD[@]}"} \
          ruff check --no-cache --output-format=json ${PY_SCOPE:-.} ) >"$3" 2>&1 ;;
    mypy)
      ( cd "$2" && PATH="$GATE_PATH" ${TIMEOUT_CMD[@]+"${TIMEOUT_CMD[@]}"} \
          mypy --show-error-codes --no-pretty --no-color --no-error-summary --no-incremental \
               --cache-dir="$bd_tmp/mypy-cache-$4" ${PY_SCOPE:-.} ) >"$3" 2>&1 ;;
  esac
}

bd_fps() { # $1=scope $2=tree $3=log -> 一条发现一行（排序；保留重复：同一指纹出现 N 次就是 N 行）
  python3 - "$1" "$2" "$3" <<'PYEOF'
import json, os, re, sys
scope, tree, log = sys.argv[1:4]
tree = os.path.normpath(tree)
out = []

def rel(p):
    p = os.path.normpath(p)
    if p == tree:
        return "."
    if p.startswith(tree + os.sep):
        return p[len(tree) + 1:].replace(os.sep, "/")
    return p.replace(os.sep, "/")

if scope == "ruff":
    try:
        data = json.load(open(log, encoding="utf-8"))
    except Exception as e:
        print("ERR ruff 输出不是 JSON：%s" % e, file=sys.stderr)
        sys.exit(3)
    for it in data:
        fn = it.get("filename") or ""
        p = fn if os.path.isabs(fn) else os.path.join(tree, fn)
        out.append("%s:%s:%s" % (it.get("code") or "-", rel(p),
                               " ".join((it.get("message") or "").split())))
else:
    # mypy 文本：<file>:<line>[:<col>]: error|warning|note: <msg>  [<code>]
    # 行列号可选 —— 阻断型错误（如 Duplicate module 导致的 abort）根本没有行号，
    # 只认带行号的格式会把它当「无发现」⇒ mypy 门假绿。
    # 只收 error（note 是附注），行列号一律丢掉（同一问题会随代码行移动）。
    line_re = re.compile(r"^(?P<f>.+?):(?:(?P<ln>\d+)(?::(?P<col>\d+))?:)?\s*"
                         r"(?P<sev>error|warning|note):\s*(?P<msg>.*)$")
    code_re = re.compile(r"\s*\[(?P<code>[A-Za-z0-9_-]+)\]$")
    for raw in open(log, encoding="utf-8", errors="replace"):
        raw = raw.rstrip("\n")
        m = line_re.match(raw)
        if not m or m.group("sev") != "error":
            continue
        msg, code = m.group("msg"), "mypy"
        cm = code_re.search(msg)
        if cm:
            code, msg = cm.group("code"), msg[:cm.start()]
        # 消息里可能内嵌路径（如 Duplicate module named … (also at "./x.py")）：两棵树根不同，
        # 不剥树根前缀就会把同一问题在基线与本树判成「两条」。
        msg = " ".join(msg.split()).replace(tree + "/", "")
        out.append("%s:%s:%s" % (code, rel(m.group("f")), msg))
for x in sorted(out):
    print(x)
PYEOF
}

# 多重集差分（不是集合）：同一指纹多出现一次就是新增一条 —— 否则「新增一条与既存同码同文
# 的违规」会被集合抹平（假绿）。输出 "<base_n> <head_n> <new_n> <removed_n>"，
# 并把新增 / 移除的指纹分别写进第 3、4 个参数。
bd_diff() { # $1=base.fps $2=head.fps $3=new-out $4=removed-out
  python3 - "$@" <<'PYEOF'
import sys
from collections import Counter
base, head, newout, remout = sys.argv[1:5]

def load(p):
    return Counter(l.rstrip("\n") for l in open(p, encoding="utf-8") if l.strip())

b, h = load(base), load(head)
new = sorted((h - b).elements())
rem = sorted((b - h).elements())
open(newout, "w", encoding="utf-8").write("".join(x + "\n" for x in new))
open(remout, "w", encoding="utf-8").write("".join(x + "\n" for x in rem))
print(len(list(b.elements())), len(list(h.elements())), len(new), len(rem))
PYEOF
}

# .fp 读写：read 校验后把各段指纹写到 <outdir>/<scope>.fps（顺带 .meta）；
# write 按 scope 段把 <outdir> 里的指纹组装成可复现入库件（无时间戳、无绝对路径）。
# 校验点（防「手改 .fp 即可豁免」）：头 sha == 文件名 sha（且 == 本次基线 commit 短 sha）、
# 段 count == 段内行数、段 fpsha256 == 段内内容指纹。
bd_store() { # read <fp> <sha> <outdir> | write <fp> <lang> <sha> <ref> <commit> <outdir> <scope>US<tool>US<cmd>…
  python3 - "$@" <<'PYEOF'
import hashlib, os, sys

US = "\x1f"

def body_sha(lines):
    return hashlib.sha256("".join(x + "\n" for x in lines).encode()).hexdigest()

def read_fp(path):
    g, secs, cur = {}, [], None
    for raw in open(path, encoding="utf-8"):
        line = raw.rstrip("\n")
        if not line:
            continue
        if line.startswith("# @scope "):
            cur = {"scope": line[len("# @scope "):].strip(), "h": {}, "body": []}
            secs.append(cur)
        elif line.startswith("#"):
            key, _, val = line.lstrip("#").strip().partition(":")
            (g if cur is None else cur["h"])[key.strip()] = val.strip()
        else:
            if cur is None:
                raise ValueError("指纹行出现在任何 @scope 段之前")
            cur["body"].append(line)
    return g, secs

def validate(path, want_sha):
    g, secs = read_fp(path)
    fname_sha = os.path.basename(path)[:-3].rsplit("-", 1)[-1]
    if not secs:
        raise ValueError("没有任何 @scope 段")
    if g.get("sha") != fname_sha:
        raise ValueError("头 sha=%s 与文件名 sha=%s 不一致" % (g.get("sha"), fname_sha))
    if want_sha and fname_sha != want_sha:
        raise ValueError("文件名 sha=%s 与本次基线 commit %s 不一致" % (fname_sha, want_sha))
    for s in secs:
        body = s["body"]
        if str(s["h"].get("count")) != str(len(body)):
            raise ValueError("scope=%s count=%s 与段内指纹行数 %d 不一致"
                             % (s["scope"], s["h"].get("count"), len(body)))
        if s["h"].get("fpsha256") != body_sha(body):
            raise ValueError("scope=%s fpsha256=%s 与段内内容 %s 不一致"
                             % (s["scope"], s["h"].get("fpsha256"), body_sha(body)))
    return g, secs

op = sys.argv[1]
if op == "read":
    path, want_sha, outdir = sys.argv[2:5]
    try:
        g, secs = validate(path, want_sha)
    except ValueError as e:
        print("TAMPER %s" % e)
        sys.exit(5)
    os.makedirs(outdir, exist_ok=True)
    for s in secs:
        body = sorted(s["body"])
        with open(os.path.join(outdir, s["scope"] + ".fps"), "w", encoding="utf-8") as f:
            f.write("".join(x + "\n" for x in body))
        with open(os.path.join(outdir, s["scope"] + ".meta"), "w", encoding="utf-8") as f:
            f.write("tool=%s\ncommand=%s\n" % (s["h"].get("tool", "-"), s["h"].get("command", "-")))
    print("OK " + " ".join(s["scope"] for s in secs))
    sys.exit(0)

path, lang, sha, ref, commit, outdir = sys.argv[2:8]
specs = sys.argv[8:]
sections = []
for spec in specs:
    scope, tool, cmd = spec.split(US)
    f = os.path.join(outdir, scope + ".fps")
    body = []
    if os.path.isfile(f):
        body = sorted(x.rstrip("\n") for x in open(f, encoding="utf-8") if x.strip())
    sections.append((scope, tool or "-", cmd, body))
sections.sort(key=lambda t: t[0])
out = ["# review-gate 基线指纹（review-gate.sh --baseline-diff 生成；手改会让 new_fp 判据失真，加载时校验）",
       "# lang: %s" % lang,
       "# sha: %s" % sha,
       "# base_ref: %s" % ref,
       "# base_commit: %s" % commit,
       "# 生成命令: bash apt-dir/scripts/review-gate.sh --root <项目根> --lang %s --baseline-diff --baseline-ref=%s" % (lang, ref)]
for scope, tool, cmd, body in sections:
    out.append("# @scope %s" % scope)
    out.append("# tool: %s" % tool)
    out.append("# command: %s" % cmd)
    out.append("# count: %d" % len(body))
    out.append("# fpsha256: %s" % body_sha(body))
    out.extend(body)
with open(path, "w", encoding="utf-8") as f:
    f.write("\n".join(out) + "\n")
PYEOF
}

bd_body() {
  local sc scopes src tool fpname fp fpdir base_commit base_sha ref head_commit
  local base_n head_n new_n removed_n ok sc_rc head_rc need_write=0 judged=0 failflag=0 unsupported=0
  local stored_scopes="" tool_stored tool_now stored_n recomp_n dump dump_rc _sample _stale _other
  local _cfg _bsha _hsha _odump _orc
  local -a sections=()

  scopes="$(bd_scopes)"
  if [ -z "$scopes" ]; then
    echo "### BASELINE_DIFF_UNSUPPORTED lang=$LANG_SEL（本模式当前只覆盖 python 的 mypy/ruff；其它语言请用 --cmd 逐段自证）"
    return 4
  fi
  if ! git -C "$ROOT" rev-parse --verify -q HEAD >/dev/null 2>&1; then
    echo "review-gate: --baseline-diff 需要 --root 是 git 工作树（要 git archive 导出基线树）：$ROOT" >&2
    return 2
  fi
  ref="$BASELINE_REF"
  if [ -z "$ref" ]; then
    ref="$(git -C "$ROOT" merge-base HEAD origin/master 2>/dev/null || true)"
    if [ -z "$ref" ]; then
      echo "review-gate: --baseline-diff 取不到基线（git merge-base HEAD origin/master 失败）；用 --baseline-ref=<ref> 指定" >&2
      return 2
    fi
  fi
  if ! git -C "$ROOT" rev-parse --verify -q "$ref^{commit}" >/dev/null 2>&1; then
    echo "review-gate: --baseline-ref 不存在：$ref" >&2
    return 2
  fi
  base_commit="$(git -C "$ROOT" rev-parse "$ref^{commit}")"
  base_sha="$(git -C "$ROOT" rev-parse --short=12 "$base_commit")"
  head_commit="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || true)"
  # base 身份无条件可机读（票 d59 P2-1）：此前只能从 `### BASELINE_FP path=<lang>-<sha>.fp`
  # 的文件名反推 base sha，且 --baseline-ref 写错（如 =HEAD）时静默给出 rc=0。
  echo "### BASELINE_BASE ref=$ref commit=$base_commit"
  # 自证绿通道（d52-fix1 评审 P2-1 / `BR2-self-ref-HEAD.log`、`BR3-ref-feat-contains-violation.log`）：
  # base 就是 HEAD 时两边是同一棵树，base_fp==head_fp ⇒ new_fp=0 ok=yes rc=0 —— 这不是证据而是
  # 「关验证」，且旧实现还顺手把该 sha 的 .fp 写进被审树（written=1）。判据键是 **commit**，不是
  # ref 文本（HEAD / 显式 HEAD sha / 指向 HEAD 的 tag 一视同仁）。必须在任何写盘动作之前返回。
  if [ -n "$head_commit" ] && [ "$base_commit" = "$head_commit" ]; then
    echo "review-gate: --baseline-ref 解析到 HEAD 自身（$base_commit），基线树==本树 ⇒ 无法判「本票新增」；" >&2
    echo "  改用真正的祖先（origin/master、merge-base 或显式祖先 sha）：--baseline-ref=<ancestor>" >&2
    return 2
  fi
  mkdir -p "$bd_tmp/base" "$bd_tmp/stored" "$bd_tmp/recomp" \
    || { echo "review-gate: 临时目录不可用：$bd_tmp" >&2; return 3; }
  # 基线树导出（2026-12-03 提速）：按完整 base_commit 内容寻址缓存到 git common dir。
  # 为什么不缓存到 /tmp：同一台机上多个 worktree / 多次 CI 会各自重导同一棵基线树
  # （实测并发两个 --baseline-diff 时 tar 进 D 状态 I/O 等待 > 2min）。commit 不可变，
  # 缓存命中即等价于重导；配置漂移/指纹重算/存件校验仍每次都做，信任链不变。
  # APT_BASELINE_CACHE=0 可临时关闭（诊断缓存问题时用）。
  cache_root=""
  if [ "${APT_BASELINE_CACHE:-1}" != 0 ]; then
    _common="$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
    [ -n "$_common" ] && cache_root="$_common/apt-baseline-cache/$base_commit"
  fi
  cache_hit=0
  if [ -n "$cache_root" ] && [ -f "$cache_root/.complete" ] && [ -d "$cache_root/tree" ]; then
    rm -rf "$bd_tmp/base" && mkdir -p "$bd_tmp/base"
    if cp -a "$cache_root/tree/." "$bd_tmp/base/" 2>/dev/null; then
      cache_hit=1
    fi
  fi
  if [ "$cache_hit" = 0 ]; then
    mkdir -p "$bd_tmp/base"   # 缓存未命中分支可能已 rm 过 base，必须先重建再 tar -C
    if ! git -C "$ROOT" archive --format=tar "$base_commit" | tar -xf - -C "$bd_tmp/base"; then
      echo "review-gate: 基线树导出失败（$base_commit）" >&2
      return 2
    fi
    # 原子落缓存：写 <stage>/tree + <stage>/.complete，再整体 mv 到 cache_root。
    # mv 到已存在的目录会变成「移进去」而非「替换」，所以先 rm -rf 旧 cache_root。
    if [ -n "$cache_root" ] && mkdir -p "$(dirname "$cache_root")"; then
      _stage="$(mktemp -d "${TMPDIR:-/tmp}/apt-bcache.XXXXXX")" || _stage=""
      if [ -n "$_stage" ] && mkdir -p "$_stage/tree" \
         && cp -a "$bd_tmp/base/." "$_stage/tree/" 2>/dev/null; then
        : > "$_stage/.complete"
        rm -rf "$cache_root"
        mv "$_stage" "$cache_root" 2>/dev/null || rm -rf "$_stage"
      fi
    fi
  fi
  echo "### BASELINE_CACHE base=$base_commit hit=$cache_hit"
  # 配置漂移（票 d59 P2-4 / DIR 156 §二-4）：本模式比的是「同一命令在 base/head 两树的指纹差」，
  # 若分支里改了 ruff/mypy 配置（§4 明文禁止但无机检），新增违规会被配置忽略成 new_fp=0 ⇒ 假绿。
  # 只比「存在者」的 sha256：两侧都没有该文件（纯脚本仓）不算漂移，缺/多一侧算（配置在分支里被增删）。
  for _cfg in pyproject.toml ruff.toml .ruff.toml; do
    _bsha="-"; _hsha="-"
    [ -f "$bd_tmp/base/$_cfg" ] && _bsha="$(sha256sum "$bd_tmp/base/$_cfg" | awk '{print $1}')"
    [ -f "$ROOT/$_cfg" ] && _hsha="$(sha256sum "$ROOT/$_cfg" | awk '{print $1}')"
    [ "$_bsha" = "$_hsha" ] && continue
    echo "### BASELINE_CONFIG_DRIFT path=$_cfg base_sha256=$_bsha head_sha256=$_hsha"
    failflag=1
  done
  fpdir="$ROOT/docs/test/baselines"; fpname="$LANG_SEL-$base_sha.fp"; fp="$fpdir/$fpname"
  mkdir -p "$fpdir" || { echo "review-gate: 无法创建 $fpdir" >&2; return 2; }

  # 已有 .fp ⇒ 先做结构粗筛（文件名 sha / 头 sha / 段 count / 段 fpsha256）。
  # 注意：结构自洽**不是**信任依据（DIR 154 §二）—— 伪造者可以连带 count/fpsha256 一起
  # 重算来自证；真正的判据在下面每个 scope 的「重算基线 vs 存件逐条比对」。
  if [ -f "$fp" ]; then
    dump="$(bd_store read "$fp" "$base_sha" "$bd_tmp/stored" 2>&1)"; dump_rc=$?
    case "$dump_rc" in
      0) stored_scopes=" ${dump#OK } " ;;
      5) echo "### BASELINE_FP_TAMPERED scope=all fp=docs/test/baselines/$fpname reason=${dump#TAMPER }"; return 1 ;;
      *) echo "review-gate: 读基线指纹失败（$fp）：$dump" >&2; return 3 ;;
    esac
  fi

  for sc in $scopes; do
    if ! has "$sc"; then
      echo "### BASELINE_DIFF_UNSUPPORTED scope=$sc reason=$sc 未安装"
      unsupported=1
      continue
    fi
    # 1) 无条件重算基线（默认验证路径：存件是否存在都要重算，不看自哈希只看重算值）
    bd_run "$sc" "$bd_tmp/base" "$bd_tmp/$sc.base.log" base; sc_rc=$?
    if ! bd_fps "$sc" "$bd_tmp/base" "$bd_tmp/$sc.base.log" > "$bd_tmp/recomp/$sc.fps"; then
      echo "### BASELINE_DIFF_UNSUPPORTED scope=$sc reason=基线命令输出无法解析"
      unsupported=1
      continue
    fi
    if [ "$sc_rc" -ge 2 ] && [ ! -s "$bd_tmp/recomp/$sc.fps" ]; then
      echo "### BASELINE_DIFF_UNSUPPORTED scope=$sc reason=基线命令失败且无可解析问题（rc=$sc_rc）"
      unsupported=1
      continue
    fi
    tool_now="$(PATH="$GATE_PATH" "$sc" --version 2>/dev/null | head -n 1)"
    tool="$tool_now"; src=recomputed
    # 2) 有存件 ⇒ 先比工具版本，再逐条比对重算值与存件（任一项不符即判红，绝不静默采用旧基线）
    case "$stored_scopes" in
      *" $sc "*)
        tool_stored="$(sed -n 's/^tool=//p' "$bd_tmp/stored/$sc.meta" 2>/dev/null | head -n 1)"
        if [ "$tool_stored" != "$tool_now" ]; then
          echo "### BASELINE_TOOL_DRIFT scope=$sc path=docs/test/baselines/$fpname fp_tool=${tool_stored:--} current_tool=${tool_now:--}"
          echo "review-gate: .fp 头的工具版本与本机不一致，旧基线不得静默使用；用同一版本重算：" >&2
          echo "  rm -f docs/test/baselines/$fpname && bash apt-dir/scripts/review-gate.sh --root <项目根> --lang $LANG_SEL --baseline-diff --baseline-ref=$base_sha" >&2
          return 1
        fi
        stored_n="$(awk 'END{print NR}' "$bd_tmp/stored/$sc.fps")"
        recomp_n="$(awk 'END{print NR}' "$bd_tmp/recomp/$sc.fps")"
        if ! cmp -s "$bd_tmp/stored/$sc.fps" "$bd_tmp/recomp/$sc.fps"; then
          _sample="$(diff "$bd_tmp/stored/$sc.fps" "$bd_tmp/recomp/$sc.fps" 2>/dev/null \
                     | sed -n 's/^[<>] //p' | head -n 1)"
          echo "### BASELINE_FP_MISMATCH scope=$sc path=docs/test/baselines/$fpname stored_fp=$stored_n recomputed_fp=$recomp_n"
          [ -n "$_sample" ] && echo "### BASELINE_FP_MISMATCH_SAMPLE scope=$sc fp=$_sample"
          echo "review-gate: 入库 .fp 与重算基线不一致（存件被改过或工具/环境不同），不得用它判 new_fp；" >&2
          echo "  确认后重生：rm -f docs/test/baselines/$fpname 再跑一次 --baseline-diff（头里留生成命令与工具版本）" >&2
          return 1
        fi
        echo "### BASELINE_FP_VERIFY scope=$sc stored_fp=$stored_n recomputed_fp=$recomp_n match=yes"
        src=stored+verified ;;
      *) need_write=1 ;;
    esac

    bd_run "$sc" "$ROOT" "$bd_tmp/$sc.head.log" head; head_rc=$?
    if ! bd_fps "$sc" "$ROOT" "$bd_tmp/$sc.head.log" > "$bd_tmp/$sc.head.fps"; then
      echo "### BASELINE_DIFF_UNSUPPORTED scope=$sc reason=本树命令输出无法解析"
      unsupported=1
      continue
    fi
    if [ "$head_rc" -ge 2 ] && [ ! -s "$bd_tmp/$sc.head.fps" ]; then
      echo "### BASELINE_DIFF_UNSUPPORTED scope=$sc reason=本树命令失败且无可解析问题（rc=$head_rc）"
      unsupported=1
      continue
    fi
    sort "$bd_tmp/recomp/$sc.fps" > "$bd_tmp/$sc.base.sorted"
    sort "$bd_tmp/$sc.head.fps" > "$bd_tmp/$sc.head.sorted"
    if ! bd_diff "$bd_tmp/$sc.base.sorted" "$bd_tmp/$sc.head.sorted" \
                 "$bd_tmp/$sc.new" "$bd_tmp/$sc.removed" > "$bd_tmp/$sc.counts"; then
      echo "### BASELINE_DIFF_UNSUPPORTED scope=$sc reason=指纹差分失败"
      unsupported=1
      continue
    fi
    read -r base_n head_n new_n removed_n < "$bd_tmp/$sc.counts"
    ok=no
    [ "$new_n" -eq 0 ] && [ "$head_n" -le "$base_n" ] && ok=yes
    judged=$((judged + 1)); [ "$ok" = yes ] || failflag=1
    echo "### BASELINE_LINT scope=$sc base_fp=$base_n head_fp=$head_n new_fp=$new_n removed_fp=$removed_n ok=$ok"
    while IFS= read -r _line; do
      [ -n "$_line" ] || continue
      echo "### BASELINE_LINT_NEW scope=$sc fp=$_line file=$(printf '%s' "$_line" | awk -F: '{print $2}')"
    done < "$bd_tmp/$sc.new"
    echo "### BASELINE_FP scope=$sc path=docs/test/baselines/$fpname fp_lines=$base_n source=$src"
    sections+=("$sc"$'\x1f'"$tool"$'\x1f'"$(bd_cmdtext "$sc")")
  done

  if [ "$need_write" = 1 ] && [ "${#sections[@]}" -gt 0 ]; then
    bd_store write "$fp" "$LANG_SEL" "$base_sha" "${BASELINE_REF:-merge-base(HEAD,origin/master)=$base_sha}" \
      "$base_commit" "$bd_tmp/recomp" ${sections[@]+"${sections[@]}"} >/dev/null \
      || { echo "review-gate: 写基线指纹失败：$fp" >&2; return 3; }
  fi
  # STALE 清理（DIR 154 §三-1 收窄 + 票 d59 P2-3）：验证路径**也跑** —— canonical .fp 已在场
  # （need_write=0）时，本 sha 的中断遗留件（写到一半的 .fp.tmp / 手工备份 .fp.orig|.fp.bak）
  # 此前永久滞留且无提示（`X1-leftover-with-canonical-present.log`）。仍**只允许动本 lang、本 sha**
  # 的遗留件，且只限这三个后缀；本体 $fp 不走 rm（写路径由 bd_store 覆写）。
  # 其它 sha 的 .fp 是并行 MR 已入库的基线，删掉就是毁别人的证据 —— 禁删（下文 KEPT 段）。
  for _stale in "$fpdir/$LANG_SEL-$base_sha"*.fp.tmp \
                "$fpdir/$LANG_SEL-$base_sha"*.fp.orig \
                "$fpdir/$LANG_SEL-$base_sha"*.fp.bak; do
    [ -e "$_stale" ] || continue
    [ "$_stale" = "$fp" ] && continue
    rm -f "$_stale" && echo "### BASELINE_FP_STALE path=${_stale#"$ROOT"/} action=removed"
  done
  # 其它 sha 的存件一律保留，并如实报告（不能让 STALE 清理被读成「同 lang 全清」）。
  # 保留前先过结构校验（票 d59 P2-2 / `V1b-forged-and-renamed-selfconsistent.log`）：此前只按
  # 文件名列出即报 KEPT，任一手写/伪造的 `<lang>-<任意 sha>.fp`（含假段）被静默当合法入库件留存。
  # 校验**不看 want_sha**（是别的 sha，只查段完整性：头 sha==文件名 sha、段 count、段 fpsha256）；
  # 合法件只读、逐字节不动（sha256 前后同值）。不通过 ⇒ 非零退出（伪造件不许混在入库目录）。
  for _other in "$fpdir/$LANG_SEL"-*.fp; do
    [ -e "$_other" ] || continue
    [ "$_other" = "$fp" ] && continue
    _odump="$(bd_store read "$_other" "" "$bd_tmp/foreign" 2>&1)"; _orc=$?
    if [ "$_orc" != 0 ]; then
      echo "### BASELINE_FP_FOREIGN_INVALID path=${_other#"$ROOT"/} reason=$(printf '%s' "${_odump#TAMPER }" | head -n 1)"
      failflag=1
      continue
    fi
    echo "### BASELINE_FP_KEPT path=${_other#"$ROOT"/} action=retained"
  done
  if [ -f "$fp" ]; then
    echo "### BASELINE_FP_FILE path=docs/test/baselines/$fpname sha256=$(sha256sum "$fp" | awk '{print $1}') written=$need_write"
  fi

  [ "$failflag" = 1 ] && return 1
  # 有 scope 判不了（工具缺失、输出不可解析）⇒ 证据不全，不能因为其余 scope 净额为零就给绿：
  # 否则摘掉 mypy 就能绕过该 scope 的全部新增判定。
  [ "$unsupported" = 1 ] && return 4
  [ "$judged" -gt 0 ] || return 4
  return 0
}

# 结果行（票 d59 P2-5 / d52-fix1 评审 P2-5 `V3`/`D2`）：scope 顺序 ruff→mypy，mypy 判红时前一行
# 已经打了 `### BASELINE_LINT scope=ruff … ok=yes`，下游只 grep 单 scope 会误读成通过。
# 用一个薄包装保证**每条返回路径**（0/1/2/3/4）末尾都恰打一行 `### BASELINE_DIFF_RESULT rc=<n>`，
# 多 scope 失败也只有 1 行；原有 `### BASELINE_LINT`/`### BASELINE_FP*` 行格式一律不动。
baseline_diff_mode() {
  local _bd_rc
  bd_body; _bd_rc=$?
  echo "### BASELINE_DIFF_RESULT rc=$_bd_rc"
  return "$_bd_rc"
}

if [ "$BASELINE_DIFF" = 1 ]; then
  bd_tmp="$(mktemp -d "${TMPDIR:-/tmp}/review-gate-bdiff.XXXXXX")" \
    || { echo "review-gate: 临时目录创建失败" >&2; exit 3; }
  trap 'rm -rf "$bd_tmp"' EXIT INT TERM
  baseline_diff_mode; bd_rc=$?
  exit "$bd_rc"
fi

# ---------- 0) 规范基线（本地副本） ----------
if [ "$LANG_SEL" = unknown ]; then
  skip_stage baseline - "语言未识别，标 [BASELINE_MISSING]"
elif [ -n "$BASELINE_DIR" ] && [ -s "$BASELINE_DIR/$LANG_SEL.md" ]; then
  emit baseline PASS "$BASELINE_DIR/$LANG_SEL.md" 0
else
  skip_stage baseline - "基线缺失，标 [BASELINE_MISSING]"
fi

case "$LANG_SEL" in
  python)
    if [ -n "${OVERRIDE[typecheck]+set}" ]; then override_run_stage typecheck "${OVERRIDE[typecheck]}" || true
    elif [ "$PY_SCOPE_NONE" = 1 ]; then
      na_stage typecheck "收集范围内没有 .py（${SCOPE_PATHS[*]}），mypy 无可检查对象"
    elif [ "${#PY_ENTRIES[@]}" -gt 0 ] && has mypy; then
      if run_py_entries mypy "" >/dev/null 2>&1; then
        RAN=$((RAN + 1)); emit typecheck PASS "mypy -c（${#PY_ENTRIES[@]} 个无扩展名入口）" 0
      else
        RAN=$((RAN + 1)); emit typecheck FAIL "mypy -c（${#PY_ENTRIES[@]} 个无扩展名入口）" 1
        run_py_entries mypy "" >&2 || true
      fi
    elif has mypy; then run_stage typecheck mypy ${PY_SCOPE:-.} || true
    elif has pyright; then run_stage typecheck pyright ${PY_SCOPE} || true
    else skip_stage typecheck - "mypy/pyright 未安装"; fi
    if [ -n "${OVERRIDE[lint]+set}" ]; then override_run_stage lint "${OVERRIDE[lint]}" || true
    elif [ "$PY_SCOPE_NONE" = 1 ] && [ "${#PY_ENTRIES[@]}" -eq 0 ]; then
      na_stage lint "收集范围内没有 .py（${SCOPE_PATHS[*]}），ruff 无可检查对象"
    elif [ "${#PY_ENTRIES[@]}" -gt 0 ] && has ruff; then
      if run_py_entries ruff "${PY_ENTRIES[0]##*/}" >/dev/null 2>&1; then
        RAN=$((RAN + 1)); emit lint PASS "ruff check --stdin-filename（${#PY_ENTRIES[@]} 个无扩展名入口）" 0
      else
        RAN=$((RAN + 1)); emit lint FAIL "ruff check --stdin-filename（${#PY_ENTRIES[@]} 个无扩展名入口）" 1
        run_py_entries ruff "${PY_ENTRIES[0]##*/}" >&2 || true
      fi
    elif has ruff; then
      # 根无 lint 配置时 `ruff check .` 用默认规则集，全仓既有噪音与本次改动无关（本仓实测 48 项，
      # 全在未改动的 tests/ 里）。此时收窄到「相对分叉点的改动文件」，与 --diff-base 同一套事实。
      LINT_SCOPE="${PY_SCOPE:-.}"
      LINT_NOTE=""
      if [ -z "$PY_SCOPE" ] && ! lint_config_present; then
        _lc_base="$(git -C "$ROOT" merge-base HEAD origin/master 2>/dev/null || true)"
        if [ -n "$_lc_base" ]; then
          _lc_files=()
          while IFS= read -r _f; do
            [ -n "$_f" ] || continue
            case "$_f" in *.py) [ -f "$ROOT/$_f" ] && _lc_files+=("$_f") ;; esac
          done < <(
            {
              git -C "$ROOT" diff --name-only "$_lc_base" 2>/dev/null || true
              git -C "$ROOT" ls-files --others --exclude-standard 2>/dev/null || true
            } | sort -u
          )
          if [ "${#_lc_files[@]}" -gt 0 ] && [ "${#_lc_files[@]}" -le 200 ]; then
            LINT_SCOPE="$(printf '%s ' ${_lc_files[@]+"${_lc_files[@]}"})"
            LINT_NOTE="根无 lint 配置 ⇒ 只查改动文件（${#_lc_files[@]} 个，vs $(printf '%.12s' "$_lc_base")）"
          fi
          unset _lc_files _f
        fi
        unset _lc_base
      fi
      run_stage lint "ruff check $LINT_SCOPE" || true
      [ -n "$LINT_NOTE" ] && echo "### NOTE lint：$LINT_NOTE"
      unset LINT_SCOPE LINT_NOTE
    elif has flake8; then run_stage lint flake8 ${PY_SCOPE:-.} || true
    else skip_stage lint - "ruff/flake8 未安装"; fi
    # 探测与执行必须一致（2026-11-17 修）：此前探测 `pytest` 二进制、执行 `python3 -m pytest`
    # ——两者可指向不同解释器，探测说有、执行报 "No module named pytest" ⇒ 假 FAIL。
    # 2026-11-21 再修：$PY_GATE 只为「能读 gate.yml（要 PyYAML）」挑解释器，未必带 pytest
    # （多解释器机器上极易挑到 /usr/bin/python3）⇒ test 段被 SKIP、整门变 rc=4 INCONCLUSIVE。
    # 现在 test 段单独解析一个「同时有 pytest」的解释器，探测与执行都用它；找不到再回退二进制。
    PY_TEST="$PY_GATE"
    if ! "$PY_TEST" -c 'import pytest' >/dev/null 2>&1; then
      for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
        if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import pytest' >/dev/null 2>&1; then PY_TEST="$c"; break; fi
      done
    fi
    if [ -n "${OVERRIDE[test]+set}" ]; then override_run_stage test "${OVERRIDE[test]}" || true
    elif [ "$PY_SCOPE_NONE" = 1 ]; then
      na_stage test "收集范围内没有 .py（${SCOPE_PATHS[*]}），pytest 无可收集对象"
    elif [ "$WORKTREE_ROOT" = 1 ]; then
      skip_stage test - "worktree 未给 --paths ⇒ 不收集整个仓；用 --paths <改动子树> 指定收集范围（strict 下算证据缺口）"
    elif [ "$LANG_SUB" = 1 ] && [ -z "$PY_SCOPE" ]; then
      skip_stage test - "Python 面在子目录，未给 --paths ⇒ 不收集整个仓；用 --paths <子树> 指定收集范围"
    elif "$PY_TEST" -c 'import pytest' >/dev/null 2>&1; then
      ALLOW_NA_RC=5; run_test_stage "$PY_TEST" "$PY_TEST -m pytest -q ${PY_SCOPE}" || true; ALLOW_NA_RC=""
    elif has pytest; then
      ALLOW_NA_RC=5; run_test_stage pytest "pytest -q ${PY_SCOPE}" || true; ALLOW_NA_RC=""
    else skip_stage test - "pytest 未安装"; fi
    ;;
  typescript)
    if [ -n "${OVERRIDE[typecheck]+set}" ]; then override_run_stage typecheck "${OVERRIDE[typecheck]}" || true
    elif [ -f "$ROOT/tsconfig.json" ] && [ -x "$ROOT/node_modules/.bin/tsc" ]; then run_stage typecheck ./node_modules/.bin/tsc --noEmit || true
    elif [ -f "$ROOT/tsconfig.json" ] && has tsc; then run_stage typecheck tsc --noEmit || true
    else skip_stage typecheck - "无 tsconfig.json 或 tsc 未安装"; fi
    if [ -n "${OVERRIDE[lint]+set}" ]; then override_run_stage lint "${OVERRIDE[lint]}" || true
    elif [ -x "$ROOT/node_modules/.bin/eslint" ]; then run_stage lint ./node_modules/.bin/eslint . || true
    elif has eslint; then run_stage lint eslint . || true
    else skip_stage lint - "eslint 未安装"; fi
    if [ -n "${OVERRIDE[test]+set}" ]; then override_run_stage test "${OVERRIDE[test]}" || true
    elif has node && [ -f "$ROOT/package.json" ] && grep -q '"test"[[:space:]]*:' "$ROOT/package.json"; then run_test_stage npm "npm test --silent" || true
    else skip_stage test - "package.json 无 test 脚本"; fi
    ;;
  javascript)
    na_stage typecheck "JS 无独立类型检查（需 TS 或 JSDoc + checkJs）"
    if [ -n "${OVERRIDE[lint]+set}" ]; then override_run_stage lint "${OVERRIDE[lint]}" || true
    elif [ -x "$ROOT/node_modules/.bin/eslint" ]; then run_stage lint ./node_modules/.bin/eslint . || true
    elif has eslint; then run_stage lint eslint . || true
    else skip_stage lint - "eslint 未安装"; fi
    if [ -n "${OVERRIDE[test]+set}" ]; then override_run_stage test "${OVERRIDE[test]}" || true
    elif has node && [ -f "$ROOT/package.json" ] && grep -q '"test"[[:space:]]*:' "$ROOT/package.json"; then run_test_stage npm "npm test --silent" || true
    else skip_stage test - "package.json 无 test 脚本"; fi
    ;;
  java)
    if [ -n "${OVERRIDE[typecheck]+set}" ]; then override_run_stage typecheck "${OVERRIDE[typecheck]}" || true
    elif [ -f "$ROOT/pom.xml" ] && has mvn; then run_stage typecheck mvn -q -DskipTests compile || true
    elif [ -f "$ROOT/build.gradle" ] && has gradle; then run_stage typecheck gradle compileJava -q || true
    elif [ -f "$ROOT/build.gradle.kts" ] && has gradle; then run_stage typecheck gradle compileJava -q || true
    else skip_stage typecheck - "无 pom.xml/build.gradle 或构建工具未安装"; fi
    override_stage lint "checkstyle 配置因项目而异，按项目命令用 --cmd lint=... 指定"
    if [ -n "${OVERRIDE[test]+set}" ]; then override_run_stage test "${OVERRIDE[test]}" || true
    elif [ -f "$ROOT/pom.xml" ] && has mvn; then run_test_stage mvn "mvn -q test" || true
    elif has gradle; then run_test_stage gradle "gradle test -q" || true
    else skip_stage test - "构建工具未安装"; fi
    ;;
  cpp)
    override_stage typecheck "C++ 编译入口因项目而异，按项目命令用 --cmd typecheck=... 指定"
    cpp_files="$(git -C "$ROOT" ls-files '*.cc' '*.cpp' '*.cxx' '*.h' '*.hpp' 2>/dev/null | head -200 || true)"
    if [ -n "${OVERRIDE[lint]+set}" ]; then override_run_stage lint "${OVERRIDE[lint]}" || true
    elif [ -f "$ROOT/.clang-format" ] && has clang-format && [ -n "$cpp_files" ]; then
      run_stage lint clang-format --dry-run --Werror $cpp_files || true
    else
      skip_stage lint - "无 .clang-format、无源文件或 clang-format 未安装"
    fi
    if [ -n "${OVERRIDE[test]+set}" ]; then override_run_stage test "${OVERRIDE[test]}" || true
    elif [ -d "$ROOT/build" ] && has ctest; then run_test_stage ctest "ctest --test-dir build --output-on-failure" || true
    else skip_stage test - "无 build 目录或 ctest 未安装"; fi
    ;;
  unknown)
    na_stage typecheck "-" "语言未识别"
    na_stage lint "-" "语言未识别"
    na_stage test "-" "语言未识别"
    ;;
esac

# ---------- 判定 ----------
# RAN 只由 run_stage 的真实 PASS/FAIL 增加；baseline 与 strict SKIP 都不是执行证据。
if [ "$FAILS" -gt 0 ]; then
  VERDICT="FAIL"; RC=1
elif [ "$RAN" -eq 0 ]; then
  VERDICT="INCONCLUSIVE"; RC=4
elif [ "$STRICT_SKIPS" -gt 0 ]; then
  VERDICT="FAIL"; RC=1
else
  VERDICT="PASS"; RC=0
fi

if [ "$JSON" = 1 ]; then
  # JSON 生成失败必须非零退出：此前 traceback 只进 stderr、脚本仍按 RC 退出 0，
  # 消费方看到「GATE PASS」却拿不到 JSON（2026-11-20 修）。
  if ! python3 - "$FAILS" "$RAN" "$SKIPS" "$NAS" "$STRICT_SKIPS" "$VERDICT" "$SEV_CRIT" "$SEV_HIGH" "$SEV_INFO" "${ROWS[@]+"${ROWS[@]}"}" <<'PY'
import json, sys
fails = int(sys.argv[1]); ran = int(sys.argv[2]); skips = int(sys.argv[3])
nas = int(sys.argv[4]); strict_skips = int(sys.argv[5]); verdict = sys.argv[6]
sev = {"CRITICAL": int(sys.argv[7]), "HIGH": int(sys.argv[8]), "INFO": int(sys.argv[9])}
rows = []
for r in sys.argv[10:]:
    parts = (r.split("\x1f") + ["", "", "", "", "", "", ""])[:7]
    stage, st, cmd, rc, note, lvl, source = parts
    try:
        rc_num = int(rc or 0)
    except ValueError:
        rc_num = -1
    row = {"stage": stage, "status": st, "command": cmd, "rc": rc_num, "note": note}
    if source:
        row["source"] = source
    rows.append(row)
print(json.dumps({"gate": verdict, "fails": fails, "ran": ran, "skipped": skips,
                  "na": nas, "strict_skips": strict_skips, "severity": sev,
                  "stages": rows}, ensure_ascii=False, indent=2))
PY
  then
    echo "review-gate: --json 输出生成失败（内部错误，不能当作门禁结论）" >&2
    exit 1
  fi
else
  # 严重度汇总（只增加信息，不改判定口径）
  echo "SEVERITY CRITICAL=$SEV_CRIT HIGH=$SEV_HIGH MEDIUM=0 INFO=$SEV_INFO"
  case "$VERDICT" in
    FAIL) echo "GATE FAIL（真实失败 $FAILS 段；strict 证据缺口 $STRICT_SKIPS 段）" ;;
    INCONCLUSIVE) echo "GATE INCONCLUSIVE（$RAN 段可执行检查实际跑过；$SKIPS 段缺证据、$NAS 段不适用 —— 不能据此判 PASS）" ;;
    PASS) echo "GATE PASS" ;;
  esac
fi
exit "$RC"
