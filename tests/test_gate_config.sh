#!/usr/bin/env bash
# test_gate_config.sh —— 项目级门配置 `.apdt/gate.yml` 的自证（含防作弊负控）。
#
# 判据：
#   P1 allow_skip: [typecheck, lint] ⇒ 这两段 SKIP 不再算证据缺口，门可 PASS
#   P2 strict: false（文件里）      ⇒ 等同 --no-strict
#   N1 **allow_skip 只放过 SKIP，绝不放过 FAIL**：lint 真失败仍 CRITICAL + GATE FAIL
#   N2 未知键（大小写/拼错）        ⇒ rc=2 报错，不许静默把门关掉
#   N3 allow_skip 含未知段名        ⇒ rc=2
#   N4 命令行 --strict 覆盖文件 strict:false ⇒ 仍按 strict 判
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
G="$HERE/../apdt-dir/scripts/review-gate.sh"
[ -f "$G" ] || { echo "缺 $G"; exit 1; }

pass=0; fail=0
ok()  { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }
skip() { printf 'SKIP  %s\n' "$1"; }

# pytest 可用性：P1/P2/N4 依赖 test 段真的跑过；本机一个带 pytest 的解释器都没有时，
# 门按设计判 rc=4 INCONCLUSIVE，这三题无法成立 —— 记 SKIP，不算失败（CI 装了
# apdt-dir/requirements.txt 后自然转为 PASS）。
HAVE_PYTEST=0
for c in ${APDT_PYTHON:-} python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
  [ -n "$c" ] || continue
  if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import pytest' >/dev/null 2>&1; then HAVE_PYTEST=1; break; fi
done
[ "$HAVE_PYTEST" = 1 ] || echo "提示：本机没有带 pytest 的解释器，依赖 test 段的 P1/P2/N4 将 SKIP"

mkpy() { # 造 python 项目（有真测试，保证 test 段能跑绿）
  local r; r="$(mktemp -d)"
  ( cd "$r" && git init -q . )
  echo 'x=1' > "$r/a.py"
  printf 'def test_ok():\n    assert True\n' > "$r/test_ok.py"
  mkdir -p "$r/.apdt"
  printf '%s' "$r"
}

# ---------- P1：allow_skip 放行缺失工具的 SKIP ----------
R="$(mkpy)"
printf 'allow_skip: [typecheck, lint]\n' > "$R/.apdt/gate.yml"
out="$(bash "$G" --root "$R" 2>&1)"; rc=$?
if [ "$HAVE_PYTEST" = 1 ]; then
{ [ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'GATE PASS'; } \
  && ok "P1 allow_skip 两段 ⇒ SKIP 不再阻断，GATE PASS（rc=0）" || bad "P1 rc=$rc $(printf '%s' "$out" | tail -2 | tr '\n' ' ')"
printf '%s' "$out" | grep -q 'allow_skip 已声明' && ok "P1b 豁免在输出里留痕（可审计）" || bad "P1b 未留痕"
else
skip "P1/P1b（本机无 pytest ⇒ test 段必 SKIP，门判 INCONCLUSIVE）"
fi
rm -rf "$R"

# ---------- P2：strict: false ----------
R="$(mkpy)"
printf 'strict: false\n' > "$R/.apdt/gate.yml"
out="$(bash "$G" --root "$R" 2>&1)"; rc=$?
if [ "$HAVE_PYTEST" = 1 ]; then
{ [ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'CONFIG '; } \
  && ok "P2 strict: false ⇒ 门 PASS 且打印 CONFIG 行" || bad "P2 rc=$rc"
else
skip "P2（本机无 pytest）"
fi

# ---------- N1：allow_skip 不许放过真实失败 ----------
cat > "$R/.apdt/gate.yml" <<'EOF'
allow_skip: [typecheck, lint]
EOF
out="$(bash "$G" --root "$R" --cmd lint=false --cmd typecheck=true 2>&1)"; rc=$?
case "$out" in
  *"FAIL lint"*"[CRITICAL]"*) tag=1 ;;
  *) tag=0 ;;
esac
{ [ "$rc" = 1 ] && [ "$tag" = 1 ] && printf '%s' "$out" | grep -q 'GATE FAIL'; } \
  && ok "N1 allow_skip 只放过 SKIP：lint 真失败仍 CRITICAL + GATE FAIL" || bad "N1 rc=$rc tag=$tag"
rm -rf "$R"

# ---------- N2：未知键必须报错 ----------
R="$(mkpy)"
printf 'strcit: false\n' > "$R/.apdt/gate.yml"
bash "$G" --root "$R" >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && ok "N2 拼错键名（strcit）⇒ rc=2，不许静默关掉门" || bad "N2 rc=$rc"
rm -rf "$R"

# ---------- N3：allow_skip 含未知段 ----------
R="$(mkpy)"
printf 'allow_skip: [typecheck, lnt]\n' > "$R/.apdt/gate.yml"
bash "$G" --root "$R" >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && ok "N3 allow_skip 段名拼错（lnt）⇒ rc=2" || bad "N3 rc=$rc"

# ---------- N4：命令行 --strict 覆盖文件 ----------
printf 'strict: false\n' > "$R/.apdt/gate.yml"
bash "$G" --root "$R" --strict >/dev/null 2>&1; rc=$?
if [ "$HAVE_PYTEST" = 1 ]; then
[ "$rc" = 1 ] && ok "N4 命令行 --strict 覆盖文件 strict:false ⇒ 仍按 strict 判（rc=1）" || bad "N4 rc=$rc"
else
skip "N4（本机无 pytest）"
fi
rm -rf "$R"

echo "---"
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
