#!/usr/bin/env bash
# monitor-tick.sh —— 哨兵：只在「人该被叫醒」时开口（吸收 agy /swarm 的 @monitor）。
#
# 为什么需要：常驻 pane 全部空闲、票却还没关，是**静默**的卡住；2026-11-20 实测过一次
# （运行时 10:22 重启后三个 agent 全灭，静默近两小时才由人发现）。lib-apt.sh 已有
# 「未读/在办」的观测能力，缺的只是一个**定时触发者**和**去重**。
#
# 只报四种态（其余一律不说话）：
#   ① ALL-WAITING-BUT-OPEN：所有常驻角色 inbox 空、.doing/ 空，但仍存在开放票
#   ② MISSED-MSG         ：某角色有 .md 在 inbox 超过 --stale-min 分钟未认领
#   ③ STUCK-DOING        ：某角色有 .md 在 .doing/ 超过 --stale-min 分钟未收口
#                          （2026-12-04：.doing 无租约，角色崩溃会假报「在忙」而永不告警）
#   ④ ROLE_BACKLOG       ：某常驻角色积压 ≥ --backlog-min 条超期待办 → **点名该角色**，
#                          并把这一行落进它自己的 inbox（2026-12-07 修 D1）。
#                          为什么需要：`apt-dir/ops/helper.md` 的派生判据是「本体工作态 +
#                          ≥1 条待办积压 >10 分钟」，而此前唯一能算出它的就是本脚本，
#                          本脚本却只贴 DIR 的公告板 —— DM 永远收不到「我该派 helper 了」。
#                          判据不可观测 ⇒ 义务无法执行（apt-dm 从不派 helper 的根因）。
#
# 能力边界：只做「判定 + 记录 + 点名」。不派活、不起 pane、不改票面、不自动 recover；
#   也不替角色决定「该不该派 helper」—— 落箱内容只有事实与指针，动作仍归本体。
#   人在瞎忙但没产出，它看不出来（那要靠票面与判据）。crontab 没挂时它根本不会跑。
# 用法：bash monitor-tick.sh [--root DIR] [--window MIN] [--stale-min N] [--backlog-min N]
#                            [--dry-run] [--verbose]
# 退出码：0=本轮无告警；3=有告警（**不是错误**，便于 cron 区分）；2=用法错
# 去重：同一种告警在 --window 分钟内只报一次（默认 30），状态写在 <root>/monitor/state/
#       ④ 按角色分别去重（<root>/monitor/state/last-ROLE_BACKLOG-<角色>.ts）
# 记录：<root>/monitor/ticks.tsv 只追加；若 board-append.sh 存在，同时把告警贴到公告板
set -u

ROOT=""
WINDOW=30
STALE=10
BACKLOG=3
DRY=0
VERBOSE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2:-}"; shift 2 ;;
    --window) WINDOW="${2:-30}"; shift 2 ;;
    --stale-min) STALE="${2:-10}"; shift 2 ;;
    --backlog-min) BACKLOG="${2:-3}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    --verbose|-v) VERBOSE=1; shift ;;
    -h|--help) sed -n '2,26p' "$0"; exit 0 ;;
    *) echo "用法错：未知参数 $1" >&2; exit 2 ;;
  esac
done

case "$WINDOW" in ''|*[!0-9]*) echo "用法错：--window 须为非负整数" >&2; exit 2 ;; esac
case "$STALE"  in ''|*[!0-9]*) echo "用法错：--stale-min 须为非负整数" >&2; exit 2 ;; esac
case "$BACKLOG" in ''|*[!0-9]*) echo "用法错：--backlog-min 须为非负整数" >&2; exit 2 ;; esac

# lib 无条件载入：收件箱目录要用 apt_inbox_dir（前缀走契约，存量项目沿用旧前缀），
# 它和 apt_root 一样与 --root 无关。
SELF_DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
# shellcheck disable=SC1091
. "$SELF_DIR/lib-apt.sh"
if [ -z "$ROOT" ]; then
  ROOT="$(apt_root)"
fi
[ -d "$ROOT" ] || { echo "用法错：--root 不是目录：$ROOT" >&2; exit 2; }

ROLES="${APT_MONITOR_ROLES:-${APT_INBOX_ROLES:-apt-dir apt-dm apt-am}}"
STATE_DIR="$ROOT/monitor/state"
LOG="$ROOT/monitor/ticks.tsv"
NOW="$(date +%s)"
NOW_ISO="$(date '+%Y-%m-%d %H:%M:%S')"

log_line() {
  [ "$DRY" = "1" ] && return 0
  mkdir -p "$(dirname "$LOG")" 2>/dev/null || true
  printf '%s\t%s\t%s\n' "$NOW_ISO" "$1" "$2" >> "$LOG"
}
note() { [ "$VERBOSE" = "1" ] && printf 'ok  %s\n' "$*"; return 0; }

# ---- 1. 读入观测：每角色是否有未读 / 在办 ----------------------------------
waiting_roles=""; busy_roles=""; missed=""; stuck_doing=""; backlog_list=""
for r in $ROLES; do
  inbox="$(apt_inbox_dir "$ROOT" "$r")"
  unread_old=""; unread_any=""; doing=""; doing_old=""
  stale_inbox=0; stale_doing=0
  if [ -d "$inbox" ]; then
    unread_any="$(find "$inbox" -maxdepth 1 -name '*.md' -print -quit 2>/dev/null || true)"
    unread_old="$(find "$inbox" -maxdepth 1 -name '*.md' -mmin "+$STALE" -print -quit 2>/dev/null || true)"
    if [ -n "$unread_old" ]; then
      stale_inbox="$(find "$inbox" -maxdepth 1 -name '*.md' -mmin "+$STALE" -printf 'x\n' 2>/dev/null | wc -l)"
    fi
    if [ -d "$inbox/.doing" ]; then
      doing="$(find "$inbox/.doing" -maxdepth 1 -name '*.md' -print -quit 2>/dev/null || true)"
      # 2026-12-04 审计 P1-5：.doing 无租约 —— 角色崩溃后消息永久卡在「在办」，
      # 监控反而判「在忙」不告警。用 mtime 复用 --stale-min 作租约窗口：
      # 认领超过 STALE 分钟仍未 msg-done 的消息 = 疑似卡死，单独点名。
      doing_old="$(find "$inbox/.doing" -maxdepth 1 -name '*.md' -mmin "+$STALE" -print -quit 2>/dev/null || true)"
      if [ -n "$doing_old" ]; then
        stale_doing="$(find "$inbox/.doing" -maxdepth 1 -name '*.md' -mmin "+$STALE" -printf 'x\n' 2>/dev/null | wc -l)"
      fi
    fi
  fi
  if [ -n "$unread_any" ] || [ -n "$doing" ]; then
    busy_roles="$busy_roles $r"
    note "$r 在忙（未读=$([ -n "$unread_any" ] && echo y || echo n) 在办=$([ -n "$doing" ] && echo y || echo n)）"
  else
    waiting_roles="$waiting_roles $r"
  fi
  if [ -n "$unread_old" ]; then
    missed="$missed $r:$(basename "$unread_old")"
  fi
  if [ -n "$doing_old" ]; then
    stuck_doing="$stuck_doing $r:$(basename "$doing_old")"
  fi
  # ROLE_BACKLOG：按角色统计 inbox + .doing 中超 STALE 分钟的待办；
  # 达到 --backlog-min 即记下（角色:条数），稍后点名并落进该角色自己的 inbox。
  backlog_n=$((stale_inbox + stale_doing))
  if [ "$backlog_n" -ge "$BACKLOG" ]; then
    backlog_list="$backlog_list $r:$backlog_n"
  fi
done

# ---- 2. 读入观测：是否还有开放票 -------------------------------------------
open_list=""
if [ -d "$ROOT/docs/dev/tickets" ]; then
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    # 副本/作废横幅（前 8 行）不算开放票；「编号更正」例外（它仍是有效件）
    head8="$(head -8 "$f" 2>/dev/null || true)"
    case "$head8" in
      *作废*|*副本*|*残留*|*重复*)
        case "$head8" in *编号更正*) ;; *) continue ;; esac ;;
    esac
    st="$(grep -m1 -E '^[[:space:]]*[-*][[:space:]]*状态[[:space:]]*[:：]' "$f" 2>/dev/null || true)"
    [ -n "$st" ] || continue
    case "$st" in
      *已完成*|*已合流*|*已通过*|*已作废*|*已取代*|*已执行*|*已落地*) continue ;;
    esac
    open_list="$open_list $(basename "$f")"
  done < <(find "$ROOT/docs/dev/tickets" -maxdepth 1 -name '*.md' 2>/dev/null | sort)
fi

# ---- 3. 判定 + 去重 ---------------------------------------------------------
alerts=0
dedupe_ok() { # $1=kind ；返回 0=可以报（窗口外或从未报过）
  local kind="$1" f="$STATE_DIR/last-$1.ts" last=0
  [ -f "$f" ] && last="$(cat "$f" 2>/dev/null || echo 0)"
  case "$last" in ''|*[!0-9]*) last=0 ;; esac
  [ "$WINDOW" -eq 0 ] && return 0
  [ $((NOW - last)) -ge $((WINDOW * 60)) ] && return 0
  return 1
}
stamp() { [ "$DRY" = "1" ] || { mkdir -p "$STATE_DIR"; printf '%s' "$NOW" > "$STATE_DIR/last-$1.ts"; }; }

emit() { # $1=kind  $2=摘要
  alerts=$((alerts + 1))
  printf 'MONITOR %s | %s\n' "$1" "$2"
  log_line "$1" "$2"
  if [ "$DRY" = "0" ] && [ -x "$ROOT/apt-dir/scripts/board-append.sh" ]; then
    bash "$ROOT/apt-dir/scripts/board-append.sh" --role apt-dir --type block --summary "$1: $2" >/dev/null 2>&1 || true
  fi
  stamp "$1"
}

# ROLE_BACKLOG 落箱：只给事实 + 指针，不替本体决策（monitor 不变成决策者）。
# 走 send-msg.sh（方向 monitor2<角色>，来实现在 send-msg.sh 的 --root/发方白名单），
# 使该角色下次扫箱必然看到；send-msg.sh 对 monitor 发方不按门铃（本体扫箱收取）。
drop_backlog_note() { # $1=角色  $2=超期待办条数  $3=摘要
  local role="$1" cnt="$2" summary="$3" body name
  body="$(mktemp "${TMPDIR:-/tmp}/monitor-backlog.XXXXXX")"
  {
    printf 'MONITOR ROLE_BACKLOG | %s\n' "$summary"
    printf '事实：inbox/%s/（含 .doing/）中有 %s 条待办超过 %s 分钟未收口。\n' "$role" "$cnt" "$STALE"
    printf '指针：apt-dir/ops/helper.md —— 常驻角色容量不足时的派生判据与细则。\n'
    printf '本条只报事实与指针，不替本体决策；是否扩容、如何扩容由本体决定。\n'
  } > "$body"
  if [ "$DRY" = "1" ]; then
    printf '+ send-msg.sh %s monitor role-backlog … (--root %s)\n' "$role" "$ROOT"
    rm -f "$body"
    return 0
  fi
  if [ -x "$SELF_DIR/send-msg.sh" ]; then
    name="$(bash "$SELF_DIR/send-msg.sh" "$role" monitor role-backlog "$body" \
              --worktree "path:$ROOT" --root "$ROOT" 2>/dev/null)" || {
      echo "WARN: ROLE_BACKLOG 落箱失败（$role），告警仍已贴公告板" >&2
      rm -f "$body"
      return 1
    }
    note "ROLE_BACKLOG 已落箱 $name -> inbox/$role/"
  fi
  rm -f "$body"
  return 0
}

emit_backlog() { # $1=角色  $2=超期待办条数
  local role="$1" cnt="$2"
  local key="ROLE_BACKLOG-$role"
  if ! dedupe_ok "$key"; then
    note "$key 在 ${WINDOW}min 窗口内已报过，跳过"
    return 0
  fi
  alerts=$((alerts + 1))
  local summary="角色=$role 超期待办=$cnt 条（阈值 ${STALE}min / 条数阈值 $BACKLOG）"
  printf 'MONITOR ROLE_BACKLOG | %s\n' "$summary"
  log_line "ROLE_BACKLOG" "$summary"
  if [ -x "$ROOT/apt-dir/scripts/board-append.sh" ]; then
    bash "$ROOT/apt-dir/scripts/board-append.sh" --role apt-dir --type block --summary "ROLE_BACKLOG: $summary" >/dev/null 2>&1 || true
  fi
  drop_backlog_note "$role" "$cnt" "$summary"
  stamp "$key"
}

w_count="$(printf '%s' "$waiting_roles" | wc -w)"
o_count="$(printf '%s' "$open_list" | wc -w)"
note "waiting=$w_count busy=$(printf '%s' "$busy_roles" | wc -w) open=$o_count"

if [ "$w_count" -gt 0 ] && [ "$o_count" -gt 0 ] && [ "$busy_roles" = "" ]; then
  if dedupe_ok ALL-WAITING-BUT-OPEN; then
    emit ALL-WAITING-BUT-OPEN "全部常驻角色空闲（$(printf '%s' "$waiting_roles" | sed 's/^ //')），但仍有 $o_count 张票未关：$(printf '%s' "$open_list" | sed 's/^ //' | cut -c1-160)"
  else
    note "ALL-WAITING-BUT-OPEN 在 ${WINDOW}min 窗口内已报过，跳过"
  fi
fi

if [ -n "$missed" ]; then
  if dedupe_ok MISSED-MSG; then
    emit MISSED-MSG "超过 ${STALE}min 未认领：$(printf '%s' "$missed" | sed 's/^ //' | cut -c1-160)"
  else
    note "MISSED-MSG 在 ${WINDOW}min 窗口内已报过，跳过"
  fi
fi

if [ -n "$stuck_doing" ]; then
  if dedupe_ok STUCK-DOING; then
    emit STUCK-DOING "认领超过 ${STALE}min 未收口（疑似角色崩溃/遗弃）：$(printf '%s' "$stuck_doing" | sed 's/^ //' | cut -c1-160)"
  else
    note "STUCK-DOING 在 ${WINDOW}min 窗口内已报过，跳过"
  fi
fi

# ④ ROLE_BACKLOG：按角色点名 + 落进该角色 inbox（D1 核心：让「我积压了」对 DM 可见）
for pair in $backlog_list; do
  r="${pair%%:*}"; cnt="${pair##*:}"
  emit_backlog "$r" "$cnt"
done

if [ "$alerts" -gt 0 ]; then exit 3; fi
note "本轮无告警"
exit 0
