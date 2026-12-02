#!/usr/bin/env bash
# test_parallel.sh —— `[P]` 并行标记检查器自证：两条负控 + 两条正控。
#
# 判据：
#   N1 同批两票 parallel:true 且 touches 相交 ⇒ PARALLEL-OVERLAP，rc=1
#   N2 parallel:true 但 touches 为空        ⇒ PARALLEL-NO-SCOPE，rc=1
#   P1 同批两票 touches 不相交               ⇒ rc=0
#   P2 旧票（无 parallel 声明）              ⇒ 不报、rc=0（向后兼容）
#   P3 跨批（spc089.* vs spc090.*）相交    ⇒ 不报（只在同 SPEC 内判）
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
S="$HERE/../apt-dir/scripts/ticket-parallel-check.sh"
[ -f "$S" ] || { echo "缺 $S"; exit 1; }

pass=0; fail=0
ok()  { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }

mkroot() {
  local r; r="$(mktemp -d)"; mkdir -p "$r/docs/dev/tickets"; printf '%s' "$r"
}

# ---------- N1：同批并行且改动面相交 ----------
R="$(mkroot)"
cat > "$R/docs/dev/tickets/spc089.tck15-a.md" <<'EOF'
---
parallel: true
touches:
  - ncnn-android-yolo11/libyolo/
---
# spc089.tck15
EOF
cat > "$R/docs/dev/tickets/spc089.tck16-b.md" <<'EOF'
---
parallel: true
touches:
  - ncnn-android-yolo11/libyolo/yolo11_obb.cpp
---
# spc089.tck16
EOF
out="$(bash "$S" --root "$R" 2>&1)"; rc=$?
case "$out" in
  *PARALLEL-OVERLAP*spc089.tck15*) [ "$rc" = 1 ] && ok "N1 同批并行且 touches 相交 ⇒ OVERLAP，rc=1";;
  *) bad "N1 rc=$rc out=$(printf '%s' "$out" | head -2 | tr '\n' ' ')";;
esac

# ---------- N2：声明并行但没写改动面 ----------
cat > "$R/docs/dev/tickets/spc089.tck17-c.md" <<'EOF'
---
parallel: true
---
# spc089.tck17
EOF
sed -i '/parallel: true$/{N;}' /dev/null 2>/dev/null || true
out2="$(bash "$S" --root "$R" 2>&1)"; rc2=$?
case "$out2" in
  *PARALLEL-NO-SCOPE*spc089.tck17*) [ "$rc2" = 1 ] && ok "N2 parallel 无 touches ⇒ NO-SCOPE，rc=1";;
  *) bad "N2 rc=$rc2 out=$(printf '%s' "$out2" | head -3 | tr '\n' ' ')";;
esac
rm -rf "$R"

# ---------- P1：不相交 ⇒ 通过 ----------
R="$(mkroot)"
cat > "$R/docs/dev/tickets/spc090.tck01-a.md" <<'EOF'
---
parallel: true
touches: [src/a/, src/b/]
---
EOF
cat > "$R/docs/dev/tickets/spc090.tck02-b.md" <<'EOF'
---
parallel: true
touches:
  - docs/only/
---
EOF
out="$(bash "$S" --root "$R" 2>&1)"; rc=$?
{ [ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'PARALLEL CHECK OK'; } && ok "P1 同批不相交 ⇒ OK，rc=0" || bad "P1 rc=$rc out=$out"

# ---------- P2：旧票不参与、不报错 ----------
cat > "$R/docs/dev/tickets/091-ticket-old.md" <<'EOF'
# 091 工单 · 旧格式
- 状态：**待派单**
EOF
out="$(bash "$S" --root "$R" 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "P2 旧票（无 parallel）⇒ 不报、rc=0" || bad "P2 rc=$rc"

# ---------- P3：跨批相交不报 ----------
cat > "$R/docs/dev/tickets/spc092.tck01-a.md" <<'EOF'
---
parallel: true
touches: [src/shared/]
---
EOF
out="$(bash "$S" --root "$R" 2>&1)"; rc=$?
[ "$rc" = 0 ] && ok "P3 跨批相交 ⇒ 不报（只在同 SPEC 内判）" || bad "P3 rc=$rc out=$out"
rm -rf "$R"

echo "---"
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
