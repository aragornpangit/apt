#!/usr/bin/env bash
# A13 —— 验收处置表校验（2026-12-05，BCR/PRD-016 教训）。
#
# 为什么需要：验收卡住时，最大的浪费不是「没测」，而是把「事实缺口」和「决策缺口」
# 混成同一种「还要再跑一轮」。处置表把每条判据显式落到 PASS/FAIL/OOS/ACCEPTED-RISK/
# DEFERRED/MUST-NOW，只有 FAIL/MUST-NOW 阻断签收；OOS/DEFERRED 不得改写成 PASS。
#
# 单一来源：状态集合/阻断集合/每档必填项来自契约 `acceptance_disposition`；
# 表形状来自 `apt-dir/artifacts/acceptance-disposition.schema.yaml`。
# 判据（读真实产物，不是假绿门）：
#   - $ROOT/docs/handoff/*disposition*.tsv 不存在 → SKIP（技能库自身/未启用处置表）；
#   - 每份表：首行表头含必填列；status ∈ 契约白名单；
#   - 每档必填项非空（`-`/`TBD`/`待填` 不算）；criterion 唯一；
#   - DEFERRED 必须 owner+due+risk；PASS 必须 evidence；OOS/ACCEPTED-RISK 必须 risk。
# 退出码：0=PASS/SKIP；1=FAIL；2=用法错；3=缺依赖。
set -u
. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"

SCHEMA="$REPO/apt-dir/artifacts/acceptance-disposition.schema.yaml"
[ -f "$SCHEMA" ] || { bad "A13 缺处置表 schema：$SCHEMA"; exit 3; }

shopt -s nullglob
files=("$ROOT"/docs/handoff/*disposition*.tsv)
shopt -u nullglob
if [ "${#files[@]}" = 0 ]; then
  ok "A13 验收处置表：无处置表产物，SKIP"
  exit 0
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
sys.exit(fail)
PY
rc=$?
if [ "$rc" = 0 ]; then
  ok "A13 验收处置表：校验通过"
else
  bad "A13 验收处置表：字段/状态不完整（见上）"
fi
exit "$rc"
