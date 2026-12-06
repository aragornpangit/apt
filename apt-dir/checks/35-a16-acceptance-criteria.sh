#!/usr/bin/env bash
# A16 PRD 前置验收标准确认。
#
# 判据：
#   - 存在 PRD 时，同 seq 必须有 CONFIRMED acceptance_criteria；
#   - confirmed_by=user，确认时间符合 ISO 8601 或 {YYMMDD}T{HHMM}；
#   - 每个 item 的用户结果、步骤、通过/失败条件、证据预期与范围齐全；
#   - PRD 必须显式引用该确认件，且 AC 集合与确认件双向一致。
set -u
. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"

SCHEMA="$REPO/apt-dir/artifacts/acceptance-criteria.schema.yaml"
[ -f "$SCHEMA" ] || { bad "A16 缺 acceptance criteria schema：$SCHEMA"; exit 3; }

shopt -s nullglob
prds=("$ROOT"/docs/pd/prd/prd*.md)
accs=("$ROOT"/docs/pd/acceptance/*.acc-*.yaml)
shopt -u nullglob
if [ "${#prds[@]}" = 0 ]; then
  ok "A16 acceptance_criteria：无 PRD 产物，SKIP"
  exit 0
fi

python3 - "$CONTRACT_YAML" "$SCHEMA" "${prds[@]}" -- "${accs[@]}" <<'PY'
import os
import re
import sys
import yaml

contract_path, schema_path = sys.argv[1:3]
rest = sys.argv[3:]
sep = rest.index("--")
prd_paths = rest[:sep]
acc_paths = rest[sep + 1:]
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

by_seq = {}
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
    by_seq.setdefault(seq, []).append((path, doc))

for prd_path in prd_paths:
    name = os.path.basename(prd_path)
    m = re.match(r"^prd([0-9]+)-", name)
    if not m:
        continue
    seq = m.group(1)
    candidates = by_seq.get(seq, [])
    confirmed = []
    for path, doc in candidates:
        if text(doc.get("status")) == confirmed_status:
            confirmed.append((path, doc))
    if not confirmed:
        bad(f"{name} 存在但 seq={seq} 没有 CONFIRMED acceptance_criteria")
        continue
    if len(confirmed) > 1:
        names = ",".join(os.path.basename(p) for p, _ in confirmed)
        bad(f"{name} seq={seq} 有多份 CONFIRMED acceptance_criteria（旧版必须标 SUPERSEDED）：{names}")
        continue
    acc_path, acc = confirmed[0]
    acc_rel = os.path.relpath(acc_path, root)
    miss = [k for k in required if k not in acc or not valid(acc.get(k))]
    if miss:
        bad(f"{os.path.basename(acc_path)} 缺字段：{','.join(miss)}")
    status = text(acc.get("status"))
    if status not in statuses:
        bad(f"{os.path.basename(acc_path)} status 非法：{status!r}")
    if text(acc.get("confirmed_by")) != confirmed_by:
        bad(f"{os.path.basename(acc_path)} confirmed_by 必须是 {confirmed_by}")
    confirmed_at = text(acc.get("confirmed_at"))
    if not confirmed_at_re.match(confirmed_at):
        bad(f"{os.path.basename(acc_path)} confirmed_at 非法（需 ISO 8601 或 YYMMDDTHHMM）：{confirmed_at!r}")
    if not valid(acc.get("source")):
        bad(f"{os.path.basename(acc_path)} source 不能为空")

    items = acc.get("items")
    acc_ids = set()
    if not isinstance(items, list) or not items:
        bad(f"{os.path.basename(acc_path)} items 不能为空")
    else:
        for i, item in enumerate(items, 1):
            if not isinstance(item, dict):
                bad(f"{os.path.basename(acc_path)} items[{i}] 必须是 mapping")
                continue
            miss = [k for k in item_required if not valid(item.get(k))]
            if miss:
                bad(f"{os.path.basename(acc_path)} items[{i}] 缺：{','.join(miss)}")
            ac = text(item.get("id"))
            if not re.match(r"^0*" + re.escape(seq) + r"\.ac[0-9]{2}[a-z]?$", ac):
                bad(f"{os.path.basename(acc_path)} items[{i}] id 非法：{ac}")
            if ac in acc_ids:
                bad(f"{os.path.basename(acc_path)} AC 重复：{ac}")
            acc_ids.add(ac)
            scope = text(item.get("scope"))
            if scope not in scope_values:
                bad(f"{os.path.basename(acc_path)} {ac} scope 非法：{scope!r}")
            if scope == "OUT_OF_SCOPE" and not valid(item.get("out_of_scope_reason")):
                bad(f"{os.path.basename(acc_path)} {ac} OUT_OF_SCOPE 缺理由")

    prd_text = open(prd_path, encoding="utf-8", errors="replace").read()
    ref_re = re.compile(r"^\s*(?:[-*#]+\s*)*acceptance_criteria\s*[：:]\s*(\S.*)$", re.M | re.I)
    rm = ref_re.search(prd_text)
    if not rm:
        bad(f"{name} 缺 acceptance_criteria 引用")
    else:
        ref = rm.group(1).strip().strip("`")
        if acc_rel not in ref and os.path.basename(acc_path) not in ref:
            bad(f"{name} acceptance_criteria 引用未指向 {acc_rel}")
    ac_re = re.compile(r"(?<![A-Za-z0-9_.])0*" + re.escape(seq) + r"\.ac[0-9]{2}[a-z]?(?![A-Za-z0-9_.])")
    prd_ids = set(ac_re.findall(prd_text))
    missing = sorted(acc_ids - prd_ids)
    extra = sorted(prd_ids - acc_ids)
    if missing:
        bad(f"{name} 漏已确认 AC：{','.join(missing)}")
    if extra:
        bad(f"{name} 出现未确认 AC：{','.join(extra)}")

if fail == 0:
    print(f"OK A16 acceptance_criteria：{len(prd_paths)} 份 PRD 已引用用户确认 AC")
sys.exit(fail)
PY
rc=$?
if [ "$rc" = 0 ]; then
  ok "A16 acceptance_criteria：PRD 前置确认通过"
else
  bad "A16 acceptance_criteria：PRD 前确认缺失或不一致（见上）"
fi
exit "$rc"
