#!/usr/bin/env bash
# assert-guard.sh —— 断言守卫（把「de 不得改断言/测试以迁就实现」从散文变成 diff 级判据）
#
# 用法：bash apt-dir/scripts/assert-guard.sh [--base <git ref>] [--head <git ref>]
#                                           [--paths <p1,p2>] [--trailer AUTHORIZED-BY] [--quiet]
# 判据（保守、可解释，不是语义分析）：
#   在 base..head 的 diff 里，**断言相关路径**上被删除的断言行数 > 新增的断言行数（净放松），
#   或整文件被删除；且区间内没有任何 commit 带授权标记（默认 `AUTHORIZED-BY: apt-tm` /
#   `AUTHORIZED-BY: apt-reviewer`）⇒ rc=1，打印逐文件证据。
# 为什么这样判：断言"放松"无法靠语义判断，但"净减少断言行 + 无授权"是可复现、可申诉的判据；
#   误报由授权标记解除，漏报由 reviewer 的评审兜（本脚本只做机械初筛，不替代评审）。
# 配置来源：契约 `assertion_guard`（paths / patterns / trailer）；缺省值见下。
set -u
MODE=check
BASE=""; HEAD="HEAD"; PATHS=""; TRAILER=""; QUIET=0
while [ $# -gt 0 ]; do
  case "$1" in
    --base) BASE="${2:?missing value}"; shift ;;
    --head) HEAD="${2:?missing value}"; shift ;;
    --paths) PATHS="${2:?missing value}"; shift ;;
    --trailer) TRAILER="${2:?missing value}"; shift ;;
    --quiet) QUIET=1 ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    -*) echo "assert-guard: unknown option $1" >&2; exit 2 ;;
    *) echo "assert-guard: 不接受位置参数（$1）——base/head 用 --base/--head" >&2; exit 2 ;;
  esac
  shift
done
PACK="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# 判定对象是**当前项目**（CWD 所在 git 仓）；包目录只用来找契约缺省值。
WORKDIR="$(git -C "$PWD" rev-parse --show-toplevel 2>/dev/null || printf '%s' "$PWD")"
if [ -f "$WORKDIR/apt-dir/apt_contract.yaml" ]; then
  CONTRACT="${APT_CONTRACT_YAML:-$WORKDIR/apt-dir/apt_contract.yaml}"
else
  CONTRACT="${APT_CONTRACT_YAML:-$PACK/apt-dir/apt_contract.yaml}"
fi
PY=""
for c in python3 /usr/bin/python3 python3.12 python3.13 python3.11; do
  command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1 && { PY="$c"; break; }
done
[ -n "$PY" ] || { echo "assert-guard: 需要 python3 + PyYAML（apt-dir/requirements.txt）" >&2; exit 3; }
"$PY" - "$CONTRACT" "$BASE" "$HEAD" "$PATHS" "$TRAILER" "$QUIET" "$WORKDIR" <<'PYG'
import os, re, subprocess, sys, yaml

contract, base, head, paths_arg, trailer_arg, quiet, repo = sys.argv[1:8]   # repo = 判定对象（当前项目）
try:
    cfg = (yaml.safe_load(open(contract, encoding="utf-8")) or {}).get("assertion_guard") or {}
except OSError:
    cfg = {}
paths = [p for p in (paths_arg.split(",") if paths_arg else (cfg.get("paths") or [])) if p] or [
    "tests/", "test/", "spec/", "*_test.*", "*_spec.*", "*Test.*", "*Tests.*"]
pats = cfg.get("patterns") or ["assert", "expect(", "should", "toBe", "assertEquals", "== ", "skip", "xfail", "@Ignore"]
trailer = trailer_arg or cfg.get("trailer") or "AUTHORIZED-BY"
allow = cfg.get("allow_values") or ["apt-tm", "apt-reviewer"]

def git(*a, check=True):
    r = subprocess.run(["git", "-C", repo, *a], capture_output=True, text=True)
    if check and r.returncode != 0:
        print("assert-guard: git %s 失败：%s" % (" ".join(a), (r.stderr or "").strip()), file=sys.stderr)
        sys.exit(2)
    return r.stdout

if not base:
    # 缺省基线：有上游就用上游默认分支，否则 HEAD~1（单提交仓当场跳过）
    for cand in ("origin/main", "origin/master", "main", "master"):
        if subprocess.run(["git", "-C", repo, "rev-parse", "--verify", "--quiet", cand],
                          capture_output=True).returncode == 0:
            base = cand; break
if not base:
    print("assert-guard: 未指定 --base 且找不到上游/主干引用 —— 跳过（rc=0）")
    sys.exit(0)
diff = git("diff", "-U0", "%s..%s" % (base, head), "--", *paths)
if not diff.strip():
    print("assert-guard: %s..%s 无断言路径改动 —— PASS" % (base, head)); sys.exit(0)

removed = added = 0
per_file = {}
cur = None
for line in diff.splitlines():
    if line.startswith("+++ b/"):
        cur = line[6:]; per_file.setdefault(cur, [0, 0])
    elif line.startswith("--- /dev/null"):
        cur = None  # 新文件，不做净放松判断
    elif line.startswith("-") and not line.startswith("---") and cur:
        if line.startswith("-+++ ") or line[1:].lstrip().startswith("+++"):
            continue
        if any(p in line for p in pats):
            removed += 1; per_file[cur][0] += 1
    elif line.startswith("+") and not line.startswith("+++") and cur:
        if any(p in line for p in pats):
            added += 1; per_file[cur][1] += 1

deleted_files = [l[6:] for l in diff.splitlines() if l.startswith("--- a/") and ("\n+++ /dev/null" in diff or True)]
gone = re.findall(r"^--- a/(.+)\n\+\+\+ /dev/null", diff, re.M)

def authorized():
    log = git("log", "--format=%B%n--@@--", "%s..%s" % (base, head))
    for m in re.finditer(r"%s:\s*([A-Za-z0-9._-]+)" % re.escape(trailer), log):
        if m.group(1) in allow:
            return m.group(1)
    return None

ok = True
why = []
if removed > added:
    who = authorized()
    if who:
        why.append("净放松 %d 行（- %d / + %d），但区间内有授权标记 %s: %s ⇒ 放过" % (removed - added, removed, added, trailer, who))
    else:
        ok = False
        why.append("**净放松断言 %d 行**（- %d / + %d），且区间内无 `%s: %s` 授权标记" % (removed - added, removed, added, trailer, "|".join(allow)))
if gone:
    who = authorized()
    if who:
        why.append("整文件删除 %s，有授权标记 ⇒ 放过" % ", ".join(gone))
    else:
        ok = False
        why.append("**整文件删除断言文件**：%s（无 `%s` 授权标记）" % (", ".join(gone), trailer))

if not quiet:
    print("assert-guard: 范围 %s..%s；断言路径改动文件 %d 个" % (base, head, len(per_file)))
    for f, (r, a) in sorted(per_file.items()):
        if r or a:
            print("  %-52s -%d / +%d" % (f, r, a))
    for w in why:
        print("  " + w)
    print("  （判据说明：机械初筛，非语义分析；误报请用 `%s: %s` 标记解除，漏报由评审兜底）" % (trailer, "|".join(allow)))
for w in why:
    print(("FAIL " if not ok else "OK   ") + w, file=sys.stderr)
sys.exit(1 if not ok else 0)
PYG
