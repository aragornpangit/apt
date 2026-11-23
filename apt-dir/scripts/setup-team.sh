#!/usr/bin/env bash
# apt-dir 用：部署常驻 pane apt-dir / apt-am / apt-dm / apt-tm（一个常驻角色一个 pane，按 pane label 识别；tab 只作展示），并代启动 harness（幂等）
# 用法：bash setup-team.sh [--dry-run] [--no-start] [--force-start] [--reload] [--harness <name>]
#   --no-start     只建 pane，不启动
#   --force-start  即使 agent 已在跑也重发启动命令（默认跳过：对运行中的 agent 发启动命令会被当成用户提问）
#   --reload       对已在跑的 pane 补发技能命令（重载技能，不重发启动命令；codex 在新会话重开）
#   --harness      harness 名：codebuddy（默认）| pi-coding-agent | opencode2 | codex | claudecode | hermes（亦可 $APT_HARNESS；$APT_HARNESS_CMD 整体覆盖）
#   需要环境变量 HERDR_ENV=1、HERDR_PANE_ID、HERDR_TAB_ID、HERDR_WORKSPACE_ID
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

# 2) apt-dm tab：apt-dm 独占
dm_pane="$(pane_by_label apt-dm || true)"
aptab="$(tab_id_by_label apt-dm || true)"
if [ -z "$dm_pane" ]; then
  if [ -z "$aptab" ]; then
    if [ "$DRY" = 1 ]; then
      echo "+ herdr tab create --workspace $HERDR_WORKSPACE_ID --cwd $PWD --label apt-dm" >&2
      echo "+ herdr pane rename <apt-dm-pane> apt-dm" >&2
      dm_pane="<apt-dm-pane>"
    else
      dm_pane="$(apt_herdr tab create --workspace "$HERDR_WORKSPACE_ID" --cwd "$PWD" --label apt-dm | jq -r '.result.root_pane.pane_id // empty')"
      [ -n "$dm_pane" ] || { echo "ERROR: tab create 失败（apt-dm）" >&2; exit 4; }
      apt_herdr pane rename "$dm_pane" apt-dm
    fi
  else
    if [ "$DRY" = 1 ]; then
      dm_pane="<apt-dm-pane>"
    else
      dm_pane="$(first_pane_in_tab "$aptab")"
      [ -n "$dm_pane" ] || { echo "ERROR: apt-dm tab 内没有 pane" >&2; exit 4; }
      apt_herdr pane rename "$dm_pane" apt-dm
    fi
  fi
else
  curtab="$(apt_herdr pane get "$dm_pane" 2>/dev/null | jq -r '.result.pane.tab_id // empty')"
  if [ -n "$curtab" ] && [ "$curtab" != "$aptab" ]; then
    if [ -z "$aptab" ]; then
      h apt_herdr pane move "$dm_pane" --new-tab --tab-label apt-dm --no-focus
    else
      echo "WARN: apt-dm 已在 $curtab，但 apt-dm tab 已存在（$aptab）；请手工把 apt-dm 移入或先关空 tab" >&2
    fi
  fi
fi
ensure_started "$dm_pane" apt-dm apt-dm

# 3) apt-tm tab：apt-tm 独占（测试线挂 apt-dir，要派多个 apt-te）
tm_pane="$(pane_by_label apt-tm || true)"
tmtab="$(tab_id_by_label apt-tm || true)"
if [ -z "$tm_pane" ]; then
  if [ -z "$tmtab" ]; then
    if [ "$DRY" = 1 ]; then
      echo "+ herdr tab create --workspace $HERDR_WORKSPACE_ID --cwd $PWD --label apt-tm" >&2
      echo "+ herdr pane rename <apt-tm-pane> apt-tm" >&2
      tm_pane="<apt-tm-pane>"
    else
      tm_pane="$(apt_herdr tab create --workspace "$HERDR_WORKSPACE_ID" --cwd "$PWD" --label apt-tm | jq -r '.result.root_pane.pane_id // empty')"
      [ -n "$tm_pane" ] || { echo "ERROR: tab create 失败（apt-tm）" >&2; exit 4; }
      apt_herdr pane rename "$tm_pane" apt-tm
    fi
  else
    if [ "$DRY" = 1 ]; then
      tm_pane="<apt-tm-pane>"
    else
      tm_pane="$(first_pane_in_tab "$tmtab")"
      [ -n "$tm_pane" ] || { echo "ERROR: apt-tm tab 内没有 pane" >&2; exit 4; }
      apt_herdr pane rename "$tm_pane" apt-tm
    fi
  fi
else
  curtab="$(apt_herdr pane get "$tm_pane" 2>/dev/null | jq -r '.result.pane.tab_id // empty')"
  if [ -n "$curtab" ] && [ "$curtab" != "$tmtab" ]; then
    if [ -z "$tmtab" ]; then
      h apt_herdr pane move "$tm_pane" --new-tab --tab-label apt-tm --no-focus
    else
      echo "WARN: apt-tm 已在 $curtab，但 apt-tm tab 已存在（$tmtab）；请手工把 apt-tm 移入或先关空 tab" >&2
    fi
  fi
fi
ensure_started "$tm_pane" apt-tm apt-tm

# 4) apt-am pane：apt-am 独占
am_pane="$(pane_by_label apt-am || true)"
amtab="$(tab_id_by_label apt-am || true)"
if [ -z "$am_pane" ]; then
  if [ -z "$amtab" ]; then
    if [ "$DRY" = 1 ]; then
      echo "+ herdr tab create --workspace $HERDR_WORKSPACE_ID --cwd $PWD --label apt-am" >&2
      echo "+ herdr pane rename <apt-am-pane> apt-am" >&2
      am_pane="<apt-am-pane>"
    else
      am_pane="$(apt_herdr tab create --workspace "$HERDR_WORKSPACE_ID" --cwd "$PWD" --label apt-am | jq -r '.result.root_pane.pane_id // empty')"
      [ -n "$am_pane" ] || { echo "ERROR: tab create 失败（apt-am）" >&2; exit 4; }
      apt_herdr pane rename "$am_pane" apt-am
    fi
  else
    if [ "$DRY" = 1 ]; then
      am_pane="<apt-am-pane>"
    else
      am_pane="$(first_pane_in_tab "$amtab")"
      [ -n "$am_pane" ] || { echo "ERROR: apt-am tab 内没有 pane" >&2; exit 4; }
      apt_herdr pane rename "$am_pane" apt-am
    fi
  fi
else
  curtab="$(apt_herdr pane get "$am_pane" 2>/dev/null | jq -r '.result.pane.tab_id // empty')"
  if [ -n "$curtab" ] && [ "$curtab" != "$amtab" ]; then
    if [ -z "$amtab" ]; then
      h apt_herdr pane move "$am_pane" --new-tab --tab-label apt-am --no-focus
    else
      echo "WARN: apt-am 已在 $curtab，但 apt-am tab 已存在（$amtab）；请手工把 apt-am 移入或先关空 tab" >&2
    fi
  fi
fi
ensure_started "$am_pane" apt-am apt-am
echo "team ready: apt-dir / apt-am / apt-dm / apt-tm（一个常驻角色一个 pane，按 pane label 识别）"
