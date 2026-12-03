#!/usr/bin/env bash
# run-capability-evals.sh —— 能力评测（第 1 层：产物门的漏报/误报率）
#
# 为什么需要（2026-11-22 评估发现 B4）：本仓此前只有「结构是否漂移」的检查，
# 没有一条度量**判据本身的检出质量**。这里把「已知有缺陷的产物」做成带标签语料，
# 逐例跑产物门（APT_CHECK_ARTIFACTS=1）并统计：
#   - 判定正确率：该 PASS 的 PASS、该 FAIL 的 FAIL
#   - 漏报 recall：注入的每个缺陷都出现在报错里（目标 1.0）
#   - 误报：正向用例里出现无关 FAIL 行（精确率代理，目标 0）
# 语料只在下面的 python 块里维护；第 2 层（LLM 生成产物 + 人/模型评分）见 evals/README.md。
#
# 用法：bash scripts/run-capability-evals.sh [--keep]
#
# 退出码：0=CAPABILITY_PASS；1=CAPABILITY_FAIL（判定错或漏报）；3=环境缺 python/PyYAML；
#         4=CAPABILITY_ERROR（至少一例门未给出判定：rc=2/3/4 或超时）。
#         门「崩了」不算换红 —— 负向用例的单例期望是 rc=1，不是「非 0」。
set -u

KEEP=0
[ "${1:-}" = "--keep" ] && KEEP=1

HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
REPO="$(cd -P "$HERE/.." && pwd -P)"
INIT="$REPO/apt-dir/scripts/init-project.sh"
INSTALL="$REPO/apt-dir/scripts/install-skills.sh"
CHECK="$REPO/apt-dir/scripts/check-apt.sh"

# 解释器解析：与 apt-dir 侧同一套规则（APT_PYTHON 优先，否则挑带 PyYAML 的 python3）
PY="${APT_PYTHON:-}"
if [ -z "$PY" ] || ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
  for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY="$c"; break; fi
  done
fi
PY="${PY:-${APT_PYTHON:-python3}}"
[ -n "${APT_PYTHON:-}" ] && PY="$APT_PYTHON"
command -v "$PY" >/dev/null 2>&1 && "$PY" -c 'import yaml' >/dev/null 2>&1 || {
  echo "capability-evals: 需要 python3 + PyYAML（pip install -r apt-dir/requirements.txt，或设 APT_PYTHON）" >&2
  exit 3
}

WORK="$(mktemp -d "${TMPDIR:-/tmp}/apt-evals.XXXXXX")"
cleanup() { [ "$KEEP" = 1 ] || rm -rf "$WORK"; }
trap cleanup EXIT

SEED="$WORK/seed"
mkdir -p "$SEED"
bash "$INIT" "$SEED" --no-check >/dev/null 2>&1 || { echo "capability-evals: init 失败"; exit 1; }
bash "$INSTALL" "$SEED" --harness codebuddy --copy --profile full >/dev/null 2>&1 || { echo "capability-evals: install 失败"; exit 1; }

"$PY" - "$SEED" "$CHECK" "$WORK" <<'PYEVAL'
"""产物门能力评测：逐例播种「已知缺陷」的产物集，统计判定正确率 / 漏报 / 误报。"""
import os, shutil, subprocess, sys

seed, check, work = sys.argv[1:4]

FILES = {
    "spec":    "docs/pd/spec/spc089-checkout-2601181100-V1.md",
    "analyst": "docs/analyst/089-analysis-260118-1100-V1.md",
    "handoff": "docs/handoff/089-integration-260118-1100-V1.md",
}

BASE = {
    "spec":    "# 089 spec\n",
    "analyst": "# 089 调研报告\n",
}

# 产物/技能缺陷注入语料。2026-11-26 测试线移出后原测试用例产物语料退役；
# 2026-11-30 按「现存门真实判据」补回有区分度的负向用例，2026-12-01 随测试线目录
# 从 artifact_dirs 彻底移除，把缺目录语料从 docs/test/report 改指 docs/analyst。
#
# 重要边界：A6i 只做「角色 SKILL.md 是否提及某职责词」的文本门，并不读真实产物文件
# （DESIGN §3 的产物 schema 校验至今未实现，见 BACKLOG D1）。因此这里注入的是
# **门真正会判的结构缺陷**，不虚构「删产物字段会红」的假语料——那等于测量一个不存在的门。
# 语料（全部已验证对安装副本 SKILL.md 敏感）：
#   - missing_analyst_dir  A3 产物目录门（回归保留）
#   - role_missing_skill   A6f 角色必用技能门——安装副本删掉 apt-de 的必用声明必须红
#   - dm_no_merge_token    A6i 流程职责门——安装副本删掉 DM 正文的 merge_commit 提及必须红
#   - frontmatter_missing  A2 frontmatter 门——安装副本删掉 apt-de 的 description 必须红
#   - budget_exceeded      A3b 技能预算门——安装副本 apt-de SKILL.md 灌水超预算必须红
# 2026-12-03 补回产物字段缺陷语料（BACKLOG D1 第一步）：A12 真读产物文件，
#   - ticket_missing_fields  在副本 docs/dev/tickets/ 造一份缺判据/边界/依赖/验证的票必须红
# 刻意不注入 A1 版本/A6 两轴探测类缺陷：A1 优先读 $REPO 源树（副本注入看不见），
# A6 有「指向边界文档」的回退支路（只删 SKILL.md 探测行不会红）——两者都不适合做副本注入语料。
CASES = [
    ("good",                  {},                                               "PASS", [], []),
    ("missing_analyst_dir", {"del_report_dir": True},                          "FAIL",
     ["目录缺失 docs/analyst"], ["缺目录 docs/analyst"]),
    ("role_missing_skill",    {"patch_skill": ("apt-de", "必用声明删除")},       "FAIL",
     ["无「必用」声明行"], []),
    ("dm_no_merge_token",     {"patch_skill": ("apt-dm", "删 merge_commit 提及")}, "FAIL",
     ["GitLab 完成"], []),
    ("frontmatter_missing",   {"patch_skill": ("apt-de", "删 description")},     "FAIL",
     ["description 缺失或为空"], []),
    ("budget_exceeded",       {"patch_skill": ("apt-de", "灌水超预算")},        "FAIL",
     ["技能超预算 apt-de"], []),
    ("ticket_missing_fields", {"ticket_missing_fields": True},                  "FAIL",
     ["产物 schema"], []),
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
    if patch.get("del_report_dir"):
        shutil.rmtree(os.path.join(case_dir, "docs/analyst"), ignore_errors=True)
    if patch.get("ticket_missing_fields"):
        # A12 真读产物文件：造一份文件名合法但缺判据/边界/依赖/验证的票，必须被报出。
        d = os.path.join(case_dir, "docs/dev/tickets")
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "spc001.tck01-demo-2512010000-V1.md"), "w", encoding="utf-8") as fh:
            fh.write("目标：做一件事\n输入：需求\n状态：OPEN\n")
    # 注入安装副本内的技能正文缺陷（seed 是 --copy 安装，SKILL.md 是真实文件）。
    # 只改被本用例点名的角色，避免误伤其它门造成噪声。
    if patch.get("patch_skill"):
        role, how = patch["patch_skill"]
        for base in (".codebuddy/skills", ".agents/skills"):
            f = os.path.join(case_dir, base, role, "SKILL.md")
            if not os.path.exists(f):
                continue
            # copytree(symlinks=True) 后 .agents/skills 的副本可能仍是软链，指向源树 SKILL.md。
            # 直接 open(f,'w') 会写穿到源仓 — 必须先把软链换成 case_dir 内的实文件副本。
            if os.path.islink(f):
                src = os.path.realpath(f)
                os.unlink(f)
                shutil.copyfile(src, f)
            case_root = os.path.realpath(case_dir)
            if os.path.commonpath([os.path.realpath(f), case_root]) != case_root:
                continue  # 防御：绝不写 case_dir 之外的路径
            t = open(f, encoding="utf-8").read()
            if how == "必用声明删除":
                t = "\n".join(ln for ln in t.splitlines() if "必用" not in ln)
            elif how == "删 merge_commit 提及":
                t = t.replace("merge_commit", "COMMITREF")
            elif how == "删 description":
                t = "\n".join(
                    ("" if ln.startswith("description:") else ln)
                    for ln in t.splitlines())
            elif how == "灌水超预算":
                t = t + "\n" + ("<!-- padding 超预算测试 -->\n" * 400)
            open(f, "w", encoding="utf-8").write(t)


rows = []
INCONCLUSIVE_RC = (2, 3, 4)  # 门自身判不出（用法 / 缺依赖 / 内部错），不等于「判据失败」
for name, patch, want, defects, allow in CASES:
    case_dir = os.path.join(work, name)
    build(case_dir, patch)
    env = dict(os.environ)
    env["APT_SKILLS_DIR"] = os.path.join(case_dir, ".codebuddy/skills")
    env["APT_CHECK_ARTIFACTS"] = "1"
    proc = subprocess.run(["bash", check, "--verbose", case_dir],
                          capture_output=True, text=True, env=env, timeout=600)
    out = proc.stdout + proc.stderr
    rc = proc.returncode
    # 期望「门变红」的负向用例必须是以 rc=1 判定失败；门崩成 2/3/4 时它根本没评估缺陷，
    # 若也算 FAIL 会得到 recall=1.0 的假绿 —— 那正是本评测要抓的 INCONCLUSIVE 当 PASS。
    # 正向用例同样不接受 rc=2/3/4：那是门起不来，不是产物合规。
    got = "ERROR" if rc in INCONCLUSIVE_RC else ("PASS" if rc == 0 else "FAIL")
    fails = [l for l in out.splitlines() if l.startswith("FAIL")]
    missing = [d for d in defects if not any(d in l for l in fails)]
    unrelated = [l for l in fails
                 if not any(d in l for d in defects) and not any(a in l for a in allow)
                 and not any(d in l for d in defects + allow)]
    rows.append((name, want, got, missing, unrelated, rc))

print("== 能力评测（产物门漏报/误报）==")
ok_all = True
for name, want, got, missing, unrelated, rc in rows:
    ok = (got == want) and not missing
    ok_all = ok_all and ok
    extra = ""
    if got == "ERROR":
        extra = "  门未给出判定（rc=%d）" % rc
    elif unrelated and want == "PASS":
        extra = "  意外 FAIL %d 行" % len(unrelated)
        ok_all = False
    print("%-4s %-19s 期望=%-4s 实得=%-4s 漏报=%-14s%s"
          % ("PASS" if ok else "FAIL", name, want, got, ",".join(missing) or "-", extra))
    for line in unrelated[:2]:
        print("       意外 FAIL: " + line[:96])

total = len(rows)
hit = sum(1 for n, w, g, m, u, r in rows if g == w and not m)
fp = sum(len(u) for n, w, g, m, u, r in rows if w == "PASS")
err = [n for n, w, g, m, u, r in rows if g == "ERROR"]
print("---")
print("用例 %d 例：判定+漏报全对 %d/%d；正向用例意外 FAIL %d 行；门未判定 %d 例"
      % (total, hit, total, fp, len(err)))
if ok_all and fp == 0:
    print("CAPABILITY_PASS（recall=1.0，正向用例无意外 FAIL）")
    sys.exit(0)
if err:
    print("CAPABILITY_ERROR（门未给出判定：%s）—— 不计入漏报，也不算通过" % ", ".join(err))
    sys.exit(4)
print("CAPABILITY_FAIL")
sys.exit(1)
PYEVAL
rc=$?
[ "$KEEP" = 1 ] && echo "（工作目录保留：$WORK）"
exit "$rc"
