#!/usr/bin/env bash
# ticket-state 模块：A6k（票状态快照）/ A21（评审判词）/ A22（review-verify）三项门物理合并（W3）。
# 每段包函数、段内判据一律用 return；_lib.sh 只在模块头 source 一次。
source "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"
echo

a6k_check() {
# A6k —— 票状态快照门。本批没有给出独立判据源（17-a6k-ticket-state.sh 在仓内及
# 全 git 历史均不存在）；不虚构规则，只保留函数槽位并给出显式 SKIP 观测。
echo "== A6k) ticket 状态快照（无判据源，SKIP） =="
ok "A6k ticket-state：无独立判据源，SKIP"
return 0
}

a20_check() {
echo
echo "== A20) monitor 调度责任（helper 启用时必须有触发主体，WARN） =="
[ -f "$ROOT/apt-dir/scripts/spawn-helper.sh" ] || {
  ok "A20 monitor 调度：未启用 helper，SKIP"
  return 0
}
doc_ok=0
HELPER_DOC="$ROOT/apt-dir/ops/helper.md"
if [ -f "$HELPER_DOC" ] \
   && grep -q '触发义务归' "$HELPER_DOC" \
   && grep -q 'monitor-tick.sh' "$HELPER_DOC"; then
  doc_ok=1
fi
cron_ok=0
if command -v crontab >/dev/null 2>&1; then
  crontab -l 2>/dev/null | grep -F 'monitor-tick.sh' >/dev/null 2>&1 && cron_ok=1
fi
if [ "$cron_ok" = 1 ]; then
  ok "A20 monitor 调度：monitor-tick.sh 已挂 cron"
elif [ "$doc_ok" = 1 ]; then
  ok "A20 monitor 调度：未挂 cron，但 ops/helper.md 已交代人工挂载责任（触发义务归当班 DIR）"
else
  echo "WARN A20 monitor 调度：helper 已启用但 monitor-tick.sh 未挂 cron，且 ops/helper.md 未交代人工挂载责任 —— ROLE_BACKLOG 不会触发" >&2
fi
return 0
}

a21_check() {
# A21 —— review verdict 产物化（效率审计 P1-1，2026-12-07）。
# 判据（字段/文件名/判词取值都从 artifacts/review.schema.yaml 读，门里不写死）：
#   - ticket 处于 REVIEW 态 ⇒ 必须有同 {seq}.tck{NN} 的判词文件；
#   - 逐 AC 判词齐备（票面引用的每个 acNN 都要有判词 + 证据路径）；
#   - 判词 PASS 但任一门读数 rc≠0 ⇒ 红（不许「结论清楚但没有支撑」）；
#   - 转 DONE 前判词全 PASS 且结论 PASS，candidate_commit 与票面一致。
echo
echo "== A21) review verdict 判词产物 =="

SCHEMA="$REPO/apt-dir/artifacts/review.schema.yaml"
[ -f "$SCHEMA" ] || { bad "A21 缺 review schema：$SCHEMA"; return "$fail"; }
TICKET_DIR="$ROOT/docs/dev/tickets"
shopt -s nullglob
tickets=("$TICKET_DIR"/*.md)
shopt -u nullglob
if [ "${#tickets[@]}" = 0 ]; then
  ok "A21 review verdict：无 ticket 产物，SKIP"
  return 0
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
ft_required = [str(x) for x in (schema.get('finding_trace_required') or [])]
ft_status = set(str(x) for x in (schema.get('finding_status_values') or []))
fail = 0

def bad(msg):
    global fail
    print('FAIL A21 ' + msg, file=sys.stderr)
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
        bad(f'{name} 状态={status} 但 docs/dev/reviews/ 无 {key} 的判词文件')
        continue
    vpath, doc = entries[-1]
    vname = os.path.basename(vpath)
    for field in required:
        if field not in doc or txt(doc.get(field)) == '' and not isinstance(doc.get(field), list):
            bad(f'{vname} 缺必填字段「{field}」')
    if txt(doc.get('candidate_commit')).lower() != ticket_commit:
        bad(f'{vname} candidate_commit 与票面不一致（票面={ticket_commit or "缺"}，判词={txt(doc.get("candidate_commit")) or "缺"}）')
    # 2026-12-07 增补：fresh-context / 判据指针 / 追溯矩阵
    ctx = doc.get('reviewer_context')
    if not isinstance(ctx, dict):
        bad(f'{vname} reviewer_context 非对象（须含 kind/dispatcher/parent_session）')
    else:
        for field in ctx_required:
            if not txt(ctx.get(field)):
                bad(f'{vname} reviewer_context 缺「{field}」')
        if txt(ctx.get('kind')) not in ctx_kinds:
            bad(f'{vname} reviewer_context.kind 非法：{txt(ctx.get("kind"))}')
        if txt(ctx.get('kind')) == 'same-session':
            bad(f'{vname} reviewer_context=same-session（同上下文评审，不能证明独立）')
    refs = doc.get('rubric_ref') or []
    if not isinstance(refs, list) or not refs:
        bad(f'{vname} rubric_ref 为空（须指向 CHECKLIST.md + 票面判据）')
    elif not any('CHECKLIST.md' in txt(r) for r in refs):
        bad(f'{vname} rubric_ref 未指向 CHECKLIST.md')
    trace = doc.get('finding_trace') or []
    if not isinstance(trace, list) or not trace:
        bad(f'{vname} finding_trace 为空（追溯矩阵缺失）')
    else:
        for item in trace:
            if not isinstance(item, dict):
                bad(f'{vname} finding_trace 存在非对象条目')
                continue
            for field in ft_required:
                if not txt(item.get(field)):
                    bad(f'{vname} finding_trace 条目缺「{field}」')
            if txt(item.get('status')) not in ft_status:
                bad(f'{vname} finding_trace.status 非法：{txt(item.get("status"))}')
    verdicts = doc.get('verdicts') or []
    if not isinstance(verdicts, list) or len(verdicts) == 0:
        bad(f'{vname} verdicts 为空（逐 AC 判词缺失）')
        continue
    for v in verdicts:
        if not isinstance(v, dict):
            bad(f'{vname} 存在非对象判词条目')
            continue
        for field in vr:
            if not txt(v.get(field)):
                bad(f'{vname} 判词缺「{field}」')
        if txt(v.get('verdict')) not in verdict_values:
            bad(f'{vname} 判词取值非法：{txt(v.get("verdict"))}（want {sorted(verdict_values)}）')
    covered = {txt(v.get('ac')) for v in verdicts if isinstance(v, dict)}
    for ac in set(re.findall(r'\b[0-9]+\.ac[0-9]{2}\b', body)):
        if ac not in covered:
            bad(f'{name} 票面引用 {ac}，但 {vname} 无对应判词')
    readings = doc.get('gate_readings') or []
    if not isinstance(readings, list) or len(readings) == 0:
        bad(f'{vname} gate_readings 为空（没有门读数）')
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
            bad(f'{vname} 判词全 PASS 但门读数 rc={rc}（cmd={txt(g.get("cmd"))}）')
    # 复核补丁 2026-12-07：REVIEW/DONE 同守 —— 任一 verdict 非 PASS（FAIL/INCONCLUSIVE）
    # ⇒ conclusion 不得 PASS。此前只查「全 PASS 但 rc≠0」，漏掉「逐 AC INCONCLUSIVE
    # + conclusion PASS + rc=0」两门全绿的假 PASS。
    # [A21] 段专属前缀：与 A22 的同名规则区分，负控 token 不得跨门互命中。
    if not all_pass and txt(doc.get('conclusion')) == 'PASS':
        bad(f'[A21] {vname} 判词 INCONCLUSIVE/FAIL 但结论 PASS（任一非 PASS 不得写 PASS 结论）')
    if 'DONE' in up:
        if not all_pass:
            bad(f'{name} 转 DONE 前判词未全 PASS')
        if txt(doc.get('conclusion')) != 'PASS':
            bad(f'{name} 转 DONE 前结论非 PASS：{txt(doc.get("conclusion"))}')

if fail == 0:
    print(f'OK A21 review verdict：{len(ticket_paths)} 份 ticket 中 REVIEW/DONE 态判词齐备')
raise SystemExit(fail)
PY
rc=$?
if [ "$rc" = 0 ]; then
  ok "A21 review verdict：校验通过"
else
  bad "A21 review verdict：判词缺失或不一致（见上）"
fi
return "$fail"
}

a22_check() {
# A22 —— review-verify 机检入口（O2 负控宿主，2026-12-07）。
# A21 已由 O1 的 verdict 产物门占用；本门只负责把 CHECKLIST IR-1a~1g 的
# 自动化脚本 review-verify.sh 接进门链，使负控能进 run-negative.sh 语料。
echo
echo "== A22) review-verify（IR-1a~1g 一条命令） =="

TICKET_DIR="$ROOT/docs/dev/tickets"
shopt -s nullglob
tickets=("$TICKET_DIR"/*.md)
shopt -u nullglob
if [ "${#tickets[@]}" = 0 ]; then
  ok "A22 review-verify：无 ticket 产物，SKIP"
  return 0
fi

# [A22] 段专属前缀：脚本原始 FAIL/OK 行逐行加前缀，负控 token 不得被 A21 段救活。
A22_OUT="$(
  bash "$REPO/apt-dir/scripts/review-verify.sh" --root "$ROOT" 2>&1
  printf 'RC=%s\n' "$?"
)"
rc="${A22_OUT##*$'\n'}"
A22_OUT="${A22_OUT%$'\n'*}"
if [ -n "$A22_OUT" ]; then
  while IFS= read -r line; do
    case "$line" in
      FAIL*) printf 'FAIL [A22] %s\n' "${line#FAIL }" >&2 ;;
      OK*)   printf 'OK [A22] %s\n' "${line#OK }" ;;
      *)     printf '[A22] %s\n' "$line" ;;
    esac
  done <<< "$A22_OUT"
fi
if [ "$rc" = 0 ]; then
  ok "A22 review-verify：全部通过"
else
  bad "[A22] A22 review-verify：有失败项（见上 FAIL 行）"
fi
return "$fail"
}

fail=0
if ! a6k_check; then fail=1; fi
if ! a20_check; then fail=1; fi
if ! a21_check; then fail=1; fi
if ! a22_check; then fail=1; fi

exit "$fail"
