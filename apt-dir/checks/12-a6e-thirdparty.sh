#!/usr/bin/env bash
# A6e 第三方技能落点（缺失只 WARN）
# 切片自 check-apt.sh 488-537（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6e) 第三方技能落点（可选适配器，缺失只 WARN） =="
A6E_OUT="$(python3 - "$REPO" "$CONTRACT_YAML" <<'PYSK'
import os, sys, yaml, json, subprocess
repo, contract = sys.argv[1], sys.argv[2]
home = os.path.expanduser("~")
c = yaml.safe_load(open(contract, encoding="utf-8"))
tp = c.get("third_party_skills") or {}
names = tp.get("names") or []
explicit = set(tp.get("explicit_only") or [])
# 2026-11-23：契约 role_skills 里点名的技能属**必用**——未落点不能安静算 OK，
# 否则「声明成硬保证、实际铺不上」会全程无声（本机实测：handoff 就是这样红到了 master）。
required = {s for lst in (tp.get("role_skills") or {}).values() for s in (lst or [])}
matrix = os.path.join(repo, "apt-dir", "scripts", "harness-matrix.sh")

# harness 清单与落点都从矩阵一次取回：①不在这里写死清单（改名后门仍绿却少查几个 harness
# 的静默漏检）；②可选字段 dir_project_extra 缺失是正常情况，逐字段调 `get` 会把「无字段」
# 打到 stderr 成为噪声。矩阵读不到必须 FAIL，不能静默把 dirs 缩成空集。
try:
    m = json.loads(subprocess.check_output(["bash", matrix, "json"], text=True))
except Exception as exc:
    print("FAIL\tMATRIX\tmatrix unreadable\t%s" % exc)
    raise SystemExit

dirs = []
for node in (m.get("harnesses") or {}).values():
    sk = (node or {}).get("skills") or {}
    for field in ("dir_user", "dir_project_extra"):
        d = sk.get(field)
        if d and d not in dirs:
            dirs.append(d)

for rel in dirs:
    d = os.path.join(home, rel)
    for n in names:
        p = os.path.join(d, n, "SKILL.md")
        if not os.path.isfile(p):
            print("%s\t%s\t%s\tnot linked" % ("WARNREQ" if n in required else "WARN", rel, n))
            continue
        oa = os.path.join(os.path.dirname(os.path.realpath(p)), "agents", "openai.yaml")
        if n in explicit and os.path.isfile(oa) and "allow_implicit_invocation: false" in open(oa, encoding="utf-8", errors="ignore").read():
            print("%s\t%s\t%s\tstill explicit-only" % ("WARNREQ" if n in required else "WARN", rel, n))
        else:
            print("OK\t%s\t%s" % (rel, n))
PYSK
)"
[ -n "$A6E_OUT" ] || { bad "A6e 检查未产出结果（Python 解析段异常/契约损坏）"; exit "$fail"; }
while IFS=$'\t' read -r st who what extra; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "第三方技能 $who/$what 已落点" ;;
    WARN) ok "第三方技能 $who/$what 跳过（$extra）" ;;
    FAIL) bad "A6e 矩阵读取失败（$what）：$extra" ;;
    WARNREQ) echo "WARN 第三方技能 $who/$what **未就绪**（契约 role_skills 要求）: $extra" ;;
  esac
done <<< "$A6E_OUT"

exit "$fail"
