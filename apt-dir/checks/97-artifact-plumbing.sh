#!/usr/bin/env bash
# artifact-plumbing 模块：CLOSURE 一项门物理合并（W3）。
# 每段包函数、段内判据一律用 return；_lib.sh 只在模块头 source 一次。
source "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"
echo

closure_check() {
# 22-closure.sh —— 引用闭包预算门（P3，2026-11-21）接入 checks/ 统一入口。
# 实现仍在 apt-dir/scripts/check-closure.sh（登记在契约 core_scripts），此处只做 OK/FAIL 适配。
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
return "$fail"
}


if ! closure_check; then fail=1; fi

exit "$fail"
