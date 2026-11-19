#!/usr/bin/env bash
# Orca 三层识别：paneTitle(+worktree) 是意图锚点；handle 仅供本次寻址；orcaSessionId 才是会话身份。
# 用法：orca-resolve.sh <paneName> [worktree名] [--expect-session <orcaSessionId>]
set -euo pipefail
PANE=""; WT=""; EXPECT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --expect-session) EXPECT="${2:?missing orcaSessionId}"; shift ;;
    -*) echo "unknown arg: $1" >&2; exit 2 ;;
    *) if [ -z "$PANE" ]; then PANE="$1"; elif [ -z "$WT" ]; then WT="$1"; else echo "too many args" >&2; exit 2; fi ;;
  esac
  shift
done
[ -n "$PANE" ] || { echo "usage: orca-resolve.sh <paneName> [worktree名] [--expect-session <id>]" >&2; exit 2; }
ORCA="${ORCA_CLI_COMMAND:-orca}"
command -v "$ORCA" >/dev/null 2>&1 || { echo "orca-resolve: 找不到 $ORCA" >&2; exit 3; }

if [ -n "$WT" ]; then
  listing="$("$ORCA" terminal list --worktree "name:$WT" --json 2>&1)" || { echo "orca-resolve: terminal list 失败：$listing" >&2; exit 4; }
else
  listing="$("$ORCA" terminal list --json 2>&1)" || { echo "orca-resolve: terminal list 失败：$listing" >&2; exit 4; }
fi

resolved="$(LISTING="$listing" python3 - "$PANE" "$WT" <<'PY'
import json, os, sys
pane, want_wt = sys.argv[1], sys.argv[2]
try:
    data = json.loads(os.environ["LISTING"])
    terms = (data.get("result", data).get("terminals") or [])
except Exception as e:
    sys.exit(f"orca-resolve: terminal list JSON 无效：{e}")
def wt_name(t):
    return str(t.get("worktreeId") or "").split("::")[-1]
matches = [t for t in terms if t.get("paneTitle") == pane and (not want_wt or wt_name(t) == want_wt)]
if len(matches) != 1:
    sys.exit(f"orca-resolve: AMBIGUOUS {pane}: {len(matches)} matches " + str([t.get("handle") for t in matches]))
t = matches[0]
handle = t.get("handle") or ""
wt = wt_name(t)
tab, leaf = t.get("tabId") or "", t.get("leafId") or ""
if not all((handle, wt, tab, leaf)):
    sys.exit(f"orca-resolve: 唯一命中缺 handle/worktree/tabId/leafId：{t}")
print(f"HANDLE={handle}")
print(f"WORKTREE={wt}")
print(f"PANE_KEY={tab}:{leaf}")
print(f"CURRENT_SESSION={t.get('orcaSessionId') or ''}")
PY
)" || exit $?

current="$(printf '%s\n' "$resolved" | sed -n 's/^CURRENT_SESSION=//p')"
if [ -n "$EXPECT" ]; then
    [ -n "$current" ] || { echo "orca-resolve: 当前 pane 缺 orcaSessionId，不能验证会话身份" >&2; exit 5; }
    [ "$current" = "$EXPECT" ] || { echo "orca-resolve: 会话已变化：expected=$EXPECT current=$current" >&2; exit 5; }
    pane_key="$(printf '%s\n' "$resolved" | sed -n 's/^PANE_KEY=//p')"
    shown="$("$ORCA" agent show "$current" --json 2>&1)" || { echo "orca-resolve: agent show 失败：$shown" >&2; exit 5; }
    SHOWN="$shown" python3 - "$pane_key" <<'PY' || exit 5
import json, os, sys
want = sys.argv[1]
try:
    data = json.loads(os.environ["SHOWN"]); r = data.get("result", data)
    agent = r.get("agent", r); places = agent.get("places") or r.get("places") or []
except Exception as e:
    sys.exit(f"orca-resolve: agent show JSON 无效：{e}")
keys = set()
for p in places:
    if isinstance(p, str): keys.add(p)
    elif isinstance(p, dict):
        if p.get("paneKey"): keys.add(p["paneKey"])
        if p.get("tabId") and p.get("leafId"): keys.add(f"{p['tabId']}:{p['leafId']}")
if want not in keys:
    sys.exit(f"orca-resolve: places 不含当前 pane {want}: {sorted(keys)}")
PY
fi

printf '%s\n' "$resolved" | sed '/^CURRENT_SESSION=/d'
[ -z "$EXPECT" ] || printf 'ORCA_SESSION_ID=%s\n' "$current"
