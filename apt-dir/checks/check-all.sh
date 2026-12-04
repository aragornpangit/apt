#!/usr/bin/env bash
# check-all.sh —— 统一入口（P1）：按文件名顺序跑 checks/[0-9]*.sh。
# 用法：bash apt-dir/checks/check-all.sh [--verbose] [--runtime] [--id A6f[,A1...]] [项目根目录]
# 退出码：0=ALL_PASS；1=HAS_FAIL；2=用法错；3=缺依赖；4=INCONCLUSIVE（有门一段都没真跑过）。
# --id（2026-12-03 审计提速）：只跑指定 id 的门（从 registry 解析 file），供 DESIGN §4
# 「apt check --id A6f --negative」的单门调试场景。可与 --runtime 叠加（取交集）。
# 未知 id 一律 rc=2，防止拼错后「没跑任何门还报 ALL_PASS」。
# 语义（契约 exit_codes）： definite FAIL(1) 优先于 INCONCLUSIVE(4) —— 有真失败就别用
# 「无法判定」掩盖；只有无任何 FAIL、但至少一门 INCONCLUSIVE 时整体才是 4，绝不当 PASS。
set -u
V="${APT_CHECK_VERBOSE:-0}"
RUNTIME=0
ID_SEL=""
ROOT_ARG="$PWD"
while [ $# -gt 0 ]; do
  case "$1" in
    --verbose) V=1 ;;
    --runtime) RUNTIME=1 ;;
    --id) ID_SEL="${2:?missing id}"; shift ;;
    --id=*) ID_SEL="${1#--id=}" ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) ROOT_ARG="$1" ;;
  esac
  shift
done
export APT_CHECK_VERBOSE="$V"
CHECKS_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO="$(cd -P "$CHECKS_DIR/../.." && pwd -P)"
ROOT="$(cd -P "$ROOT_ARG" && pwd -P)" || exit 2
export APT_CHECK_ROOT="$ROOT"
if [ -n "${APT_SKILLS_DIR:-}" ]; then SKILLS_DIR="$APT_SKILLS_DIR"
elif [ -d "$ROOT/.agents/skills" ]; then SKILLS_DIR="$ROOT/.agents/skills"
else SKILLS_DIR="$REPO"; fi
CONTRACT_YAML="${APT_CONTRACT_YAML:-$REPO/apt-dir/apt_contract.yaml}"
if [ -f "$ROOT/docs/team.md" ]; then DOCS_DIR="$ROOT/docs"
# 维护仓判据同 _lib.sh：ROOT 里真带契约 repo_scripts 的仓级脚本（副本/项目都没有）。
# 早先写 `$ROOT = $REPO`：link 安装时 check-all 经软链跑，REPO 解析到技能仓 ⇒ 真项目被当成维护仓。
elif command -v "${APT_PYTHON:-python3}" >/dev/null 2>&1 && [ -f "$CONTRACT_YAML" ] && \
  "${APT_PYTHON:-python3}" -c 'import os,sys,yaml
c = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
sys.exit(0 if any(os.path.isfile(os.path.join(sys.argv[2], p)) for p in (c.get("repo_scripts") or [])) else 1)' \
  "$CONTRACT_YAML" "$ROOT"; then DOCS_DIR="$REPO/apt-dir"
else DOCS_DIR="$ROOT/docs"; fi
exec 3>&1
if [ "$V" != 1 ]; then exec 1>/dev/null; fi
# 依赖闸：缺 python3/PyYAML 只报一次并 rc=3（缺依赖≠判据失败；也不让 21 个 check 各报一遍）。
# 解析规则同 _lib.sh：APT_PYTHON 优先，否则挑一个带 PyYAML 的 python3 并用 PATH shim 钉住。
PY="${APT_PYTHON:-}"
if [ -z "$PY" ] || ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
  for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY="$c"; break; fi
  done
fi
[ -n "${APT_PYTHON:-}" ] && PY="$APT_PYTHON"
if [ -n "$PY" ] && { ! command -v python3 >/dev/null 2>&1 || ! python3 -c 'import yaml' >/dev/null 2>&1; }; then
  _shim="$(mktemp -d "${TMPDIR:-/tmp}/apt-py.XXXXXX")"
  ln -sf "$(command -v "$PY")" "$_shim/python3" 2>/dev/null && { PATH="$_shim:$PATH"; export PATH; }
fi
if ! command -v "${APT_PYTHON:-python3}" >/dev/null 2>&1 || ! "${APT_PYTHON:-python3}" -c 'import yaml' >/dev/null 2>&1; then
  echo "FAIL 需要 python3 + PyYAML：python3 -m pip install -r apt-dir/requirements.txt，或用 APT_PYTHON 指向带 PyYAML 的解释器" >&3
  echo "check-all: 依赖缺失（rc=3），未检查任何判据" >&2
  exit 3
fi

# --runtime（2026-12-01 瘦身）：只跑「角色开工/技能加载会立刻踩到」的门。
# 列表在契约 check_registry.runtime_ids，不在本脚本写死；全量仍由 CI 与默认调用跑。
RUNTIME_FILES=""
if [ "$RUNTIME" = 1 ]; then
  RUNTIME_FILES="$(python3 - "$CONTRACT_YAML" "$CHECKS_DIR/registry.yaml" <<'PY'
import sys, yaml
c = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
reg = yaml.safe_load(open(sys.argv[2], encoding="utf-8")) or {}
ids = set((c.get("check_registry") or {}).get("runtime_ids") or [])
if not ids:
    sys.exit(2)
for e in reg.get("checks") or []:
    if ids & set(e.get("ids") or []):
        print(e.get("file", ""))
PY
)" || { echo "runtime profile 解析失败（契约缺 runtime_ids 或 registry 不可解析）" >&3; exit 4; }
  [ -n "$RUNTIME_FILES" ] || { echo "INCONCLUSIVE：runtime profile 未选中任何门" >&3; exit 4; }
fi
# --id：从 registry 把 id 解析成 file；未知 id 必须报错（不允许「零门全绿」）。
ID_FILES=""
if [ -n "$ID_SEL" ]; then
  ID_FILES="$(python3 - "$CHECKS_DIR/registry.yaml" "$ID_SEL" <<'PY' 2>&1
import sys, yaml
reg = yaml.safe_load(open(sys.argv[1], encoding='utf-8')) or {}
want = [x for x in sys.argv[2].split(',') if x]
if not want:
    sys.exit(2)
known = set()
files = []
for e in reg.get('checks') or []:
    ids = set(e.get('ids') or [])
    known |= ids
    if ids & set(want):
        files.append(e.get('file', ''))
unknown = [x for x in want if x not in known]
if unknown:
    print('unknown check id: ' + ', '.join(unknown), file=sys.stderr)
    sys.exit(2)
print('\n'.join(f for f in files if f))
PY
)" || { echo "$ID_FILES" >&2; exit 2; }
  [ -n "$ID_FILES" ] || { echo "INCONCLUSIVE：--id 未选中任何门" >&3; exit 4; }
  # --id 与 --runtime 叠加时取交集；交集为空也必须判 INCONCLUSIVE，
  # 否则门循环零执行还会报 ALL_PASS（空门给绿，与 H1 同类事故）。
  if [ "$RUNTIME" = 1 ]; then
    _overlap=0
    while IFS= read -r _f; do
      [ -n "$_f" ] || continue
      printf '%s\n' "$RUNTIME_FILES" | grep -qxF "$_f" && _overlap=1
    done <<< "$ID_FILES"
    [ "$_overlap" = 1 ] || { echo "INCONCLUSIVE：--id 与 --runtime 无交集，未跑任何门" >&3; exit 4; }
  fi
fi
fail=0
inconclusive=0
echo "项目根：    $ROOT"
echo "技能目录：  $SKILLS_DIR"
echo "docs 目录： $DOCS_DIR"
echo "结构契约：  $CONTRACT_YAML"
# 空门守卫（2026-12-04 审计 P0-2）：glob 无匹配时 bash 会把字面 `[0-9]*.sh` 当文件名，
# 循环体一次不执行而尾部照报 ALL_PASS —— 删光检查目录即可通过 CI。这里按「实际执行的门数」
# 判定：0 门一律 INCONCLUSIVE(4)，--runtime/--id 选空另由上方守卫处理，默认路径同守。
ran=0
for f in "$CHECKS_DIR"/[0-9]*.sh; do
  [ -f "$f" ] || continue                    # glob 字面量（无匹配）直接跳过
  if [ "$RUNTIME" = 1 ] && ! printf '%s\n' "$RUNTIME_FILES" | grep -qxF "$(basename "$f")"; then
    continue
  fi
  if [ -n "$ID_SEL" ] && ! printf '%s\n' "$ID_FILES" | grep -qxF "$(basename "$f")"; then
    continue
  fi
  ran=$((ran + 1))
  rc=0
  bash "$f" || rc=$?
  case "$rc" in
    0) : ;;                                              # 判据通过
    1|2) fail=1 ;;                                       # 判据失败 / 用法错：确凿失败，优先
    3|4) [ "$inconclusive" = 1 ] || inconclusive=1 ;;     # 缺依赖 / 无法判定：记下但不覆盖 FAIL
    # 未知退出码（126 权限 / 127 命令缺失 / 139 段错误 / 门自身崩）绝不能静默当成绿：
    # 一律按确凿失败处理，错误信息已在门自身 stderr（非 verbose 时由各门写 fd3）。
    *) echo "门异常退出 rc=$rc：$(basename "$f")" >&3; fail=1 ;;
  esac
done
echo
if [ "$ran" -eq 0 ]; then
  echo "INCONCLUSIVE：0 门执行（检查目录空或筛选后无门）" >&3; exit 4
fi
if [ "$fail" != 0 ]; then
  echo "HAS_FAIL" >&3; exit 1
elif [ "$inconclusive" = 1 ]; then
  echo "INCONCLUSIVE" >&3; exit 4
else
  echo "ALL_PASS" >&3; exit 0
fi
