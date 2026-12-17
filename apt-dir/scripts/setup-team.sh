#!/usr/bin/env bash
# apt-dir 用：部署常驻 pane apt-dir / apt-dm / apt-am / apt-tm（2026-12-07 用户裁定：TM 常驻、4 pane；TE 仍是子代理，无 pane）；一个常驻角色一个 pane，按 pane label 识别，tab 只作展示；并代启动 harness（幂等）
# 用法：bash setup-team.sh [--dry-run] [--no-start] [--force-start] [--reload] [--harness <name>]
#   --no-start     只建 pane，不启动
#   --force-start  即使 agent 已在跑也重发启动命令（默认跳过：对运行中的 agent 发启动命令会被当成用户提问）
#   --reload       对已在跑的 pane 补发技能命令（重载技能，不重发启动命令；codex 在新会话重开）
#   --harness      harness 名：codebuddy（默认）| pi-coding-agent | opencode2 | codex | claudecode | hermes（亦可 $APT_HARNESS；$APT_HARNESS_CMD 整体覆盖）
#   需要环境变量 HERDR_ENV=1、HERDR_PANE_ID、HERDR_TAB_ID、HERDR_WORKSPACE_ID
# 退出码：0 全部就绪（或 --dry-run 已输出计划）；2 用法/环境缺失（未知参数、缺 HERDR_* 、
#          harness 名或启动命令无法解析）；4 平台动作失败（tab/pane 创建或解析不到目标 pane）。
#          2 是「调用方写错」，4 是「平台没做到」—— 两者都不自动重试。
set -eu
DRY=0; START=1; FORCE=0; RELOAD=0; HARNESS_ARG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --no-start) START=0 ;;
    --force-start) FORCE=1 ;;
    --reload) RELOAD=1 ;;
    --harness) HARNESS_ARG="${2:-}"; shift ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
  shift
done
missing=""
[ -n "${HERDR_ENV:-}" ] || missing="$missing HERDR_ENV"
[ -n "${HERDR_PANE_ID:-}" ] || missing="$missing HERDR_PANE_ID"
[ -n "${HERDR_TAB_ID:-}" ] || missing="$missing HERDR_TAB_ID"
[ -n "${HERDR_WORKSPACE_ID:-}" ] || missing="$missing HERDR_WORKSPACE_ID"
[ -z "$missing" ] || { echo "缺少环境变量:$missing（在 apt-dir pane 内执行本脚本）" >&2; exit 2; }

. "$(cd -P "$(dirname "$0")" && pwd -P)/lib-apt.sh"

HARNESS="$(apt_harness_name "$HARNESS_ARG")" || exit 2
HARNESS_CMD="$(apt_harness_cmd "$HARNESS")" || exit 2
FIRST_PROMPT=0
if apt_start_has_first_prompt "$HARNESS"; then FIRST_PROMPT=1; fi

h() { if [ "$DRY" = 1 ]; then echo "+ $*" >&2; else "$@"; fi; }
pane_by_label() { apt_pane_by_label "$1"; }
# agent_status: unknown = 该 pane 没有 agent 在跑；idle/working/blocked = 已在跑
pane_status() { apt_pane_status "$1"; }
tab_id_by_label() {
  apt_herdr tab list --workspace "$HERDR_WORKSPACE_ID" 2>/dev/null \
    | jq -r --arg l "$1" '.result.tabs[]? | select(.label==$l) | .tab_id' 2>/dev/null | head -1 || true
}
first_pane_in_tab() {
  apt_herdr pane list --workspace "$HERDR_WORKSPACE_ID" 2>/dev/null \
    | jq -r --arg t "$1" '.result.panes[]? | select(.tab_id==$t) | .pane_id' 2>/dev/null | head -1 || true
}
# 就绪判据：轮询 agent_status 不再是 unknown。
# 不要用 wait-output 匹配屏幕文字 —— 对已在跑的 pane 它会立刻命中历史输出，等于没有判据。
wait_ready() { apt_wait_ready "$1" 60 || true; }
ensure_started() {
  local pane="$1" skill_name="$2" role="$3" st prompt
  prompt="$(apt_skill_prompt "$HARNESS" "$skill_name" '' "$role")"
  [ "$START" = 1 ] || { echo "skip start: $pane"; return 0; }
  if [ "$DRY" = 1 ]; then
    if [ "$FIRST_PROMPT" = 1 ]; then
      echo "+ [dry] start $pane: $HARNESS_CMD '<角色技能 prompt>' (harness=$HARNESS, first prompt)" >&2
    else
      echo "+ [dry] start $pane: $HARNESS_CMD (harness=$HARNESS)  then  $(apt_skill_cmd "$HARNESS" "$skill_name")" >&2
    fi
    return 0
  fi
  st="$(pane_status "$pane")"
  if [ "$st" != "unknown" ] && [ "$FORCE" != 1 ]; then
    echo "already running (agent_status=$st): $pane -- 不重发启动命令"
    if [ "$RELOAD" = 1 ]; then
      if [ "$FIRST_PROMPT" = 1 ]; then
        echo "WARN codex 的首轮 prompt 只在启动时生效；技能重载须重开 pane: $pane" >&2
      else
        h apt_herdr pane send-text "$pane" "$(apt_skill_cmd "$HARNESS" "$skill_name")"
        h apt_herdr pane send-keys "$pane" enter
        echo "reloaded skill on $pane"
      fi
    fi
    return 0
  fi
  if [ "$FIRST_PROMPT" = 1 ]; then
    # Codex 首次会话可能先出 trust/启动界面；技能必须与启动命令同一次提交，
    # 否则第二次粘贴会落进确认界面而不是成为会话 prompt。
    h env HERDR_ENV=1 APT_PANE_ROLE="$role" herdr pane send-text "$pane" \
      "APT_PANE_ROLE=$role $HARNESS_CMD '$prompt'"
    h apt_herdr pane send-keys "$pane" enter
    wait_ready "$pane" || true
  else
    h apt_herdr pane send-text "$pane" "$HARNESS_CMD"
    h apt_herdr pane send-keys "$pane" enter
    wait_ready "$pane" || true
    h apt_herdr pane send-text "$pane" "$(apt_skill_cmd "$HARNESS" "$skill_name")"
    h apt_herdr pane send-keys "$pane" enter
  fi
  # 档位复验（第六十三次）：就绪只证明「有 agent 在跑」，不证明它跑在自动档。
  # 非自动档的 pane 每次工具调用都要人点批准 —— 表现为「脚本超时/命令失败」，根因却在权限层。
  verify_auto_mode "$pane"
}

# 启动后回读 argv 复验自动档；rc=1 告警并把该 pane 标出来，不静默放过。
# argv 拿不到（rc=2，如 herdr process-info 不可用）只记 INFO —— 不把工具限制当违规。
verify_auto_mode() {
  local pane="$1" rc=0
  apt_pane_auto_mode "$pane" || rc=$?
  case "$rc" in
    0) echo "auto-mode OK: $pane" ;;
    2) echo "INFO 无法判定权限档位（拿不到 argv）: $pane" >&2 ;;
    *) echo "WARN $pane 不在自动批准档位 —— 每次工具调用都可能撞审批；请用 --harness/--force-start 重开该 pane（argv: $(apt_pane_argv "$pane")）" >&2 ;;
  esac
  return 0
}

# 1) 自己正名：当前 pane 为 apt-dir（常驻 pane 按 label 识别，不以 tab 为判据；tab 只作展示）
h apt_herdr tab rename "$HERDR_TAB_ID" apt-dir
h apt_herdr pane rename "$HERDR_PANE_ID" apt-dir

# 2) 常驻 pane 建 tab + 正名（dm / am / tm 共用；2026-12-07 抽出函数以容纳第四个 pane）
#    成功时 stdout 只打印 pane id，其余提示一律走 stderr。
ensure_pane_tab() {
  local role="$1" pane tab curtab
  pane="$(pane_by_label "$role" || true)"
  tab="$(tab_id_by_label "$role" || true)"
  if [ -z "$pane" ]; then
    if [ -z "$tab" ]; then
      if [ "$DRY" = 1 ]; then
        echo "+ herdr tab create --workspace $HERDR_WORKSPACE_ID --cwd $PWD --label $role" >&2
        echo "+ herdr pane rename <$role-pane> $role" >&2
        pane="<$role-pane>"
      else
        pane="$(apt_herdr tab create --workspace "$HERDR_WORKSPACE_ID" --cwd "$PWD" --label "$role" | jq -r '.result.root_pane.pane_id // empty')"
        [ -n "$pane" ] || { echo "ERROR: tab create 失败（$role）" >&2; exit 4; }
        apt_herdr pane rename "$pane" "$role"
      fi
    else
      if [ "$DRY" = 1 ]; then
        pane="<$role-pane>"
      else
        pane="$(first_pane_in_tab "$tab")"
        [ -n "$pane" ] || { echo "ERROR: $role tab 内没有 pane" >&2; exit 4; }
        apt_herdr pane rename "$pane" "$role"
      fi
    fi
  else
    curtab="$(apt_herdr pane get "$pane" 2>/dev/null | jq -r '.result.pane.tab_id // empty')"
    if [ -n "$curtab" ] && [ "$curtab" != "$tab" ]; then
      if [ -z "$tab" ]; then
        h apt_herdr pane move "$pane" --new-tab --tab-label "$role" --no-focus
      else
        echo "WARN: $role 已在 $curtab，但 $role tab 已存在（$tab）；请手工把 $role 移入或先关空 tab" >&2
      fi
    fi
  fi
  printf '%s' "$pane"
}

dm_pane="$(ensure_pane_tab apt-dm)"
[ -n "$dm_pane" ] || { echo "ERROR: apt-dm pane 解析失败" >&2; exit 4; }
ensure_started "$dm_pane" apt-dm apt-dm

# 3) apt-am pane（Lean 默认启用；Standard 档不需要：调研走 add-on，故 --harness 装 standard 时可不建）
am_pane="$(ensure_pane_tab apt-am)"
[ -n "$am_pane" ] || { echo "ERROR: apt-am pane 解析失败" >&2; exit 4; }
ensure_started "$am_pane" apt-am apt-am

# 4) apt-tm pane：2026-12-07 用户裁定「DIR 派 TM、TM 自主派 TE」，TM 必须是 pane
#    否则 TE 会变成「子代理的子代理」。Lean/Full 常驻；Standard 仅 device add-on 时启用。
tp_pane="$(ensure_pane_tab apt-tm)"
[ -n "$tp_pane" ] || { echo "ERROR: apt-tm pane 解析失败" >&2; exit 4; }
ensure_started "$tp_pane" apt-tm apt-tm

echo "team ready: apt-dir / apt-dm / apt-am / apt-tm（一个常驻角色一个 pane，按 pane label 识别）"
