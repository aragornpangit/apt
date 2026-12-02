#!/usr/bin/env bash
# tests/test_negative_expect_token.sh —— run-negative.sh 的「失败标识」自证（P0-1，2026-11-28）
#
# 为什么需要：负控只判「门变红了吗」时，**删掉断言 A 后由断言 B 顺带变红**照样算通过——
# 退出码是 1，负控打 OK，而 A 那条规则已经没人守了。这个测试造一个假门（两条断言 A/B）+
# 一份假 registry，用**真的** run-negative.sh 跑三种情形：
#   ① 盲红：删掉 A 的守卫 + 同时破坏 A 与 B ⇒ 门红了但不是因为 A ⇒ 必须 FAIL 并计入 blind
#   ② 空转：注入不改任何文件 ⇒ 必须 FAIL「注入未生效」（防样本悄悄失效）
#   ③ 正常：只破坏 A、守卫还在 ⇒ OK、rc=0
set -u
REPO="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
RUNNER="$REPO/apt-dir/checks/run-negative.sh"
[ -f "$RUNNER" ] || { echo "缺 apt-dir/checks/run-negative.sh"; exit 2; }
T="$(mktemp -d "${TMPDIR:-/tmp}/apt-negtok.XXXXXX")"
trap 'rm -rf "$T"' EXIT
fail=0
say() { printf '%s\n' "$*"; }
chk() { if [ "$1" = "$3" ]; then say "  ok   $2 (rc=$3)"; else say "  FAIL $2: 期望 rc=$1 实得 rc=$3"; fail=1; fi; }
chkg() { if grep -qF -- "$2" "$3"; then say "  ok   $1（输出含：$2）"; else say "  FAIL $1: 输出里没有「$2」"; fail=1; fi; }

# 造一个独立假仓：把真 run-negative.sh 放进副本 —— REPO 由脚本自身位置推出，于是指向假仓。
mkfix() { # mkfix <dir> <quoted-negative> <quoted-token> [inject_must_change]
  local d="$1" neg="$2" tok="$3" mc="${4:-}"
  rm -rf "$d"; mkdir -p "$d/apt-dir/checks"
  cp "$RUNNER" "$d/apt-dir/checks/run-negative.sh"
  printf 'A-OK\n' > "$d/a.txt"; printf 'B-OK\n' > "$d/b.txt"
  cat > "$d/apt-dir/checks/99-fake.sh" <<'GATE'
#!/usr/bin/env bash
# 与真门同约定：非 verbose 时丢掉 stdout —— 这正是「带 token 必须强制 verbose」要验的那条。
[ "${APT_CHECK_VERBOSE:-0}" = 1 ] || exec >/dev/null
fail=0
grep -q 'A-OK' a.txt || { printf 'FAIL\tA9\tA 规则：a.txt 缺 A-OK\n'; fail=1; }
grep -q 'B-OK' b.txt || { printf 'FAIL\tA8\tB 规则：b.txt 缺 B-OK\n'; fail=1; }
[ "$fail" = 0 ] && printf '== 99-fake) 全部通过 ==\n'
exit "$fail"
GATE
  { echo "checks:"
    echo "- file: 99-fake.sh"
    echo "  ids: [A9]"
    echo "  level: block"
    echo "  desc: 假门（两条断言 A/B）"
    printf '  negative: %s\n' "$neg"
    printf '  expect_token: %s\n' "$tok"
    [ -n "$mc" ] && printf '  inject_must_change: %s\n' "$mc"
  } > "$d/apt-dir/checks/registry.yaml"
}

say "① 盲红：断言 A 的守卫被删、A 与 B 同时被破坏 ⇒ 必须 FAIL（不是因为 A）"
D="$T/case1"
mkfix "$D" "\"sed -i 's/A-OK/A-BROKEN/' a.txt && sed -i 's/B-OK/B-BROKEN/' b.txt && sed -i '/A 规则/d' apt-dir/checks/99-fake.sh\"" "\"A 规则：a.txt 缺 A-OK\""
bash "$D/apt-dir/checks/run-negative.sh" > "$T/case1.log" 2>&1; chk 1 "盲红被抓住" "$?"
chkg "报出「红了但不是因为」" "门红了，但不是因为" "$T/case1.log"
chkg "计入盲红计数" "blind=1" "$T/case1.log"

say "② 空转：注入不改任何文件 ⇒ 必须 FAIL（注入未生效）"
D="$T/case2"
mkfix "$D" "\"true\"" "\"A 规则：a.txt 缺 A-OK\""
bash "$D/apt-dir/checks/run-negative.sh" > "$T/case2.log" 2>&1; chk 1 "空转被抓住" "$?"
chkg "报出注入未生效" "注入未生效" "$T/case2.log"

say "③ 正常：只破坏 A、守卫还在 ⇒ OK、rc=0"
D="$T/case3"
mkfix "$D" "\"sed -i 's/A-OK/A-BROKEN/' a.txt\"" "\"A 规则：a.txt 缺 A-OK\""
bash "$D/apt-dir/checks/run-negative.sh" > "$T/case3.log" 2>&1; chk 0 "正常样本通过" "$?"
chkg "汇总为 ok=1 fail=0" "ok=1 fail=0" "$T/case3.log"

say "④ 兼容：条目未声明 token 时退回旧判定（只验 rc），并在输出里点名"
D="$T/case4"
mkfix "$D" "\"sed -i 's/A-OK/A-BROKEN/' a.txt\"" "\"\""
bash "$D/apt-dir/checks/run-negative.sh" > "$T/case4.log" 2>&1; chk 0 "无 token 仍按 rc 判" "$?"
chkg "点明未声明 token" "未声明 token" "$T/case4.log"

say "⑤ 继承 APT_SKILLS_DIR（H1 回归）：调用方预置该变量指向诱饵仓，负控仍须对副本生效"
# 假门改为：若 APT_SKILLS_DIR 非空就去校验那个目录的 a.txt；否则校验自身副本的 a.txt。
# 调用方导出 APT_SKILLS_DIR=$T/decoy（decoy 里 a.txt 保持 OK）——
#   修复前：:= 保留继承值，门读 decoy 永远绿 ⇒ 注入被忽略 ⇒ 负控 FAIL（ok=0 fail=1）；
#   修复后：模板强制清空，门读副本、注入生效变红 ⇒ 负控 OK（ok=1 fail=0）。
D="$T/case5"; mkdir -p "$T/decoy"; printf 'A-OK\n' > "$T/decoy/a.txt"
mkfix "$D" "\"sed -i 's/A-OK/A-BROKEN/' a.txt\"" "\"A 规则：a.txt 缺 A-OK\""
cat > "$D/apt-dir/checks/99-fake.sh" <<'GATE'
#!/usr/bin/env bash
[ "${APT_CHECK_VERBOSE:-0}" = 1 ] || exec >/dev/null
fail=0
t=a.txt
[ -n "${APT_SKILLS_DIR:-}" ] && t="$APT_SKILLS_DIR/a.txt"
grep -q 'A-OK' "$t" || { printf 'FAIL\tA9\tA 规则：a.txt 缺 A-OK\n'; fail=1; }
[ "$fail" = 0 ] && printf '== 99-fake) 全部通过 ==\n'
exit "$fail"
GATE
APT_SKILLS_DIR="$T/decoy" bash "$D/apt-dir/checks/run-negative.sh" > "$T/case5.log" 2>&1
chk 0 "继承变量下注入仍生效" "$?"
chkg "汇总为 ok=1 fail=0" "ok=1 fail=0" "$T/case5.log"

[ "$fail" = 0 ] && say "run-negative expect_token 自证：全部通过" || say "run-negative expect_token 自证：有失败"
exit "$fail"
