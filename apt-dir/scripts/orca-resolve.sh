#!/usr/bin/env bash
# Orca 三层识别：paneTitle(+worktree) 是意图锚点；handle 仅供本次寻址；orcaSessionId 才是会话身份。
# 用法：orca-resolve.sh <paneName> <worktree选择器> [--expect-session <orcaSessionId>] [--root <项目根>]
#   worktree 选择器必填（2026-11-26 用户裁定）：name:<名> / path:<绝对路径> / id:<id> 等 orca 写法均收。
#   零命中不得退回全机 terminal list —— 全机同名 pane 是误投的唯一现实来源。
# 两条解析路径（按顺序，命中即用）：
#   ① paneTitle 精确等于 <paneName>，且限定在 <worktree> 内；命中数必须 ==1。
#   ② paneTitle 为空（headless 下 `set-pane-title` 恒报 terminal_handle_stale，人没设就会空）：
#      读寻址注册表 <项目根>/.apt/panes.tsv 里该角色最近一次登记，要求登记项
#      (a) 工作树路径 = 本次 --worktree 解析出的路径，(b) 在 worktree 范围内按 (tabId,leafId) 反查到
#      唯一一个终端；(a)(b) 任一失败即拒发。**不回退 tab title** —— 实测同 tab 内 split 的两个 pane
#      共享一个 title（`dir&am` 同时出现在 apt-dir 与 apt-am 上），tab title 根本不能区分 pane。
# 退出码：0 成功；2 用法；3 无 orca；4 terminal list 失败；5 解析失败（零命中/不唯一/会话不符/注册表不闭）
set -euo pipefail
PANE=""; WT=""; EXPECT=""; ROOT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --expect-session) EXPECT="${2:?missing orcaSessionId}"; shift ;;
    --root) ROOT="${2:?missing root}"; shift ;;
    -*) echo "unknown arg: $1" >&2; exit 2 ;;
    *) if [ -z "$PANE" ]; then PANE="$1"; elif [ -z "$WT" ]; then WT="$1"; else echo "too many args" >&2; exit 2; fi ;;
  esac
  shift
done
[ -n "$PANE" ] && [ -n "$WT" ] || {
  echo "usage: orca-resolve.sh <paneName> <worktree选择器> [--expect-session <id>] [--root <项目根>]" >&2
  echo "orca-resolve: worktree 必填（门铃默认强制 --worktree；缺省将跨 worktree 撞名误投）" >&2
  exit 2; }
ORCA="${ORCA_CLI_COMMAND:-orca}"
command -v "$ORCA" >/dev/null 2>&1 || { echo "orca-resolve: 找不到 $ORCA" >&2; exit 3; }

# 项目根：显式 > 当前目录所在仓库的主工作树根 > 当前目录
if [ -z "$ROOT" ]; then
  ROOT="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null | sed 's#/\.git$##' || pwd)"
fi
[ -n "$ROOT" ] || ROOT="$PWD"
REGISTRY="$ROOT/.apt/panes.tsv"

listing="$("$ORCA" terminal list --worktree "$WT" --json 2>&1)" || { echo "orca-resolve: terminal list 失败：$listing" >&2; exit 4; }

resolved="$(LISTING="$listing" REGISTRY="$REGISTRY" python3 - "$PANE" "$WT" <<'PY'
import json, os, sys
pane, want_wt = sys.argv[1], sys.argv[2]
try:
    data = json.loads(os.environ["LISTING"])
    terms = (data.get("result", data).get("terminals") or [])
except Exception as e:
    sys.exit(f"orca-resolve: terminal list JSON 无效：{e}")
def wt_path(t):
    wid = str(t.get("worktreeId") or "")
    return wid.split("::", 1)[1] if "::" in wid else ""
def wt_name(t):
    return str(t.get("worktreeId") or "").split("::")[-1]
def fail(msg):
    print(f"orca-resolve: {msg}", file=sys.stderr); sys.exit(5)

named = [t for t in terms if t.get("paneTitle") == pane]
if named:
    if len(named) != 1:
        fail(f"AMBIGUOUS {pane}@{want_wt}: {len(named)} matches " + str([t.get("handle") for t in named]))
    t = named[0]
    path = wt_path(t)
    if not path:
        fail(f"{pane}: 命中项缺 worktreeId（无法验证工作树维度）：{t.get('handle')}")
    shown = f"method=paneTitle worktree={wt_name(t)} path={path}"
else:
    # ② 注册表反查：paneTitle 缺失时不猜、不看 title
    reg = os.environ.get("REGISTRY") or ""
    row = None
    try:
        with open(reg, encoding="utf-8") as f:
            for line in f:
                c = line.rstrip("\n").split("\t")
                if len(c) >= 8 and c[0] == pane:
                    row = c          # 取最后一条（最近一次登记）
    except FileNotFoundError:
        row = None
    except OSError as e:
        fail(f"注册表不可读 {reg}: {e}")
    if row is None:
        fail(f"NOT-FOUND {pane}@{want_wt}: 无 paneTitle=={pane} 的终端，注册表也无登记"
             f"（headless 下 set-pane-title 恒 stale，需人/启动器设 paneTitle）: {reg}")
    role, rec_path, rec_tab, rec_leaf = row[0], row[1], row[5], row[6]
    if not rec_path or rec_path == "-":
        fail(f"注册表 {role} 缺工作树路径（该行是 orca-launch.sh 读取的回收台账格式？）: {reg}")
    # (a) 工作树维度：本次 --worktree 解析出的路径口径必须与登记一致
    wts = [wt_path(t) for t in terms if wt_path(t)]
    if wts and not any(p == rec_path or p.startswith(rec_path.rstrip("/") + "/") for p in wts):
        fail(f"注册表 {role} 登记在 {rec_path}，与 --worktree {want_wt} 解析出的 {sorted(set(wts))} 不符")
    # (b) 按 (tabId,leafId) 复合键在 worktree 范围内反查唯一终端
    if not (rec_tab and rec_leaf and rec_tab != "-" and rec_leaf != "-"):
        fail(f"注册表 {role} 缺 tabId/leafId，无法复合键回查: {reg}")
    hits = [t for t in terms if t.get("tabId") == rec_tab and t.get("leafId") == rec_leaf]
    if len(hits) != 1:
        fail(f"REGISTRY-MISS {pane}@{want_wt}: (tabId,leafId)=({rec_tab[:8]},{rec_leaf[:8]}) 命中 {len(hits)} 个"
             f"（pane 已关闭或重建，需重新 orca-launch.sh 登记）")
    t = hits[0]
    path = rec_path          # 登记路径 = 该 pane 启动时的 worktree；同时是 --worktree 维度的一致性依据
    shown = f"method=registry worktree={wt_name(t)} path={path}"
handle = t.get("handle") or ""
tab, leaf = t.get("tabId") or "", t.get("leafId") or ""
if not all((handle, path, tab, leaf)):
    fail(f"唯一命中缺 handle/worktree/tabId/leafId：{t}")
print(f"HANDLE={handle}")
print(f"WORKTREE_PATH={path}")
print(f"PANE_KEY={tab}:{leaf}")
print(f"CURRENT_SESSION={t.get('orcaSessionId') or ''}")
print(f"RESOLVED_BY={shown}", file=sys.stderr)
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
