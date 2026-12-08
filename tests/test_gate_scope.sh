#!/usr/bin/env bash
# test_gate_scope.sh —— review-gate 的「收集范围」自证（2026-12-07 效率审计 P0-1 / P0-3）。
#
# 背景：`--paths apt-dir/checks` 这种「改动范围里没有 Python」的评审会得到
#   `FAIL typecheck mypy apt-dir/checks rc=2`（mypy: There are no .py[i] files）
#   `SKIP test … rc=5`（strict 记证据缺口 ⇒ GATE FAIL）
# 而这两条与本次改动毫无关系。评审因此拿到「红得没有信息量」的结论。
#
# 判据：
#   P1 范围里没有 .py ⇒ typecheck/lint/test 三段都记 N/A，[INFO]，CRITICAL=0，HIGH=0
#   P2 但整体仍是 INCONCLUSIVE(4) —— 「没有可检查对象」不等于「检查通过」
#   P3 范围里有 .py ⇒ 照常跑，不会因为新增的 N/A 分支被吞掉（用 --cmd 覆盖验判定路径）
#   N1 --paths 指向不存在的路径 ⇒ rc=2（既有行为不变）
#   P4 --diff-base <ref> 自动收集改动文件（含工作树未提交改动）
#   P5 --diff-base 空改动 ⇒ rc=4，不假装跑过
#   N2 显式 --paths 优先于 --diff-base（不会被自动推导覆盖）
#   N3 --diff-base 指向不存在的 ref ⇒ rc=2
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
G="$HERE/../apt-dir/scripts/review-gate.sh"
[ -f "$G" ] || { echo "缺 $G"; exit 1; }

pass=0; fail=0
ok()  { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }

# 固定 git 身份与默认分支，避免依赖本机 git 配置（CI 上 user.email 常常未设）。
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

# ---------- P1 / P2：范围里没有 .py ----------
# 根上要有一个 .py，否则整个仓被判「语言未识别」，走的不是 python 分支（那是另一条既有路径）。
T="$(mktemp -d)"
mkdir -p "$T/scripts" "$T/docs"
echo 'x=1' > "$T/root.py"
echo 'echo hi' > "$T/scripts/run.sh"
echo '# doc'   > "$T/docs/readme.md"
( cd "$T" && git init -q -b master . && git add -A && git commit -qm base )
out="$(bash "$G" --root "$T" --paths scripts,docs 2>&1)"; rc=$?
p1=1
printf '%s' "$out" | grep -q '^N/A typecheck' || p1=0
printf '%s' "$out" | grep -q '^N/A lint'      || p1=0
printf '%s' "$out" | grep -q '^N/A test'      || p1=0
printf '%s' "$out" | grep -q 'SEVERITY CRITICAL=0 HIGH=0' || p1=0
printf '%s' "$out" | grep -q 'FAIL' && p1=0
[ "$p1" = 1 ] \
  && ok "P1 范围里没有 .py ⇒ 三段 N/A，判红消失（CRITICAL=0 HIGH=0）" \
  || bad "P1 rc=$rc 输出与预期不符：$(printf '%s' "$out" | tr '\n' '|')"
{ [ "$rc" = 4 ] && printf '%s' "$out" | grep -q 'GATE INCONCLUSIVE'; } \
  && ok "P2 没有可检查对象 ⇒ 仍是 INCONCLUSIVE(4)，不假装通过" \
  || bad "P2 rc=$rc（期望 4 INCONCLUSIVE）"
rm -rf "$T"

# ---------- P3：范围里有 .py ⇒ 判定路径不变 ----------
T="$(mktemp -d)"
mkdir -p "$T/src"
echo 'x=1' > "$T/src/a.py"
( cd "$T" && git init -q -b master . && git add -A && git commit -qm base )
out="$(bash "$G" --root "$T" --paths src --cmd typecheck=true --cmd lint=true --cmd test=true 2>&1)"; rc=$?
{ [ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'GATE PASS' && ! printf '%s' "$out" | grep -q '^N/A'; } \
  && ok "P3 范围里有 .py ⇒ 照常跑三段（N/A 分支不吞真检查）" \
  || bad "P3 rc=$rc：$(printf '%s' "$out" | tr '\n' '|')"
rm -rf "$T"

# ---------- N1：--paths 不存在 ⇒ 用法错 ----------
T="$(mktemp -d)"; ( cd "$T" && git init -q -b master . )
bash "$G" --root "$T" --paths nope >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && ok "N1 --paths 指向不存在的路径 ⇒ rc=2（既有行为不变）" \
             || bad "N1 rc=$rc（期望 2）"
rm -rf "$T"

# ---------- P4：--diff-base 自动收集（含工作树未提交改动） ----------
T="$(mktemp -d)"
mkdir -p "$T/src" "$T/docs"
echo 'x=1' > "$T/src/a.py"
echo '# d' > "$T/docs/readme.md"
( cd "$T" && git init -q -b master . && git add -A && git commit -qm base )
# 只在工作树改 docs/（不 commit）：改动面里没有 .py，typecheck/lint 应记 N/A
echo '# d2' >> "$T/docs/readme.md"
out="$(bash "$G" --root "$T" --diff-base master 2>&1)"; rc=$?
p4=0
printf '%s' "$out" | grep -q '^DIFF_BASE master' || p4=0
if printf '%s' "$out" | grep -q '^DIFF_BASE master'; then p4=1; fi
printf '%s' "$out" | grep -q '^N/A typecheck' || p4=0
printf '%s' "$out" | grep -q 'docs/readme.md'  || p4=0
[ "$p4" = 1 ] && ok "P4 --diff-base 收集工作树未提交的改动（docs/readme.md ⇒ 无 .py 记 N/A）" \
             || bad "P4 rc=$rc：$(printf '%s' "$out" | tr '\n' '|')"
rm -rf "$T"

# ---------- P5：无改动 ⇒ INCONCLUSIVE，不假装跑过 ----------
T="$(mktemp -d)"
echo 'x=1' > "$T/a.py"
( cd "$T" && git init -q -b master . && git add -A && git commit -qm base )
bash "$G" --root "$T" --diff-base master >/dev/null 2>&1; rc=$?
[ "$rc" = 4 ] && ok "P5 --diff-base 无改动文件 ⇒ rc=4（不给空绿）" \
             || bad "P5 rc=$rc（期望 4）"
rm -rf "$T"

# ---------- N2：显式 --paths 优先于 --diff-base ----------
T="$(mktemp -d)"
mkdir -p "$T/src" "$T/other"
echo 'x=1' > "$T/src/a.py"
echo 'y=1' > "$T/other/b.py"
( cd "$T" && git init -q -b master . && git add -A && git commit -qm base )
echo '# z' >> "$T/src/a.py"
out="$(bash "$G" --root "$T" --diff-base master --paths other --cmd typecheck=true --cmd lint=true --cmd test=true 2>&1)"
{ printf '%s' "$out" | grep -q '^N/A typecheck'; } \
  && bad "N2 --diff-base 覆盖了显式 --paths（应保留 other，不该收 src/a.py）" \
  || ok "N2 显式 --paths 优先于 --diff-base"
rm -rf "$T"

# ---------- N3：--diff-base 指向不存在的 ref ----------
T="$(mktemp -d)"
echo 'x=1' > "$T/a.py"
( cd "$T" && git init -q -b master . && git add -A && git commit -qm base )
bash "$G" --root "$T" --diff-base no-such-ref >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && ok "N3 --diff-base 无法解析基准 ⇒ rc=2（不静默退化成全仓）" \
             || bad "N3 rc=$rc（期望 2）"
rm -rf "$T"

echo "---- ${pass} passed, ${fail} failed ----"
[ "$fail" = 0 ]
