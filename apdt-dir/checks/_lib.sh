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

if ! command -v python3 >/dev/null 2>&1 || ! python3 -c 'import yaml' >/dev/null 2>&1; then
  echo "FAIL 需要 python3 + PyYAML"; exit 3
fi
[ -f "$CONTRACT_YAML" ] || { echo "FAIL 结构契约不存在：$CONTRACT_YAML" >&2; exit 2; }

exec 3>&1
if [ "$VERBOSE" != 1 ]; then exec 1>/dev/null; fi
fail=0
ok()  { echo "OK   $*"; }
bad() { echo "FAIL $*" >&2; fail=1; }
