#!/usr/bin/env bash
# 23-naming.sh —— 项目命名门（门 id：NAME，2026-11-22 项目改名时新增）
#
# 为什么需要：项目名与角色名前缀此前只写在散文里，改名只能 grep 全仓猜，改完也没有东西
# 保证「契约声明的命名」和磁盘一致——漏改一个目录、一个 run_id、一处旧前缀都会静默漂移。
# 单一来源：契约 `naming:` 段。本门只断言契约与磁盘一致，不在此重复写死任何项目名；
# 旧项目名 / 旧前缀一律从契约读，因此本文件自身不含旧名（否则会被自己扫出来）。
#
# 判据：① skills: 的 key 集合 == naming.role_prefix + naming.roles；且每个角色目录存在、
#       SKILL.md frontmatter 的 name 与目录同名；② version_sources 里的文件都存在；
#       ③ 全仓不得残留旧名前缀 / 旧项目名（契约自身与 legacy_allowlist 列出的历史载体除外）。
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"

echo "== NAME) 项目命名与磁盘一致（契约 naming:）=="
NAME_OUT="$(python3 - "$CONTRACT_YAML" "$REPO" <<'PYNAME'
import os, sys, yaml

contract_path, repo = sys.argv[1], sys.argv[2]
try:
    contract = yaml.safe_load(open(contract_path, encoding='utf-8')) or {}
except Exception as exc:  # 解析失败必须当场变红，不能静默当通过
    print(f'FAIL\t契约不可解析：{exc}')
    raise SystemExit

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

# ② 角色目录 + frontmatter name 同名
bad_dirs = 0
for role in roles:
    directory = prefix + role
    skill_md = os.path.join(repo, directory, 'SKILL.md')
    if not os.path.isdir(os.path.join(repo, directory)):
        print(f'FAIL\t角色目录不存在：{directory}')
        bad_dirs += 1
        continue
    if not os.path.isfile(skill_md):
        print(f'FAIL\t角色缺 SKILL.md：{directory}')
        bad_dirs += 1
        continue
    declared = ''
    with open(skill_md, encoding='utf-8', errors='replace') as fh:
        for line in fh:
            if line.startswith('name:'):
                declared = line.split(':', 1)[1].strip()
                break
    if declared != directory:
        print(f'FAIL\t{directory}/SKILL.md frontmatter name={declared!r} ≠ 目录名')
        bad_dirs += 1
if bad_dirs == 0:
    print(f'OK\t{len(roles)} 个角色目录与 SKILL.md frontmatter name 一致')

# ③ version_sources 齐备
missing = [str(s) for s in (contract.get('version_sources') or []) if not os.path.exists(os.path.join(repo, str(s)))]
for src in missing:
    print(f'FAIL\tversion_sources 文件缺失：{src}')
if not missing:
    print('OK\tversion_sources 文件齐备')

# ④ 旧名残留扫描（文件名与内容；契约自身是旧名的定义处，故跳过）
needles = [x for x in (old_prefix, old_project) if x]
if not needles:
    print('OK\t契约未声明旧项目名 / 旧前缀，无需残留扫描')
else:
    skip_dirs = {'.git', '.worktrees', '__pycache__', 'node_modules'}
    contract_rel = os.path.relpath(contract_path, repo)
    hits = []
    for root, dirs, files in os.walk(repo):
        dirs[:] = [d for d in dirs if d not in skip_dirs]
        for filename in files:
            if filename == '.git':   # worktree 的 .git 是指向主仓的指针文件，其中的路径不属于本项目内容
                continue
            full = os.path.join(root, filename)
            rel = os.path.relpath(full, repo)
            if rel == contract_rel:
                continue
            if any(rel == a or rel.startswith(a.rstrip('/') + '/') for a in allow):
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
        print(f'OK\t全仓无旧名残留（旧前缀 {old_prefix or "-"} / 旧项目名 {old_project or "-"}；白名单 {len(allow)} 条）')
PYNAME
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
