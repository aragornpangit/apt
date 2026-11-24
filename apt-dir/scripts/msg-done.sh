#!/usr/bin/env bash
# 收件方收口：办完后从 inbox/<role>/.doing/ 删除该消息，并在公告板记一条 done。
# 用法：bash msg-done.sh <role> <file> [--summary "一句话"] [--seq N] [--ref "SHA/路径"]
#
# 为什么带公告板：交接只传序号（#12 #15），被压缩后靠 board-tail.sh --from 补读。
# 收口是"这笔活到底完了没"的唯一时点，所以 done 记录在这里自动落，调用方无需多写一行。
#
# 兼容性：旧的 `msg-done.sh <role> <file>` 完全照旧可用；公告板写失败只告警、不影响收口
# （板是索引，inbox 是事实源——不能因为索引坏了就办不完活）。
set -eu
ROLE="${1:?usage: msg-done.sh <role> <file> [--summary S] [--seq N] [--ref R]}"
FILE="${2:?missing file}"
shift 2
SUMMARY=""; SEQREF=""; REF=""
while [ $# -gt 0 ]; do
  case "$1" in
    --summary) SUMMARY="${2:-}"; shift 2 ;;
    --seq) SEQREF="${2:-}"; shift 2 ;;
    --ref) REF="${2:-}"; shift 2 ;;
    *) echo "bad arg: $1" >&2; exit 2 ;;
  esac
done
# 角色白名单：apt-dir|apt-dm|apt-am|apt-tm，非法 exit 2（helper 无自己的 inbox，不作收件角色）
DIR="$(cd -P "$(dirname "$0")" && pwd -P)"; . "$DIR/lib-apt.sh"
apt_inbox_role_ok "$ROLE" || { echo "bad role: $ROLE (want $APT_INBOX_ROLES)" >&2; exit 2; }
# 收件箱定位到主工作树根
ROOT="$(apt_root)"
BOX="$(apt_inbox_dir "$ROOT" "$ROLE")"
NAME="$(basename "$FILE")"
SRC="$BOX/.doing/$NAME"
[ -f "$SRC" ] || { echo "not in .doing: $SRC" >&2; exit 2; }
# 钩子：收口前（before_done）。必选失败 ⇒ 不删消息（消息留在 .doing，可重试）；
# 未配置 .apt/hooks.yml ⇒ rc=0，行为与旧版一致。
if [ -x "$DIR/hook-run.sh" ]; then
  bash "$DIR/hook-run.sh" before_done --root "$ROOT" --role "$ROLE" || exit $?
fi
rm -f "$SRC"
echo "done: $NAME"

# 公告板（只追加索引；失败不影响收口）
if [ -z "$SUMMARY" ]; then
  if [ -n "$SEQREF" ]; then SUMMARY="收口 $NAME（承接 #$SEQREF）"; else SUMMARY="收口 $NAME"; fi
fi
if [ -x "$DIR/board-append.sh" ]; then
  SEQ="$(bash "$DIR/board-append.sh" --root "$ROOT" --role "$ROLE" --type done \
           --summary "$SUMMARY" --ref "${REF:-${SEQREF:--}}" 2>/dev/null)" || SEQ=""
  if [ -n "$SEQ" ]; then echo "board: $SEQ"; else echo "warn: 公告板未记录（收口已生效）" >&2; fi
fi
