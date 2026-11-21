#!/usr/bin/env bash
# test_hooks.sh —— 钩子执行器自证：三条负控 + 两条正控 + 一条越权。
#
# 判据（缺一条就不算验过）：
#   N1 必选钩子 exit 1        ⇒ rc=1（透传），且**无副作用**（标记文件未生成）
#   N2 可选钩子 exit 1        ⇒ rc=0，打 warn，且公告板新增一条 block
#   N2b condition 无法判定    ⇒ 跳过本题，stderr 必须说明（不许静默）
#   N3 script 指仓外/含 ..    ⇒ rc=2 拒绝执行
#   N3b 引用未登记技能脚本    ⇒ rc=2
#   N4 before_merge 由非 dm 触发 ⇒ rc=2
#   P1 全通过连续 10 轮        ⇒ 零输出、rc=0
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
H="$HERE/../apdt-dir/scripts/hook-run.sh"
[ -f "$H" ] || { echo "缺 $H"; exit 1; }

pass=0; fail=0
ok()  { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }

mkroot() {
  local r; r="$(mktemp -d)"
  mkdir -p "$r/.apdt/hooks" "$r/inbox/apdt-dir"
  ( cd "$r" && git init -q . ) >/dev/null 2>&1 || true
  printf '%s' "$r"
}

# ---------- N1：必选钩子失败必须阻断 ----------
R="$(mkroot)"
cat > "$R/.apdt/hooks/fail.sh" <<'EOS'
#!/usr/bin/env bash
echo "故意失败"
exit 1
EOS
cat > "$R/.apdt/hooks/touch.sh" <<'EOS'
#!/usr/bin/env bash
: > "$(dirname "$0")/SIDE_EFFECT"
exit 0
EOS
chmod +x "$R/.apdt/hooks/"*.sh
cat > "$R/.apdt/hooks.yml" <<'EOS'
hooks:
  before_done:
    - name: must-pass
      script: .apdt/hooks/fail.sh
      optional: false
    - name: never-reached
      script: .apdt/hooks/touch.sh
      optional: false
EOS
out="$(bash "$H" before_done --root "$R" 2>&1)"; rc=$?
side=0; [ -f "$R/.apdt/hooks/SIDE_EFFECT" ] && side=1
if [ "$rc" = 1 ] && [ "$side" = 0 ]; then ok "N1 必选钩子失败 ⇒ rc=1 透传，且后续钩子未执行（无副作用）"; else bad "N1 rc=$rc side_effect=$side"; fi
case "$out" in *"HOOK BLOCK"*) ok "N1b 阻断时打印 HOOK BLOCK 与 hook/script/rc";; *) bad "N1b 阻断输出不可诊断：$out";; esac
rm -rf "$R"

# ---------- N2：可选钩子失败要留痕但继续 ----------
R="$(mkroot)"
cat > "$R/.apdt/hooks/optfail.sh" <<'EOS'
#!/usr/bin/env bash
echo "可选失败"
exit 7
EOS
chmod +x "$R/.apdt/hooks/optfail.sh"
cat > "$R/.apdt/hooks.yml" <<'EOS'
hooks:
  before_done:
    - name: optional-broken
      script: .apdt/hooks/optfail.sh
      optional: true
EOS
out="$(bash "$H" before_done --root "$R" --role apdt-dm 2>&1)"; rc=$?
board_n=0; [ -f "$R/board/board.md" ] && board_n="$(grep -c 'block' "$R/board/board.md" 2>/dev/null || echo 0)"
if [ "$rc" = 0 ] && [ "${board_n:-0}" -ge 1 ]; then ok "N2 可选钩子失败 ⇒ rc=0，公告板留 block 记录"; else bad "N2 rc=$rc board_block=$board_n"; fi
rm -rf "$R"

# ---------- N2b：condition 无法判定必须告警跳过 ----------
R="$(mkroot)"
cat > "$R/.apdt/hooks/ok.sh" <<'EOS'
#!/usr/bin/env bash
exit 0
EOS
chmod +x "$R/.apdt/hooks/ok.sh"
cat > "$R/.apdt/hooks.yml" <<'EOS'
hooks:
  before_claim:
    - name: need-status
      script: .apdt/hooks/ok.sh
      condition: status=待派单
EOS
err="$(bash "$H" before_claim --root "$R" 2>&1 >/dev/null)"; rc=$?
case "$err" in *"无法按白名单判定"*) [ "$rc" = 0 ] && ok "N2b 不可判定的 condition ⇒ 跳过并告警（未静默）" || bad "N2b rc=$rc";; *) bad "N2b 未告警：$err";; esac
rm -rf "$R"

# ---------- N3：仓外/越界脚本 ----------
R="$(mkroot)"
printf 'hooks:\n  before_claim:\n    - name: escape\n      script: ../../etc/passwd\n' > "$R/.apdt/hooks.yml"
bash "$H" before_claim --root "$R" >/dev/null 2>&1; rc1=$?
printf 'hooks:\n  before_claim:\n    - name: outside\n      script: /bin/sh\n' > "$R/.apdt/hooks.yml"
bash "$H" before_claim --root "$R" >/dev/null 2>&1; rc2=$?
printf 'hooks:\n  before_claim:\n    - name: unregistered\n      script: apdt-dir/scripts/not-in-contract.sh\n' > "$R/.apdt/hooks.yml"
bash "$H" before_claim --root "$R" >/dev/null 2>&1; rc3=$?
{ [ "$rc1" = 2 ] && [ "$rc2" = 2 ] && [ "$rc3" = 2 ]; } && ok "N3 越界/仓外/未登记脚本 ⇒ 一律 rc=2" || bad "N3 rc=$rc1/$rc2/$rc3"
rm -rf "$R"

# ---------- N4：before_merge 只归 dm ----------
R="$(mkroot)"
printf 'hooks: {}\n' > "$R/.apdt/hooks.yml"
bash "$H" before_merge --root "$R" --role apdt-de >/dev/null 2>&1; rc=$?
[ "$rc" = 2 ] && ok "N4 before_merge 由 apdt-de 触发 ⇒ rc=2" || bad "N4 rc=$rc"
rm -rf "$R"

# ---------- P1：全通过连续 10 轮静默 ----------
R="$(mkroot)"
cat > "$R/.apdt/hooks/ok.sh" <<'EOS'
#!/usr/bin/env bash
exit 0
EOS
chmod +x "$R/.apdt/hooks/ok.sh"
printf 'hooks:\n  before_done:\n    - name: fine\n      script: .apdt/hooks/ok.sh\n' > "$R/.apdt/hooks.yml"
noise=0
for i in $(seq 1 10); do
  o="$(bash "$H" before_done --root "$R" 2>&1)"; c=$?
  { [ "$c" = 0 ] && [ -z "$o" ]; } || { noise=$((noise+1)); echo "  第 $i 轮 rc=$c out=$o"; }
done
[ "$noise" = 0 ] && ok "P1 全通过连续 10 轮零输出、rc=0" || bad "P1 有 $noise 轮有输出"
rm -rf "$R"

echo "---"
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
