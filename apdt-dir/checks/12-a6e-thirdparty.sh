#!/usr/bin/env bash
# A6e 第三方技能落点（缺失只 WARN）
# 切片自 check-apdt.sh 488-537（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6e) 第三方技能落点（可选适配器，缺失只 WARN） =="
A6E_OUT="$(python3 - "$REPO" "$CONTRACT_YAML" <<'PYSK'
import os, sys, yaml, subprocess
repo, contract = sys.argv[1], sys.argv[2]
home = os.path.expanduser("~")
c = yaml.safe_load(open(contract, encoding="utf-8"))
tp = c.get("third_party_skills") or {}
names = tp.get("names") or []
explicit = set(tp.get("explicit_only") or [])
matrix = os.path.join(repo, "apdt-dir", "scripts", "harness-matrix.sh")

def matrix_get(h, field):
    try:
        return subprocess.check_output(["bash", matrix, "get", h, field], text=True).strip()
    except Exception:
        return ""

dirs = []
for h in ("codebuddy", "claude", "codex", "hermes", "opencode", "pi"):
    d = matrix_get(h, "skills.dir_user")
    if d and d not in dirs:
        dirs.append(d)
    if h == "opencode":
        e = matrix_get(h, "skills.dir_project_extra")
        if e and e not in dirs:
            dirs.append(e)

for rel in dirs:
    d = os.path.join(home, rel)
    for n in names:
        p = os.path.join(d, n, "SKILL.md")
        if not os.path.isfile(p):
            print("WARN\t%s\t%s\tnot linked" % (rel, n))
            continue
        oa = os.path.join(os.path.dirname(os.path.realpath(p)), "agents", "openai.yaml")
        if n in explicit and os.path.isfile(oa) and "allow_implicit_invocation: false" in open(oa, encoding="utf-8", errors="ignore").read():
            print("WARN\t%s\t%s\tstill explicit-only" % (rel, n))
        else:
            print("OK\t%s\t%s" % (rel, n))
PYSK
)"
while IFS=$'\t' read -r st who what extra; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "第三方技能 $who/$what 已落点" ;;
    WARN) ok "第三方技能 $who/$what 跳过（$extra）" ;;
  esac
done <<< "$A6E_OUT"

exit "$fail"
