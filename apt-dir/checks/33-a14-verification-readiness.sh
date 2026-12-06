#!/usr/bin/env bash
# A14 验证就绪矩阵（Verification Readiness Gate）。
#
# 门读真实产物 docs/dev/verification/{seq}.vrg-*.yaml，要求：
#   - SPEC AC 与 PRD/确认 AC 双向一致，且每个 AC 都有一条判定面、没有 MISSING；
#   - software 轨：AC 判定面、纵向交付链、AC 冻结与 WIP 齐全；
#   - device 轨额外要求目标设备矩阵与 ABBA 实验协议；
#   - 无 plan 时 SKIP；有 plan 但 READY/BLOCKED 不自洽时 FAIL。
# 边界：READY plan 在首张 DE 开工前可保持 ARMED；首张 DE 开工后 A15 要求 FROZEN。
#       A14 本身不强制 READY⇒FROZEN；TE 执行时必须同时满足 READY + FROZEN。
set -u
. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"

SCHEMA="$REPO/apt-dir/artifacts/verification-readiness.schema.yaml"
[ -f "$SCHEMA" ] || { bad "A14 缺 readiness schema：$SCHEMA"; exit 3; }

shopt -s nullglob
files=("$ROOT"/docs/dev/verification/*.vrg-*.yaml)
shopt -u nullglob
if [ "${#files[@]}" = 0 ]; then
  ok "A14 验证就绪矩阵：无 readiness 产物，SKIP"
  exit 0
fi

python3 - "$CONTRACT_YAML" "$SCHEMA" "${files[@]}" <<'PY'
import hashlib
import os
import re
import sys
import yaml

contract_path, schema_path, *paths = sys.argv[1:]
contract = yaml.safe_load(open(contract_path, encoding="utf-8")) or {}
schema = yaml.safe_load(open(schema_path, encoding="utf-8")) or {}
policy = contract.get("verification_readiness") or {}
required = schema.get("required") or []
track_required = schema.get("track_required") or {}
surface_required = schema.get("surface_required") or []
stage_required = schema.get("delivery_stage_required") or []
protocol_required = schema.get("protocol_required") or []
freeze_required = schema.get("freeze_required") or []
out_of_scope_required = schema.get("out_of_scope_required") or []
statuses = set(policy.get("statuses") or [])
surface_states = set(policy.get("surface_states") or [])
blocking_states = set(policy.get("blocking_surface_states") or [])
filename_re = re.compile(schema.get("filename_pattern") or r".*")
PLACEHOLDERS = {"", "-", "TBD", "待填", "N/A", "n/a"}
HEX64 = re.compile(r"^[0-9a-fA-F]{64}$")
fail = 0
seen_seqs = set()

def bad(msg):
    global fail
    print(f"FAIL A14 {msg}", file=sys.stderr)
    fail = 1

def text(v):
    return "" if v is None else str(v).strip()

def valid(v):
    return text(v) not in PLACEHOLDERS

def sha_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

for path in paths:
    name = os.path.basename(path)
    if not filename_re.match(name):
        bad(f"{name} 文件名不符合 readiness 命名契约")
        continue
    try:
        doc = yaml.safe_load(open(path, encoding="utf-8")) or {}
    except Exception as exc:
        bad(f"{name} YAML 无法解析：{exc}")
        continue
    if not isinstance(doc, dict):
        bad(f"{name} 顶层必须是 mapping")
        continue
    track = text(doc.get("track"))
    if track not in track_required:
        bad(f"{name} track 必须是 software|device：{track!r}")
        continue
    missing = [k for k in required + list(track_required.get(track) or []) if k not in doc]
    if missing:
        bad(f"{name} 缺顶层字段：{','.join(missing)}")
        continue
    seq = text(doc.get("seq"))
    filename_seq = re.match(r"^([0-9]+)\.vrg-", name)
    if not seq.isdigit():
        bad(f"{name} seq 必须是数字：{seq!r}")
    elif not filename_seq or filename_seq.group(1).lstrip("0") != seq.lstrip("0"):
        bad(f"{name} 文件名 seq 与内容 seq={seq!r} 不一致")
    if seq and seq in seen_seqs:
        bad(f"{name} 同一 seq 有多份 readiness plan：{seq}")
    if seq:
        seen_seqs.add(seq)
    status = text(doc.get("status"))
    if status not in statuses:
        bad(f"{name} status 非法：{status!r}")
    elif status != "READY":
        bad(f"{name} status={status}，未就绪计划不得进入实现线")
    if text(doc.get("created_by")) != "apt-testplanner":
        bad(f"{name} created_by 必须是 apt-testplanner")
    if text(doc.get("approved_by")) != "apt-dir":
        bad(f"{name} approved_by 必须是 apt-dir")

    acc_rel = text(doc.get("acceptance_criteria"))
    acc_path = acc_rel if os.path.isabs(acc_rel) else os.path.join(os.environ.get("APT_CHECK_ROOT", "."), acc_rel)
    if not os.path.isfile(acc_path):
        bad(f"{name} acceptance_criteria 不存在：{acc_rel}")
        continue
    acc_doc = yaml.safe_load(open(acc_path, encoding="utf-8")) or {}
    if text(acc_doc.get("status")) != "CONFIRMED":
        bad(f"{name} acceptance_criteria 不是 CONFIRMED")
    if text(acc_doc.get("confirmed_by")) != "user":
        bad(f"{name} acceptance_criteria 未经用户确认")
    current_acc_sha = sha_file(acc_path)
    declared_acc_sha = text(doc.get("acceptance_criteria_sha256"))
    if not HEX64.match(declared_acc_sha):
        bad(f"{name} acceptance_criteria_sha256 不是 64 位十六进制")
    elif declared_acc_sha.lower() != current_acc_sha:
        bad(f"{name} acceptance_criteria_sha256 与当前确认件不一致（需变更单并由 A15 放行）")
    acc_ids = {text(item.get("id")) for item in (acc_doc.get("items") or []) if isinstance(item, dict)}

    prd_rel = text(doc.get("prd"))
    prd_path = prd_rel if os.path.isabs(prd_rel) else os.path.join(os.environ.get("APT_CHECK_ROOT", "."), prd_rel)
    if not os.path.isfile(prd_path):
        bad(f"{name} PRD 不存在：{prd_rel}")
        continue
    current_prd_sha = sha_file(prd_path)
    declared_prd_sha = text(doc.get("prd_sha256"))
    if not HEX64.match(declared_prd_sha):
        bad(f"{name} prd_sha256 不是 64 位十六进制")
    elif declared_prd_sha.lower() != current_prd_sha:
        bad(f"{name} prd_sha256 与当前 PRD 不一致（需变更单并由 A15 放行）")

    spec_rel = text(doc.get("spec"))
    spec_path = spec_rel if os.path.isabs(spec_rel) else os.path.join(os.environ.get("APT_CHECK_ROOT", "."), spec_rel)
    if not os.path.isfile(spec_path):
        bad(f"{name} SPEC 不存在：{spec_rel}")
        continue
    current_sha = sha_file(spec_path)
    declared_sha = text(doc.get("spec_sha256"))
    if not HEX64.match(declared_sha):
        bad(f"{name} spec_sha256 不是 64 位十六进制")
    elif declared_sha.lower() != current_sha:
        bad(f"{name} spec_sha256 与当前 SPEC 不一致（需变更单并由 A15 放行）")

    if track == "device":
        devices = doc.get("device_matrix")
        if not isinstance(devices, list) or not devices:
            bad(f"{name} device_matrix 不能为空")
        else:
            for i, dev in enumerate(devices, 1):
                if not isinstance(dev, dict):
                    bad(f"{name} device_matrix[{i}] 必须是 mapping")
                    continue
                for key in ("id", "model", "os", "role", "capability_evidence"):
                    if not valid(dev.get(key)):
                        bad(f"{name} device_matrix[{i}] 缺 {key}")

    prd_text = open(prd_path, encoding="utf-8", errors="replace").read()
    spec_text = open(spec_path, encoding="utf-8", errors="replace").read()
    ac_re = re.compile(r"(?<![A-Za-z0-9_.])0*" + re.escape(seq) + r"\.ac[0-9]{2}[a-z]?(?![A-Za-z0-9_.])")
    prd_acs = sorted(set(ac_re.findall(prd_text)))
    spec_acs = sorted(set(ac_re.findall(spec_text)))
    if not prd_acs:
        bad(f"{name} PRD 未识别到任何 {seq}.acNN 判据")
    if prd_acs and acc_ids and set(prd_acs) != acc_ids:
        bad(f"{name} PRD AC 与确认件不一致：prd={','.join(sorted(prd_acs))} acc={','.join(sorted(acc_ids))}")
    if not spec_acs:
        bad(f"{name} SPEC 未识别到任何 {seq}.acNN 判据")
    elif prd_acs and set(spec_acs) != set(prd_acs):
        bad(f"{name} SPEC AC 与 PRD AC 不一致：spec={','.join(spec_acs)} prd={','.join(prd_acs)}")
    rows = doc.get("surfaces")
    prd_seen = set()
    spec_seen = set()
    if not isinstance(rows, list) or not rows:
        bad(f"{name} surfaces 不能为空")
    else:
        for i, row in enumerate(rows, 1):
            if not isinstance(row, dict):
                bad(f"{name} surfaces[{i}] 必须是 mapping")
                continue
            miss = [k for k in surface_required if not valid(row.get(k))]
            if miss:
                bad(f"{name} surfaces[{i}] 缺：{','.join(miss)}")
            prd_ac = text(row.get("prd_ac"))
            if prd_ac not in prd_acs:
                bad(f"{name} surfaces[{i}] prd_ac 不在 PRD：{prd_ac}")
            prd_seen.add(prd_ac)
            mapped = row.get("spec_acs")
            if not isinstance(mapped, list) or not mapped:
                bad(f"{name} surfaces[{i}] spec_acs 不能为空")
                mapped = []
            mapped_text = [text(spec_ac) for spec_ac in mapped]
            if prd_ac not in mapped_text:
                bad(f"{name} surfaces[{i}] prd_ac 未映射到对应 spec_ac：{prd_ac}")
            for spec_ac in mapped_text:
                if spec_ac not in spec_acs:
                    bad(f"{name} surfaces[{i}] spec_ac 不在 SPEC：{spec_ac}")
                spec_seen.add(spec_ac)
            state = text(row.get("state"))
            if state not in surface_states:
                bad(f"{name} {prd_ac} state 非法：{state!r}")
            if state in blocking_states:
                bad(f"{name} {prd_ac} 判定面仍缺失：{state}")
            if state == "OUT-OF-SCOPE":
                miss_scope = [k for k in out_of_scope_required if not valid(row.get(k))]
                if miss_scope:
                    bad(f"{name} {prd_ac} OUT-OF-SCOPE 缺：{','.join(miss_scope)}")
    missing_prd = [ac for ac in prd_acs if ac not in prd_seen]
    missing_spec = [ac for ac in spec_acs if ac not in spec_seen]
    if missing_prd:
        bad(f"{name} 漏 PRD AC 映射：{','.join(missing_prd)}")
    if missing_spec:
        bad(f"{name} 漏 SPEC AC 判定面：{','.join(missing_spec)}")

    chain = doc.get("delivery_chain")
    if not isinstance(chain, list) or not chain:
        bad(f"{name} delivery_chain 不能为空")
    else:
        first = chain[0] if isinstance(chain[0], dict) else {}
        if text(first.get("type")) != "walking-skeleton":
            bad(f"{name} delivery_chain 第一阶段必须是 walking-skeleton")
        planned = set()
        for i, stage in enumerate(chain, 1):
            if not isinstance(stage, dict):
                bad(f"{name} delivery_chain[{i}] 必须是 mapping")
                continue
            miss = [k for k in stage_required if not valid(stage.get(k))]
            if miss:
                bad(f"{name} delivery_chain[{i}] 缺：{','.join(miss)}")
            tickets = stage.get("tickets") or []
            if not isinstance(tickets, list):
                bad(f"{name} delivery_chain[{i}].tickets 必须是列表")
                continue
            for t in tickets:
                ts = text(t)
                if not re.match(r"^0*" + re.escape(seq) + r"\.tck[0-9]{2}$", ts):
                    bad(f"{name} 非法计划票号：{ts}")
                    continue
                if ts in planned:
                    bad(f"{name} 计划票号重复：{ts}")
                planned.add(ts)
        if not planned:
            bad(f"{name} delivery_chain 未登记任何计划票")

    freeze = doc.get("ac_freeze") or {}
    if not isinstance(freeze, dict):
        bad(f"{name} ac_freeze 必须是 mapping")
    else:
        miss = [k for k in freeze_required if not valid(freeze.get(k))]
        if miss:
            bad(f"{name} ac_freeze 缺：{','.join(miss)}")
        if text(freeze.get("state")) not in set(contract.get("change_control", {}).get("freeze_states") or []):
            bad(f"{name} ac_freeze.state 非法：{freeze.get('state')!r}")
        if text(freeze.get("acceptance_criteria_sha256")).lower() != current_acc_sha:
            bad(f"{name} ac_freeze.acceptance_criteria_sha256 与当前确认件不一致")
        if text(freeze.get("prd_sha256")).lower() != current_prd_sha:
            bad(f"{name} ac_freeze.prd_sha256 与当前 PRD 不一致")
        if text(freeze.get("spec_sha256")).lower() != current_sha:
            bad(f"{name} ac_freeze.spec_sha256 与当前 SPEC 不一致")

    wip = doc.get("wip_policy") or {}
    if not isinstance(wip, dict):
        bad(f"{name} wip_policy 必须是 mapping")
    else:
        if text(wip.get("new_scope")) != "next_batch":
            bad(f"{name} wip_policy.new_scope 必须是 next_batch")
        if wip.get("verification_debt_only") is not True:
            bad(f"{name} wip_policy.verification_debt_only 必须为 true")

    if track == "device":
        proto = doc.get("experiment_protocol") or {}
        if not isinstance(proto, dict):
            bad(f"{name} experiment_protocol 必须是 mapping")
        else:
            miss = [k for k in protocol_required if not valid(proto.get(k))]
            if miss:
                bad(f"{name} experiment_protocol 缺：{','.join(miss)}")
            expected = policy.get("required_protocol") or {}
            for key in ("same_window", "same_apk", "same_scene"):
                if expected.get(key) is True and proto.get(key) is not True:
                    bad(f"{name} experiment_protocol.{key} 必须为 true")
            for key in ("order", "thermal", "frequency"):
                if expected.get(key) and text(proto.get(key)) != text(expected.get(key)):
                    bad(f"{name} experiment_protocol.{key} 必须是 {expected.get(key)}")
            if expected.get("raw_evidence_commit_required") is True and proto.get("raw_evidence_commit_required") is not True:
                bad(f"{name} 原始证据必须要求随票 commit")
            if expected.get("exclusion_rules_required") and not proto.get("exclusion_rules"):
                bad(f"{name} experiment_protocol.exclusion_rules 不能为空")

if fail == 0:
    print(f"OK A14 验证就绪矩阵：{len(paths)} 份 plan 通过")
sys.exit(fail)
PY
rc=$?
if [ "$rc" = 0 ]; then
  ok "A14 验证就绪矩阵：校验通过"
else
  bad "A14 验证就绪矩阵：有缺失或不一致（见上）"
fi
exit "$rc"
