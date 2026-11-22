#!/usr/bin/env bash
# A6c pi agent 白名单可注入性
# 切片自 check-apdt.sh 435-487（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6c) pi agent 白名单可注入性 =="
# pi 的 skills 白名单不能包含会被 disable-model-invocation 过滤的技能。
# 找不到技能时只 WARN；可选辅助技能不构成核心安装依赖。
A6C_OUT="$(python3 - "$REPO" "$ROOT" <<'PYSK'
import os, re, sys, glob
repo, root = sys.argv[1], sys.argv[2]
home = os.path.expanduser("~")
roots = [
    os.path.join(root, ".agents", "skills"),
    os.path.join(repo, ""),
    os.path.join(home, ".agents", "skills"),
    os.path.join(home, ".pi", "agent", "skills"),
]

def find(name):
    for r in roots:
        p = os.path.join(r, name, "SKILL.md")
        if os.path.isfile(p):
            return p
    p = os.path.join(repo, name, "SKILL.md")
    return p if os.path.isfile(p) else None

for f in sorted(glob.glob(os.path.join(repo, "apdt-dir", "harness", "pi-agents", "apdt-*.md"))):
    txt = open(f, encoding="utf-8").read()
    m = re.search(r"^skills:\s*(.+)$", txt, re.M)
    base = os.path.basename(f)
    if not m:
        print("WARN\t%s\t(no skills field)" % base)
        continue
    for n in [x.strip() for x in m.group(1).split(",") if x.strip()]:
        p = find(n)
        if not p:
            print("WARN\t%s\t%s\tnot installed in this environment" % (base, n))
            continue
        head = open(p, encoding="utf-8").read()[:1200]
        if re.search(r"^disable-model-invocation:\s*true", head, re.M):
            print("FAIL\t%s\t%s\tfiltered by disable-model-invocation (move to prompt path)" % (base, n))
        else:
            print("OK\t%s\t%s" % (base, n))
PYSK
)"
a6c_fail=0
while IFS=$'\t' read -r st who what extra; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "pi agent $who: $what 可注入" ;;
    WARN) ok "pi agent $who: $what 跳过（$extra）" ;;
    FAIL) bad "pi agent $who: $what —— $extra"; a6c_fail=1 ;;
  esac
done <<< "$A6C_OUT"
[ "$a6c_fail" = 0 ] || fail=1

# 内容断言（2026-11-21 加）：pi 副本是 pi 实际执行的正文，浓缩时不许丢掉关键判据。
# 背景：apdt-ae 的副本原写「由 AM 协调 clone/link」，与正典「REA 只归 AE」正好相反；
# 副本缺判据无人拦，直到有人读出来才被发现。
assert_contains() {
  grep -qF "$2" "$1" && ok "pi 副本 $3 含关键判据" || bad "pi 副本 $3 缺关键判据：$2"
}
assert_contains "$REPO/apdt-dir/harness/pi-agents/apdt-reviewer.md" "GATE INCONCLUSIVE" "reviewer/无一段真跑过不得判 PASS"
assert_contains "$REPO/apdt-dir/harness/pi-agents/apdt-ae.md"        "只归 AE"           "ae/REA 只归 AE"
assert_contains "$REPO/apdt-dir/harness/pi-agents/apdt-de.md"        "四权只属"          "de/四权只属 apdt-dm"
assert_contains "$REPO/apdt-dir/harness/pi-agents/apdt-te.md"        "不判 PASS"         "te/不判 PASS"

exit "$fail"
