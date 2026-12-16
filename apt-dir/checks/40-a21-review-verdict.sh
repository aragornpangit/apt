#!/usr/bin/env bash
# B7 commit ①：评审范围是「同一 SPEC 的票集合」，逐票判词不因删 bundle 而改变。
# A21 —— apt-spec-reviewer 独立评审判词产物化（效率审计 P1-1，2026-12-07）。
#
# 判据（字段/文件名/判词取值都从 artifacts/review.schema.yaml 读，门里不写死）：
#   - ticket 处于 REVIEW 态 ⇒ 必须有同 {seq}.tck{NN} 的判词文件；
#   - 逐 AC 判词齐备（票面引用的每个 acNN 都要有判词 + 证据路径）；
#   - 判词 PASS 但任一门读数 rc≠0 ⇒ 红（不许「结论清楚但没有支撑」）；
#   - 转 DONE 前判词全 PASS 且结论 PASS，candidate_commit 与票面一致。
set -u
. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"
echo
echo "== A21) apt-spec-reviewer 独立评审证据完整性：逐票判词产物 =="

SCHEMA="$REPO/apt-dir/artifacts/review.schema.yaml"
[ -f "$SCHEMA" ] || { bad "A21 缺 review schema：$SCHEMA"; exit 3; }
TICKET_DIR="$ROOT/docs/dev/tickets"
shopt -s nullglob
tickets=("$TICKET_DIR"/*.md)
shopt -u nullglob
if [ "${#tickets[@]}" = 0 ]; then
  ok "A21 apt-spec-reviewer 独立评审证据：无 ticket 产物，SKIP"
  exit 0
fi

python3 - "$SCHEMA" "${tickets[@]}" <<'PY'
import glob, os, re, sys
import yaml

schema_path, *ticket_paths = sys.argv[1:]
root = os.environ.get('APT_CHECK_ROOT', '.')
schema = yaml.safe_load(open(schema_path, encoding='utf-8')) or {}
review_dir = os.path.join(root, str(schema.get('dir') or 'docs/dev/reviews'))
pattern = re.compile(str(schema.get('filename_pattern') or r'.*'))
required = [str(x) for x in (schema.get('required') or [])]
verdict_values = set(str(x) for x in (schema.get('verdict_values') or []))
vr = [str(x) for x in (schema.get('verdict_required') or [])]
gr = [str(x) for x in (schema.get('gate_reading_required') or [])]
ctx_required = [str(x) for x in (schema.get('reviewer_context_required') or [])]
ctx_kinds = set(str(x) for x in (schema.get('reviewer_context_kinds') or []))
rework_fields = [str(x) for x in (schema.get('rework_context_required') or [])]
ft_required = [str(x) for x in (schema.get('finding_trace_required') or [])]
ft_status = set(str(x) for x in (schema.get('finding_status_values') or []))
fail = 0

def bad(msg):
    global fail
    print('FAIL A21 [A21] ' + (msg[6:] if msg.startswith('[A21] ') else msg), file=sys.stderr)
    fail = 1

def txt(v):
    return '' if v is None else str(v).strip()

# 索引判词文件：文件名前缀 {seq}.tck{NN} → 按版本排序，取最后一份
by_ticket = {}
for p in sorted(glob.glob(os.path.join(review_dir, '*.yaml'))):
    name = os.path.basename(p)
    if not pattern.match(name):
        continue
    m = re.match(r'^([0-9]+\.tck[0-9]{2})', name)
    if not m:
        continue
    try:
        doc = yaml.safe_load(open(p, encoding='utf-8')) or {}
    except Exception as exc:
        bad(f'{name} YAML 无法解析：{exc}')
        continue
    by_ticket.setdefault(m.group(1), []).append((p, doc))

for p in ticket_paths:
    name = os.path.basename(p)
    m = re.match(r'^(?:spc)?([0-9]+\.tck[0-9]{2})', name)
    if not m:
        continue
    key = m.group(1)
    body = open(p, encoding='utf-8', errors='replace').read()
    sm = re.search(r'^\s*(?:[-*#]+\s*)*状态\s*[：:]\s*(.*)$', body, re.M)
    status = txt(sm.group(1)) if sm else ''
    up = status.upper()
    if 'REVIEW' not in up and 'DONE' not in up:
        continue
    cm = re.search(r'^\s*(?:candidate_commit)\s*[：:]\s*([0-9a-fA-F]{40})', body, re.M)
    ticket_commit = cm.group(1).lower() if cm else ''
    entries = by_ticket.get(key) or []
    if not entries:
        bad(f'[A21] {name} 状态={status} 但 docs/dev/reviews/ 无 {key} 的判词文件')
        continue
    vpath, doc = entries[-1]
    vname = os.path.basename(vpath)
    for field in required:
        if field not in doc or txt(doc.get(field)) == '' and not isinstance(doc.get(field), list):
            bad(f'[A21] {vname} 缺必填字段「{field}」')
    if txt(doc.get('candidate_commit')).lower() != ticket_commit:
        bad(f'[A21] {vname} [A21] candidate_commit 与票面不一致（票面={ticket_commit or "缺"}，判词={txt(doc.get("candidate_commit")) or "缺"}）')
    # 2026-12-07 增补：fresh-context / 判据指针 / 追溯矩阵
    ctx = doc.get('reviewer_context')
    if not isinstance(ctx, dict):
        bad(f'{vname} reviewer_context 非对象（须含 kind/dispatcher/parent_session）')
    else:
        for field in ctx_required:
            if not txt(ctx.get(field)):
                bad(f'{vname} reviewer_context 缺「{field}」')
        kind = txt(ctx.get('kind'))
        if kind not in ctx_kinds:
            bad(f'{vname} reviewer_context.kind 非法：{kind}')
        # 2026-12-16 瘦身：初判必须 fresh；返工重判允许复用原 session（same-session），
        # 但必须带 reused_from（指向上一版判词路径）并由 apt-dm 派发，不能是作者自审。
        if kind == 'same-session':
            missing = [f for f in rework_fields if not txt(ctx.get(f))]
            if txt(ctx.get('dispatcher')) != 'apt-dm':
                bad(f'[A21] {vname} [A21] reviewer_context=same-session 须由 apt-dm 派发（实得 {txt(ctx.get("dispatcher")) or "缺"}）')
            elif missing:
                bad(f'[A21] {vname} [A21] reviewer_context=same-session 仅限返工复用，且缺「{"、".join(missing)}」')
    refs = doc.get('rubric_ref') or []
    if not isinstance(refs, list) or not refs:
        bad(f'[A21] {vname} rubric_ref 为空（须指向 CHECKLIST.md + 票面判据）')
    elif not any('CHECKLIST.md' in txt(r) for r in refs):
        bad(f'[A21] {vname} rubric_ref 未指向 CHECKLIST.md')
    trace = doc.get('finding_trace') or []
    if not isinstance(trace, list) or not trace:
        bad(f'[A21] {vname} finding_trace 为空（追溯矩阵缺失）')
    else:
        for item in trace:
            if not isinstance(item, dict):
                bad(f'[A21] {vname} finding_trace 存在非对象条目')
                continue
            for field in ft_required:
                if not txt(item.get(field)):
                    bad(f'[A21] {vname} [A21] finding_trace 条目缺「{field}」')
            if txt(item.get('status')) not in ft_status:
                bad(f'[A21] {vname} finding_trace.status 非法：{txt(item.get("status"))}')
    verdicts = doc.get('verdicts') or []
    if not isinstance(verdicts, list) or len(verdicts) == 0:
        bad(f'[A21] {vname} verdicts 为空（逐 AC 判词缺失）')
        continue
    for v in verdicts:
        if not isinstance(v, dict):
            bad(f'[A21] {vname} 存在非对象判词条目')
            continue
        for field in vr:
            if not txt(v.get(field)):
                bad(f'[A21] {vname} 判词缺「{field}」')
        if txt(v.get('verdict')) not in verdict_values:
            bad(f'[A21] {vname} 判词取值非法：{txt(v.get("verdict"))}（want {sorted(verdict_values)}）')
    covered = {txt(v.get('ac')) for v in verdicts if isinstance(v, dict)}
    for ac in set(re.findall(r'\b[0-9]+\.ac[0-9]{2}\b', body)):
        if ac not in covered:
            bad(f'[A21] {name} 票面引用 {ac}，但 {vname} [A21] 无对应判词')
    readings = doc.get('gate_readings') or []
    if not isinstance(readings, list) or len(readings) == 0:
        bad(f'[A21] {vname} gate_readings 为空（没有门读数）')
        continue
    all_pass = all(isinstance(v, dict) and txt(v.get('verdict')) == 'PASS' for v in verdicts)
    for g in readings:
        if not isinstance(g, dict):
            bad(f'{vname} 存在非对象门读数')
            continue
        for field in gr:
            if field not in g:
                bad(f'{vname} 门读数缺「{field}」')
        rc = g.get('rc')
        if not isinstance(rc, int) or isinstance(rc, bool):
            bad(f'{vname} 门读数 rc 非整数：{rc!r}')
        elif all_pass and rc != 0:
            bad(f'[A21] {vname} [A21] 判词全 PASS 但门读数 rc={rc}（cmd={txt(g.get("cmd"))}）')
    # 复核补丁 2026-12-07：REVIEW/DONE 同守 —— 任一 verdict 非 PASS（FAIL/INCONCLUSIVE）
    # ⇒ conclusion 不得 PASS。此前只查「全 PASS 但 rc≠0」，漏掉「逐 AC INCONCLUSIVE
    # + conclusion PASS + rc=0」两门全绿的假 PASS。
    if not all_pass and txt(doc.get('conclusion')) == 'PASS':
        bad(f'[A21] {vname} [A21] 判词 INCONCLUSIVE/FAIL 但结论 PASS（任一非 PASS 不得写 PASS 结论）')
    if 'DONE' in up:
        if not all_pass:
            bad(f'{name} 转 DONE 前判词未全 PASS')
        if txt(doc.get('conclusion')) != 'PASS':
            bad(f'{name} 转 DONE 前结论非 PASS：{txt(doc.get("conclusion"))}')

if fail == 0:
    print(f'OK A21 apt-spec-reviewer 独立评审证据：{len(ticket_paths)} 份 ticket 中 REVIEW/DONE 态判词齐备')
sys.exit(fail)
PY
rc=$?
if [ "$rc" = 0 ]; then
  ok "A21 apt-spec-reviewer 独立评审证据：校验通过"
else
  bad "A21 apt-spec-reviewer 独立评审证据：判词缺失或不一致（见上）"
fi
exit "$rc"
