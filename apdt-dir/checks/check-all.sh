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
