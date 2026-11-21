#!/usr/bin/env bash
# A5 harness 矩阵完整性
# 切片自 check-apdt.sh 218-258（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A5) harness 矩阵完整性 =="
MATRIX="$SCRIPT_DIR/harness-matrix.sh"
if [ ! -x "$MATRIX" ]; then bad "缺 harness-matrix.sh"; else
  while IFS= read -r h; do
    [ -n "$h" ] || continue
    pre="$(bash "$MATRIX" get "$h" slash_prefix 2>/dev/null || true)"
    cmd="$(bash "$MATRIX" get "$h" start_cmd 2>/dev/null || true)"
    dir="$(bash "$MATRIX" get "$h" skills.dir_project 2>/dev/null || true)"
    if [ -n "$pre" ] && [ -n "$cmd" ] && [ -n "$dir" ]; then ok "harness $h（dir=$dir prefix=$pre）"; else bad "harness $h 字段不完整"; fi
    # 启动档可以是自动档，但**必须显式声明**（auto_mode_authorized: true）——
    # 2026-11-17 修：此前机检硬性要求每条 start_cmd 都带自动档参数，等于把
    # 「危险档」定义成合规项；而 team/11-security.md 要求自动档以用户授权为前提，
    # 两者自相矛盾且无人校验授权。现改为：自动档 ⇒ 契约里必须显式登记授权与范围；
    # 未登记 ⇒ FAIL（逼维护者显式表态，而不是默认放开）。
    if printf '%s' "$cmd" | grep -Eq '(^|[ ;])(--dangerously-skip-permissions|--dangerously-bypass-approvals-and-sandbox|--yolo|--auto|--approve|--permission-mode[ =]auto)( |;|$)'; then
      auth="$(python3 -c '
import os,sys,yaml
c=yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"))
h=sys.argv[1]
a=((c.get("harness_authorizations") or {}).get(h) or {})
print("yes" if a.get("auto_mode_authorized") is True else "no")
' "$h")"
      scope="$(python3 -c '
import os,sys,yaml
c=yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"))
h=sys.argv[1]
a=((c.get("harness_authorizations") or {}).get(h) or {})
print((a.get("scope") or "").strip().replace("\n"," "))
' "$h")"
      if [ "$auth" = "yes" ] && [ -n "$scope" ]; then
        ok "harness $h 自动档已登记授权（范围：$scope）"
      else
        bad "harness $h 启动命令带自动档但契约未登记 auto_mode_authorized + scope（见 team/11-security.md 第 3 节）"
      fi
    else
      ok "harness $h 启动命令为非自动档（无需登记授权）"
    fi
  done < <(python3 -c 'import sys,yaml; print("\n".join((yaml.safe_load(open(sys.argv[1],encoding="utf-8")).get("harnesses") or {}).keys()))' "$REPO/apdt-dir/harness_matrix.yaml")
fi

exit "$fail"
