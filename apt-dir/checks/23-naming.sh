#!/usr/bin/env bash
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
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"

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
# ⑤ 旧角色 tl 短名残留（B2b）：apt-testleader 不得在非豁免处出现。
# 豁免：legacy_allowlist、CHANGELOG 历史行、契约自身、本门（判据本体）、registry（负控样本）。
_hits=0
while IFS= read -r _f; do
  case "$_f" in
    */.git/*) continue ;;
    */CHANGELOG.md|*/apt_contract.yaml|*/README.md|*/registry.yaml|*/23-naming.sh|*/docs/*) continue ;;
  esac
  if grep -qF 'apt-testleader' "$_f" 2>/dev/null; then
    printf "FAIL\t旧角色短名残留：%s（含 apt-testleader）\n" "$_f"; _hits=$((_hits+1))
  fi
done < <(git -C "$REPO" ls-files 2>/dev/null || find "$REPO" -maxdepth 3 -type f)
if [ "$_hits" = 0 ]; then
  printf "OK\t旧角色短名无残留（apt-testleader 已收敛）\n"
fi
)"
# here-string 而非管道：管道里的 while 跑在子 shell，bad 设的 fail 传不回本进程。
while IFS=$'\t' read -r tag msg; do
  [ -n "${tag:-}" ] || continue
  case "$tag" in
    OK)   ok "$msg" ;;
    FAIL) bad "$msg" ;;
  esac
done <<< "$NAME_OUT"
[ -n "$NAME_OUT" ] || bad "命名检查未产出结果（解析段异常）"
exit "$fail"
