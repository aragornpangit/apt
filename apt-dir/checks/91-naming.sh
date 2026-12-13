#!/usr/bin/env bash
# naming 模块：NAME / A19 两项命名门物理合并（W3）。
# 每段包函数、段内判据一律用 return；_lib.sh 只在模块头 source 一次。
source "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"
echo

name_check() {
# 23-naming.sh —— 项目命名门（门 id：NAME，2026-11-22 项目改名时新增）
#
# 为什么需要：项目名与角色名前缀此前只写在散文里，改名只能 grep 全仓猜，改完也没有东西
# 保证「契约声明的命名」和磁盘一致——漏改一个目录、一个 run_id、一处旧前缀都会静默漂移。
# 单一来源：契约 `naming:` 段。本门只断言契约与磁盘一致，不在此重复写死任何项目名；
# 旧项目名 / 旧前缀一律从契约读，因此本文件自身不含旧名（否则会被自己扫出来）。
#
# 判据：① skills: 的 key 集合 == naming.role_prefix + naming.roles；且每个角色目录存在、
#       SKILL.md frontmatter 的 name 与目录同名；② version_sources 可解析；
#       ③ 命名范围内不得残留旧名前缀 / 旧项目名（契约自身与 legacy_allowlist 除外）。
#
# 两种运行形态都必须成立（两个根由 `_lib.sh` 给出，不在这里重算）：
#   · 维护模式：$REPO = 技能仓且 $SKILLS_DIR = 同一个目录 → 扫整仓。
#   · 被服务项目：$REPO = 技能目录的安装落点、$SKILLS_DIR = 项目的技能落点根
#     （角色目录与 SKILL.md 在那里，同 A1 的解析顺序）→ 只扫技能落点，不扫项目业务代码。

echo "== NAME) 项目命名与磁盘一致（契约 naming:）=="
NAME_OUT="$(python3 - "$CONTRACT_YAML" "$REPO" "$SKILLS_DIR" "$APT_PROFILE" <<'PYNAME'
import os, sys, yaml

contract_path, repo, skills_dir, profile = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
try:
    contract = yaml.safe_load(open(contract_path, encoding='utf-8')) or {}
except Exception as exc:  # 解析失败必须当场变红，不能静默当通过
    print(f'FAIL\t契约不可解析：{exc}')
    raise SystemExit
# 按实际安装清单裁剪（2026-12-06）：显式组合 > profile 默认 roles。
explicit = os.environ.get('APT_ROLES', '').split()
installed = set(explicit) if explicit else (
    set(((contract.get('profiles') or {}).get(profile) or {}).get('roles') or [])
    if profile else None
)

naming = contract.get('naming') or {}
if not naming:
    print('FAIL\t契约缺 naming 段（项目名与角色名前缀的唯一来源）')
    raise SystemExit

project = str(naming.get('project') or '').strip()
prefix = str(naming.get('role_prefix') or '').strip()
roles = [str(r).strip() for r in (naming.get('roles') or []) if str(r).strip()]
old_project = str(naming.get('project_previous') or '').strip()
old_prefix = str(naming.get('role_prefix_previous') or '').strip()
allow = [str(p) for p in (naming.get('legacy_allowlist') or [])]
if not project or not prefix or not roles:
    print('FAIL\tnaming 缺 project / role_prefix / roles')
    raise SystemExit

# 同一份文件可能以「仓内路径」或「落点路径」出现，所以历史载体按 basename 也放行；
# 契约自身是旧名的定义处，永远放行。
allow_names = {os.path.basename(a.rstrip('/')) for a in allow} | {os.path.basename(contract_path)}
def allowed(rel):
    if os.path.basename(rel) in allow_names:
        return True
    return any(rel == a or rel.endswith('/' + a.rstrip('/')) for a in allow)

# ① 契约 skills 与 naming.roles 一一对应
skills = contract.get('skills') or {}
want = {prefix + r for r in roles}
got = set(skills)
for key in sorted(want - got):
    print(f'FAIL\t契约 skills 缺角色键：{key}')
for key in sorted(got - want):
    print(f'FAIL\t契约 skills 多出角色键：{key}')
if not (want - got) and not (got - want):
    print(f'OK\t契约 skills 与 naming.roles 一致（{len(roles)} 个角色，前缀 {prefix}）')

def find_role(directory):
    """角色目录既可能在 $REPO 根（维护模式），也可能在技能落点根（被服务项目）。"""
    for base in (repo, skills_dir):
        path = os.path.join(base, directory)
        if os.path.isdir(path) and os.path.isfile(os.path.join(path, 'SKILL.md')):
            return path
    return ''

# ② 角色目录 + frontmatter name 同名
bad_dirs = 0
roles_to_check = [r for r in roles if installed is None or prefix + r in installed]
for role in roles_to_check:
    directory = prefix + role
    found = find_role(directory)
    if not found:
        print(f'FAIL\t角色目录或 SKILL.md 不存在：{directory}')
        bad_dirs += 1
        continue
    declared = ''
    with open(os.path.join(found, 'SKILL.md'), encoding='utf-8', errors='replace') as fh:
        for line in fh:
            if line.startswith('name:'):
                declared = line.split(':', 1)[1].strip()
                break
    if declared != directory:
        print(f'FAIL\t{directory}/SKILL.md frontmatter name={declared!r} ≠ 目录名')
        bad_dirs += 1
if bad_dirs == 0:
    print(f'OK\t{len(roles_to_check)} 个角色目录与 SKILL.md frontmatter name 一致')

# ③ version_sources 可解析（同 A1：先按仓内路径，再按落点同名目录的 SKILL.md）
missing = []
for src in (contract.get('version_sources') or []):
    src = str(src)
    if installed is not None and src.startswith('apt-') and src.endswith('/SKILL.md'):
        sk = src.split('/')[0]
        if sk not in installed:
            continue
    if os.path.exists(os.path.join(repo, src)):
        continue
    if os.path.isfile(os.path.join(skills_dir, os.path.basename(os.path.dirname(src)), 'SKILL.md')):
        continue
    missing.append(src)
for src in missing:
    print(f'FAIL\tversion_sources 无法解析：{src}')
if not missing:
    print('OK\tversion_sources 全部可解析')

# ④ 覆盖性：契约声明的每个角色都必须出现在 version_sources 里。
# 这条堵的是 A1 的自证循环 —— A1 的待检清单取自被测契约自身，把某个角色从清单里删掉，
# A1 仍绿；NAME 门在这里交叉断言「skills 键 ⊆ version_sources 的顶层目录」。
vs_dirs = {str(s).split('/')[0] for s in (contract.get('version_sources') or [])}
if installed is not None:
    want = want & installed
uncovered = sorted(want - vs_dirs)
for key in uncovered:
    print(f'FAIL\tversion_sources 未覆盖角色：{key}')
if not uncovered:
    print(f'OK\tversion_sources 覆盖全部 {len(roles)} 个角色')

# ④ 旧名残留扫描：维护模式扫整仓；被服务项目只扫技能落点，不扫项目业务代码
needles = [x for x in (old_prefix, old_project) if x]
if not needles:
    print('OK\t契约未声明旧项目名 / 旧前缀，无需残留扫描')
else:
    maintenance = os.path.realpath(repo) == os.path.realpath(skills_dir)
    scan_roots = [repo] if maintenance else [skills_dir]
    # 跳过本地状态目录。**不点名**目录名：点名会把旧名的字面量写进本文件，门会扫到自己
    # （2026-11-22 实测踩过）。规则：以 `.` 开头的目录都是客户端/工具的本地状态（版本库、
    # worktree 台账、缓存），不是随仓分发的内容；点开头的**文件**（如 .gitignore）仍然扫描。
    skip_dirs = {'__pycache__', 'node_modules'}
    hits = []
    for scan_root in scan_roots:
        for root, dirs, files in os.walk(scan_root):
            dirs[:] = [d for d in dirs if d not in skip_dirs and not d.startswith('.')]
            for filename in files:
                if filename == '.git':   # worktree 的 .git 是指向主仓的指针文件，路径不属于项目内容
                    continue
                full = os.path.join(root, filename)
                rel = os.path.relpath(full, scan_root)
                if allowed(rel):
                    continue
                if any(needle in filename for needle in needles):
                    hits.append(f'{rel}（文件名）')
                    continue
                try:
                    with open(full, encoding='utf-8') as fh:
                        text = fh.read()
                except (UnicodeDecodeError, OSError):
                    continue
                for needle in needles:
                    if needle.lower() in text.lower():
                        hits.append(f'{rel}（含 {needle}）')
                        break
    if hits:
        for hit in hits[:20]:
            print(f'FAIL\t旧名残留：{hit}')
        if len(hits) > 20:
            print(f'FAIL\t旧名残留另有 {len(hits) - 20} 处（只列前 20）')
    else:
        where = '整仓' if maintenance else f'技能落点 {os.path.relpath(skills_dir, repo)}'
        print(f'OK\t{where}无旧名残留（旧前缀 {old_prefix or "-"} / 旧项目名 {old_project or "-"}；白名单 {len(allow)} 条）')
PYNAME
# ⑤ 旧角色名残留（工单 04）：契约 legacy_role_names 中的历史角色短名，
# 拼上前缀后逐词扫描；新名 apt-tm/apt-te/apt-de 是现行角色，不在此列。
# 豁免：CHANGELOG 历史行、契约自身、本门（判据本体）、registry（负控样本）、
# A8b 扫描门、README 说明、文档/测试判据本体。
_hits=0
while IFS= read -r _f; do
  case "$_f" in
    */.git/*) continue ;;
    docs/*|*/CHANGELOG.md|*/apt_contract.yaml|*/README.md|*/registry.yaml|*/91-naming.sh|*/90-structure.sh|*/10-a6b-perharness.sh|*/15-a6h-baseline.sh|*/16-a6i-workflow.sh|*/QUICKSTART.md|tests/test_apt.py|tests/test_project_permissions.sh|tests/test_verification_readiness.py|*/docs/*|references/*|*/references/*|tests/*|*/tests/*) continue ;;
  esac
  if LC_ALL=C grep -qiE 'apt-(testleader|reviewer|tl|htm|hte)([^a-z0-9-]|$)' "$_f" 2>/dev/null; then
    printf "FAIL\t旧角色名残留：%s\n" "$_f"; _hits=$((_hits+1))
  fi
done < <(git -C "$REPO" ls-files 2>/dev/null || find "$REPO" -maxdepth 3 -type f)
if [ "$_hits" = 0 ]; then
  printf "OK\t旧角色名无残留（历史角色短名已收敛）\n"
fi
)"
# here-string 而非管道：管道里的 while 跑在子 shell，bad 设的 fail 传不回本进程。
while IFS=$'\t' read -r tag msg; do
  [ -n "${tag:-}" ] || continue
  case "$tag" in
    OK)   ok "$msg" ;;
    FAIL) bad "[NAME] $msg" ;;
  esac
done <<< "$NAME_OUT"
[ -n "$NAME_OUT" ] || bad "[NAME] 命名检查未产出结果（解析段异常）"
}

a19_check() {
# A19 —— 产物 {seq} 同源门（2026-12-03；B7 commit ① 删旧 bundle 交付物后谱系 AC→SPEC→ticket）。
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
# 时间戳 `{YYMMDDHHMM}`→`{YYMMDD}T{HHMM}`），本门原写死的旧键名会让契约被读成空模板 ⇒
# 启动即 FAIL「契约缺命名模式」。2026-12-13 07R(P0)：集成交付记录取消，`integration_record`
# 旧键必须缺失；旧 `{seq}-integration-*` 文件回潮由独立反向断言抓红。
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
}
P = {k: compile_pattern(naming.get(v, '')) for k, v in KEYS.items()}
missing = [k for k, v in KEYS.items() if not naming.get(v)]
if missing:
    print(f'FAIL A19 seq 同源：契约缺命名模式 {" ".join(missing)}', file=sys.stderr)
    raise SystemExit(2)
if 'integration_record' in naming or any('integration' in str(v) for v in naming.values()):
    print('FAIL A19 seq 同源：契约回潮 integration_record 集成交付记录命名', file=sys.stderr)
    raise SystemExit(2)

scan = {
    'spec': (dirs.get('spec') or 'docs/pd/spec', 'spec'),
    'ticket': (dirs.get('ticket') or 'docs/dev/tickets', 'ticket'),
    'ana': (dirs.get('research') or 'docs/analysisDpt', 'ana'),
}

# 07R(P0)：集成交付记录已取消，旧产物 `{seq}-integration-*` 出现即红，不因有同号 SPEC 而放行。
legacy_integration = re.compile(r'^[0-9]+-integration-[0-9]{6}T[0-9]{4}-V[0-9]+\.md$')
legacy_hits = []
handoff_dir = os.path.join(root, 'docs/handoff')
if os.path.isdir(handoff_dir):
    for name in sorted(os.listdir(handoff_dir)):
        if legacy_integration.match(name):
            legacy_hits.append(name)
rows = {k: [] for k in P}
# 谱系补充：AC（{seq}.acc-*）的 seq 必须与 SPEC 同源。
ac_re = re.compile(r'^([0-9]+)\.acc-')
ac_seqs = set()
acc_dir = os.path.join(root, 'docs/pd/acceptance')
if os.path.isdir(acc_dir):
    for n in os.listdir(acc_dir):
        m = ac_re.match(n)
        if m: ac_seqs.add(m.group(1))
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

if total == 0 and not legacy_hits:
    print('OK   A19 seq 同源：无产物，SKIP')
    raise SystemExit(0)

fail = 0
def bad(msg):
    global fail
    print(f'FAIL A19 seq 同源：{msg}', file=sys.stderr)
    fail = 1

LABEL = {'ticket': 'ticket', 'ana': 'ana'}
for name in legacy_hits:
    bad(f'集成交付记录产物已取消，禁止存在旧文件：{name}')
spec_seqs = {d['seq'] for _, d in rows['spec']}
for kind in ('ticket', 'ana'):
    for name, d in rows[kind]:
        if d['seq'] not in spec_seqs:
            bad(f'{LABEL[kind]} 的 seq={d["seq"]} 无同号 SPEC 祖先：{name}')

if fail == 0:
    counts = ' '.join(f'{k}={len(v)}' for k, v in rows.items())
    for label, seqs in (('AC', ac_seqs),):
        for sq in sorted(seqs - spec_seqs):
            bad(f'{label} 的 seq={sq} 无同号 SPEC 祖先')
    print(f'OK   A19 seq 同源：{counts} 产物 seq 链一致（AC→SPEC→ticket）')
raise SystemExit(fail)
PY
)"
rc=$?
[ -z "$A19_OUT" ] || printf '%s\n' "$A19_OUT"
if [ "$rc" -ne 0 ]; then
  bad "[NAME] A19 产物 seq 同源：存在断链或旧集成交付记录（见上）"
fi
}


if ! name_check; then fail=1; fi
if ! a19_check; then fail=1; fi

exit "$fail"
