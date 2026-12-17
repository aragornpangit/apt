#!/usr/bin/env bash
# A6i 产品 / 调研链与工作区职责
# 切片自 check-apt.sh 707-840（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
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

# 2026-11-26：TM 移出；2026-12-05：TE 恢复为 testplan 执行者；Standard/Full 均内置。
roles = {r: text(r) for r in ("apt-dir", "apt-am", "apt-ae", "apt-pde", "apt-dm",
                              "apt-de", "apt-tm", "apt-te", "apt-spec-reviewer")}
am, ae, director, pde, dm = (roles[k] for k in ("apt-am", "apt-ae", "apt-dir", "apt-pde", "apt-dm"))
research_dir = flow.get("research_dir", "")
proposal = flow.get("research_report_heading", "")
kw = flow.get("flow_keywords") or {}

def covered(body, key):
    """职责覆盖：命中 flow_keywords[key] 任一同义关键词即算覆盖。"""
    words = kw.get(key) or []
    return any(w in body for w in words)

def execution_dispatcher_ok(c, body):
    """TE 派发者结构判定：契约 test_execution.dispatcher 必须指 TM，
    TE 正文点名 TM 为派发者；正文若把 DM 写成派发者（关键词集合命中）即矛盾。
    """
    ex = (c.get("workflow_contract") or {}).get("test_execution") or {}
    dm_as_dispatcher = any(phrase in body for phrase in kw.get("dm_as_dispatcher") or [])
    return ex.get("dispatcher") == "apt-tm" and "apt-tm" in body and not dm_as_dispatcher

checks = []

# ---- ① 归属断言：产物目录的唯一权威写者 ----
# 契约声明每个产物目录的唯一写者；写者必须在自己的 SKILL.md 里点名该目录
# （角色知道自己的产物落在哪，是可执行性的一部分）。
# **不**反向断言「其他角色不许提到该目录」—— 交接时引用上游产物路径是合法的
# （DIR 签收用户批准的需求正文、DM 收 SPEC 路径），反向断言会把正常交接判成越权。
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
    # 2026-12-16：Standard 默认不装 PDE，SPEC 写者按档明确 —— full/装了 PDE 归
    # apt-pde；Standard 默认由 DIR 用 to-spec 直接落盘（不再代拟/二次审批）。
    ("SPEC 写者按档明确", flow.get("spec_owner") == "apt-pde"
     and flow.get("standard_spec_owner") == "apt-dir"
     and "亲自起草" not in director and "spec_owner" in flow
     and "standard_spec_owner" in flow),
    ("Standard DIR 可落 SPEC", "to-spec" in director and "apt-pde" in director
     and "SPEC" in director),
    # DIR 侧无条件；PDE 侧按档裁剪：standard 不装 apt-pde，空串不能把安装判红；
    # full 装了 apt-pde 时仍真断言其正文含「验收判据」（删该词即红）。
    ("验收判据内嵌 SPEC", "验收判据" in director and ("验收判据" in pde if "apt-pde" in installed else True)),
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
        ("SPEC 输入", flow.get("spec_owner") == "apt-pde"
         and "## 验收判据" in pde and "to-spec" in pde and proposal in pde),
    ]
else:
    checks.append(("调研/SPEC 链按档裁剪", True))
no_second_approval = not any(t in director for t in ("DIR 批准 SPEC", "批准 readiness"))
no_second_approval = no_second_approval and "批准" not in director
if "apt-pde" in installed:
    no_second_approval = no_second_approval and not any(t in pde for t in ("DIR 批准 SPEC", "批准 readiness"))
checks.append(("SPEC 无 DIR 二次批准", no_second_approval))
# 2026-12-14：enforcement_scope 此前是 dead key（全仓只有安装器注释提到），改成 user
# 并在用户级写权限文件不会被任何门发现。这里把契约值钉成 project。
checks.append(("权限面落项目级", contract.get("enforcement_scope") == "project"))
# 档位单一（2026-12-16 瘦身）：standard 只留核心 4 角色（dir/dm/de/spec-reviewer），
# TM/TE 归 device add-on；旧 tl/testleader/te 装配键不得复活。
_addons = contract.get("profile_addons") or {}
_std = set(contract.get("profiles", {}).get("standard", {}).get("roles") or [])
checks.append(("档位单一_核心四角色与device附加",
               not any(k in _addons for k in ("tl", "testleader", "te"))
               and _std == {"apt-dir", "apt-dm", "apt-de", "apt-spec-reviewer"}
               and list(_addons.get("device") or []) == ["apt-tm", "apt-te"]))
# Lean（2026-12-16 默认档）：6 角色 = dir/dm/am/de/tm/spec-reviewer；删除 PDE/AE/TE，
# 职责分别并入 DIR（落 SPEC）/AM（无 AE 时亲自取证）/TM（无 TE 时直接采集）。
_prof = contract.get("profiles") or {}
_lean = set((_prof.get("lean") or {}).get("roles") or [])
checks += [
    ("档位默认_lean", _prof.get("default") == "lean"),
    ("档位单一_lean六角色",
     _lean == {"apt-dir", "apt-dm", "apt-am", "apt-de", "apt-tm", "apt-spec-reviewer"}
     and not ({"apt-pde", "apt-ae", "apt-te"} & _lean)),
]
if "apt-am" in installed and "apt-ae" not in installed:
    checks.append(("lean AM 亲自取证",
                   "亲自" in am and "渠道" in am and research_dir in am
                   and all(t in am for t in (kw.get("reuse_tiers") or []))))
if "apt-tm" in installed and "apt-te" not in installed:
    _tm = roles["apt-tm"]
    checks.append(("lean TM 直接采集",
                   "直接采集" in _tm and "docs/dev/evidence" in _tm
                   and "docs/dev/evidence" in
                   ((contract.get("role_write_scopes") or {}).get("apt-tm") or [])))
_te_skill = (contract.get("skills") or {}).get("apt-te") or {}
checks.append(("TE 从属 TM",
               _te_skill.get("subagent_of") == "apt-tm"
               and _te_skill.get("dispatch") == "subagent"
               and _te_skill.get("kind") == "agent"))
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
    for path in (research_dir, "docs/pd/spec",
                 "docs/dev/tickets", "docs/dev/evidence",
                 "docs/test/plan", "docs/test/report")
)))
# 文档命名单一来源（2026-12-04）：契约 naming_contract 与 team/04-naming.md 必须同时覆盖，
# 且调研是需求级（{seq}.ana{NN} 落 docs/analysisDpt/，AM 单写），不再有工单级调研目录。
naming = contract.get("naming_contract") or {}
_naming_path = os.path.join(os.path.dirname(contract_path), "team", "04-naming.md")
naming_doc = open(_naming_path, encoding="utf-8").read() if os.path.isfile(_naming_path) else ""
for key in ("{seq}.spc-", "{seq}.tck{NN}-", "{seq}.ana{NN}-",
            "{seq}.tp{NN}", "{YYMMDD}T{HHMM}"):
    checks.append(("命名文档 %s" % key, key in naming_doc))
checks.append(("命名契约 需求级调研", (
    naming.get("research") == "{seq}.ana{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.md"
    and (naming.get("dirs") or {}).get("research") == "docs/analysisDpt"
    and flow.get("research_dir") == "docs/analysisDpt"
    and ("apt-am" not in installed or "{seq}.ana{NN}" in am)
)))
# 测试线产物 2026-12-07 随 TM 常驻恢复：计划/报告归 apt-tm，TE 仍只写 docs/dev/evidence/。
# 用例不再是独立产物（用户同日裁定）——用例表并入计划正文，`tc` 保留段退役，
# 故这里同时断言 `test_case` 已从 dirs 消失，防止旧命名悄悄回流。
checks.append(("命名文档 docs/test", (
    "{seq}.tp{NN}" in naming_doc and "{seq}.tr{NN}" in naming_doc
    and (naming.get("dirs") or {}).get("test_plan") == "docs/test/plan"
    and (naming.get("dirs") or {}).get("test_report") == "docs/test/report"
    and "test_case" not in (naming.get("dirs") or {})
    and (owners.get("docs/test/report") or "") == "apt-tm"
)))
if flow.get("hardware_exit_required_after_test"):
    discipline = open(os.path.join(os.path.dirname(contract_path), "team", "07-discipline.md"), encoding="utf-8").read()
    implementer = roles["apt-de"]
    reviewer = roles["apt-spec-reviewer"]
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
# 2026-12-07 用户裁定（最终）「测试线整条归产品侧」：DIR 派 TM、TM 派 TE；
# DM 只派 {de, reviewer}。这与历史锚点一致（fa2dc46^ 的 test_contract.line_dispatcher: apt-dir）。
# DIR 的禁令因此不能再把 apt-tm 列进去 —— 它现在正是 DIR 的合法派发对象。
dir_forbidden = ["apt-de", "apt-dm", "apt-te"]
dir_ban = covered(director, "no_direct_dispatch") and all(t in director for t in dir_forbidden)
team_ban = covered(team_md, "no_direct_dispatch") and all(t in team_md for t in dir_forbidden)
dm_dispatch_roles = ["apt-de", "apt-spec-reviewer"]
dm_owns_dev = all(t in dm for t in [*dm_dispatch_roles, "派发"])
# DIR 必须认 TM 为派发对象：断言 DIR 正文与团队规范都点名 apt-tm 属 DIR 侧。
dir_owns_tl = "apt-tm" in director
# DM 正文提到 TM 是必要的（要写清不派 TM）；用契约关键词集合判禁令，不锁「DM 不派」整句。
dm_not_tl = "apt-tm" in dm and covered(dm, "no_direct_dispatch_dm")
checks += [
    ("DIR 不得直派开发线", dir_ban),
    ("团队规范写明开发线派发权", team_ban),
    ("DM 承接开发线派发", dm_owns_dev),
    ("DIR 派 tm", dir_owns_tl),
    ("DM 不派 tm", dm_not_tl),
]
if "apt-tm" in installed:
    tm = roles["apt-tm"]
    checks += [
        ("tm DE 派工前规划", covered(tm, "verification_before_dispatch") and "DE" in tm),
        ("tm 不判 testplan 结果", covered(tm, "no_testplan_verdict")),
        # 结构判定：契约 verification_readiness.dispatcher 指 DIR，TM 正文点名 DIR 为派发者；
        # 原固定句子「由 `apt-dm` 指派」改为「派发者与契约一致」，不锁标点与句式。
        ("tm 由 DIR 指派", "apt-dir" in tm
         and (contract.get("verification_readiness") or {}).get("dispatcher") == "apt-dir"),
        ("tm 自主派 TE", "apt-te" in tm),
        # 2026-12-14 用户裁定：DM ↔ TM 消息边放开（只放开消息边，DM 仍不派 TM）。
        ("DM↔TM 消息边已放开", flow.get("direct_dm_tm_allowed") is True),
    ]

# ---- ②c 回报对象（2026-12-07 用户裁定 B）：TM 常驻后汇报线变了，但角色正文是从历史 apt-tm
# 整段照搬的，改形态时没跟着改 —— TM 写「回报 DIR」而 send-msg 拒收、TE 写「仅由 DM 派发」而
# 契约写 dispatcher=apt-tm。两种写法都不会被任何门抓到（当时 A6i 无回报对象断言）。
# 这里只断言**方向**，不锁整句：正文必须点名其真实派发者与回报对象。
# 单线原则：TM 的派发者是 DIR（2026-12-07 用户裁定「测试线整条归产品侧」）；
# 2026-12-14 用户裁定放开 direct_dm_tm_allowed：DM ↔ TM 有消息边（派发边不变）。
_comms_path = os.path.join(os.path.dirname(contract_path), "ops", "comms.md")
try:
    comms_doc = open(_comms_path, encoding="utf-8").read()
except OSError:
    comms_doc = ""
_tp_row = next((ln for ln in comms_doc.splitlines()
                if ln.lstrip().startswith("|") and "`apt-tm`" in ln.split("|")[1]), "")
if "apt-tm" in installed:
    tm = roles["apt-tm"]
    checks += [
        # TM 的派发者与回报对象都是 DIR
        ("tm 派发者是 DIR", "apt-dir" in tm),
        # 收件箱方向表：DIR ↔ TM 双向（派发与回报同一条线）
        ("comms 方向表含 DIR↔TM 边",
         bool(_tp_row) and "apt-dir" in _tp_row),
    ]
if "apt-te" in installed:
    te = roles["apt-te"]
    checks += [
        # TE 的派发者只能是 TM；写「仅由 apt-dm 派发」即与 test_execution.dispatcher 冲突
        # 结构判定：契约 test_execution.dispatcher 指 TM；TE 正文点名 TM，
        # 并不得把 DM 写成「唯一派发者」（关键词集合，不锁固定句子）。
        ("TE 派发者是 TM 而非 DM",
         "apt-tm" in te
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
        ("apt-spec-reviewer 独立票级判词",
         execution.get("ticket_verdict_owner") == "apt-spec-reviewer"
         and set(execution.get("ticket_verdict_values") or []) == {"PASS", "FAIL", "INCONCLUSIVE"}),
        # 两层判词自 2026-12-07 起同值（用户裁定：TE 的 UNCERTAIN 统一为 INCONCLUSIVE）。
        # 同值最容易让读者把「TE 判了 INCONCLUSIVE」当成「reviewer 判了 INCONCLUSIVE」，
        # 而两者权责完全不同：前者的处置是补跑/补证，后者是停审重派。
        # 所以要求判词**人**必须分属不同角色，且各自正典正文里都出现自己的判词人。
        ("testplan 与 ticket 判词人分离",
         execution.get("testplan_verdict_owner") != execution.get("ticket_verdict_owner")),
        ("TE 由 tm 派发而非 DM 直派",
         execution.get("dispatcher") == "apt-tm"
         and execution.get("dispatcher_owner") == "apt-dir"),
        # 变更单目录是工单 04 删掉的历史产物形态；目录回潮即判红。
        # repo 根从契约位置推导（checks/../apt_contract.yaml），与 SKILLS_DIR 安装根无关。
        ("变更单目录回潮", not os.path.exists(os.path.join(
            os.path.dirname(os.path.dirname(contract_path)), "docs/dev/changes"))),
    ]

# ---- ③ 调研渠道扫描与可复用分档（2026-11-18） ----
# 需求调研不止 GitHub：渠道清单是数据（契约 `research_channels`），这里逐 channel 断言
# token 出现在 AM 正文（AM 负责把契约声明的渠道全部拆给 AE），并断言 AE 承接执行与留痕职责；
# 「现成可用 / 接近可借鉴 / 仅思路」三档由 AM 复核后给出，纳入覆盖断言。
# 走关键词集合与 token 精确匹配，不锁定整句 —— 措辞可变，渠道与分档不可省。
if chain:
    chans = flow.get("research_channels") or []
    checks.append(("调研渠道已声明", bool(flow.get("research_channels_required")) and len(chans) >= 6))
    # 计数一致性（2026-11-30 审计，2026-12-14 从 apt/audit-doc-consistency 移植）：
    # 此前文档写「通用 9 个」「8 渠道」，契约是 10 通用 + 2 视觉，A6i 逐 channel 只查 token
    # 出现、不查计数 ⇒ 三个数字各自漂移无人发现。凡正文出现 "N 渠道" / "N 个渠道" /
    # "通用 N 个"，N 必须等于契约通用渠道数；不写数字（指向契约）也 OK —— 指向契约是最稳写法。
    general_n = len([ch for ch in chans if isinstance(ch, dict) and "when" not in ch])
    for role in ("apt-am", "apt-dir", "apt-dm"):
        body = roles.get(role, "")
        for m in re.finditer(r"(\d+)\s*(?:个)?渠道|通用\s*(\d+)\s*个", body):
            n = int(m.group(1) or m.group(2))
            checks.append(("渠道计数一致 %s" % role, n == general_n))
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
author_policy = delivery_spec.get("author_self_check") or {}
reviewer_policy = delivery_spec.get("independent_review") or {}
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
role_docs = (dm, roles["apt-de"], roles["apt-spec-reviewer"])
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
    ("SPEC 作者自检与独立评审分离", author_policy.get("actor") == "apt-de"
     and author_policy.get("writes_verdict") is False
     and reviewer_policy.get("role") == "apt-spec-reviewer"
     and reviewer_policy.get("dispatcher") == "apt-dm"),
    ("SPEC 单 apt-spec-reviewer session/票",
     reviewer_policy.get("session") == "fresh_initial_reuse_for_rework"
     and reviewer_policy.get("rework_context") == "same_session_reuse"
     and reviewer_policy.get("dm_writes_verdict") is False
     and reviewer_policy.get("de_changes_criteria") is False),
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
    ("SPEC merge/push/回滚一次交付且无交付记录件", delivery.get("merge") == "spec"
     and delivery.get("push") == "once_per_spec"
     and delivery.get("rollback") == "spec"
     and "record" not in delivery and "record_id_format" not in delivery
     and "integration_record" not in naming
     and not any("integration" in str(v) for v in naming.values())),
    ("SPEC 状态时序", delivery.get("ticket_state_until_complete") == "REVIEW"
     and set(delivery.get("done_requires") or []) == {"spec_reviewer_verdict_complete", "dm_integration_pass"}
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
     and (work_units.get("apt-dir") or {}).get("approval") is None),
    ("角色主责颗粒 DM", (work_units.get("apt-dm") or {}).get("primary") ==
     ["{seq}.tck{NN}"]
     and (work_units.get("apt-dm") or {}).get("delivery_unit") == "spec"),
    ("角色主责颗粒 DE", (work_units.get("apt-de") or {}).get("primary") ==
     ["{seq}.tck{NN}"]
     and (work_units.get("apt-de") or {}).get("commit_granularity") == "ticket"),
    ("角色主责颗粒 apt-spec-reviewer", (work_units.get("apt-spec-reviewer") or {}).get("session_scope") ==
     "spec_tickets"
     and (work_units.get("apt-spec-reviewer") or {}).get("container_unit") ==
     "{seq}.spc-*"
     and (work_units.get("apt-spec-reviewer") or {}).get("verdict_unit") == "{seq}.tck{NN}"
     and set((work_units.get("apt-spec-reviewer") or {}).get("verdict_values") or []) ==
     {"PASS", "FAIL", "INCONCLUSIVE"}),
    ("角色主责颗粒文档", all("角色主责颗粒" in body for body in (org_doc, wf))),
    ("SPEC 粒度角色文档", all(
        "SPEC" in body and "apt-spec-reviewer" in body and "tckBundle" not in body
        for body in role_docs)),
    ("独立评审重派文档", all(
        covered(body, "rerun_condition") and "apt-spec-reviewer" in body and "环境" in body
        for body in (wf, dispatch_doc, dm, roles["apt-spec-reviewer"]))),
    ("流程阶段文档", "3 阶段" in wf and "完整模式" not in wf and "5 阶段" not in wf),
    ("SPEC 粒度工作流文档", "SPEC" in wf
     and "integration" in wf and "集成交付记录" not in wf
     and "{seq}-integration-" not in wf),
    ("SPEC 粒度派发文档", "SPEC" in dispatch_doc
     and "review_set" in dispatch_doc and "integration" in dispatch_doc
     and "集成交付记录" not in dispatch_doc),
    ("SPEC 粒度命名文档", "集成交付记录" not in naming_doc
     and "{seq}-integration-" not in naming_doc and "SPEC" in naming_doc),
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

# ---- 2026-12-16 工作流改进断言（按优先级建议落地）----
_sd = flow.get("spec_delivery") or {}
_rv = _sd.get("independent_review") or {}
_rb = _rv.get("rework_breaker") or {}
_in = _sd.get("integration") or {}
_es = _in.get("early_smoke") or {}
_sw = flow.get("software_track_ac_signoff") or {}
_dm_edges = flow.get("direct_message_edges") or {}
_pairs = {(e.get("from"), e.get("to")) for e in (_dm_edges.get("edges") or [])
          if isinstance(e, dict)}
checks += [
    ("SPEC 返工回环熔断", _rb.get("max_rounds") == 2
     and set(_rb.get("counted_outcomes") or []) == {"FAIL", "INCONCLUSIVE"}
     and _rb.get("on_exceed") == "escalate_to_dir"
     and _rb.get("ticket_state") == "BLOCKED"
     and "熔断" in wf and "熔断" in dm and "熔断" in roles["apt-spec-reviewer"]),
    ("SPEC 早期集成冒烟", _es.get("allowed") is True
     and _es.get("scope") == "per_spec"
     and _es.get("command_source") == "spec.smoke"
     and _es.get("owner") == "apt-dm"
     and _es.get("replaces_post_merge_gate") is False
     and "早期" in wf and "早期" in dm),
    ("纯软件轨 DIR 签收不需 TM 报告",
     _sw.get("requires_tm_report") is False
     and set(_sw.get("evidence") or []) == {
         "spec_reviewer_verdict_complete", "post_merge_gate_pass"}
     and "不需要 TM" in director),
    ("跨线只读/结论消息边",
     _dm_edges.get("model") == "read_only_or_conclusion"
     and _dm_edges.get("dispatch_edges_unchanged") is True
     and {("apt-dm", "apt-tm"), ("apt-de", "apt-tm"),
          ("apt-de", "apt-spec-reviewer")} <= _pairs),
]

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
