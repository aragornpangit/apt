#!/usr/bin/env bash
# spec-ac 模块：A13/A14 两项验收门物理合并（W3）。
# 每段包函数、段内判据一律用 return；_lib.sh 只在模块头 source 一次。
source "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"
echo

a13_check() {
SCHEMA="$REPO/apt-dir/artifacts/acceptance-disposition.schema.yaml"
[ -f "$SCHEMA" ] || { bad "A13 缺处置表 schema：$SCHEMA"; return "$fail"; }

shopt -s nullglob
files=("$ROOT"/docs/handoff/*disposition*.tsv)
shopt -u nullglob
if [ "${#files[@]}" = 0 ]; then
  ok "A13 验收处置表：无处置表产物，SKIP"
  return "$fail"
fi

python3 - "$CONTRACT_YAML" "$SCHEMA" "${files[@]}" <<'PY'
import os, re, sys
import yaml

contract_path, schema_path, *paths = sys.argv[1:]
with open(contract_path, encoding='utf-8') as fh:
    contract = yaml.safe_load(fh) or {}
policy = contract.get('acceptance_disposition') or {}
with open(schema_path, encoding='utf-8') as fh:
    schema = yaml.safe_load(fh) or {}

statuses = [str(s) for s in (policy.get('statuses') or [])]
req = policy.get('requirements') or {}
blocking = set(str(s) for s in (policy.get('blocking') or []))
columns = [str(c) for c in (schema.get('columns') or policy.get('columns') or [])]
required_cols = [str(c) for c in (schema.get('required') or ['criterion', 'status', 'evidence', 'owner', 'due', 'risk'])]
pattern = re.compile(schema.get('filename_pattern') or r'.*')
if not statuses:
    print('FAIL A13 契约 acceptance_disposition.statuses 为空', file=sys.stderr)
    raise SystemExit(1)
if not columns:
    print('FAIL A13 处置表 columns 为空', file=sys.stderr)
    raise SystemExit(1)

PLACEHOLDERS = {'', '-', 'TBD', '待填', 'N/A', 'n/a'}

def value(row, key):
    return (row.get(key) or '').strip()

def valid(v):
    return v not in PLACEHOLDERS

fail = 0
for path in paths:
    name = os.path.basename(path)
    if not pattern.match(name):
        print(f'FAIL A13 {name} 文件名不符合 {schema.get("filename_pattern")}', file=sys.stderr)
        fail = 1
    header = None
    rows = []
    with open(path, encoding='utf-8', errors='replace') as fh:
        for lineno, line in enumerate(fh, 1):
            if not line.strip() or line.lstrip().startswith('#'):
                continue
            cells = line.rstrip('\n').split('\t')
            if header is None:
                header = [c.strip() for c in cells]
                missing = [c for c in required_cols if c not in header]
                if missing:
                    print(f'FAIL A13 {name}:{lineno} 表头缺列：{",".join(missing)}', file=sys.stderr)
                    fail = 1
                continue
            row = {header[i]: (cells[i] if i < len(cells) else '') for i in range(len(header))}
            rows.append((lineno, row))
    if header is None:
        print(f'FAIL A13 {name} 空表（无表头）', file=sys.stderr)
        fail = 1
        continue
    seen = set()
    n_block = 0
    for lineno, row in rows:
        crit = value(row, 'criterion')
        if not crit:
            print(f'FAIL A13 {name}:{lineno} criterion 为空', file=sys.stderr)
            fail = 1
        elif crit in seen:
            print(f'FAIL A13 {name}:{lineno} criterion 重复：{crit}', file=sys.stderr)
            fail = 1
        else:
            seen.add(crit)
        st = value(row, 'status')
        if st not in statuses:
            print(f'FAIL A13 {name}:{lineno} 状态非法：{st!r}（允许 {",".join(statuses)}）', file=sys.stderr)
            fail = 1
            continue
        if st in blocking:
            n_block += 1
        missing = [k for k in (req.get(st) or []) if not valid(value(row, k))]
        if missing:
            print(f'FAIL A13 {name}:{lineno} {st} 缺 {",".join(missing)}（{crit}）', file=sys.stderr)
            fail = 1
    print(f'INFO A13 {name} rows={len(rows)} blocking={n_block}')

if fail == 0:
    print(f'OK A13 验收处置表：{len(paths)} 份表字段与状态齐备')
raise SystemExit(fail)
PY
rc=$?
if [ "$rc" = 0 ]; then
  ok "A13 验收处置表：校验通过"
else
  bad "A13 验收处置表：字段/状态不完整（见上）"
fi
}

a14_check() {
SCHEMA="$REPO/apt-dir/artifacts/test-plan.schema.yaml"
[ -f "$SCHEMA" ] || { bad "[A14] 缺 test-plan schema：$SCHEMA"; return "$fail"; }

shopt -s nullglob
specs=("$ROOT"/docs/pd/spec/*.spc-*.md)
files=("$ROOT"/docs/test/plan/*.tp*.yaml)
shopt -u nullglob

# ---- B2a：软件轨验证面唯一来源 = SPEC 的 ## 验证面 yaml 块 -----------------
# device 轨仍要求 testplan；software 轨不再需要 testplan 文件。
SPEC_CHECK="$(python3 - "$CONTRACT_YAML" "$SCHEMA" "$ROOT" "${specs[@]}" <<'PYSPEC'
import os, re, sys, yaml
contract_path, schema_path, root, *spec_paths = sys.argv[1:]
contract = yaml.safe_load(open(contract_path, encoding='utf-8')) or {}
schema = yaml.safe_load(open(schema_path, encoding='utf-8')) or {}
sreq = schema.get('readiness_required') or []
creq = schema.get('surface_required') or []
policy = contract.get('verification_readiness') or {}
placeholders = {'', '-', 'TBD', '待填', 'N/A', 'n/a'}
def valid(v): return isinstance(v, list) and bool(v) or (not isinstance(v, list) and str(v or '').strip() not in placeholders)
fail = 0
def bad(m):
    global fail
    print('FAIL\t' + m); fail = 1
for sp in spec_paths:
    name = os.path.basename(sp)
    m = re.match(r'^([0-9]+)\.spc-', name)
    if not m: continue
    seq = m.group(1)
    body = open(sp, encoding='utf-8', errors='replace').read()
    for h in ('## 需求', '## 验证面', '## 需求溯源（grill）'):
        if not re.search(r'^' + re.escape(h) + r'\s*$', body, re.M):
            bad(f'{name} 缺 {h} 节')
    # grill 溯源专节（B7 commit ①）：yes ⇒ rounds≥1 且每轮 问/用户裁定 非空；
    # none ⇒ reason 非空；未决行必须存在。只锁结构与非空，不锁中文句子。
    gm = re.search(r'^## 需求溯源（grill）\s*$\n([\s\S]*?)(?=^##\s|\Z)', body, re.M)
    if gm:
        sec = gm.group(1)
        gv = re.search(r'^grill:\s*(yes|none)\s*(?:#.*)?$', sec, re.M)
        if not gv:
            bad(f'{name} grill 溯源 grill 字段必须是 yes|none')
        else:
            mode = gv.group(1)
            if not re.search(r'^未决:\s*\S', sec, re.M):
                bad(f'{name} grill 溯源缺未决行')
            if mode == 'yes':
                rm = re.search(r'^rounds:\s*$\n((?:[ \t]+.*\n?)*)', sec, re.M)
                rows = []
                if rm:
                    for chunk in re.split(r'\n(?=[ \t]*-[ \t])', rm.group(1)):
                        rows.append(chunk)
                rows = [r for r in rows if re.search(r'^\s*-\s*问:', r, re.M)]
                if not rows:
                    bad(f'{name} grill: yes 但 rounds 为空')
                for i, r in enumerate(rows, 1):
                    for key in ('问', '用户裁定'):
                        kv = re.search(r'^\s*(?:-[ \t]*)?' + key + r':\s*(.*?)\s*$', r, re.M)
                        val = kv.group(1) if kv else ''
                        if not val or val.startswith('<') or val in placeholders:
                            bad(f'{name} grill rounds[{i}] {key} 为空')
            else:
                reason = re.search(r'^reason:\s*(.*?)\s*$', sec, re.M)
                val = reason.group(1) if reason else ''
                if not val or val.startswith('<') or val in placeholders:
                    bad(f'{name} grill: none 但 reason 为空')
    fm = re.search(r'^```yaml\s*$\s*verification\s*:([\s\S]*?)^```\s*$', body, re.M)
    if not fm:
        bad(f'{name} 缺 verification yaml 围栏块'); continue
    try:
        v = yaml.safe_load('verification:' + fm.group(1)) or {}
        v = v.get('verification') or {}
    except Exception as exc:
        bad(f'{name} verification 块 YAML 无法解析：{exc}'); continue
    if not isinstance(v, dict):
        bad(f'{name} verification 块必须是 mapping'); continue
    vtrack = str(v.get('track') or '').strip()
    if vtrack not in ('software', 'device'):
        bad(f'{name} verification.track 必填且须 software|device：{vtrack!r}')
    # spec/spec_sha256 不再要求（自己引用自己无意义）
    miss = [k for k in sreq if k not in ('spec', 'spec_sha256') and k not in v]
    if miss:
        bad(f'{name} verification 缺字段：' + ','.join(miss))
    acc_rel = str(v.get('acceptance_criteria') or '')
    acc = os.path.join(root, acc_rel) if not os.path.isabs(acc_rel) else acc_rel
    if not os.path.isfile(acc):
        bad(f'{name} verification.acceptance_criteria 不存在：{acc_rel}')
    else:
        try: doc = yaml.safe_load(open(acc, encoding='utf-8')) or {}
        except Exception: doc = {}
        confirmed = {str(i.get('id')) for i in (doc.get('items') or [])
                     if isinstance(i, dict) and str(i.get('scope')) != 'OUT_OF_SCOPE'} \
                    if str(doc.get('status') or '') == 'CONFIRMED' else set()
        surfaces = v.get('surfaces') or []
        if not isinstance(surfaces, list): surfaces = []
        seen = set()
        for i, row in enumerate(surfaces, 1):
            if not isinstance(row, dict):
                bad(f'{name} verification.surfaces[{i}] 必须是 mapping'); continue
            mk = [k for k in creq if not valid(row.get(k))]
            if mk:
                bad(f'{name} verification.surfaces[{i}] 缺：' + ','.join(mk))
            sc = str(row.get('spec_ac') or ''); seen.add(sc)
            if str(row.get('state') or '') in set(policy.get('blocking_surface_states') or ['MISSING']):
                bad(f'{name} verification.surfaces[{i}] state 仍缺失：{sc}')
        for ac in sorted(confirmed - seen):
            bad(f'{name} verification 漏已确认 AC 判定面：{ac}')
print('SPEC_VERIFY_DONE' if fail == 0 else 'SPEC_VERIFY_FAIL')
raise SystemExit(fail)
PYSPEC
)"
echo "$SPEC_CHECK" | grep -v '^SPEC_VERIFY_DONE$' | sed 's/^FAIL\t/FAIL A14 /' >&2
SPEC_RC=0; echo "$SPEC_CHECK" | grep -q '^SPEC_VERIFY_FAIL$' && SPEC_RC=1
if [ "$SPEC_RC" = 1 ]; then
  bad "[A14] SPEC verification 校验失败（见上）"
  return "$fail"
fi
# D1：device 轨仍要求 testplan 存在；只有 software 轨允许无 testplan。
SPEC_TRACK=""
for _sf in "$ROOT"/docs/pd/spec/*.spc-*.md; do
  [ -f "$_sf" ] || continue
  SPEC_TRACK="$(sed -n '/^```yaml/,/^```/p' "$_sf" | sed -n 's/^[[:space:]]*track:[[:space:]]*//p' | head -1)"
  [ -n "$SPEC_TRACK" ] && break
done
if [ "${#files[@]}" = 0 ] && [ "$SPEC_RC" = 0 ]; then
  if [ "$SPEC_TRACK" = "device" ]; then
    bad "[A14] device 轨缺 testplan 产物（docs/test/plan/*.tp*.yaml）"
    return "$fail"
  fi
  ok "A14 验证就绪矩阵：软件轨 SPEC verification 通过；无 testplan，SKIP"
  ok "A14 验证就绪矩阵：SPEC verification 通过（含 OUT_OF_SCOPE 免判据项）"
  return "$fail"
fi

python3 - "$CONTRACT_YAML" "$SCHEMA" "${files[@]}" <<'PY'
import glob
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
readiness_required = schema.get("readiness_required") or []
plan_required = schema.get("plan_required") or []
case_required = schema.get("case_required") or []
track_required = schema.get("track_required") or {}
surface_required = schema.get("surface_required") or []
stage_required = schema.get("delivery_stage_required") or []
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
        bad(f"{name} 文件名不符合 testplan 命名契约")
        continue
    try:
        doc = yaml.safe_load(open(path, encoding="utf-8")) or {}
    except Exception as exc:
        bad(f"{name} YAML 无法解析：{exc}")
        continue
    if not isinstance(doc, dict):
        bad(f"{name} 顶层必须是 mapping")
        continue
    # 两节必须先判存在性：缺节比缺字段更常见，先单独报一次，后面的报错才看得懂。
    rd = doc.get("readiness")
    plan = doc.get("plan")
    if rd is None:
        rd = {}   # B2a：readiness 节可选，验证面唯一来源是 SPEC 的 verification 块
    elif not isinstance(rd, dict):
        bad(f"{name} readiness 节不是 mapping")
        rd = {}
    if not isinstance(plan, dict):
        bad(f"{name} 缺 plan 节或不是 mapping（第 2 节：用例表，尚无用例时留 `cases: []`）")
        plan = {}
    track = text(doc.get("track"))
    if track not in track_required:
        bad(f"{name} track 必须是 software|device：{track!r}")
        continue
    # D2：testplan 的 track 必须与 SPEC verification.track 一致（两处都有时）。
    spec_track = ''
    for _sp in glob.glob(os.path.join(os.environ.get('APT_CHECK_ROOT', '.'), 'docs/pd/spec', '*.spc-*.md')):
        _bn = os.path.basename(_sp)
        if text(doc.get('seq')) and _bn.startswith(text(doc.get('seq')) + '.'):
            _body = open(_sp, encoding='utf-8', errors='replace').read()
            sm = re.search(r'^```yaml\s*$\s*verification\s*:([\s\S]*?)^```\s*$', _body, re.M)
            if sm:
                try: spec_track = str((yaml.safe_load('verification:' + sm.group(1)) or {}).get('verification', {}).get('track') or '')
                except Exception: pass
            break
    if spec_track and spec_track != track:
        bad(f"{name} track 与 SPEC verification.track 不一致：testplan={track!r} spec={spec_track!r}")

    missing = [k for k in required + list(track_required.get(track) or []) if k not in doc]
    if missing:
        bad(f"{name} 缺顶层字段：{','.join(missing)}")
        continue
    # B2a：device 轨可选 readiness 节的 AC 集合必须与 SPEC verification.surfaces 完全一致。
    if rd:
        _spec_for_consistency = ''
        for _sp in glob.glob(os.path.join(os.environ.get('APT_CHECK_ROOT', '.'), 'docs/pd/spec', '*.spc-*.md')):
            _bn = os.path.basename(_sp)
            if _bn.startswith(text(doc.get('seq')) + '.'):
                _spec_for_consistency = open(_sp, encoding='utf-8', errors='replace').read()
                break
        sm = re.search(r'^```yaml\s*$\s*verification\s*:([\s\S]*?)^```\s*$', _spec_for_consistency, re.M)
        if sm:
            try:
                vd = (yaml.safe_load('verification:' + sm.group(1)) or {}).get('verification') or {}
                spec_surface_acs = {str(r.get('spec_ac')) for r in (vd.get('surfaces') or []) if isinstance(r, dict)}
            except Exception:
                spec_surface_acs = set()
            r_acs = {str(r.get('spec_ac')) for r in (rd.get('surfaces') or []) if isinstance(r, dict)}
            if r_acs != spec_surface_acs:
                bad(f"{name} readiness AC 集合与 SPEC 不一致：rd={sorted(r_acs)} spec={sorted(spec_surface_acs)}")

    if rd:
        missing_rd = [k for k in readiness_required if k not in rd]
        if missing_rd:
            bad(f"{name} readiness 节缺字段：{','.join(missing_rd)}")
            continue
    missing_plan = [k for k in plan_required if k not in plan]
    if missing_plan:
        bad(f"{name} plan 节缺字段：{','.join(missing_plan)}")
    seq = text(doc.get("seq"))
    filename_seq = re.match(r"^([0-9]+)\.tp[0-9]{2}-", name)
    if not seq.isdigit():
        bad(f"{name} seq 必须是数字：{seq!r}")
    elif not filename_seq or filename_seq.group(1).lstrip("0") != seq.lstrip("0"):
        bad(f"{name} 文件名 seq 与内容 seq={seq!r} 不一致")
    if seq and seq in seen_seqs:
        bad(f"{name} 同一 seq 有多份 testplan：{seq}")
    if seq:
        seen_seqs.add(seq)
    version = text(doc.get("version"))
    m_ver = re.match(r"^V([0-9]+)$", version)
    if not m_ver:
        bad(f"{name} version 必须是 V{{N}}：{version!r}")
    else:
        filename_ver = re.search(r"-V([0-9]+)\.yaml$", name)
        if not filename_ver or filename_ver.group(1) != m_ver.group(1):
            bad(f"{name} 文件名版本与内容 version={version!r} 不一致")
    status = text(doc.get("status"))
    if status not in statuses:
        bad(f"{name} status 非法：{status!r}")
    elif status != "READY":
        bad(f"{name} status={status}，未就绪计划不得进入实现线")
    if rd:
        if text(rd.get("created_by")) != "apt-tl":
            bad(f"{name} created_by 必须是 apt-tl")
        if text(rd.get("approved_by")) != "apt-dir":
            bad(f"{name} approved_by 必须是 apt-dir")

    if rd:
        acc_rel = text(rd.get("acceptance_criteria"))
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
        declared_acc_sha = text(rd.get("acceptance_criteria_sha256"))
        if not HEX64.match(declared_acc_sha):
            bad(f"{name} acceptance_criteria_sha256 不是 64 位十六进制")
        elif declared_acc_sha.lower() != current_acc_sha:
            bad(f"{name} acceptance_criteria_sha256 与当前确认件不一致（需变更单并由 A15 放行）")
        acc_ids = {text(item.get("id")) for item in (acc_doc.get("items") or []) if isinstance(item, dict)}

        spec_rel = text(rd.get("spec"))
        spec_path = spec_rel if os.path.isabs(spec_rel) else os.path.join(os.environ.get("APT_CHECK_ROOT", "."), spec_rel)
        if not os.path.isfile(spec_path):
            bad(f"{name} SPEC 不存在：{spec_rel}")
            continue
        current_sha = sha_file(spec_path)
        declared_sha = text(rd.get("spec_sha256"))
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

        spec_text = open(spec_path, encoding="utf-8", errors="replace").read()
        ac_re = re.compile(r"(?<![A-Za-z0-9_.])0*" + re.escape(seq) + r"\.ac[0-9]{2}[a-z]?(?![A-Za-z0-9_.])")
        spec_acs = sorted(set(ac_re.findall(spec_text)))
        if not spec_acs:
            bad(f"{name} SPEC 未识别到任何 {seq}.acNN 判据")
        elif spec_acs and acc_ids and set(spec_acs) != acc_ids:
            bad(f"{name} SPEC AC 与确认件不一致：spec={','.join(sorted(spec_acs))} acc={','.join(sorted(acc_ids))}")
        rows = rd.get("surfaces")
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
                spec_ac = text(row.get("spec_ac"))
                if spec_ac not in spec_acs:
                    bad(f"{name} surfaces[{i}] spec_ac 不在 SPEC：{spec_ac}")
                spec_seen.add(spec_ac)
                state = text(row.get("state"))
                if state not in surface_states:
                    bad(f"{name} {spec_ac} state 非法：{state!r}")
                if state in blocking_states:
                    bad(f"{name} {spec_ac} 判定面仍缺失：{state}")
                if state == "OUT-OF-SCOPE":
                    miss_scope = [k for k in out_of_scope_required if not valid(row.get(k))]
                    if miss_scope:
                        bad(f"{name} {spec_ac} OUT-OF-SCOPE 缺：{','.join(miss_scope)}")
        missing_spec = [ac for ac in spec_acs if ac not in spec_seen]
        if missing_spec:
            bad(f"{name} 漏 SPEC AC 判定面：{','.join(missing_spec)}")

        chain = rd.get("delivery_chain")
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

        freeze = rd.get("ac_freeze") or {}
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
            if text(freeze.get("spec_sha256")).lower() != current_sha:
                bad(f"{name} ac_freeze.spec_sha256 与当前 SPEC 不一致")

        wip = rd.get("wip_policy") or {}
        if not isinstance(wip, dict):
            bad(f"{name} wip_policy 必须是 mapping")
        else:
            if text(wip.get("new_scope")) != "next_batch":
                bad(f"{name} wip_policy.new_scope 必须是 next_batch")
            if wip.get("verification_debt_only") is not True:
                bad(f"{name} wip_policy.verification_debt_only 必须为 true")

    # 采集协议不是 yaml 判据：同窗口/APK/场景与 ABBA 等顺序是场景相关的策略选择，
    # 写在 apt-dir/policy.md；A14 只守设备矩阵与逐 AC 判定面这些结构事实。

    # ---- 第 2 节：用例表（2026-12-07 用户裁定：用例并入 testplan，不另建用例文件）----
    cases = plan.get("cases")
    if cases is None:
        cases = []
    if not isinstance(cases, list):
        bad(f"{name} plan.cases 必须是列表")
        cases = []
    for i, case in enumerate(cases, 1):
        if not isinstance(case, dict):
            bad(f"{name} plan.cases[{i}] 必须是 mapping")
            continue
        miss = [k for k in case_required if not valid(case.get(k))]
        if miss:
            bad(f"{name} plan.cases[{i}] 缺：{','.join(miss)}")
    if cases:
        # 防回退：补用例那一步只能加第 2 节，不许把已批准的判定面从第 1 节抹掉。
        # 用「真值判断」而不是 valid()：空列表/空 mapping 经 text() 会变成 "[]"/"{}"，
        # 落在 PLACEHOLDERS 之外，valid() 会把它当有值——那正是这一步要拦的形状。
        if not any(rd.get(k) for k in ("surfaces", "delivery_chain", "ac_freeze")):
            bad(f"{name} plan 节已有 {len(cases)} 条用例，但 readiness 节为空（补用例不得抹掉已批准判定面）")
        if m_ver and int(m_ver.group(1)) < 2:
            bad(f"{name} plan 节已有用例但 version={version}（补用例必须升版到 V2 以上）")

if fail == 0:
    print(f"OK A14 验证就绪矩阵：{len(paths)} 份 plan 通过")
raise SystemExit(fail)
PY
rc=$?
if [ "$rc" = 0 ]; then
  ok "A14 验证就绪矩阵：校验通过"
else
  bad "A14 验证就绪矩阵：有缺失或不一致（见上）"
fi
}

if ! a13_check; then fail=1; fi
if ! a14_check; then fail=1; fi

exit "$fail"
