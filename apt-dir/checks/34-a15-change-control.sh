#!/usr/bin/env bash
# A15 AC 冻结 / 变更控制 / WIP。
#
# 判据：
#   - 任一 ticket 进入实施态时，同 seq 必须有 READY 的 testplan（第 1 节 readiness）且 ac_freeze=FROZEN；
#     （2026-12-08 small_change 独立通道：不引用 PRD/SPEC/acceptance_criteria 的小改票
#      不再「裸豁免」，改走必留独立产物 + 否定式不变量校验；引用了上游却无 plan 仍 FAIL。
#      证据形状以 artifacts/small-change.schema.yaml 为唯一来源，不是票内自填字段）#   - 当前 AC/PRD/SPEC sha 必须等于 plan 冻结值；变化时必须有 APPROVED change-order，
#     change-order 的 base 必须等于冻结值、new 必须等于当前值；
#   - 已开工 ticket 必须在纵向交付链或 approved change-order affected_tickets 内；
#   - 未登记的新票默认下一批，不能在当前轮夹带。
#   - 变更单结构以 artifacts/change-order.schema.yaml 为准（required + filename_pattern），
#     契约 change_control.required_fields 必须与之逐项一致（两处真相源即判红）。
set -u
. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"

# 变更单结构以 schema 为唯一来源（2026-12-06）：此前 A15 只读契约 `change_control.required_fields`，
# artifacts/change-order.schema.yaml 零消费者 —— 两份 13 项字段清单各自维护，改一处不报错。
SCHEMA="$REPO/apt-dir/artifacts/change-order.schema.yaml"
[ -f "$SCHEMA" ] || { bad "A15 缺 change-order schema：$SCHEMA"; exit 3; }

shopt -s nullglob
plan_files=("$ROOT"/docs/test/plan/*.tp*.yaml)
change_files=("$ROOT"/docs/dev/changes/*.chg*.yaml)
ticket_files=("$ROOT"/docs/dev/tickets/*.md)
shopt -u nullglob
if [ "${#plan_files[@]}" = 0 ] && [ "${#change_files[@]}" = 0 ] && [ "${#ticket_files[@]}" = 0 ]; then
  ok "A15 AC 冻结/变更控制：无 ticket/testplan/change-order，SKIP"
  exit 0
fi

python3 - "$CONTRACT_YAML" "$SCHEMA" "${plan_files[@]}" -- "${change_files[@]}" -- "${ticket_files[@]}" <<'PY'
import glob
import hashlib
import os
import re
import sys
import yaml

contract_path = sys.argv[1]
schema_path = sys.argv[2]
rest = sys.argv[3:]
sep1 = rest.index("--")
plan_paths = rest[:sep1]
rest = rest[sep1 + 1:]
sep2 = rest.index("--")
change_paths = rest[:sep2]
ticket_paths = rest[sep2 + 1:]
root = os.environ.get("APT_CHECK_ROOT", ".")
contract = yaml.safe_load(open(contract_path, encoding="utf-8")) or {}
schema = yaml.safe_load(open(schema_path, encoding="utf-8")) or {}
cc = contract.get("change_control") or {}
readiness = contract.get("verification_readiness") or {}
started_states = [str(x).upper() for x in (cc.get("started_ticket_states") or [])]
# P0-4（修订 2026-12-07）：不引用 PRD/SPEC / acceptance_criteria 的小改票不在冻结链内。
# 判据只看「 ticket 是否引用上游产物」，**不新增可自填的 AC 字段** —— 自填 AC 无人复核，
# A15 冻结链会形同虚设。引用了上游却无 READY plan 的票仍按下面逻辑 FAIL。
SPEC_REF = re.compile(r"docs/pd/(?:prd|spec)/|\bspc[0-9]{3}\b|acceptance_criteria", re.I)
freeze_states = set(str(x) for x in (cc.get("freeze_states") or []))
approved_status = str(cc.get("approved_status") or "APPROVED")
# 结构判据取自 schema；契约的同名清单只作一致性对照（不一致即判红，防两处真相源再次分叉）。
required_change = [str(x) for x in (schema.get("required") or [])]
contract_fields = [str(x) for x in (cc.get("required_fields") or [])]
change_pattern = str(schema.get("filename_pattern") or "")
change_dir = str(schema.get("dir") or "")
HEX64 = re.compile(r"^[0-9a-fA-F]{64}$")
fail = 0

def bad(msg):
    global fail
    print(f"FAIL A15 {msg}", file=sys.stderr)
    fail = 1

def text(v):
    return "" if v is None else str(v).strip()

# small_change 独立通道：契约声明 + schema 单一来源。缺声明/schema 即红（防通道被静默摘掉）。
sc = contract.get("small_change") or {}
if not sc:
    bad("契约缺 small_change 通道声明（独立证据产物 + 否定式不变量）")
sc_evidence_dir = str(sc.get("evidence_dir") or "docs/dev/evidence")
sc_required = [str(x) for x in (sc.get("required_evidence") or [])]
for need in ("dir_ack", "diff_review"):
    if need not in sc_required:
        bad(f"契约 small_change.required_evidence 缺 {need}")
sc_invariants = [str(x) for x in (sc.get("negative_invariants") or [])]
for inv in ("no_dir_ack_no_start", "no_diff_review_no_done",
            "stop_only_by_dir", "non_pass_verdict_no_pass_conclusion"):
    if inv not in sc_invariants:
        bad(f"契约 small_change.negative_invariants 缺 {inv}")
sc_rel = str(sc.get("schema") or "apt-dir/artifacts/small-change.schema.yaml")
_sc_candidates = [
    os.path.normpath(os.path.join(os.path.dirname(contract_path), sc_rel)),
    os.path.normpath(os.path.join(os.path.dirname(os.path.dirname(contract_path)), sc_rel)),
]
sc_schema_path = next((p for p in _sc_candidates if os.path.isfile(p)), _sc_candidates[0])
try:
    sc_schema = yaml.safe_load(open(sc_schema_path, encoding="utf-8")) or {}
except Exception as exc:
    bad(f"small_change schema 无法解析：{exc}")
    sc_schema = {}

def valid_list(v):
    return isinstance(v, list) and any(text(x) for x in v)

def sha_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

def seq_from_ticket(name):
    m = re.match(r"^([0-9]+)\.tck[0-9]{2}", name)
    if m:
        return m.group(1)
    m = re.match(r"^spc([0-9]+)\.tck[0-9]{2}", name)
    return m.group(1) if m else None

def ticket_id(name):
    m = re.match(r"^([0-9]+\.tck[0-9]{2})", name)
    if m:
        return m.group(1)
    m = re.match(r"^spc([0-9]+)\.(tck[0-9]{2})", name)
    return f"{m.group(1)}.{m.group(2)}" if m else os.path.splitext(name)[0]

def load_yaml(path, label):
    try:
        doc = yaml.safe_load(open(path, encoding="utf-8")) or {}
    except Exception as exc:
        bad(f"{label} {os.path.basename(path)} YAML 无法解析：{exc}")
        return {}
    return doc if isinstance(doc, dict) else {}

# ---- small_change 否定式不变量（2026-12-08）------------------------------------
SC_FIELDS = [str(x) for x in (sc_schema.get("required") or [])]
SC_MARKER = sc_schema.get("marker") or {}
SC_STOP = sc_schema.get("stop_marker") or {}
SC_DIFF = sc_schema.get("diff_review") or {}
SC_STOP_STATES = ("HOLD", "BLOCKED", "SUPERSEDED", "NOT-REPRODUCED",
                  "STOPPED", "CANCELLED", "ABORTED", "WITHDRAWN", "撤销", "停止")
SC_TERMINAL = ("DONE", "CLOSED", "MERGED")
DIFF_KIND = str(SC_DIFF.get("kind") or "diff-review")
DIFF_CONCLUSION = str(SC_DIFF.get("conclusion") or "PASS").upper()
DIFF_VERDICT_REQ = [str(x) for x in (SC_DIFF.get("verdict_required") or [])]
DIFF_FILE_RE = re.compile(str(SC_DIFF.get("filename_pattern") or r".*"))

def field_value(body, key):
    m = re.search(r"^\s*(?:[-*#]+\s*)*" + re.escape(key) + r"\s*[：:]\s*(\S.*)$", body, re.M)
    return text(m.group(1)) if m else ""

def has_value(body, key):
    v = field_value(body, key)
    return bool(v and v not in ("待填", "TBD", "N/A"))

def ac_tokens(value):
    return [t.lower() for t in re.split(r"[\s,，;；、]+", text(value)) if t and t not in ("待填", "TBD", "N/A")]

def ticket_commit(body, key="candidate_commit"):
    m = re.search(r"^\s*(?:[-*#]+\s*)*" + re.escape(key) + r"\s*[：:]\s*([0-9a-fA-F]{40})", body, re.M)
    return m.group(1).lower() if m else ""

def validate_small_ticket(seq, tid, name, status, body):
    """返回是否进入实施态（进了才做证据校验）。失败写 bad() 不抛异常。"""
    up = status.upper()
    cc = ticket_commit(body) or ticket_commit(body, "review_commit") or ticket_commit(body, "merge_commit")
    is_started = any(s and s in up for s in started_states) or bool(cc)
    if not is_started:
        return False
    ev_dir = os.path.join(root, sc_evidence_dir, seq)
    acks = sorted(p for p in glob.glob(os.path.join(ev_dir, "small-change-*.md")) if os.path.isfile(p))
    if not acks:
        bad(f"{name} 小改票无 DIR 承担证据（{sc_evidence_dir}/{seq}/small-change-*.md）")
        return True
    ack = open(acks[0], encoding="utf-8", errors="replace").read()
    for key in SC_FIELDS:
        if not has_value(ack, key):
            bad(f"{name} 小改证据缺字段「{key}」")
    marker_field = str(SC_MARKER.get("field") or "dir_confirmed")
    marker_value = str(SC_MARKER.get("value") or "apt-dir")
    if field_value(ack, marker_field).lower() != marker_value.lower():
        bad(f"{name} 小改证据缺 DIR 承担标记（须 {marker_field}: {marker_value}）")
    ticket_ac, ack_ac = ac_tokens(field_value(body, "判据")), ac_tokens(field_value(ack, "判据"))
    if not ticket_ac or not ack_ac or set(ticket_ac) != set(ack_ac):
        bad(f"{name} 小改证据 AC 列表与票面判据不一致（票面={ticket_ac} 证据={ack_ac}）")
    if any(s in up or s in status for s in SC_STOP_STATES):
        stop_field = str(SC_STOP.get("field") or "stop_requested_by")
        stop_value = str(SC_STOP.get("value") or "apt-dir")
        if field_value(ack, stop_field).lower() != stop_value.lower():
            bad(f"{name} 停止/撤销未由 DIR 发起（须 {stop_field}: {stop_value}）")
    terminal = (any(s in up for s in SC_TERMINAL)
                or bool(ticket_commit(body, "review_commit"))
                or bool(ticket_commit(body, "merge_commit")))
    if terminal:
        reviews = sorted(p for p in glob.glob(os.path.join(ev_dir, "diff-review-*.yaml"))
                         if os.path.isfile(p) and DIFF_FILE_RE.match(os.path.basename(p)))
        if not reviews:
            bad(f"{name} 小改票转 DONE 缺 diff review 判词（{sc_evidence_dir}/{seq}/diff-review-*.yaml）")
            return True
        doc = load_yaml(reviews[0], "diff-review")
        if text(doc.get("kind")) != DIFF_KIND:
            bad(f"{name} diff review 判词 kind 不是 {DIFF_KIND}")
        if text(doc.get("conclusion")).upper() != DIFF_CONCLUSION:
            bad(f"{name} diff review 判词 conclusion 不是 {DIFF_CONCLUSION}")
        if cc and text(doc.get("candidate_commit")).lower() != cc:
            bad(f"{name} diff review candidate_commit 与票面不一致")
        verdicts = [v for v in (doc.get("verdicts") or []) if isinstance(v, dict)]
        # 集合护栏（2026-12-08 analyst 复核 gap）：只遍历字段不够 —— verdicts: []
        # 或只判 1/2 AC 都能让小改票转 DONE 绿。正式链 A21 有等价护栏，这里补齐。
        # 只比 AC 集合，不比 ACK：ACK 的 AC 一致性已在上方独立产物校验，别混成一个真相源。
        if not verdicts:
            bad(f"{name} diff review 判词为空（verdicts 不能为空数组）")
        ticket_acs = {t for t in ac_tokens(field_value(body, "判据")) if re.fullmatch(r"\d+\.ac\d+", t)}
        verdict_acs = {text(v.get("ac")).lower() for v in verdicts}
        missing_acs = sorted(ticket_acs - verdict_acs)
        if missing_acs:
            bad(f"{name} diff review 判词缺 AC 覆盖（票面判据 {sorted(ticket_acs)}，缺失 {missing_acs}）")
        for v in verdicts:
            for key in DIFF_VERDICT_REQ:
                if not text(v.get(key)):
                    bad(f"{name} diff review 判词缺字段「{key}」")
            ev_path = text(v.get("evidence"))
            if ev_path and not os.path.isabs(ev_path) and not os.path.isfile(os.path.join(root, ev_path)):
                bad(f"{name} 判词证据路径不存在：{ev_path}")
        if any(text(v.get("verdict")).upper() != "PASS" for v in verdicts) and \
           text(doc.get("conclusion")).upper() == "PASS":
            bad(f"{name} 判词 INCONCLUSIVE/FAIL 但结论 PASS")
    return True

plans = {}
for p in plan_paths:
    doc = load_yaml(p, "plan")
    seq = text(doc.get("seq"))
    if seq:
        file_seq = re.match(r"^([0-9]+)\.tp[0-9]{2}-", os.path.basename(p))
        if not file_seq or file_seq.group(1).lstrip("0") != seq.lstrip("0"):
            bad(f"{os.path.basename(p)} 文件名 seq 与内容 seq={seq!r} 不一致")
        if seq in plans:
            bad(f"同一 seq 有多份 testplan：{seq}")
        # 2026-12-07 起 readiness 是 testplan 的第 1 节（第 2 节是用例表）。判据只读
        # 第 1 节的字段，这里把两节拉平成一份视图：readiness 打底、顶层覆盖，下面的
        # 判据就能直读 plan.get(...)，不必逐处改成 plan["readiness"]["..."]。
        view = dict(doc.get("readiness") or {})
        view.update({k: v for k, v in doc.items() if k not in ("readiness", "plan")})
        plans[seq] = (p, view)

# schema ↔ 契约一致性：两份清单必须逐项同序同值，否则改一处就静默分叉（旧病：schema 无人读）。
if required_change != contract_fields:
    only_schema = [x for x in required_change if x not in contract_fields]
    only_contract = [x for x in contract_fields if x not in required_change]
    detail = []
    if only_schema:
        detail.append("仅 schema：" + ",".join(only_schema))
    if only_contract:
        detail.append("仅契约：" + ",".join(only_contract))
    if not detail:
        detail.append("顺序不同")
    bad(f"change-order schema.required 与契约 change_control.required_fields 不一致（{'；'.join(detail)}）")
if not required_change:
    bad("change-order schema 未声明 required 字段")
# schema 的 dir 也必须与契约落点一致：两处声明不同目录时，A15 按契约找文件、A12 按 schema 找，互相看不见。
contract_dir = str(cc.get("artifact_dir") or "")
if change_dir and contract_dir and change_dir.strip("/") != contract_dir.strip("/"):
    bad(f"change-order schema.dir={change_dir!r} 与契约 change_control.artifact_dir={contract_dir!r} 不一致")

changes = []
change_re = re.compile(change_pattern) if change_pattern else None
for p in change_paths:
    doc = load_yaml(p, "change-order")
    if not doc:
        continue
    if change_re and not change_re.match(os.path.basename(p)):
        bad(f"{os.path.basename(p)} 文件名不符合 schema.filename_pattern")
    miss = [k for k in required_change if k not in doc]
    if miss:
        bad(f"{os.path.basename(p)} 缺字段：{','.join(miss)}")
    if text(doc.get("status")) != approved_status:
        continue
    for k in ("base_acceptance_criteria_sha256", "new_acceptance_criteria_sha256",
              "base_prd_sha256", "new_prd_sha256", "base_spec_sha256", "new_spec_sha256"):
        if not HEX64.match(text(doc.get(k))):
            bad(f"{os.path.basename(p)} {k} 不是 64 位十六进制")
    affected = doc.get("affected_tickets") or []
    if not isinstance(affected, list) or not affected:
        bad(f"{os.path.basename(p)} affected_tickets 不能为空")
    if not valid_list(doc.get("rerun_scope")):
        bad(f"{os.path.basename(p)} rerun_scope 不能为空")
    if not text(doc.get("baseline_changes")):
        bad(f"{os.path.basename(p)} baseline_changes 不能为空")
    if text(doc.get("approved_by")) != "apt-dir":
        bad(f"{os.path.basename(p)} approved_by 必须是 apt-dir")
    changes.append((p, doc))

started = []
small_checked = []
for p in ticket_paths:
    name = os.path.basename(p)
    seq = seq_from_ticket(name)
    if not seq:
        continue
    body = open(p, encoding="utf-8", errors="replace").read()
    m = re.search(r"^\s*(?:[-*#]+\s*)*状态\s*[：:]\s*(.+)$", body, re.M)
    status = text(m.group(1)) if m else ""
    has_spec_ref = bool(SPEC_REF.search(body) or re.search(r"^spc[0-9]{3}\.tck", name, re.I))
    declared_small = bool(re.search(
        r"^\s*(?:[-*#]+\s*)*(?:通道|类型)\s*[：:]\s*(?:small[_\- ]?change|小改)", body, re.I | re.M))
    if declared_small and has_spec_ref:
        bad(f"{name} 引用 PRD/SPEC 却标小改通道（须回冻结链）")
    # 2026-12-08：小改票不再裸豁免，改走独立产物 + 否定式不变量。
    if not has_spec_ref:
        if validate_small_ticket(seq, ticket_id(name), name, status, body):
            small_checked.append(name)
        continue
    is_started = any(s and s in status.upper() for s in started_states)
    if re.search(r"^\s*(?:candidate_commit|review_commit|merge_commit|evidence_commit)\s*[：:]\s*[0-9a-fA-F]{40}", body, re.M):
        is_started = True
    if is_started:
        started.append((seq, ticket_id(name), p, status))

if not started:
    if fail == 0:
        extra = f" 小改通道={len(small_checked)}" if small_checked else ""
        print(f"OK A15 AC 冻结/变更控制：无已开工冻结链 ticket（plans={len(plans)} changes={len(changes)}{extra}）")
    sys.exit(fail)

started_by_seq = {}
for row in started:
    started_by_seq.setdefault(row[0], []).append(row)

for seq, rows in sorted(started_by_seq.items()):
    if seq not in plans:
        bad(f"seq={seq} 已有实施态 ticket，但没有 readiness plan")
        continue
    plan_path, plan = plans[seq]
    if text(plan.get("status")) != "READY":
        bad(f"{os.path.basename(plan_path)} 不是 READY，但 seq={seq} 已开工")
    acc_rel = text(plan.get("acceptance_criteria"))
    acc_path = acc_rel if os.path.isabs(acc_rel) else os.path.join(root, acc_rel)
    if not os.path.isfile(acc_path):
        bad(f"{os.path.basename(plan_path)} 指向的 acceptance_criteria 不存在：{acc_rel}")
        continue
    current_acc_sha = sha_file(acc_path)
    frozen_acc_sha = text((plan.get("ac_freeze") or {}).get("acceptance_criteria_sha256")).lower()
    prd_rel = text(plan.get("prd"))
    prd_path = prd_rel if os.path.isabs(prd_rel) else os.path.join(root, prd_rel)
    if not os.path.isfile(prd_path):
        bad(f"{os.path.basename(plan_path)} 指向的 PRD 不存在：{prd_rel}")
        continue
    current_prd_sha = sha_file(prd_path)
    frozen_prd_sha = text((plan.get("ac_freeze") or {}).get("prd_sha256")).lower()
    spec_rel = text(plan.get("spec"))
    spec_path = spec_rel if os.path.isabs(spec_rel) else os.path.join(root, spec_rel)
    if not os.path.isfile(spec_path):
        bad(f"{os.path.basename(plan_path)} 指向的 SPEC 不存在：{spec_rel}")
        continue
    current_sha = sha_file(spec_path)
    frozen_sha = text((plan.get("ac_freeze") or {}).get("spec_sha256")).lower()
    spec_changed = frozen_sha != current_sha
    prd_changed = frozen_prd_sha != current_prd_sha
    acc_changed = frozen_acc_sha != current_acc_sha
    if spec_changed or prd_changed or acc_changed:
        matching = []
        for _p, doc in changes:
            if text(doc.get("seq")) != seq:
                continue
            if text(doc.get("new_acceptance_criteria_sha256")).lower() != current_acc_sha:
                continue
            if text(doc.get("new_prd_sha256")).lower() != current_prd_sha:
                continue
            if text(doc.get("new_spec_sha256")).lower() != current_sha:
                continue
            if text(doc.get("base_acceptance_criteria_sha256")).lower() != frozen_acc_sha:
                continue
            if text(doc.get("base_prd_sha256")).lower() != frozen_prd_sha:
                continue
            if text(doc.get("base_spec_sha256")).lower() != frozen_sha:
                continue
            matching.append(doc)
        if not matching:
            bad(f"seq={seq} PRD/SPEC 在冻结后变化，但没有 APPROVED change-order 指向当前 sha")

    freeze = plan.get("ac_freeze") or {}
    state = text(freeze.get("state"))
    if state not in freeze_states:
        bad(f"{os.path.basename(plan_path)} ac_freeze.state 非法：{state!r}")
    elif state != "FROZEN":
        bad(f"seq={seq} 已开工但 ac_freeze 仍是 {state}")
    first_ticket = text(freeze.get("first_de_ticket"))
    planned = set()
    for stage in plan.get("delivery_chain") or []:
        if isinstance(stage, dict):
            planned.update(text(x) for x in (stage.get("tickets") or []) if text(x))
    if first_ticket and first_ticket not in planned:
        bad(f"{os.path.basename(plan_path)} first_de_ticket 不在 delivery_chain：{first_ticket}")

    allowed = set(planned)
    for _p, doc in changes:
        if text(doc.get("seq")) == seq and text(doc.get("status")) == approved_status:
            allowed.update(text(x) for x in (doc.get("affected_tickets") or []) if text(x))
    for _seq, tid, p, status in rows:
        if tid not in allowed:
            bad(f"{os.path.basename(p)} 不在 {seq} 的计划交付链或 APPROVED 变更单内"
                f"（status={status!r}；本轮新范围必须进入下一批）")

if fail == 0:
    print(f"OK A15 AC 冻结/变更控制：started={len(started)} plans={len(plans)} changes={len(changes)}"
          f" 小改通道={len(small_checked)}")
sys.exit(fail)
PY
rc=$?
if [ "$rc" = 0 ]; then
  ok "A15 AC 冻结/变更控制：校验通过"
else
  bad "A15 AC 冻结/变更控制：有冻结/WIP/变更单违规（见上）"
fi
exit "$rc"
