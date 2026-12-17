#!/usr/bin/env bash
# 发收件箱消息 + herdr 门铃（文件名与方向自动生成）
# 用法：bash send-msg.sh <to> <from> <slug> <body-file> --worktree <名|路径> [--dry-run|--check-dir] [--root DIR]
#   --worktree **必需**（2026-11-26 用户裁定「门铃默认强制 --worktree」）：门铃只在指定工作树内解析收方 pane，
#     缺省即 exit 2 且**不落盘**。形如 path:/abs/dir 或绝对路径时直接用，裸名字按 <项目根>/.worktrees/<名> 换算；
#     默认档 / 项目根目录树写 path:<项目根>。herdr 通道同样只认该工作树内的 pane。
#   --root DIR：覆盖项目根（默认 apt_root()）。哨兵 monitor-tick.sh 带 --root 指向别处时用它，
#     否则消息会被投进 git 主树的收件箱 —— 与调用方以为的位置不一致（2026-12-07 加）。
#   环境变量 APT_DOORBELL_TIMEOUT_MS（默认 15000）：herdr `agent prompt --wait` 的等待上限。
#   herdr 门铃的**唯一通道**是 `herdr agent prompt`（2026-12-14 用户裁定）；送达判据是拿到
#   `agent_prompted`，拿不到即 exit 5 并声明「未送达」，消息留在盘上。不退回 pane send-text、
#   不做退避重试、不静默降级。
#   from ∈ apt-dir|apt-dm|apt-am|apt-tm|apt-de|apt-spec-reviewer|{角色}-helper|monitor
#   to ∈ apt-dir|apt-dm|apt-am|apt-tm|apt-de|apt-spec-reviewer
#   （子代理角色 apt-de / apt-spec-reviewer 的直连边仅是跨线只读/结论消息边，
#     不改变派发边；helper 无自己的 inbox、不接受输入框内容）
#   monitor=哨兵专用发方（monitor-tick.sh 的 ROLE_BACKLOG 落箱）：单向写箱、不按门铃，方向码 monitor2<角色>#   角色合法之外，方向也必须在白名单内（见 dir_ok）；非法方向 exit 2，不落盘、不按门铃
#   --check-dir：只跑角色与方向校验，合法即打印 OK 并 rc=0（机检用，无副作用）
#   helper 发出的单向汇报只写箱、不按门铃（本体扫箱收取）
# 序号：max(扫描 inbox/<to>/** 含 .doing/ 的现有最大号, inbox/<to>/.seq 高水位) + 1
set -eu
# lib 必须先载入：role_base / apt_role_base 等判据只有这一份实现
DIR="$(cd -P "$(dirname "$0")" && pwd -P)"; . "$DIR/lib-apt.sh"
TO="${1:?usage: send-msg.sh <to> <from> <slug> <body-file>}"
FROM="${2:?missing from}"
SLUG="${3:?missing slug}"
BODY="${4:?missing body file}"
DRY=0; CHECK_DIR=0; ORCA_WORKTREE=""; WT_OPT=""; ROOT_ARG=""
shift 4
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --check-dir) CHECK_DIR=1 ;;
    --root) ROOT_ARG="${2:?missing root}"; shift ;;
    --worktree) WT_OPT="${2:?missing worktree}"; shift ;;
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
# 发方白名单：apt-dir|apt-dm|apt-am|{角色}-helper（helper 成果单向汇报主体）；收方不含 helper
# helper 是纯分身（用户裁定）：无自己的 inbox、不接受输入框内容 —— 任务随 spawn-helper 一次性下发
# 角色名归一化：允许 <角色> 或 <角色>-<后缀>（多 harness 同一 workspace，如 apt-dir-pi-coding-agent / apt-dm-pi-coding-agent）。
# 角色名本身含连字符，故用正则锚定基底，不按首个 '-' 截断（否则 apt-dir-pi-coding-agent 会被截成 apt）。
role_base() { apt_role_base "${1:-}"; }   # 唯一实现在 lib-apt.sh（不再各脚本各写一遍）
# 方向白名单 —— 与 `ops/comms.md`「允许方向」表一一对应，本函数是该表的唯一实现。
#   apt-dir → apt-dm / apt-am / apt-tm        apt-dm → apt-dir / apt-tm
#   apt-am → apt-dir                          apt-tm → apt-dir / apt-dm
#   apt-dir ↔ apt-tm（2026-12-07 用户裁定：测试线整条归产品侧，DIR 派 TM、TM 回报 DIR）
#   apt-dm ↔ apt-tm（2026-12-14 用户裁定：direct_dm_tm_allowed 放开 —— 测试结论与
#     readiness 缺口可直达 DM，不再强制经 DIR 中转；**派发边不变**：DM 仍不派 TM、TM 仍由 DIR 派）
#   apt-de ↔ apt-tm（2026-12-16 用户裁定：跨线只读/结论消息边 —— DE 可直接向 TM 问
#     测试环境/readiness 结论、TM 可直接回测试结论/缺口给 DE，不改变派发边）
#   apt-de ↔ apt-spec-reviewer（2026-12-16 用户裁定：跨线只读/结论消息边 —— DE 可读判词、
#     reviewer 可回评审结论/阻断项，不改变派发边与判词权威）
#   {角色}-helper → 本体（单向汇报：无门铃、无回程）
# 拒绝：越级（apt-dir→apt-de / apt-ae 等执行层、执行层→apt-dir）、
#       跨部门（apt-dm↔apt-am、apt-am↔apt-tm、apt-am↔apt-de / apt-spec-reviewer）、
#       同角色自投。
dir_ok() {
  local to="$1" from="$2" tb fb
  tb="$(role_base "$to")"
  # 哨兵 monitor：单向写箱、不按门铃，方向 monitor2<角色>（不算角色族，故先于 role_base 判空）
  if [ "$from" = "monitor" ]; then
    [ -n "$tb" ] && return 0
    return 1
  fi
  fb="$(role_base "$from")"
  if [ -z "$tb" ] || [ -z "$fb" ]; then return 1; fi
  case "$from" in
    *-helper)
      if [ "$fb" = "$tb" ]; then return 0; fi
      return 1 ;;
  esac
  case "$tb" in
    apt-de|apt-spec-reviewer)
      # 子代理角色仅参与跨线只读/结论消息边（派发者不变）：DE ↔ TM、DE ↔ reviewer。
      case "$fb" in
        apt-de) case "$tb" in apt-tm|apt-spec-reviewer) return 0 ;; esac ;;
        apt-spec-reviewer) case "$tb" in apt-de) return 0 ;; esac ;;
        apt-tm) case "$tb" in apt-de) return 0 ;; esac ;;
      esac ;;
  esac
  case "$fb" in
    apt-dir)
      case "$tb" in apt-dm|apt-am|apt-tm) return 0 ;; esac ;;
    apt-dm)
      # 2026-12-14 用户裁定：direct_dm_tm_allowed 放开，DM 可直连 TM（派发边不变）。
      case "$tb" in apt-dir|apt-tm) return 0 ;; esac ;;
    apt-tm)
      # TM 的派发者与回报对象仍是 DIR；2026-12-14 起另可直连 DM（消息边，非派发边）；
      # 2026-12-16 起另可直连 DE（跨线只读/结论消息边）。
      case "$tb" in apt-dir|apt-dm|apt-de) return 0 ;; esac ;;
    apt-am)
      if [ "$tb" = "apt-dir" ]; then return 0; fi ;;
    apt-de)
      case "$tb" in apt-tm|apt-spec-reviewer) return 0 ;; esac ;;
    apt-spec-reviewer)
      case "$tb" in apt-de) return 0 ;; esac ;;
  esac
  return 1
}
# 收方：helper 无自己的 inbox，不接受；发方：<角色>-helper 合法。
case "$TO" in
  *-helper)
    echo "helper 不接受输入框内容、无自己的 inbox（任务随 spawn-helper 一次性下发，成果由 helper 单向汇报主体）：$TO 不能作收方" >&2; exit 2 ;;
esac
[ -n "$(role_base "$TO")" ] || { echo "bad role: $TO (want apt-dir|apt-dm|apt-am|apt-tm|apt-de|apt-spec-reviewer，可带 -后缀)" >&2; exit 2; }
case "$FROM" in
  monitor|*-helper) ;;
  *) [ -n "$(role_base "$FROM")" ] || { echo "bad role: $FROM (want apt-dir|apt-dm|apt-am|apt-tm|apt-de|apt-spec-reviewer|{角色}-helper|monitor)" >&2; exit 2; } ;;esac
# 方向：角色合法还不够 —— 队长互连 / 越级 / 跨部门一律拒绝（ops/comms.md 的允许方向表）
if ! dir_ok "$TO" "$FROM"; then
  echo "bad direction: ${FROM} -> ${TO}（允许：apt-dir→apt-dm|apt-am|apt-tm；apt-dm→apt-dir|apt-tm；apt-tm→apt-dir|apt-dm|apt-de；apt-am→apt-dir；apt-de↔apt-tm|apt-spec-reviewer；apt-spec-reviewer→apt-de；{角色}-helper→本体）" >&2
  exit 2
fi
[ -n "$WT_OPT" ] || {
  echo "拒绝：缺 --worktree（门铃默认强制 --worktree）。裸名 <名> 指 <项目根>/.worktrees/<名>，项目根目录树写 path:<项目根>；消息未落盘。" >&2
  exit 2; }
[ -f "$BODY" ] && [ -r "$BODY" ] || { echo "body file not found or unreadable: $BODY" >&2; exit 2; }
[ -s "$BODY" ] || { echo "body file is empty: $BODY" >&2; exit 2; }

# 收件箱定位到主工作树根（在 worktree 里跑也指回主树）；--root 可覆盖（哨兵带 --root 指向别处时用）
ROOT="${ROOT_ARG:-$(apt_root)}"

# 工作树选择器 -> 绝对路径。门铃只解析这个 worktree 内的 pane；换算不出真实目录即拒发（不猜）。
case "$WT_OPT" in
  path:*) WT_PATH="${WT_OPT#path:}" ;;
  /*)     WT_PATH="$WT_OPT" ;;
  *)      WT_PATH="$ROOT/.worktrees/$WT_OPT" ;;
esac
WT_PATH="${WT_PATH%/}"
if [ ! -d "$WT_PATH" ]; then
  echo "拒绝：工作树不存在 $WT_PATH（--worktree $WT_OPT）。消息未落盘。" >&2; exit 2
fi
case "$WT_PATH" in
  "$ROOT") ORCA_WORKTREE="path:$ROOT" ;;
  *)       ORCA_WORKTREE="$WT_PATH" ;;
esac
if [ "$CHECK_DIR" = 1 ]; then echo "OK"; exit 0; fi
BOX="$(apt_inbox_dir "$ROOT" "$TO")"
mkdir -p "$BOX/.doing"

# 串行化「算号 + 落盘 + 写 .seq」：同一 inbox 有多个写者（apt-dm / apt-am / 两个 helper）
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
# 落盘校验（2026-11-26 裁定 4）：内容读失败/写后不可读/大小不符一律硬失败，绝不「信落了、门铃没响」静默态
cp "$BODY" "$BOX/$NAME" || { echo "FATAL: 复制正文失败 $BODY -> $BOX/$NAME" >&2; exit 6; }
[ -r "$BOX/$NAME" ] && [ -s "$BOX/$NAME" ] || { echo "FATAL: 落盘后不可读或为空 $BOX/$NAME" >&2; exit 6; }
[ "$(wc -c < "$BOX/$NAME")" = "$(wc -c < "$BODY")" ] || { echo "FATAL: 落盘大小不符 $BOX/$NAME" >&2; exit 6; }
printf '%d\n' "$seq_num" > "$BOX/.seq.tmp" && mv "$BOX/.seq.tmp" "$BOX/.seq"
rmdir "$LOCK" 2>/dev/null || true; trap - EXIT

# helper 的单向汇报 / 哨兵的 ROLE_BACKLOG 只写箱、不按门铃（无门铃往返）：本体扫箱收取
case "$FROM" in
  monitor|*-helper) echo "$NAME"; exit 0 ;;
esac

# Orca 优先：Orca 运行时里常驻角色不是 herdr pane，且 orca 解析能把 worktree 维度做实。
# 解析失败时消息已落盘、rc=5、不得调用 terminal send（不退回全机、不回退 tab title）。
pane=""
if apt_orca_available; then
  resolved=""
  if ! resolved="$(apt_orca_resolve "$TO" "$ORCA_WORKTREE")"; then
    echo "WARN: Orca 收方解析失败（worktree=$WT_PATH）；消息已落盘 $NAME，门铃未发送" >&2
    echo "$NAME"; exit 5
  fi
  oh="$(printf '%s\n' "$resolved" | sed -n 's/^HANDLE=//p')"
  [ -n "$oh" ] || { echo "WARN: Orca 解析缺 handle；消息已落盘 $NAME" >&2; echo "$NAME"; exit 5; }
  MSG="你有新消息 ${NAME}，在 inbox/${TO}/"
  if "${ORCA_CLI_COMMAND:-orca}" terminal send --terminal "$oh" --text "$MSG" --enter --wait-submit 5 </dev/null >/dev/null 2>&1; then
    echo "doorbell(orca) -> $oh" >&2
    echo "$NAME"; exit 0
  fi
  echo "WARN: orca 门铃发送失败；消息已落盘 $NAME。重试必须重新解析 handle" >&2
  echo "$NAME"; exit 5
fi

# 先修正本进程 herdr 环境（父 shell；codex 的 shell 工具会复用陈旧 session 环境）
apt_herdr_env_fix "$TO" || true

# 寻址复用 lib-apt.sh 的 apt_pane_by_label（精确优先，唯一前缀回退；多命中给空 ⇒ 不猜）
pane="$(apt_pane_by_label "$TO")"
MSG="你有新消息 ${NAME}，在 inbox/${TO}/"

# herdr：worktree 维度必须与指定工作树一致。pane 的 cwd 落在其它 worktree 里即视为撞名，宁可不响。
if [ -z "$pane" ]; then
  # 2026-12-04 审计 P1-4：rc 语义必须与 Orca 分支一致（门铃未送达 = rc=5）。
  # 此前 herdr 解析失败 rc=0 仅 WARN，调用方按退出码判断会误判「已通知」。
  echo "WARN: pane label '$TO' not found in worktree $WT_PATH; message written, doorbell skipped" >&2
  echo "$NAME"; exit 5
fi
if [ "$WT_PATH" != "$ROOT" ]; then
  _cwd="$(apt_herdr pane list --workspace "${HERDR_WORKSPACE_ID:-}" 2>/dev/null \
          | jq -r --arg p "$pane" '.result.panes[]? | select(.pane_id==$p) | .cwd // ""' 2>/dev/null | head -1 || true)"
  _cwd="${_cwd%/}"
  case "$_cwd" in
    ""|"$WT_PATH"|"$WT_PATH"/*) ;;
    *) echo "WARN: pane $pane 的 cwd=$_cwd 不在工作树 $WT_PATH（撞名，不响铃）；消息已落盘 $NAME" >&2
       echo "$NAME"; exit 5 ;;
  esac
fi
# 用 apt_herdr（认 $APT_HERDR_SOCKET_PATH）—— apt_pane_by_label 跨 session 命中时已把该变量修正
#
# **herdr 门铃的唯一通道是 `herdr agent prompt`**（用户裁定 2026-12-14：harness 跑在 herdr 上
# 就用 `herdr agent prompt` 提交 prompt，即 CLI 自己描述的 "Submit a prompt to an agent"）。
#
# 为什么不再退回 `pane send-text` + `pane send-keys enter`：那是「往终端里敲字」，
# ① 不经过 herdr 的 agent 提交面，拿不到 `agent_prompted` 这类可观测收据；
# ② 输入框被占用时 Enter 会被吞（文本进去、回车没进），落成「看起来发了」；
# ③ 于是调用方只能凭「命令没报错」猜送达 —— 正是团队纪律禁止的那种猜。
# 现在一律用 agent prompt：`--wait` 等一个真实状态观测（idle/done/blocked），
# 拿到 `agent_prompted` 才算提交被接受；失败就 rc=5 报未送达，消息留在盘上，不假称已通知。
#
# 失败时的已知类别（照抄 herdr 自己的错误码，便于定位而非改写措辞）：
#   agent_not_found      —— 目标不是 herdr 认识的 agent（pane 里是裸 shell？）
#   agent_not_ready      —— pane 前台进程没被识别成 agent（如 cbc；先 `herdr agent explain <pane>`）
#   agent_blocked        —— agent 已阻塞，提交被拒（先请用户处理，不重投）
#   agent_prompt_stalled —— 已接受但没有观测到 working/blocked（复核 pane 输出）
# 这四类都不是「重敲一遍可能就好了」，所以不做退避重试、不静默降级。
out="$(apt_herdr agent prompt "$pane" "$MSG" --wait --timeout "${APT_DOORBELL_TIMEOUT_MS:-15000}" 2>&1 || true)"
case "$out" in
  *agent_prompted*)
    echo "doorbell(herdr) -> $pane" >&2 ;;
  *)
    echo "WARN: herdr agent prompt 未接受（pane=$pane）；消息已落盘 $NAME，未送达" >&2
    printf '%s\n' "$out" | head -3 >&2
    # agent_not_ready 的最常见因就是 pane 前台是 cbc/codebuddy（herdr 未识别为 agent）。
    # 这里只**多给一个定位事实**，不改行为：仍然不退回敲键盘、不重试。
    if apt_pane_is_cbc "$pane"; then
      echo "WARN: 该 pane 前台进程是 codebuddy/cbc（apt_pane_is_cbc 命中）——herdr 对它的 agent 识别常报 agent_not_ready。" >&2
    fi
    echo "WARN: 定位用 \`herdr agent explain $pane\`；该 pane 的前台进程须被 herdr 识别为 agent。" >&2
    echo "$NAME"; exit 5 ;;
esac
echo "$NAME"
