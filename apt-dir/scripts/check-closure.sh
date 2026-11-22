#!/usr/bin/env bash
# check-closure.sh —— 引用闭包预算门（2026-11-21 修 F3）
#
# 为什么需要：skill_budgets 只管 SKILL.md 字节，真正的加载成本在它引用的文档里。
# 而且「必读」和「只出现路径（按需/回退）」是两件事：把回退路径算进必读会把预算定歪
# （实例：apt-am 1005 行里 674 行是 REA 的离线回退路径，实际必读只 331 行）。
#
# 口径：
#   must-read = SKILL.md 行数 + 它引用的、且未被 closure_budgets.on_demand 豁免的 .md 行数
#   on-demand = 命中 on_demand 通配的引用：不计入预算，但必须真出现在该角色 SKILL.md 里
#   上限按角色形态取：pane → pane_max，subagent → subagent_max（单一来源 apt_contract.yaml）
#
# 用法：
#   bash apt-dir/scripts/check-closure.sh [--verbose] [<repo-root>]
# 退出码：0 全绿；1 有超限 / 陈旧声明 / 解析失败
set -eu

VERBOSE=0
ROOT=""
for arg in "$@"; do
  case "$arg" in
    --verbose) VERBOSE=1 ;;
    -*) echo "unknown arg: $arg" >&2; exit 2 ;;
    *) ROOT="$arg" ;;
  esac
done
REPO="$(cd -P "$(dirname "$0")/../.." && pwd -P)"
[ -n "$ROOT" ] && REPO="$(cd -P "$ROOT" && pwd -P)"

PY="${APT_PYTHON:-}"
if [ -z "$PY" ] || ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
  for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY="$c"; break; fi
  done
fi
PY="${PY:-${APT_PYTHON:-python3}}"
[ -n "${APT_PYTHON:-}" ] && PY="$APT_PYTHON"
exec "$PY" - "$REPO" "$VERBOSE" <<'PY'
import os, re, sys, glob, fnmatch

repo, verbose = sys.argv[1], sys.argv[2] == '1'
try:
    import yaml
except ImportError:
    print('FAIL\t-\t缺 PyYAML，无法解析契约', sep='')
    sys.exit(1)

contract_path = os.path.join(repo, 'apt-dir', 'apt_contract.yaml')
with open(contract_path, encoding='utf-8') as fh:
    contract = yaml.safe_load(fh)

budgets = contract.get('closure_budgets') or {}
pane_max = budgets.get('pane_max')
sub_max = budgets.get('subagent_max')
on_demand = budgets.get('on_demand') or {}
if not pane_max or not sub_max:
    print('FAIL\t-\t契约缺 closure_budgets.pane_max / subagent_max')
    sys.exit(1)

skills = contract.get('skills') or {}

def line_count(path):
    try:
        with open(path, encoding='utf-8', errors='replace') as fh:
            return sum(1 for _ in fh)
    except OSError:
        return 0

def refs_of(skill_dir, text):
    """SKILL.md 里出现的 .md 引用，解析成仓内相对路径（自身除外，避免双算）。"""
    out = set()
    self_md = os.path.normpath(os.path.join(skill_dir, 'SKILL.md'))
    for a, b in re.findall(r'`([^`]*?\.md)`|\[[^\]]*\]\(([^)]*\.md)\)', text):
        raw = (a or b).strip()
        if not raw or raw.startswith(('http://', 'https://')):
            continue
        for cand in (os.path.normpath(os.path.join(skill_dir, raw)), os.path.normpath(raw)):
            if cand == self_md:
                # 角色正文里裸写 `SKILL.md` 会解析成它自己；自身行数已在 must_lines 里算过一次，
                # 再算就是双算（2026-11-22 修：实测 dir 301 = 27 + 274，其中 274 里含 +27 自身）。
                continue
            full = os.path.join(repo, cand)
            if os.path.exists(full):
                out.add(cand)
                break
    return out

fails = 0
rows = []
for role in sorted(skills):
    spec = skills[role] or {}
    kind = spec.get('kind')
    skill_dir = role
    skill_md = os.path.join(repo, skill_dir, 'SKILL.md')
    if not os.path.exists(skill_md):
        continue
    text = open(skill_md, encoding='utf-8', errors='replace').read()
    refs = refs_of(skill_dir, text)
    patterns = on_demand.get(role) or []
    dem, must = [], []
    for r in sorted(refs):
        (dem if any(fnmatch.fnmatch(r, p) for p in patterns) else must).append(r)
    must_lines = line_count(skill_md) + sum(line_count(os.path.join(repo, r)) for r in must)
    dem_lines = sum(line_count(os.path.join(repo, r)) for r in dem)
    cap = (pane_max if kind == 'pane' else sub_max)
    status = 'OK' if must_lines <= cap else 'FAIL'
    if status == 'FAIL':
        fails += 1
    rows.append((status, role, kind, must_lines, cap, dem_lines, must, dem))
    # 陈旧声明：on_demand 里的通配没有任何命中
    for p in patterns:
        if not any(fnmatch.fnmatch(r, p) for r in refs):
            fails += 1
            rows.append(('FAIL', role, kind, 0, cap, 0, [], [p + ' (陈旧声明：SKILL.md 未引用)']))

rows.sort(key=lambda r: (r[1]))
for status, role, kind, must, cap, dem, must_list, dem_list in rows:
    if status == 'FAIL' and must == 0 and dem_list:
        print(f'FAIL\t{role}\t{kind}\t{dem_list[0]}')
        continue
    head = f'{status}\t{role}\t{kind}\tmust-read={must}/{cap}行\ton-demand={dem}行'
    print(head)
    if verbose:
        for r in must_list:
            print(f'      + {line_count(os.path.join(repo, r)):>4} {r}')
        for r in dem_list:
            print(f'      ~ {line_count(os.path.join(repo, r)):>4} {r}  [on-demand]')

if verbose:
    print(f'\n预算：pane_max={pane_max} subagent_max={sub_max}'
          f'（target_pane_max={budgets.get("target_pane_max", "-")}，基线 {budgets.get("baseline_date", "-")}）')
print('CLOSURE_ALL_PASS' if fails == 0 else f'CLOSURE_HAS_FAIL={fails}')
sys.exit(0 if fails == 0 else 1)
PY
