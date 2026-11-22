#!/usr/bin/env bash
# check-all.sh —— 统一入口（P1）：按文件名顺序跑 checks/[0-9]*.sh。
# 用法：bash apdt-dir/checks/check-all.sh [--verbose] [项目根目录]
# 退出码：0=ALL_PASS；1=HAS_FAIL；2=用法错；3=缺依赖。（与拆分前一致）
set -u
V="${APDT_CHECK_VERBOSE:-0}"
ROOT_ARG="$PWD"
while [ $# -gt 0 ]; do
  case "$1" in
    --verbose) V=1 ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) ROOT_ARG="$1" ;;
  esac
  shift
done
export APDT_CHECK_VERBOSE="$V"
CHECKS_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO="$(cd -P "$CHECKS_DIR/../.." && pwd -P)"
ROOT="$(cd -P "$ROOT_ARG" && pwd -P)" || exit 2
export APDT_CHECK_ROOT="$ROOT"
if [ -n "${APDT_SKILLS_DIR:-}" ]; then SKILLS_DIR="$APDT_SKILLS_DIR"
elif [ "$ROOT" = "$REPO" ]; then SKILLS_DIR="$REPO"
else SKILLS_DIR="$ROOT/.agents/skills"; fi
CONTRACT_YAML="${APDT_CONTRACT_YAML:-$REPO/apdt-dir/apdt_contract.yaml}"
if [ -f "$ROOT/docs/team.md" ]; then DOCS_DIR="$ROOT/docs"
elif [ "$ROOT" = "$REPO" ]; then DOCS_DIR="$REPO/apdt-dir"
else DOCS_DIR="$ROOT/docs"; fi
exec 3>&1
if [ "$V" != 1 ]; then exec 1>/dev/null; fi
# 依赖闸：缺 python3/PyYAML 只报一次并 rc=3（缺依赖≠判据失败；也不让 21 个 check 各报一遍）。
# 解析规则同 _lib.sh：APDT_PYTHON 优先，否则挑一个带 PyYAML 的 python3 并用 PATH shim 钉住。
PY="${APDT_PYTHON:-}"
if [ -z "$PY" ] || ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
  for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY="$c"; break; fi
  done
fi
[ -n "${APDT_PYTHON:-}" ] && PY="$APDT_PYTHON"
if [ -n "$PY" ] && { ! command -v python3 >/dev/null 2>&1 || ! python3 -c 'import yaml' >/dev/null 2>&1; }; then
  _shim="$(mktemp -d "${TMPDIR:-/tmp}/apdt-py.XXXXXX")"
  ln -sf "$(command -v "$PY")" "$_shim/python3" 2>/dev/null && { PATH="$_shim:$PATH"; export PATH; }
fi
if ! command -v "${APDT_PYTHON:-python3}" >/dev/null 2>&1 || ! "${APDT_PYTHON:-python3}" -c 'import yaml' >/dev/null 2>&1; then
  echo "FAIL 需要 python3 + PyYAML：python3 -m pip install -r apdt-dir/requirements.txt，或用 APDT_PYTHON 指向带 PyYAML 的解释器" >&3
  echo "check-all: 依赖缺失（rc=3），未检查任何判据" >&2
  exit 3
fi
fail=0
echo "项目根：    $ROOT"
echo "技能目录：  $SKILLS_DIR"
echo "docs 目录： $DOCS_DIR"
echo "结构契约：  $CONTRACT_YAML"
for f in "$CHECKS_DIR"/[0-9]*.sh; do
  bash "$f" || fail=1
done
echo
if [ "$fail" = 0 ]; then echo "ALL_PASS" >&3; else echo "HAS_FAIL" >&3; fi
exit "$fail"
