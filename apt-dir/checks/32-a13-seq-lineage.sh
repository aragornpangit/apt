#!/usr/bin/env bash
# A13 —— 五种产物 {seq} 同源门（2026-12-03）。
#
# 为什么需要：prd/spc/ticket/ana/integration 五种文件名里的 {seq} 是同一个需求/SPEC
# 序号（team/04-naming.md 的约定），但此前只有文档约定，没有机检：下游产物挂错
# {seq} 时追溯链会断，而结构门全绿。本门真扫产物文件名，把这条约定变成硬约束。
#
# 判据（对 $ROOT 的真实产物）：
#   ① 无产物 → SKIP（技能库自身、未拆票项目没有产物可查）；
#   ② 五种文件名各自符合契约 naming_contract 的模式（严格解析，不靠子串）；
#   ③ ticket / ana 的 {seq} 必须有同号 SPEC 祖先（spc{seq}-*）；
#   ④ ana 的票号前缀必须指向真实存在的 ticket（同一 {seq}.tck{NN}）；
#   ⑤ integration 的 {seq} 必须有同号 SPEC 祖先。PRD 不是强制前置（单票小改可无 PRD），
#      但若同号 PRD 存在，它天然与 SPEC 共用 {seq}，无需额外断言。
#   worktree 副本里残留的历史命名文件（如 xyz-sequence-*.md）不是产物，忽略。
# 退出码：0=PASS/SKIP；1=FAIL；2=用法错；3=缺依赖。
set -u
. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"

CONTRACT="${APT_CONTRACT_YAML:-$REPO/apt-dir/apt_contract.yaml}"
python3 - "$CONTRACT" "$ROOT" <<'PY'
import os, re, sys
import yaml

contract_path, root = sys.argv[1:]
try:
    naming = (yaml.safe_load(open(contract_path, encoding='utf-8')) or {}).get('naming_contract') or {}
except Exception as exc:
    print(f'FAIL A13 seq 同源：契约不可解析：{exc}', file=sys.stderr)
    raise SystemExit(2)
dirs = naming.get('dirs') or {}
# 模式来自契约单一来源；只把占位符换成可解析捕获组，保留 {seq}/{NN} 用于断言。
# ticket_research 的模板里 {NN} 出现两次（父票号 + ana 自身序号），是两个独立计数器，
# 所以第二次必须用另一个组名 ana_nn：既避免重复命名组编译失败，也不错误地要求两者相等。
def compile_pattern(template):
    rx = re.escape(template)
    rx = rx.replace(r'\{seq\}', r'(?P<seq>\d+)')
    rx = rx.replace(r'\{NN\}', r'(?P<nn>\d+)', 1)
    rx = rx.replace(r'\{NN\}', r'(?P<ana_nn>\d+)')
    rx = rx.replace(r'\{slug\}', r'(?P<slug>.+)')
    rx = rx.replace(r'\{YYMMDDHHMM\}', r'(?P<ts>\d{10})')
    rx = rx.replace(r'\{N\}', r'(?P<v>\d+)')
    return re.compile('^' + rx + '$')

P = {
    'prd': compile_pattern(naming.get('prd', '')),
    'spec': compile_pattern(naming.get('spec', '')),
    'ticket': compile_pattern(naming.get('ticket', '')),
    'ana': compile_pattern(naming.get('ticket_research', '')),
    'handoff': compile_pattern(naming.get('integration_handoff', '')),
}
missing = [k for k, v in P.items() if not naming.get({'prd':'prd','spec':'spec','ticket':'ticket','ana':'ticket_research','handoff':'integration_handoff'}[k])]
if missing:
    print(f'FAIL A13 seq 同源：契约缺命名模式 {" ".join(missing)}', file=sys.stderr)
    raise SystemExit(2)

scan = {
    'prd': (dirs.get('prd') or 'docs/pd/prd', 'prd'),
    'spec': (dirs.get('spec') or 'docs/pd/spec', 'spec'),
    'ticket': (dirs.get('ticket') or 'docs/dev/tickets', 'ticket'),
    'ana': (dirs.get('ticket_research') or 'docs/dev/analyst', 'ana'),
    'handoff': ('docs/handoff', 'handoff'),
}
rows = {k: [] for k in P}
total = 0
for kind, (rel, _) in scan.items():
    d = os.path.join(root, rel)
    if not os.path.isdir(d):
        continue
    for name in sorted(os.listdir(d)):
        if not name.endswith('.md'):
            continue
        m = P[kind].match(name)
        if not m:
            continue  # 非产物的说明文件（README / org-chart 等）不参与
        total += 1
        rows[kind].append((name, m.groupdict()))

if total == 0:
    print('OK   A13 seq 同源：无产物，SKIP')
    raise SystemExit(0)

fail = 0
def bad(msg):
    global fail
    print(f'FAIL A13 seq 同源：{msg}', file=sys.stderr)
    fail = 1

LABEL = {'ticket': 'ticket', 'ana': 'ana', 'handoff': 'integration'}
spec_seqs = {d['seq'] for _, d in rows['spec']}
ticket_ids = {(d['seq'], d['nn']) for _, d in rows['ticket']}
for kind in ('ticket', 'ana', 'handoff'):
    for name, d in rows[kind]:
        if d['seq'] not in spec_seqs:
            bad(f'{LABEL[kind]} 的 seq={d["seq"]} 无同号 SPEC 祖先：{name}')
        if kind == 'ana' and (d['seq'], d['nn']) not in ticket_ids:
            bad(f'ana 的票号 {d["seq"]}.tck{d["nn"]} 无对应 ticket：{name}')

if fail == 0:
    counts = ' '.join(f'{k}={len(v)}' for k, v in rows.items())
    print(f'OK   A13 seq 同源：{counts} 五种产物 seq 链一致')
raise SystemExit(fail)
PY
rc=$?
if [ "$rc" = 0 ]; then
  ok "A13 五种产物 seq 同源：校验通过"
else
  bad "A13 五种产物 seq 同源：存在断链（见上）"
fi
exit "$rc"
