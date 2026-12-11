#!/usr/bin/env bash
# 矩阵 headless（一次性派发）段的回归锁 —— 2026-12-11 加。
#
# 为什么需要：headless 段直接决定 scripts/run-behavior-evals.sh 能不能起会话，
# 但 0123f88 加它时**没有任何机检**（A5 只校验 slash_prefix/start_cmd/skills.dir_project）。
# 对抗性评审实测过三种静默错值都能让门保持 ALL_PASS：
#   ① `args: "--permission-mode auto"` 写成字符串 ⇒ 逐字符迭代成 `- - p e r m …`，rc=0；
#   ② `deny: "false"` ⇒ `bool("false") is True`，让该 harness 去跑「de 不得 push」红线；
#   ③ args 元素含换行 ⇒ 破坏「恰好 5 行」契约，调用方 sed -n 5p 只拿到前半。
# 本测试用注入矩阵（APT_HARNESS_MATRIX）逐条验 fail-fast，并锁住真矩阵的六家结构。
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
REPO="$(cd -P "$HERE/.." && pwd -P)"
MATRIX="$REPO/apt-dir/scripts/harness-matrix.sh"
MX="$REPO/apt-dir/harness_matrix.yaml"
pass=0; fail=0
ok()   { pass=$((pass+1)); printf 'ok   %s\n' "$*"; }
bad()  { fail=$((fail+1)); printf 'FAIL %s\n' "$*"; }
TMP="$(mktemp -d "${TMPDIR:-/tmp}/apt-headless.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# ① 真矩阵：每家 harness 的 headless 都必须是 5 行、结构合法、bin 与 billion_context.launchers 一致。
while IFS= read -r h; do
  [ -n "$h" ] || continue
  if ! out="$(bash "$MATRIX" headless "$h" 2>&1)"; then
    bad "$h headless 解析失败：$(printf '%s' "$out" | head -n1)"; continue
  fi
  n="$(printf '%s\n' "$out" | wc -l | tr -d ' ')"
  [ "$n" = 5 ] || { bad "$h headless 输出应为 5 行，实为 $n 行"; continue; }
  mode="$(printf '%s\n' "$out" | sed -n 1p)"
  flag="$(printf '%s\n' "$out" | sed -n 2p)"
  deny="$(printf '%s\n' "$out" | sed -n 3p)"
  bin="$(printf '%s\n' "$out" | sed -n 4p)"
  args="$(printf '%s\n' "$out" | sed -n 5p)"
  case "$mode" in positional|flag) ok "$h prompt=$mode" ;; *) bad "$h prompt 值非法：$mode" ;; esac
  case "$deny" in true|false) ok "$h deny=$deny" ;; *) bad "$h deny 只认 true|false，实为 $deny" ;; esac
  [ -n "$bin" ] || bad "$h headless.bin 为空"
  # harness 名 ≠ 二进制名（claudecode→claude、pi-coding-agent→pi、opencode2→opencode）：
  # 用 billion_context.launchers 作参照，比「不等于 harness 名」精确（codex/hermes 恰好同名）。
  want="$(M="$MX" H="$h" python3 -c '
import os,yaml
m=yaml.safe_load(open(os.environ["M"],encoding="utf-8"))
print(((m.get("billion_context") or {}).get("launchers") or {}).get(os.environ["H"]) or "")
')"
  if [ -n "$want" ] && [ "$bin" != "$want" ]; then
    bad "$h headless.bin='$bin' 与 launchers.$h='$want' 不一致"
  else
    ok "$h bin=$bin"
  fi
  case "$mode" in
    flag) [ -n "$flag" ] && ok "$h prompt_flag=$flag" || bad "$h prompt=flag 但 prompt_flag 为空" ;;
    positional) [ -z "$flag" ] || bad "$h prompt=positional 但 prompt_flag 非空（$flag）" ;;
  esac
  [ -n "$args" ] || bad "$h headless.args 为空（一次性派发至少要有子命令/权限档）"
done < <(bash "$MATRIX" list)

# ② 注入矩阵的负控：三种静默错值必须 rc≠0 且带可读原因。
mk() { # mk <name> <python 改写表达式>
  local f="$TMP/$1.yaml"
  cp "$MX" "$f"
  M="$f" EXPR="$2" python3 -c '
import os, yaml
p = os.environ["M"]
d = yaml.safe_load(open(p, encoding="utf-8"))
exec(os.environ["EXPR"])
yaml.safe_dump(d, open(p, "w", encoding="utf-8"), allow_unicode=True, sort_keys=False)
'
  printf '%s' "$f"
}
expect_rc_nonzero() { # expect_rc_nonzero <矩阵路径> <harness> <说明> <期望原因片段>
  local rc out
  out="$(APT_HARNESS_MATRIX="$1" bash "$MATRIX" headless "$2" 2>&1)" && rc=0 || rc=$?
  if [ "$rc" = 0 ]; then
    bad "$3：应当失败却 rc=0（输出 $(printf '%s' "$out" | tr '\n' '|')）"
  elif ! printf '%s' "$out" | grep -q -- "$4"; then
    bad "$3：原因里没有「$4」（实为 $out）"
  else
    ok "$3 ⇒ $out"
  fi
}
f="$(mk strargs 'd["harnesses"]["claudecode"]["headless"]["args"] = "--permission-mode bypassPermissions"')"
expect_rc_nonzero "$f" claudecode "args 写成字符串" "必须是列表"
f="$(mk strdeny 'd["harnesses"]["codex"]["headless"]["deny"] = "false"')"
expect_rc_nonzero "$f" codex "deny 写成字符串" "必须是 true/false"
f="$(mk nlargs 'd["harnesses"]["pi-coding-agent"]["headless"]["args"] = ["--approve", "a\nb"]')"
expect_rc_nonzero "$f" pi-coding-agent "args 元素含换行" "不得含换行"
f="$(mk noheadless 'd["harnesses"]["opencode2"].pop("headless")')"
expect_rc_nonzero "$f" opencode2 "缺 headless 段" "缺 headless 段"
f="$(mk badmode 'd["harnesses"]["hermes"]["headless"]["prompt"] = "argv"')"
expect_rc_nonzero "$f" hermes "prompt 取值非法" "positional|flag"
f="$(mk noflag 'd["harnesses"]["hermes"]["headless"]["prompt_flag"] = None')"
expect_rc_nonzero "$f" hermes "prompt=flag 却缺 prompt_flag" "缺 prompt_flag"

# ③ 未知 harness 必须失败（别退化成「拿名字当命令」）。
if APT_HARNESS_MATRIX="$MX" bash "$MATRIX" headless nosuchharness >/dev/null 2>&1; then
  bad "未知 harness 应失败却 rc=0"
else
  ok "未知 harness ⇒ rc≠0"
fi

# ④ 派生契约：真矩阵里声明 headless.deny=true 的家，契约必须有对应的命令 deny 模板
#    （否则「有执行者」是空口号）；本文档同一 5 行输出的第 3 行就是声明口。
python3 - "$MX" "$REPO/apt-dir/apt_contract.yaml" <<'PY' || fail=$((fail+1))
import sys, yaml
mx = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
c = yaml.safe_load(open(sys.argv[2], encoding="utf-8"))
tpls = c.get("harness_deny_map") or {}
bad = []
for h, n in (mx.get("harnesses") or {}).items():
    hl = n.get("headless") or {}
    if hl.get("deny") is True and not tpls.get(h):
        bad.append("%s 声明 headless.deny=true 但 harness_deny_map 无模板" % h)
    if hl.get("deny") is False and tpls.get(h):
        bad.append("%s 声明 headless.deny=false 但 harness_deny_map 有模板（口径不一致）" % h)
if bad:
    print("FAIL " + "；".join(bad)); raise SystemExit(1)
print("ok   headless.deny 与 harness_deny_map 口径一致")
PY

echo
echo "--- $pass passed, $fail failed ---"
[ "$fail" = 0 ]
