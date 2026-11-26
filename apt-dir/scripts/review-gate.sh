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
#                       [--timeout <sec>] [--baseline-dir <dir>] [--strict]
#   --cmd 可覆盖某段命令（如 --cmd lint="npx eslint src"），主要用于项目自定义命令与自测。
#   --lang 缺省 auto：按清单文件推断主语言；多语言仓库用 --lang 逐个跑。
#   --paths（别名 --lang-path）把「语言探测」与「python 段的收集范围」限定到 --root 下的子树；
#           可重复，也可逗号分隔。用于「产品是 java/cpp、代码在 tools/**/*.py」的仓（票 170）：
#           不给 --paths 时，pytest 会把全仓 .py 交给收集器，把脚本式测试（import 期 sys.exit）
#           当成用例 ⇒ 门从「永远 INCONCLUSIVE」变「永远 FAIL」。
#   --baseline-dir 指定规范基线目录；缺省按候选顺序探测（见下方 BASELINE 段）。
#   --strict 把「该跑却没跑成」的 SKIP 也算失败（默认）；--no-strict 恢复旧的宽松判定。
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
    --timeout) TIMEOUT="${2:?missing seconds}"; shift ;;
    --cmd) k="${2:?missing stage=command}"; shift
           OVERRIDE["${k%%=*}"]="${k#*=}" ;;
    -*) echo "unknown arg: $1" >&2; exit 2 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
  shift
done
ROOT="$(cd -P "$ROOT" 2>/dev/null && pwd -P)" || { echo "review-gate: 目录不存在" >&2; exit 2; }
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

DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

# ---------- BASELINE：规范基线目录探测 ----------
#
# 基线是 apt-reviewer/references/ 的本地副本（离线可读，评审不联网检索规范）。
# 难点：安装布局有两种，评审的 --root 又是第三个位置：
#   · 技能仓本体：<repo>/apt-dir/scripts/review-gate.sh ⇒ 基线在 <repo>/apt-reviewer/references
#   · link 安装：$DIR 经 cd -P 解析回仓内真实路径 ⇒ 同上
#   · copy 安装：<target>/apt-dir/scripts/review-gate.sh ⇒ 基线在 <target>/.codebuddy/skills/apt-reviewer/references
#   · --root <worktree>：worktree 里没有装好的技能目录 ⇒ 要回主工作树找
# 故按「根 × 相对路径」矩阵探测，不用单个猜测路径（2026-11-17 修：copy 模式 +
# worktree 根曾静默 SKIP 掉基线 ⇒ 空门给绿）。
# 显式覆盖优先：--baseline-dir > APT_BASELINE_DIR 环境变量。
MAIN_ROOT=""
if common="$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"; then
  case "$common" in */.git) MAIN_ROOT="${common%/.git}" ;; esac
fi
BASE_RELS="apt-reviewer/references \
.codebuddy/skills/apt-reviewer/references \
.agents/skills/apt-reviewer/references \
.claude/skills/apt-reviewer/references \
.hermes/skills/apt-reviewer/references \
.opencode/skills/apt-reviewer/references \
.pi/agent/skills/apt-reviewer/references"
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
  # allow_skip_rc：某些工具用非零码表达「没有可检查对象」（如 pytest rc=5 无测试），
  # 那不是失败，按 SKIP 记并写进 note，避免假 FAIL 逼实现者造测试。
  if [ -n "${ALLOW_SKIP_RC:-}" ] && [ "$rc" = "$ALLOW_SKIP_RC" ]; then
    emit "$stage" SKIP "$cmd" "$rc" "rc=$rc 表示无可检查对象"; rm -f "$log"; return 0
  fi
  RAN=$((RAN + 1)); emit "$stage" FAIL "$cmd" "$rc"
  echo "--- $stage 输出（末 30 行）---" >&2
  tail -n 30 "$log" >&2
  rm -f "$log"
  return 1
}

override_stage() {
  local stage="$1" hint="$2"
  if [ -n "${OVERRIDE[$stage]+set}" ]; then
    run_stage "$stage" "${OVERRIDE[$stage]}"
  else
    skip_stage "$stage" - "$hint"
  fi
}

# 该语言本就不适用这一段（不是证据缺口）⇒ N/A，--strict 下也不算失败。
na_stage() { emit "$1" "N/A" "${2:--}" 0 "${3:-该语言无此检查}"; }
skip_stage() { emit "$1" SKIP "${2:--}" 0 "${3:-}"; }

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
    if [ -n "${OVERRIDE[typecheck]+set}" ]; then run_stage typecheck "${OVERRIDE[typecheck]}" || true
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
    if [ -n "${OVERRIDE[lint]+set}" ]; then run_stage lint "${OVERRIDE[lint]}" || true
    elif [ "${#PY_ENTRIES[@]}" -gt 0 ] && has ruff; then
      if run_py_entries ruff "${PY_ENTRIES[0]##*/}" >/dev/null 2>&1; then
        RAN=$((RAN + 1)); emit lint PASS "ruff check --stdin-filename（${#PY_ENTRIES[@]} 个无扩展名入口）" 0
      else
        RAN=$((RAN + 1)); emit lint FAIL "ruff check --stdin-filename（${#PY_ENTRIES[@]} 个无扩展名入口）" 1
        run_py_entries ruff "${PY_ENTRIES[0]##*/}" >&2 || true
      fi
    elif has ruff; then run_stage lint ruff check ${PY_SCOPE:-.} || true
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
    if [ -n "${OVERRIDE[test]+set}" ]; then run_stage test "${OVERRIDE[test]}" || true
    elif [ "$LANG_SUB" = 1 ] && [ -z "$PY_SCOPE" ]; then
      skip_stage test - "Python 面在子目录，未给 --paths ⇒ 不收集整个仓；用 --paths <子树> 指定收集范围"
    elif "$PY_TEST" -c 'import pytest' >/dev/null 2>&1; then
      ALLOW_SKIP_RC=5; run_stage test "$PY_TEST" -m pytest -q ${PY_SCOPE} || true; ALLOW_SKIP_RC=""
    elif has pytest; then
      ALLOW_SKIP_RC=5; run_stage test pytest -q ${PY_SCOPE} || true; ALLOW_SKIP_RC=""
    else skip_stage test - "pytest 未安装"; fi
    ;;
  typescript)
    if [ -n "${OVERRIDE[typecheck]+set}" ]; then run_stage typecheck "${OVERRIDE[typecheck]}" || true
    elif [ -f "$ROOT/tsconfig.json" ] && [ -x "$ROOT/node_modules/.bin/tsc" ]; then run_stage typecheck ./node_modules/.bin/tsc --noEmit || true
    elif [ -f "$ROOT/tsconfig.json" ] && has tsc; then run_stage typecheck tsc --noEmit || true
    else skip_stage typecheck - "无 tsconfig.json 或 tsc 未安装"; fi
    if [ -n "${OVERRIDE[lint]+set}" ]; then run_stage lint "${OVERRIDE[lint]}" || true
    elif [ -x "$ROOT/node_modules/.bin/eslint" ]; then run_stage lint ./node_modules/.bin/eslint . || true
    elif has eslint; then run_stage lint eslint . || true
    else skip_stage lint - "eslint 未安装"; fi
    if [ -n "${OVERRIDE[test]+set}" ]; then run_stage test "${OVERRIDE[test]}" || true
    elif has node && [ -f "$ROOT/package.json" ] && grep -q '"test"[[:space:]]*:' "$ROOT/package.json"; then run_stage test npm test --silent || true
    else skip_stage test - "package.json 无 test 脚本"; fi
    ;;
  javascript)
    na_stage typecheck "JS 无独立类型检查（需 TS 或 JSDoc + checkJs）"
    if [ -n "${OVERRIDE[lint]+set}" ]; then run_stage lint "${OVERRIDE[lint]}" || true
    elif [ -x "$ROOT/node_modules/.bin/eslint" ]; then run_stage lint ./node_modules/.bin/eslint . || true
    elif has eslint; then run_stage lint eslint . || true
    else skip_stage lint - "eslint 未安装"; fi
    if [ -n "${OVERRIDE[test]+set}" ]; then run_stage test "${OVERRIDE[test]}" || true
    elif has node && [ -f "$ROOT/package.json" ] && grep -q '"test"[[:space:]]*:' "$ROOT/package.json"; then run_stage test npm test --silent || true
    else skip_stage test - "package.json 无 test 脚本"; fi
    ;;
  java)
    if [ -n "${OVERRIDE[typecheck]+set}" ]; then run_stage typecheck "${OVERRIDE[typecheck]}" || true
    elif [ -f "$ROOT/pom.xml" ] && has mvn; then run_stage typecheck mvn -q -DskipTests compile || true
    elif [ -f "$ROOT/build.gradle" ] && has gradle; then run_stage typecheck gradle compileJava -q || true
    elif [ -f "$ROOT/build.gradle.kts" ] && has gradle; then run_stage typecheck gradle compileJava -q || true
    else skip_stage typecheck - "无 pom.xml/build.gradle 或构建工具未安装"; fi
    override_stage lint "checkstyle 配置因项目而异，按项目命令用 --cmd lint=... 指定"
    if [ -n "${OVERRIDE[test]+set}" ]; then run_stage test "${OVERRIDE[test]}" || true
    elif [ -f "$ROOT/pom.xml" ] && has mvn; then run_stage test mvn -q test || true
    elif has gradle; then run_stage test gradle test -q || true
    else skip_stage test - "构建工具未安装"; fi
    ;;
  cpp)
    override_stage typecheck "C++ 编译入口因项目而异，按项目命令用 --cmd typecheck=... 指定"
    cpp_files="$(git -C "$ROOT" ls-files '*.cc' '*.cpp' '*.cxx' '*.h' '*.hpp' 2>/dev/null | head -200 || true)"
    if [ -n "${OVERRIDE[lint]+set}" ]; then run_stage lint "${OVERRIDE[lint]}" || true
    elif [ -f "$ROOT/.clang-format" ] && has clang-format && [ -n "$cpp_files" ]; then
      run_stage lint clang-format --dry-run --Werror $cpp_files || true
    else
      skip_stage lint - "无 .clang-format、无源文件或 clang-format 未安装"
    fi
    if [ -n "${OVERRIDE[test]+set}" ]; then run_stage test "${OVERRIDE[test]}" || true
    elif [ -d "$ROOT/build" ] && has ctest; then run_stage test ctest --test-dir build --output-on-failure || true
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
    stage, st, cmd, rc, note = (r.split("\x1f") + ["", "", "", "", ""])[:5]
    try:
        rc_num = int(rc or 0)
    except ValueError:
        rc_num = -1
    rows.append({"stage": stage, "status": st, "command": cmd, "rc": rc_num, "note": note})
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
