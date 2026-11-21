#!/usr/bin/env bash
# A6b 按 harness 加载（共性 + 差异）
# 切片自 check-apdt.sh 322-434（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6b) 按 harness 加载（一份共性 + 每 harness 一份差异） =="
HARNESS_DIR="$REPO/apdt-dir/harness"
HARNESS_MATRIX="$MATRIX_YAML"
if [ -d "$HARNESS_DIR" ]; then
  for f in $(python3 -c '
import os,yaml
d=yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8")).get("harness_docs") or {}
names=[d.get("readme"), d.get("common")] + list(d.get("per_harness") or [])
print(" ".join(n for n in names if n))'); do
    if [ -s "$HARNESS_DIR/$f" ]; then ok "harness 文件 $f"; else bad "harness 文件缺失或为空：$f"; fi
  done
else
  bad "缺 harness 目录：$HARNESS_DIR"
fi
# 危险沙箱只能显式 opt-in，不能成为默认启动条件。
CODEX_CMD="$(bash "$SCRIPT_DIR/harness-matrix.sh" get codex start_cmd 2>/dev/null || true)"
case "$CODEX_CMD" in
  *danger-full-access*) bad "codex 默认启动不得包含 danger-full-access" ;;
  *) ok "codex 默认启动不含 danger-full-access" ;;
esac

# pi 子代理 agent 定义模板（四份 + README）；install-skills.sh 铺到 <target>/.pi/agents/
PI_AG="$HARNESS_DIR/pi-agents"
if [ -d "$PI_AG" ]; then
  for f in README.md apdt-de.md apdt-ae.md apdt-pde.md apdt-reviewer.md; do
    if [ -s "$PI_AG/$f" ]; then ok "pi agent 定义 $f"; else bad "pi agent 定义缺失或为空：$f"; fi
  done
  # 每份定义都必须用白名单形态（inheritSkills: false + skills:），否则「精确注入」退化为「全量继承」
  for f in "$PI_AG"/apdt-*.md; do
    b="$(basename "$f")"
    if grep -q '^inheritSkills: false' "$f" && grep -q '^skills:' "$f"; then ok "pi agent $b 用白名单（inheritSkills: false + skills:）"; else bad "pi agent $b 缺 inheritSkills: false 或 skills:"; fi
  done
else
  bad "缺 pi agent 定义目录：$PI_AG"
fi
# install-skills.sh 必须会把模板铺到 .pi/agents/
if grep -q '\.pi/agents' "$SCRIPT_DIR/install-skills.sh"; then ok "install-skills.sh 铺 .pi/agents"; else bad "install-skills.sh 未铺 .pi/agents"; fi

# harness 名集合：契约 per_harness ↔ 矩阵 key（两处必须一一对应）
declared="$(python3 -c '
import os,yaml
d=yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8")).get("harness_docs") or {}
print(" ".join(sorted(x[:-3] for x in (d.get("per_harness") or []) if x.endswith(".md"))))')"
from_matrix="$(python3 -c '
import sys,yaml
print(" ".join(sorted((yaml.safe_load(open(sys.argv[1],encoding="utf-8")).get("harnesses") or {}).keys())))' "$HARNESS_MATRIX")"
if [ "$declared" = "$from_matrix" ]; then ok "harness 差异文件与矩阵 key 一致（$declared）"; else bad "harness 差异文件与矩阵 key 不一致：契约=[$declared] 矩阵=[$from_matrix]"; fi
# 技能加载不要求 harness 检测；仅适配器自身需要自测。
# 检测脚本自测：六 harness + 未知（未知必须 rc=1，不得沉默默认）
DETECT="$SCRIPT_DIR/harness-detect.sh"
if [ -x "$DETECT" ]; then ok "harness-detect.sh 可执行"; else bad "harness-detect.sh 缺失或不可执行"; fi
detect_case() {
  local argv="$1" want="$2" out rc
  out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" APDT_PANE_ARGV="$argv" APDT_DETECT_NO_PARENT=1 bash "$DETECT" 2>/dev/null)"; rc=$?
  if [ "$out" = "$want" ]; then ok "harness-detect: [$argv] ⇒ $want"; else bad "harness-detect: [$argv] ⇒ [$out]（期望 $want）"; fi
  return 0
}
if [ -x "$DETECT" ]; then
  while IFS= read -r h; do
    [ -n "$h" ] && detect_case "$h" "$h"
  done < <(python3 -c 'import sys,yaml; print("\n".join((yaml.safe_load(open(sys.argv[1],encoding="utf-8")).get("harnesses") or {}).keys()))' "$HARNESS_MATRIX")
  detect_case "node /x/bin/cbc -c" codebuddy
  unknown_out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" APDT_PANE_ARGV="/usr/bin/vim" APDT_DETECT_NO_PARENT=1 bash "$DETECT" 2>/dev/null)"; unknown_rc=$?
  if [ "$unknown_out" = "unknown" ] && [ "$unknown_rc" = 1 ]; then ok "harness-detect: 判不出 ⇒ unknown（rc=1）"; else bad "harness-detect: 判不出时应输出 unknown 且 rc=1（实得 out=$unknown_out rc=$unknown_rc）"; fi
fi
# cbc / codebuddy pane 门铃直发判据（只认目标 pane 的 argv，不读发方 $APDT_HARNESS）
LIB="$SCRIPT_DIR/lib-apdt.sh"
if [ -f "$LIB" ]; then
  cbc_case() {
    local argv="$1" want="$2" rc
    APDT_PANE_ARGV="$argv" bash -c '. "$1"; apdt_pane_is_cbc probe >/dev/null 2>&1' _ "$LIB"; rc=$?
    if [ "$rc" = "$want" ]; then ok "apdt_pane_is_cbc: [$argv] ⇒ rc=$rc"; else bad "apdt_pane_is_cbc: [$argv] ⇒ rc=$rc（期望 $want）"; fi
    return 0
  }
  cbc_case "node /x/bin/cbc -c"                       0
  cbc_case "/x/bin/codebuddy --permission-mode auto" 0
  cbc_case "node /x/bin/pi --approve"                1
  cbc_case "/usr/bin/vim"                            1
else
  bad "缺 lib-apdt.sh，cbc 门铃判据无法自测"
fi
# 收件箱方向矩阵自测（BACKLOG A5）：ops/comms.md 的允许方向表必须由 send-msg.sh 强制，
# 非法方向 rc=2 且不落盘。用 --check-dir，只跑校验、无副作用。
SEND="$SCRIPT_DIR/send-msg.sh"
dir_case() {
  local to="$1" from="$2" want="$3" rc
  bash "$SEND" "$to" "$from" probe /dev/null --check-dir >/dev/null 2>&1; rc=$?
  if [ "$rc" = "$want" ]; then ok "send-msg 方向: $from -> $to ⇒ rc=$rc"; else bad "send-msg 方向: $from -> $to ⇒ rc=$rc（期望 $want）"; fi
  return 0
}
if [ -f "$SEND" ]; then
  # 用户裁定：开发线默认由 SPEC 启动，但 apdt-dir 仍可向 apdt-dm 派单（方向合法）。
  dir_case apdt-dm       apdt-dir         0
  dir_case apdt-am       apdt-dir         0
  dir_case apdt-dir   apdt-dm             0
  dir_case apdt-dir   apdt-am             0
  dir_case apdt-dm       apdt-dm-helper      0
  dir_case apdt-dir   apdt-dir-helper  0
  # 退役的 apdt-dl{n} 不得复活：作为收方或发方都应被拒
  dir_case apdt-dl1      apdt-dir         2
  dir_case apdt-dir   apdt-dl1            2
  dir_case apdt-am       apdt-dm             2
  dir_case apdt-dm       apdt-am             2
  dir_case apdt-tm       apdt-dir            0
  dir_case apdt-dir      apdt-tm             0
  dir_case apdt-tm       apdt-dm             2
  dir_case apdt-dm       apdt-tm             2
  dir_case apdt-dm       apdt-dm             2
else
  bad "缺 send-msg.sh，方向矩阵无法自测"
fi

exit "$fail"
