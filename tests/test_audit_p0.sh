#!/usr/bin/env bash
# test_audit_p0.sh —— 2026-12-04 审计 P0-1/P0-2 的回归自证：
#   P0-1 review-gate：--cmd 全桩命令在 --require-evidence 下必须 INCONCLUSIVE(4)，
#         普通模式可 PASS 但每行必须标 OVERRIDE（来源可追溯）。
#   P0-2 apt verify（唯一门调度入口）：空检查目录必须 INCONCLUSIVE(4)；
#         门崩溃（未知 rc）必须 HAS_FAIL(1)。
# 为什么需要：这两条都是「零证据也得绿」的通道 —— 只靠人记得别用，不算门禁。
# 2026-12-12 W3 入口收敛：调度实现从 checks/check-all.sh 并入 apt-dir/bin/apt，
# 本套件改为把 bin/apt 拷进临时仓的 apt-dir/bin/ 下跑（它按自身位置解析 checks/）。
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
ROOT="$(cd -P "$HERE/.." && pwd -P)"
G="$ROOT/apt-dir/scripts/review-gate.sh"
CA="$ROOT/apt-dir/bin/apt"
[ -f "$G" ] && [ -f "$CA" ] || { echo "缺脚本"; exit 1; }

pass=0; fail=0
ok()  { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
echo 'x=1' > "$T/proj.py"; mkdir -p "$T/proj"; echo 'x=1' > "$T/proj/a.py"

# ---- P0-1a 普通 --cmd 可 PASS（兼容项目自定义命令），但必须标 OVERRIDE ----
out="$(bash "$G" --root "$T/proj" --cmd typecheck=true --cmd lint=true --cmd test=true 2>&1)"; rc=$?
[ "$rc" = 0 ] && case "$out" in *"GATE PASS"*) ok "P0-1a 普通 --cmd 仍可 PASS（兼容）";; *) bad "P0-1a 普通模式无 GATE PASS";; esac || bad "P0-1a 普通模式 rc=$rc（期望 0）"
n="$(printf '%s\n' "$out" | grep -c 'OVERRIDE' || true)"
[ "$n" -ge 3 ] && ok "P0-1a 三段均标 OVERRIDE（来源可追溯）" || bad "P0-1a OVERRIDE 标记仅 $n 处（期望 ≥3）"

# ---- P0-1b 评审强制模式：全桩命令不得判 PASS ----
out="$(bash "$G" --root "$T/proj" --require-evidence --cmd typecheck=true --cmd lint=true --cmd test=true 2>&1)"; rc=$?
[ "$rc" = 4 ] && case "$out" in *"INCONCLUSIVE"*) ok "P0-1b --require-evidence 全桩判 INCONCLUSIVE(4)";; *) bad "P0-1b rc=4 但无 INCONCLUSIVE 文本";; esac || bad "P0-1b rc=$rc（期望 4）"

# ---- P0-1c JSON 必须带 source=OVERRIDE ----
out="$(bash "$G" --root "$T/proj" --json --cmd typecheck=true --cmd lint=true --cmd test=true 2>/dev/null)"
printf '%s' "$out" | python3 -c '
import json,sys
d=json.load(sys.stdin)
n=sum(1 for s in d["stages"] if s.get("source")=="OVERRIDE")
sys.exit(0 if n>=3 else 1)' && ok "P0-1c JSON 三段带 source=OVERRIDE" || bad "P0-1c JSON 缺 source=OVERRIDE"

# ---- P0-2a 空检查目录不得 ALL_PASS ----
# bin/apt 按 $BASH_SOURCE/../.. 解析仓根，故必须落在 <T>/apt-dir/bin/ 下。
mkdir -p "$T/empty/apt-dir/bin" "$T/empty/apt-dir/checks"; cp "$CA" "$T/empty/apt-dir/bin/apt"
cp "$ROOT/apt-dir/checks/_lib.sh" "$T/empty/apt-dir/checks/" 2>/dev/null || true
: > "$T/empty/apt-dir/checks/registry.yaml"
out="$(cd "$T/empty" && bash apt-dir/bin/apt verify . 2>&1)"; rc=$?
[ "$rc" = 4 ] && case "$out" in *"INCONCLUSIVE"*) ok "P0-2a 空门目录判 INCONCLUSIVE(4)";; *) bad "P0-2a rc=4 但无 INCONCLUSIVE 文本";; esac || bad "P0-2a rc=$rc（期望 4）"

# ---- P0-2b 门崩溃（未知 rc）必须 HAS_FAIL ----
mkdir -p "$T/crash/apt-dir/bin" "$T/crash/apt-dir/checks"; cp "$CA" "$T/crash/apt-dir/bin/apt"
cp "$ROOT/apt-dir/checks/_lib.sh" "$T/crash/apt-dir/checks/" 2>/dev/null || true
printf 'checks:\n- file: 01-crash.sh\n  ids: [X1]\n  level: block\n  desc: 崩溃样本\n' > "$T/crash/apt-dir/checks/registry.yaml"
printf '#!/usr/bin/env bash\nexit 139\n' > "$T/crash/apt-dir/checks/01-crash.sh"
out="$(cd "$T/crash" && bash apt-dir/bin/apt verify . 2>&1)"; rc=$?
[ "$rc" = 1 ] && case "$out" in *"HAS_FAIL"*) ok "P0-2b 门崩溃 rc=139 判 HAS_FAIL(1)";; *) bad "P0-2b rc=1 但无 HAS_FAIL 文本";; esac || bad "P0-2b rc=$rc（期望 1）"

echo "---- $pass passed, $fail failed ----"
[ "$fail" = 0 ]
