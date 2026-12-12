#!/usr/bin/env bash
# A5 harness 矩阵完整性
# 切片自 check-apt.sh 218-258（2026-11-21 P1 门拆分；语义未改）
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
c=yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"],encoding="utf-8"))
h=sys.argv[1]
a=((c.get("harness_authorizations") or {}).get(h) or {})
print("yes" if a.get("auto_mode_authorized") is True else "no")
' "$h")"
      scope="$(python3 -c '
import os,sys,yaml
c=yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"],encoding="utf-8"))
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
    # headless（一次性派发）段：2026-12-11 加。此前矩阵新增的 headless 段**零机检**，
    # 写错（args 写成字符串、deny 写成 "false"、bin 填成别的名字）门照样 ALL_PASS，
    # 而它直接决定 scripts/run-behavior-evals.sh 能不能起会话。这里只做结构断言：
    # 恰好 5 行、prompt 传法合法、deny 是 true/false、bin 必须等于
    # billion_context.launchers.<h>（harness 名 ≠ 二进制名正是 0123f88 修的那个 bug：
    # claudecode→claude、pi-coding-agent→pi、opencode2→opencode；只拿「不等于 harness 名」
    # 断言会误伤 codex/hermes 这类恰好同名的）。
    hl="$(bash "$MATRIX" headless "$h" 2>&1)" && hrc=0 || hrc=$?
    hlines="$(printf '%s\n' "$hl" | wc -l | tr -d ' ')"
    if [ "$hrc" != 0 ]; then
      bad "harness $h headless 段不可解析：$(printf '%s' "$hl" | head -n1)"
    elif [ "$hlines" != 5 ]; then
      bad "harness $h headless 输出应为 5 行，实为 $hlines 行"
    else
      hmode="$(printf '%s\n' "$hl" | sed -n 1p)"
      hdeny="$(printf '%s\n' "$hl" | sed -n 3p)"
      hbin="$(printf '%s\n' "$hl" | sed -n 4p)"
      launcher="$(M="$REPO/apt-dir/harness_matrix.yaml" H="$h" python3 -c '
import os,yaml
m=yaml.safe_load(open(os.environ["M"],encoding="utf-8"))
print(((m.get("billion_context") or {}).get("launchers") or {}).get(os.environ["H"]) or "")
' 2>/dev/null || true)"
      case "$hmode" in positional|flag) ;;
        *) bad "harness $h headless.prompt 只认 positional|flag，实为 '$hmode'" ;; esac
      case "$hdeny" in true|false) ;;
        *) bad "harness $h headless.deny 只认 true|false，实为 '$hdeny'" ;; esac
      if [ -z "$hbin" ]; then
        bad "harness $h headless.bin 为空"
      elif [ -n "$launcher" ] && [ "$hbin" != "$launcher" ]; then
        bad "harness $h headless.bin='$hbin' 与 billion_context.launchers.$h='$launcher' 不一致"
      fi
    fi
  done < <(python3 -c 'import sys,yaml; print("\n".join((yaml.safe_load(open(sys.argv[1],encoding="utf-8")).get("harnesses") or {}).keys()))' "$REPO/apt-dir/harness_matrix.yaml")
fi

exit "$fail"
