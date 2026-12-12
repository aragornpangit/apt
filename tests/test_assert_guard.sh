#!/usr/bin/env bash
# tests/test_assert_guard.sh —— assert-guard.sh 的自证（正控 + 负控 + 授权解除）
# 为什么：守卫本身也会骗人（判据写错 ⇒ 永远绿）。这里在临时 git 仓里造四种 diff，验四种结论。
set -u
REPO="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
GUARD="$REPO/apt-dir/scripts/assert-guard.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/apt-assert.XXXXXX")"
trap 'rm -rf "$T"' EXIT
fail=0
say() { printf '%s\n' "$*"; }
chk() { # chk <want_rc> <label> <rc>
  if [ "$1" = "$3" ]; then say "  ok   $2 (rc=$3)"; else say "  FAIL $2: 期望 rc=$1 实得 rc=$3"; fail=1; fi
}
mkdir -p "$T/proj/tests" && cd "$T/proj"
git init -q . && git config user.email t@t && git config user.name t

# 基线：一个带 3 条断言的测试文件
cat > tests/test_x.py <<'EOF'
def test_a():
    assert 1 == 1
    assert 2 == 2
    assert 3 == 3
EOF
cat > app.py <<'EOF'
def f():
    return 1
EOF
git add -A && git commit -qm "base" && BASE="$(git rev-parse HEAD)"

say "① 只改产品代码 —— 应 PASS"
printf 'def f():\n    return 2\n' > app.py
git commit -qam "feat: 改产品代码"
bash "$GUARD" --base "$BASE" --quiet >/dev/null 2>&1; chk 0 "仅产品代码改动" "$?"

say "② 放松断言（3 条 → 1 条）且无授权 —— 应 FAIL"
git checkout -q "$BASE" -- . && git reset -q --hard "$BASE"
cat > tests/test_x.py <<'EOF'
def test_a():
    assert 1 == 1
EOF
git commit -qam "fix: 让测试过"
bash "$GUARD" --base "$BASE" --quiet >/dev/null 2>&1; chk 1 "净放松断言无授权" "$?"

say "③ 同样的放松，但带 AUTHORIZED-BY: apt-devreviewer —— 应 PASS"
git checkout -q "$BASE" -- . && git reset -q --hard "$BASE"
cat > tests/test_x.py <<'EOF'
def test_a():
    assert 1 == 1
EOF
git commit -qam "test: 收敛断言

AUTHORIZED-BY: apt-devreviewer"
bash "$GUARD" --base "$BASE" --quiet >/dev/null 2>&1; chk 0 "净放松但有授权标记" "$?"

say "④ 删除整个断言文件且无授权 —— 应 FAIL"
git checkout -q "$BASE" -- . && git reset -q --hard "$BASE"
git rm -q tests/test_x.py && git commit -qm "chore: 删测试"
bash "$GUARD" --base "$BASE" --quiet >/dev/null 2>&1; chk 1 "整文件删除无授权" "$?"

say "⑤ 加断言（不是放松）—— 应 PASS"
git checkout -q "$BASE" -- . && git reset -q --hard "$BASE"
cat > tests/test_x.py <<'EOF'
def test_a():
    assert 1 == 1
    assert 2 == 2
    assert 3 == 3

def test_b():
    assert 4 == 4
EOF
git commit -qam "test: 加用例"
bash "$GUARD" --base "$BASE" --quiet >/dev/null 2>&1; chk 0 "新增断言" "$?"

say "⑥ 用法错（位置参数）—— 应 rc=2"
bash "$GUARD" extra-arg >/dev/null 2>&1; chk 2 "非法用法" "$?"

[ "$fail" = 0 ] && say "assert-guard 自证：全部通过" || say "assert-guard 自证：有失败"
exit "$fail"
