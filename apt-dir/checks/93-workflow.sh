#!/usr/bin/env bash
# workflow 模块：A6i/A11/A12 三项工作流门物理合并（W3）。
# 每段包函数、段内判据一律用 return；_lib.sh 只在模块头 source 一次。
source "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"
echo
a6i_check() {
echo "== A6i) 产品 / 调研链与工作区职责 =="
# 断言口径（2026-11-17 改）：原先用固定中文句子（如「不撰写最终调研报告」「起草需求正文」）
# 判定职责是否覆盖 —— 与契约头「不使用固定措辞作为内容正确性的断言」自相矛盾：
# 换个说法就假 FAIL，措辞对了也证明不了职责真的落到位。现改为两类结构断言：
#   ① 归属断言：契约 workflow_contract.artifact_owners 声明每个产物目录的唯一权威写者；
#      写者必须提到该目录，**其他角色不许提到**（提到 = 越权代写）。
#   ② 覆盖断言：契约 workflow_contract.flow_keywords 给同义关键词集合；
#      角色命中任一即算覆盖该职责，不锁定整句。
# 内容是否真正做对由评审与测试验证（见 team/09-check.md），机检只管结构事实。
A6I_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" "$MATRIX_YAML" "$APT_PROFILE" <<'PYFLOW'
import os, re, sys, yaml
skills_dir, contract_path, matrix_path, profile = sys.argv[1:5]
contract = yaml.safe_load(open(contract_path, encoding="utf-8"))
matrix = yaml.safe_load(open(matrix_path, encoding="utf-8"))
flow = contract.get("workflow_contract") or {}
# 按实际安装清单裁剪（2026-12-06）：显式组合 > profile 默认 roles；无清单/档位 = 全量。
all_roles = set((contract.get("skills") or {}).keys())
explicit = os.environ.get("APT_ROLES", "").split()
installed = set(explicit) if explicit else (
    set(((contract.get("profiles") or {}).get(profile) or {}).get("roles") or [])
    if profile else all_roles
)
chain = {"apt-am", "apt-ae", "apt-pde"} <= installed

def text(role):
    path = os.path.join(skills_dir, role, "SKILL.md")
    try:
        return open(path, encoding="utf-8").read()
    except OSError:
        return ""

# 2026-11-26：TM 移出；2026-12-05：TE 恢复为 testplan 执行者；Full 内置，Standard 可经 te/device add-on 获得。
roles = {r: text(r) for r in ("apt-dir", "apt-am", "apt-ae", "apt-pde", "apt-dm",
                              "apt-de", "apt-reviewer", "apt-tl", "apt-te")}
am, ae, director, pde, dm = (roles[k] for k in ("apt-am", "apt-ae", "apt-dir", "apt-pde", "apt-dm"))
research_dir = flow.get("research_dir", "")
proposal = flow.get("research_report_heading", "")
kw = flow.get("flow_keywords") or {}

def covered(body, key):
    """职责覆盖：命中 flow_keywords[key] 任一同义关键词即算覆盖。"""
    words = kw.get(key) or []
    return any(w in body for w in words)

def execution_dispatcher_ok(c, body):
    """TE 派发者结构判定：契约 test_execution.dispatcher 必须指 TL，
    TE 正文点名 TL 为派发者；正文若把 DM 写成派发者（关键词集合命中）即矛盾。
    """
    ex = (c.get("workflow_contract") or {}).get("test_execution") or {}
    dm_as_dispatcher = any(phrase in body for phrase in kw.get("dm_as_dispatcher") or [])
    return ex.get("dispatcher") == "apt-tl" and "apt-tl" in body and not dm_as_dispatcher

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
    ("AC 责任", flow.get("acceptance_criteria_owner") == "apt-dir" and "{seq}.ac" in director),
    ("AC 前置确认", flow.get("acceptance_criteria_owner") == "apt-dir"
     and flow.get("acceptance_criteria_approver") == "user"
     and "docs/pd/acceptance" in director),
    ("SPEC 审批", flow.get("spec_approver") == "apt-dir" and covered(director, "approve") and "apt-dm" in director),
    # DIR 批准 readiness（2026-12-06）：契约 verification_readiness.approver 与 A14 门的
    # `approved_by 必须是 apt-dir` 都把批准权给了 DIR，而 DIR 的 SKILL.md 一度全文没有
    # readiness 字样 —— 文档补了、机检没补，改回去也没人发现。两条断言：
    # ① 契约两处对批准者的说法一致（workflow_contract 的摘要字段不得与正典段漂移）；
    # ② DIR 正文覆盖该职责（关键词集合，不锁整句），派发侧另由下面的「DIR 派 tl」守。
    ("readiness 批准者一致",
     (contract.get("verification_readiness") or {}).get("approver") == "apt-dir"
     and flow.get("verification_readiness_approver")
     == (contract.get("verification_readiness") or {}).get("approver")),
    ("DIR 批准 readiness", covered(director, "readiness_approval") and covered(director, "approve")),
    # 票号发号权（2026-12-06 用户裁定：票号归 DM）：发号是机械自增，不是审批 ——
    # 谁拥有 tickets 目录谁发号。BCR/PRD-016 把发号上收给 AM，与 artifact_owners 直接打架，
    # 而 send-msg 禁止 AM↔DM 直连 ⇒ 只能手写落盘绕过 .seq 锁 ⇒ 6 天 29 组撞号。
    # 断言三件事：契约字段与目录归属一致、DM 正文覆盖发号职责、AM 正文不得认领发号。
    ("票号发号权与目录归属一致",
     flow.get("ticket_number_authority") == "apt-dm"
     and owners.get("docs/dev/tickets") == flow.get("ticket_number_authority")),
    ("DM 覆盖票号发号", covered(dm, "ticket_numbering")),
    ("AM 不认领票号发号", not covered(am, "ticket_numbering")),
    ("DM 输入", covered(dm, "approved_input") and "SPEC" in dm),
    ("Worktree 归 DM", flow.get("worktree_creator") == "apt-dm" and "worktree.sh" in dm),
    ("GitLab 完成", flow.get("git_remote") == "gitlab" and "gitlab" in dm.lower()
     and "`DONE`" in dm and "merge_commit" in dm and "review_commit" in dm),
]
# 调研/SPEC 链的断言只在装了 am/ae/pde 的档（full）执行；standard 档按档裁剪。
if chain:
    checks += [
        ("研究目录", research_dir == "docs/analysisDpt" and research_dir in am),
        ("AE 并行", flow.get("research_parallel_agents") == "apt-ae" and "apt-ae" in am and covered(am, "parallel")),
        ("Proposal", proposal == "Proposal" and proposal in am and proposal in pde),
        # AE 只产出证据件，不写最终调研报告：报告目录与 Proposal 不该由 AE 认领
        ("AE 不代写报告", research_dir not in ae and ("AM" in ae or "DM" in ae)),
        ("SPEC 输入", flow.get("spec_owner") == "apt-pde" and "AC" in pde
         and "acceptance_criteria" in pde and "to-spec" in pde and proposal in pde),
    ]
else:
    checks.append(("调研/SPEC 链按档裁剪", True))
approve_ok = flow.get("acceptance_criteria_approver") == "user" and covered(director, "user_approval")
if "apt-pde" in installed:
    approve_ok = approve_ok and covered(pde, "user_approval")
checks.append(("AC 用户批准", approve_ok))
# 档位单一（B2b）：TL 不单独成档，只随 device 轨。
# 第二半必须同时查旧键：只查 `tl` 会漏掉 `profile_addons.testleader` 复活这条
# （B2b 要求的第二条负控），而 TL 的软轨装法恰是从旧键名回来的。
_addons = contract.get("profile_addons") or {}
checks.append(("档位单一_TL仅随device",
               not any(k in _addons for k in ("tl", "testleader"))
               and any("apt-tl" in str(x) for x in (_addons.get("device") or []))))
for op in ("merge", "push", "rollback", "release"):
    checks.append(("%s 仅归 DM" % op, flow.get(op + "_owner") == "apt-dm"))
android = ((contract.get("third_party_skills") or {}).get("conditional_skills") or {}).get("android_project") or {}
# Android 前置要求允许两种载体：角色 SKILL.md 里写全，或指向 team/00-runtime-boundary.md 且那份文档
# 里写全（细则统一到边界文档第 4 节，避免多份复述漂移）。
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
    for path in (research_dir, "docs/pd/acceptance", "docs/pd/spec",
                 "docs/dev/tickets", "docs/dev/changes", "docs/dev/evidence",
                 "docs/test/plan", "docs/test/report")
)))
# 文档命名单一来源（2026-12-04）：契约 naming_contract 与 team/04-naming.md 必须同时覆盖，
# 且调研是需求级（{seq}.ana{NN} 落 docs/analysisDpt/，AM 单写），不再有工单级调研目录。
naming = contract.get("naming_contract") or {}
_naming_path = os.path.join(os.path.dirname(contract_path), "team", "04-naming.md")
naming_doc = open(_naming_path, encoding="utf-8").read() if os.path.isfile(_naming_path) else ""
for key in ("{seq}.acc-", "{seq}.spc-", "{seq}.tck{NN}-", "{seq}.ana{NN}-",
            "{seq}.tp{NN}", "{seq}.chg{NN}-", "{seq}.ac{NN}", "{YYMMDD}T{HHMM}"):
    checks.append(("命名文档 %s" % key, key in naming_doc))
checks.append(("命名契约 需求级调研", (
    naming.get("research") == "{seq}.ana{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.md"
    and (naming.get("dirs") or {}).get("research") == "docs/analysisDpt"
    and flow.get("research_dir") == "docs/analysisDpt"
    and ("apt-am" not in installed or "{seq}.ana{NN}" in am)
)))
# 测试线产物 2026-12-07 随 TL 常驻恢复：计划/报告归 apt-tl，TE 仍只写 docs/dev/evidence/。
# 用例不再是独立产物（用户同日裁定）——用例表并入计划正文，`tc` 保留段退役，
# 故这里同时断言 `test_case` 已从 dirs 消失，防止旧命名悄悄回流。
checks.append(("命名文档 docs/test", (
    "{seq}.tp{NN}" in naming_doc and "{seq}.tr{NN}" in naming_doc
    and (naming.get("dirs") or {}).get("test_plan") == "docs/test/plan"
    and (naming.get("dirs") or {}).get("test_report") == "docs/test/report"
    and "test_case" not in (naming.get("dirs") or {})
    and (owners.get("docs/test/report") or "") == "apt-tl"
)))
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
# 2026-12-07 用户裁定（最终）「测试线整条归产品侧」：DIR 派 TL、TL 派 TE；
# DM 只派 {de, reviewer}。这与历史锚点一致（fa2dc46^ 的 test_contract.line_dispatcher: apt-dir）。
# DIR 的禁令因此不能再把 apt-tl 列进去 —— 它现在正是 DIR 的合法派发对象。
dir_forbidden = ["apt-de", "apt-reviewer", "apt-dm", "apt-te"]
dir_ban = covered(director, "no_direct_dispatch") and all(t in director for t in dir_forbidden)
team_ban = covered(team_md, "no_direct_dispatch") and all(t in team_md for t in dir_forbidden)
dm_dispatch_roles = ["apt-de", "apt-reviewer"]
dm_owns_dev = all(t in dm for t in [*dm_dispatch_roles, "派发"])
# DIR 必须认 TL 为派发对象：断言 DIR 正文与团队规范都点名 apt-tl 属 DIR 侧。
dir_owns_tl = "apt-tl" in director
# DM 正文提到 TL 是必要的（要写清不派 TL）；用契约关键词集合判禁令，不锁「DM 不派」整句。
dm_not_tl = "apt-tl" in dm and covered(dm, "no_direct_dispatch_dm")
checks += [
    ("DIR 不得直派开发线", dir_ban),
    ("团队规范写明开发线派发权", team_ban),
    ("DM 承接开发线派发", dm_owns_dev),
    ("DIR 派 tl", dir_owns_tl),
    ("DM 不派 tl", dm_not_tl),
]
if "apt-tl" in installed:
    tl = roles["apt-tl"]
    checks += [
        ("tl DE 派工前规划", covered(tl, "verification_before_dispatch") and "DE" in tl),
        ("tl 不判 testplan 结果", covered(tl, "no_testplan_verdict")),
        # 结构判定：契约 verification_readiness.dispatcher 指 DIR，TL 正文点名 DIR 为派发者；
        # 原固定句子「由 `apt-dm` 指派」改为「派发者与契约一致」，不锁标点与句式。
        ("tl 由 DIR 指派", "apt-dir" in tl
         and (contract.get("verification_readiness") or {}).get("dispatcher") == "apt-dir"),
        ("tl 自主派 TE", "apt-te" in tl),
    ]

# ---- ②c 回报对象（2026-12-07 用户裁定 B）：TL 常驻后汇报线变了，但角色正文是从历史 apt-tm
# 整段照搬的，改形态时没跟着改 —— TL 写「回报 DIR」而 send-msg 拒收、TE 写「仅由 DM 派发」而
# 契约写 dispatcher=apt-tl。两种写法都不会被任何门抓到（当时 A6i 无回报对象断言）。
# 这里只断言**方向**，不锁整句：正文必须点名其真实派发者与回报对象。
# 单线原则：TL 的派发者是 DIR（2026-12-07 用户裁定「测试线整条归产品侧」）；
# DM 与 TL 之间不再有消息边，DM 只经 DIR 拿到测试结论。
_comms_path = os.path.join(os.path.dirname(contract_path), "ops", "comms.md")
try:
    comms_doc = open(_comms_path, encoding="utf-8").read()
except OSError:
    comms_doc = ""
_tp_row = next((ln for ln in comms_doc.splitlines()
                if ln.lstrip().startswith("|") and "`apt-tl`" in ln.split("|")[1]), "")
if "apt-tl" in installed:
    tl = roles["apt-tl"]
    checks += [
        # TL 的派发者与回报对象都是 DIR
        ("tl 派发者是 DIR", "apt-dir" in tl),
        # 收件箱方向表：DIR ↔ TL 双向（派发与回报同一条线）
        ("comms 方向表含 DIR↔TL 边",
         bool(_tp_row) and "apt-dir" in _tp_row),
    ]
if "apt-te" in installed:
    te = roles["apt-te"]
    checks += [
        # TE 的派发者只能是 TL；写「仅由 apt-dm 派发」即与 test_execution.dispatcher 冲突
        # 结构判定：契约 test_execution.dispatcher 指 TL；TE 正文点名 TL，
        # 并不得把 DM 写成「唯一派发者」（关键词集合，不锁固定句子）。
        ("TE 派发者是 TL 而非 DM",
         "apt-tl" in te
         and execution_dispatcher_ok(contract, te)),
    ]
if "apt-te" in installed:
    te = roles["apt-te"]
    execution = flow.get("test_execution") or {}
    checks += [
        ("TE 只执行不改代码", "不改产品代码" in te or "不改产品" in te),
        ("TE 测试计划三态判词",
         execution.get("testplan_verdict_owner") == "apt-te"
         and set(execution.get("testplan_verdict_values") or []) == {"PASS", "FAIL", "INCONCLUSIVE"}
         and all(v in te for v in ("PASS", "FAIL", "INCONCLUSIVE"))),
        ("reviewer 保留票级判词",
         execution.get("ticket_verdict_owner") == "apt-reviewer"
         and set(execution.get("ticket_verdict_values") or []) == {"PASS", "FAIL", "INCONCLUSIVE"}),
        # 两层判词自 2026-12-07 起同值（用户裁定：TE 的 UNCERTAIN 统一为 INCONCLUSIVE）。
        # 同值最容易让读者把「TE 判了 INCONCLUSIVE」当成「reviewer 判了 INCONCLUSIVE」，
        # 而两者权责完全不同：前者的处置是补跑/补证，后者是停审重派。
        # 所以要求判词**人**必须分属不同角色，且各自正典正文里都出现自己的判词人。
        ("testplan 与 ticket 判词人分离",
         execution.get("testplan_verdict_owner") != execution.get("ticket_verdict_owner")),
        ("TE 由 tl 派发而非 DM 直派",
         execution.get("dispatcher") == "apt-tl"
         and execution.get("dispatcher_owner") == "apt-dir"),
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
# ---- ③c 收口后闭环：契约声明闭环 + 工作流文档写明 ----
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

# ---- ③d SPEC 交付粒度（B7 commit ①：删旧 bundle 交付物）----
# 契约是机器事实源；角色正文和派发/工作流文档必须与同一组结构不变量对齐。
# 这里只锁颗粒、判词、缓存键和交付时序，不锁整段措辞。
delivery_spec = flow.get("spec_delivery") or {}
execution_paths = flow.get("execution_paths") or {}
review_set = delivery_spec.get("review_set") or {}

dispatch = delivery_spec.get("dispatch") or {}
reviewer_policy = delivery_spec.get("reviewer") or {}
integration = delivery_spec.get("integration") or {}
delivery = delivery_spec.get("delivery") or {}
final_review = delivery_spec.get("final_review") or {}
disposition = contract.get("acceptance_disposition") or {}
work_units = flow.get("role_work_units") or {}
try:
    dispatch_doc = open(os.path.join(os.path.dirname(contract_path), "team", "07b-dispatch.md"), encoding="utf-8").read()
except OSError:
    dispatch_doc = ""
try:
    org_doc = open(os.path.join(os.path.dirname(contract_path), "team", "01-org.md"), encoding="utf-8").read()
except OSError:
    org_doc = ""
# F2/F3（2026-12-07）：helper 口径的单一真相分散在四份文档 + DM SKILL.md。
# 机检只管「容量⇒必须派生 helper」这条口径是否还在，不管措辞美感。
def _read_doc(*parts):
    try:
        return open(os.path.join(os.path.dirname(contract_path), *parts), encoding="utf-8").read()
    except OSError:
        return ""
helper_docs = {
    "team.md": _read_doc("team.md"),
    "adapter-matrix.md": _read_doc("ops", "adapter-matrix.md"),
    "02-runtime.md": _read_doc("team", "02-runtime.md"),
    "01-org.md": org_doc,
    "apt-dm/SKILL.md": dm,
}
def helper_capacity_para(body):
    """结构判定：helper 与容量/负载关键词同段（空行分隔），且该段不含反向否定口径。
    关键词取自契约 flow_keywords.helper_capacity / helper_must_spawn，不锁固定句子。
    """
    cap_words = kw.get("helper_capacity") or ["容量"]
    spawn_words = kw.get("helper_must_spawn") or ["派生"]
    for para in body.split("\n\n"):
        if "helper" not in para:
            continue
        if not any(w in para for w in cap_words) and not any(w in para for w in spawn_words):
            continue
        if "不需要" in para and not any(w in para for w in spawn_words):
            continue
        return True
    return False
role_docs = (dm, roles["apt-de"], roles["apt-reviewer"])
checks += [
    ("执行路径 Standard 3 阶段", (execution_paths.get("standard") or {}).get("phases") ==
     ["define", "build", "review_deliver"]),
    # 阶段单一化（B2a）：只允许一条 path；full 回流即红。
    ("执行路径唯一", len(execution_paths) == 1
     and (execution_paths.get("standard") or {}).get("phases") ==
     ["define", "build", "review_deliver"]),
    ("SPEC 交付粒度已声明且无旧 ID", delivery_spec.get("name") == "spec"
     and delivery_spec.get("scope") == "same_spec"
     and delivery_spec.get("business_unit") is False
     and delivery_spec.get("id_format") is None
     and "tck_bundle" not in naming),
    ("SPEC 评审集合 = 全部票且冻结", review_set.get("field") == "review_set"
     and review_set.get("scope") == "all_tickets_under_spec"
     and review_set.get("freeze") == "after_review_start"
     and review_set.get("change") == "new_delivery_state"),
    ("SPEC 批量派工", dispatch.get("mode") == "batch"
     and dispatch.get("de_micro_batch_max") == 3),
    ("SPEC 单 reviewer session", reviewer_policy.get("session") == "one_per_spec"
     and reviewer_policy.get("independence") == "no_implementation_participation"),
    ("SPEC 每票独立判词", reviewer_policy.get("verdict") == "per_ticket"
     and set(reviewer_policy.get("outcomes") or []) == {"PASS", "FAIL", "INCONCLUSIVE"}
     and reviewer_policy.get("rerun") == "critical_or_low_cost"),
    ("SPEC integration 分支一次集成", integration.get("branch") == "integration"
     and integration.get("full_suite") == "once_per_spec"
     and integration.get("exact_merged_tree") is True),
    ("SPEC 成功缓存键", integration.get("cache") == "success_only"
     and integration.get("cache_key") == ["tree_sha", "command", "tool_versions", "config_hash"]
     and set(integration.get("cache_excludes") or []) == {
         "failure", "override", "inconclusive", "tool_drift", "config_drift"}),
    ("SPEC merge/push/回滚/记录一次交付", delivery.get("merge") == "spec"
     and delivery.get("push") == "once_per_spec"
     and delivery.get("rollback") == "spec"
     and delivery.get("record") == "once_per_spec"
     and delivery.get("record_id_format") == "{seq}-integration-{YYMMDD}T{HHMM}-V{N}.md"
     and naming.get("integration_record") == "{seq}-integration-{YYMMDD}T{HHMM}-V{N}.md"),
    ("SPEC 状态时序", delivery.get("ticket_state_until_complete") == "REVIEW"
     and set(delivery.get("done_requires") or []) == {"reviewer_ticket_pass", "dm_integration_pass"}
     and delivery.get("any_fail_or_inconclusive") == "incomplete"
     and set(delivery.get("ticket_commits") or []) == {
         "candidate_commit", "review_commit", "merge_commit"}),
    ("SPEC 条件终审", final_review.get("default") == "none"
     and set(final_review.get("triggers") or []) == {
         "cross_ticket_architecture", "shared_contract", "high_risk"}),
    ("无独立 reviewTask 控制层", "review_task" not in flow),
    ("验收处置条件化", disposition.get("required") is False
     and set(disposition.get("materialize_when") or []) == {
         "any_ticket_not_pass", "accepted_risk_or_scope_change",
         "deferred_or_must_now", "audit_trail_requested"}),
    ("角色主责颗粒 DIR", (work_units.get("apt-dir") or {}).get("primary") ==
     ["{seq}.ac{NN}"]
     and (work_units.get("apt-dir") or {}).get("approval") == ["{seq}.spec"]),
    ("角色主责颗粒 DM", (work_units.get("apt-dm") or {}).get("primary") ==
     ["{seq}.tck{NN}"]
     and (work_units.get("apt-dm") or {}).get("delivery_unit") == "spec"),
    ("角色主责颗粒 DE", (work_units.get("apt-de") or {}).get("primary") ==
     ["{seq}.tck{NN}"]
     and (work_units.get("apt-de") or {}).get("commit_granularity") == "ticket"),
    ("角色主责颗粒 reviewer", (work_units.get("apt-reviewer") or {}).get("session_scope") ==
     "spec_tickets"
     and (work_units.get("apt-reviewer") or {}).get("container_unit") ==
     "{seq}.spc-*"
     and (work_units.get("apt-reviewer") or {}).get("verdict_unit") == "{seq}.tck{NN}"
     and set((work_units.get("apt-reviewer") or {}).get("verdict_values") or []) ==
     {"PASS", "FAIL", "INCONCLUSIVE"}),
    ("角色主责颗粒文档", all("角色主责颗粒" in body for body in (org_doc, wf))),
    ("SPEC 粒度角色文档", all(
        "SPEC" in body and "reviewer" in body and "tckBundle" not in body
        for body in role_docs)),
    ("reviewer 重派文档", all(
        "派新" in body and "reviewer" in body and "环境" in body
        for body in (wf, dispatch_doc, dm, roles["apt-reviewer"]))),
    ("流程阶段文档", "3 阶段" in wf and "完整模式" not in wf and "5 阶段" not in wf),
    ("SPEC 粒度工作流文档", "SPEC" in wf
     and "integration" in wf and "集成交付记录" in wf),
    ("SPEC 粒度派发文档", "SPEC" in dispatch_doc
     and "review_set" in dispatch_doc and "integration" in dispatch_doc),
    ("SPEC 粒度命名文档", "集成交付记录" in naming_doc and "SPEC" in naming_doc),
    ("无旧交付单元术语", not any(
        old in body for old in (
            "tckBundle", "ticket-batch", "tickets-one-go", "onego", "tck-onego",
            "tckbuddle", "tckbundle", "票据批次")
        for body in (wf, dispatch_doc, naming_doc, *role_docs))),
    # F2/F3：常驻角色容量不足 ⇒ 必须派生 helper（不得以同角色 subagent 替代）。
    # 反向口径「不需要 helper」正是 DM 从不派 helper 的根因之一，必须机检挡住回潮。
    ("helper 口径=容量不足必派生", all(
        helper_capacity_para(body) for body in helper_docs.values())),
    # 触发口径从契约 role_permissions 读取：规则文本里的阈值数字与 pending 须出现在 DM 正文，
    # 门里不再写死「≥3 / 10 分钟」这类句子片段（改口径只改契约）。
    ("DM 触发判据写入 SKILL", (
        lambda rule: bool(rule) and "pending" in dm
        and all(t in dm for t in re.findall(r"\d+", rule))
    )(next((str(r.get("rule", "")) for r in
            ((contract.get("role_permissions") or {}).get("apt-dm") or [])
            if "helper" in str(r.get("rule", ""))), ""))),
    # 关键词集合判定（原固定句子「不得以 … subagent 替代」改为禁词+对象同现）。
    ("helper 不得以同角色 subagent 替代",
     "subagent" in dm and covered(dm, "no_subagent_helper")),
]

for name, passed in checks:
    print(("OK" if passed else "FAIL") + "\t" + name)
PYFLOW
)"
[ -n "$A6I_OUT" ] || { bad "A6i 检查未产出结果（Python 解析段异常/契约损坏）"; return "$fail"; }
a6i_fail=0
while IFS=$'\t' read -r st what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK) ok "流程 $what" ;;
    FAIL) bad "流程 $what"; a6i_fail=1 ;;
  esac
done <<< "$A6I_OUT"
[ "$a6i_fail" = 0 ] || fail=1
}

echo "== A11) 行为评测留档 =="

a11_check() {
[ "$REPO_MODE" = 1 ] || { ok "A11 行为评测留档：非维护仓（安装副本），SKIP"; return 0; }
command -v git >/dev/null 2>&1 || { bad "A11 缺 git，无法核查提交留档"; return 3; }
cd "$ROOT" || return 2
git rev-parse --git-dir >/dev/null 2>&1 || { ok "A11 行为评测留档：无 .git，SKIP"; return 0; }

SELF="apt-dir/checks/93-workflow.sh"
INTRO="$(git log --diff-filter=A --format=%H -- "$SELF" 2>/dev/null | head -n1)"
if [ -z "$INTRO" ]; then
  # 门文件尚未被跟踪（刚新建、还没 commit）：没有可检查的历史，SKIP。
  ok "A11 行为评测留档：门自身尚未入库，SKIP"
  return 0
fi

# 先把「承担提交」收集成一张表：说明里既有 evals/results/ 路径，又有 A11-COVERED: <sha...>。
# 一行可点名多个 sha（空格或逗号分隔），也允许一个提交写多行 A11-COVERED。
covered=""
while IFS= read -r sha; do
  [ -n "$sha" ] || continue
  msg="$(git log -1 --format=%B "$sha")"
  case "$msg" in
    *evals/results/*) ;;
    *) continue ;;
  esac
  # 容错（2026-12-06 实测踩到）：标记常写在缩进的项目符号里，且 sha 后面紧跟中文解释
  # （`A11-COVERED: f5c9059（另一会话的提交…`）。所以 ① 允许行首空白
  # ② 只从该行里挑出 7–40 位十六进制串，其余文字一律不参与匹配。
  printf '%s\n' "$msg" \
    | sed -n 's/^[[:space:]]*A11-COVERED:[[:space:]]*//p' \
    | grep -oE '[0-9a-f]{7,40}' || true
done < <(git log --format=%H "$INTRO"..HEAD) > /tmp/.a11-covered.$$ 2>/dev/null || true
covered="$(cat /tmp/.a11-covered.$$ 2>/dev/null || true)"
rm -f /tmp/.a11-covered.$$

# 从提交说明里抽出留档路径（只看 evals/results/ 下的 .md；去重）。
record_paths() { # record_paths <msg>
  printf '%s\n' "$1" | grep -oE 'evals/results/[A-Za-z0-9._/-]+\.md' | sort -u || true
}

# 说明里的留档引用是否「真落地且完整」：路径存在、且不是 -incomplete 留档。
# 只看文件名后缀、不看正文：后缀由 run-behavior-evals.sh 的 --record 生成，机械可判；
# 正文里「结论：不完整」的同义写法太多，grep 中文措辞不可靠，改了措辞门就漏。
has_complete_record() { # has_complete_record <msg>
  local p
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    case "$p" in *-incomplete.md) continue ;; esac
    [ -f "$ROOT/$p" ] && return 0
  done < <(record_paths "$1")
  return 1
}

is_covered() {
  # 精确匹配 short sha（≥7 位）或 full sha；避免前缀误命中。
  _sha="$1"
  _short="$(git rev-parse --short "$_sha")"
  printf '%s\n' "$covered" | while IFS= read -r c; do
    [ -n "$c" ] || continue
    if [ "$c" = "$_sha" ] || [ "$c" = "$_short" ]; then echo hit; break; fi
    # full sha 允许由短 sha 前置匹配（c 是短前缀且长度 ≥7）
    case "$_sha" in
      "$c"*) [ "${#c}" -ge 7 ] && { echo hit; break; } ;;
    esac
  done | grep -q hit
}

# 逐提交检查：改动相关文件 && 提交说明缺 evals/results/ && 未被后续提交点名承担 ⇒ FAIL。
# -G'role_permissions' 只看 diff 中真正出现该键的提交（不是整文件包含），避免误报。
missing=""
while IFS= read -r sha; do
  [ -n "$sha" ] || continue
  touched="$(git show --format= --name-only "$sha" -- 'apt-*/SKILL.md')"
  rp="$(git show --format= -G'role_permissions' --name-only "$sha" -- apt-dir/apt_contract.yaml)"
  if [ -z "$touched" ] && [ -z "$rp" ]; then
    continue
  fi
  msg="$(git log -1 --format=%B "$sha")"
  # 留档引用必须真落地且完整（-incomplete 不算）。写成什么样的路径都算数，才算旧口径的病。
  has_complete_record "$msg" && continue
  # 自身没写留档，但被后续提交显式点名承担 ⇒ 放过（不改写已 push 历史）。
  if is_covered "$sha"; then
    continue
  fi
  short="$(git rev-parse --short "$sha")"
  subj="$(git log -1 --format=%s "$sha")"
  why="无留档引用"
  if [ -n "$(record_paths "$msg")" ]; then
    why="引用的留档不存在或不完整（-incomplete）"
  fi
  missing="${missing}${short} ${subj}（${why}）"$'\n'
done < <(git log --format=%H "$INTRO"..HEAD)

if [ -n "$missing" ]; then
  bad "A11 行为评测留档：以下提交改了契约 role_permissions 或角色 SKILL.md，但没有可用留档（缺引用 / 文件不存在 / 只有 -incomplete 不完整留档）"
  printf '%s' "$missing" >&2
  echo "   处置：补跑 bash scripts/run-behavior-evals.sh --record（须 skip=0，rc=3 即未跑完）并把结果路径写进提交说明；" >&2
  echo "         已 push 的历史不要改写 —— 在后续提交里写 evals/results/ 路径 + 'A11-COVERED: <sha>'" >&2
  return 1
fi
_cn=0
[ -n "$covered" ] && _cn="$(printf '%s\n' "$covered" | sed '/^$/d' | wc -l | tr -d ' ')"
ok "A11 行为评测留档：$INTRO..HEAD 内相关提交均已留档（承担声明 $_cn 条）"
return 0
}

echo "== A12) 产物 schema =="

a12_check() {
SCHEMA="$REPO/apt-dir/artifacts/ticket.schema.yaml"
[ -f "$SCHEMA" ] || { bad "A12 缺 ticket schema：$SCHEMA"; return 3; }
TICKET_DIR="$ROOT/docs/dev/tickets"
shopt -s nullglob
tickets=("$TICKET_DIR"/*.md)
shopt -u nullglob
if [ "${#tickets[@]}" = 0 ]; then
  ok "A12 产物 schema：无 ticket 产物，SKIP"
  return 0
fi

python3 - "$SCHEMA" "${tickets[@]}" <<'PY'
import os, re, sys
import yaml

schema_path, *paths = sys.argv[1:]
with open(schema_path, encoding='utf-8') as fh:
    schema = yaml.safe_load(fh) or {}
fields = schema.get('fields') or {}
required = []
for group in ('identity', 'content'):
    required += fields.get(group) or []
pattern = re.compile(schema.get('filename_pattern') or r'.*')
conds = schema.get('conditional') or []
sha_re = re.compile(r'\b[0-9a-fA-F]{40}\b')
status_values = schema.get('status_values') or []
status_field = '状态'

fail = 0
for p in paths:
    name = os.path.basename(p)
    if not pattern.match(name):
        print(f'FAIL 产物 schema：{name} 文件名不符合命名契约', file=sys.stderr)
        fail = 1
    text = open(p, encoding='utf-8', errors='replace').read()
    # 字段判定：行首允许 markdown 标题/列表前缀；字段后紧跟冒号 + 非空值。
    def value_of(key):
        rx = re.compile(r'^\s*(?:[-*#]+\s*)*' + re.escape(key) + r'\s*[：:]\s*(\S.*)$', re.M)
        m = rx.search(text)
        return m.group(1).strip() if m else None

    def has_value(key):
        v = value_of(key)
        return bool(v and v not in ('待填', 'TBD', 'N/A'))

    # 状态枚举（2026-12-07 补）：schema.status_values 是合法取值集合。
    # 取状态行的**首个 token** 再比对，允许 `REVIEW（待评审）` 这类带注解写法；
    # 集合为空表示该产物类型未定义状态机（跳过校验），不猜默认值。
    if status_values:
        raw = value_of(status_field)
        if raw:
            head = re.split(r'[\s（(【\[,，、;；/|]+', raw.strip(), maxsplit=1)[0]
            if head not in status_values:
                print(f'FAIL 产物 schema：{name} 状态「{head}」不在合法取值 [{", ".join(status_values)}]',
                      file=sys.stderr)
                fail = 1

    for key in required:
        if not has_value(key):
            print(f'FAIL 产物 schema：{name} 缺必填字段「{key}」', file=sys.stderr)
            fail = 1
    for cond in conds:
        when, matches = cond.get('when_field'), cond.get('matches') or ''
        # 状态行取值：与枚举校验同一口径（取首个 token），否则 `REVIEW（待评审）`
        # 这类带注解写法会绕过条件必填，等于给返工态留后门。
        raw = value_of(when or '')
        if not raw:
            continue
        head = re.split(r'[\s（(【\[,，、;；/|]+', raw.strip(), maxsplit=1)[0]
        if not re.search(matches, head):
            continue
        for key in cond.get('require') or []:
            if not has_value(key):
                print(f'FAIL 产物 schema：{name} 状态为 {head} 但缺证据字段「{key}」', file=sys.stderr)
                fail = 1
            elif key.endswith('_commit') and not sha_re.search(value_of(key) or ''):
                print(f'FAIL 产物 schema：{name} 证据字段「{key}」不是完整 40 位 sha', file=sys.stderr)
                fail = 1

if fail == 0:
    print(f'OK   产物 schema：{len(paths)} 份 ticket 字段齐备')
raise SystemExit(fail)
PY
rc=$?
if [ "$rc" = 0 ]; then
  ok "A12 产物 schema：校验通过"
else
  bad "A12 产物 schema：有 ticket 字段缺失（见上）"
fi
return "$rc"
}


# 所有段跑完才汇总退出码：任一段的 return 都不会截断后面的段。
if ! a6i_check; then fail=1; fi
if ! a11_check; then fail=1; fi
if ! a12_check; then fail=1; fi

exit "$fail"
