#!/usr/bin/env bash
# test_install_stamp.sh —— install-stamp.sh 的自证：copy 版本漂移能被查到。
#
# 为什么需要（2026-11-24）：copy 安装把 apt-dir/ 整份复制到项目，之后没人知道它是哪一版。
# 技能仓升级后项目里的旧判据照跑，且全程无声（v7.2.0 收件箱修复就差点漏在存量项目外）。
#
# 判据：
#   P1 copy 安装后自动写戳，版本 == 契约版本，check rc=0
#   P2 戳里的版本与磁盘契约不一致（模拟技能仓已升、项目没重装）⇒ check rc=1 且提示重跑安装
#   P3 无戳的存量安装（v7.2.0 之前）⇒ check rc=0，不把老项目判红
#   P4 link 安装 ⇒ write rc=0，技能仓里不会留下戳（link 的版本恒随技能仓，无漂移可言）
#   N1 戳被改成非法 JSON ⇒ rc=4（INCONCLUSIVE，不是 0 也不是 1）
#   N2 重装（再跑一次 copy）⇒ 戳被重新写入，installed_at 不是旧戳残留
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
REPO="$(cd -P "$HERE/.." && pwd -P)"
BILI_BIN="${BILI_BIN:-$REPO/tests/fixtures/bili}"; export BILI_BIN
S="$REPO/apt-dir/scripts/install-stamp.sh"
[ -f "$S" ] || { echo "缺 $S"; exit 1; }

pass=0; fail=0
ok()  { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }

# 解释器解析（同 checks/_lib.sh 与 run-negative.sh 的思路）：PATH 上第一个 python3 未必带 PyYAML，
# 而本测试要读契约 YAML。少了这一步，在「Hermes 自带 python 排在 PATH 首位」的机器上会假红
# （实测：报 ModuleNotFoundError，看起来像测试挂了，其实是解释器选错）。
PY="$(command -v python3)"
python3 -c 'import yaml' >/dev/null 2>&1 || {
  for c in /usr/bin/python3 python3.12 python3.13 python3.11 python3.10; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY="$c"; break; fi
  done
}

# 契约里的当前版本（判据的基准，不在测试里写死版本号）
CUR_VER="$("$PY" -c "import yaml,sys;print(yaml.safe_load(open(sys.argv[1]))['version'])" "$REPO/apt-dir/apt_contract.yaml")"
[ -n "$CUR_VER" ] || { echo "读不到契约 version"; exit 1; }

R="$(mktemp -d)"; trap 'rm -rf "$R"' EXIT
P="$R/proj"; mkdir -p "$P"

# ---------- P1 / P2 / N2：copy 安装 ----------
bash "$REPO/apt-dir/scripts/install-skills.sh" "$P" --copy --harness codebuddy >"$R/install.log" 2>&1
irc=$?
if [ "$irc" = 0 ] && [ -f "$P/apt-dir/.apt-install.json" ]; then
  v="$(bash "$S" read --root "$P")"
  if [ "$v" = "$CUR_VER" ]; then ok "P1 copy 安装自动写戳，版本 $v"; else bad "P1 戳版本 $v ≠ 契约 $CUR_VER"; fi
else
  bad "P1 copy 安装失败 rc=$irc 或无戳：$(tail -3 "$R/install.log" | tr '\n' ' ')"
fi
bash "$S" check --root "$P" >/dev/null 2>&1 && ok "P1b 刚装完 check rc=0" || bad "P1b 刚装完 check 就报漂移"

at1="$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['installed_at'])" "$P/apt-dir/.apt-install.json" 2>/dev/null)"

# P2：把戳的版本改旧（= 技能仓升了、项目没重装）
python3 - "$P/apt-dir/.apt-install.json" <<'PY'
import json, sys
p = sys.argv[1]
d = json.load(open(p, encoding="utf-8"))
d["version"] = "0.0.1-old"
json.dump(d, open(p, "w", encoding="utf-8"))
PY
out="$(bash "$S" check --root "$P" 2>&1)"; rc=$?
if [ "$rc" = 1 ]; then ok "P2 戳旧于契约 ⇒ rc=1"; else bad "P2 rc=$rc（应 1）: $out"; fi
case "$out" in
  *install-skills.sh*) ok "P2b 漂移提示里给了修复动作（重跑 install-skills.sh）";;
  *) bad "P2b 漂移只报不教：$out";;
esac
bash "$S" read --root "$P" --json 2>/dev/null | grep -q '"drift": true' \
  && ok "P2c read --json 标记漂移" || bad "P2c read --json 未标记漂移"

# N2：重装后戳必须刷新（不能被 rm -rf 丢掉、也不能停在旧版）
bash "$REPO/apt-dir/scripts/install-skills.sh" "$P" --copy --harness codebuddy >"$R/reinstall.log" 2>&1
v="$(bash "$S" read --root "$P")"; rc2=$?
at2="$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['installed_at'])" "$P/apt-dir/.apt-install.json" 2>/dev/null)"
if [ "$rc2" = 0 ] && [ "$v" = "$CUR_VER" ] && [ -n "$at2" ] && [ "$at2" != "$at1" ]; then
  ok "N2 重装后戳刷新（version $v，installed_at 已更新）"
else
  bad "N2 重装后戳未刷新：rc=$rc2 v=$v at1=$at1 at2=$at2"
fi

# ---------- N1：戳损坏 ----------
printf '{not json' > "$P/apt-dir/.apt-install.json"
bash "$S" check --root "$P" >/dev/null 2>&1; rc=$?
[ "$rc" = 4 ] && ok "N1 戳损坏 ⇒ rc=4（INCONCLUSIVE）" || bad "N1 戳损坏 rc=$rc（应 4）"

# ---------- P3：无戳的存量安装 ----------
rm -f "$P/apt-dir/.apt-install.json"
bash "$S" check --root "$P" >/dev/null 2>&1; rc=$?
[ "$rc" = 0 ] && ok "P3 无戳（v7.2.0 之前装的）⇒ rc=0" || bad "P3 无戳 rc=$rc（应 0，不能把存量项目判红）"

# ---------- P4：link 安装拒绝写戳 ----------
L="$R/link"; mkdir -p "$L"
bash "$REPO/apt-dir/scripts/install-skills.sh" "$L" --harness codebuddy >"$R/link.log" 2>&1
# link 布局是「真实目录 + 逐项软链」（不是整目录软链），戳会不会被写出来取决于 apt-dir 本身是否软链
LINKED_DIR=0; [ -L "$L/apt-dir" ] && LINKED_DIR=1
bash "$S" write --root "$L" >/dev/null 2>&1; rc=$?
if [ "$rc" = 0 ] && [ ! -e "$REPO/apt-dir/.apt-install.json" ]; then
  if [ "$LINKED_DIR" = 1 ]; then
    ok "P4 link 安装（apt-dir 软链）write rc=0，拒绝写戳且不污染技能仓"
  else
    ok "P4 link 安装（逐项软链）write rc=0，戳落在项目自身、技能仓未被污染"
  fi
else
  bad "P4 link 安装 rc=$rc 或技能仓里被写了戳"
fi

echo "---"
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
