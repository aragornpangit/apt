#!/usr/bin/env bash
# A23 取证回路门（Evidence Loop Gate）——2026-12-17，BCR/PRD-016 复盘。
#
# 为什么需要：PRD-016 跑了 15 天未收口，仓库一手读数是——AC 改到 V17、SPEC 改到 V11、
# 同一判定面（ac40）取证 10 轮而判词理由始终是同一句 loss_frames=3、131 行量具脚本改动
# 走了 6 道裁决 + 3 轮真跑。病根不是「测不出来」，而是三件事同时发生：
#   ① 判据在取证开始后仍被改写（标尺边测边改，旧读数被拿来拼新口径）；
#   ② 量具（采集/分析脚本）带 bug 上阵且边飞边修（raw 污染、归属错、同义反复自检）；
#   ③ 同一理由无熔断地反复重跑，并且每轮重新走一遍授权与裁决。
# A14 只守「判定面在不在」，不守「判据冻没冻结、量具自没自证、轮次熔没熔断」——
# 这三件事恰好是 15 天里唯一真正烧掉时间的部分。
#
# 判据分两面：
#   结构面（永远跑）：契约 evidence_loop 段取值合法；team/07-discipline.md 与 team/06-workflow.md
#     必须与契约同值（契约值改了文档没跟、文档改了契约没改，都算漂移）；已安装角色必须承接职责。
#   产物面（无 device 轨 testplan 则 SKIP）：每份 device 轨 testplan 的 `evidence_loop` 节必须
#     声明 判据冻结 / 量具自证（golden fixture + sha256 钉版，磁盘真比）/ 预检 / 授权窗口 /
#     轮次台账 / 风险优先证伪；冻结晚于首轮取证、判据变更未作废旧读数、钉版与磁盘不一致、
#     预检未过却开跑、同理由累计满 max_rounds 未升级 —— 一律 FAIL。
#
# 边界：A23 不判 PASS/FAIL 判词、不改判据、不改门限；它只判「取证回路本身是否还在受控状态」。
set -u
. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"

# 已安装角色（维护仓 = 契约全量；项目 = 安装器写下的清单）。
ROLES="$(apt_installed_roles 2>/dev/null || true)"

A23_OUT="$(python3 - "$CONTRACT_YAML" "$REPO" "$ROOT" "$SKILLS_DIR" "$SCRIPT_DIR" $ROLES <<'PY'
import glob
import hashlib
import os
import re
import sys
import yaml

contract_path, repo, root, skills_dir, scripts_dir = sys.argv[1:6]
roles = set(sys.argv[6:])

c = yaml.safe_load(open(contract_path, encoding="utf-8")) or {}
el = c.get("evidence_loop") or {}
lines = []
fail = 0


def ok(msg):
    lines.append("OK\t" + msg)


def bad(msg):
    global fail
    lines.append("FAIL\t" + msg)
    fail = 1


def read(path):
    try:
        return open(path, encoding="utf-8", errors="replace").read()
    except OSError:
        return ""


# ---------------- 结构面：契约 ----------------
cf = el.get("criteria_freeze") or {}
inst = el.get("instrument") or {}
rb = el.get("round_breaker") or {}
aw = el.get("authorization_window") or {}
rf = el.get("risk_first") or {}
rbg = el.get("ruling_budget") or {}
ab = el.get("artifact_budget") or {}
eb = el.get("efficiency_budget") or {}
eb_keys = [str(k) for k in (eb.get("keys") or [])]
eb_defaults = eb.get("defaults") or {}
max_rounds = rb.get("max_rounds")
rpw = aw.get("rounds_per_window")
options = [str(x) for x in (rb.get("options") or [])]

if not isinstance(el, dict) or not el:
    bad("契约缺 evidence_loop 段（判据冻结 / 量具自证 / 轮次熔断 / 授权窗口 / 风险优先证伪）")
else:
    structural = [
        ("criteria_freeze.freeze_point 必须是 before_first_evidence_round",
         cf.get("freeze_point") == "before_first_evidence_round"),
        ("criteria_freeze.post_freeze_change 必须是 spec_version_bump",
         cf.get("post_freeze_change") == "spec_version_bump"),
        ("criteria_freeze.invalidates_prior_readings 必须为 true",
         cf.get("invalidates_prior_readings") is True),
        ("criteria_freeze.requires 必须含 spec_version_bump / rerun_scope / baseline_note",
         {"spec_version_bump", "rerun_scope", "baseline_note"} <= set(cf.get("requires") or [])),
        ("instrument.selfcheck 必须是 golden_fixture", inst.get("selfcheck") == "golden_fixture"),
        ("instrument.pin 必须是 sha256", inst.get("pin") == "sha256"),
        ("instrument.raw_integrity 必须含 line_count / time_window / filter_counts",
         {"line_count", "time_window", "filter_counts"} <= set(inst.get("raw_integrity") or [])),
        ("instrument.fast_lane 必须是 instrument_only_change",
         inst.get("fast_lane") == "instrument_only_change"),
        ("round_breaker.max_rounds 必须是 >=2 的整数",
         isinstance(max_rounds, int) and max_rounds >= 2),
        ("round_breaker.counted_outcomes 必须是 FAIL / INCONCLUSIVE",
         set(rb.get("counted_outcomes") or []) == {"FAIL", "INCONCLUSIVE"}),
        ("round_breaker.on_exceed 必须是 escalate_to_dir", rb.get("on_exceed") == "escalate_to_dir"),
        ("round_breaker.options 必须含 change_criteria / change_approach / accept_risk / defer",
         {"change_criteria", "change_approach", "accept_risk", "defer"} <= set(options)),
        ("authorization_window.per_round_reauthorization 必须为 false（窗口内不逐轮裁决）",
         aw.get("per_round_reauthorization") is False),
        ("authorization_window.preflight_required 必须为 true", aw.get("preflight_required") is True),
        ("authorization_window.rounds_per_window 必须 >= round_breaker.max_rounds",
         isinstance(rpw, int) and isinstance(max_rounds, int) and rpw >= max_rounds),
        ("risk_first.first_stage 必须是 walking-skeleton", rf.get("first_stage") == "walking-skeleton"),
        ("risk_first.on_falsified 必须是 back_to_define", rf.get("on_falsified") == "back_to_define"),
        ("ruling_budget.max_per_spec 必须是正整数",
         isinstance(rbg.get("max_per_spec"), int) and rbg.get("max_per_spec") > 0),
        ("artifact_budget.version_bump_only_on_semantic_change 必须为 true",
         ab.get("version_bump_only_on_semantic_change") is True),
        ("artifact_budget.no_duplicate_facts 必须为 true", ab.get("no_duplicate_facts") is True),
        ("plan_required_keys 必须含 criteria_freeze / instrument / preflight / authorization / rounds / risk_first / budget / rulings",
         {"criteria_freeze", "instrument", "preflight", "authorization", "rounds", "risk_first", "budget", "rulings"}
         <= set(el.get("plan_required_keys") or [])),
        ("criteria_freeze.declared_in 必须是 spec（冻结点前移到定义阶段）",
         cf.get("declared_in") == "spec"),
        ("criteria_freeze.spec_required_keys 必须是 frozen_at / by / definitions",
         set(cf.get("spec_required_keys") or []) == {"frozen_at", "by", "definitions"}),
        ("criteria_freeze.definition_required_keys 必须含 ac / definition",
         {"ac", "definition"} <= set(cf.get("definition_required_keys") or [])),
        ("criteria_freeze.spec_freeze_before_plan_freeze 必须为 true",
         cf.get("spec_freeze_before_plan_freeze") is True),
        ("instrument.paths_must_exist 必须是 script / selfcheck.fixture",
         set(inst.get("paths_must_exist") or []) == {"script", "selfcheck.fixture"}),
        ("authorization_window.preflight_paths_must_exist 必须是 command",
         set(aw.get("preflight_paths_must_exist") or []) == {"command"}),
        ("ruling_budget.ledger_required 必须为 true（裁决台账必填）",
         rbg.get("ledger_required") is True),
        ("ruling_budget.ruling_required_keys 必须含 at / by / topic",
         {"at", "by", "topic"} <= set(rbg.get("ruling_required_keys") or [])),
        ("migration.scaffold 必须指向真实存在的脚手架脚本",
         bool((el.get("migration") or {}).get("scaffold"))
         and os.path.isfile(os.path.join(scripts_dir, str((el.get("migration") or {}).get("scaffold"))))),
        ("efficiency_budget.required 必须为 true", eb.get("required") is True),
        ("efficiency_budget.keys 必须是 rounds / wall_minutes / rulings / artifacts",
         set(eb_keys) == {"rounds", "wall_minutes", "rulings", "artifacts"}),
        ("efficiency_budget.defaults 必须覆盖全部 keys 且为正整数",
         bool(eb_defaults) and all(
             isinstance(eb_defaults.get(k), int) and eb_defaults.get(k) > 0 for k in eb_keys)),
        ("efficiency_budget.rounds_cap_from 必须是 round_breaker.max_rounds",
         eb.get("rounds_cap_from") == "round_breaker.max_rounds"),
        ("efficiency_budget.defaults.rounds 不得比熔断更松",
         isinstance(eb_defaults.get("rounds"), int) and isinstance(max_rounds, int)
         and eb_defaults.get("rounds") <= max_rounds),
        ("efficiency_budget.on_exceed 必须是 escalate_to_dir", eb.get("on_exceed") == "escalate_to_dir"),
        ("round_required_keys 必须含 round / at / verdict / reason / evidence / window / minutes",
         {"round", "at", "verdict", "reason", "evidence", "window", "minutes"}
         <= set(el.get("round_required_keys") or [])),
    ]
    broken = [msg for msg, passed in structural if not passed]
    for msg in broken:
        bad("契约 evidence_loop：" + msg)
    if not broken:
        ok("契约 evidence_loop 取值合法（%d 项）" % len(structural))

# ---------------- 结构面：文档与契约同值 ----------------
disc = read(os.path.join(repo, "apt-dir", "team", "07-discipline.md"))
wf = read(os.path.join(repo, "apt-dir", "team", "06-workflow.md"))
doc_tokens = [
    ("判据冻结", disc), ("量具自证", disc), ("轮次熔断", disc), ("授权窗口", disc),
    ("预检", disc), ("golden fixture", disc), ("sha256", disc),
    ("定义阶段", disc), ("裁决台账", disc),
    ("累计 %s 轮" % max_rounds, disc), ("覆盖 %s 轮" % rpw, disc),
    ("预算 %s 轮" % eb_defaults.get("rounds"), disc),
    ("%s 分钟" % eb_defaults.get("wall_minutes"), disc),
    ("%s 次裁决" % eb_defaults.get("rulings"), disc),
    ("%s 件证据" % eb_defaults.get("artifacts"), disc),
    ("取证熔断", wf), ("冻结", wf), ("快速通道", wf),
]
missing_tokens = [t for t, doc in doc_tokens if t not in doc]
if missing_tokens:
    bad("文档与契约漂移：team 文档缺 %s（07-discipline.md / 06-workflow.md）"
        % "、".join(missing_tokens))
else:
    ok("文档与契约一致（判据冻结 / 量具自证 / 轮次熔断 / 授权窗口 / 预检）")

# ---------------- 结构面：角色承接 ----------------
# 只查有预算余量的角色：SKILL.md 的 skill_budgets 是只降不升的棘轮，硬塞关键词会顶破预算。
# TM 的承接由产物面兜住（device testplan 的 evidence_loop 由 TM 落盘，A23 逐份校验），
# 比在 SKILL.md 里放一个关键词更硬；量具快速通道的归属写在 06-workflow.md。
ROLE_TOKENS = {
    "apt-te": [("预检", "preflight")],
    "apt-dir": [("授权窗口",)],
}
for role, groups in ROLE_TOKENS.items():
    if roles and role not in roles:
        continue
    path = ""
    for base in (skills_dir, repo):
        if not base:
            continue
        cand = os.path.join(base, role, "SKILL.md")
        if os.path.isfile(cand):
            path = cand
            break
    if not path:
        continue  # 角色文件缺失由 A2 / A6f 负责，这里不重复判红
    body = read(path)
    miss = ["/".join(g) for g in groups if not any(t in body for t in g)]
    if miss:
        bad("角色 %s 未承接取证回路职责：缺 %s" % (role, "、".join(miss)))
    else:
        ok("角色 %s 已承接取证回路职责" % role)

# ---------------- 产物面：device 轨 testplan ----------------
PLACEHOLDERS = {"", "-", "TBD", "TODO", "todo", "待填", "N/A", "n/a", "none", "null", "None"}
HEX64 = re.compile(r"^[0-9a-fA-F]{64}$")
DATE = re.compile(r"^\d{4}-\d{2}-\d{2}")
VERDICTS = {"PASS", "FAIL", "INCONCLUSIVE"}


def valid(v):
    return str("" if v is None else v).strip() not in PLACEHOLDERS


def day(v):
    s = str(v or "").strip()
    return s[:10] if DATE.match(s) else ""


def sha_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


counted = set(rb.get("counted_outcomes") or [])
cap = max_rounds if isinstance(max_rounds, int) else 3
win_cap = rpw if isinstance(rpw, int) else 3
required_keys = [str(k) for k in (el.get("plan_required_keys") or [])]
freeze_requires = [str(k) for k in (cf.get("requires") or [])]
round_keys = [str(k) for k in (el.get("round_required_keys") or [])] or [
    "round", "at", "verdict", "reason", "evidence", "window", "minutes"]
spec_req = [str(k) for k in (cf.get("spec_required_keys") or [])] or ["frozen_at", "by", "definitions"]
def_req = [str(k) for k in (cf.get("definition_required_keys") or [])] or ["ac", "definition"]
ruling_keys = [str(k) for k in (rbg.get("ruling_required_keys") or [])] or ["at", "by", "topic"]


def resolve_path(value):
    """把声明的命令/路径解析成可核验的文件。

    返回 (kind, path)：kind=root（相对项目根或绝对路径）/ toolkit（$APT_SCRIPTS/xxx）/
    skip（无法解析，如裸命令名或含未知变量——不猜，交给人）。
    """
    if not isinstance(value, str) or not value.strip():
        return ("skip", "")
    cand = ""
    for tok in value.split():
        if "/" in tok or tok.endswith((".sh", ".py")):
            cand = tok
            break
    if not cand:
        return ("skip", "")
    if "$" in cand:
        if "APT_SCRIPTS" in cand:
            return ("toolkit", os.path.join(scripts_dir, os.path.basename(cand)))
        return ("skip", "")
    if cand.startswith("/"):
        return ("root", cand)
    return ("root", os.path.join(root, cand))

plans = sorted(glob.glob(os.path.join(root, "docs", "test", "plan", "*.tp*.yaml")))
checked = 0
for path in plans:
    name = os.path.basename(path)
    try:
        doc = yaml.safe_load(open(path, encoding="utf-8")) or {}
    except Exception as exc:
        bad("[A23] %s YAML 无法解析：%s" % (name, exc))
        continue
    if not isinstance(doc, dict):
        bad("[A23] %s 顶层必须是 mapping" % name)
        continue
    if str(doc.get("track") or "").strip() != "device":
        continue  # 软件轨验证面在 SPEC 的 ## 验证面，不走取证回路
    checked += 1
    ev = doc.get("evidence_loop")
    if not isinstance(ev, dict) or not ev:
        bad("[A23] %s device 轨缺 evidence_loop（判据冻结 / 量具自证 / 预检 / 授权窗口 / 轮次台账 / 风险优先证伪）"
            % name)
        continue
    miss = [k for k in required_keys if k not in ev]
    if miss:
        bad("[A23] %s evidence_loop 缺：%s" % (name, ",".join(miss)))

    rounds = ev.get("rounds")
    if rounds is None:
        rounds = []
    if not isinstance(rounds, list):
        bad("[A23] %s evidence_loop.rounds 必须是列表" % name)
        rounds = []
    rows = [r for r in rounds if isinstance(r, dict)]

    # ① 判据冻结
    cfz = ev.get("criteria_freeze")
    frozen_at = day(cfz.get("frozen_at")) if isinstance(cfz, dict) else ""
    if not isinstance(cfz, dict) or not valid(cfz.get("frozen_at")) or not valid(cfz.get("spec_version")):
        bad("[A23] %s criteria_freeze 缺 frozen_at / spec_version（首轮取证前必须冻结判据与口径）" % name)
    elif not frozen_at:
        bad("[A23] %s criteria_freeze.frozen_at 不是 ISO 日期" % name)

    # ①b 定义阶段冻结（2026-12-17）：口径的权威声明在 SPEC 的 `## 验收判据` yaml 块，
    # 执行阶段只能引用。SPEC 缺声明 ⇒ 「臂定义未满足」这类问题必然拖到取证期才炸。
    seq = str(doc.get("seq") or "").strip()
    spec_paths = sorted(glob.glob(os.path.join(root, "docs", "pd", "spec", "%s.spc-*.md" % seq)))
    want_ver = str(cfz.get("spec_version") or "").strip() if isinstance(cfz, dict) else ""
    if not spec_paths:
        bad("[A23] %s 找不到 SPEC（docs/pd/spec/%s.spc-*.md），无法校验定义阶段判据冻结" % (name, seq))
    else:
        chosen = ""
        for sp in spec_paths:
            if want_ver and os.path.basename(sp).endswith("-%s.md" % want_ver):
                chosen = sp
                break
        if not chosen:
            chosen = spec_paths[-1]
        spec_name = os.path.basename(chosen)
        body = read(chosen)
        cm = re.search(r"^## 验收判据\s*$\n```yaml\s*$\n([\s\S]*?)^```\s*$", body, re.M)
        if not cm:
            bad("[A23] %s SPEC %s 缺 `## 验收判据` yaml 围栏块，无法校验定义阶段冻结" % (name, spec_name))
        else:
            try:
                acdoc = yaml.safe_load(cm.group(1)) or {}
            except Exception as exc:
                acdoc = {}
                bad("[A23] %s SPEC %s 验收判据 YAML 无法解析：%s" % (name, spec_name, exc))
            scf = acdoc.get("criteria_freeze") if isinstance(acdoc, dict) else None
            if not isinstance(scf, dict) or not scf:
                bad("[A23] %s SPEC %s 缺 criteria_freeze（判据与口径必须在定义阶段由 DIR 冻结）"
                    % (name, spec_name))
            else:
                gaps = [k for k in spec_req if not valid(scf.get(k))]
                if gaps:
                    bad("[A23] %s SPEC %s criteria_freeze 缺：%s" % (name, spec_name, ",".join(gaps)))
                if str(scf.get("by") or "") != "apt-dir":
                    bad("[A23] %s SPEC %s criteria_freeze.by 必须是 apt-dir（口径冻结是 DIR 的权）"
                        % (name, spec_name))
                spec_day = day(scf.get("frozen_at"))
                if not spec_day:
                    bad("[A23] %s SPEC %s criteria_freeze.frozen_at 不是 ISO 日期" % (name, spec_name))
                defs = scf.get("definitions")
                if not isinstance(defs, list) or not defs:
                    bad("[A23] %s SPEC %s criteria_freeze.definitions 必须是非空列表（逐 AC 写口径）"
                        % (name, spec_name))
                else:
                    for i, d in enumerate(defs, 1):
                        if not isinstance(d, dict):
                            bad("[A23] %s SPEC %s criteria_freeze.definitions[%d] 必须是 mapping"
                                % (name, spec_name, i))
                            continue
                        miss = [k for k in def_req if not valid(d.get(k))]
                        if miss:
                            bad("[A23] %s SPEC %s criteria_freeze.definitions[%d] 缺：%s"
                                % (name, spec_name, i, ",".join(miss)))
                if spec_day and frozen_at and spec_day > frozen_at:
                    bad("[A23] %s 定义阶段冻结（SPEC %s）晚于执行阶段冻结（testplan %s）"
                        % (name, spec_day, frozen_at))
                ver_m = re.search(r"-(V[0-9]+)\.md$", spec_name)
                if want_ver and ver_m and want_ver != ver_m.group(1):
                    bad("[A23] %s criteria_freeze.spec_version=%s 与 SPEC 文件版本 %s 不一致"
                        % (name, want_ver, ver_m.group(1)))

    for i, r in enumerate(rounds, 1):
        if not isinstance(r, dict):
            bad("[A23] %s rounds[%d] 必须是 mapping" % (name, i))
            continue
        gaps = [k for k in round_keys if not valid(r.get(k))]
        if gaps:
            bad("[A23] %s rounds[%d] 缺：%s" % (name, i, ",".join(gaps)))
        if str(r.get("verdict") or "") not in VERDICTS:
            bad("[A23] %s rounds[%d] verdict 非法：%r" % (name, i, r.get("verdict")))
        if not day(r.get("at")):
            bad("[A23] %s rounds[%d].at 不是 ISO 日期" % (name, i))

    dated = [r for r in rows if day(r.get("at"))]
    if dated and frozen_at and frozen_at > day(dated[0].get("at")):
        bad("[A23] %s 判据冻结晚于首轮取证（frozen_at=%s > 首轮 %s）：标尺边测边改"
            % (name, frozen_at, day(dated[0].get("at"))))

    # 冻结后改判据：必须升版 + 写重采范围与基线变化 + 作废此前读数
    cc = ev.get("criteria_change")
    if cc is not None:
        if not isinstance(cc, dict):
            bad("[A23] %s criteria_change 必须是 mapping" % name)
            cc = None
        else:
            gaps = [k for k in freeze_requires if not valid(cc.get(k))]
            if gaps:
                bad("[A23] %s criteria_change 缺：%s（冻结后改判据必须升 SPEC 版本并写重采范围与基线变化）"
                    % (name, ",".join(gaps)))
            inval = cc.get("invalidated_rounds")
            if not isinstance(inval, list) or not inval:
                bad("[A23] %s criteria_change.invalidated_rounds 为空：改判据必须作废此前读数" % name)
            else:
                cc_day = day(cc.get("at"))
                inval_ids = {str(x) for x in inval}
                stale = [str(r.get("round")) for r in dated
                         if cc_day and day(r.get("at")) < cc_day and str(r.get("round")) not in inval_ids]
                if stale:
                    bad("[A23] %s 判据变更前的读数未作废：%s" % (name, ",".join(stale)))

    # ② 量具自证 + 钉版（磁盘真比）
    ip = ev.get("instrument")
    if not isinstance(ip, dict) or not ip:
        bad("[A23] %s 缺 instrument（量具必须先过 golden fixture 自证并按 sha256 钉版）" % name)
    else:
        sha = str(ip.get("sha256") or "").strip()
        if not HEX64.match(sha):
            bad("[A23] %s instrument.sha256 不是 64 位十六进制（量具必须钉版）" % name)
        else:
            script = str(ip.get("script") or "").strip()
            sp = script if os.path.isabs(script) else os.path.join(root, script)
            if script and os.path.isfile(sp) and sha_file(sp).lower() != sha.lower():
                bad("[A23] %s 量具钉版 sha256 与磁盘不一致（%s）：改脚本必须重跑自证并更新台账"
                    % (name, script))
        sc = ip.get("selfcheck")
        if not isinstance(sc, dict) or not valid(sc.get("fixture")) or str(sc.get("rc")).strip() != "0":
            bad("[A23] %s instrument.selfcheck 缺 fixture / rc=0（量具必须先过 golden fixture 回归锁）" % name)
        else:
            kind, p = resolve_path(sc.get("fixture"))
            if kind in ("root", "toolkit") and not os.path.isfile(p):
                bad("[A23] %s instrument.selfcheck.fixture 不存在：%s（golden fixture 必须入仓，不能只声明）"
                    % (name, sc.get("fixture")))
        kind, p = resolve_path(ip.get("script"))
        if kind in ("root", "toolkit") and not os.path.isfile(p):
            bad("[A23] %s instrument.script 指向的脚本不存在：%s" % (name, ip.get("script")))

    # ④ 预检
    pf = ev.get("preflight")
    if not isinstance(pf, dict) or not valid(pf.get("command")):
        bad("[A23] %s preflight 缺 command（每轮开跑前必须预检）" % name)
    elif rows and pf.get("last_rc") is not None and str(pf.get("last_rc")).strip() != "0":
        bad("[A23] %s 预检未通过却已开跑（preflight.last_rc=%r）" % (name, pf.get("last_rc")))
    else:
        kind, p = resolve_path(pf.get("command"))
        if kind in ("root", "toolkit") and not os.path.isfile(p):
            bad("[A23] %s preflight.command 指向的脚本不存在：%s（预检必须真能跑）"
                % (name, pf.get("command")))

    # ④ 授权窗口（尚未开跑时不要求窗口）
    au = ev.get("authorization")
    if not isinstance(au, dict) or not au:
        bad("[A23] %s 缺 authorization（DIR 一次授权覆盖一个窗口的连拍）" % name)
    elif rows:
        windows = au.get("windows")
        if not isinstance(windows, list) or not windows:
            bad("[A23] %s authorization.windows 为空：已开跑却无授权窗口记录" % name)
        else:
            win_ids = {}
            for i, w in enumerate(windows, 1):
                if not isinstance(w, dict):
                    bad("[A23] %s authorization.windows[%d] 必须是 mapping" % (name, i))
                    continue
                wid = str(w.get("id") or "").strip()
                if not wid:
                    bad("[A23] %s authorization.windows[%d] 缺 id" % (name, i))
                    continue
                if str(w.get("granted_by") or "") != "apt-dir":
                    bad("[A23] %s authorization.windows[%d] granted_by 必须是 apt-dir" % (name, i))
                wr = w.get("rounds") or []
                if not isinstance(wr, list):
                    bad("[A23] %s authorization.windows[%d].rounds 必须是列表" % (name, i))
                    wr = []
                if len(wr) > win_cap:
                    bad("[A23] %s 授权窗口 %s 覆盖 %d 轮，超过上限 %d 轮（超限应新开窗口并重新授权）"
                        % (name, wid, len(wr), win_cap))
                win_ids[wid] = {str(x) for x in wr}
            for i, r in enumerate(rows, 1):
                wid = str(r.get("window") or "").strip()
                if not wid:
                    continue  # 缺 window 已由 rounds 必填键报过
                if wid not in win_ids:
                    bad("[A23] %s rounds[%d] 归属未授权窗口：%s" % (name, i, wid))
                elif str(r.get("round")) not in win_ids[wid]:
                    bad("[A23] %s rounds[%d] 未登记进窗口 %s 的授权轮次" % (name, i, wid))

    # ⑤ 风险优先证伪
    rfp = ev.get("risk_first")
    if not isinstance(rfp, dict) or not isinstance(rfp.get("target_acs"), list) or not rfp.get("target_acs"):
        bad("[A23] %s risk_first.target_acs 为空（能力上限类 AC 必须先在 walking-skeleton 证伪）" % name)
    else:
        v = str(rfp.get("verdict") or "").strip()
        if v not in ("feasible", "infeasible", "pending"):
            bad("[A23] %s risk_first.verdict 必须是 feasible|infeasible|pending" % name)
        elif v == "infeasible" and not (isinstance(cc, dict) and cc) and not isinstance(ev.get("escalation"), dict):
            bad("[A23] %s risk_first 证伪为不可行却未回定义阶段（缺 criteria_change / escalation）" % name)

    # ③ 轮次熔断
    esc = ev.get("escalation")
    by_reason = {}
    for r in rows:
        if str(r.get("verdict") or "") in counted:
            by_reason.setdefault(str(r.get("reason") or "").strip(), []).append(r)
    tripped = {k: v for k, v in by_reason.items() if k and len(v) >= cap}
    if tripped:
        if not isinstance(esc, dict) or not esc:
            for reason, rs in sorted(tripped.items()):
                bad("[A23] %s 取证轮次超限未升级：理由「%s」已 %d 轮（上限 %d），必须由 DIR 四选一（%s）"
                    % (name, reason, len(rs), cap, "/".join(options)))
        else:
            dec = str(esc.get("decision") or "").strip()
            if dec not in set(options):
                bad("[A23] %s escalation.decision 非法：%r（允许 %s）" % (name, dec, "/".join(options)))
            if str(esc.get("by") or "") != "apt-dir":
                bad("[A23] %s escalation.by 必须是 apt-dir" % name)
            esc_day = day(esc.get("at"))
            if not esc_day:
                bad("[A23] %s escalation.at 不是 ISO 日期" % name)
            else:
                after = sorted({str(r.get("round")) for rs in tripped.values() for r in rs
                                if day(r.get("at")) and day(r.get("at")) > esc_day})
                if after:
                    bad("[A23] %s 升级后仍按原理由继续取证：%s" % (name, ",".join(after)))

    # ⑥ 裁决台账（必填，2026-12-17）：没有台账就没有可核销的裁决次数，预算会退化成装饰。
    rul = ev.get("rulings")
    if not isinstance(rul, list):
        bad("[A23] %s 缺 rulings 裁决台账（每条记 at / by: apt-dir / topic）" % name)
        rul = []
    else:
        for i, x in enumerate(rul, 1):
            if not isinstance(x, dict):
                bad("[A23] %s rulings[%d] 必须是 mapping" % (name, i))
                continue
            miss = [k for k in ruling_keys if not valid(x.get(k))]
            if miss:
                bad("[A23] %s rulings[%d] 缺：%s" % (name, i, ",".join(miss)))
            if str(x.get("by") or "") != "apt-dir":
                bad("[A23] %s rulings[%d].by 必须是 apt-dir（裁决预算只计 DIR 裁决）" % (name, i))
            if not day(x.get("at")):
                bad("[A23] %s rulings[%d].at 不是 ISO 日期" % (name, i))
    if isinstance(rbg.get("max_per_spec"), int) and len(rul) > rbg.get("max_per_spec") \
            and not isinstance(esc, dict):
        bad("[A23] %s DIR 裁决 %d 次超预算 %d，未升级（改方案 / 降范围 / 接受风险）"
            % (name, len(rul), rbg.get("max_per_spec")))

    # ⑦ 效率预算（硬判据）：轮次 / 墙钟分钟 / 裁决次数 / 证据件数按台账核销。
    # 超支且最新一轮不是 PASS ⇒ 必须升级 DIR；已收口为 PASS 不罚（做完的事不追责）。
    bud = ev.get("budget")
    if not isinstance(bud, dict) or not bud:
        bad("[A23] %s 缺 budget（效率预算：%s）" % (name, "/".join(eb_keys)))
    else:
        gaps = [k for k in eb_keys
                if not (isinstance(bud.get(k), int) and not isinstance(bud.get(k), bool) and bud.get(k) > 0)]
        if gaps:
            bad("[A23] %s budget 缺或非正整数：%s" % (name, ",".join(gaps)))
        else:
            if isinstance(max_rounds, int) and bud["rounds"] > max_rounds:
                bad("[A23] %s budget.rounds=%d 比熔断上限 %d 更松：预算不得比熔断更松"
                    % (name, bud["rounds"], max_rounds))
            if isinstance(rbg.get("max_per_spec"), int) and bud["rulings"] > rbg.get("max_per_spec"):
                bad("[A23] %s budget.rulings=%d 比契约裁决上限 %d 更松：预算不得比上限更松"
                    % (name, bud["rulings"], rbg.get("max_per_spec")))
            used_rounds = len(rows)
            used_minutes = sum(int(r.get("minutes")) for r in rows
                               if isinstance(r.get("minutes"), int) and not isinstance(r.get("minutes"), bool))
            used_artifacts = len({str(r.get("evidence") or "").strip()
                                  for r in rows if valid(r.get("evidence"))})
            used_rulings = len(rul) if isinstance(rul, list) else 0
            over = []
            if used_rounds > bud["rounds"]:
                over.append("轮次 %d/%d" % (used_rounds, bud["rounds"]))
            if used_minutes > bud["wall_minutes"]:
                over.append("墙钟 %d/%d 分钟" % (used_minutes, bud["wall_minutes"]))
            if used_rulings > bud["rulings"]:
                over.append("裁决 %d/%d 次" % (used_rulings, bud["rulings"]))
            if used_artifacts > bud["artifacts"]:
                over.append("证据 %d/%d 件" % (used_artifacts, bud["artifacts"]))
            last_verdict = str(rows[-1].get("verdict") or "") if rows else ""
            if over and last_verdict != "PASS":
                if not isinstance(esc, dict) or not esc:
                    bad("[A23] %s 效率预算超支未升级：%s（最新一轮 %s，必须由 DIR 四选一：%s）"
                        % (name, "；".join(over), last_verdict or "无", "/".join(options)))
                else:
                    dec = str(esc.get("decision") or "").strip()
                    if dec not in set(options):
                        bad("[A23] %s 效率预算超支的 escalation.decision 非法：%r（允许 %s）"
                            % (name, dec, "/".join(options)))
                    if str(esc.get("by") or "") != "apt-dir":
                        bad("[A23] %s 效率预算超支的 escalation.by 必须是 apt-dir" % name)
                    if not day(esc.get("at")):
                        bad("[A23] %s 效率预算超支的 escalation.at 不是 ISO 日期" % name)
            elif over:
                ok_lines = ("预算超支但最新一轮 PASS（已收口，不追责）：%s" % "；".join(over))
                lines.append("OK\t[A23] %s %s" % (name, ok_lines))

if checked == 0:
    ok("A23 取证回路：无 device 轨 testplan，产物面 SKIP")
else:
    ok("A23 取证回路：已校验 %d 份 device 轨 testplan" % checked)

print("\n".join(lines))
sys.exit(1 if fail else 0)
PY
)"
A23_RC=$?

while IFS=$'\t' read -r tag msg; do
  [ -n "${tag:-}" ] || continue
  case "$tag" in
    OK)   ok "$msg" ;;
    FAIL) bad "$msg" ;;
  esac
done <<< "$A23_OUT"

# 解析段异常（无输出）不能当通过：门自己崩掉就是证据缺口。
[ -n "$A23_OUT" ] || bad "[A23] 取证回路检查未产出结果（Python 解析段异常）"
if [ "$A23_RC" != 0 ] && [ "$A23_RC" != 1 ]; then
  bad "[A23] 取证回路检查异常退出 rc=$A23_RC"
fi

exit "$fail"
