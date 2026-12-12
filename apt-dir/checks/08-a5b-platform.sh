#!/usr/bin/env bash
# A5b 运行平台矩阵完整性
# 切片自 check-apt.sh 259-304（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A5b) harness 运行平台矩阵完整性（runtimes: / ades:，成员带 kind） =="
PLAT="$(bash "$MATRIX" platform-list 2>/dev/null || true)"
if [ -z "$PLAT" ]; then
  bad "platform-list 无输出（矩阵缺 runtimes: / ades: 段）"
else
  while IFS=$'\t' read -r path kind; do
    [ -n "$path" ] || continue
    sec="${path%%/*}"
    case "$sec:$kind" in
      runtimes:pane-runtime|ades:ade) ok "运行平台成员 $path（kind=$kind）" ;;
      *) bad "运行平台成员 $path 的 kind=$kind 与段 $sec 不符" ;;
    esac
  done <<< "$PLAT"
  for sec in runtimes ades; do
    if printf '%s\n' "$PLAT" | grep -q "^$sec/"; then ok "运行平台段 $sec 非空"; else bad "运行平台段 $sec 缺成员"; fi
  done
fi
# 两轴分离：运行平台成员不得混进 harnesses 的 list
for p in herdr orca; do
  if bash "$MATRIX" list | grep -qx "$p"; then bad "运行平台成员 $p 混入 harnesses 列表"; else ok "运行平台成员 $p 未混入 harnesses"; fi
done
# 两平台都必须是已启用状态（不得被标成 disabled 而实际仍有文档/脚本宣称可用）
for p in herdr orca; do
  st="$(bash "$MATRIX" get "runtimes.$p" status 2>/dev/null || bash "$MATRIX" get "ades.$p" status 2>/dev/null || true)"
  if [ "$st" = "active" ]; then ok "运行平台 $p status=active"; else bad "运行平台 $p status 应为 active（实得 [$st]）"; fi
done
# 运行平台适配文档（platform_docs）存在性
while IFS= read -r f; do
  [ -n "$f" ] || continue
  if [ -s "$REPO/apt-dir/harness/$f" ]; then ok "运行平台适配文档 $f"; else bad "运行平台适配文档缺失或为空：$f"; fi
done < <(python3 -c 'import os,yaml;[print(x) for x in (yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"],encoding="utf-8")).get("platform_docs") or [])]')
# runtime-detect.sh 自测：运行平台判定与 harness 判定正交，unknown 必须 fail-closed
RDETECT="$SCRIPT_DIR/runtime-detect.sh"
if [ -x "$RDETECT" ]; then ok "runtime-detect.sh 可执行"; else bad "runtime-detect.sh 缺失或不可执行"; fi
if [ -x "$RDETECT" ]; then
  rd_case() {
    local var="$1" val="$2" want="$3" wrc="$4" out rc
    out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" "$var=$val" bash "$RDETECT" 2>/dev/null)"; rc=$?
    if [ "$out" = "$want" ] && [ "$rc" = "$wrc" ]; then ok "runtime-detect: $var=$val ⇒ $want（rc=$rc）"; else bad "runtime-detect: $var=$val ⇒ [$out] rc=$rc（期望 $want / $wrc）"; fi
    return 0
  }
  rd_case HERDR_PANE_ID      1-1    herdr  0
  rd_case ORCA_TERMINAL_HANDLE t-1  orca   0
  rd_case APT_PLATFORM       bogus  ""     2
  none_out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" bash "$RDETECT" 2>/dev/null)"; none_rc=$?
  if [ "$none_out" = "none" ] && [ "$none_rc" = 0 ]; then ok "runtime-detect: 无运行平台标记 ⇒ none（rc=0）"; else bad "runtime-detect: 无运行平台标记应输出 none 且 rc=0（实得 out=$none_out rc=$none_rc）"; fi
  conf_out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" HERDR_PANE_ID=1-1 ORCA_TERMINAL_HANDLE=t-1 bash "$RDETECT" 2>/dev/null)"; conf_rc=$?
  if [ "$conf_out" = "unknown" ] && [ "$conf_rc" = 1 ]; then ok "runtime-detect: 双命中 ⇒ unknown（rc=1，fail-closed）"; else bad "runtime-detect: 双命中应输出 unknown 且 rc=1（实得 out=$conf_out rc=$conf_rc）"; fi
fi

exit "$fail"
