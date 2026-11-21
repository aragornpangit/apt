#!/usr/bin/env bash
# board-append.sh —— 向公告板追加一条记录，并分配**全项目唯一**序号（吸收 agy /swarm 的公告板）。
#
# 为什么需要：交接时把整篇汇报复制到消息里，重复消耗上下文；被压缩后也说不清"我看到第几条"。
# 有了序号，交接只传 `#12 #15`，被压缩的一方用 board-tail.sh --from 15 补读。
#
# 板文件：<root>/board/board.md（只追加，永不改写历史行）
# 序号：<root>/board/.seq（flock 串行分配，单调递增、**绝不重用**）
# 行格式：`- #000123 | 2026-11-20 20:31 | role | 类型 | 一句话 | 产物指针`
#
# 能力边界：只记索引不记正文（正文落盘一次，别指望板子替你存报告）；
#   无 flock 的环境退化为无锁自增，并发下可能重号——那种环境必须跑 board-verify.sh 复核。
# 用法：bash board-append.sh --role apdt-dm --type claim --summary "认领 200" [--ref "d13a2d4c0"] [--root DIR] [--dry-run]
#       类型：claim | change | test | done | block
# 退出码：0=已追加（打印分配的序号）；2=用法错；4=锁/写失败
set -u

ROLE=""; TYPE=""; SUMMARY=""; REF=""; ROOT=""; DRY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --role) ROLE="${2:-}"; shift 2 ;;
    --type) TYPE="${2:-}"; shift 2 ;;
    --summary) SUMMARY="${2:-}"; shift 2 ;;
    --ref) REF="${2:-}"; shift 2 ;;
    --root) ROOT="${2:-}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "用法错：未知参数 $1" >&2; exit 2 ;;
  esac
done
[ -n "$ROLE" ] || { echo "用法错：缺 --role" >&2; exit 2; }
case "$TYPE" in claim|change|test|done|block) ;; *) echo "用法错：--type 须为 claim|change|test|done|block" >&2; exit 2 ;; esac
[ -n "$SUMMARY" ] || { echo "用法错：缺 --summary" >&2; exit 2; }

if [ -z "$ROOT" ]; then
  SELF_DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
  # shellcheck disable=SC1091
  . "$SELF_DIR/lib-apdt.sh"
  ROOT="$(apdt_root)"
fi
[ -d "$ROOT" ] || { echo "用法错：--root 不是目录：$ROOT" >&2; exit 2; }

BDIR="$ROOT/board"; BOARD="$BDIR/board.md"; SEQ="$BDIR/.seq"
mkdir -p "$BDIR" || exit 4
touch "$BOARD" || exit 4
[ -f "$SEQ" ] || printf '0' > "$SEQ"

# 单行化：禁止把换行写进板（板是索引，不是正文）
flat() { printf '%s' "$1" | tr '\n\r\t' '   ' | tr -s ' ' | cut -c1-240; }
NOW="$(date '+%Y-%m-%d %H:%M')"

alloc() { # 在锁内：读→+1→写→回显
  local n
  n="$(cat "$SEQ" 2>/dev/null || echo 0)"
  case "$n" in ''|*[!0-9]*) n=0 ;; esac
  n=$((n + 1))
  printf '%s' "$n" > "$SEQ" || return 1
  printf '%s' "$n"
}

if [ "$DRY" = "1" ]; then
  n="$(cat "$SEQ" 2>/dev/null || echo 0)"; n=$((n + 1))
  printf 'dry-run: 将分配 #%06d | %s | %s | %s | %s | %s\n' "$n" "$NOW" "$ROLE" "$TYPE" "$(flat "$SUMMARY")" "$(flat "${REF:--}")"
  exit 0
fi

if command -v flock >/dev/null 2>&1; then
  exec 9>"$BDIR/.lock" || exit 4
  flock 9 || exit 4
  N="$(alloc)" || exit 4
  printf -- '- #%06d | %s | %s | %s | %s | %s\n' "$N" "$NOW" "$ROLE" "$TYPE" "$(flat "$SUMMARY")" "$(flat "${REF:--}")" >> "$BOARD" || exit 4
  flock -u 9
else
  N="$(alloc)" || exit 4
  printf -- '- #%06d | %s | %s | %s | %s | %s\n' "$N" "$NOW" "$ROLE" "$TYPE" "$(flat "$SUMMARY")" "$(flat "${REF:--}")" >> "$BOARD" || exit 4
fi

printf '#%06d\n' "$N"
