#!/usr/bin/env bash
# test_severity.sh —— 严重度分级自证：两条负控 + 两条正控。
#
# 判据：
#   N1 含 CRITICAL 关键词（越权/改判据/TRACE-LOST/伪造） ⇒ rc=1 且 CRITICAL≥1
#   N2 出现无法归类的行                                ⇒ rc=3 且 UNCLASSIFIED≥1（不许默默当 INFO）
#   P1 只有 PASS/SKIP/文档类                             ⇒ rc=0
#   P2 空输入                                           ⇒ rc=0 且全零
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
S="$HERE/../apdt-dir/scripts/severity-classify.sh"
[ -f "$S" ] || { echo "缺 $S"; exit 1; }

pass=0; fail=0
ok()  { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }

# ---------- N1：CRITICAL ----------
out="$(printf 'FAIL 改判据阈值 A→B\nPASS baseline\n' | bash "$S" --json 2>&1)"; rc=$?
case "$out" in
  *'"CRITICAL":1'*) [ "$rc" = 1 ] && ok "N1 改判据行 ⇒ CRITICAL=1 且 rc=1" || bad "N1 rc=$rc（应 1）";;
  *) bad "N1 未判 CRITICAL：$out";;
esac
out2="$(printf 'docs/dev: TRACE-LOST 5 个自述 sha 全 rc=128\n' | bash "$S" --json 2>&1)"; rc2=$?
case "$out2" in
  *'"CRITICAL":1'*) [ "$rc2" = 1 ] && ok "N1b TRACE-LOST ⇒ CRITICAL 且 rc=1" || bad "N1b rc=$rc2";;
  *) bad "N1b 未判 CRITICAL：$out2";;
esac

# ---------- N2：无法归类 ----------
out="$(printf '门返回了某种没人写过的第 7 种状态 zzz\n' | bash "$S" --json 2>&1)"; rc=$?
case "$out" in
  *'"UNCLASSIFIED":1'*) [ "$rc" = 3 ] && ok "N2 未知行 ⇒ UNCLASSIFIED=1 且 rc=3（要求人工分诊）" || bad "N2 rc=$rc（应 3）";;
  *) bad "N2 未记 UNCLASSIFIED：$out";;
esac

# ---------- P1：只有 INFO/MEDIUM ----------
out="$(printf 'PASS baseline rc=0\nSKIP test rc=5\n文档错位：010 报告在废除目录\n' | bash "$S" --json 2>&1)"; rc=$?
case "$out" in
  *'"CRITICAL":0,"HIGH":0'*) [ "$rc" = 0 ] && ok "P1 PASS/SKIP/文档错位 ⇒ 无 CRITICAL，rc=0" || bad "P1 rc=$rc";;
  *) bad "P1 分类异常：$out";;
esac

# ---------- P2：空输入 ----------
out="$(printf '' | bash "$S" --json 2>&1)"; rc=$?
case "$out" in
  *'"CRITICAL":0,"HIGH":0,"MEDIUM":0,"INFO":0,"UNCLASSIFIED":0'*) [ "$rc" = 0 ] && ok "P2 空输入 ⇒ 全零且 rc=0" || bad "P2 rc=$rc";;
  *) bad "P2 空输入异常：$out";;
esac

echo "---"
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
