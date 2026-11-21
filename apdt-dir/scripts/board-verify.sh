#!/usr/bin/env bash
# board-verify.sh —— 公告板自检：序号必须连续、不重复、可解析。
#
# 为什么需要：公告板一旦有洞或重号，"补读到第几条"就失去意义——恢复会跳段或重放。
# 这条检查**必须能红**：删一行要报 SEQ-GAP，造一个重号要报 SEQ-DUP。
#
# 能力边界：只查序号连续性/重号/计数漂移与行格式。**不校验摘要内容是否属实**——
#   板子说「已测」不代表真测了，证据仍看 commit/diff/日志。
# 用法：bash board-verify.sh [--root DIR] [--json]
# 退出码：0=OK；1=发现缺陷（GAP/DUP/BADLINE）；2=用法错；4=板不存在
set -u

ROOT=""; JSON=0
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2:-}"; shift 2 ;;
    --json) JSON=1; shift ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "用法错：未知参数 $1" >&2; exit 2 ;;
  esac
done

if [ -z "$ROOT" ]; then
  SELF_DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
  # shellcheck disable=SC1091
  . "$SELF_DIR/lib-apdt.sh"
  ROOT="$(apdt_root)"
fi
BOARD="$ROOT/board/board.md"; SEQ="$ROOT/board/.seq"
# 全新项目还没有板：这是**合法空态**，不是缺陷（否则第一个消息都认领不了——钩子会卡死引导）。
# 但「板没了、计数器还有数」= 有人删了板 ⇒ 必须红（防止靠删板洗掉历史）。
if [ ! -f "$BOARD" ]; then
  seqn0=0; [ -f "$SEQ" ] && seqn0="$(cat "$SEQ" 2>/dev/null || echo 0)"
  case "$seqn0" in ''|*[!0-9]*) seqn0=0 ;; esac
  if [ "$seqn0" -gt 0 ]; then
    echo "BOARD FAIL：板文件缺失但计数器已有 $seqn0 条（SEQ-COUNTER-DRIFT：活板被删）"
    exit 1
  fi
  if [ "$JSON" = "1" ]; then
    printf '{"count":0,"max":0,"dup":"","gap":"","bad":"","stray":0,"seq":0,"ok":true}\n'
  else
    echo "BOARD OK：0 条（板未创建）"
  fi
  exit 0
fi

report="$(awk '
  /^- #[0-9]+ \|/ {
    line=$0; n=line; sub(/^- #/,"",n); sub(/ .*/,"",n); n=n+0
    if (n in seen) { dup = dup sprintf("%s#%06d ", (dup=="" ? "" : ","), n) }
    seen[n]=1
    if (n > max) max=n
    count++
    # 行格式完整性：6 段
    c=gsub(/\|/,"|",line); if (c < 5) bad = bad sprintf("#%06d ", n)
    next
  }
  /^[[:space:]]*$/ { next }
  { weird++ }
  END {
    gap=""
    if (count > 0) {
      for (i = 1; i <= max; i++) if (!(i in seen)) gap = gap sprintf("%06d ", i)
    }
    printf "count=%d max=%d dup=[%s] gap=[%s] bad=[%s] weird=%d\n", count, max, dup, gap, bad, weird
  }
' "$BOARD")"

count=$(printf '%s' "$report" | sed -E 's/.*count=([0-9]+).*/\1/')
max=$(printf '%s' "$report" | sed -E 's/.*max=([0-9]+).*/\1/')
dup=$(printf '%s' "$report" | sed -E 's/.*dup=\[([^]]*)\].*/\1/')
gap=$(printf '%s' "$report" | sed -E 's/.*gap=\[([^]]*)\].*/\1/')
bad=$(printf '%s' "$report" | sed -E 's/.*bad=\[([^]]*)\].*/\1/')
weird=$(printf '%s' "$report" | sed -E 's/.*weird=([0-9]+).*/\1/')

# .seq 与板的最大号必须一致（否则说明有人绕过脚本手写板）
seqn=0; [ -f "$SEQ" ] && seqn="$(cat "$SEQ" 2>/dev/null || echo 0)"
case "$seqn" in ''|*[!0-9]*) seqn=0 ;; esac

rc=0; msgs=""
if [ -n "$dup" ]; then msgs="$msgs SEQ-DUP:$dup"; rc=1; fi
if [ -n "$gap" ]; then msgs="$msgs SEQ-GAP:$gap"; rc=1; fi
if [ -n "$bad" ]; then msgs="$msgs BADLINE:$bad"; rc=1; fi
if [ "$weird" -gt 0 ]; then msgs="$msgs STRAYLINE:$weird"; rc=1; fi
if [ "$seqn" -ne "$max" ]; then msgs="$msgs SEQ-COUNTER-DRIFT:.seq=$seqn,max=$max"; rc=1; fi

if [ "$JSON" = "1" ]; then
  printf '{"count":%s,"max":%s,"dup":"%s","gap":"%s","bad":"%s","stray":%s,"seq":%s,"ok":%s}\n' \
    "${count:-0}" "${max:-0}" "$dup" "$gap" "$bad" "${weird:-0}" "$seqn" "$([ "$rc" = 0 ] && echo true || echo false)"
else
  if [ "$rc" = 0 ]; then
    printf 'BOARD OK：%s 条，最大 #%06d\n' "$count" "$max"
  else
    printf 'BOARD FAIL：%s\n' "$(printf '%s' "$msgs" | sed 's/^ //')"
  fi
fi
exit "$rc"
