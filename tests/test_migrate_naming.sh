#!/usr/bin/env bash
# test_migrate_naming.sh —— migrate-naming.sh 自证：dry-run / apply / 引用改写 / 幂等 / 冲突。
# 目标命名（2026-12-04 用户裁定）：prd{seq}-…、{seq}.spc-…、{seq}.tck{NN}-…、{seq}.ana{NN}-…，
# 时间戳统一 YYMMDDTHHMM。
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
S="$HERE/../apt-dir/scripts/migrate-naming.sh"
[ -f "$S" ] || { echo "缺 $S"; exit 1; }

pass=0; fail=0
ok()  { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }

mkroot() {
  local r; r="$(mktemp -d)"
  mkdir -p "$r/docs/pd/prd" "$r/docs/pd/spec" "$r/docs/dev/tickets" "$r/docs/dev/analyst"
  printf '%s' "$r"
}

seed() {
  local r="$1"
  printf '# PRD 089\n' > "$r/docs/pd/prd/089-prd-checkout-260118-1100-V1.md"
  cat > "$r/docs/pd/spec/089-spec-checkout-260118-1100-V1.md" <<'EOF'
# SPEC 089
引用票：docs/dev/tickets/089.02-ticket-api-260118-1100-V1.md
EOF
  printf '# 票 089.02\n' > "$r/docs/dev/tickets/089.02-ticket-api-260118-1100-V1.md"
  printf '# 独立票 090\n' > "$r/docs/dev/tickets/090-ticket-standalone-260119-1200-V1.md"
  printf '# 调研（旧工单级）\n' > "$r/docs/dev/analyst/089.02-ana01-bench-260118-1100-V1.md"
  printf '# 未知件\n' > "$r/docs/dev/tickets/notes.md"
  printf '# 旧 12 位时间戳\n' > "$r/docs/pd/prd/prd091-legacy-202612021200-V1.md"
}

# ---------- 1. dry-run：只出计划，不动盘 ----------
R="$(mkroot)"; seed "$R"
out="$(bash "$S" --root "$R" 2>&1)"; rc=$?
if [ "$rc" = 0 ] \
   && printf '%s' "$out" | grep -q 'prd089-checkout-260118T1100-V1.md' \
   && printf '%s' "$out" | grep -q '089.spc-checkout-260118T1100-V1.md' \
   && printf '%s' "$out" | grep -q '089.tck02-api-260118T1100-V1.md' \
   && printf '%s' "$out" | grep -q '090.tck01-standalone-260119T1200-V1.md' \
   && printf '%s' "$out" | grep -q 'docs/analysisDpt/089.ana01-bench-260118T1100-V1.md' \
   && printf '%s' "$out" | grep -q 'prd091-legacy-202612T021200-V1.md' \
   && [ -f "$R/docs/pd/prd/089-prd-checkout-260118-1100-V1.md" ]; then
  ok "dry-run 输出完整计划（含旧 12 位时间戳插 T）且不动盘"
else
  bad "dry-run rc=$rc out=$(printf '%s' "$out" | tr '\n' ' ' | head -c 500)"
fi
rm -rf "$R"

# ---------- 2. --apply：重命名 + 移目录 + 改写引用 ----------
R="$(mkroot)"; seed "$R"
out="$(bash "$S" --root "$R" --apply 2>&1)"; rc=$?
ok_apply=1
[ -f "$R/docs/pd/prd/prd089-checkout-260118T1100-V1.md" ] || ok_apply=0
[ -f "$R/docs/pd/spec/089.spc-checkout-260118T1100-V1.md" ] || ok_apply=0
[ -f "$R/docs/dev/tickets/089.tck02-api-260118T1100-V1.md" ] || ok_apply=0
[ -f "$R/docs/dev/tickets/090.tck01-standalone-260119T1200-V1.md" ] || ok_apply=0
[ -f "$R/docs/analysisDpt/089.ana01-bench-260118T1100-V1.md" ] || ok_apply=0
[ -f "$R/docs/pd/prd/prd091-legacy-202612T021200-V1.md" ] || ok_apply=0
[ ! -e "$R/docs/pd/prd/089-prd-checkout-260118-1100-V1.md" ] || ok_apply=0
[ ! -e "$R/docs/dev/tickets/089.02-ticket-api-260118-1100-V1.md" ] || ok_apply=0
[ ! -e "$R/docs/dev/analyst/089.02-ana01-bench-260118-1100-V1.md" ] || ok_apply=0
[ -f "$R/docs/dev/tickets/notes.md" ] || ok_apply=0
if [ "$rc" = 0 ] && [ "$ok_apply" = 1 ]; then
  ok "--apply 重命名 / 调研上收 docs/analysisDpt / 保留未知件"
else
  bad "--apply rc=$rc 状态不符 out=$(printf '%s' "$out" | tail -3 | tr '\n' ' ')"
fi
if grep -q 'docs/dev/tickets/089.tck02-api-260118T1100-V1.md' \
     "$R/docs/pd/spec/089.spc-checkout-260118T1100-V1.md" \
   && ! grep -q '089.02-ticket' "$R/docs/pd/spec/089.spc-checkout-260118T1100-V1.md"; then
  ok "引用改写（全路径）"
else
  bad "引用未改写：$(cat "$R/docs/pd/spec/089.spc-checkout-260118T1100-V1.md" | tr '\n' ' ')"
fi

# ---------- 3. 幂等 ----------
out="$(bash "$S" --root "$R" --apply 2>&1)"; rc=$?
if [ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'planned=0'; then
  ok "重复运行幂等（planned=0）"
else
  bad "幂等失败 rc=$rc out=$(printf '%s' "$out" | tail -2 | tr '\n' ' ')"
fi
rm -rf "$R"

# ---------- 4. 目标冲突：整体不写 ----------
R="$(mkroot)"; seed "$R"
printf '# 已存在\n' > "$R/docs/pd/prd/prd089-checkout-260118T1100-V1.md"
out="$(bash "$S" --root "$R" --apply 2>&1)"; rc=$?
if [ "$rc" = 1 ] \
   && [ -f "$R/docs/pd/prd/089-prd-checkout-260118-1100-V1.md" ] \
   && printf '%s' "$out" | grep -q 'CONFLICT'; then
  ok "目标冲突 rc=1 且未写任何文件"
else
  bad "冲突处理 rc=$rc out=$(printf '%s' "$out" | tr '\n' ' ' | head -c 300)"
fi
rm -rf "$R"

echo "---"
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
