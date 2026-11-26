#!/usr/bin/env bash
# test_waiting.sh —— 休眠协议的机检面：禁群发。
#
# 判据：
#   N1 send-msg.sh --all            ⇒ exit 2，且**不落盘**（inbox 无新文件）
#   N2 收件方写 all / *             ⇒ exit 2，且不落盘
#   P1 正常逐个点名（合白名单方向）  ⇒ 不因新纪律被误杀（--check-dir 走通）
#   N3 缺 --worktree                 ⇒ exit 2，且不落盘（2026-11-26 门铃强制 worktree）
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
S="$HERE/../apt-dir/scripts/send-msg.sh"
[ -f "$S" ] || { echo "缺 $S"; exit 1; }

pass=0; fail=0
ok()  { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }

R="$(mktemp -d)"; ( cd "$R" && git init -q . && mkdir -p inbox/apt-dm )
BODY="$R/body.md"; printf '正文\n' > "$BODY"

# ---------- N1：--all ----------
bash "$S" apt-dm apt-dir smoke "$BODY" --worktree path:"$R" --all >/dev/null 2>&1; rc1=$?
n1="$(ls "$R/inbox/apt-dm"/*.md 2>/dev/null | wc -l)"
[ "$rc1" = 2 ] && [ "$n1" = 0 ] && ok "N1 --all ⇒ exit 2 且未落盘" || bad "N1 rc=$rc1 落盘=$n1"

# ---------- N2：收件方 all / * ----------
bash "$S" all apt-dir smoke "$BODY" --worktree path:"$R" >/dev/null 2>&1; rc2=$?
bash "$S" '*' apt-dir smoke "$BODY" --worktree path:"$R" >/dev/null 2>&1; rc3=$?
n2="$(ls "$R/inbox/apt-dm"/*.md 2>/dev/null | wc -l)"
{ [ "$rc2" = 2 ] && [ "$rc3" = 2 ] && [ "$n2" = 0 ]; } && ok "N2 收件方 all/* ⇒ exit 2 且未落盘" || bad "N2 rc=$rc2/$rc3 落盘=$n2"

# ---------- P1：正常逐个点名不被误杀 ----------
out="$(cd "$R" && bash "$S" apt-dm apt-dir smoke "$BODY" --worktree path:"$R" --check-dir 2>&1)"; rc4=$?
case "$out" in
  *OK*) [ "$rc4" = 0 ] && ok "P1 合法方向逐个点名仍可用（--check-dir OK）" || bad "P1 rc=$rc4";;
  *) bad "P1 未通过：$(printf '%s' "$out" | head -2 | tr '\n' ' ')";;
esac

# ---------- N3：缺 --worktree ----------
bash "$S" apt-dm apt-dir smoke "$BODY" >/dev/null 2>&1; rc5=$?
n3="$(ls "$R/inbox/apt-dm"/*.md 2>/dev/null | wc -l)"
[ "$rc5" = 2 ] && [ "$n3" = 0 ] && ok "N3 缺 --worktree ⇒ exit 2 且未落盘" || bad "N3 rc=$rc5 落盘=$n3"

rm -rf "$R"
echo "---"
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
