#!/usr/bin/env bash
# write-scope-guard.sh —— 写入范围后置守卫（把「te/planner 只写自己产物目录」从散文变成 diff 级判据）
#
# 为什么需要：路径 deny（`.apt/role-settings/<role>.json` 的 `Edit(...)`）只在以 `--settings`
# 启动的会话里生效，且 bash 重定向（`echo x > docs/pd/y.md`）根本不过 Edit 权限面。
# 这道守卫在收尾时按契约 `role_write_scopes` 复核改动路径，补上那个洞。
#
# 用法：
#   bash write-scope-guard.sh --role <role> [--root DIR] [--base <ref>] [--extra <path>]...
#     --role   角色名（如 apt-te / apt-testplanner），必须已在契约 role_write_scopes 声明
#     --root   判定对象（git 仓），默认当前目录
#     --base   基线 ref：给定时判 `git diff --name-only <base>...HEAD`；
#              缺省时判工作区（已改 + 已暂存 + 未跟踪）
#     --extra  追加允许根（可重复），供 DM 派单时指定证据目录（如 artifacts/test）
# 判据：每个改动路径必须落在 role_write_scopes[role]（或 --extra）某个根之下（前缀语义）。
# 返回码：0 = 全在范围内；1 = 有越界路径（逐条打印）；2 = 用法错 / 角色未声明 / 不在 git 仓；
#         3 = 无法判定（缺 PyYAML、base 不存在、契约不可读）
# 配置来源：契约 `role_write_scopes`；契约按「root 下的 apt-dir/ 优先，其次本脚本所在仓」解析。
set -u
ROLE=""; ROOT=""; BASE=""; EXTRAS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --role) ROLE="${2:?missing value}"; shift ;;
    --root) ROOT="${2:?missing value}"; shift ;;
    --base) BASE="${2:?missing value}"; shift ;;
    --extra) EXTRAS+=("${2:?missing value}"); shift ;;
    -h|--help) sed -n '2,18p' "$0"; exit 0 ;;
    -*) echo "write-scope-guard: unknown option $1" >&2; exit 2 ;;
    *) echo "write-scope-guard: 不接受位置参数（$1）——用 --role/--root/--base/--extra" >&2; exit 2 ;;
  esac
  shift
done
[ -n "$ROLE" ] || { echo "write-scope-guard: 缺 --role" >&2; exit 2; }
[ -n "$ROOT" ] || ROOT="$PWD"
ROOT="$(cd -P "$ROOT" 2>/dev/null && pwd -P)" || { echo "write-scope-guard: --root 不存在：$ROOT" >&2; exit 2; }
git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1 \
  || { echo "write-scope-guard: $ROOT 不在 git 仓内" >&2; exit 2; }

PACK="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
if [ -f "$ROOT/apt-dir/apt_contract.yaml" ]; then
  CONTRACT="${APT_CONTRACT_YAML:-$ROOT/apt-dir/apt_contract.yaml}"
else
  CONTRACT="${APT_CONTRACT_YAML:-$PACK/apt-dir/apt_contract.yaml}"
fi
PY=""
for c in python3 /usr/bin/python3 python3.12 python3.13 python3.11; do
  command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1 && { PY="$c"; break; }
done
[ -n "$PY" ] || { echo "write-scope-guard: 需要 python3 + PyYAML（apt-dir/requirements.txt）" >&2; exit 3; }
[ -f "$CONTRACT" ] || { echo "write-scope-guard: 契约不存在：$CONTRACT" >&2; exit 3; }

"$PY" - "$CONTRACT" "$ROLE" "$ROOT" "$BASE" "${EXTRAS[@]+"${EXTRAS[@]}"}" <<'PYWS'
import os, subprocess, sys, yaml

contract, role, root, base = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
extras = [x for x in sys.argv[5:] if x]
c = yaml.safe_load(open(contract, encoding="utf-8")) or {}
scopes = c.get("role_write_scopes") or {}
if role not in scopes:
    print("write-scope-guard: 角色 %s 未在契约 role_write_scopes 声明（现有：%s）"
          % (role, ", ".join(sorted(scopes)) or "无"), file=sys.stderr)
    sys.exit(2)

def git(*a):
    r = subprocess.run(["git", "-C", root, *a], capture_output=True, text=True)
    if r.returncode != 0:
        print("write-scope-guard: git %s 失败：%s" % (" ".join(a), (r.stderr or "").strip()),
              file=sys.stderr)
        sys.exit(3)
    return r.stdout

if base:
    if subprocess.run(["git", "-C", root, "rev-parse", "--verify", "--quiet", base + "^{commit}"],
                      capture_output=True).returncode != 0:
        print("write-scope-guard: base 不存在：%s" % base, file=sys.stderr)
        sys.exit(3)
    changed = [ln for ln in git("diff", "--name-only", "%s...HEAD" % base).splitlines() if ln]
else:
    # -z 输出：`XY <path>\0`；重命名为 `XY <新路径>\0<旧路径>\0`（旧路径无状态前缀）。
    # 用 python 按 NUL 切分并逐条剥状态前缀，避免中文/空格/重命名在 shell 管道里切错。
    # -uall：默认 status 会把未跟踪目录折叠成 `?? docs/`，折叠后的目录名无法判定落点
    # （`docs/` 同时包含 te 的 evidence 与别人的 pd），必须展开到文件。
    fields = git("status", "--porcelain", "-z", "-uall").split("\0")
    changed = []
    i = 0
    while i < len(fields):
        ent = fields[i]
        if not ent:
            i += 1; continue
        st, path = ent[:2], ent[3:]
        if "R" in st or "C" in st:
            i += 1   # 重命名：下一个字段是旧路径，不参与「写」判定
        changed.append(path)
        i += 1
    # 删除（D）不是写；只保留工作树里仍存在的路径。
    changed = [p for p in changed if os.path.exists(os.path.join(root, p))]

def norm(p):
    return p.strip().strip("/").rstrip("*").rstrip("/") + "/"

allowed = [norm(p) for p in (scopes.get(role) or [])] + [norm(p) for p in extras]
if not allowed:
    print("write-scope-guard: 角色 %s 的允许根为空，无法判定" % role, file=sys.stderr)
    sys.exit(3)

out = [p for p in changed if not any((p.rstrip("/") + "/").startswith(a) for a in allowed)]
if out:
    for p in out:
        print("越界：%s（允许根：%s）" % (p, ", ".join(a.rstrip("/") for a in allowed)))
    print("write-scope-guard: %s 有 %d 个路径越出写作用域" % (role, len(out)), file=sys.stderr)
    sys.exit(1)
print("write-scope-guard: %s 的 %d 个改动路径全部在写作用域内（%s）"
      % (role, len(changed), ", ".join(a.rstrip("/") for a in allowed)))
sys.exit(0)
PYWS
