#!/usr/bin/env bash
# 本体角色用：任务完成后回收 helper pane（只关 helper pane，不影响派生者 pane 与所在 tab；非创建者不得代关）
# 用法：bash close-helper.sh <apt-dir|apt-dm|apt-am> [--force] [--dry-run]
# 退出码：0 已关/无可关（--dry-run 也算 0）；2 用法或角色非法；
#          3 有未读未收口的 helper 回报、拒绝关闭（--force 才越过）；4 平台关闭动作失败。
#   收件箱安检：只把 ^[0-9]+-{角色}-helper2{角色}- 方向的消息（含 .doing/）算该 helper 的未读/未收口
set -eu
ROLE="${1:?usage: close-helper.sh <apt-dir|apt-dm|apt-am> [--force] [--dry-run]}"
shift || true
FORCE=0; DRY=0
for a in "$@"; do
  case "$a" in --force) FORCE=1 ;; --dry-run) DRY=1 ;; *) echo "unknown arg: $a" >&2; exit 2 ;; esac
done
DIR="$(cd -P "$(dirname "$0")" && pwd -P)"; . "$DIR/lib-apt.sh"
apt_inbox_role_ok "$ROLE" || { echo "bad role: $ROLE (want $APT_INBOX_ROLES)" >&2; exit 2; }
LABEL="${ROLE}-helper"          # 规范身份：方向码、回报 FROM、注册表 role 列仍用它
RESOLVE_LABEL="$LABEL"          # 解析名：orca paneTitle 可能是「派生者 pane 名-helper」（F6）

# 公共库必须在第一次用 apt_herdr 之前 source（此前放在下面，导致本脚本恒报 pane list 失败）

# 平台分支：herdr 按 label 查 pane_id；orca 按 paneTitle(+worktree) 现查 handle（不读台账寻址）
PLATFORM="$(bash "$APT_SCRIPTS_DIR_REAL/runtime-detect.sh" 2>/dev/null || true)"
WT_SEL=""; HANDLE=""
if [ "$PLATFORM" = orca ]; then
  WT_SEL="path:$(apt_root)"
  # F6：显示名与规范身份解耦。先按 $ORCA_TERMINAL_HANDLE 取 paneTitle，
  # 再按注册表 title 列（col 5）反查；都不中才回落规范名 $LABEL。
  _orca="${ORCA_CLI_COMMAND:-orca}"
  if [ -n "${ORCA_TERMINAL_HANDLE:-}" ] && command -v "$_orca" >/dev/null 2>&1; then
    DISPLAY="$("$_orca" terminal list --json 2>/dev/null | python3 -c 'import json,sys
h=sys.argv[1]
try: d=json.load(sys.stdin)
except Exception: sys.exit(0)
for t in (d.get("result",d).get("terminals") or []):
    if t.get("handle")==h and t.get("paneTitle"):
        print(t["paneTitle"]); break' "${ORCA_TERMINAL_HANDLE}" 2>/dev/null || true)"
    [ -n "$DISPLAY" ] && RESOLVE_LABEL="$DISPLAY"
  fi
  if [ "$RESOLVE_LABEL" = "$LABEL" ] && [ -f "$(apt_root)/.apt/panes.tsv" ]; then
    DISPLAY="$(awk -F'\t' -v r="$LABEL" '$1==r && $5!="" {print $5; exit}' "$(apt_root)/.apt/panes.tsv" 2>/dev/null || true)"
    [ -n "$DISPLAY" ] && RESOLVE_LABEL="$DISPLAY"
  fi
  HANDLE="$(EXISTING="$(apt_orca_resolve "$RESOLVE_LABEL" "$WT_SEL" 2>/dev/null || true)" \
    python3 -c 'import os;print("".join(l[7:] for l in os.environ.get("EXISTING","").splitlines() if l.startswith("HANDLE=")))')"
  if [ -z "$HANDLE" ]; then
    echo "$RESOLVE_LABEL not found (already closed?)"
    exit 0
  fi
  pane="$HANDLE"
else
if ! list="$(apt_herdr pane list --workspace "${HERDR_WORKSPACE_ID:-}" 2>/dev/null)"; then
  echo "ERROR: herdr pane list 失败，无法确认 $LABEL 状态（不按已关闭处理）" >&2
  exit 4
fi
pane="$(printf '%s' "$list" | jq -r --arg l "$LABEL" '.result.panes[]? | select(.label==$l) | .pane_id' 2>/dev/null | head -1 || true)"
if [ -z "$pane" ]; then
  if [ "$DRY" = 1 ] && [ -z "$list" ]; then
    echo "(dry) herdr 不可用（pane list 为空），按占位 pane 走完分支" >&2
    pane="<${LABEL}-pane>"
  else
    echo "$LABEL not found (already closed?)"
    exit 0
  fi
fi
fi

# 收件箱定位到主工作树根（与 send-msg / msg-take 同口径；在 worktree 里跑也指回主树）
root="$(apt_root)"
inbox="$(apt_inbox_dir "$root" "$ROLE")"
# 未读按方向过滤：只把 ^[0-9]+-{角色}-helper2{角色}- 的消息（含 .doing/）算该 helper 的未读/未收口
pat="^[0-9]+-${LABEL}2${ROLE}-"
unread="$(find "$inbox" -maxdepth 1 -name '*.md' -printf '%f\n' 2>/dev/null | grep -E "$pat" | head -1 || true)"
doing="$(find "$inbox/.doing" -maxdepth 1 -name '*.md' -printf '%f\n' 2>/dev/null | grep -E "$pat" | head -1 || true)"
if [ "$FORCE" != 1 ] && { [ -n "$unread" ] || [ -n "$doing" ]; }; then
  echo "REFUSE: $inbox 还有 ${LABEL}2${ROLE} 方向的未读或未收口消息（未读 ${unread:-无} / 未收口 ${doing:-无}）；先处理，或加 --force" >&2
  exit 3
fi

echo "人工确认清单（关闭 $LABEL 前逐项确认）：① 回报已入账 ② worktree 已 git worktree remove（由关闭者确认）③ 未读自动判（本脚本按 ${LABEL}2${ROLE} 方向查过）"
if [ "$PLATFORM" = orca ]; then
  if [ "$DRY" = 1 ]; then echo "+ orca terminal close --terminal $pane"; else
    "${ORCA_CLI_COMMAND:-orca}" terminal close --terminal "$pane" || exit 4
    # 台账 ② 该 helper 的寻址行随终端一起清；台账 ① 由 orca-reap.sh 按 handle 清
    REG="$root/.apt/panes.tsv"
    if [ -f "$REG" ]; then
      _tmp="$(mktemp)"; awk -F'\t' -v r="$LABEL" '$1!=r' "$REG" > "$_tmp" || true; mv "$_tmp" "$REG"
    fi
    echo "closed $LABEL ($pane)（orca；派生者终端不受影响）"
  fi
  exit 0
fi
if [ "$DRY" = 1 ]; then echo "+ herdr pane close $pane"; else
  apt_herdr pane close "$pane"
  echo "closed $LABEL ($pane)（派生者 pane 与所在 tab 保留）"
fi
