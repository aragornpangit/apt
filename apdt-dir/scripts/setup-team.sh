#!/usr/bin/env bash
# apdt-dir 用：部署 tab apdt-dir / apdt-am / apdt-dm / apdt-tm（每个角色独占一个 tab 的一个 pane），并代启动 harness（幂等）
# 用法：bash setup-team.sh [--dry-run] [--no-start] [--force-start] [--reload] [--harness <name>]
#   --no-start     只建 pane，不启动
#   --force-start  即使 agent 已在跑也重发启动命令（默认跳过：对运行中的 agent 发启动命令会被当成用户提问）
#   --reload       对已在跑的 pane 补发技能命令（重载技能，不重发启动命令；codex 在新会话重开）
#   --harness      harness 名：codebuddy（默认）| pi | opencode | codex | claude | hermes（亦可 $APDT_HARNESS；$APDT_HARNESS_CMD 整体覆盖）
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
[ -z "$missing" ] || { echo "缺少环境变量:$missing（在 apdt-dir pane 内执行本脚本）" >&2; exit 2; }

. "$(cd -P "$(dirname "$0")" && pwd -P)/lib-apdt.sh"

HARNESS="$(apdt_harness_name "$HARNESS_ARG")" || exit 2
HARNESS_CMD="$(apdt_harness_cmd "$HARNESS")" || exit 2
FIRST_PROMPT=0
if apdt_start_has_first_prompt "$HARNESS"; then FIRST_PROMPT=1; fi

h() { if [ "$DRY" = 1 ]; then echo "+ $*" >&2; else "$@"; fi; }
pane_by_label() { apdt_pane_by_label "$1"; }
# agent_status: unknown = 该 pane 没有 agent 在跑；idle/working/blocked = 已在跑
pane_status() { apdt_pane_status "$1"; }
tab_id_by_label() {
  apdt_herdr tab list --workspace "$HERDR_WORKSPACE_ID" 2>/dev/null \
    | jq -r --arg l "$1" '.result.tabs[]? | select(.label==$l) | .tab_id' 2>/dev/null | head -1 || true
}
first_pane_in_tab() {
  apdt_herdr pane list --workspace "$HERDR_WORKSPACE_ID" 2>/dev/null \
    | jq -r --arg t "$1" '.result.panes[]? | select(.tab_id==$t) | .pane_id' 2>/dev/null | head -1 || true
}
# 就绪判据：轮询 agent_status 不再是 unknown。
# 不要用 wait-output 匹配屏幕文字 —— 对已在跑的 pane 它会立刻命中历史输出，等于没有判据。
wait_ready() { apdt_wait_ready "$1" 60 || true; }
ensure_started() {
  local pane="$1" skill_name="$2" role="$3" st prompt
  prompt="$(apdt_skill_prompt "$HARNESS" "$skill_name" '' "$role")"
  [ "$START" = 1 ] || { echo "skip start: $pane"; return 0; }
  if [ "$DRY" = 1 ]; then
    if [ "$FIRST_PROMPT" = 1 ]; then
      echo "+ [dry] start $pane: $HARNESS_CMD '<角色技能 prompt>' (harness=$HARNESS, first prompt)" >&2
    else
      echo "+ [dry] start $pane: $HARNESS_CMD (harness=$HARNESS)  then  $(apdt_skill_cmd "$HARNESS" "$skill_name")" >&2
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
        h apdt_herdr pane send-text "$pane" "$(apdt_skill_cmd "$HARNESS" "$skill_name")"
        h apdt_herdr pane send-keys "$pane" enter
        echo "reloaded skill on $pane"
      fi
    fi
    return 0
  fi
  if [ "$FIRST_PROMPT" = 1 ]; then
    # Codex 首次会话可能先出 trust/启动界面；技能必须与启动命令同一次提交，
    # 否则第二次粘贴会落进确认界面而不是成为会话 prompt。
    h env HERDR_ENV=1 APDT_PANE_ROLE="$role" herdr pane send-text "$pane" \
      "APDT_PANE_ROLE=$role $HARNESS_CMD '$prompt'"
    h apdt_herdr pane send-keys "$pane" enter
    wait_ready "$pane" || true
  else
    h apdt_herdr pane send-text "$pane" "$HARNESS_CMD"
    h apdt_herdr pane send-keys "$pane" enter
    wait_ready "$pane" || true
    h apdt_herdr pane send-text "$pane" "$(apdt_skill_cmd "$HARNESS" "$skill_name")"
    h apdt_herdr pane send-keys "$pane" enter
  fi
  # 档位复验（第六十三次）：就绪只证明「有 agent 在跑」，不证明它跑在自动档。
  # 非自动档的 pane 每次工具调用都要人点批准 —— 表现为「脚本超时/命令失败」，根因却在权限层。
  verify_auto_mode "$pane"
}

# 启动后回读 argv 复验自动档；rc=1 告警并把该 pane 标出来，不静默放过。
# argv 拿不到（rc=2，如 herdr process-info 不可用）只记 INFO —— 不把工具限制当违规。
verify_auto_mode() {
  local pane="$1" rc=0
  apdt_pane_auto_mode "$pane" || rc=$?
  case "$rc" in
    0) echo "auto-mode OK: $pane" ;;
    2) echo "INFO 无法判定权限档位（拿不到 argv）: $pane" >&2 ;;
    *) echo "WARN $pane 不在自动批准档位 —— 每次工具调用都可能撞审批；请用 --harness/--force-start 重开该 pane（argv: $(apdt_pane_argv "$pane")）" >&2 ;;
  esac
  return 0
}

# 1) 自己正名：当前 tab 为 apdt-dir，当前 pane 为 apdt-dir（一 tab 一 pane）
h apdt_herdr tab rename "$HERDR_TAB_ID" apdt-dir
h apdt_herdr pane rename "$HERDR_PANE_ID" apdt-dir

# 2) apdt-dm tab：apdt-dm 独占
dm_pane="$(pane_by_label apdt-dm || true)"
apdtab="$(tab_id_by_label apdt-dm || true)"
if [ -z "$dm_pane" ]; then
  if [ -z "$apdtab" ]; then
    if [ "$DRY" = 1 ]; then
      echo "+ herdr tab create --workspace $HERDR_WORKSPACE_ID --cwd $PWD --label apdt-dm" >&2
      echo "+ herdr pane rename <apdt-dm-pane> apdt-dm" >&2
      dm_pane="<apdt-dm-pane>"
    else
      dm_pane="$(apdt_herdr tab create --workspace "$HERDR_WORKSPACE_ID" --cwd "$PWD" --label apdt-dm | jq -r '.result.root_pane.pane_id // empty')"
      [ -n "$dm_pane" ] || { echo "ERROR: tab create 失败（apdt-dm）" >&2; exit 4; }
      apdt_herdr pane rename "$dm_pane" apdt-dm
    fi
  else
    if [ "$DRY" = 1 ]; then
      dm_pane="<apdt-dm-pane>"
    else
      dm_pane="$(first_pane_in_tab "$apdtab")"
      [ -n "$dm_pane" ] || { echo "ERROR: apdt-dm tab 内没有 pane" >&2; exit 4; }
      apdt_herdr pane rename "$dm_pane" apdt-dm
    fi
  fi
else
  curtab="$(apdt_herdr pane get "$dm_pane" 2>/dev/null | jq -r '.result.pane.tab_id // empty')"
  if [ -n "$curtab" ] && [ "$curtab" != "$apdtab" ]; then
    if [ -z "$apdtab" ]; then
      h apdt_herdr pane move "$dm_pane" --new-tab --tab-label apdt-dm --no-focus
    else
      echo "WARN: apdt-dm 已在 $curtab，但 apdt-dm tab 已存在（$apdtab）；请手工把 apdt-dm 移入或先关空 tab" >&2
    fi
  fi
fi
ensure_started "$dm_pane" apdt-dm apdt-dm

# 3) apdt-tm tab：apdt-tm 独占（测试线挂 apdt-dir，要派多个 apdt-te）
tm_pane="$(pane_by_label apdt-tm || true)"
tmtab="$(tab_id_by_label apdt-tm || true)"
if [ -z "$tm_pane" ]; then
  if [ -z "$tmtab" ]; then
    if [ "$DRY" = 1 ]; then
      echo "+ herdr tab create --workspace $HERDR_WORKSPACE_ID --cwd $PWD --label apdt-tm" >&2
      echo "+ herdr pane rename <apdt-tm-pane> apdt-tm" >&2
      tm_pane="<apdt-tm-pane>"
    else
      tm_pane="$(apdt_herdr tab create --workspace "$HERDR_WORKSPACE_ID" --cwd "$PWD" --label apdt-tm | jq -r '.result.root_pane.pane_id // empty')"
      [ -n "$tm_pane" ] || { echo "ERROR: tab create 失败（apdt-tm）" >&2; exit 4; }
      apdt_herdr pane rename "$tm_pane" apdt-tm
    fi
  else
    if [ "$DRY" = 1 ]; then
      tm_pane="<apdt-tm-pane>"
    else
      tm_pane="$(first_pane_in_tab "$tmtab")"
      [ -n "$tm_pane" ] || { echo "ERROR: apdt-tm tab 内没有 pane" >&2; exit 4; }
      apdt_herdr pane rename "$tm_pane" apdt-tm
    fi
  fi
else
  curtab="$(apdt_herdr pane get "$tm_pane" 2>/dev/null | jq -r '.result.pane.tab_id // empty')"
  if [ -n "$curtab" ] && [ "$curtab" != "$tmtab" ]; then
    if [ -z "$tmtab" ]; then
      h apdt_herdr pane move "$tm_pane" --new-tab --tab-label apdt-tm --no-focus
    else
      echo "WARN: apdt-tm 已在 $curtab，但 apdt-tm tab 已存在（$tmtab）；请手工把 apdt-tm 移入或先关空 tab" >&2
    fi
  fi
fi
ensure_started "$tm_pane" apdt-tm apdt-tm

# 4) apdt-am tab：apdt-am 独占（一 tab 一 pane）
am_pane="$(pane_by_label apdt-am || true)"
amtab="$(tab_id_by_label apdt-am || true)"
if [ -z "$am_pane" ]; then
  if [ -z "$amtab" ]; then
    if [ "$DRY" = 1 ]; then
      echo "+ herdr tab create --workspace $HERDR_WORKSPACE_ID --cwd $PWD --label apdt-am" >&2
      echo "+ herdr pane rename <apdt-am-pane> apdt-am" >&2
      am_pane="<apdt-am-pane>"
    else
      am_pane="$(apdt_herdr tab create --workspace "$HERDR_WORKSPACE_ID" --cwd "$PWD" --label apdt-am | jq -r '.result.root_pane.pane_id // empty')"
      [ -n "$am_pane" ] || { echo "ERROR: tab create 失败（apdt-am）" >&2; exit 4; }
      apdt_herdr pane rename "$am_pane" apdt-am
    fi
  else
    if [ "$DRY" = 1 ]; then
      am_pane="<apdt-am-pane>"
    else
      am_pane="$(first_pane_in_tab "$amtab")"
      [ -n "$am_pane" ] || { echo "ERROR: apdt-am tab 内没有 pane" >&2; exit 4; }
      apdt_herdr pane rename "$am_pane" apdt-am
    fi
  fi
else
  curtab="$(apdt_herdr pane get "$am_pane" 2>/dev/null | jq -r '.result.pane.tab_id // empty')"
  if [ -n "$curtab" ] && [ "$curtab" != "$amtab" ]; then
    if [ -z "$amtab" ]; then
      h apdt_herdr pane move "$am_pane" --new-tab --tab-label apdt-am --no-focus
    else
      echo "WARN: apdt-am 已在 $curtab，但 apdt-am tab 已存在（$amtab）；请手工把 apdt-am 移入或先关空 tab" >&2
    fi
  fi
fi
ensure_started "$am_pane" apdt-am apdt-am
echo "team ready: tab apdt-dir[apdt-dir] / tab apdt-am[apdt-am] / tab apdt-dm[apdt-dm] / tab apdt-tm[apdt-tm]（一 tab 一 pane）"
