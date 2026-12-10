#!/usr/bin/env bash
# A16 —— AC ↔ SPEC 覆盖与 ticket AC 引用校验（2026-12-10 删除 PRD 后重写）。
#
# 判据（单一来源 artifacts/acceptance-criteria.schema.yaml + 契约 acceptance_criteria.ac_reference_key）：
#   ① 每个 CONFIRMED acceptance_criteria 条目必须被同 seq 的 SPEC 正文引用；
#   ② SPEC 引用的 {seq}.acNN 必须存在且状态为 CONFIRMED；
#   ③ ticket 引用的 {seq}.acNN 必须存在（存在性，不要求 CONFIRMED —— ticket 可先草拟）。
# 任一不满足 ⇒ rc=1。无 SPEC 产物时 SKIP（文案「无 SPEC 产物」）。
set -u
. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"

SCHEMA="$REPO/apt-dir/artifacts/acceptance-criteria.schema.yaml"
[ -f "$SCHEMA" ] || { bad "A16 缺 acceptance criteria schema：$SCHEMA"; exit 3; }

shopt -s nullglob
specs=("$ROOT"/docs/pd/spec/*.spc-*.md)
accs=("$ROOT"/docs/pd/acceptance/*.acc-*.yaml)
tickets=("$ROOT"/docs/dev/tickets/*.md)
shopt -u nullglob
if [ "${#specs[@]}" = 0 ]; then
  ok "A16 acceptance_criteria：无 SPEC 产物，SKIP"
  exit 0
fi

python3 - "$CONTRACT_YAML" "$SCHEMA" "${specs[@]}" -- "${accs[@]}" -- "${tickets[@]}" <<'PY'
import os
import re
import sys
import yaml

contract_path, schema_path = sys.argv[1:3]
rest = sys.argv[3:]
sep1 = rest.index("--")
spec_paths = rest[:sep1]
rest = rest[sep1 + 1:]
sep2 = rest.index("--")
acc_paths = rest[:sep2]
ticket_paths = rest[sep2 + 1:]
root = os.environ.get("APT_CHECK_ROOT", ".")
contract = yaml.safe_load(open(contract_path, encoding="utf-8")) or {}
schema = yaml.safe_load(open(schema_path, encoding="utf-8")) or {}
policy = contract.get("acceptance_criteria") or {}
required = schema.get("required") or []
item_required = schema.get("item_required") or policy.get("item_required") or []
scope_values = set(schema.get("scope_values") or ["IN_SCOPE", "OUT_OF_SCOPE"])
statuses = set(policy.get("statuses") or [])
confirmed_status = str(policy.get("confirmed_status") or "CONFIRMED")
confirmed_by = str(policy.get("confirmed_by") or "user")
ac_key = str(policy.get("ac_reference_key") or "acceptance_criteria")
file_re = re.compile(schema.get("filename_pattern") or r".*")
file_seq_re = re.compile(r"^([0-9]+)\.acc-.+-[0-9]{6}T[0-9]{4}-(V[0-9]+)\.yaml$")
confirmed_at_re = re.compile(
    r"^(?:[0-9]{6}T[0-9]{4}|"
    r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}"
    r"(?::[0-9]{2}(?:\.[0-9]+)?)?(?:Z|[+-][0-9]{2}:[0-9]{2})?)$"
)
PLACEHOLDERS = {"", "-", "TBD", "待填", "N/A", "n/a"}
fail = 0

def bad(msg):
    global fail
    print(f"FAIL A16 {msg}", file=sys.stderr)
    fail = 1

def text(v):
    return "" if v is None else str(v).strip()

def valid(v):
    if isinstance(v, list):
        return bool(v)
    return text(v) not in PLACEHOLDERS

def id_set(ids, seq):
    return {i for i in ids if re.fullmatch(r"0*" + re.escape(seq) + r"\.ac[0-9]{2}[a-z]?", i)}

# 索引 AC：seq → {confirmed_ids, all_ids, doc}
by_seq = {}
out_of_scope_by_seq = {}
for path in acc_paths:
    name = os.path.basename(path)
    if not file_re.match(name):
        bad(f"{name} 文件名不符合 acceptance criteria 命名契约")
        continue
    fm = file_seq_re.match(name)
    try:
        doc = yaml.safe_load(open(path, encoding="utf-8")) or {}
    except Exception as exc:
        bad(f"{name} YAML 无法解析：{exc}")
        continue
    seq = text(doc.get("seq"))
    if not seq:
        bad(f"{name} 缺 seq")
        continue
    if fm and fm.group(1) != seq:
        bad(f"{name} 文件名 seq={fm.group(1)} 与内容 seq={seq} 不一致")
    version = text(doc.get("version"))
    if fm and version != fm.group(2):
        bad(f"{name} 文件名 version={fm.group(2)} 与内容 version={version!r} 不一致")
    status = text(doc.get("status"))
    if status not in statuses:
        bad(f"{name} status 非法：{status!r}")
    items = doc.get("items")
    if not isinstance(items, list) or not items:
        bad(f"{name} items 不能为空")
        items = []
    ids = set()
    for i, item in enumerate(items, 1):
        if not isinstance(item, dict):
            bad(f"{name} items[{i}] 必须是 mapping")
            continue
        miss = [k for k in item_required if not valid(item.get(k))]
        if miss:
            bad(f"{name} items[{i}] 缺：{','.join(miss)}")
        ac = text(item.get("id"))
        if not re.match(r"^0*" + re.escape(seq) + r"\.ac[0-9]{2}[a-z]?$", ac):
            bad(f"{name} items[{i}] id 非法：{ac}")
        if ac in ids:
            bad(f"{name} AC 重复：{ac}")
        ids.add(ac)
        scope = text(item.get("scope"))
        if scope not in scope_values:
            bad(f"{name} {ac} scope 非法：{scope!r}")
        if scope == "OUT_OF_SCOPE":
            out_of_scope_by_seq.setdefault(seq, set()).add(ac)
            if not valid(item.get("out_of_scope_reason")):
                bad(f"{name} {ac} OUT_OF_SCOPE 缺理由")
    slot = by_seq.setdefault(seq, {"confirmed": set(), "all": set(), "docs": [], "meta": []})
    slot["all"] |= ids
    slot["docs"].append(path)
    if status == confirmed_status:
        # 确认件的字段级校验（只有 CONFIRMED 才要求完整批准信息）
        miss = [k for k in required if k not in doc or not valid(doc.get(k))]
        if miss:
            bad(f"{name} 缺字段：{','.join(miss)}")
        if text(doc.get("confirmed_by")) != confirmed_by:
            bad(f"{name} confirmed_by 必须是 {confirmed_by}")
        if not confirmed_at_re.match(text(doc.get("confirmed_at"))):
            bad(f"{name} confirmed_at 非法：{text(doc.get('confirmed_at'))!r}")
        if not valid(doc.get("source")):
            bad(f"{name} source 不能为空")
        slot["confirmed"] |= ids
        slot["meta"].append((path, doc, ids))

for seq, slot in by_seq.items():
    if len(slot["meta"]) > 1:
        names = ",".join(os.path.basename(p) for p, _, _ in slot["meta"])
        bad(f"seq={seq} 有多份 CONFIRMED acceptance_criteria（旧版必须标 SUPERSEDED）：{names}")

ac_re = re.compile(r"(?<![A-Za-z0-9_.])[0-9]+\.ac[0-9]{2}[a-z]?(?![A-Za-z0-9_.])")

# ① CONFIRMED AC 必须被同 seq SPEC 引用；② SPEC 引用的 AC 必须存在且 CONFIRMED
for spec_path in spec_paths:
    name = os.path.basename(spec_path)
    m = re.match(r"^([0-9]+)\.spc-", name)
    if not m:
        continue
    seq = m.group(1)
    text_body = open(spec_path, encoding="utf-8", errors="replace").read()
    ref_re = re.compile(r"^\s*(?:[-*#]+\s*)*" + re.escape(ac_key) + r"\s*[：:]\s*(\S.*)$", re.M | re.I)
    rm = ref_re.search(text_body)
    if not rm:
        bad(f"{name} 缺 {ac_key} 引用")
    else:
        ref = rm.group(1).strip().strip("`")
        candidates = [p for p, _, _ in by_seq.get(seq, {}).get("meta", [])]
        if candidates:
            acc_rel = os.path.relpath(candidates[0], root)
            if acc_rel not in ref and os.path.basename(candidates[0]) not in ref:
                bad(f"{name} {ac_key} 引用未指向 {acc_rel}")
    spec_ids = id_set(set(ac_re.findall(text_body)), seq)
    slot = by_seq.get(seq, {"confirmed": set(), "all": set()})
    missing = sorted(slot["confirmed"] - spec_ids)
    # B2a：SPEC 可提到本期不做（OUT_OF_SCOPE）的 AC；既非 CONFIRMED 也非 OUT_OF_SCOPE 仍红。
    allowed = slot["confirmed"] | out_of_scope_by_seq.get(seq, set())
    extra = sorted(spec_ids - allowed)
    if missing:
        bad(f"{name} 漏已确认 AC：{','.join(missing)}")
    if extra:
        bad(f"{name} 出现未确认/不存在 AC：{','.join(extra)}")

# ③ ticket 引用的 AC 必须存在（ANY status）
for tpath in ticket_paths:
    tn = os.path.basename(tpath)
    tkm = re.match(r"^(?:spc)?([0-9]+)\.tck[0-9]{2}", tn)
    if not tkm:
        continue
    seq = tkm.group(1)
    body = open(tpath, encoding="utf-8", errors="replace").read()
    for ac in sorted(id_set(set(ac_re.findall(body)), seq)):
        if ac not in by_seq.get(seq, {}).get("all", set()):
            bad(f"{tn} 引用不存在的 AC：{ac}")

if fail == 0:
    print(f"OK A16 AC↔SPEC 覆盖：{len(spec_paths)} 份 SPEC、{len(acc_paths)} 份 AC 校验通过")
sys.exit(fail)
PY
rc=$?
if [ "$rc" = 0 ]; then
  ok "A16 AC↔SPEC 覆盖：确认件与 SPEC/ticket 引用一致"
else
  bad "A16 AC↔SPEC 覆盖缺失或引用不一致（见上）"
fi
exit "$rc"
