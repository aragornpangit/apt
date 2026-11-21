#!/usr/bin/env bash
# test_hooks_wiring.sh —— 钩子**接到真实调用链**上的自证：能捞到人、也能拦住人。
#
# 判据：
#   P1 无 .apdt/hooks.yml ⇒ msg-take / msg-done 行为与旧版完全一致（兼容）
#   N1 必选 before_claim 失败 ⇒ msg-take 拒绝认领：消息**仍在 inbox**、不在 .doing
#   N2 必选 before_done 失败  ⇒ msg-done 拒绝收口：消息**仍在 .doing**、未被删除
#   P2 可选 before_done 失败  ⇒ 收口照旧成功，但公告板留 block
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
D="$HERE/../apdt-dir/scripts"
[ -x "$D/hook-run.sh" ] || { echo "缺 hook-run.sh"; exit 1; }

pass=0; fail=0
ok()  { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }

mkproj() { # 造一个带 inbox 的最小 git 项目
  local r; r="$(mktemp -d)"
  ( cd "$r" && git init -q . )
  mkdir -p "$r/inbox/apdt-dm/.doing" "$r/.apdt/hooks"
  printf 'msg\n' > "$r/inbox/apdt-dm/300-201121-0900.md"
  printf '%s' "$r"
}

# ---------- P1：无钩子配置 ⇒ 与旧行为一致 ----------
R="$(mkproj)"
( cd "$R" && bash "$D/msg-take.sh" apdt-dm 300-201121-0900.md >/dev/null 2>&1 ); rc1=$?
moved=0; [ -f "$R/inbox/apdt-dm/.doing/300-201121-0900.md" ] && moved=1
( cd "$R" && bash "$D/msg-done.sh" apdt-dm 300-201121-0900.md >/dev/null 2>&1 ); rc2=$?
gone=0; [ ! -f "$R/inbox/apdt-dm/.doing/300-201121-0900.md" ] && gone=1
{ [ "$rc1" = 0 ] && [ "$moved" = 1 ] && [ "$rc2" = 0 ] && [ "$gone" = 1 ]; } \
  && ok "P1 无钩子配置 ⇒ 认领/收口与旧版一致" || bad "P1 rc=$rc1/$rc2 moved=$moved gone=$gone"
rm -rf "$R"

# ---------- N1：必选 before_claim 失败 ⇒ 拒绝认领 ----------
R="$(mkproj)"
cat > "$R/.apdt/hooks/block.sh" <<'EOS'
#!/usr/bin/env bash
echo "故意拦下认领"
exit 5
EOS
chmod +x "$R/.apdt/hooks/block.sh"
cat > "$R/.apdt/hooks.yml" <<'EOS'
hooks:
  before_claim:
    - name: must-pass
      script: .apdt/hooks/block.sh
      optional: false
EOS
( cd "$R" && bash "$D/msg-take.sh" apdt-dm 300-201121-0900.md >/dev/null 2>&1 ); rc=$?
still=0; [ -f "$R/inbox/apdt-dm/300-201121-0900.md" ] && still=1
notdoing=0; [ ! -f "$R/inbox/apdt-dm/.doing/300-201121-0900.md" ] && notdoing=1
{ [ "$rc" = 5 ] && [ "$still" = 1 ] && [ "$notdoing" = 1 ]; } \
  && ok "N1 必选 before_claim 失败 ⇒ rc=5 透传，消息仍在 inbox" || bad "N1 rc=$rc still=$still notdoing=$notdoing"
rm -rf "$R"

# ---------- N2：必选 before_done 失败 ⇒ 拒绝收口 ----------
R="$(mkproj)"
cat > "$R/.apdt/hooks/block2.sh" <<'EOS'
#!/usr/bin/env bash
exit 6
EOS
chmod +x "$R/.apdt/hooks/block2.sh"
cat > "$R/.apdt/hooks.yml" <<'EOS'
hooks:
  before_done:
    - name: must-pass
      script: .apdt/hooks/block2.sh
      optional: false
EOS
mv "$R/inbox/apdt-dm/300-201121-0900.md" "$R/inbox/apdt-dm/.doing/300-201121-0900.md"
( cd "$R" && bash "$D/msg-done.sh" apdt-dm 300-201121-0900.md >/dev/null 2>&1 ); rc=$?
kept=0; [ -f "$R/inbox/apdt-dm/.doing/300-201121-0900.md" ] && kept=1
{ [ "$rc" = 6 ] && [ "$kept" = 1 ]; } \
  && ok "N2 必选 before_done 失败 ⇒ rc=6 透传，消息仍在 .doing（可重试）" || bad "N2 rc=$rc kept=$kept"
rm -rf "$R"

# ---------- P2：可选钩子失败不拦收口，但留 block ----------
R="$(mkproj)"
cat > "$R/.apdt/hooks/optfail.sh" <<'EOS'
#!/usr/bin/env bash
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
mv "$R/inbox/apdt-dm/300-201121-0900.md" "$R/inbox/apdt-dm/.doing/300-201121-0900.md"
( cd "$R" && bash "$D/msg-done.sh" apdt-dm 300-201121-0900.md >/dev/null 2>&1 ); rc=$?
gone=0; [ ! -f "$R/inbox/apdt-dm/.doing/300-201121-0900.md" ] && gone=1
blocks=0; [ -f "$R/board/board.md" ] && blocks="$(grep -c 'block' "$R/board/board.md" 2>/dev/null || echo 0)"
{ [ "$rc" = 0 ] && [ "$gone" = 1 ] && [ "${blocks:-0}" -ge 1 ]; } \
  && ok "P2 可选钩子失败 ⇒ 收口成功且公告板留 block" || bad "P2 rc=$rc gone=$gone blocks=$blocks"
rm -rf "$R"

echo "---"
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
