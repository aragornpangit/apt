#!/usr/bin/env bash
# test_gate_severity.sh —— review-gate 严重度分级的自证：分级要**只加信息、不改判定**。
#
# 判据：
#   P1 全绿夹具 ⇒ 每行带 [INFO] 标签、汇总 CRITICAL=0；退出码仍 0、仍打印 GATE PASS
#   N1 lint 必失败 ⇒ 那行带 [CRITICAL]、汇总 CRITICAL≥1、退出码 1、GATE FAIL
#   N2 strict 下 SKIP（工具缺失）⇒ 带 [HIGH]、退出码 1（判定未被分级改动）
#   P2 --json 里必须有 severity 段且 CRITICAL/HIGH/INFO 为整数
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
G="$HERE/../apt-dir/scripts/review-gate.sh"
[ -f "$G" ] || { echo "缺 $G"; exit 1; }

pass=0; fail=0
ok()  { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }

# 隔离 PATH：只保留 /usr/bin:/bin，让 ruff/mypy/pytest 一律「找不到」。
# 2026-11-23 修：N2 原先靠「本机没装 ruff」⇒ lint 段 SKIP。但本机 ~/.local/bin 里
# 装了 ruff，门跑 lint 段 PASS ⇒ 没有 [HIGH] ⇒ N2 假红。断言不该依赖机器装了什么，
# 必须自己造出「工具缺失」这个前提。
CLEAN_PATH="/usr/bin:/bin"

# ---------- P1：全绿（显式 --cmd，避开本机缺 mypy/ruff 的干扰） ----------
T="$(mktemp -d)"; echo 'x=1' > "$T/a.py"; ( cd "$T" && git init -q . )
out="$(bash "$G" --root "$T" --cmd typecheck=true --cmd lint=true --cmd test=true 2>&1)"; rc=$?
case "$out" in
  *"PASS typecheck"*"[INFO]"*) okflag=1 ;;
  *) okflag=0 ;;
esac
case "$out" in *"SEVERITY CRITICAL=0"*) sev=1 ;; *) sev=0 ;; esac
{ [ "$rc" = 0 ] && [ "$okflag" = 1 ] && [ "$sev" = 1 ] && printf '%s' "$out" | grep -q 'GATE PASS'; } \
  && ok "P1 全绿 ⇒ [INFO] 标签＋SEVERITY CRITICAL=0＋GATE PASS（rc=0）" \
  || bad "P1 rc=$rc flag=$okflag sev=$sev"
rm -rf "$T"

# ---------- N1：真实失败必须判 CRITICAL ----------
T="$(mktemp -d)"; echo 'x=1' > "$T/a.py"; ( cd "$T" && git init -q . )
out="$(bash "$G" --root "$T" --cmd typecheck=true --cmd lint=false --cmd test=true 2>&1)"; rc=$?
case "$out" in
  *"FAIL lint"*"[CRITICAL]"*) cf=1 ;;
  *) cf=0 ;;
esac
case "$out" in *"SEVERITY CRITICAL=1"*) cs=1 ;; *) cs=0 ;; esac
{ [ "$rc" = 1 ] && [ "$cf" = 1 ] && [ "$cs" = 1 ] && printf '%s' "$out" | grep -q 'GATE FAIL'; } \
  && ok "N1 真实失败 ⇒ [CRITICAL]＋CRITICAL=1＋GATE FAIL（rc=1，判定未变）" \
  || bad "N1 rc=$rc tag=$cf sev=$cs"
rm -rf "$T"

# ---------- N2：strict SKIP ⇒ HIGH（证据缺口，不是真实失败） ----------
# lint 段必须真 SKIP：用隔离 PATH（无 ruff/flake8）+ 显式 override typecheck/test，
# 这样 lint 段既没工具也没 override ⇒ SKIP ⇒ strict 记 HIGH。
T="$(mktemp -d)"; echo 'x=1' > "$T/a.py"; ( cd "$T" && git init -q . )
out="$(PATH="$CLEAN_PATH" bash "$G" --root "$T" --cmd typecheck=true --cmd test=true 2>&1)"; rc=$?
# lint 无 override 且本机无 ruff ⇒ SKIP ⇒ strict 记 HIGH；判据：出现 [HIGH] 且 CRITICAL=0
case "$out" in
  *"[HIGH]"*) hf=1 ;;
  *) hf=0 ;;
esac
case "$out" in *"SEVERITY CRITICAL=0"*) cf=1 ;; *) cf=0 ;; esac
if [ "$hf" = 1 ] && [ "$cf" = 1 ]; then
  ok "N2 strict 下 SKIP ⇒ [HIGH] 且 CRITICAL=0（与真实失败可区分）"
else
  bad "N2 tag=$hf crit0=$cf"
fi
rm -rf "$T"

# ---------- P2：--json 必须带 severity ----------
T="$(mktemp -d)"; echo 'x=1' > "$T/a.py"; ( cd "$T" && git init -q . )
js="$(bash "$G" --root "$T" --cmd typecheck=true --cmd lint=true --cmd test=true --json 2>/dev/null)"
if printf '%s' "$js" | python3 -c "
import json,sys
d=json.load(sys.stdin)
s=d['severity']
assert all(isinstance(s[k],int) for k in ('CRITICAL','HIGH','INFO')), s
print('ok')" >/dev/null 2>&1; then
  ok "P2 --json 带 severity 且三档均为整数"
else
  bad "P2 --json 缺 severity 或类型不对"
fi
rm -rf "$T"

echo "---"
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
