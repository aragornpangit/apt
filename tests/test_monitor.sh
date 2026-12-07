#!/usr/bin/env bash
# test_monitor.sh —— 哨兵的自证：三条负控 + 一条正控（缺一条就不算验过）。
#
# 判据（能红才算数）：
#   N1 全部空闲 + 有开放票        ⇒ 必须报 ALL-WAITING-BUT-OPEN，rc=3
#   N2 inbox 有超期未认领消息     ⇒ 必须报 MISSED-MSG，rc=3
#   N3 同一告警在窗口内第二次 tick ⇒ 必须**不再报**（rc 回到 0）
#   P1 正常推进（有人在办、票已关）⇒ 连续 10 轮**零输出、rc=0**
#
# 用法：bash tests/test_monitor.sh
# 退出码：0=全部通过；1=有用例失败
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
TICK="$HERE/../apt-dir/scripts/monitor-tick.sh"
[ -f "$TICK" ] || { echo "找不到 $TICK"; exit 1; }

pass=0; fail=0
ok()   { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad()  { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }

mkfix() { # 造一个最小项目根：3 个常驻角色收件箱 + 1 张开放票 + 1 张已关票
  local r; r="$(mktemp -d)"
  mkdir -p "$r/inbox/apt-dir/.doing" "$r/inbox/apt-dm" "$r/inbox/apt-am"
  mkdir -p "$r/docs/dev/tickets" "$r/monitor"
  printf '# 200 工单 · 开放\n- 状态：**待派单**\n' > "$r/docs/dev/tickets/200-open.md"
  printf '# 201 工单 · 已关\n- 状态：**已完成**（2026-11-20）\n' > "$r/docs/dev/tickets/201-closed.md"
  printf '%s' "$r"
}

# ---------- N1：全部空闲 + 开放票 ----------
R="$(mkfix)"
out="$(bash "$TICK" --root "$R" --window 0 2>&1)"; rc=$?
case "$out" in
  *ALL-WAITING-BUT-OPEN*) [ "$rc" = "3" ] && ok "N1 全部空闲+开放票 ⇒ 报警 rc=3" || bad "N1 rc=$rc（应为 3）";;
  *) bad "N1 未报 ALL-WAITING-BUT-OPEN：$out";;
esac
rm -rf "$R"

# ---------- N2：超期未认领 ----------
R="$(mkfix)"
printf '一条很久没被认领的消息\n' > "$R/inbox/apt-dm/200-201120-0900.md"
touch -d '2 hours ago' "$R/inbox/apt-dm/200-201120-0900.md"
out="$(bash "$TICK" --root "$R" --window 0 --stale-min 10 2>&1)"; rc=$?
case "$out" in
  *MISSED-MSG*) [ "$rc" = "3" ] && ok "N2 超期未认领 ⇒ 报警 rc=3" || bad "N2 rc=$rc（应为 3）";;
  *) bad "N2 未报 MISSED-MSG：$out";;
esac
rm -rf "$R"

# ---------- N3：窗口内去重 ----------
R="$(mkfix)"
bash "$TICK" --root "$R" --window 30 >/dev/null 2>&1; rc1=$?
out2="$(bash "$TICK" --root "$R" --window 30 2>&1)"; rc2=$?
if [ "$rc1" = "3" ] && [ "$rc2" = "0" ] && [ -z "$out2" ]; then
  ok "N3 窗口内第二次 tick 不再报（rc 3→0，输出为空）"
else
  bad "N3 去重失败（rc1=$rc1 rc2=$rc2 out='$out2'）"
fi
rm -rf "$R"

# ---------- N4：.doing 超租约（角色崩溃遗留）必须报警 ----------
R="$(mkfix)"
printf '# 203 工单 · 在办\n- 状态：**待派单**\n' > "$R/docs/dev/tickets/203-open.md"
mkdir -p "$R/inbox/apt-dm/.doing"
stuck="$R/inbox/apt-dm/.doing/203-201120-0910.md"
printf '崩溃前的在办消息\n' > "$stuck"
touch -d '20 minutes ago' "$stuck"
out="$(bash "$TICK" --root "$R" --stale-min 10 --window 30 2>&1)"; rc=$?
case "$out" in
  *STUCK-DOING*) [ "$rc" = "3" ] && ok "N4 认领超 10min 未收口 ⇒ STUCK-DOING 报警 rc=3" || bad "N4 rc=$rc（应为 3）";;
  *) bad "N4 未报 STUCK-DOING：$out";;
esac
rm -rf "$R"

# ---------- N5：3 条积压 ⇒ ROLE_BACKLOG 点名 + 落进该角色 inbox ----------
R="$(mkfix)"
mkdir -p "$R/inbox/apt-dm/.doing"
for i in 1 2 3; do
  f="$R/inbox/apt-dm/210-201120-09$(printf '%02d' "$i").md"
  printf '积压消息 %s\n' "$i" > "$f"
  touch -d '20 minutes ago' "$f"
done
out="$(bash "$TICK" --root "$R" --stale-min 10 --backlog-min 3 --window 0 2>&1)"; rc=$?
case "$out" in
  *ROLE_BACKLOG*apt-dm*)
    [ "$rc" = "3" ] && ok "N5 3 条积压 ⇒ ROLE_BACKLOG 点名 rc=3" || bad "N5 rc=$rc（应为 3）" ;;
  *) bad "N5 未报点名 apt-dm 的 ROLE_BACKLOG：$out" ;;
esac
if ls "$R"/inbox/apt-dm/*monitor2apt-dm*role-backlog*.md >/dev/null 2>&1; then
  ok "N5 积压告警已落进 inbox/apt-dm/"
else
  bad "N5 inbox/apt-dm/ 无 monitor2apt-dm-role-backlog 落箱文件"
fi
rm -rf "$R"

# ---------- N6：按角色去重 —— 窗口内第二次 tick 不再落箱 ----------
R="$(mkfix)"
mkdir -p "$R/inbox/apt-dm/.doing"
for i in 1 2 3; do
  f="$R/inbox/apt-dm/211-201120-10$(printf '%02d' "$i").md"
  printf '积压消息 %s\n' "$i" > "$f"
  touch -d '20 minutes ago' "$f"
done
bash "$TICK" --root "$R" --stale-min 10 --backlog-min 3 --window 30 >/dev/null 2>&1
first_count="$(find "$R/inbox/apt-dm" -maxdepth 1 -name '*monitor2apt-dm*role-backlog*.md' | wc -l)"
out2="$(bash "$TICK" --root "$R" --stale-min 10 --backlog-min 3 --window 30 2>&1)"; rc2=$?
second_count="$(find "$R/inbox/apt-dm" -maxdepth 1 -name '*monitor2apt-dm*role-backlog*.md' | wc -l)"
case "$out2" in
  *ROLE_BACKLOG*) bad "N6 第二次 tick 仍报 ROLE_BACKLOG：$out2" ;;
  *) [ "$first_count" -ge 1 ] && [ "$first_count" = "$second_count" ] && ok "N6 按角色去重（窗口内不再报、不再落箱）" || bad "N6 去重失败（first=$first_count second=$second_count）" ;;
esac
[ "$rc2" = "0" ] || bad "N6 第二次 tick rc=$rc2（期望 0：MISSED-MSG 也在窗口内）"
rm -rf "$R"

# ---------- P1：正常推进，连续 10 轮静默 ----------
R="$(mkfix)"
printf '# 202 工单 · 在办\n- 状态：**待派单**\n' > "$R/docs/dev/tickets/202-open.md"
mkdir -p "$R/inbox/apt-dm/.doing"
printf '在办消息\n' > "$R/inbox/apt-dm/.doing/202-201120-0910.md"   # 有人认领了活
noise=0
for i in $(seq 1 10); do
  o="$(bash "$TICK" --root "$R" --window 30 2>&1)"; c=$?
  [ "$c" = "0" ] || noise=$((noise+1))
  [ -z "$o" ] || { noise=$((noise+1)); echo "  第 $i 轮有输出：$o"; }
done
[ "$noise" = "0" ] && ok "P1 正常推进连续 10 轮零输出、rc=0" || bad "P1 有 $noise 轮报警（正控失败：哨兵太吵）"
rm -rf "$R"

echo "---"
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
