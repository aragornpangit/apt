#!/usr/bin/env bash
# board-tail.sh —— 从指定序号往后补读公告板（上下文被压缩后的恢复手段）。
#
# 能力边界：只读、只按区间取行。**不能还原被删掉的历史行**（那是 git 的事）。
# 用法：
#   bash board-tail.sh [--from N] [--last N] [--role ROLE] [--type TYPE] [--root DIR]
#   默认：显示全部（--from 0）；--last 8 只看最后 8 条
# 退出码：0=有输出；1=区间内无记录（**不是错误**，便于调用方短路）；2=用法错
set -u

FROM=0; LAST=0; ROLE=""; TYPE=""; ROOT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --from) FROM="${2:-0}"; shift 2 ;;
    --last) LAST="${2:-0}"; shift 2 ;;
    --role) ROLE="${2:-}"; shift 2 ;;
    --type) TYPE="${2:-}"; shift 2 ;;
    --root) ROOT="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "用法错：未知参数 $1" >&2; exit 2 ;;
  esac
done
case "$FROM" in ''|*[!0-9]*) echo "用法错：--from 须为非负整数" >&2; exit 2 ;; esac
case "$LAST" in ''|*[!0-9]*) echo "用法错：--last 须为非负整数" >&2; exit 2 ;; esac

if [ -z "$ROOT" ]; then
  SELF_DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
  # shellcheck disable=SC1091
  . "$SELF_DIR/lib-apdt.sh"
  ROOT="$(apdt_root)"
fi
BOARD="$ROOT/board/board.md"
[ -f "$BOARD" ] || { echo "公告板不存在：$BOARD" >&2; exit 1; }

awk -v from="$FROM" -v role="$ROLE" -v type="$TYPE" '
  /^- #[0-9]+ \|/ {
    line=$0
    n=line; sub(/^- #/,"",n); sub(/ .*/,"",n); n=n+0
    if (n < from) next
    if (role != "" && index(line, "| " role " |") == 0) next
    if (type != "" && index(line, "| " type " |") == 0) next
    print line
  }
' "$BOARD" | { if [ "$LAST" -gt 0 ]; then tail -n "$LAST"; else cat; fi; } | {
  out="$(cat)"; if [ -n "$out" ]; then printf '%s\n' "$out"; else exit 1; fi
}
