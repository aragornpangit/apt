#!/usr/bin/env bash
# rename-project.sh —— 项目改名 / 换品牌执行器（2026-11-22 首次用于项目改名）
#
# 为什么需要：改名此前是「grep 全仓 + 手改 100 多个文件」，漏一处就留下旧前缀；
# 而「新名字是什么」也不在任何机器可读处。现在命名事实在契约 `naming:` 段，
# 本脚本只按数据执行改名（路径改名 + 内容替换），断言由门 NAME（checks/23-naming.sh）承担。
#
# 用法：
#   bash apt-dir/scripts/rename-project.sh --check                 # 跑门 NAME（默认）
#   bash apt-dir/scripts/rename-project.sh --apply --dry-run       # 只列将要改的路径/文件
#   bash apt-dir/scripts/rename-project.sh --apply                 # 真改（git 仓库内用 git mv 记录改名）
#   # 契约里还没写 naming 段时（例如从旧版本升上来）显式给两边名字：
#   bash apt-dir/scripts/rename-project.sh --apply --from <旧前缀> --to <新前缀> --project-from <旧项目名> --project-to <新项目名>
#
# 退出码：0 成功（含 dry-run）；2 用法错；3 依赖缺失。
#   改名后不自动跑门 NAME：本脚本只改路径/标识符，收尾打印复核命令由调用方执行。
set -eu

DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
REPO="$(cd -P "$DIR/../.." && pwd -P)"
CONTRACT_YAML="${APT_CONTRACT_YAML:-$REPO/apt-dir/apt_contract.yaml}"

MODE="check"; DRY=0; ROOT_ARG=""
FROM_PREFIX=""; TO_PREFIX=""; FROM_PROJECT=""; TO_PROJECT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --check) MODE="check" ;;
    --apply) MODE="apply" ;;
    --dry-run) DRY=1 ;;
    --root) ROOT_ARG="${2:?missing dir}"; shift ;;
    --from) FROM_PREFIX="${2:?missing prefix}"; shift ;;
    --to) TO_PREFIX="${2:?missing prefix}"; shift ;;
    --project-from) FROM_PROJECT="${2:?missing name}"; shift ;;
    --project-to) TO_PROJECT="${2:?missing name}"; shift ;;
    -*) echo "rename-project: 未知参数 $1（只认 --check/--apply/--dry-run/--root/--from/--to/--project-from/--project-to）" >&2; exit 2 ;;
    *) echo "rename-project: 多余的参数 $1" >&2; exit 2 ;;
  esac
  shift
done

[ -f "$CONTRACT_YAML" ] || { echo "rename-project: 缺契约 $CONTRACT_YAML" >&2; exit 3; }
ROOT="${ROOT_ARG:-$REPO}"
ROOT="$(cd -P "$ROOT" && pwd -P)"

if [ "$MODE" = check ]; then
  [ -x "$REPO/apt-dir/checks/23-naming.sh" ] || { echo "rename-project: 缺门脚本 23-naming.sh" >&2; exit 3; }
  exec bash "$REPO/apt-dir/checks/23-naming.sh"
fi

# 解释器解析（同 checks/_lib.sh）：PATH 上第一个 python3 未必带 PyYAML。
PY="${APT_PYTHON:-}"
if [ -z "$PY" ] || ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
  for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY="$c"; break; fi
  done
fi
[ -n "${APT_PYTHON:-}" ] && PY="$APT_PYTHON"
command -v "${PY:-python3}" >/dev/null 2>&1 && "${PY:-python3}" -c 'import yaml' >/dev/null 2>&1 \
  || { echo "rename-project: 需要 python3 + PyYAML（apt-dir/requirements.txt，或设 APT_PYTHON）" >&2; exit 3; }

"$PY" - "$CONTRACT_YAML" "$ROOT" "$FROM_PREFIX" "$TO_PREFIX" "$FROM_PROJECT" "$TO_PROJECT" "$DRY" <<'PY'
import os, subprocess, sys, yaml

contract_path, root, from_prefix, to_prefix, from_project, to_project, dry = sys.argv[1:8]
dry = dry == '1'
contract = yaml.safe_load(open(contract_path, encoding='utf-8')) or {}
naming = contract.get('naming') or {}

def pick(explicit, key, fallback=''):
    return explicit or str(naming.get(key) or '').strip() or fallback

to_prefix = pick(to_prefix, 'role_prefix')
to_project = pick(to_project, 'project')
from_prefix = pick(from_prefix, 'role_prefix_previous')
from_project = pick(from_project, 'project_previous')
if not to_prefix or not to_project:
    sys.exit('rename-project: 目标名缺失（契约 naming.role_prefix / naming.project，或用 --to / --project-to 指定）')
if not from_prefix and not from_project:
    sys.exit('rename-project: 旧名缺失（契约 naming.role_prefix_previous / naming.project_previous，或用 --from / --project-from 指定）')
if from_prefix and to_prefix == from_prefix and from_project in ('', to_project):
    print(f'rename-project: 旧名与目标名相同（{to_prefix}），无需改名')
    sys.exit(0)

def variants(token):
    """同一个词的大小写变体（项目名在正文里有全大写与首字母大写两种写法）。"""
    out = {token}
    out.add(token.upper())
    out.add(token.lower())
    out.add(token.capitalize())
    return sorted(out, key=len, reverse=True)

pairs = []
if from_prefix and to_prefix:
    pairs.append((from_prefix, to_prefix))
if from_project and to_project:
    for a, b in zip(variants(from_project), variants(to_project)):
        pairs.append((a, b))

def rewrite(text):
    for a, b in pairs:
        text = text.replace(a, b)
    return text

def newname(name):
    return rewrite(name)

git = ['git', '-C', root]
is_git = subprocess.run([*git, 'rev-parse', '--git-dir'], capture_output=True).returncode == 0

# 1) 路径改名：先深后浅，免父目录改名后子路径失效
paths = []
for dirpath, dirnames, filenames in os.walk(root):
    if '.git' in dirnames:
        dirnames.remove('.git')
    for name in list(dirnames) + filenames:
        if any(a in name for a, _ in pairs):
            paths.append(os.path.join(dirpath, name))
paths.sort(key=lambda p: p.count(os.sep), reverse=True)

renamed = []
for old in paths:
    if not os.path.exists(old):
        continue
    new = os.path.join(os.path.dirname(old), newname(os.path.basename(old)))
    if old == new:
        continue
    renamed.append((os.path.relpath(old, root), os.path.relpath(new, root)))
    if not dry:
        if is_git:
            subprocess.run([*git, 'mv', os.path.relpath(old, root), os.path.relpath(new, root)], check=True)
        else:
            os.rename(old, new)

# 2) 内容替换（跳过 .git、二进制、契约自身与 legacy_allowlist 历史载体）
#    这三类必须保留旧名：契约是旧名的定义处，白名单文件是「原名 X」这类历史说明，
#    负控样本还要靠旧名注入违规 —— 改写它们会让门 NAME 自己变红。
allow = [str(a) for a in (naming.get('legacy_allowlist') or [])]
contract_rel = os.path.relpath(contract_path, root)
changed = []
for dirpath, dirnames, filenames in os.walk(root):
    if '.git' in dirnames:
        dirnames.remove('.git')
    for name in filenames:
        if name == '.git':
            continue
        full = os.path.join(dirpath, name)
        rel = os.path.relpath(full, root)
        if rel == contract_rel or any(rel == a or rel.startswith(a.rstrip('/') + '/') for a in allow):
            continue
        try:
            with open(full, encoding='utf-8') as fh:
                text = fh.read()
        except (UnicodeDecodeError, OSError):
            continue
        new_text = rewrite(text)
        if new_text != text:
            changed.append(os.path.relpath(full, root))
            if not dry:
                with open(full, 'w', encoding='utf-8') as fh:
                    fh.write(new_text)

print(f'{"[dry-run] " if dry else ""}路径改名 {len(renamed)} 处，内容替换 {len(changed)} 个文件（根：{root}）')
for old, new in renamed[:40]:
    print(f'  mv  {old}  ->  {new}')
if len(renamed) > 40:
    print(f'  ...（另 {len(renamed) - 40} 处）')
print('  改名的文件：' + (', '.join(changed[:8]) + (f' ...（另 {len(changed) - 8} 个）' if len(changed) > 8 else '') if changed else '（无）'))
PY

if [ "$DRY" = 1 ]; then
  echo "rename-project: dry-run 结束，未改动任何文件"
  exit 0
fi
echo "rename-project: 改名完成；用门 NAME 复核：bash apt-dir/checks/23-naming.sh"
