#!/usr/bin/env bash
# A5 harness 矩阵完整性
# 切片自 check-apt.sh 218-258（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A5) harness 矩阵完整性 =="
MATRIX="$SCRIPT_DIR/harness-matrix.sh"
if [ ! -x "$MATRIX" ]; then bad "缺 harness-matrix.sh"; else
  # 2026-12-16 提速：矩阵字段 / 授权 / launcher 一次 python 解析（原先每家 harness
  # 起 3 次 get + 1 次授权 + 1 次 launcher + 1 次 headless，6 家 ≈ 6.5s）。
  # headless 类型校验与文案内联在同一 python 里（与 harness-matrix.sh headless 同判据），
  # 每家不再起 bash+python 两个子进程。
  MX="${APT_HARNESS_MATRIX:-$MATRIX_YAML}"
  if ! A5_ROWS="$(M="$MX" python3 - <<'PYA5'
import os, yaml
m = yaml.safe_load(open(os.environ["M"], encoding="utf-8")) or {}
harnesses = m.get("harnesses") or {}
c = {}
try:
    c = yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"], encoding="utf-8")) or {}
except Exception:
    pass
launchers = ((m.get("billion_context") or {}).get("launchers") or {})
auths = (c.get("harness_authorizations") or {})

def field(node, path):
    for key in path.split("."):
        if not isinstance(node, dict) or key not in node:
            return ""
        node = node[key]
    if node is None:
        return ""
    if isinstance(node, bool):
        return "true" if node else "false"
    return str(node)

def clean(v):
    return str(v).replace("\x1f", " ").replace("\x1e", " ")

for h, node in harnesses.items():
    if not isinstance(node, dict):
        node = {}
    a = auths.get(h) or {}
    auth = "yes" if a.get("auto_mode_authorized") is True else "no"
    scope = (a.get("scope") or "").strip().replace("\n", " ")
    launcher = launchers.get(h) or ""
    if not isinstance(launcher, str):
        launcher = str(launcher)
    # headless 校验与 harness-matrix.sh headless 同逻辑（原先每家再起 1 bash + 1 python）。
    import shlex
    hl = node.get("headless")
    herr = ""
    hmode = hpf = hdeny = hbin = hargs = ""
    if not isinstance(hl, dict):
        herr = "harness-matrix: harness %s 缺 headless 段（非交互派发口径）" % h
    else:
        bin_ = hl.get("bin")
        if not bin_:
            herr = "harness-matrix: harness %s 的 headless.bin 为空" % h
        else:
            mode = hl.get("prompt") or "positional"
            pf = hl.get("prompt_flag") or ""
            if mode not in ("positional", "flag"):
                herr = "harness-matrix: harness %s 的 headless.prompt 只支持 positional|flag，现为 %r" % (h, mode)
            elif mode == "flag" and not pf:
                herr = "harness-matrix: harness %s 用 prompt: flag 但缺 prompt_flag" % h
            elif not isinstance(hl.get("args", []), list):
                herr = ("harness-matrix: harness %s 的 headless.args 必须是列表，现为 %s"
                        % (h, type(hl.get("args")).__name__))
            elif "deny" in hl and not isinstance(hl.get("deny"), bool):
                herr = ("harness-matrix: harness %s 的 headless.deny 必须是 true/false，现为 %r"
                        % (h, hl.get("deny")))
            else:
                for a in (hl.get("args") or []):
                    if not isinstance(a, str):
                        herr = ("harness-matrix: harness %s 的 headless.args 元素必须是字符串，现为 %r"
                                % (h, a))
                        break
                    if "\n" in a:
                        herr = ("harness-matrix: harness %s 的 headless.args 元素不得含换行（会破坏 5 行输出契约）：%r"
                                % (h, a))
                        break
                if not herr and isinstance(bin_, str) and "\n" in bin_:
                    herr = "harness-matrix: harness %s 的 headless.bin 不得含换行" % h
                if not herr and mode == "flag" and "\n" in pf:
                    herr = "harness-matrix: harness %s 的 headless.prompt_flag 不得含换行" % h
                if not herr:
                    hmode = mode
                    hpf = pf
                    hdeny = "true" if bool(hl.get("deny")) else "false"
                    hbin = bin_
                    hargs = " ".join(shlex.quote(str(x)) for x in (hl.get("args") or []))
    vals = [
        clean(h),
        clean(field(node, "slash_prefix")),
        clean(field(node, "start_cmd")),
        clean(field(node, "skills.dir_project")),
        clean(auth),
        clean(scope),
        clean(launcher),
        clean(hmode),
        clean(hpf),
        clean(hdeny),
        clean(hbin),
        clean(hargs),
        clean(herr),
    ]
    print("\x1f".join(vals) + "\x1e", end="")
PYA5
)"; then bad "harness 矩阵不可解析：$MX"; A5_ROWS=""; fi
  while IFS= read -r -d $'\x1e' row || [ -n "$row" ]; do
    [ -n "$row" ] || continue
    h="${row%%$'\x1f'*}"; rest="${row#*$'\x1f'}"
    pre="${rest%%$'\x1f'*}"; rest="${rest#*$'\x1f'}"
    cmd="${rest%%$'\x1f'*}"; rest="${rest#*$'\x1f'}"
    dir="${rest%%$'\x1f'*}"; rest="${rest#*$'\x1f'}"
    auth="${rest%%$'\x1f'*}"; rest="${rest#*$'\x1f'}"
    scope="${rest%%$'\x1f'*}"; rest="${rest#*$'\x1f'}"
    launcher="${rest%%$'\x1f'*}"; rest="${rest#*$'\x1f'}"
    hmode="${rest%%$'\x1f'*}"; rest="${rest#*$'\x1f'}"
    hpf="${rest%%$'\x1f'*}"; rest="${rest#*$'\x1f'}"
    hdeny="${rest%%$'\x1f'*}"; rest="${rest#*$'\x1f'}"
    hbin="${rest%%$'\x1f'*}"; rest="${rest#*$'\x1f'}"
    hargs="${rest%%$'\x1f'*}"; rest="${rest#*$'\x1f'}"
    herr="${rest}"
    if [ -n "$pre" ] && [ -n "$cmd" ] && [ -n "$dir" ]; then ok "harness $h（dir=$dir prefix=$pre）"; else bad "harness $h 字段不完整"; fi
    # 启动档可以是自动档，但**必须显式声明**（auto_mode_authorized: true）——
    # 2026-11-17 修：此前机检硬性要求每条 start_cmd 都带自动档参数，等于把
    # 「危险档」定义成合规项；而 team/11-security.md 要求自动档以用户授权为前提，
    # 两者自相矛盾且无人校验授权。现改为：自动档 ⇒ 契约里必须显式登记授权与范围；
    # 未登记 ⇒ FAIL（逼维护者显式表态，而不是默认放开）。
    if printf '%s' "$cmd" | grep -Eq '(^|[ ;])(--dangerously-skip-permissions|--dangerously-bypass-approvals-and-sandbox|--yolo|--auto|--approve|--permission-mode[ =]auto)( |;|$)'; then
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
    if [ -n "$herr" ]; then
      bad "harness $h headless 段不可解析：$(printf '%s' "$herr" | head -n1)"
    else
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
  done < <(printf '%s' "$A5_ROWS")
fi

exit "$fail"
