#!/usr/bin/env bash
# 发收件箱消息 + herdr 门铃（文件名与方向自动生成）
# 用法：bash send-msg.sh <to> <from> <slug> <body-file> [--dry-run|--check-dir] [--worktree <名>]
#   from ∈ apdt-dir|apdt-dm|apdt-am|apdt-tm|{角色}-helper；to ∈ apdt-dir|apdt-dm|apdt-am|apdt-tm（helper 无自己的 inbox、不接受输入框内容）
#   角色合法之外，方向也必须在白名单内（见 dir_ok）；非法方向 exit 2，不落盘、不按门铃
#   --check-dir：只跑角色与方向校验，合法即打印 OK 并 rc=0（机检用，无副作用）
#   helper 发出的单向汇报只写箱、不按门铃（本体扫箱收取）
# 序号：max(扫描 inbox/<to>/** 含 .doing/ 的现有最大号, inbox/<to>/.seq 高水位) + 1
set -eu
TO="${1:?usage: send-msg.sh <to> <from> <slug> <body-file>}"
FROM="${2:?missing from}"
SLUG="${3:?missing slug}"
BODY="${4:?missing body file}"
DRY=0; CHECK_DIR=0; ORCA_WORKTREE=""
shift 4
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --check-dir) CHECK_DIR=1 ;;
    --worktree) ORCA_WORKTREE="${2:?missing worktree name}"; shift ;;
    # 禁群发（吸收 agy /swarm 的纪律）：唤醒是**逐个点名**，@all 会同时烧掉所有角色的上下文。
    # 要通知多人就逐条发；真需要群发时由 DIR 自己决定并发度，不许一条命令叫醒全员。
    --all|-a|--broadcast|--to-all)
      echo "拒绝：不支持群发（$1）。逐个点名发送；群发会同时唤醒全部角色、烧掉所有上下文。" >&2
      exit 2 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done
case "${TO:-}" in
  all|ALL|'*')
    echo "拒绝：收件方不能是 $TO（群发）。逐个点名发送。" >&2
    exit 2 ;;
esac
# 发方白名单：apdt-dir|apdt-dm|apdt-am|apdt-tm|{角色}-helper（helper 成果单向汇报主体）；收方不含 helper
# helper 是纯分身（用户裁定）：无自己的 inbox、不接受输入框内容 —— 任务随 spawn-helper 一次性下发
# 角色名归一化：允许 <角色> 或 <角色>-<后缀>（多 harness 同一 workspace，如 apdt-dir-pi / apdt-dm-pi）。
# 角色名本身含连字符，故用正则锚定基底，不按首个 '-' 截断（否则 apdt-dir-pi 会被截成 apdt）。
role_base() {
  if [[ "${1:-}" =~ ^(apdt-dir|apdt-dm|apdt-am|apdt-tm)(-.*)?$ ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  fi
}
# 方向白名单 —— 与 `ops/comms.md`「允许方向」表一一对应，本函数是该表的唯一实现。
#   apdt-dir → apdt-dm / apdt-am / apdt-tm      apdt-dm → apdt-dir
#   apdt-am → apdt-dir                        apdt-tm → apdt-dir
#   {角色}-helper → 本体（单向汇报：无门铃、无回程）
# 拒绝：越级（apdt-dir→apdt-de / apdt-ae / apdt-te 等执行层、执行层→apdt-dir）、
#       跨部门（apdt-dm↔apdt-am、apdt-dm↔apdt-tm、apdt-am↔apdt-tm）、同角色自投。
dir_ok() {
  local to="$1" from="$2" tb fb
  tb="$(role_base "$to")"
  fb="$(role_base "$from")"
  if [ -z "$tb" ] || [ -z "$fb" ]; then return 1; fi
  case "$from" in
    *-helper)
      if [ "$fb" = "$tb" ]; then return 0; fi
      return 1 ;;
  esac
  case "$fb" in
    apdt-dir)
      case "$tb" in apdt-dm|apdt-am|apdt-tm) return 0 ;; esac ;;
    apdt-dm)
      if [ "$tb" = "apdt-dir" ]; then return 0; fi ;;
    apdt-am)
      if [ "$tb" = "apdt-dir" ]; then return 0; fi ;;
    apdt-tm)
      if [ "$tb" = "apdt-dir" ]; then return 0; fi ;;
  esac
  return 1
}
# 收方：helper 无自己的 inbox，不接受；发方：<角色>-helper 合法。
case "$TO" in
  *-helper)
    echo "helper 不接受输入框内容、无自己的 inbox（任务随 spawn-helper 一次性下发，成果由 helper 单向汇报主体）：$TO 不能作收方" >&2; exit 2 ;;
esac
[ -n "$(role_base "$TO")" ] || { echo "bad role: $TO (want apdt-dir|apdt-dm|apdt-am|apdt-tm，可带 -后缀)" >&2; exit 2; }
case "$FROM" in
  *-helper) ;;
  *) [ -n "$(role_base "$FROM")" ] || { echo "bad role: $FROM (want apdt-dir|apdt-dm|apdt-am|apdt-tm|{角色}-helper)" >&2; exit 2; } ;;
esac
# 方向：角色合法还不够 —— 队长互连 / 越级 / 跨部门一律拒绝（ops/comms.md 的允许方向表）
if ! dir_ok "$TO" "$FROM"; then
  echo "bad direction: ${FROM} -> ${TO}（允许：apdt-dir→apdt-dm|apdt-am|apdt-tm；apdt-dm→apdt-dir；apdt-am→apdt-dir；apdt-tm→apdt-dir；{角色}-helper→本体）" >&2
  exit 2
fi
if [ "$CHECK_DIR" = 1 ]; then echo "OK"; exit 0; fi
[ -f "$BODY" ] || { echo "body file not found: $BODY" >&2; exit 2; }
[ -s "$BODY" ] || { echo "body file is empty: $BODY" >&2; exit 2; }

# 收件箱定位到主工作树根（在 worktree 里跑也指回主树）
DIR="$(cd -P "$(dirname "$0")" && pwd -P)"; . "$DIR/lib-apdt.sh"
ROOT="$(apdt_root)"
BOX="$ROOT/inbox/$TO"
mkdir -p "$BOX/.doing"

# 串行化「算号 + 落盘 + 写 .seq」：同一 inbox 有多个写者（apdt-dm / apdt-am / apdt-tm / 三个 helper）
LOCK="$BOX/.seq.lock"
tries=0
while ! mkdir "$LOCK" 2>/dev/null; do
  tries=$((tries + 1))
  [ "$tries" -lt 300 ] || { echo "[send-msg] 等锁超时：$LOCK" >&2; exit 4; }
  sleep 0.1
done
trap 'rmdir "$LOCK" 2>/dev/null || true' EXIT

# 扫描自愈：根目录与 .doing/ 里的现有最大号（.seq 丢失或被拷贝时兜底）
scan_max="$(find "$BOX" -maxdepth 2 -name '[0-9]*-*' -printf '%f\n' 2>/dev/null \
            | sed -n 's/^0*\([0-9]\{1,\}\)-.*/\1/p' | sort -n | tail -1 || true)"
# 高水位：已发出的最大号，不随消息删除而回退（内容必须是无前导零的十进制整数）
file_max="$(cat "$BOX/.seq" 2>/dev/null || echo 0)"
case "$file_max" in ''|*[!0-9]*) file_max=0 ;; esac
# 关键：文件名带前导零（077），.seq 可能是旧版写下的带零值；
# bash 的算术把 077 当八进制（=63），会把序号打回 64 造成撞号。
# 一律用 10# 强制十进制，再比较与自增。
[ -n "${scan_max:-}" ] || scan_max=0
scan_max=$((10#$scan_max))
file_max=$((10#$file_max))
if [ "$scan_max" -gt "$file_max" ]; then file_max="$scan_max"; fi
seq_num=$(( file_max + 1 ))
seq="$(printf '%03d' "$seq_num")"
ts="$(date +%y%m%d%H%M)"
DIRECTION="${FROM}2${TO}"
NAME="${seq}-${DIRECTION}-${SLUG}-${ts}.md"

if [ "$DRY" = 1 ]; then
  echo "+ cp $BODY $BOX/$NAME"; echo "+ printf '%d\n' $seq_num > $BOX/.seq"; echo "+ doorbell -> $TO"; exit 0
fi
cp "$BODY" "$BOX/$NAME"
printf '%d\n' "$seq_num" > "$BOX/.seq.tmp" && mv "$BOX/.seq.tmp" "$BOX/.seq"
rmdir "$LOCK" 2>/dev/null || true; trap - EXIT

# helper 的单向汇报只写箱、不按门铃（无门铃往返）：本体扫箱收取
case "$FROM" in
  *-helper) echo "$NAME"; exit 0 ;;
esac

# 先修正本进程 herdr 环境（父 shell；codex 的 shell 工具会复用陈旧 session 环境）
apdt_herdr_env_fix "$TO" || true

# 寻址复用 lib-apdt.sh 的 apdt_pane_by_label（精确优先，唯一前缀回退；多命中给空 ⇒ 不猜）
pane="$(apdt_pane_by_label "$TO")"
MSG="你有新消息 ${NAME}，在 inbox/${TO}/"

# Orca：意图层 paneTitle(+可选 worktree) 每次唯一现查，handle 只用于紧接着的一次发送。
# 禁止台账、APDT_ORCA_TERMINAL、title 或上次 handle 回退；撞名/缺失即停。
if [ -z "$pane" ]; then
  if apdt_orca_available; then
    resolved=""
    if ! resolved="$(apdt_orca_resolve "$TO" "$ORCA_WORKTREE")"; then
      echo "WARN: Orca 收方解析失败；消息已落盘 $NAME，门铃未发送" >&2
      echo "$NAME"; exit 5
    fi
    oh="$(printf '%s\n' "$resolved" | sed -n 's/^HANDLE=//p')"
    [ -n "$oh" ] || { echo "WARN: Orca 解析缺 handle；消息已落盘 $NAME" >&2; echo "$NAME"; exit 5; }
    if "${ORCA_CLI_COMMAND:-orca}" terminal send --terminal "$oh" --text "$MSG" --enter --wait-submit 5 >/dev/null 2>&1; then
      echo "doorbell(orca) -> $oh" >&2
      echo "$NAME"; exit 0
    fi
    echo "WARN: orca 门铃发送失败；消息已落盘 $NAME。重试必须重新解析 handle" >&2
    echo "$NAME"; exit 5
  fi
  echo "WARN: pane label '$TO' not found; message written, doorbell skipped" >&2
  echo "$NAME"; exit 0
fi
# 用 apdt_herdr（认 $APDT_HERDR_SOCKET_PATH）—— apdt_pane_by_label 跨 session 命中时已把该变量修正
# cbc / codebuddy pane：`agent prompt` 报 agent_not_ready，直接把门铃文本送进输入框并回车，
# 跳过这次必然失败的尝试（判据只读目标 pane 的 argv，不读发方会话的 harness 标记）。
if apdt_pane_is_cbc "$pane"; then
  apdt_herdr pane send-text "$pane" "$MSG"
  apdt_herdr pane send-keys "$pane" enter
else
  out="$(apdt_herdr agent prompt "$pane" "$MSG" 2>&1 || true)"
  case "$out" in
    *agent_prompted*) ;;
    *)
      apdt_herdr pane send-text "$pane" "$MSG"
      apdt_herdr pane send-keys "$pane" enter
      ;;
  esac
fi
echo "$NAME"
