#!/usr/bin/env bash
# 回收 orca-launch.sh 派生终端（台账仅作资源所有权与回收，不作消息寻址）。
# 用法：bash orca-reap.sh [--role <name>] [--dry-run] [--list] [--root <项目根>]
#       bash orca-reap.sh --orphans [--close --confirm-orphans]   # 裸 shell 清点/关闭
#   --role   只回收该角色派生的终端
#   --root   台账所在项目根（缺省取当前目录所在仓库的主工作树根）
#   --dry-run / --list  只列出，不关闭
#   --orphans           列出 identity=None 的 pane（不经台账，含非 apt 派生）
#   --close             只列候选；真关必须再带 --confirm-orphans（2026-12-04 审计 P1-8）
#   --confirm-orphans   与 --close 连用才真关 identity=None 的 pane；关前逐个
#                       orca terminal read 落盘快照，便于事后追溯前台状态
# 台账：<项目根>/.apt/orca-terminals.tsv
#   （handle / role / harness / worktree / 创建时间 / pane_key）
#   pane_key = "<tabId>:<leafId>"；旧台账只有前 5 列，读取时按 "-" 补齐，不丢行。
# 已经不在运行的 handle 会从台账静默清掉（终端被手动关掉或进程已退）。
# 退出码：0 全部回收或无事可做；4 有终端关闭失败。
set -eu
ROLE=""; DRY=0; LIST=0; ROOT=""; ORPHANS=0; CLOSE=0; CONFIRM_ORPHANS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --role) ROLE="${2:?missing role}"; shift ;;
    --root) ROOT="${2:?missing project root}"; shift ;;
    --dry-run) DRY=1 ;;
    --list) LIST=1 ;;
    --orphans) ORPHANS=1 ;;
    --close) CLOSE=1 ;;
    --confirm-orphans) CONFIRM_ORPHANS=1 ;;
    *) echo "unknown arg: $1（只认 --role / --root / --dry-run / --list / --orphans / --close / --confirm-orphans）" >&2; exit 2 ;;
  esac
  shift
done

if [ -z "$ROOT" ]; then
  ROOT="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null | sed 's#/\.git$##' || pwd)"
fi
LEDGER="$ROOT/.apt/orca-terminals.tsv"
# --orphans 走实时 terminal list，不经台账：没有台账也必须能清点/确认（否则
# 刚装好、尚未派过终端的环境里，裸 shell 永远清不掉）。台账早退只用于常规回收。
if [ "$ORPHANS" != 1 ] && [ ! -f "$LEDGER" ]; then
  echo "orca-reap: 无派生台账 $LEDGER（没有 apt 派生的终端）"; exit 0
fi

command -v orca >/dev/null 2>&1 || { echo "orca-reap: 本机没有 orca CLI" >&2; exit 3; }
live="$(orca terminal list --json 2>&1)" || { echo "orca-reap: terminal list 失败：$live" >&2; exit 4; }
live_handles="$(printf '%s' "$live" | python3 -c '
import json,sys
d=json.load(sys.stdin); r=d.get("result",d)
print("\n".join(t.get("handle","") for t in (r.get("terminals") or [])))
' 2>/dev/null || true)"

# ---- 裸 shell 清点（运行时建议 #6）------------------------------------------
# identity=None 的 pane 通常是没有 agent 在跑的裸 shell；它们会一直占着 tab 位。
# 本模式**不经台账**（裸 shell 本来就不在台账里），只按 identity 判；--close 才真关。
if [ "$ORPHANS" = 1 ]; then
  rows="$(printf '%s' "$live" | python3 -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: sys.exit(0)
r=d.get("result",d)
for t in (r.get("terminals") or []):
    if not t.get("agentIdentity"):
        print("%s\t%s\t%s" % (t.get("handle",""), t.get("connected"), t.get("title","")))
' 2>/dev/null || true)"
  if [ -z "$rows" ]; then echo "orca-reap: 无 identity=None 的 pane"; exit 0; fi
  echo "orca-reap: identity=None 的 pane（裸 shell）："
  printf '%s\n' "$rows" | awk -F'\t' '{printf "  %s\tconnected=%s\t%s\n", $1, $2, $3}'
  if [ "$CLOSE" != 1 ]; then
    echo "  只列出，未关闭。真关需 --close --confirm-orphans（两步显式确认）"
    exit 0
  fi
  if [ "$CONFIRM_ORPHANS" != 1 ]; then
    echo "  --close 只列候选，未关闭：identity=None 的 pane 可能正在跑别人的命令。" >&2
    echo "  逐个 orca terminal read --terminal <handle> 核对前台后，再加 --confirm-orphans 真关。" >&2
    exit 2
  fi
  # 真关前逐个留快照：即使 shell 解析不了 read 的输出格式，事后也能从快照追前台状态。
  snap_dir="$ROOT/.apt/orca-reap-snapshots"
  mkdir -p "$snap_dir" || { echo "快照目录创建失败：$snap_dir" >&2; exit 4; }
  snap_ts="$(date +%Y%m%dT%H%M%S)"
  n_o=0; f_o=0
  while IFS=$'\t' read -r h c t; do
    [ -n "$h" ] || continue
    safe="$(printf '%s' "$h" | tr -c 'A-Za-z0-9._-' '_')"
    orca terminal read --terminal "$h" > "$snap_dir/$snap_ts-$safe.txt" 2>&1 || true
    if orca terminal close --terminal "$h" >/dev/null 2>&1; then echo "  closed $h  $t（快照 $snap_ts-$safe.txt）"; n_o=$((n_o+1));
    else echo "  FAILED $h  $t" >&2; f_o=$((f_o+1)); fi
  done <<EOF2
$rows
EOF2
  echo "orca-reap: 裸 shell 关闭 $n_o，失败 $f_o"
  [ "$f_o" = 0 ] || exit 4
  exit 0
fi

# 锁覆盖整段读-处理-写，防并发 reap/launch 互相覆盖台账（2026-12-04 审计 P1-10）。
exec {_lock}> "$LEDGER.lock"; flock "$_lock"
tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
n=0; fail=0; kept=0
while IFS=$'\t' read -r handle role harness wt ts pane_key; do
  [ -n "$handle" ] || continue
  pane_key="${pane_key:--}"
  if ! printf '%s\n' "$live_handles" | grep -qx "$handle"; then
    continue   # 终端已不存在：从台账清掉，不计数
  fi
  if [ -n "$ROLE" ] && [ "$role" != "$ROLE" ]; then
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$handle" "$role" "$harness" "$wt" "$ts" "$pane_key" >> "$tmp"; kept=$((kept+1))
    continue
  fi
  n=$((n+1))
  if [ "$LIST" = 1 ] || [ "$DRY" = 1 ]; then
    echo "would close $handle  ${role}/${harness}  $wt  pane_key=$pane_key"
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$handle" "$role" "$harness" "$wt" "$ts" "$pane_key" >> "$tmp"; kept=$((kept+1))
    continue
  fi
  if orca terminal close --terminal "$handle" >/dev/null 2>&1; then
    echo "closed $handle  ${role}/${harness}  pane_key=$pane_key"
  else
    echo "FAILED to close $handle  ${role}/${harness}" >&2
    fail=$((fail+1))
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$handle" "$role" "$harness" "$wt" "$ts" "$pane_key" >> "$tmp"; kept=$((kept+1))
  fi
done < "$LEDGER"
mv "$tmp" "$LEDGER"
[ "$n" -gt 0 ] || echo "orca-reap: 无匹配的派生终端（role=${ROLE:-any}）"
[ "$kept" -gt 0 ] || rm -f "$LEDGER"
flock -u "$_lock"; exec {_lock}>&-
[ "$fail" = 0 ] || exit 4
