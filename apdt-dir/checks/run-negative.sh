#!/usr/bin/env bash
# run-negative.sh —— 负控运行器（P1，2026-11-21）
#
# 为什么需要：一道门如果只会变绿，就不是门。每个 check 的 registry 条目要带 `negative`：
# 一段在**仓库副本**里制造违规的 shell 命令；跑完这段再跑该 check，必须变红。
# 没有负控样本的条目（negative: pending）本脚本只报 PENDING，不算通过。
#
# 用法：bash apdt-dir/checks/run-negative.sh [--only <file>] [--keep]
# 退出码：0 = 所有已声明的负控都按预期变红；1 = 有负控没红 / 门没跑起来；2 = 用法错。
set -u
ONLY=""
KEEP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --only) ONLY="${2:?missing value}"; shift ;;
    --keep) KEEP=1 ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
  shift
done

CHECKS_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO="$(cd -P "$CHECKS_DIR/../.." && pwd -P)"
TMPROOT="$(mktemp -d "${TMPDIR:-/tmp}/apdt-neg.XXXXXX")"
cleanup() { [ "$KEEP" = 1 ] || rm -rf "$TMPROOT"; }
trap cleanup EXIT

pass=0; failn=0; pending=0
while IFS=$'\t' read -r file neg; do
  [ -n "$file" ] || continue
  if [ -n "$ONLY" ] && [ "$file" != "$ONLY" ]; then continue; fi
  if [ "$neg" = "pending" ] || [ -z "$neg" ]; then
    printf 'PENDING  %-26s 负控未声明\n' "$file"
    pending=$((pending+1))
    continue
  fi
  work="$TMPROOT/$file"
  mkdir -p "$work"
  # 仓库副本（排除 .git 与 node_modules 之外的重量目录，保持检查可跑）
  ( cd "$REPO" && tar --exclude=.git -cf - . ) | ( cd "$work" && tar -xf - )
  # 制造违规
  if ! ( cd "$work" && bash -c "$neg" ) >/dev/null 2>&1; then
    printf 'FAIL     %-26s 负控样本本身执行失败：%s\n' "$file" "$neg"
    failn=$((failn+1)); continue
  fi
  # 跑该门，期望变红（退出码非 0）
  if ( cd "$work" && APDT_CHECK_VERBOSE=0 bash "apdt-dir/checks/$file" ) >/dev/null 2>&1; then
    printf 'FAIL     %-26s 注入违规后仍然全绿（这条门抓不到）\n' "$file"
    failn=$((failn+1))
  else
    printf 'OK       %-26s 注入违规后按预期变红\n' "$file"
    pass=$((pass+1))
  fi
done < <(python3 - "$CHECKS_DIR/registry.yaml" <<'PYNEG'
import sys, yaml
reg = yaml.safe_load(open(sys.argv[1], encoding='utf-8')) or {}
for e in reg.get('checks') or []:
    print(f"{e.get('file','')}\t{e.get('negative','pending')}")
PYNEG
)

echo
echo "负控结果：ok=$pass fail=$failn pending=$pending"
[ "$failn" = 0 ] || exit 1
exit 0
