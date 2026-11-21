#!/usr/bin/env bash
# test_switch_model.sh —— switch-model.sh 的自证：两条负控 + 两条正控。
#
# 判据：
#   P1 合法模型名 + 空闲角色（codebuddy/json） ⇒ rc=0，配置真的写了新模型，留了 .bak
#   P1b 输出必须明确「正在跑的会话不会热换」（能力边界不许含糊）
#   N1 非法模型名（含空格/空/怪字符）         ⇒ rc=2 且**配置文件 sha 不变**
#   N2 角色正忙（.doing 有在办）              ⇒ rc=3 且 sha 不变
#   N3 未知 harness                           ⇒ rc=2 且 sha 不变
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
S="$HERE/../apdt-dir/scripts/switch-model.sh"
[ -f "$S" ] || { echo "缺 $S"; exit 1; }

pass=0; fail=0
ok()  { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }

R="$(mktemp -d)"; export CODEBUDDY_SETTINGS="$R/settings.json"
printf '{"model":"old-model","other":1}\n' > "$CODEBUDDY_SETTINGS"
sha() { sha256sum "$CODEBUDDY_SETTINGS" | cut -d' ' -f1; }
mkdir -p "$R/inbox/apdt-de"
S0="$(sha)"

# ---------- P1：合法切换 ----------
out="$(bash "$S" apdt-de gpt-5-mini --root "$R" --harness codebuddy 2>&1)"; rc=$?
S1="$(sha)"
got="$(python3 -c "import json;print(json.load(open('$CODEBUDDY_SETTINGS')).get('model'))" 2>/dev/null)"
if [ "$rc" = 0 ] && [ "$got" = "gpt-5-mini" ] && [ "$S1" != "$S0" ]; then
  ok "P1 rc=0，配置已写入 gpt-5-mini，sha 变化"
else
  bad "P1 rc=$rc model=$got sha_same=$([ "$S1" = "$S0" ] && echo yes || echo no)"
fi
case "$out" in
  *"不会热换"*) ok "P1b 输出印了能力边界（正在跑的会话不会热换）";;
  *) bad "P1b 输出未说明能力边界：$(printf '%s' "$out" | head -3 | tr '\n' ' ')";;
esac
ls "$CODEBUDDY_SETTINGS".bak-* >/dev/null 2>&1 && ok "P1c 已留 .bak 备份" || bad "P1c 未留 .bak"

# ---------- N1：非法模型名 ----------
S0="$(sha)"
for m in "bad model" "" "we!rd"; do
  bash "$S" apdt-de "$m" --root "$R" --harness codebuddy >/dev/null 2>&1; rc=$?
  [ "$rc" = 2 ] || bad "N1 模型名 '$m' rc=$rc（应 2）"
done
S1="$(sha)"
if [ "$S1" = "$S0" ]; then ok "N1 非法模型名三种 ⇒ rc=2 且配置未被改（sha 不变）"; else bad "N1 非法模型名却改了配置"; fi

# ---------- N2：角色正忙 ----------
mkdir -p "$R/inbox/apdt-de/.doing"; echo x > "$R/inbox/apdt-de/.doing/300-201121-0900.md"
S0="$(sha)"
bash "$S" apdt-de new-model --root "$R" --harness codebuddy >/dev/null 2>&1; rc=$?
S1="$(sha)"
if [ "$rc" = 3 ] && [ "$S1" = "$S0" ]; then ok "N2 角色正忙 ⇒ rc=3 且配置未改"; else bad "N2 rc=$rc sha_same=$([ "$S1" = "$S0" ] && echo yes || echo no)"; fi
rm -f "$R/inbox/apdt-de/.doing/300-201121-0900.md"

# ---------- N3：未知 harness ----------
S0="$(sha)"
bash "$S" apdt-de some-model --root "$R" --harness nosuch >/dev/null 2>&1; rc=$?
S1="$(sha)"
if [ "$rc" = 2 ] && [ "$S1" = "$S0" ]; then ok "N3 未知 harness ⇒ rc=2 且配置未改"; else bad "N3 rc=$rc"; fi

# ---------- P2：--check 只看不改 ----------
S0="$(sha)"
bash "$S" apdt-de some-model --root "$R" --harness codebuddy --check >/dev/null 2>&1; rc=$?
S1="$(sha)"
if [ "$rc" = 0 ] && [ "$S1" = "$S0" ]; then ok "P2 --check rc=0 且不动配置"; else bad "P2 rc=$rc 或改了配置"; fi

rm -rf "$R"
echo "---"
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
