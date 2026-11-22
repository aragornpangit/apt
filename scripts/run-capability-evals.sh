#!/usr/bin/env bash
# run-capability-evals.sh —— 能力评测（第 1 层：产物门的漏报/误报率）
#
# 为什么需要（2026-11-22 评估发现 B4）：本仓此前只有「结构是否漂移」的检查，
# 没有一条度量**判据本身的检出质量**。这里把「已知有缺陷的产物」做成带标签语料，
# 逐例跑产物门（APDT_CHECK_ARTIFACTS=1）并统计：
#   - 判定正确率：该 PASS 的 PASS、该 FAIL 的 FAIL
#   - 漏报 recall：注入的每个缺陷都出现在报错里（目标 1.0）
#   - 误报：正向用例里出现无关 FAIL 行（精确率代理，目标 0）
# 语料只在下面的 python 块里维护；第 2 层（LLM 生成产物 + 人/模型评分）见 evals/README.md。
#
# 用法：bash scripts/run-capability-evals.sh [--keep]
set -u

KEEP=0
[ "${1:-}" = "--keep" ] && KEEP=1

HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
REPO="$(cd -P "$HERE/.." && pwd -P)"
INIT="$REPO/apdt-dir/scripts/init-project.sh"
INSTALL="$REPO/apdt-dir/scripts/install-skills.sh"
CHECK="$REPO/apdt-dir/scripts/check-apdt.sh"

# 解释器解析：与 apdt-dir 侧同一套规则（APDT_PYTHON 优先，否则挑带 PyYAML 的 python3）
PY="${APDT_PYTHON:-}"
if [ -z "$PY" ] || ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
  for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY="$c"; break; fi
  done
fi
PY="${PY:-${APDT_PYTHON:-python3}}"
[ -n "${APDT_PYTHON:-}" ] && PY="$APDT_PYTHON"
command -v "$PY" >/dev/null 2>&1 && "$PY" -c 'import yaml' >/dev/null 2>&1 || {
  echo "capability-evals: 需要 python3 + PyYAML（pip install -r apdt-dir/requirements.txt，或设 APDT_PYTHON）" >&2
  exit 3
}

WORK="$(mktemp -d "${TMPDIR:-/tmp}/apdt-evals.XXXXXX")"
cleanup() { [ "$KEEP" = 1 ] || rm -rf "$WORK"; }
trap cleanup EXIT

SEED="$WORK/seed"
mkdir -p "$SEED"
bash "$INIT" "$SEED" --no-check >/dev/null 2>&1 || { echo "capability-evals: init 失败"; exit 1; }
bash "$INSTALL" "$SEED" --harness codebuddy --copy >/dev/null 2>&1 || { echo "capability-evals: install 失败"; exit 1; }

"$PY" - "$SEED" "$CHECK" "$WORK" <<'PYEVAL'
"""产物门能力评测：逐例播种「已知缺陷」的产物集，统计判定正确率 / 漏报 / 误报。"""
import os, shutil, subprocess, sys

seed, check, work = sys.argv[1:4]

FILES = {
    "spec":    "docs/pd/spec/089-spec-checkout-260118-1100-V1.md",
    "case":    "docs/test/case/089.tc01-checkout-260118-1100-V1.md",
    "plan":    "docs/test/plan/089.tp01-cross-tickets-checkout-260118-1100-V1.md",
    "report":  "docs/test/report/089.tr01-cross-tickets-checkout-260118-1100-V1.md",
    "handoff": "docs/handoff/089-integration-260118-1100-V1.md",
}
BAD_PLAN = "docs/test/plan/089.tp02-e2e-old-260118-1100-V1.md"

BASE = {
    "spec":   "# 089 spec\n",
    "case":   "# 089.tc01\n",
    "plan":   "# 089.tp01\n覆盖 089.tc01\n",
    "report": "# 089.tr01\n覆盖 089.tc01\nref: 0123abc4567\n",
}

# (名称, 覆盖/新增, 期望判定, 必现缺陷片段, 允许的伴随报错片段)
CASES = [
    ("good",               {},                                                  "PASS", [], []),
    ("plan_no_cases",      {"plan": "# 089.tp01\n"},                            "FAIL",
     ["计划含用例清单"], ["报告用例回指计划", "用例引用闭环"]),
    ("report_no_ref",      {"report": "# 089.tr01\n覆盖 089.tc01\n"},            "FAIL",
     ["报告实跑 ref"], []),
    ("bad_plan_filename",  {"bad_plan": True},                                   "FAIL",
     ["089.tp02-e2e-old"], []),
    ("missing_report_dir", {"del_report_dir": True},                             "FAIL",
     ["目录缺失 docs/test/report"], ["缺目录 docs/test/report"]),
    ("handoff_bad_sha",    {"handoff": "---\nseq: '089'\nspec_version: V1\n"
                                      "status: READY\nmerge_commit: bad\n---\n"}, "FAIL",
     ["integration handoff"], []),
]


def build(case_dir, patch):
    shutil.copytree(seed, case_dir, symlinks=True)
    state = dict(BASE)
    state.update({k: v for k, v in patch.items() if k in FILES})
    for key, val in state.items():
        path = os.path.join(case_dir, FILES[key])
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(val)
    if patch.get("bad_plan"):
        path = os.path.join(case_dir, BAD_PLAN)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write("# 089.tp02-e2e-old\n覆盖 089.tc01\n")
    if patch.get("del_report_dir"):
        shutil.rmtree(os.path.join(case_dir, "docs/test/report"), ignore_errors=True)


rows = []
for name, patch, want, defects, allow in CASES:
    case_dir = os.path.join(work, name)
    build(case_dir, patch)
    env = dict(os.environ)
    env["APDT_SKILLS_DIR"] = os.path.join(case_dir, ".codebuddy/skills")
    env["APDT_CHECK_ARTIFACTS"] = "1"
    proc = subprocess.run(["bash", check, "--verbose", case_dir],
                          capture_output=True, text=True, env=env, timeout=600)
    out = proc.stdout + proc.stderr
    got = "PASS" if proc.returncode == 0 else "FAIL"
    fails = [l for l in out.splitlines() if l.startswith("FAIL")]
    missing = [d for d in defects if not any(d in l for l in fails)]
    unrelated = [l for l in fails
                 if not any(d in l for d in defects) and not any(a in l for a in allow)
                 and not any(d in l for d in defects + allow)]
    rows.append((name, want, got, missing, unrelated))

print("== 能力评测（产物门漏报/误报）==")
ok_all = True
for name, want, got, missing, unrelated in rows:
    ok = (got == want) and not missing
    ok_all = ok_all and ok
    extra = ""
    if unrelated and want == "PASS":
        extra = "  意外 FAIL %d 行" % len(unrelated)
        ok_all = False
    print("%-4s %-19s 期望=%-4s 实得=%-4s 漏报=%-14s%s"
          % ("PASS" if ok else "FAIL", name, want, got, ",".join(missing) or "-", extra))
    for line in unrelated[:2]:
        print("       意外 FAIL: " + line[:96])

total = len(rows)
hit = sum(1 for n, w, g, m, u in rows if g == w and not m)
fp = sum(len(u) for n, w, g, m, u in rows if w == "PASS")
print("---")
print("用例 %d 例：判定+漏报全对 %d/%d；正向用例意外 FAIL %d 行" % (total, hit, total, fp))
if ok_all and fp == 0:
    print("CAPABILITY_PASS（recall=1.0，正向用例无意外 FAIL）")
    sys.exit(0)
print("CAPABILITY_FAIL")
sys.exit(1)
PYEVAL
rc=$?
[ "$KEEP" = 1 ] && echo "（工作目录保留：$WORK）"
exit "$rc"
