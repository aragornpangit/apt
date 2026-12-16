#!/usr/bin/env bash
# review-verify.sh —— 把 apt-de/references/CHECKLIST.md 的 IR-1a~1g 自动化为一条命令（apt-spec-reviewer 独立评审判词入口）。
#
# 用法：bash scripts/review-verify.sh [--root DIR] [--ticket FILE] [--verdict FILE] [--base REF]
# 输出纪律：**只列失败项 + 末尾一行通过计数**，不逐条打印 OK。
# rc：0=全部通过；1=有失败；2=用法错；3=缺依赖。
#
# 过期工具引用（tools/selfproof/*、tools/gate/*、master-intake.sh）一律不调用 ——
# 本仓没有 tools/ 目录；等价物是 A21 的 verdict schema + 本脚本的 git/文件机检。
set -u
ROOT="."; TICKET=""; VERDICT=""; BASE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2:?missing root}"; shift ;;
    --ticket) TICKET="${2:?missing ticket}"; shift ;;
    --verdict) VERDICT="${2:?missing verdict}"; shift ;;
    --base) BASE="${2:?missing base}"; shift ;;
    -*) echo "用法错：未知参数 $1" >&2; exit 2 ;;
    *) echo "用法错：多余参数 $1" >&2; exit 2 ;;
  esac
  shift
done
SELF_DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
SCHEMA="$SELF_DIR/../artifacts/review.schema.yaml"
[ -f "$SCHEMA" ] || { echo "review-verify: 缺 review schema：$SCHEMA" >&2; exit 3; }
command -v python3 >/dev/null 2>&1 || { echo "review-verify: 缺 python3" >&2; exit 3; }

python3 - "$ROOT" "$SCHEMA" "$TICKET" "$VERDICT" "$BASE" <<'PY'
import glob, os, re, subprocess, sys
import yaml

root, schema_path, ticket_arg, verdict_arg, base_arg = sys.argv[1:6]
schema = yaml.safe_load(open(schema_path, encoding='utf-8')) or {}
review_dir = os.path.join(root, str(schema.get('dir') or 'docs/dev/reviews'))
pattern = re.compile(str(schema.get('filename_pattern') or r'.*'))
AC_RE = re.compile(r'\b[0-9]+\.ac[0-9]{2}\b')
NEGATIVE = ('不存在', '没有', '从未', '找不到')
total = 0
passed = 0
failures = []

def check(name, ok, msg=''):
    global total, passed
    total += 1
    if ok:
        passed += 1
    else:
        failures.append(f'FAIL {name} {msg}')

def git(*args):
    p = subprocess.run(('git', '-C', root) + args, stdout=subprocess.PIPE,
                       stderr=subprocess.DEVNULL, text=True)
    return p.returncode, p.stdout.strip()

def load_yaml(path):
    try:
        d = yaml.safe_load(open(path, encoding='utf-8')) or {}
        return d if isinstance(d, dict) else {}
    except Exception:
        return {}

def ticket_files():
    if ticket_arg:
        return [ticket_arg]
    return sorted(glob.glob(os.path.join(root, 'docs/dev/tickets', '*.md')))

def verdict_for(key, doc, name):
    if verdict_arg:
        return verdict_arg if os.path.basename(verdict_arg).startswith(key) else None
    for p in sorted(glob.glob(os.path.join(review_dir, '*.yaml'))):
        b = os.path.basename(p)
        if b.startswith(key) and pattern.match(b):
            return p
    return None

for tpath in ticket_files():
    name = os.path.basename(tpath)
    m = re.match(r'^(?:spc)?([0-9]+\.tck[0-9]{2})', name)
    if not m:
        continue
    key = m.group(1)
    body = open(tpath, encoding='utf-8', errors='replace').read()
    sm = re.search(r'^\s*(?:[-*#]+\s*)*状态\s*[：:]\s*(.*)$', body, re.M)
    status = (sm.group(1) if sm else '').upper()
    if 'REVIEW' not in status and 'DONE' not in status:
        continue
    cm = re.search(r'^\s*candidate_commit\s*[：:]\s*([0-9a-fA-F]{40})', body, re.M)
    ticket_commit = cm.group(1).lower() if cm else ''
    vpath = verdict_for(key, body, name)
    if not vpath:
        failures.append(f'FAIL [A22] IR-1c {name} 缺判词文件（{key}）')
        total += 1
        continue
    doc = load_yaml(vpath)
    vb = os.path.basename(vpath)
    vcommit = str(doc.get('candidate_commit') or '').strip().lower()

    # IR-1a commit 可达（不是"存在"，是"可达"）
    if ticket_commit:
        rc, _ = git('cat-file', '-t', ticket_commit)
        check('IR-1a', rc == 0, f'{name} candidate_commit={ticket_commit} 不在对象库')
        rc, _ = git('merge-base', '--is-ancestor', ticket_commit, 'HEAD')
        check('IR-1a', rc == 0, f'{name} candidate_commit 不在 HEAD 祖先链上')
    else:
        check('IR-1a', False, f'{name} 缺 candidate_commit')

    # IR-1b 交付区间非空（给了 --base 才机检）
    if base_arg:
        rc, out = git('rev-list', '--count', f'{base_arg}..HEAD')
        check('IR-1b', rc == 0 and out.isdigit() and int(out) > 0,
              f'{name} {base_arg}..HEAD 交付区间为空或不可达')

    # IR-1c 门读数带命令（cmd + rc 两态）
    readings = doc.get('gate_readings') or []
    ok = isinstance(readings, list) and len(readings) > 0 and all(
        isinstance(g, dict) and str(g.get('cmd') or '').strip() and isinstance(g.get('rc'), int)
        for g in readings)
    check('IR-1c', ok, f'{vb} gate_readings 缺 cmd/rc 或为空')

    # IR-1d 证据路径存在（替代已退役的 tools/selfproof/selfproof.sh）
    verdicts = doc.get('verdicts') or []
    for v in verdicts:
        if not isinstance(v, dict):
            continue
        ev = str(v.get('evidence') or '').strip()
        if not ev:
            check('IR-1d', False, f'{vb} {v.get("ac", "?")} 缺证据路径')
            continue
        p = ev if os.path.isabs(ev) else os.path.join(root, ev)
        check('IR-1d', os.path.exists(p), f'[A22] {vb} {v.get("ac", "?")} [A22] 证据路径不存在：{ev}')

    # IR-1e 集合统计护栏：票面每个 acNN 都要有判词 + finding_trace 三列齐备
    covered = {str(v.get('ac') or '').strip() for v in verdicts if isinstance(v, dict)}
    for ac in sorted(set(AC_RE.findall(body))):
        check('IR-1e', ac in covered, f'[A22] {name} 票面引用 {ac}，{vb} 无对应判词（[A22] 集合护栏失效）')
    trace = doc.get('finding_trace') or []
    check('IR-1e', isinstance(trace, list) and len(trace) > 0 and all(
        isinstance(x, dict) and all(str(x.get(f) or '').strip() for f in ('finding', 'action', 'status'))
        for x in trace), f'[A22] {vb} finding_trace 条目缺 finding/action/status（[A22] 集合护栏失效）')

    # IR-1e2 分支基线落后一格
    rc, out = git('rev-list', '--count', 'HEAD..master')
    if rc == 0 and out.isdigit():
        check('IR-1e2', int(out) == 0, f'[A22] {name} 分支[A22] 基线落后 master {out} 笔（先 rebase 再判 PASS）')

    # IR-1f 否定式结论必须有证据支撑
    conclusion = str(doc.get('conclusion') or '').strip()
    if any(w in conclusion for w in NEGATIVE) and not verdicts:
        check('IR-1f', False, f'{vb} 否定式结论但无判词证据（范围未覆盖）')
    else:
        check('IR-1f', True)

    # IR-1g 门必须给正反两态证据：结论与门读数 rc 一致
    rcs = [g.get('rc') for g in readings if isinstance(g, dict)]
    non_pass = [v for v in verdicts if isinstance(v, dict)
                and str(v.get('verdict') or '').strip() != 'PASS']
    # 复核补丁 2026-12-07：任一 verdict 非 PASS ⇒ conclusion 不得 PASS。
    if conclusion == 'PASS' and non_pass:
        check('IR-1g', False,
              f'[A22] {vb} [A22] 判词 INCONCLUSIVE/FAIL 但结论 PASS（任一非 PASS 不得写 PASS 结论）')
    elif conclusion == 'PASS':
        ok = bool(rcs) and all(r == 0 for r in rcs)
        check('IR-1g', ok, f'{vb} 结论=PASS 但门读数 rc={rcs} 不全为 0')
    elif conclusion in ('FAIL', 'INCONCLUSIVE'):
        ok = bool(rcs) and any(r != 0 for r in rcs)
        check('IR-1g', ok, f'{vb} 结论={conclusion} 但门读数 rc={rcs} 无非零')
    else:
        check('IR-1g', False, f'{vb} 结论非法或缺：{conclusion or "空"}')

if total == 0:
    print('PASS 0/0（无 REVIEW/DONE 态 ticket，SKIP）')
    sys.exit(0)
for line in failures:
    print(line, file=sys.stderr)
print(f'PASS {passed}/{total}')
sys.exit(1 if failures else 0)
PY
