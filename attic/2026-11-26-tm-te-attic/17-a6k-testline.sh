#!/usr/bin/env bash
# A6k 测试线：契约 / 命名 / 闭环 / 权限
# 切片自 check-apt.sh 841-1083（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6k) 测试线：契约 / 命名 / 闭环 / 权限边界（硬 FAIL） =="
# 测试线（tm/te）只产证据不产裁决，所以机检只断言**结构事实**：
#   k1 契约完整性：设计/执行/发起/派发人齐备，gate 取值合法且默认 advisory，flake 重跑≥ 1；
#   k2 角色关键词：从契约 test_contract.keywords 读集合，tm/te 各命中就算覆盖（不锁整句）；
#   k3 提交权与回报线用**正向事实**断言（tm 必须点名 apt-dm、te 必须点名 apt-tm），
#      不用 “不得出现 merge_commit” 这种负向子串 —— 禁止句本身就会命中（A6f 已踩过这个坑）；
#   k4 文件名：仅 cross-tickets/cross-spec；tests/e2e 只是通用代码目录；
#   k5 闭环：计划含用例、报告回指计划与 SHA；逐 tier 校验 SPEC/PRD 来源和 cross-spec 真实 SPEC 集；
#      integration handoff 校验命名、READY、完整 SHA 与必需字段。
#   目录不存在则 SKIP（未启用测试线的项目不被这条拖红）。
A6K_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" "$ROOT" <<'PYTK'
import os, re, sys, yaml
skills_dir, contract_path, root = sys.argv[1:4]
c = yaml.safe_load(open(contract_path, encoding="utf-8"))
flow = c.get("workflow_contract") or {}
tc = flow.get("test_contract") or {}
gate = tc.get("gate") or {}
execution = tc.get("execution") or {}
naming = tc.get("naming") or {}
tier_values = naming.get("tier_values") or ["cross-tickets", "cross-spec"]
rows = []
def emit(st, name):
    rows.append("%s\t%s" % (st, name))

def body(role):
    try:
        return open(os.path.join(skills_dir, role, "SKILL.md"), encoding="utf-8").read()
    except OSError:
        return ""

# ---- k1 契约完整性 ----
emit("OK" if tc.get("design_owner") and tc.get("exec_owner") else "FAIL", "契约 测试线角色")
line_dispatcher = tc.get("line_dispatcher") or tc.get("dispatcher")
emit("OK" if line_dispatcher == "apt-dir" else "FAIL", "契约 测试线发起人 DIR")
emit("OK" if tc.get("te_dispatcher") == "apt-tm" else "FAIL", "契约 TE 派发人 TM")
emit("OK" if ((c.get("skills") or {}).get("apt-tm") or {}).get("kind") == "pane" else "FAIL",
     "契约 apt-tm 为 pane（要派 TE，不能是 subagent）")
emit("OK" if gate.get("judge") == "apt-dm" else "FAIL", "契约 裁决人为 DM")
emit("OK" if gate.get("default") in (gate.get("allowed") or []) else "FAIL", "契约 门禁取值范围")
emit("OK" if gate.get("default") == "advisory" else "FAIL", "契约 默认 advisory")
emit("OK" if int((execution.get("flaky") or {}).get("retries") or 0) >= 1 else "FAIL", "契约 flake 重跑次数")
tiers = tc.get("tiers") or {}
emit("OK" if set(tiers) == {"cross-tickets", "cross-spec"} and set(tier_values) == set(tiers) else "FAIL",
     "契约 仅 cross-tickets/cross-spec")
emit("OK" if (tiers.get("cross-tickets") or {}).get("derived_from") == "spec"
     and (tiers.get("cross-spec") or {}).get("derived_from") == "prd" else "FAIL", "契约 tier 来源")
emit("OK" if tc.get("default_tier") == "cross-tickets" else "FAIL", "契约 默认 cross-tickets")
# 旁路（2026-11-26 用户裁定）：测试线不在工作流主链，唯一入口是用户显式点名
emit("OK" if tc.get("in_main_flow") is False and tc.get("entry") == "user_explicit_only" else "FAIL",
     "契约 测试线为旁路（in_main_flow:false / entry:user_explicit_only）")
workflow_doc = ""
try:
    workflow_doc = open(os.path.join(os.path.dirname(contract_path), "team", "06-workflow.md"), encoding="utf-8").read()
except OSError:
    pass
emit("OK" if "不在工作流主链" in workflow_doc else "FAIL",
     "工作流主链已把测试线标为旁路")
emit("OK" if "gitlab-issue.sh" in body("apt-dm") and "gitlab_issue" in body("apt-dm") else "FAIL",
     "DM 正文点名 GitLab issue 载体")
emit("OK" if "glab" in body("apt-de") and "不碰" in body("apt-de") else "FAIL",
     "DE 正文声明不碰 GitLab（issue 状态归 DM）")
handoff = tc.get("integration_handoff") or {}
emit("OK" if handoff.get("writer") == "apt-dm" and handoff.get("reader") == "apt-tm"
     and handoff.get("dispatcher") == "apt-dir" and handoff.get("direct_dm_tm_allowed") is False else "FAIL",
     "契约 integration handoff 单线")
emit("OK" if handoff.get("atomic_write") is True and handoff.get("ready_status") == "READY"
     and set(handoff.get("required_fields") or []) >= {"seq", "spec_version", "status", "merge_commit"} else "FAIL",
     "契约 handoff 原子 READY 字段")
emit("OK" if execution.get("worktree") == "per_te" and execution.get("worktree_creator") == "apt-tm"
     and execution.get("base") == "merge_commit" and execution.get("lifecycle") == "serial"
     and execution.get("evidence_root") == "main_tree" else "FAIL", "契约 每 TE worktree 生命周期")

# ---- k2 + k3 角色正文 ----
kw = tc.get("keywords") or {}
for role in (tc.get("design_owner"), tc.get("exec_owner")):
    t = body(role or "")
    if not t:
        emit("FAIL", "角色 %s 缺 SKILL.md" % role); continue
    for key, words in kw.items():
        emit("OK" if any(w in t for w in (words or [])) else "FAIL",
             "角色 %s 覆盖 %s" % (role, key))
    permit = {"apt-tm": "apt-dm", "apt-te": "apt-tm"}.get(role)
    if permit:
        emit("OK" if permit in t else "FAIL", "角色 %s 点名 %s（权限/回报线）" % (role, permit))
emit("OK" if tc.get("design_owner") in body(tc.get("exec_owner") or "") else "FAIL",
     "te 只向 tm 回报")

# ---- k4 + k5 文件系统（仅当项目真的建了测试目录）----
tier_kinds = set(naming.get("tier_kinds") or ["tp", "tr"])
tier_alt = "|".join(re.escape(x) for x in tier_values)
TIER_RE = re.compile(
    r"^\d{2,}\.(tp|tr)\d{2}-(%s)-[^-\s./]+(?:-[^-\s./]+)*-\d{6}-\d{4}-V\d+\.md$" % tier_alt
)
CASE_RE = re.compile(r"^\d{2,}\.tc\d{2}-[^-\s./]+(?:-[^-\s./]+)*-\d{6}-\d{4}-V\d+\.md$")
CODE_RE = re.compile(r"\d{2,}\.tc\d{2}")
case_list_in_plan = tc.get("case_list_in_plan", True)
case_dir_optional = tc.get("case_dir_optional", True)
report_cases_from_plan = tc.get("report_cases_from_plan", True)
test_root = os.path.join(root, "docs", "test")
if not os.path.isdir(test_root):
    emit("SKIP", "无 docs/test（未启用测试线）")
else:
    ids_by_kind, bad = {}, []
    plan_dir = os.path.join(test_root, "plan")
    report_dir = os.path.join(test_root, "report")
    case_dir = os.path.join(test_root, "case")

    # 计划与报告是必需目录；case 目录可选（用例清单在计划内）。
    for kind_dir, kind in (("plan", "tp"), ("report", "tr")):
        d = os.path.join(test_root, kind_dir)
        if not os.path.isdir(d):
            emit("FAIL", "缺目录 docs/test/%s" % kind_dir); continue
        for fn in sorted(os.listdir(d)):
            if not fn.endswith(".md") or fn == "quarantine.md":
                continue
            m = (TIER_RE if kind in tier_kinds else CASE_RE).match(fn)
            if not m:
                bad.append("docs/test/%s/%s" % (kind_dir, fn)); continue
            ids_by_kind.setdefault(kind, []).append(fn.split("-")[0])

    if os.path.isdir(case_dir):
        for fn in sorted(os.listdir(case_dir)):
            if not fn.endswith(".md") or fn == "quarantine.md":
                continue
            if not CASE_RE.match(fn):
                bad.append("docs/test/case/%s" % fn); continue
            ids_by_kind.setdefault("tc", []).append(fn.split("-")[0])
    elif case_dir_optional:
        emit("OK", "docs/test/case 可选（用例清单在计划内）")
    else:
        emit("FAIL", "缺目录 docs/test/case")
    emit("FAIL" if bad else "OK", "文件名 %s" % (",".join(bad) if bad else "全部合规"))

    def read_md(d):
        out = {}
        if not os.path.isdir(d):
            return out
        for fn in sorted(os.listdir(d)):
            if not fn.endswith(".md") or fn == "quarantine.md":
                continue
            try:
                out[fn] = open(os.path.join(d, fn), encoding="utf-8").read()
            except OSError:
                pass
        return out

    plans = read_md(plan_dir)
    reports = read_md(report_dir)
    plan_tc, report_tc = set(), set()
    no_cases = []
    for fn, txt in plans.items():
        if not TIER_RE.match(fn) or ".tp" not in fn:
            continue
        ids = set(re.findall(r"\b\d{2,}\.tc\d{2}\b", txt))
        if not ids:
            no_cases.append(fn)
        plan_tc |= ids
    for fn, txt in reports.items():
        if not TIER_RE.match(fn) or ".tr" not in fn:
            continue
        report_tc |= set(re.findall(r"\b\d{2,}\.tc\d{2}\b", txt))
    if case_list_in_plan:
        emit("FAIL" if no_cases else "OK",
             "计划含用例清单 %s" % (",".join(no_cases) if no_cases else "均含 tc id"))
    else:
        emit("SKIP", "契约 case_list_in_plan=false，跳过计划用例清单")

    case_tc = set(ids_by_kind.get("tc") or [])
    blob = "\n".join(list(plans.values()) + list(reports.values()))
    missing = [i for i in sorted(case_tc) if i not in blob]
    emit("FAIL" if missing else "OK",
         "用例引用闭环 %s" % (",".join(missing) if missing else "全部被引用"))
    if report_cases_from_plan:
        orphan = [i for i in sorted(report_tc) if i not in plan_tc]
        emit("FAIL" if orphan else "OK",
             "报告用例回指计划 %s" % (",".join(orphan) if orphan else "全部在计划内"))
    else:
        emit("SKIP", "契约 report_cases_from_plan=false，跳过报告回指")

    noref = []
    for fn, txt in reports.items():
        if not TIER_RE.match(fn) or ".tr" not in fn:
            continue
        if not re.search(r"\b(?:[0-9a-f]{40}|(?=[0-9a-f]*[a-f])[0-9a-f]{7,39})\b", txt):
            noref.append(fn)
    emit("FAIL" if noref else "OK",
         "报告实跑 ref %s" % (",".join(noref) if noref else "均含 SHA"))

    # 逐 tier 校验派生源：cross-tickets=同号 SPEC；cross-spec=PRD 链号 + 至少两个真实 SPEC。
    spec_dir = os.path.join(root, "docs", "pd", "spec")
    prd_dir = os.path.join(root, "docs", "pd", "prd")
    spec_files = sorted(os.listdir(spec_dir)) if os.path.isdir(spec_dir) else []
    prd_files = sorted(os.listdir(prd_dir)) if os.path.isdir(prd_dir) else []
    spec_seqs = {x.split("-", 1)[0] for x in spec_files if re.match(r"^\d{2,}-spec-", x)}
    nosrc, badrefs = [], []
    for fn, txt in plans.items():
        m = TIER_RE.match(fn)
        if not m or ".tp" not in fn:
            continue
        seq, tier = fn.split(".", 1)[0], m.group(2)
        if tier == "cross-tickets":
            if not any(x.startswith(seq + "-spec-") for x in spec_files): nosrc.append(fn)
        elif tier == "cross-spec":
            if not any(x.startswith(seq + "-prd-") for x in prd_files): nosrc.append(fn)
            refs = set(re.findall(r"\b(\d{2,})-spec-[-\w]+", txt))
            refs |= set(re.findall(r"\bSPEC[- #:](\d{2,})\b", txt, re.I))
            minimum = int((tiers.get("cross-spec") or {}).get("min_spec_refs") or 2)
            if len(refs & spec_seqs) < minimum: badrefs.append(fn)
    emit("FAIL" if nosrc else "OK",
         "计划派生源 %s" % (",".join(nosrc) if nosrc else "逐 tier 来源正确"))
    emit("FAIL" if badrefs else "OK",
         "cross-spec 真实 SPEC 引用 %s" % (",".join(badrefs) if badrefs else "均满足最少引用数"))

    handoff_dir = os.path.join(root, handoff.get("dir") or "docs/handoff")
    bad_handoff = []
    if os.path.isdir(handoff_dir):
        pattern = re.compile(r"^\d{2,}-integration-\d{6}-\d{4}-V\d+\.md$")
        for fn in sorted(os.listdir(handoff_dir)):
            if "integration" not in fn or not fn.endswith(".md"): continue
            if not pattern.match(fn): bad_handoff.append(fn); continue
            try:
                raw = open(os.path.join(handoff_dir, fn), encoding="utf-8").read()
                m = re.match(r"^---\s*\n(.*?)\n---", raw, re.S)
                data = yaml.safe_load(m.group(1)) if m else None
            except Exception:
                data = None
            if not isinstance(data, dict): bad_handoff.append(fn); continue
            if not set(handoff.get("required_fields") or []) <= set(data): bad_handoff.append(fn); continue
            if data.get("status") != handoff.get("ready_status"): bad_handoff.append(fn); continue
            if not re.fullmatch(r"[0-9a-f]{40}", str(data.get("merge_commit") or "")): bad_handoff.append(fn)
    emit("FAIL" if bad_handoff else "OK",
         "integration handoff %s" % (",".join(bad_handoff) if bad_handoff else "命名/READY/SHA 合规"))

    code_dir = os.path.join(root, tc.get("code_dir") or "tests/e2e")
    if os.path.isdir(code_dir):
        files = [f for f in sorted(os.listdir(code_dir)) if not f.startswith(".")]
        badc = [f for f in files if not CODE_RE.search(f)]
        if files:
            emit("FAIL" if badc else "OK",
                 "用例代码命名 %s" % (",".join(badc) if badc else "均含用例 id"))

for r in rows:
    print(r)
PYTK
)"
a6k_fail=0
while IFS=$'\t' read -r st what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK) ok "测试线 $what" ;;
    FAIL) bad "测试线 $what"; a6k_fail=1 ;;
    SKIP) echo "SKIP 测试线 $what" ;;
  esac
done <<< "$A6K_OUT"
[ "$a6k_fail" = 0 ] || fail=1

exit "$fail"
