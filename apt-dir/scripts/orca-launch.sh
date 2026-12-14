#!/usr/bin/env bash
# 在 Orca 里按矩阵 start_cmd（自动档）起一个 harness 终端，并登记到派生台账供回收。
# 用法：bash orca-launch.sh <harness> [--worktree <selector>] [--role <name>] [--dry-run]
#   harness     pi-coding-agent / codebuddy / claudecode / codex / hermes / opencode2（矩阵 harnesses: 段）
#   --worktree  缺省 path:$PWD；也可传 id: / name: / branch: 等 orca 选择器
#   --role      角色名，写进台账（缺省用 harness 名）
#   --dry-run   只打印将执行的命令，不创建终端
#   --force     角色已有 live 终端且 harness 不同时仍然创建（默认只警告，不阻断）
# 两份台账，职责不重（2026-11-26 用户裁定「worktree + pane 注册表」）：
#   ① 回收台账 .apt/orca-terminals.tsv（6 列：handle/role/harness/worktree/created_ts/pane_key）
#      只声明资源所有权供 orca-reap.sh 关闭终端；**不得**被发送逻辑读取寻址。
#   ② 寻址注册表 .apt/panes.tsv（8 列：role/worktree_path/handle/harness/title/tabId/leafId/created_ts）
#      orca-resolve.sh 在 paneTitle 为空时按其最近一行做 (worktree_path 一致 + tabId:leafId) 复合键回查。
#      这里记的是 tabId/leafId 分列，不是拼好的 pane_key —— 拆开才能对各列做校验。
# 为什么不由标题认领：harness 起来后会自己改标题（实测 pi 把标签改成「π - proj」），且 tab title
# 在同一 tab 的多个 pane 间共享（实测 `dir&am` 同时挂在 apt-dir 与 apt-am 上），标题不能区分 pane。
# 启动时仍把 paneTitle 写成 apt:<role>:<harness>，但那只是给人和 resolver 第①条路径的；headless 下
# set-pane-title 恒报 terminal_handle_stale，真正兜底的是这份注册表。
# 生命周期：谁派生谁回收；工作完成（或失败、放弃）后跑 orca-reap.sh。
set -eu
HARNESS="${1:?usage: orca-launch.sh <harness> [--worktree <sel>] [--role <name>] [--dry-run]}"
shift || true
WT=""; ROLE=""; DRY=0; FORCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --worktree) WT="${2:?missing worktree selector}"; shift ;;
    --role) ROLE="${2:?missing role}"; shift ;;
    --dry-run) DRY=1 ;;
    --force) FORCE=1 ;;
    *) echo "unknown arg: $1（只认 --worktree / --role / --dry-run）" >&2; exit 2 ;;
  esac
  shift
done

DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
MATRIX="$DIR/harness-matrix.sh"
# 退出码：0 已创建/--dry-run 已打印；2 用法或参数非法；
#          3 环境不满足（缺 harness-matrix.sh、无 orca CLI、矩阵缺 start_cmd）；
#          4 terminal create 失败；5 已创建但解析不到可用终端。
[ -x "$MATRIX" ] || { echo "orca-launch: 缺 harness-matrix.sh" >&2; exit 3; }

if ! bash "$MATRIX" list | grep -qx "$HARNESS"; then
  echo "orca-launch: 未知 harness '$HARNESS'（可选：$(bash "$MATRIX" list | tr '\n' ' ')）" >&2
  exit 2
fi
command -v orca >/dev/null 2>&1 || { echo "orca-launch: 本机没有 orca CLI" >&2; exit 3; }

CMD="$(bash "$MATRIX" get "$HARNESS" start_cmd)"
[ -n "$CMD" ] || { echo "orca-launch: 矩阵缺 $HARNESS 的 start_cmd" >&2; exit 3; }
# start_cmd 里的 $APT_SCRIPTS_DIR 在此展开成绝对路径（终端里的 shell 未必带该变量）
CMD="${CMD//\$APT_SCRIPTS_DIR/$DIR}"
ROLE="${ROLE:-$HARNESS}"
WT="${WT:-path:$PWD}"
# 解析选择器 -> 绝对路径：注册表与 resolver 都按路径认工作树（name 只是 orca 的选择器写法）
case "$WT" in
  path:*) WT_PATH="${WT#path:}" ;;
  */*) WT_PATH="${WT#*:}" ;;             # path:/id:/name: 等非 path 选择器：注册表只存路径，记空
  *)      WT_PATH="" ;;
esac

# ---- 一角色一 harness（运行时建议 #1）-----------------------------------------
# 换 harness ＝ 换进程：上下文只能靠自述延续，且 agentIdentity 会滞后。正确做法是
# 新起 pane 派新角色，而不是在同一角色名下换 CLI。这里只在「同角色已有 live 终端且
# harness 不同」时警告；不阻断（--force 可显式越过，用于确实要换档的场合）。
_GUARD_ROOT="$(bash "$(dirname "${BASH_SOURCE[0]}")/apt-root.sh" --fallback pwd)"
[ -n "$_GUARD_ROOT" ] || _GUARD_ROOT="$PWD"
_LED="$_GUARD_ROOT/.apt/orca-terminals.tsv"
if [ "$FORCE" != 1 ] && [ -r "$_LED" ]; then
  _prev_h="$(awk -F'\t' -v r="$ROLE" '$2==r {h=$3} END{print h}' "$_LED" 2>/dev/null)"
  if [ -n "$_prev_h" ] && [ "$_prev_h" != "$HARNESS" ]; then
    _live="$(orca terminal list --json 2>/dev/null | python3 -c 'import json,sys
try: d=json.load(sys.stdin)
except Exception: sys.exit(0)
hs={t.get("handle") for t in (d.get("result",d).get("terminals") or [])}
print("yes" if sys.argv[1] in hs else "no")' "$(awk -F'\t' -v r="$ROLE" '$2==r {h=$1} END{print h}' "$_LED")" 2>/dev/null || echo no)"
    if [ "$_live" = "yes" ]; then
      echo "orca-launch: 警告——角色 '$ROLE' 已有 live 终端（harness=$_prev_h），本次要起 $HARNESS" >&2
      echo "  一角色一 harness：换档建议新起 pane 派新角色，不在原角色名下换 CLI" >&2
      echo "  确实要换：加 --force" >&2
    fi
  fi
fi

if [ "$DRY" = 1 ]; then
  echo "+ orca terminal create --worktree $WT --title apt:$ROLE:$HARNESS --command '$CMD' --json"
  exit 0
fi

out="$(orca terminal create --worktree "$WT" --title "apt:${ROLE}:${HARNESS}" --command "$CMD" --json 2>&1)" || {
  echo "orca-launch: 创建终端失败：$out" >&2; exit 4; }
handle="$(printf '%s' "$out" | python3 -c 'import json,sys; d=json.load(sys.stdin); r=d.get("result",{}); t=r.get("terminal") or r; print(t.get("handle",""))' 2>/dev/null || true)"
if [ -z "$handle" ]; then
  echo "orca-launch: 已创建但没解析到 handle，原始回执：$out" >&2
  exit 5
fi

# 解析 pane_key（tabId:leafId）。create 回执未必带，回落到 terminal list 按 handle 反查。
pane_key="$(printf '%s' "$out" | python3 -c 'import json,sys
try: d=json.load(sys.stdin)
except Exception: sys.exit(0)
r=d.get("result",{}); t=r.get("terminal") or r
tab=t.get("tabId"); leaf=t.get("leafId")
print(tab+":"+leaf if tab and leaf else "")' 2>/dev/null || true)"
if [ -z "$pane_key" ]; then
  pane_key="$(orca terminal list --json 2>/dev/null | python3 -c 'import json,sys
h=sys.argv[1]
try: d=json.load(sys.stdin)
except Exception: sys.exit(0)
for t in (d.get("result",d).get("terminals") or []):
    if t.get("handle")==h and t.get("tabId") and t.get("leafId"):
        print(t["tabId"]+":"+t["leafId"]); break' "$handle" 2>/dev/null || true)"
fi
[ -n "$pane_key" ] || pane_key="-"

# 台账落在项目根，便于跨会话回收；不是 git 产物，建议加入项目 .gitignore
ROOT="$(bash "$(dirname "${BASH_SOURCE[0]}")/apt-root.sh" --fallback pwd)"
[ -n "$ROOT" ] || ROOT="$PWD"
mkdir -p "$ROOT/.apt"
# 台账/注册表并发写加锁（2026-12-04 审计 P1-10）：多次 launch 并行时裸 >> 会丢行。
_ledger="$ROOT/.apt/orca-terminals.tsv"
exec {_lock}> "$_ledger.lock"; flock "$_lock"
printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$handle" "$ROLE" "$HARNESS" "$WT" "$(date +%s)" "$pane_key" >> "$_ledger"
flock -u "$_lock"; exec {_lock}>&-

# 寻址注册表：pane_key 能拆就拆列；拆不出 tabId/leafId 时整行不写（半截登记会被 resolver 判 REGISTRY-MISS）
_tab="${pane_key%%:*}"; _leaf="${pane_key#*:}"
if [ "$pane_key" != "-" ] && [ -n "$_tab" ] && [ -n "$_leaf" ]; then
  # 同一角色只留最近一行：旧行（pane 已关）留在文件里会让复合键回查命中 0 个
  _reg="$ROOT/.apt/panes.tsv"
  exec {_reglock}> "$_reg.lock"; flock "$_reglock"
  if [ -f "$_reg" ]; then
    _tmp="$(mktemp)"; awk -F'\t' -v r="$ROLE" '$1!=r' "$_reg" > "$_tmp" || true; mv "$_tmp" "$_reg"
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$ROLE" "$WT_PATH" "$handle" "$HARNESS" "apt:${ROLE}:${HARNESS}" "$_tab" "$_leaf" "$(date +%s)" >> "$_reg"
  flock -u "$_reglock"; exec {_reglock}>&-
fi

echo "$handle"
echo "pane_key=$pane_key"
echo "已登记 $ROOT/.apt/orca-terminals.tsv（回收）与 .apt/panes.tsv（寻址兜底）—— 完成后由你回收：bash $DIR/orca-reap.sh --role $ROLE" >&2
