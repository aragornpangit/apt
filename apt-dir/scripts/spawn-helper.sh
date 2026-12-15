#!/usr/bin/env bash
# 本体角色用：开 helper pane（{角色}-helper）并代启动 harness、装载同角色技能与任务
# helper 机制（用户裁定）：建议判据（2026-11-04 第七十五次，可观测）＝
#   本体 pane agent_status == working（本体在忙）且该角色有 ≥1 条待办超过 10 分钟未处理；
#   是否派生由本体判断，判据只作参考。
#   旧口径「忙不过来 / 回报积压 / 仍有待办 三条同时成立」因无可观测判据而废弃（从不触发）。
#   ⇒ herdr：在派生者自身 pane 所在的 tab 内、从派生者 pane 向下 split 出新 pane 并 rename 为 {角色}-helper（不另建 helper tab）
#   ⇒ orca ：`orca terminal create` 起一个标题为 {派生者 pane 名}-helper 的终端（2026-12-07 F6 用户裁定），
#             handle 与 pane 注册表分别登记，供 close-helper.sh / helper-report.sh 按 paneTitle 现查；
#             规范身份仍是 {角色}-helper（方向码、回报 FROM、注册表 role 列不变，apt_role_base 才认）
#   ⇒ 代启动 harness 并输同角色技能命令（apt-dir→apt-dir、apt-dm→apt-dm、apt-am→apt-am；前缀按 harness 走 `apt_skill_cmd`）
#   harness：继承本体（显式 --harness > Orca agentIdentity > harness-detect > 注册表 > 回落 codebuddy）；
#             unknown 不判失败、打 stderr 警告；$APT_HARNESS_CMD 可整体覆盖
# 平台：herdr（在派生者 pane 内执行，需 HERDR_PANE_ID）或 orca（需 orca CLI 可用）；由 runtime-detect.sh 的同一判据选择
# 生命周期由创建者（本体角色）维护：建立、改名（label 漂移自愈）、任务完成回收（close-helper.sh 关 pane；派生者 pane 与所在 tab 保留）
# 独占动作不移交：硬件设备写操作归 apt-dm/apt-dir 本体、merge/push 归 apt-dm 本体
# 分身语义（用户裁定）：技能同主体（apt-dir→/apt-dir、apt-dm→/apt-dm、apt-am→/apt-am）；任务随 spawn 一次性下发，此后不接受任何输入框内容；
# 工作成果单向汇报主体（inbox/<主体>/，方向 {seq}-{角色}-helper2{角色}-）；helper 没有自己的 inbox、不收件
# 用法：bash spawn-helper.sh <apt-dir|apt-dm|apt-am> [任务文本] [--dry-run] [--no-start] [--harness <name>]
#   任务文本：可选，随启动一次性下发给分身（此后不再发任何输入框内容）
#   --harness：显式指定并覆盖继承结果；不传时按「Orca agentIdentity ⇒ harness-detect ⇒ 注册表 ⇒ codebuddy」继承本体
#   幂等：paneTitle {派生者 pane 名}-helper 已存在 ⇒ echo 已存在 exit 0
#   需要 HERDR_ENV=1、HERDR_PANE_ID（在派生者 pane 内执行）
# 退出码：0 已开或幂等命中（helper 已存在）；2 用法/角色非法/平台判不出或裸跑；
#          3 平台 CLI 缺失；4 split / terminal create 失败；5 已创建但解析不到 handle。
set -eu
ROLE="${1:?usage: spawn-helper.sh <apt-dir|apt-dm|apt-am> [任务文本] [--dry-run] [--no-start]}"
shift || true
DRY=0; START=1; TASK=""; HARNESS_ARG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --no-start) START=0 ;;
    --harness) HARNESS_ARG="${2:-}"; shift ;;
    -*) echo "unknown arg: $1" >&2; exit 2 ;;
    *) if [ -z "$TASK" ]; then TASK="$1"; else echo "unknown arg: $1" >&2; exit 2; fi ;;
  esac
  shift
done
. "$(cd -P "$(dirname "$0")" && pwd -P)/lib-apt.sh"
apt_inbox_role_ok "$ROLE" || { echo "bad role: $ROLE (want $APT_INBOX_ROLES)" >&2; exit 2; }
LABEL="${ROLE}-helper"
SKILL_NAME="$ROLE"

# ---- 运行平台：与 runtime-detect.sh 同一判据；判不出（unknown）不猜 --------------
# herdr 在派生者 pane 内执行，需要 HERDR_PANE_ID；orca 需要 CLI 可用。两者都没有即裸跑，无 helper。
PLATFORM="$(bash "$APT_SCRIPTS_DIR_REAL/runtime-detect.sh" 2>/dev/null || true)"
if [ -z "$PLATFORM" ] || [ "$PLATFORM" = "unknown" ]; then
  echo "spawn-helper: 运行平台判不出或冲突（runtime-detect 返回 '${PLATFORM:-空}'），不猜平台" >&2; exit 2
fi
[ "$PLATFORM" = "none" ] && { echo "spawn-helper: 无 harness 运行平台（裸跑），helper 只在 herdr / orca 下启用" >&2; exit 2; }


ORCA="${ORCA_CLI_COMMAND:-orca}"

# ---- F6：派生者事实（pane 名 + harness）从 Orca 会话读取 ----------------------
# 用户裁定 2026-12-07：helper 的 pane 名 = 派生者 pane 名 + "-helper"；
# harness = 派生者 harness。两项都按 $ORCA_TERMINAL_HANDLE 在 terminal list --json
# 里匹配 handle，取 paneTitle / agentIdentity —— 比父进程链更直接、不会因本体 harness
# 与 CLI 进程名不同而判错。拿不到 handle / 不在 orca 下 ⇒ 回落旧行为（角色名 / detect）。
orca_fact() { # $1=paneTitle|agentIdentity ；打印该字段值（空则什么都不打印）
  [ -n "${ORCA_TERMINAL_HANDLE:-}" ] || return 0
  command -v "$ORCA" >/dev/null 2>&1 || return 0
  "$ORCA" terminal list --json 2>/dev/null | python3 -c 'import json,sys
h=sys.argv[1]; k=sys.argv[2]
try: d=json.load(sys.stdin)
except Exception: sys.exit(0)
for t in (d.get("result",d).get("terminals") or []):
    if t.get("handle")==h:
        v=t.get(k) or ""
        if v: print(v)
        break' "$ORCA_TERMINAL_HANDLE" "$1" 2>/dev/null || true
}
SPAWNER_PANE="$(orca_fact paneTitle)"
[ -n "$SPAWNER_PANE" ] || SPAWNER_PANE="$ROLE"
# 显示名（paneTitle / 注册表 title 列）；规范身份 $LABEL 仍用于方向码、回报 FROM、注册表 role 列
PANE_LABEL="${SPAWNER_PANE}-helper"
AGENT_IDENTITY="$(orca_fact agentIdentity)"

# ---- harness：显式 > Orca agentIdentity > 进程事实 > 注册表 > 默认 -------------
# 为什么不能只靠 apt_harness_name 的回落（2026-12-07 修 D4）：它的回落链是
# 「显式参数 ⇒ $APT_HARNESS ⇒ codebuddy」，而全仓没有任何地方设置 APT_HARNESS
# ⇒ 本体跑 claudecode/codex/pi 时 helper 仍被起成 codebuddy，技能加载方式与权限档全错。
# 顺序理由：显式=人类意志；agentIdentity=Orca 会话事实（最贴近本体会话）；
# harness-detect=进程事实；.apt/panes.tsv 只在 orca-launch.sh --role 这条路径才写，
# 排在进程事实之后；都没有才回落 codebuddy 并响亮告警（unknown 不判失败，兼容旧行为）。
HARNESS_RAW=""
if [ -n "$HARNESS_ARG" ]; then
  HARNESS_RAW="$HARNESS_ARG"; HARNESS_SRC=explicit
elif [ -n "$AGENT_IDENTITY" ]; then
  CANON="$(apt_canonical_harness "$AGENT_IDENTITY" 2>/dev/null || true)"
  if [ -n "$CANON" ]; then
    HARNESS_RAW="$CANON"; HARNESS_SRC=agentIdentity
  else
    echo "spawn-helper: Orca agentIdentity=$AGENT_IDENTITY 无法归一，按下一档继承" >&2
  fi
fi
if [ -z "$HARNESS_RAW" ]; then
  HARNESS_RAW="$(bash "$APT_SCRIPTS_DIR_REAL/harness-detect.sh" 2>/dev/null || true)"
  case "$HARNESS_RAW" in ""|unknown) HARNESS_RAW="" ;; esac
  if [ -n "$HARNESS_RAW" ]; then
    HARNESS_SRC=detected
  else
    # 注册表 8 列制表符分隔：role/worktree_path/handle/harness/title/tabId/leafId/created_ts
    HARNESS_RAW="$(awk -F'\t' -v r="$ROLE" '$1==r{print $4; exit}' "$(apt_root)/.apt/panes.tsv" 2>/dev/null || true)"
    if [ -n "$HARNESS_RAW" ]; then
      HARNESS_SRC=registry
    else
      HARNESS_RAW=codebuddy; HARNESS_SRC=default
      echo "spawn-helper: 未能继承本体 harness（agentIdentity/detect 均空、注册表也无该角色），已回落 codebuddy —— 若本体不是 codebuddy，请显式传 --harness" >&2
    fi
  fi
fi
HARNESS="$(apt_harness_name "$HARNESS_RAW")" || exit 2
echo "spawn-helper: harness=$HARNESS（来源=$HARNESS_SRC）" >&2
HARNESS_CMD="$(apt_harness_cmd "$HARNESS")" || exit 2
FIRST_PROMPT=0
if apt_start_has_first_prompt "$HARNESS"; then FIRST_PROMPT=1; fi
TASK_PROMPT=""
if [ -n "$TASK" ]; then
  TASK_PROMPT="任务（随本轮一次性下发）：$TASK。完成后用 helper-report.sh 单向回报主体；此后不再接收输入。"
fi
PROMPT="$(apt_skill_prompt "$HARNESS" "$SKILL_NAME" "$TASK_PROMPT" "$ROLE")"

h() { if [ "$DRY" = 1 ]; then echo "+ $*" >&2; else "$@"; fi; }
pane_by_label() { apt_pane_by_label "$1"; }
# 就绪判据：轮询 agent_status 不再是 unknown（与 setup-team.sh 同判据）。
# 只有 herdr 能查 agent_status；orca 侧由投递回执（--wait-submit）代替，故这里只等 herdr。
wait_ready() { [ "$PLATFORM" = herdr ] || return 0; apt_wait_ready "$1" 60 || true; }
# 档位复验（第六十三次，与 setup-team.sh 同一判据）：非自动档的 pane 每次工具调用都要人批准。
# 判据读 pane 的 argv，只有 herdr 有该查询；orca 侧 start_cmd 自带 yolo 档，不再复验。
verify_auto_mode() {
  local pane="$1" rc=0
  [ "$PLATFORM" = herdr ] || return 0
  apt_pane_auto_mode "$pane" || rc=$?
  case "$rc" in
    0) echo "auto-mode OK: $pane" ;;
    2) echo "INFO 无法判定权限档位（拿不到 argv）: $pane" >&2 ;;
    *) echo "WARN $pane 不在自动批准档位 —— 每次工具调用都可能撞审批；请用 --harness 重开该 helper（argv: $(apt_pane_argv "$pane")）" >&2 ;;
  esac
  return 0
}
start_pane() {
  local pane="$1"
  [ "$START" = 1 ] || { echo "skip start: $pane"; return 0; }
  if [ "$DRY" = 1 ]; then
    if [ "$FIRST_PROMPT" = 1 ]; then
      echo "+ [dry] start $pane: $HARNESS_CMD '<role+task prompt>' (harness=$HARNESS, first prompt)" >&2
    else
      echo "+ [dry] start $pane: $HARNESS_CMD (harness=$HARNESS)  then  $(apt_skill_cmd "$HARNESS" "$SKILL_NAME")" >&2
    fi
    [ -z "$TASK" ] || echo "+ [dry] task → $pane（一次性下发，此后不接受输入框内容）: $(printf '%s\n' "$TASK" | head -1)" >&2
    return 0
  fi
  local st; st="$(apt_pane_status "$pane")"
  if [ "$st" != "unknown" ]; then
    echo "already running (agent_status=$st): $pane -- 不重发启动命令"
    return 0
  fi
  if [ "$FIRST_PROMPT" = 1 ]; then
    # Codex 的技能与任务必须合成首轮 prompt，避免角色先自行开工或进入交互界面。
    h env HERDR_ENV=1 APT_PANE_ROLE="$LABEL" herdr pane send-text "$pane" \
      "APT_PANE_ROLE=$LABEL $HARNESS_CMD '$PROMPT'"
    h apt_herdr pane send-keys "$pane" enter
    wait_ready "$pane" || true
  else
    h env HERDR_ENV=1 APT_PANE_ROLE="$LABEL" herdr pane send-text "$pane" "$HARNESS_CMD"
    h apt_herdr pane send-keys "$pane" enter
    wait_ready "$pane" || true
    h apt_herdr pane send-text "$pane" "$(apt_skill_cmd "$HARNESS" "$SKILL_NAME")"
    h apt_herdr pane send-keys "$pane" enter
    if [ -n "$TASK" ]; then
      # 任务一次性下发：此后不再向该 pane 发任何输入框内容
      h apt_herdr pane send-text "$pane" "$TASK"
      h apt_herdr pane send-keys "$pane" enter
    fi
  fi
  verify_auto_mode "$pane"
}

# 1) 幂等：helper 已存在 ⇒ 不重建（herdr 按 label，orca 按 paneTitle，均在指定工作树内现查）
ROOT="$(apt_root)"; [ -n "$ROOT" ] || ROOT="$PWD"
WT_SEL="path:$PWD"
if [ "$PLATFORM" = herdr ]; then
  existing="$(pane_by_label "$LABEL")"
else
  existing="$(EXISTING="$(apt_orca_resolve "$PANE_LABEL" "$WT_SEL" 2>/dev/null || true)" \
    python3 -c 'import os;print("".join(l[7:] for l in os.environ.get("EXISTING","").splitlines() if l.startswith("HANDLE=")))')"
fi
if [ -n "$existing" ]; then
  echo "已存在 $LABEL ($existing)"
  exit 0
fi

if [ "$PLATFORM" = herdr ]; then
  # 2) 在派生者所在 tab 内、从派生者 pane 向下 split 出本次 helper 的 pane
  #    不另建 helper tab：helper 与派生者同 tab，关闭 helper 不影响 tab 与派生者。
  [ -n "${HERDR_PANE_ID:-}" ] || { echo "缺少 HERDR_PANE_ID（herdr 下须在派生者 pane 内执行）" >&2; exit 2; }
  if [ "$DRY" = 1 ]; then
    h herdr pane split "$HERDR_PANE_ID" --direction down --ratio 0.5 --cwd "$PWD" --no-focus
    h herdr pane rename "<new-pane>" "$LABEL"
    pane="<new-pane>"
  else
    pane="$(apt_herdr pane split "$HERDR_PANE_ID" --direction down --ratio 0.5 --cwd "$PWD" --no-focus | jq -r '.result.pane.pane_id // empty')"
    [ -n "$pane" ] || { echo "ERROR: pane split 失败（$LABEL）" >&2; exit 4; }
    apt_herdr pane rename "$pane" "$LABEL"
  fi
  # 3) 代启动 harness 并装载同角色技能
  start_pane "$pane"
  echo "spawned $LABEL ($pane) in tab of $HERDR_PANE_ID"
  exit 0
fi

# ---------------- orca 分支 ----------------
# 与 herdr 同一语义：create 终端 → 回执解析 handle → 台账登记 → 三步投递。
# 两处与 herdr 不同（都是 Orca 的机制事实）：
#   ① 不能指定「派生者 tab 内 split」，只能按 --worktree 建独立终端；不因此改判常驻 pane 规则。
#   ② 改标题要 `terminal rename`；headless 下 `set-pane-title` 不可靠，故 helper 身份以
#      寻址注册表 .apt/panes.tsv 为准（orca-resolve.sh 的第 ② 条路径）。
command -v "$ORCA" >/dev/null 2>&1 || { echo "spawn-helper: 找不到 $ORCA" >&2; exit 3; }
orca_send() {  # <handle> <text>：Orca 投递三步，须显式 --enter
  h "$ORCA" terminal send --terminal "$1" --text "$2" --enter --wait-submit 15
}
if [ "$DRY" = 1 ]; then
  echo "+ $ORCA terminal create --worktree $WT_SEL --title $PANE_LABEL --command '$HARNESS_CMD' --json"
  if [ "$FIRST_PROMPT" = 1 ]; then
    echo "+ [dry] send first prompt（技能+任务合一）→ <new-handle>: APT_PANE_ROLE=$LABEL"
  else
    # F6-3：--command 已启动 harness，不再重复发 HARNESS_CMD（只发技能提示词 + 任务）
    echo "+ [dry] send $(apt_skill_cmd "$HARNESS" "$SKILL_NAME") → <new-handle>（harness 已由 create --command 启动）"
    [ -z "$TASK" ] || echo "+ [dry] task → <new-handle>（一次性下发，此后不接受输入框内容）: $(printf '%s\n' "$TASK" | head -1)"
  fi
  echo "+ [dry] 规范身份 identity=$LABEL（方向码 ${LABEL}2${ROLE}，注册表 role 列；显示名 $PANE_LABEL 只作 paneTitle）" >&2
  echo "+ 登记 $ROOT/.apt/orca-terminals.tsv（回收）与 .apt/panes.tsv（寻址兜底）"
  exit 0
fi
out="$("$ORCA" terminal create --worktree "$WT_SEL" --title "$PANE_LABEL" --command "$HARNESS_CMD" --json 2>&1)" || {
  echo "spawn-helper: orca terminal create 失败：$out" >&2; exit 4; }
handle="$(printf '%s' "$out" | python3 -c 'import json,sys
try: d=json.load(sys.stdin)
except Exception: sys.exit(0)
r=d.get("result",{}); t=r.get("terminal") or r
print(t.get("handle",""))' 2>/dev/null || true)"
[ -n "$handle" ] || { echo "spawn-helper: 已创建但没解析到 handle，原始回执：$out" >&2; exit 5; }

if [ "$START" = 0 ]; then
  echo "skip start: $handle"
else
  if [ "$FIRST_PROMPT" = 1 ]; then
    # 技能与任务合成首轮 prompt，避免角色先自行开工
    orca_send "$handle" "APT_PANE_ROLE=$LABEL $PROMPT"
  else
    # F6-3：terminal create --command "$HARNESS_CMD" 已启动 harness；
    # 旧实现在此再 orca_send 同一 HARNESS_CMD ⇒ 5/6 harness 重复启动。只发技能提示词。
    orca_send "$handle" "$(apt_skill_cmd "$HARNESS" "$SKILL_NAME")"
    # 任务一次性下发：此后不再向该终端发任何输入框内容
    [ -z "$TASK" ] || orca_send "$handle" "$TASK"
  fi
fi

# 台账 ① 回收（orca-reap.sh 只读它关终端）；台账 ② 寻址（pane_key 能拆才写，半截登记会被判 REGISTRY-MISS）
pane_key="$(printf '%s' "$out" | python3 -c 'import json,sys
try: d=json.load(sys.stdin)
except Exception: sys.exit(0)
r=d.get("result",{}); t=r.get("terminal") or r
tab=t.get("tabId"); leaf=t.get("leafId")
print(tab+":"+leaf if tab and leaf else "")' 2>/dev/null || true)"
if [ -z "$pane_key" ]; then
  pane_key="$("$ORCA" terminal list --json 2>/dev/null | python3 -c 'import json,sys
h=sys.argv[1]
try: d=json.load(sys.stdin)
except Exception: sys.exit(0)
for t in (d.get("result",d).get("terminals") or []):
    if t.get("handle")==h and t.get("tabId") and t.get("leafId"):
        print(t["tabId"]+":"+t["leafId"]); break' "$handle" 2>/dev/null || true)"
fi
[ -n "$pane_key" ] || pane_key="-"
mkdir -p "$ROOT/.apt"
printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$handle" "$ROLE" "$HARNESS" "$WT_SEL" "$(date +%s)" "$pane_key" >> "$ROOT/.apt/orca-terminals.tsv"
_tab="${pane_key%%:*}"; _leaf="${pane_key#*:}"
if [ "$pane_key" != "-" ] && [ -n "$_tab" ] && [ -n "$_leaf" ]; then
  _reg="$ROOT/.apt/panes.tsv"
  if [ -f "$_reg" ]; then
    _tmp="$(mktemp)"; awk -F'\t' -v r="$LABEL" '$1!=r' "$_reg" > "$_tmp" || true; mv "$_tmp" "$_reg"
  fi
  # role 列用规范身份 $LABEL（apt-dm-helper，apt_role_base 能认）；title 列用显示名 $PANE_LABEL
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$LABEL" "$PWD" "$handle" "$HARNESS" "$PANE_LABEL" "$_tab" "$_leaf" "$(date +%s)" >> "$_reg"
fi
echo "spawned $PANE_LABEL (role=$LABEL, handle=$handle) in worktree $PWD（orca）"
echo "完成后回收：bash $APT_SCRIPTS_DIR_REAL/close-helper.sh $ROLE" >&2
