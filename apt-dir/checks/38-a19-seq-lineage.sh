#!/usr/bin/env bash
# A19 —— 产物 {seq} 同源门（2026-12-03；2026-12-10 删除 SPEC 后四段谱系 AC→SPEC→ticket→tckBundle）。
#
# 为什么需要：acc/spc/ticket/integration 等文件名里的 {seq} 是同一个需求/SPEC
# 序号（team/04-naming.md 的约定），但此前只有文档约定，没有机检：下游产物挂错
# {seq} 时追溯链会断，而结构门全绿。本门真扫产物文件名，把这条约定变成硬约束。
#
# 判据（对 $ROOT 的真实产物）：
#   ① 无产物 → SKIP（技能库自身、未拆票项目没有产物可查）；
#   ② 各产物文件名符合契约 naming_contract 的模式（严格解析，不靠子串）；
#   ③ ticket / ana / integration 的 {seq} 必须有同号 SPEC 祖先（{seq}.spc-*）；
#   ⑤ ana 自 v2 起是**需求级**（`{seq}.ana{NN}`，`{seq}` 取自 SPEC），不再携带父票号
#      `tck{NN}`（v1 的 `spc{seq}.tck{NN}.ana{NN}-…` 已退役）。故不做「ana 票号必须有
#      对应 ticket」的断言 —— 那条判据在 v2 命名下已无对象。
#   worktree 副本里残留的历史命名文件（如 xyz-sequence-*.md）不是产物，忽略。
# 退出码：0=PASS/SKIP；1=FAIL；2=用法错；3=缺依赖。
set -u
. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"

CONTRACT="${APT_CONTRACT_YAML:-$REPO/apt-dir/apt_contract.yaml}"
# 捕获 stdout 再统一回显：无产物时 python 自己打了「无产物，SKIP」，下面的 bash 收尾
# 若再加一行「校验通过」，同一道门会同时说 SKIP 和 PASS（2026-12-07 修：A19 进 runtime
# 面后每次安装都跑，两行矛盾文案成了日常噪声）。stderr 的 FAIL 明细不经过这里，照旧直出。
A19_OUT="$(python3 - "$CONTRACT" "$ROOT" <<'PY'
import os, re, sys
import yaml

contract_path, root = sys.argv[1:]
try:
    naming = (yaml.safe_load(open(contract_path, encoding='utf-8')) or {}).get('naming_contract') or {}
except Exception as exc:
    print(f'FAIL A19 seq 同源：契约不可解析：{exc}', file=sys.stderr)
    raise SystemExit(2)
dirs = naming.get('dirs') or {}
# 模式来自契约单一来源；只把占位符换成可解析捕获组，保留 {seq}/{NN} 用于断言。
# ticket_research 的模板里 {NN} 出现两次（父票号 + ana 自身序号），是两个独立计数器，
# 所以第二次必须用另一个组名 ana_nn：既避免重复命名组编译失败，也不错误地要求两者相等。
# 2026-12-07 合流：命名契约 v2 后键名与占位符都变了（`ticket_research`→`research`、
# `integration_handoff`→`integration_record`、时间戳 `{YYMMDDHHMM}`→`{YYMMDD}T{HHMM}`），
# 本门原写死的旧键名会让契约被读成空模板 ⇒ 启动即 FAIL「契约缺命名模式」。改成按新键读。
def compile_pattern(template):
    rx = re.escape(template)
    rx = rx.replace(r'\{seq\}', r'(?P<seq>\d+)')
    rx = rx.replace(r'\{NN\}', r'(?P<nn>\d+)', 1)
    rx = rx.replace(r'\{NN\}', r'(?P<ana_nn>\d+)')
    rx = rx.replace(r'\{slug\}', r'(?P<slug>.+)')
    # v2 时间戳是 {YYMMDD}T{HHMM}：两个占位符之间夹一个 T，先整体吃掉再回填捕获组。
    rx = rx.replace(r'\{YYMMDD\}T\{HHMM\}', r'(?P<ts>\d{6})T(?P<hm>\d{4})')
    rx = rx.replace(r'\{YYMMDDHHMM\}', r'(?P<ts>\d{10})')
    rx = rx.replace(r'\{N\}', r'(?P<v>\d+)')
    return re.compile('^' + rx + '$')

# 契约键 ←→ 产物类别。全部按 v2 契约键名读，缺键即红（契约是单一来源，不许兜底默认模板）。
KEYS = {
    'spec': 'spec',
    'ticket': 'ticket',
    'ana': 'research',
    'handoff': 'integration_record',
}
P = {k: compile_pattern(naming.get(v, '')) for k, v in KEYS.items()}
missing = [k for k, v in KEYS.items() if not naming.get(v)]
if missing:
    print(f'FAIL A19 seq 同源：契约缺命名模式 {" ".join(missing)}', file=sys.stderr)
    raise SystemExit(2)

scan = {
    'spec': (dirs.get('spec') or 'docs/pd/spec', 'spec'),
    'ticket': (dirs.get('ticket') or 'docs/dev/tickets', 'ticket'),
    'ana': (dirs.get('research') or 'docs/analysisDpt', 'ana'),
    'handoff': ('docs/handoff', 'handoff'),
}
rows = {k: [] for k in P}
# 四段谱系补充：AC（{seq}.acc-*）与 tckBundle（{seq}.tckBundle{NN}）的 seq 必须同源。
ac_re = re.compile(r'^([0-9]+)\.acc-')
bundle_re = re.compile(r'^([0-9]+)\.tckBundle[0-9]+')
ac_seqs = set()
bundle_seqs = set()
acc_dir = os.path.join(root, 'docs/pd/acceptance')
if os.path.isdir(acc_dir):
    for n in os.listdir(acc_dir):
        m = ac_re.match(n)
        if m: ac_seqs.add(m.group(1))
for d_rel in ('docs/handoff', 'docs/dev/tickets'):
    dd = os.path.join(root, d_rel)
    if os.path.isdir(dd):
        for n in os.listdir(dd):
            m = bundle_re.match(n)
            if m: bundle_seqs.add(m.group(1))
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
    print('OK   A19 seq 同源：无产物，SKIP')
    raise SystemExit(0)

fail = 0
def bad(msg):
    global fail
    print(f'FAIL A19 seq 同源：{msg}', file=sys.stderr)
    fail = 1

LABEL = {'ticket': 'ticket', 'ana': 'ana', 'handoff': 'integration'}
spec_seqs = {d['seq'] for _, d in rows['spec']}
for kind in ('ticket', 'ana', 'handoff'):
    for name, d in rows[kind]:
        if d['seq'] not in spec_seqs:
            bad(f'{LABEL[kind]} 的 seq={d["seq"]} 无同号 SPEC 祖先：{name}')

if fail == 0:
    counts = ' '.join(f'{k}={len(v)}' for k, v in rows.items())
    for label, seqs in (('AC', ac_seqs), ('tckBundle', bundle_seqs)):
        for sq in sorted(seqs - spec_seqs):
            bad(f'{label} 的 seq={sq} 无同号 SPEC 祖先')
    print(f'OK   A19 seq 同源：{counts} 产物 seq 链一致（AC→SPEC→ticket→tckBundle）')
raise SystemExit(fail)
PY
)"
rc=$?
[ -z "$A19_OUT" ] || printf '%s\n' "$A19_OUT"
if [ "$rc" -ne 0 ]; then
  bad "A19 五种产物 seq 同源：存在断链（见上）"
fi
exit "$rc"
