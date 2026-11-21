#!/usr/bin/env bash
# 22-closure.sh —— 引用闭包预算门（P3，2026-11-21）接入 checks/ 统一入口。
# 实现仍在 apdt-dir/scripts/check-closure.sh（登记在契约 core_scripts），此处只做 OK/FAIL 适配。
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"

echo "== CLOSURE) 引用闭包预算（must-read / on-demand）=="
OUT="$("$SCRIPT_DIR/check-closure.sh" "$ROOT" 2>&1)" || out_rc=$?
out_rc=${out_rc:-0}
echo "$OUT" | while IFS= read -r line; do
  [ -n "$line" ] || continue
  case "$line" in
    OK*)   echo "OK   ${line#OK	}" ;;
    FAIL*) bad "${line#FAIL	}" ;;
    CLOSURE_ALL_PASS) echo "OK   闭包预算全部达标" ;;
    *) : ;;
  esac
done
if [ "$out_rc" != 0 ]; then fail=1; fi
exit "$fail"
