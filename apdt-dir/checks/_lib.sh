#!/usr/bin/env bash
# _lib.sh —— checks/ 公共头：路径解析、verbose 闸门、ok/bad、python 依赖检查。
# 切片自 check-apdt.sh 的头部；语义保持不变（P1：门拆分，2026-11-21）。
set -u

VERBOSE="${APDT_CHECK_VERBOSE:-0}"
ROOT_ARG="${APDT_CHECK_ROOT:-$PWD}"
CHECK_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SCRIPT_DIR="$CHECK_DIR/../scripts"
REPO="$(cd -P "$CHECK_DIR/../.." && pwd -P)"
ROOT="$(cd -P "$ROOT_ARG" && pwd -P)" || exit 2
if [ -n "${APDT_SKILLS_DIR:-}" ]; then
  SKILLS_DIR="$APDT_SKILLS_DIR"
elif [ "$ROOT" = "$REPO" ]; then
  SKILLS_DIR="$REPO"
else
  SKILLS_DIR="$ROOT/.agents/skills"
fi
CONTRACT_YAML="${APDT_CONTRACT_YAML:-$REPO/apdt-dir/apdt_contract.yaml}"
export APDT_CONTRACT_YAML="$CONTRACT_YAML"
MATRIX_YAML="$REPO/apdt-dir/harness_matrix.yaml"
MATRIX="$SCRIPT_DIR/harness-matrix.sh"   # A5/A5b 共用（原脚本 220 行定义，拆门后上提到公共头）

if [ -f "$ROOT/docs/team.md" ]; then
  DOCS_DIR="$ROOT/docs"
elif [ "$ROOT" = "$REPO" ]; then
  DOCS_DIR="$REPO/apdt-dir"
else
  DOCS_DIR="$ROOT/docs"
fi

# 解释器解析：APDT_PYTHON 优先；否则挑一个真能 import yaml 的 python3，并用 PATH shim 钉住，
# 让本目录下所有 `python3` 调用（21 个 check 文件、被调脚本）都落到同一个解释器。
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
  echo "FAIL 需要 python3 + PyYAML（python3 -m pip install -r apdt-dir/requirements.txt，或设 APDT_PYTHON 指向带 PyYAML 的解释器）"; exit 3
fi
[ -f "$CONTRACT_YAML" ] || { echo "FAIL 结构契约不存在：$CONTRACT_YAML" >&2; exit 2; }

exec 3>&1
if [ "$VERBOSE" != 1 ]; then exec 1>/dev/null; fi
fail=0
ok()  { echo "OK   $*"; }
bad() { echo "FAIL $*" >&2; fail=1; }
