#!/usr/bin/env bash
# test_board.sh —— 公告板自证：两条负控 + 一条正控 + 补读行为。
#
# 判据（能红才算数）：
#   P1 追加 5 条        ⇒ board-verify OK，seq 连续 1..5
#   N1 删掉第 3 行      ⇒ verify rc=1 且报 SEQ-GAP 含 000003
#   N2 把第 5 行改成 #000004 ⇒ verify rc=1 且报 SEQ-DUP
#   N3 绕过脚本手写 #000009   ⇒ verify rc=1 且报 SEQ-COUNTER-DRIFT
#   P2 board-tail --from 4 ⇒ 只回 #4 #5；--last 2 ⇒ 2 条；--role 过滤生效
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
S="$HERE/../apdt-dir/scripts"
APP="$S/board-append.sh"; VER="$S/board-verify.sh"; TAIL="$S/board-tail.sh"
for f in "$APP" "$VER" "$TAIL"; do [ -f "$f" ] || { echo "缺 $f"; exit 1; }; done

pass=0; fail=0
ok()  { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }

R="$(mktemp -d)"

# ---------- P1：追加 5 条 ----------
for i in 1 2 3 4 5; do
  bash "$APP" --root "$R" --role apdt-dm --type claim --summary "认领 20$i" --ref "sha$i" >/dev/null || bad "append#$i 失败"
done
out="$(bash "$VER" --root "$R" 2>&1)"; rc=$?
if [ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'BOARD OK：5 条，最大 #000005'; then
  ok "P1 追加 5 条后 verify OK（seq 1..5）"
else
  bad "P1 verify rc=$rc out=$out"
fi

# ---------- P2：补读 ----------
t1="$(bash "$TAIL" --root "$R" --from 4 2>&1 | wc -l)"
t2="$(bash "$TAIL" --root "$R" --last 2 2>&1 | wc -l)"
bash "$APP" --root "$R" --role apdt-am --type test --summary "am 跑门" >/dev/null
t3="$(bash "$TAIL" --root "$R" --role apdt-am 2>&1 | wc -l)"
if [ "$t1" = 2 ] && [ "$t2" = 2 ] && [ "$t3" = 1 ]; then
  ok "P2 补读：--from 4 回 2 条、--last 2 回 2 条、--role 过滤回 1 条"
else
  bad "P2 补读异常（from4=$t1 last2=$t2 role=$t3）"
fi

# ---------- N1：删行 ⇒ SEQ-GAP ----------
cp -a "$R" "$R.n1"
sed -i '/^- #000003 /d' "$R.n1/board/board.md"
out="$(bash "$VER" --root "$R.n1" 2>&1)"; rc=$?
case "$out" in
  *SEQ-GAP*000003*) [ "$rc" = 1 ] && ok "N1 删一行 ⇒ SEQ-GAP 报到 000003" || bad "N1 rc=$rc（应 1）";;
  *) bad "N1 未报 SEQ-GAP：$out";;
esac
rm -rf "$R.n1"

# ---------- N2：重号 ⇒ SEQ-DUP ----------
cp -a "$R" "$R.n2"
sed -i 's/^- #000005 /- #000004 /' "$R.n2/board/board.md"
out="$(bash "$VER" --root "$R.n2" 2>&1)"; rc=$?
case "$out" in
  *SEQ-DUP*000004*) [ "$rc" = 1 ] && ok "N2 造重号 ⇒ SEQ-DUP 报 000004" || bad "N2 rc=$rc（应 1）";;
  *) bad "N2 未报 SEQ-DUP：$out";;
esac
rm -rf "$R.n2"

# ---------- N3：绕过脚本手写 ⇒ COUNTER-DRIFT ----------
cp -a "$R" "$R.n3"
printf -- '- #000009 | 2026-11-20 21:00 | apdt-dir | done | 手写行 | -\n' >> "$R.n3/board/board.md"
out="$(bash "$VER" --root "$R.n3" 2>&1)"; rc=$?
case "$out" in
  *SEQ-COUNTER-DRIFT*|*SEQ-GAP*) [ "$rc" = 1 ] && ok "N3 绕过脚本手写 ⇒ verify 必红（$(printf '%s' "$out" | cut -c1-60)）" || bad "N3 rc=$rc（应 1）";;
  *) bad "N3 未红：$out";;
esac
rm -rf "$R.n3"

# ---------- 收尾：原 fixture 仍必须 OK ----------
out="$(bash "$VER" --root "$R" 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "R 收尾：正控 fixture 仍 OK（未负污染）" || bad "R 收尾 verify rc=$rc：$out"
rm -rf "$R"


# ---------- P3：全新项目还没有板 ⇒ 合法空态（否则第一个消息都认领不了） ----------
R2="$(mktemp -d)"
out="$(bash "$VER" --root "$R2" 2>&1)"; rc=$?
{ [ "$rc" = 0 ] && printf '%s' "$out" | grep -q '板未创建'; } \
  && ok "P3 无板的全新项目 ⇒ BOARD OK 0 条、rc=0" || bad "P3 rc=$rc out=$out"

# ---------- N4：板被删但计数器还有数 ⇒ 必须红（防靠删板洗历史） ----------
R3="$(mktemp -d)"
bash "$APP" --root "$R3" --role apdt-dm --type claim --summary "x" >/dev/null
rm -f "$R3/board/board.md"
out="$(bash "$VER" --root "$R3" 2>&1)"; rc=$?
{ [ "$rc" = 1 ] && printf '%s' "$out" | grep -q 'COUNTER-DRIFT'; } \
  && ok "N4 板被删而计数器有数 ⇒ 必红（COUNTER-DRIFT）" || bad "N4 rc=$rc out=$out"
rm -rf "$R2" "$R3"

echo "---"
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
