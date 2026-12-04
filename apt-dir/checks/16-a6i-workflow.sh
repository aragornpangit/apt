#!/usr/bin/env bash
# A6i 产品 / 调研链与工作区职责
# 切片自 check-apt.sh 707-840（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6i) 产品 / 调研链与工作区职责 =="
# 断言口径（2026-11-17 改）：原先用固定中文句子（如「不撰写最终调研报告」「起草 PRD」）
# 判定职责是否覆盖 —— 与契约头「不使用固定措辞作为内容正确性的断言」自相矛盾：
# 换个说法就假 FAIL，措辞对了也证明不了职责真的落到位。现改为两类结构断言：
#   ① 归属断言：契约 workflow_contract.artifact_owners 声明每个产物目录的唯一权威写者；
#      写者必须提到该目录，**其他角色不许提到**（提到 = 越权代写）。
#   ② 覆盖断言：契约 workflow_contract.flow_keywords 给同义关键词集合；
#      角色命中任一即算覆盖该职责，不锁定整句。
# 内容是否真正做对由评审与测试验证（见 team/09-check.md），机检只管结构事实。
A6I_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" "$MATRIX_YAML" "$APT_PROFILE" <<'PYFLOW'
import os, sys, yaml
skills_dir, contract_path, matrix_path, profile = sys.argv[1:5]
contract = yaml.safe_load(open(contract_path, encoding="utf-8"))
matrix = yaml.safe_load(open(matrix_path, encoding="utf-8"))
flow = contract.get("workflow_contract") or {}
# 按档裁剪（2026-12-02）：standard 不装 am/ae/pde，涉及这些角色的断言跳过；无档位 = 全量。
all_roles = set((contract.get("skills") or {}).keys())
installed = set(((contract.get("profiles") or {}).get(profile) or {}).get("roles") or []) if profile else all_roles
chain = {"apt-am", "apt-ae", "apt-pde"} <= installed

def text(role):
    path = os.path.join(skills_dir, role, "SKILL.md")
    try:
        return open(path, encoding="utf-8").read()
    except OSError:
        return ""

# 2026-11-26 用户裁定（DIR 373）：TM/TE 移出 APT，不再参与工作流覆盖判据。
roles = {r: text(r) for r in ("apt-dir", "apt-am", "apt-ae", "apt-pde", "apt-dm", "apt-de", "apt-reviewer")}
am, ae, director, pde, dm = (roles[k] for k in ("apt-am", "apt-ae", "apt-dir", "apt-pde", "apt-dm"))
research_dir = flow.get("research_dir", "")
proposal = flow.get("research_report_heading", "")
kw = flow.get("flow_keywords") or {}

def covered(body, key):
    """职责覆盖：命中 flow_keywords[key] 任一同义关键词即算覆盖。"""
    words = kw.get(key) or []
    return any(w in body for w in words)

checks = []

# ---- ① 归属断言：产物目录的唯一权威写者 ----
# 契约声明每个产物目录的唯一写者；写者必须在自己的 SKILL.md 里点名该目录
# （角色知道自己的产物落在哪，是可执行性的一部分）。
# **不**反向断言「其他角色不许提到该目录」—— 交接时引用上游产物路径是合法的
# （DIR 批 SPEC、DM 收 SPEC 路径），反向断言会把正常交接判成越权。
owners = flow.get("artifact_owners") or {}
for artifact, owner in owners.items():
    if owner not in installed:
        continue
    checks.append((
        "归属 %s→%s" % (artifact, owner),
        artifact in roles.get(owner, ""),
    ))
# 写者必须是契约登记的角色（数据一致性）。
# 2026-11-18 改：原实现拿 owner→artifact 算「重复写者」，等价于要求「一人只能拥有一个产物目录」，
# 旧测试线角色名下曾有 plan/case/report/tests/e2e 四个目录，该断言会假 FAIL。
# 现在断言真正的不变量：写者已登记、且同一产物不在两处重复声明（dict 键天然唯一，故只查登记）。
registered = set((contract.get("skills") or {}).keys())
for artifact, owner in owners.items():
    checks.append(("写者已登记 %s" % artifact, owner in registered))

# ---- ② 覆盖断言：职责关键词 ----
checks += [
    ("PRD 责任", flow.get("prd_owner") == "apt-dir" and "PRD" in director),
    ("SPEC 审批", flow.get("spec_approver") == "apt-dir" and covered(director, "approve") and "apt-dm" in director),
    ("DM 输入", covered(dm, "approved_input") and "SPEC" in dm),
    ("Worktree 归 DM", flow.get("worktree_creator") == "apt-dm" and "worktree.sh" in dm),
    ("GitLab 完成", flow.get("git_remote") == "gitlab" and "gitlab" in dm.lower()
     and "`DONE`" in dm and "merge_commit" in dm and "review_commit" in dm),
]
# 调研/SPEC 链的断言只在装了 am/ae/pde 的档（full）执行；standard 档按档裁剪。
if chain:
    checks += [
        ("研究目录", research_dir == "docs/analyst" and research_dir in am),
        ("AE 并行", flow.get("research_parallel_agents") == "apt-ae" and "apt-ae" in am and covered(am, "parallel")),
        ("Proposal", proposal == "Proposal" and proposal in am and proposal in pde),
        # AE 只产出证据件，不写最终调研报告：报告目录与 Proposal 不该由 AE 认领
        ("AE 不代写报告", research_dir not in ae and ("AM" in ae or "DM" in ae)),
        ("SPEC 输入", flow.get("spec_owner") == "apt-pde" and "PRD" in pde and "to-spec" in pde and proposal in pde),
    ]
else:
    checks.append(("调研/SPEC 链按档裁剪", True))
approve_ok = flow.get("prd_approver") == "user" and covered(director, "user_approval")
if "apt-pde" in installed:
    approve_ok = approve_ok and covered(pde, "user_approval")
checks.append(("PRD 用户批准", approve_ok))
for op in ("merge", "push", "rollback", "release"):
    checks.append(("%s 仅归 DM" % op, flow.get(op + "_owner") == "apt-dm"))
android = ((contract.get("third_party_skills") or {}).get("conditional_skills") or {}).get("android_project") or {}
# Android 前置要求允许两种载体：角色 SKILL.md 里写全，或指向 team/00-runtime-boundary.md 且那份文档
# 里写全（2026-11-25 收敛：六份复述已漂移，细则统一到边界文档第 4 节）。
_boundary = open(os.path.join(skills_dir, "apt-dir", "team", "00-runtime-boundary.md"), encoding="utf-8").read() if os.path.isfile(os.path.join(skills_dir, "apt-dir", "team", "00-runtime-boundary.md")) else ""
for role in android.get("roles") or []:
    body = roles.get(role, "")
    own = all(t in body for t in ("android-cli", "Android skills", "platform-tools"))
    via = "00-runtime-boundary.md" in body and all(
        t in _boundary for t in ("android-cli", "Android skills", "platform-tools"))
    checks.append(("Android 条件依赖 %s" % role, own or via))
artifact_dirs = matrix.get("artifact_dirs") or []
checks.append(("默认产物目录", all(
    path in artifact_dirs
    for path in (research_dir, "docs/pd/prd", "docs/pd/spec",
                 "docs/dev/tickets")
)))
# 文档命名单一来源（2026-12-04）：契约 naming_contract 与 team/04-naming.md 必须同时覆盖，
# 且调研是需求级（{seq}.ana{NN} 落 docs/analyst/，AM 单写），不再有工单级调研目录。
naming = contract.get("naming_contract") or {}
_naming_path = os.path.join(os.path.dirname(contract_path), "team", "04-naming.md")
naming_doc = open(_naming_path, encoding="utf-8").read() if os.path.isfile(_naming_path) else ""
for key in ("prd{seq}-", "{seq}.spc-", "{seq}.tck{NN}-", "{seq}.ana{NN}-",
            "{seq}.ac{NN}", "{YYMMDD}T{HHMM}"):
    checks.append(("命名文档 %s" % key, key in naming_doc))
checks.append(("命名契约 需求级调研", (
    naming.get("research") == "{seq}.ana{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.md"
    and (naming.get("dirs") or {}).get("research") == "docs/analyst"
    and flow.get("research_dir") == "docs/analyst"
    and ("apt-am" not in installed or "{seq}.ana{NN}" in am)
)))
# 测试线（及其 docs/test 产物目录）已于 2026-11-26 整体移出 APT，不再做结构断言。
if flow.get("hardware_exit_required_after_test"):
    discipline = open(os.path.join(os.path.dirname(contract_path), "team", "07-discipline.md"), encoding="utf-8").read()
    implementer = roles["apt-de"]
    reviewer = roles["apt-reviewer"]
    checks.append(("硬件测试退出", all(
        covered(body, key)
        for body, key in (
            (discipline, "test_exit"),
            (implementer, "test_exit"),
            (dm, "test_exit"),
            (reviewer, "no_pass_without_evidence"),
        )
    )))

# ---- ②b 派发权限（2026-11-28）：开发线派发权只属 DM，DIR 不得直派 ----
# 起因：harness 主会话（pi --approve / claude / codebuddy）对被派发角色没有引擎级调用白名单 ——
# 只要 `.pi/agents/apt-de.md` 之类命名 agent 存在，DIR 就能 subagent 直派；契约无可机读派发矩阵，
# 门也没有这条断言 ⇒ 越权不会被发现（2026-11-28 实测：herdr 里 DIR pane 直接派了 apt-de）。
# 结构断言，不锁整句：只要求「禁令词 + 两个开发线被派发角色名 + 归属角色」同时出现。
team_md_path = os.path.join(os.path.dirname(contract_path), "team.md")
try:
    team_md = open(team_md_path, encoding="utf-8").read()
except OSError:
    team_md = ""
dir_ban = covered(director, "no_direct_dispatch") and all(t in director for t in ("apt-de", "apt-reviewer", "apt-dm"))
team_ban = covered(team_md, "no_direct_dispatch") and all(t in team_md for t in ("apt-de", "apt-reviewer", "apt-dm"))
dm_owns_dev = all(t in dm for t in ("apt-de", "apt-reviewer", "派发"))
checks += [
    ("DIR 不得直派开发线", dir_ban),
    ("团队规范写明开发线派发权", team_ban),
    ("DM 承接开发线派发", dm_owns_dev),
]

# ---- ③ 调研渠道扫描与可复用分档（2026-11-18） ----
# 需求调研不止 GitHub：渠道清单是数据（契约 `research_channels`），这里逐 channel 断言
# token 出现在 AM 正文（AM 负责把契约声明的渠道全部拆给 AE），并断言 AE 承接执行与留痕职责；
# 「现成可用 / 接近可借鉴 / 仅思路」三档由 AM 复核后给出，纳入覆盖断言。
# 走关键词集合与 token 精确匹配，不锁定整句 —— 措辞可变，渠道与分档不可省。
if chain:
    chans = flow.get("research_channels") or []
    checks.append(("调研渠道已声明", bool(flow.get("research_channels_required")) and len(chans) >= 6))
    for ch in chans:
        if not isinstance(ch, dict):
            checks.append(("调研渠道条目非法", False)); continue
        tok = ch.get("token") or ""
        checks.append(("渠道 %s" % (ch.get("name") or "?"), bool(tok) and tok in am))
    checks.append(("AE 执行渠道扫描", "渠道" in ae and ("留痕" in ae or "检索式" in ae)))
# ---- ③b 推送远端策略（2026-11-22 用户裁定：只推项目远程 GitLab）----
# 数据在 workflow_contract.push_policy；DM 正文必须与之一致（避免 agent 自行新增远端）。
pp = flow.get("push_policy") or {}
checks.append(("推送远端策略已声明", pp.get("remotes") == ["gitlab"] and pp.get("authority") == "apt-dm"))
checks.append(("DM 正文写明只推 GitLab", "GitLab" in dm))
# ---- ③c 第 15 步=再循环（2026-11-22 用户补）：契约声明闭环 + 工作流文档写明 ----
fl = flow.get("flow_loop") or {}
checks.append(("闭环已声明", bool(fl.get("on_missing_coverage")) and bool(fl.get("on_new_requirement"))))
try:
    wf = open(os.path.join(os.path.dirname(contract_path), "team", "06-workflow.md"), encoding="utf-8").read()
except OSError:
    wf = ""
checks.append(("工作流文档写明循环", "循环" in wf or "回到第 1 步" in wf))
if chain:
    for tier in (kw.get("reuse_tiers") or []):
        checks.append(("可复用分档 %s" % tier, tier in am))

for name, passed in checks:
    print(("OK" if passed else "FAIL") + "\t" + name)
PYFLOW
)"
[ -n "$A6I_OUT" ] || { bad "A6i 检查未产出结果（Python 解析段异常/契约损坏）"; exit "$fail"; }
a6i_fail=0
while IFS=$'\t' read -r st what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK) ok "流程 $what" ;;
    FAIL) bad "流程 $what"; a6i_fail=1 ;;
  esac
done <<< "$A6I_OUT"
[ "$a6i_fail" = 0 ] || fail=1

exit "$fail"
