#!/usr/bin/env bash
# _lib.sh —— checks/ 公共头：路径解析、verbose 闸门、ok/bad、python 依赖检查。
# 切片自 check-apt.sh 的头部；语义保持不变（P1：门拆分，2026-11-21）。
set -u

VERBOSE="${APT_CHECK_VERBOSE:-0}"
ROOT_ARG="${APT_CHECK_ROOT:-$PWD}"
CHECK_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SCRIPT_DIR="$CHECK_DIR/../scripts"
REPO="$(cd -P "$CHECK_DIR/../.." && pwd -P)"
ROOT="$(cd -P "$ROOT_ARG" && pwd -P)" || exit 2
if [ -n "${APT_SKILLS_DIR:-}" ]; then
  SKILLS_DIR="$APT_SKILLS_DIR"
elif [ "$ROOT" = "$REPO" ]; then
  SKILLS_DIR="$REPO"
else
  SKILLS_DIR="$ROOT/.agents/skills"
fi
CONTRACT_YAML="${APT_CONTRACT_YAML:-$REPO/apt-dir/apt_contract.yaml}"
export APT_CONTRACT_YAML="$CONTRACT_YAML"
MATRIX_YAML="$REPO/apt-dir/harness_matrix.yaml"
MATRIX="$SCRIPT_DIR/harness-matrix.sh"   # A5/A5b 共用（原脚本 220 行定义，拆门后上提到公共头）

# 「维护仓自身」判据（2026-11-25 修）：**ROOT 里**存在契约 repo_scripts 列出的仓级脚本。
# 为什么换成这个：此前用「ROOT == 本 check 文件所在仓（$REPO）」。副本布局（copy 安装 /
# 负控副本）里 $REPO 就是副本根，条件恒真 ⇒ A3 对整个副本 SKIP，负控注入后照样绿；
# 反过来项目以 link 安装时，check-all 经软链跑，BASE_SOURCE 解析到技能仓，$REPO 又成了
# 维护仓 ⇒ 真项目也被 SKIP。两种错都是拿「门文件落在哪」冒充「被检目录是不是维护仓」。
# 维护仓的实质特征是它带 repo_scripts（契约明说「不随安装分发」，副本绝不会有），
# 且 ROOT 就是这些脚本所在的仓根。
# 注意：扫描脚本用 $REPO 下的契约（不是可能被 APT_CONTRACT_YAML 指到别处的 $CONTRACT_YAML），
# 且要在 _lib.sh 自己的 PATH shim 之后跑 —— 副本里的 bare `python3` 未必带 PyYAML。
# 解释器解析：APT_PYTHON 优先；否则挑一个真能 import yaml 的 python3，并用 PATH shim 钉住，
# 让本目录下所有 `python3` 调用（全部 check 文件、被调脚本）都落到同一个解释器。
# 2026-12-16 再瘦身：只做一次 `python3 -c 'import yaml'` 探测（原先探 4 次）；
# 上层 bin/apt 已导出 APT_PYTHON 时直接沿用，不再重复搜索。
_have_py3=0
command -v python3 >/dev/null 2>&1 && python3 -c 'import yaml' >/dev/null 2>&1 && _have_py3=1
if [ -n "${APT_PYTHON:-}" ]; then
  PY="$APT_PYTHON"
  if [ "$_have_py3" = 0 ] && command -v "$PY" >/dev/null 2>&1; then
    _shim="$(mktemp -d "${TMPDIR:-/tmp}/apt-py.XXXXXX")"
    ln -sf "$(command -v "$PY")" "$_shim/python3" 2>/dev/null && { PATH="$_shim:$PATH"; export PATH; }
  fi
  if ! command -v "$PY" >/dev/null 2>&1 || ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
    echo "FAIL 需要 python3 + PyYAML（python3 -m pip install -r apt-dir/requirements.txt，或设 APT_PYTHON 指向带 PyYAML 的解释器）"; exit 3
  fi
elif [ "$_have_py3" = 1 ]; then
  PY=python3
else
  PY=""
  for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY="$c"; break; fi
  done
  if [ -z "$PY" ]; then
    echo "FAIL 需要 python3 + PyYAML（python3 -m pip install -r apt-dir/requirements.txt，或设 APT_PYTHON 指向带 PyYAML 的解释器）"; exit 3
  fi
  _shim="$(mktemp -d "${TMPDIR:-/tmp}/apt-py.XXXXXX")"
  ln -sf "$(command -v "$PY")" "$_shim/python3" 2>/dev/null && { PATH="$_shim:$PATH"; export PATH; }
fi
unset _have_py3
[ -f "$CONTRACT_YAML" ] || { echo "FAIL 结构契约不存在：$CONTRACT_YAML" >&2; exit 2; }

# 维护仓判定（见上方注释）：ROOT 里有契约 repo_scripts 里**每一个**仓级脚本才叫维护仓
# （契约原文是「维护仓才有、安装后一律没有」，缺一个就说明这不是完整维护仓）。
# 直接按契约路径 `$ROOT/$p` 逐个查文件：copy 安装/副本里的 apt-dir/ 与 scripts/ 可能同在一处，
# 前面那条「同名字符串拼接」的判据在副本上恒真（实测：负控注入后仍 SKIP、假绿）。
# 用 `-f` 而非「全树 find 同名文件」：早先按 basename 在整树找，`.git` 里撞上同名对象就被当命中；
# 也不能改成 `find "$ROOT" -path ./.git -prune`：-path 比的是 find 打印的路径，ROOT 为绝对路径时
# 相对模式永不命中、.git 剪不掉（2026-11-25 实测把维护仓自己判成副本，A3 整门 SKIP）。
# 契约优先取 ROOT 下的（安装后它随技能走），没有才退回 $REPO。
REPO_MODE=0
if [ -n "${APT_REPO_MODE:-}" ]; then
  REPO_MODE="$APT_REPO_MODE"
else
_rc="$ROOT/apt-dir/apt_contract.yaml"
[ -f "$_rc" ] || _rc="$REPO/apt-dir/apt_contract.yaml"
_rp=0 _list=0
while IFS= read -r _p; do
  [ -n "$_p" ] || continue
  _list=1
  _f="$ROOT/$_p"
  [ -f "$_f" ] || { _rp=1; break; }
done < <(cd "$(dirname "$_rc")" && "$PY" -c 'import sys,yaml
c = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
print("\n".join(c.get("repo_scripts") or []))' "$_rc" 2>/dev/null)
# 清单读空（契约缺键/依赖坏）不能当成「全满足」——否则一坏就变维护仓，A3 又静默 SKIP。
if [ "$_rp" = 0 ] && [ "$_list" = 1 ]; then REPO_MODE=1; fi
fi
unset _rc _p _f _rp _list
if [ "$REPO_MODE" = 1 ]; then DOCS_DIR="$ROOT/apt-dir"; else DOCS_DIR="$ROOT/docs"; fi

# 安装档位（2026-12-02）：install-skills.sh 写 <target>/apt-dir/.apt-profile；
# 维护仓没有该文件 = 全量口径。A2/A6f/A6i/A6m 据此只校验本档实际安装的角色。
APT_PROFILE="${APT_PROFILE:-}"
if [ -z "$APT_PROFILE" ] && [ -f "$ROOT/apt-dir/.apt-profile" ]; then
  APT_PROFILE="$(head -n1 "$ROOT/apt-dir/.apt-profile" 2>/dev/null | tr -d '[:space:]')"
fi
export APT_PROFILE

# 本档实际安装的角色（2026-12-06）：组合安装不能只靠 profile 推导，优先用
# 安装器写下的显式清单；维护仓没有清单时仍回退到 profile/全量。
APT_ROLES="${APT_ROLES:-}"
if [ -z "$APT_ROLES" ] && [ -f "$ROOT/apt-dir/.apt-roles" ]; then
  APT_ROLES="$(tr ',' ' ' < "$ROOT/apt-dir/.apt-roles" | tr '\n' ' ' | tr -s '[:space:]' ' ' | sed 's/^ *//;s/ *$//')"
fi
export APT_ROLES

# 本档实际安装的角色清单；显式清单 > 档位 > 契约 skills 全量。结果缓存：同一门内多处调用只起一次 python。
_APT_ROLES_CACHED=""
_APT_ROLES_READY=0
apt_installed_roles() {
  if [ "$_APT_ROLES_READY" = 1 ]; then printf '%s' "$_APT_ROLES_CACHED"; return 0; fi
  _APT_ROLES_CACHED="$(python3 - "$CONTRACT_YAML" "$APT_PROFILE" "$APT_ROLES" <<'PYROLE'
import sys, yaml
c = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
p = (sys.argv[2] or "").strip()
explicit = (sys.argv[3] or "").replace(",", " ").split()
if explicit:
    for r in dict.fromkeys(explicit):
        print(r)
elif not p:
    print("\n".join((c.get("skills") or {}).keys()))
else:
    for r in ((c.get("profiles") or {}).get(p) or {}).get("roles") or []:
        print(r)
PYROLE
)"
  _APT_ROLES_READY=1
  printf '%s' "$_APT_ROLES_CACHED"
}

exec 3>&1
if [ "$VERBOSE" != 1 ]; then exec 1>/dev/null; fi
fail=0
ok()  { echo "OK   $*"; }
bad() { echo "FAIL $*" >&2; fail=1; }
