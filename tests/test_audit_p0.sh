#!/usr/bin/env bash
# test_audit_p0.sh —— 审计 P0-2 回归自证（06R 删除 review-gate.sh 后收窄）：
#   apt verify（唯一门调度入口）：空检查目录必须 INCONCLUSIVE(4)；
#   门崩溃（未知 rc）必须 HAS_FAIL(1)。
# 为什么需要：这两条都是「零证据也得绿」的通道 —— 只靠人记得别用，不算门禁。
# 2026-12-12 W3 入口收敛：调度实现从 checks/check-all.sh 并入 apt-dir/bin/apt，
# 本套件改为把 bin/apt 拷进临时仓的 apt-dir/bin/ 下跑（它按自身位置解析 checks/）。
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
ROOT="$(cd -P "$HERE/.." && pwd -P)"
CA="$ROOT/apt-dir/bin/apt"
[ -f "$CA" ] || { echo "缺脚本"; exit 1; }

pass=0; fail=0
ok()  { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad() { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
echo 'x=1' > "$T/proj.py"; mkdir -p "$T/proj"; echo 'x=1' > "$T/proj/a.py"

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
