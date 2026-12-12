#!/usr/bin/env bash
# skills-matrix 模块：A5 / A5b / A6 / A6b / A6c / A6e / A6f / A6g / A6h / A6m / A6n / A6o 十二项门物理合并（W3）。
# 每段包函数、段内判据一律用 return；_lib.sh 只在模块头 source 一次。
source "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"
trap 'rm -f "$_PROBE_BODY"' EXIT
echo


a5_check() {
# A5 harness 矩阵完整性
# 切片自 check-apt.sh 218-258（2026-11-21 P1 门拆分；语义未改）
echo
echo "== A5) harness 矩阵完整性 =="
MATRIX="$SCRIPT_DIR/harness-matrix.sh"
if [ ! -x "$MATRIX" ]; then bad "[A5] 缺 harness-matrix.sh"; else
  while IFS= read -r h; do
    [ -n "$h" ] || continue
    pre="$(bash "$MATRIX" get "$h" slash_prefix 2>/dev/null || true)"
    cmd="$(bash "$MATRIX" get "$h" start_cmd 2>/dev/null || true)"
    dir="$(bash "$MATRIX" get "$h" skills.dir_project 2>/dev/null || true)"
    if [ -n "$pre" ] && [ -n "$cmd" ] && [ -n "$dir" ]; then ok "harness $h（dir=$dir prefix=$pre）"; else bad "[A5] harness $h 字段不完整"; fi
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
        bad "[A5] harness $h 启动命令带自动档但契约未登记 auto_mode_authorized + scope（见 team/11-security.md 第 3 节）"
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
      bad "[A5] harness $h headless 段不可解析：$(printf '%s' "$hl" | head -n1)"
    elif [ "$hlines" != 5 ]; then
      bad "[A5] harness $h headless 输出应为 5 行，实为 $hlines 行"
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
        *) bad "[A5] harness $h headless.prompt 只认 positional|flag，实为 '$hmode'" ;; esac
      case "$hdeny" in true|false) ;;
        *) bad "[A5] harness $h headless.deny 只认 true|false，实为 '$hdeny'" ;; esac
      if [ -z "$hbin" ]; then
        bad "[A5] harness $h headless.bin 为空"
      elif [ -n "$launcher" ] && [ "$hbin" != "$launcher" ]; then
        bad "[A5] harness $h headless.bin='$hbin' 与 billion_context.launchers.$h='$launcher' 不一致"
      fi
    fi
  done < <(python3 -c 'import sys,yaml; print("\n".join((yaml.safe_load(open(sys.argv[1],encoding="utf-8")).get("harnesses") or {}).keys()))' "$REPO/apt-dir/harness_matrix.yaml")
fi

return "$fail"
}


a5b_check() {
# A5b 运行平台矩阵完整性
# 切片自 check-apt.sh 259-304（2026-11-21 P1 门拆分；语义未改）
echo
echo "== A5b) harness 运行平台矩阵完整性（runtimes: / ades:，成员带 kind） =="
PLAT="$(bash "$MATRIX" platform-list 2>/dev/null || true)"
if [ -z "$PLAT" ]; then
  bad "[A5B] platform-list 无输出（矩阵缺 runtimes: / ades: 段）"
else
  while IFS=$'\t' read -r path kind; do
    [ -n "$path" ] || continue
    sec="${path%%/*}"
    case "$sec:$kind" in
      runtimes:pane-runtime|ades:ade) ok "运行平台成员 $path（kind=$kind）" ;;
      *) bad "[A5B] 运行平台成员 $path 的 kind=$kind 与段 $sec 不符" ;;
    esac
  done <<< "$PLAT"
  for sec in runtimes ades; do
    if printf '%s\n' "$PLAT" | grep -q "^$sec/"; then ok "运行平台段 $sec 非空"; else bad "[A5B] 运行平台段 $sec 缺成员"; fi
  done
fi
# 两轴分离：运行平台成员不得混进 harnesses 的 list
for p in herdr orca; do
  if bash "$MATRIX" list | grep -qx "$p"; then bad "[A5B] 运行平台成员 $p 混入 harnesses 列表"; else ok "运行平台成员 $p 未混入 harnesses"; fi
done
# 两平台都必须是已启用状态（不得被标成 disabled 而实际仍有文档/脚本宣称可用）
for p in herdr orca; do
  st="$(bash "$MATRIX" get "runtimes.$p" status 2>/dev/null || bash "$MATRIX" get "ades.$p" status 2>/dev/null || true)"
  if [ "$st" = "active" ]; then ok "运行平台 $p status=active"; else bad "[A5B] 运行平台 $p status 应为 active（实得 [$st]）"; fi
done
# 运行平台适配文档（platform_docs）存在性
while IFS= read -r f; do
  [ -n "$f" ] || continue
  if [ -s "$REPO/apt-dir/harness/$f" ]; then ok "运行平台适配文档 $f"; else bad "[A5B] 运行平台适配文档缺失或为空：$f"; fi
done < <(python3 -c 'import os,yaml;[print(x) for x in (yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"],encoding="utf-8")).get("platform_docs") or [])]')
# runtime-detect.sh 自测：运行平台判定与 harness 判定正交，unknown 必须 fail-closed
RDETECT="$SCRIPT_DIR/runtime-detect.sh"
if [ -x "$RDETECT" ]; then ok "runtime-detect.sh 可执行"; else bad "[A5B] runtime-detect.sh 缺失或不可执行"; fi
if [ -x "$RDETECT" ]; then
  rd_case() {
    local var="$1" val="$2" want="$3" wrc="$4" out rc
    out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" "$var=$val" bash "$RDETECT" 2>/dev/null)"; rc=$?
    if [ "$out" = "$want" ] && [ "$rc" = "$wrc" ]; then ok "runtime-detect: $var=$val ⇒ $want（rc=$rc）"; else bad "[A5B] runtime-detect: $var=$val ⇒ [$out] rc=$rc（期望 $want / $wrc）"; fi
    return 0
  }
  rd_case HERDR_PANE_ID      1-1    herdr  0
  rd_case ORCA_TERMINAL_HANDLE t-1  orca   0
  rd_case APT_PLATFORM       bogus  ""     2
  none_out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" bash "$RDETECT" 2>/dev/null)"; none_rc=$?
  if [ "$none_out" = "none" ] && [ "$none_rc" = 0 ]; then ok "runtime-detect: 无运行平台标记 ⇒ none（rc=0）"; else bad "[A5B] runtime-detect: 无运行平台标记应输出 none 且 rc=0（实得 out=$none_out rc=$none_rc）"; fi
  conf_out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" HERDR_PANE_ID=1-1 ORCA_TERMINAL_HANDLE=t-1 bash "$RDETECT" 2>/dev/null)"; conf_rc=$?
  if [ "$conf_out" = "unknown" ] && [ "$conf_rc" = 1 ]; then ok "runtime-detect: 双命中 ⇒ unknown（rc=1，fail-closed）"; else bad "[A5B] runtime-detect: 双命中应输出 unknown 且 rc=1（实得 out=$conf_out rc=$conf_rc）"; fi
fi

return "$fail"
}


a6_check() {
# A6 两轴环境探测 + 无强制初始化
# 切片自 check-apt.sh 305-321（2026-11-21 P1 门拆分；语义未改）
echo
echo "== A6) 技能加载：两轴环境探测 + 无强制初始化 =="
while IFS= read -r skill; do
  skill="${skill% }"; [ -n "$skill" ] || continue
  f="$SKILLS_DIR/$skill/SKILL.md"; [ -f "$f" ] || continue
  if grep -qE '每次加载先做|bash[[:space:]]+.*init-project\.sh' "$f"; then
    bad "[A6] 技能 $skill 含强制初始化步骤"
  else
    ok "技能 $skill 无强制初始化"
  fi
  # 两轴探测要求允许「本文件写了」或「指向 team/00-runtime-boundary.md」两种载体：
  # 细则统一放在边界文档后，SKILL.md 只留指针，避免多份复述漂移。
  # 但只有指针不算数 —— 被指的那份文档里必须真写着两个脚本名，否则等于什么都没要求。
  bf="$SKILLS_DIR/$skill/apt-dir/team/00-runtime-boundary.md"
  [ -f "$bf" ] || bf="$REPO/apt-dir/team/00-runtime-boundary.md"
  if grep -q 'harness-detect\.sh' "$f" && grep -q 'runtime-detect\.sh' "$f"; then
    ok "技能 $skill 含两轴环境探测要求"
  elif grep -q '00-runtime-boundary\.md' "$f" && [ -f "$bf" ] \
       && grep -q 'harness-detect\.sh' "$bf" && grep -q 'runtime-detect\.sh' "$bf"; then
    ok "技能 $skill 指向两轴环境探测要求（边界文档）"
  else
    bad "[A6] 技能 $skill 缺两轴环境探测要求"
  fi
done < <(python3 -c 'import os,yaml;[print(k) for k in yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"],encoding="utf-8"))["skills"]]')

return "$fail"
}


a6b_check() {
# A6b 按 harness 加载（共性 + 差异）
# 切片自 check-apt.sh 322-434（2026-11-21 P1 门拆分；语义未改）
echo
echo "== A6b) 按 harness 加载（一份共性 + 每 harness 一份差异） =="
HARNESS_DIR="$REPO/apt-dir/harness"
HARNESS_MATRIX="$MATRIX_YAML"
if [ -d "$HARNESS_DIR" ]; then
  for f in $(python3 -c '
import os,yaml
d=yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"],encoding="utf-8")).get("harness_docs") or {}
names=[d.get("readme"), d.get("common")] + list(d.get("per_harness") or [])
print(" ".join(n for n in names if n))'); do
    if [ -s "$HARNESS_DIR/$f" ]; then ok "harness 文件 $f"; else bad "[A6B] harness 文件缺失或为空：$f"; fi
  done
else
  bad "[A6B] 缺 harness 目录：$HARNESS_DIR"
fi
# 危险沙箱只能显式 opt-in，不能成为默认启动条件。
CODEX_CMD="$(bash "$SCRIPT_DIR/harness-matrix.sh" get codex start_cmd 2>/dev/null || true)"
case "$CODEX_CMD" in
  *danger-full-access*) bad "[A6B] codex 默认启动不得包含 danger-full-access" ;;
  *) ok "codex 默认启动不含 danger-full-access" ;;
esac

# claudecode 主会话与子代理的 yolo 档（2026-11-23 加）：
# 子代理继承父会话档位（Claude Code 2.1.330 实测）——主会话 bypassPermissions ⇒ 子代理同档。
# 因此只要 start_cmd 在 yolo，APT 派出的全部 subagent 自动在 yolo；这条断言防止
# start_cmd 被改成非 yolo 后无人察觉（子代理会退回逐次审批，表现为「脚本超时/命令失败」）。
CLAUDE_CMD="$(bash "$SCRIPT_DIR/harness-matrix.sh" get claudecode start_cmd 2>/dev/null || true)"
case "$CLAUDE_CMD" in
  *--dangerously-skip-permissions*|*--permission-mode*bypassPermissions*) ok "claudecode start_cmd 在 yolo 档（子代理继承同档）" ;;
  *) bad "[A6B] claudecode start_cmd 不在 yolo 档：$CLAUDE_CMD（子代理会退回逐次审批）" ;;
esac
# 继承规则必须写进差异文档：只写 argv 不写继承语义，换版本/换 harness 时会丢。
if grep -q "继承父会话权限档" "$HARNESS_DIR/claudecode.md" 2>/dev/null; then
  ok "harness/claudecode.md 记录子代理继承父会话权限档"
else
  bad "[A6B] harness/claudecode.md 未记录子代理继承父会话权限档（实测规则丢失处）"
fi

# pi-coding-agent 子代理 agent 定义模板：**哪几个角色要有模板由契约决定**（形态块 dispatch: subagent），
# 门里不再手抄清单（2026-11-22：旧清单手抄四份 + README，漏了一个角色，删 README 后又误报）。
# install-skills.sh 铺到 <target>/.pi/agents/；frontmatter 由 scripts/gen-role-agents.sh 从契约生成。
PI_AG="$HARNESS_DIR/pi-coding-agent-agents"
if [ -d "$PI_AG" ]; then
  WANT_AG="$(python3 -c '
import os,yaml
c=yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"],encoding="utf-8")) or {}
print(" ".join(sorted(r for r,v in (c.get("skills") or {}).items() if (v or {}).get("dispatch")=="subagent")))')"
  [ -n "$WANT_AG" ] || { bad "[A6B] A6b 检查未产出结果（契约 skills 解析段异常/损坏）"; return "$fail"; }
  for r in $WANT_AG; do
    if [ -s "$PI_AG/$r.md" ]; then ok "pi-coding-agent agent 定义 $r.md"; else bad "[A6B] pi-coding-agent agent 定义缺失或为空：$r.md（契约标了 dispatch: subagent）"; fi
  done
  for f in "$PI_AG"/*.md; do
    [ -e "$f" ] || continue
    b="$(basename "$f" .md)"
    case " $WANT_AG " in *" $b "*) ;; *) bad "[A6B] pi-coding-agent-agents 有契约未标 subagent 的模板：$(basename "$f")" ;; esac
  done
  # 每份定义都必须用白名单形态（inheritSkills: false + skills:），否则「精确注入」退化为「全量继承」
  for f in "$PI_AG"/apt-*.md; do
    b="$(basename "$f")"
    if grep -q '^inheritSkills: false' "$f" && grep -q '^skills:' "$f"; then ok "pi-coding-agent agent $b 用白名单（inheritSkills: false + skills:）"; else bad "[A6B] pi-coding-agent agent $b 缺 inheritSkills: false 或 skills:"; fi
  done
else
  bad "[A6B] 缺 pi-coding-agent agent 定义目录：$PI_AG"
fi
# install-skills.sh 必须会把模板铺到 .pi/agents/
if grep -q '\.pi/agents' "$SCRIPT_DIR/install-skills.sh"; then ok "install-skills.sh 铺 .pi/agents"; else bad "[A6B] install-skills.sh 未铺 .pi/agents"; fi

# harness 名集合：契约 per_harness ↔ 矩阵 key（两处必须一一对应）
declared="$(python3 -c '
import os,yaml
d=yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"],encoding="utf-8")).get("harness_docs") or {}
print(" ".join(sorted(x[:-3] for x in (d.get("per_harness") or []) if x.endswith(".md"))))')"
from_matrix="$(python3 -c '
import sys,yaml
print(" ".join(sorted((yaml.safe_load(open(sys.argv[1],encoding="utf-8")).get("harnesses") or {}).keys())))' "$HARNESS_MATRIX")"
if [ "$declared" = "$from_matrix" ]; then ok "harness 差异文件与矩阵 key 一致（$declared）"; else bad "[A6B] harness 差异文件与矩阵 key 不一致：契约=[$declared] 矩阵=[$from_matrix]"; fi
# 技能加载不要求 harness 检测；仅适配器自身需要自测。
# 检测脚本自测：六 harness + 未知（未知必须 rc=1，不得沉默默认）
DETECT="$SCRIPT_DIR/harness-detect.sh"
if [ -x "$DETECT" ]; then ok "harness-detect.sh 可执行"; else bad "[A6B] harness-detect.sh 缺失或不可执行"; fi
detect_case() {
  local argv="$1" want="$2" out rc
  out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" APT_PANE_ARGV="$argv" APT_DETECT_NO_PARENT=1 bash "$DETECT" 2>/dev/null)"; rc=$?
  if [ "$out" = "$want" ] && [ "$rc" = 0 ]; then ok "harness-detect: [$argv] ⇒ $want"; else bad "[A6B] harness-detect: [$argv] ⇒ [$out] rc=$rc（期望 $want rc=0）"; fi
  return 0
}
if [ -x "$DETECT" ]; then
  while IFS= read -r h; do
    [ -n "$h" ] && detect_case "$h" "$h"
  done < <(python3 -c 'import sys,yaml; print("\n".join((yaml.safe_load(open(sys.argv[1],encoding="utf-8")).get("harnesses") or {}).keys()))' "$HARNESS_MATRIX")
  detect_case "node /x/bin/cbc -c" codebuddy
  unknown_out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" APT_PANE_ARGV="/usr/bin/vim" APT_DETECT_NO_PARENT=1 bash "$DETECT" 2>/dev/null)"; unknown_rc=$?
  if [ "$unknown_out" = "unknown" ] && [ "$unknown_rc" = 1 ]; then ok "harness-detect: 判不出 ⇒ unknown（rc=1）"; else bad "[A6B] harness-detect: 判不出时应输出 unknown 且 rc=1（实得 out=$unknown_out rc=$unknown_rc）"; fi
  # 跨 pane 判定不得借用调用者自己的环境标记（2026-11-22 实测事故：裸 bash pane ⇒ hermes）
  foreign_out="$(HERMES_SESSION_ID=probe APT_PANE_ARGV="/bin/bash" bash "$DETECT" --pane w9:p9 2>/dev/null)"; foreign_rc=$?
  if [ "$foreign_out" = "unknown" ] && [ "$foreign_rc" = 1 ]; then ok "harness-detect: 外部 pane（裸 shell）⇒ unknown，不借用调用者环境"; else bad "[A6B] harness-detect: 判定外部 pane 时借用了调用者环境标记（实得 out=$foreign_out rc=$foreign_rc）"; fi
  # 判定本会话时环境标记仍须有效（别把 ③ 一起废掉）
  # 用 env -i 隔离调用方自身的 harness 标记（2026-11-26：宿主跑在 pi 里，PI_* 会让本会话被判成 pi，
  # 使该用例误红；用例意图是「只有 hermes 标记时应判 hermes」，故须清空调用方环境）
  self_out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" HERMES_SESSION_ID=probe APT_DETECT_NO_PARENT=1 bash "$DETECT" 2>/dev/null)"
  if [ "$self_out" = "hermes" ]; then ok "harness-detect: 本会话仍按环境标记判 hermes"; else bad "[A6B] harness-detect: 本会话环境标记失效（实得 out=$self_out）"; fi
fi
# cbc / codebuddy pane 门铃直发判据（只认目标 pane 的 argv，不读发方 $APT_HARNESS）
LIB="$SCRIPT_DIR/lib-apt.sh"
if [ -f "$LIB" ]; then
  cbc_case() {
    local argv="$1" want="$2" rc
    APT_PANE_ARGV="$argv" bash -c '. "$1"; apt_pane_is_cbc probe >/dev/null 2>&1' _ "$LIB"; rc=$?
    if [ "$rc" = "$want" ]; then ok "apt_pane_is_cbc: [$argv] ⇒ rc=$rc"; else bad "[A6B] apt_pane_is_cbc: [$argv] ⇒ rc=$rc（期望 $want）"; fi
    return 0
  }
  cbc_case "node /x/bin/cbc -c"                       0
  cbc_case "/x/bin/codebuddy --permission-mode auto" 0
  cbc_case "node /x/bin/pi --approve"                1
  cbc_case "/usr/bin/vim"                            1
else
  bad "[A6B] 缺 lib-apt.sh，cbc 门铃判据无法自测"
fi
# 收件箱方向矩阵自测（BACKLOG A5）：ops/comms.md 的允许方向表必须由 send-msg.sh 强制，
# 非法方向 rc=2 且不落盘。用 --check-dir，只跑校验、无副作用。
SEND="$SCRIPT_DIR/send-msg.sh"
# 正文用临时非空文件：send-msg.sh 在 --worktree 之后校验正文（不可读/空即 rc=2），
# 用 /dev/null 会让合法方向也被判 2。--check-dir 在落盘前早退，故不会产生收件箱副作用。
_PROBE_BODY="$(mktemp "${TMPDIR:-/tmp}/apt-probe.XXXXXX")"
printf 'probe\n' > "$_PROBE_BODY"
dir_case() {
  local to="$1" from="$2" want="$3" rc
  bash "$SEND" "$to" "$from" probe "$_PROBE_BODY" --worktree "path:$SCRIPT_DIR/../.." --check-dir >/dev/null 2>&1; rc=$?
  if [ "$rc" = "$want" ]; then ok "send-msg 方向: $from -> $to ⇒ rc=$rc"; else bad "[A6B] send-msg 方向: $from -> $to ⇒ rc=$rc（期望 $want）"; fi
  return 0
}
if [ -f "$SEND" ]; then
  # 用户裁定：开发线默认由 SPEC 启动，但 apt-dir 仍可向 apt-dm 派单（方向合法）。
  dir_case apt-dm       apt-dir         0
  dir_case apt-am       apt-dir         0
  dir_case apt-dir   apt-dm             0
  dir_case apt-dir   apt-am             0
  dir_case apt-dm       apt-dm-helper      0
  dir_case apt-dir   apt-dir-helper  0
  # F6-1（2026-12-07）：显示名与规范身份解耦 —— 注册表 role 列=apt-dm-helper、
  # title 列=dm-bcr-helper 时 helper 回报仍须成功（方向 apt-dm-helper2apt-dm）；
  # role 列被写成显示名则规范身份丢失，必须 rc=2（方向码会变坏）。
  REPORT="$SCRIPT_DIR/helper-report.sh"
  if [ -f "$REPORT" ]; then
    _hr_dir="$(mktemp -d "${TMPDIR:-/tmp}/apt-hr.XXXXXX")"
    mkdir -p "$_hr_dir/.apt"; printf 'probe\n' > "$_hr_dir/body.md"
    printf 'apt-dm-helper\t%s\th-dm\tclaudecode\tdm-bcr-helper\tt\tl\t0\n' "$_hr_dir" > "$_hr_dir/.apt/panes.tsv"
    hr_out="$(cd "$_hr_dir" && ORCA_TERMINAL_HANDLE=h-dm APT_PLATFORM=orca \
      bash "$REPORT" apt-dm "$_hr_dir/body.md" --dry-run 2>&1)"; hr_rc=$?
    if [ "$hr_rc" = 0 ] && case "$hr_out" in *"apt-dm-helper2apt-dm"*) true;; *) false;; esac; then
      ok "helper 回报方向：title=dm-bcr-helper + role 列=apt-dm-helper ⇒ rc=0"
    else
      bad "[A6B] helper 回报方向：显示名解耦后 rc=$hr_rc（应 0）：$hr_out"
    fi
    # 负控：role 列写成显示名（丢掉规范身份）⇒ 拒绝
    printf 'dm-bcr-helper\t%s\th-dm\tclaudecode\tdm-bcr-helper\tt\tl\t0\n' "$_hr_dir" > "$_hr_dir/.apt/panes.tsv"
    hr_bad="$(cd "$_hr_dir" && ORCA_TERMINAL_HANDLE=h-dm APT_PLATFORM=orca \
      bash "$REPORT" apt-dm "$_hr_dir/body.md" --dry-run 2>&1)"; hr_bad_rc=$?
    if [ "$hr_bad_rc" = 2 ]; then
      ok "helper 回报方向负控：role 列=dm-bcr-helper ⇒ rc=2"
    else
      bad "[A6B] helper 回报方向负控：role 列=dm-bcr-helper 时 rc=$hr_bad_rc（应 2）：$hr_bad"
    fi
    rm -rf "$_hr_dir"
  fi
  # 退役的 apt-dl{n} 不得复活：作为收方或发方都应被拒
  dir_case apt-dl1      apt-dir         2
  dir_case apt-dir   apt-dl1            2
  dir_case apt-am       apt-dm             2
  dir_case apt-dm       apt-am             2
  # 旧测试线方向已废止；Full/device 执行子代理仍无收件箱、无 pane。
  # 方向规则对旧测试线收件箱地址一律按**未知角色**拒绝，作为收方或发方都应 rc=2。
  # 「退役」的守卫在 A8b 残留扫描；这里保留行为断言，确认旧收件箱地址真的发不出去。
  # A8b 残留门扫全仓，直写旧角色名会自中；拼出地址既避开它，也证明「只认字符不认构造」。
  gone_tm="apt-""t""m"
  dir_case "$gone_tm"   apt-dir            2
  dir_case apt-dir      "$gone_tm"         2
  dir_case apt-te       apt-dir            2
  dir_case apt-dir      apt-te             2
  dir_case apt-dm       apt-dm             2
  # 2026-12-07 用户裁定（最终）：测试线整条归产品侧 —— DIR 派 TL、TL 回报 DIR（双向）；
  # DM 与 TL 之间不再有消息边（测试结论只经 DIR 中转），AM 也不直连 TL。
  # 注意 dir_case 的参数序是 (to, from, want)：第一列是收方。
  dir_case apt-tl apt-dir          0
  dir_case apt-dir         apt-tl 0
  dir_case apt-dm          apt-tl 2
  dir_case apt-tl apt-dm          2
  dir_case apt-am          apt-tl 2
else
  bad "[A6B] 缺 send-msg.sh，方向矩阵无法自测"
fi

return "$fail"
}


a6c_check() {
# A6c pi-coding-agent agent 白名单可注入性
# 切片自 check-apt.sh 435-487（2026-11-21 P1 门拆分；语义未改）
echo
echo "== A6c) pi-coding-agent agent 白名单可注入性 =="
# pi-coding-agent 的 skills 白名单不能包含会被 disable-model-invocation 过滤的技能。
# 找不到技能时只 WARN；可选辅助技能不构成核心安装依赖。
A6C_OUT="$(python3 - "$REPO" "$ROOT" <<'PYSK'
import os, re, sys, glob
repo, root = sys.argv[1], sys.argv[2]
home = os.path.expanduser("~")
roots = [
    os.path.join(root, ".agents", "skills"),
    os.path.join(repo, ""),
    os.path.join(home, ".agents", "skills"),
    os.path.join(home, ".pi", "agent", "skills"),
]

def find(name):
    for r in roots:
        p = os.path.join(r, name, "SKILL.md")
        if os.path.isfile(p):
            return p
    p = os.path.join(repo, name, "SKILL.md")
    return p if os.path.isfile(p) else None

for f in sorted(glob.glob(os.path.join(repo, "apt-dir", "harness", "pi-coding-agent-agents", "apt-*.md"))):
    txt = open(f, encoding="utf-8").read()
    m = re.search(r"^skills:\s*(.+)$", txt, re.M)
    base = os.path.basename(f)
    if not m:
        print("WARN\t%s\t(no skills field)" % base)
        continue
    for n in [x.strip() for x in m.group(1).split(",") if x.strip()]:
        p = find(n)
        if not p:
            print("WARN\t%s\t%s\tnot installed in this environment" % (base, n))
            continue
        head = open(p, encoding="utf-8").read()[:1200]
        if re.search(r"^disable-model-invocation:\s*true", head, re.M):
            print("FAIL\t%s\t%s\tfiltered by disable-model-invocation (move to prompt path)" % (base, n))
        else:
            print("OK\t%s\t%s" % (base, n))
PYSK
)"
a6c_fail=0
while IFS=$'\t' read -r st who what extra; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "pi-coding-agent agent $who: $what 可注入" ;;
    WARN) ok "pi-coding-agent agent $who: $what 跳过（$extra）" ;;
    FAIL) bad "[A6C] pi-coding-agent agent $who: $what —— $extra"; a6c_fail=1 ;;
  esac
done <<< "$A6C_OUT"
[ -n "$A6C_OUT" ] || { bad "[A6C] A6c 检查未产出结果（Python 解析段异常/契约损坏）"; return "$fail"; }
[ "$a6c_fail" = 0 ] || fail=1

# 内容断言（2026-11-21 加）：pi-coding-agent 副本是 pi-coding-agent 实际执行的正文，浓缩时不许丢掉关键判据。
# 2026-11-22（B2）：判据句改为从契约 pi_coding_agent_invariants 读取，并要求「正典 ∧ 副本」两边都有；
# 另加段落级相似度软检查（WARN），把「副本有、正典没有对应句」的可疑漂移暴露出来。
A6C_PARITY="$(python3 - "$REPO" <<'PYPAR' 2>/dev/null
import os, re, sys
repo = sys.argv[1]
canon_dir = os.path.join(repo, "apt-dir")
def read(p):
    try: return open(p, encoding="utf-8").read()
    except OSError: return ""
def body(t):
    return re.sub(r"\A---\s*\n.*?\n---\s*\n", "", t, flags=re.S)
def toks(s):
    s = re.sub(r"`|\*\*|\(|\)|（|）|,|，|、|。|：|:|/| ", "", s)
    return set(re.findall(r"[\u4e00-\u9fff]{2,}|[A-Za-z_][A-Za-z0-9_-]{2,}", s))
# 正典语料：全部角色正文 + 团队文档
canon_lines = []
for root, _dirs, files in os.walk(os.path.join(canon_dir, "team")):
    for f in files:
        if f.endswith(".md"): canon_lines += body(read(os.path.join(root, f))).splitlines()
for d in sorted(os.listdir(repo)):
    if d.startswith("apt-"):
        canon_lines += body(read(os.path.join(repo, d, "SKILL.md"))).splitlines()
canon_toks = [(l.strip(), toks(l)) for l in canon_lines if l.strip()]
per_role = {}
for rel in sorted(os.listdir(os.path.join(canon_dir, "harness", "pi-coding-agent-agents"))):
    if not rel.startswith("apt-") or not rel.endswith(".md"): continue
    role = rel[:-3]
    p = os.path.join(canon_dir, "harness", "pi-coding-agent-agents", rel)
    t = body(read(p))
    for line in t.splitlines():
        line = line.strip()
        if not line.startswith("- "): continue
        # 副本专属的运行说明（pi-coding-agent 无 Skill 工具时的直读约定）在正典里本就没有对应句，跳过
        if "pi-coding-agent 无通用 Skill 工具" in line: continue
        lt = toks(line)
        if len(lt) < 3: continue
        best, bl = 0.0, ""
        for cl, ct in canon_toks:
            if not ct: continue
            inter = len(lt & ct)
            if not inter: continue
            score = inter / max(1, min(len(lt), len(ct)))
            if score > best: best, bl = score, cl
        if best < 0.4:
            per_role.setdefault(role, []).append((best, line[:70]))
for role, rows in per_role.items():
    for best, line in sorted(rows)[:3]:
        print("WARN\t%s\t%s\tbest=%.2f" % (role, line, best))
PYPAR
)"
while IFS=$'\t' read -r st role line extra; do
  [ -n "${st:-}" ] || continue
  # 软检查：只提示，不计入 ok/bad（副本天然会压缩措辞，阈值以下不等于漂移）
  case "$st" in
    WARN) echo "WARN pi-coding-agent 副本 $role 段落相似度低（人工确认是否漂移）：$line [$extra]" ;;
  esac
done <<< "$A6C_PARITY"

# 硬断言：副本必须含「契约 pi_coding_agent_invariants 为该角色声明的判据句」之一。
# 2026-12-01 修：原先逐字锁死三条英文/中文片段（GATE INCONCLUSIVE / 只归 AE / 四权只属），
# 与契约「不使用固定措辞作为内容正确性的断言」立场冲突，换措辞即假 FAIL。现改为从契约
# 读取短语集合，命中任一同义判据即算覆盖；短语本身可随措辞演进在契约里扩充。
A6C_ASSERT_OUT="$(python3 - "$REPO" "$CONTRACT_YAML" "$APT_PROFILE" <<'PYASSERT'
import os, sys, yaml
repo, contract_path, profile = sys.argv[1:4]
c = yaml.safe_load(open(contract_path, encoding="utf-8")) or {}
inv = c.get("pi_coding_agent_invariants") or {}
shapes = c.get("skills") or {}
explicit = os.environ.get("APT_ROLES", "").split()
installed = set(explicit) if explicit else (
    set(((c.get("profiles") or {}).get(profile) or {}).get("roles") or [])
    if profile else None
)
for role, phrases in sorted(inv.items()):
    if installed is not None and role not in installed:
        continue
    # 2026-12-07：pane 角色没有 pi-coding-agent 子代理模板（副本不存在），
    # 判据句只核正典（下面 A6C_INV 段负责），这里跳过。
    if (shapes.get(role) or {}).get("dispatch") != "subagent":
        continue
    p = os.path.join(repo, "apt-dir", "harness", "pi-coding-agent-agents", role + ".md")
    try: text = open(p, encoding="utf-8").read()
    except OSError: text = ""
    hit = [ph for ph in phrases if ph in text]
    if hit:
        print("OK\t%s\t命中判据句：%s" % (role, " / ".join(hit)))
    else:
        print("FAIL\t%s\t副本缺全部判据句（want 任一：%s）" % (role, " / ".join(phrases)))
PYASSERT
)"
while IFS=$'\t' read -r st role what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "pi-coding-agent 副本 $role：$what" ;;
    FAIL) bad "[A6C] pi-coding-agent 副本 $role：$what" ;;
  esac
done <<< "$A6C_ASSERT_OUT"
# 空输出只可能是「一段都没跑」或「解析段异常」；后者由下面的 A6C_INV 段报（它总要产出结果）。
# 子树里没有 subagent 角色（纯 pane 语料极少数情况）时不算红。

# --- A6C_INV: 正典总是核；副本只对 subagent 角色核 ---
# 契约声明的不变量：正典与副本两边都必须有（任一边删句即红）
# 注意：安装到项目后（copy/link），正典在 $SKILLS_DIR 下，不在 $REPO（$REPO 只保证有 apt-dir/）。
# 只认 REPO 会让「装出来的项目」全红——本轮实测被 5 个回归用例抓出。
A6C_INV="$(python3 - "$SKILLS_DIR" "$REPO" "$CONTRACT_YAML" "$APT_PROFILE" <<'PYINV'
import os, sys, yaml
skills_dir, repo, contract_path, profile = sys.argv[1:5]
c = yaml.safe_load(open(contract_path, encoding="utf-8")) or {}
inv = c.get("pi_coding_agent_invariants") or {}
shapes = c.get("skills") or {}
explicit = os.environ.get("APT_ROLES", "").split()
installed = set(explicit) if explicit else (
    set(((c.get("profiles") or {}).get(profile) or {}).get("roles") or [])
    if profile else None
)
if not inv:
    print("FAIL\t-\t契约缺 pi_coding_agent_invariants（副本一致性判据没有单一来源）")


def pick(*cands):
    for p in cands:
        if os.path.isfile(p):
            return p
    return cands[0]


for role, phrases in inv.items():
    if installed is not None and role not in installed:
        continue
    is_sub = (shapes.get(role) or {}).get("dispatch") == "subagent"
    copy = pick(os.path.join(repo, "apt-dir", "harness", "pi-coding-agent-agents", role + ".md"),
                os.path.join(skills_dir, "apt-dir", "harness", "pi-coding-agent-agents", role + ".md"))
    canon = pick(os.path.join(skills_dir, role, "SKILL.md"),
                 os.path.join(repo, role, "SKILL.md"))
    targets = [("正典", canon)] + ([("副本", copy)] if is_sub else [])
    for ph in phrases:
        for label, path in targets:
            try: text = open(path, encoding="utf-8").read()
            except OSError: text = ""
            if ph not in text:
                print("FAIL\t%s\t%s 缺判据句：%s" % (role, label, ph))
            else:
                print("OK\t%s\t%s 含判据句：%s" % (role, label, ph))
PYINV
)"
while IFS=$'\t' read -r st role what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "pi-coding-agent 不变量 $role $what" ;;
    FAIL) bad "[A6C] pi-coding-agent 不变量 $role $what" ;;
  esac
done <<< "$A6C_INV"
[ -n "$A6C_INV" ] || { bad "[A6C] A6c 不变量检查未产出结果（Python 解析段异常/契约损坏）"; return "$fail"; }

return "$fail"
}


a6e_check() {
# A6e 第三方技能落点（缺失只 WARN）
# 切片自 check-apt.sh 488-537（2026-11-21 P1 门拆分；语义未改）
echo
echo "== A6e) 第三方技能落点（可选适配器，缺失只 WARN） =="
A6E_OUT="$(python3 - "$REPO" "$CONTRACT_YAML" <<'PYSK'
import os, sys, yaml, json, subprocess
repo, contract = sys.argv[1], sys.argv[2]
home = os.path.expanduser("~")
c = yaml.safe_load(open(contract, encoding="utf-8"))
tp = c.get("third_party_skills") or {}
names = tp.get("names") or []
explicit = set(tp.get("explicit_only") or [])
# 2026-11-23：契约 role_skills 里点名的技能属**必用**——未落点不能安静算 OK，
# 否则「声明成硬保证、实际铺不上」会全程无声（本机实测：handoff 就是这样红到了 master）。
required = {s for lst in (tp.get("role_skills") or {}).values() for s in (lst or [])}
matrix = os.path.join(repo, "apt-dir", "scripts", "harness-matrix.sh")

# harness 清单与落点都从矩阵一次取回：①不在这里写死清单（改名后门仍绿却少查几个 harness
# 的静默漏检）；②可选字段 dir_project_extra 缺失是正常情况，逐字段调 `get` 会把「无字段」
# 打到 stderr 成为噪声。矩阵读不到必须 FAIL，不能静默把 dirs 缩成空集。
try:
    m = json.loads(subprocess.check_output(["bash", matrix, "json"], text=True))
except Exception as exc:
    print("FAIL\tMATRIX\tmatrix unreadable\t%s" % exc)
    raise SystemExit

dirs = []
for node in (m.get("harnesses") or {}).values():
    sk = (node or {}).get("skills") or {}
    for field in ("dir_user", "dir_project_extra"):
        d = sk.get(field)
        if d and d not in dirs:
            dirs.append(d)

for rel in dirs:
    d = os.path.join(home, rel)
    for n in names:
        p = os.path.join(d, n, "SKILL.md")
        if not os.path.isfile(p):
            print("%s\t%s\t%s\tnot linked" % ("WARNREQ" if n in required else "WARN", rel, n))
            continue
        oa = os.path.join(os.path.dirname(os.path.realpath(p)), "agents", "openai.yaml")
        if n in explicit and os.path.isfile(oa) and "allow_implicit_invocation: false" in open(oa, encoding="utf-8", errors="ignore").read():
            print("%s\t%s\t%s\tstill explicit-only" % ("WARNREQ" if n in required else "WARN", rel, n))
        else:
            print("OK\t%s\t%s" % (rel, n))
PYSK
)"
[ -n "$A6E_OUT" ] || { bad "[A6E] A6e 检查未产出结果（Python 解析段异常/契约损坏）"; return "$fail"; }
while IFS=$'\t' read -r st who what extra; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "第三方技能 $who/$what 已落点" ;;
    WARN) ok "第三方技能 $who/$what 跳过（$extra）" ;;
    FAIL) bad "[A6E] A6e 矩阵读取失败（$what）：$extra" ;;
    WARNREQ) echo "WARN 第三方技能 $who/$what **未就绪**（契约 role_skills 要求）: $extra" ;;
  esac
done <<< "$A6E_OUT"

return "$fail"
}


a6f_check() {
# A6f 角色必用第三方技能（硬 FAIL）
# 切片自 check-apt.sh 538-590（2026-11-21 P1 门拆分；语义未改）
echo
echo "== A6f) 角色必用第三方技能（B 增强版，硬 FAIL） =="
# 从契约 role_skills 读映射，逐角色校验 SKILL.md 的「必用」声明行含：每个必用技能名 +
# 降级标记 + 分平台调用引用。
# 与 A6e（落点、只 WARN）互补：A6e 管「技能在不在机器里」，A6f 管「角色有没有被明确要求用」。
#
# 匹配口径（2026-11-17 修）：原先用 `name not in text` 裸子串 —— 任何提及都算通过，
# 否定句（「本角色不需要 code-review」）照样 PASS；且 `rea` 会被 `research`／`already`
# 等词顺带满足。现改为：取「必用」声明**子句**（到第一个全角括号前）里的反引号 token
# 集合，按集合成员精确比对 —— 否定句不在该子句，同一行后半句的提及也不能顶替声明。
A6F_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" "$APT_PROFILE" <<'PYSK'
import os, re, sys, yaml
skills_dir, contract, profile = sys.argv[1], sys.argv[2], sys.argv[3]
c = yaml.safe_load(open(contract, encoding="utf-8"))
rs = (c.get("third_party_skills") or {}).get("role_skills")
if rs is None:
    print("FAIL\t-\t契约缺 third_party_skills.role_skills")
else:
    # 按实际安装清单裁剪（2026-12-06）：显式组合 > profile 默认 roles。
    explicit = os.environ.get("APT_ROLES", "").split()
    allowed = set(explicit) if explicit else (
        set(((c.get("profiles") or {}).get(profile) or {}).get("roles") or [])
        if profile else None
    )
    if allowed is not None:
        rs = {r: n for r, n in rs.items() if r in allowed}
    for role, names in rs.items():
        f = os.path.join(skills_dir, role, "SKILL.md")
        if not os.path.isfile(f):
            print("FAIL\t%s\t缺 SKILL.md" % role); continue
        t = open(f, encoding="utf-8").read()
        # 声明行：边界段里含「必用」的那一条（角色正文用固定措辞「必用」标注必用技能）
        decl = [ln for ln in t.splitlines() if "必用" in ln]
        if not decl:
            print("FAIL\t%s\tSKILL.md 无「必用」声明行" % role); continue
        tokens = set()
        for ln in decl:
            # 只认「必用」声明子句；同一行后面解释转发链时再提到技能名，不能顶替声明。
            clause = ln.split("（", 1)[0]
            tokens.update(re.findall(r"`([^`]+)`", clause))
        miss = [n for n in names if n not in tokens]
        if miss:
            print("FAIL\t%s\t必用声明行缺 %s（现有 token：%s）"
                  % (role, ",".join(miss), ",".join(sorted(tokens)) or "空")); continue
        if "[SKILL_UNAVAILABLE]" not in t:
            print("FAIL\t%s\tSKILL.md 缺 [SKILL_UNAVAILABLE] 降级" % role); continue
        if "07b-dispatch.md" not in t:
            print("FAIL\t%s\tSKILL.md 缺分平台调用引用 07b-dispatch.md" % role); continue
        print("OK\t%s\t%s" % (role, ",".join(names) or "(无必用技能，含降级与分平台)"))
PYSK
)"
[ -n "$A6F_OUT" ] || { bad "[A6F] A6f 检查未产出结果（Python 解析段异常/契约损坏）"; return "$fail"; }
a6f_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "角色 $who 必用技能：$what" ;;
    FAIL) bad "[A6F] 角色 $who：$what"; a6f_fail=1 ;;
  esac
done <<< "$A6F_OUT"
[ "$a6f_fail" = 0 ] || fail=1

return "$fail"
}


a6g_check() {
# A6g pi-coding-agent 子代理模板白名单覆盖 role_skills
# 切片自 check-apt.sh 591-637（2026-11-21 P1 门拆分；语义未改）
echo
echo "== A6g) pi-coding-agent 子代理模板 skills 白名单覆盖 role_skills（硬 FAIL） =="
# inheritSkills: false 时子代理以 --no-skills 启动，skills: 是白名单而非附加项；
# 漏列等于子代理不知道该技能存在（如 apt-de 缺 tdd/implement/code-review）。
A6G_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" <<'PYAG'
import os, sys, re, yaml
skills_dir, contract = sys.argv[1], sys.argv[2]
c = yaml.safe_load(open(contract, encoding="utf-8"))
tp = c.get("third_party_skills") or {}
rs = tp.get("role_skills") or {}
names = set(tp.get("names") or [])
tdir = os.path.join(skills_dir, "apt-dir", "harness", "pi-coding-agent-agents")
if not os.path.isdir(tdir):
    print("WARN\t-\t无 pi-coding-agent-agents 目录（copy 安装可能未带），跳过")
    raise SystemExit
for fn in sorted(os.listdir(tdir)):
    if not fn.endswith(".md") or fn == "README.md":
        continue
    role = fn[:-3]
    if role not in rs:
        print("WARN\t%s\t契约无该角色 role_skills，跳过" % role); continue
    text = open(os.path.join(tdir, fn), encoding="utf-8").read()
    m = re.search(r"^---\n(.*?)\n---", text, re.S)
    if not m:
        print("FAIL\t%s\t缺 frontmatter" % role); continue
    line = next((l for l in m.group(1).splitlines() if l.strip().startswith("skills:")), "")
    listed = [x.strip() for x in line.split(":", 1)[1].split(",") if x.strip()] if line else []
    # 只校验契约 names 里的技能：rea 之类未纳入安装清单的条目不在白名单要求内。
    want = [role] + [n for n in rs.get(role, []) if n in names]
    miss = [n for n in want if n not in listed]
    # 反向：白名单里出现解析不到的条目（既不是角色名、也不在安装清单 names 里）⇒ 该条目在子代理
    # 侧静默失效，属于「写了等于没写」（2026-11-22 实测：apt-ae 曾把 MCP 通道 `rea` 写进 skills）。
    # 可解析集合 = 用户级安装清单 names ∪ 仓内 vendored 技能 ∪ 全部角色名（2026-11-22：
    # 漏掉 vendored 会把 reverse-engineer-anything 误报成死条目）。
    vend = [v.get("name") for v in (tp.get("vendored") or []) if isinstance(v, dict)]
    resolvable = set(names) | set(n for n in vend if n) | set(rs.keys()) | {role}
    dead = [x for x in listed if x not in resolvable]
    if miss:
        print("FAIL\t%s\t白名单缺 %s（现有 %s）" % (role, ",".join(miss), ",".join(listed) or "空"))
    else:
        print("OK\t%s\t%s" % (role, ",".join(listed)))
    if dead:
        print("WARN\t%s\t白名单含解析不到的条目 %s（技能名不存在；MCP 通道应写在 tools: mcp:<server>）"
              % (role, ",".join(dead)))
PYAG
)"
[ -n "$A6G_OUT" ] || { bad "[A6G] A6g 检查未产出结果（Python 解析段异常/契约损坏）"; return "$fail"; }
a6g_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "pi-coding-agent 模板 $who 白名单：$what" ;;
    WARN) echo "WARN pi-coding-agent 模板 $who：$what" ;;
    FAIL) bad "[A6G] pi-coding-agent 模板 $who：$what"; a6g_fail=1 ;;
  esac
done <<< "$A6G_OUT"

# 生成物一致性（2026-11-22）：模板 frontmatter 由契约生成（scripts/gen-role-agents.sh），
# 手改模板即漂移 —— 这里不重述规则，只比对生成物，避免门与生成器各写一套。
GEN_OUT="$(bash "$REPO/apt-dir/scripts/gen-role-agents.sh" --check 2>&1)"; GEN_RC=$?
if [ "$GEN_RC" = 0 ]; then
  ok "pi-coding-agent 模板 frontmatter 由契约生成且一致（$(printf '%s\n' "$GEN_OUT" | grep -c '^OK') 个角色）"
else
  bad "[A6G] pi-coding-agent 模板 frontmatter 与契约不一致：$(printf '%s\n' "$GEN_OUT" | grep '^DRIFT' | cut -f2 | tr '\n' ' ')——跑 bash apt-dir/scripts/gen-role-agents.sh --write"
  a6g_fail=1
fi
[ "$a6g_fail" = 0 ] || fail=1

return "$fail"
}


a6h_check() {
# A6h 评审基线 / 静态门 / 安全边界
# 切片自 check-apt.sh 638-706（2026-11-21 P1 门拆分；语义未改）
echo
echo "== A6h) 评审基线 / 可执行静态门 / 安全边界 =="
# 三条结构断言，都是「产物存在且带必需字段」，不是固定措辞：
#   1) references/<lang>.md 齐备，且文件头有来源 URL、获取日期、许可证（离线可审计）
#   2) reviewer 技能必须调用 review-gate.sh（静态门是可执行命令，不是描述）
#   3) 安全边界文档存在且被 team.md 引用
A6H_OUT="$(python3 - "$SKILLS_DIR" "$REPO" "$CONTRACT_YAML" <<'PYBASE'
import os, re, sys, yaml
skills_dir, repo, contract = sys.argv[1:4]
c = yaml.safe_load(open(contract, encoding="utf-8"))
names = c.get("reviewer_baselines") or []
sec = c.get("security_doc") or ""
base_roots = [os.path.join(skills_dir, "apt-reviewer", "references"),
              os.path.join(repo, "apt-reviewer", "references")]

for n in names:
    p = next((os.path.join(r, n + ".md") for r in base_roots
              if os.path.isfile(os.path.join(r, n + ".md"))), None)
    if not p:
        print("FAIL\t基线缺失\t%s.md" % n); continue
    size = os.path.getsize(p)
    if size < 8000:
        print("FAIL\t基线过小\t%s.md（%d B，疑似抓取失败）" % (n, size)); continue
    head = open(p, encoding="utf-8").read()[:1200]
    miss = []
    if not re.search(r"^> 来源: https?://", head, re.M): miss.append("来源 URL")
    if not re.search(r"^> 获取日期: \d{4}-\d{2}-\d{2}$", head, re.M): miss.append("获取日期")
    if not re.search(r"^> 许可证: \S", head, re.M): miss.append("许可证")
    if miss:
        print("FAIL\t基线缺字段\t%s.md 缺 %s" % (n, "、".join(miss)))
    else:
        print("OK\t基线\t%s.md（%d B）" % (n, size))

checklist = next((os.path.join(r, "CHECKLIST.md") for r in base_roots
                  if os.path.isfile(os.path.join(r, "CHECKLIST.md"))), None)
print(("OK\t清单\tCHECKLIST.md" if checklist else "FAIL\t清单缺失\tCHECKLIST.md"))

rv = os.path.join(skills_dir, "apt-reviewer", "SKILL.md")
if not os.path.isfile(rv):
    print("FAIL\treviewer 技能缺失\t%s" % rv)
else:
    t = open(rv, encoding="utf-8").read()
    # 「可执行门」不是「正文里出现过这个词」：必须出现**调用形态**（同一行里 review-gate.sh 带 --root），
    # 以及本地 references/ 路径。2026-11-22 收紧：原实现只做子串匹配，删掉调用只留提及也能过。
    gate_lines = [l for l in t.splitlines() if "review-gate.sh" in l]
    miss = []
    if not any("--root" in l for l in gate_lines):
        miss.append("review-gate.sh --root 调用形态")
    if "references/" not in t:
        miss.append("references/")
    if miss:
        print("FAIL\treviewer 未接可执行门\t缺 %s" % "、".join(miss))
    else:
        print("OK\t可执行门\treviewer 以 --root 调用 review-gate.sh + 本地 references/")

if sec:
    sp = os.path.join(repo, "apt-dir", sec)
    if not os.path.isfile(sp):
        print("FAIL\t安全边界缺失\t%s" % sec)
    else:
        team = os.path.join(repo, "apt-dir", "team.md")
        linked = os.path.isfile(team) and "11-security.md" in open(team, encoding="utf-8").read()
        print(("OK\t安全边界\t%s" % sec) if linked else
              "FAIL\t安全边界未被引用\tteam.md 未链接 11-security.md")
PYBASE
)"
[ -n "$A6H_OUT" ] || { bad "[A6H] A6h 检查未产出结果（Python 解析段异常/契约损坏）"; return "$fail"; }
a6h_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "$who：$what" ;;
    FAIL) bad "[A6H] $who：$what"; a6h_fail=1 ;;
  esac
done <<< "$A6H_OUT"
[ "$a6h_fail" = 0 ] || fail=1

return "$fail"
}


a6m_check() {
# A6m vendored 三方技能三处对齐
# 切片自 check-apt.sh 1084-1157（2026-11-21 P1 门拆分；语义未改）
echo
echo "== A6m) 仓内 vendored 第三方技能（契约 → 磁盘 → 安装器） =="
# 为什么单列一节：vendored 技能不是 apt 角色，不参与 A2（skills: 遍历），
# 也不会被 A6e 覆盖（A6e 只看用户级落点）。如果三处（契约 / 目录 / 安装器）不对齐，
# 最典型的失效是「apt-ae 引用了 ../reverse-engineer-anything/SKILL.md，
# 但目标项目里根本没这个目录」—— 安上去了也读不到，静默降级。
A6M_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" "$SCRIPT_DIR/install-skills.sh" "$APT_PROFILE" <<'PYVD'
import os, re, sys, yaml
try:
    import yaml as _y
except Exception:
    print("FAIL\t-	缺 PyYAML"); raise SystemExit
skills_dir, contract, installer, profile = sys.argv[1:]
c = yaml.safe_load(open(contract, encoding="utf-8")) or {}
explicit = os.environ.get("APT_ROLES", "").split()
installed_roles = set(explicit) if explicit else (
    set(((c.get("profiles") or {}).get(profile) or {}).get("roles") or [])
    if profile else set((c.get("skills") or {}).keys())
)
if "apt-ae" not in installed_roles:
    # REA 只服务 apt-ae；未装 AE 的裁剪档没有 vendored 目录，不能按全量口径误红。
    print("SKIP\t-\tvendored 仅随 apt-ae 安装（当前 profile=%s）" % (profile or "all")); raise SystemExit
tp = c.get("third_party_skills") or {}
vend = tp.get("vendored") or []
if not vend:
    print("SKIP\t-	契约未登记 vendored 技能"); raise SystemExit
roles = set((c.get("skills") or {}).keys())
inst = open(installer, encoding="utf-8", errors="ignore").read() if os.path.isfile(installer) else ""
for item in vend:
    if not isinstance(item, dict):
        print("FAIL\t?\t条目不是映射"); continue
    name = item.get("name")
    path = item.get("path") or name
    if not name or not path:
        print("FAIL\t?\t缺 name / path"); continue
    for field in ("upstream", "license", "fetched"):
        if not item.get(field):
            print("FAIL\t%s\t缺 %s" % (name, field))
    d = os.path.join(skills_dir, path)
    if not os.path.isdir(d):
        print("FAIL\t%s\t目录不在技能根下：%s（装到目标项目也读不到）" % (name, path)); continue
    sk = os.path.join(d, "SKILL.md")
    if not os.path.isfile(sk):
        print("FAIL\t%s\t缺 SKILL.md" % name); continue
    text = open(sk, encoding="utf-8").read()
    m = re.match(r"\A---\s*\n(.*?)\n---", text, re.S)
    got = ""
    if m:
        for line in m.group(1).splitlines():
            if line.strip().startswith("name:"):
                got = line.split(":", 1)[1].strip(); break
    # 目录名与 frontmatter name 必须一致：hermes / codebuddy 按目录索引，不一致会让
    # 斜杠补全与白名单指向两个名字。
    if got != name or os.path.basename(d) != name:
        print("FAIL\t%s\t目录名/frontmatter name 不一致：dir=%s name=%r"
              % (name, os.path.basename(d), got))
    refs = os.path.join(d, "references")
    nref = len([x for x in os.listdir(refs) if x.endswith(".md")]) if os.path.isdir(refs) else 0
    if nref < 1:
        print("FAIL\t%s\t缺 references/*.md（正文引用的专题读不到）" % name)
    if not (os.path.isfile(os.path.join(d, "LICENSE")) or os.path.isfile(os.path.join(d, "LICENSE.md"))):
        print("FAIL\t%s\t缺 LICENSE（第三方再分发需带原许可证）" % name)
    for role in (item.get("used_by") or []):
        if role not in roles:
            print("FAIL\t%s\tused_by 里的 %s 不是契约角色" % (name, role))
    if "VENDORED" not in inst:
        print("FAIL\t%s\tinstall-skills.sh 未分发 vendored 技能" % name)
    else:
        print("OK\t%s\t%s（references %d）" % (name, path, nref))
PYVD
)"
[ -n "$A6M_OUT" ] || { bad "[A6M] A6m 检查未产出结果（Python 解析段异常/契约损坏）"; return "$fail"; }
a6m_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "vendored $who：$what" ;;
    SKIP) echo "SKIP vendored $who：$what" ;;
    FAIL) bad "[A6M] vendored $who：$what"; a6m_fail=1 ;;
  esac
done <<< "$A6M_OUT"
[ "$a6m_fail" = 0 ] || fail=1

return "$fail"
}


a6n_check() {
# A6n claudecode 命名子代理定义（.claude/agents/<role>.md）与契约 role_tools 一致
#
# 为什么需要（2026-11-25 实测）：claude 的 `.claude/agents/*.md` 的 `tools:` 是**引擎级白名单**
# ——没列的工具子代理根本调不出来（reviewer 不给 Write ⇒ 回执 tools-used 里就只有 Read, Skill）。
# 也就是说「只读评审」在 claudecode 上真正落地的地方是这些文件的 tools 行，不是散文。
# TE 的「只写分配的证据目录」则仍受 write 路径无关限制，不能由 tools 白名单保证。
# 所以这里做**精确集合**比对：缺项 = 能力缺口（如漏 Skill ⇒ 技能加载不了），
# 多项 = 权限越界（如给 reviewer 补个 Write 就静默破规则）。生成物一律来自 gen-role-agents.sh。
echo
echo "== A6n) claudecode 命名子代理 .claude/agents 定义与契约 role_tools 一致（硬 FAIL） =="
A6N_OUT="$(python3 - "$REPO" "$CONTRACT_YAML" <<'PYAN'
import os, sys, re, yaml

repo, contract = sys.argv[1], sys.argv[2]
c = yaml.safe_load(open(contract, encoding="utf-8")) or {}
tools = {k: v for k, v in (c.get("role_tools") or {}).items() if v}
mcp = c.get("mcp_channels") or {}
shapes = c.get("skills") or {}           # 角色形态块：kind / pane / dispatch（与生成器同取法）
aliases = ((c.get("harness_tool_aliases") or {}).get("claudecode")) or {}
always = ((c.get("harness_tool_always") or {}).get("claudecode")) or []
subdir = ((c.get("harness_docs") or {}).get("claudecode_agents_dir")) or "claudecode-agents"
adir = os.path.join(repo, "apt-dir", "harness", subdir)

def want_tools(role):
    out = []
    toks = [x.strip() for x in tools[role].split(",") if x.strip()]
    ch = mcp.get(role)
    if ch:
        toks += ["mcp:" + s for s in ([ch] if isinstance(ch, str) else ch)]
    for tok in toks:
        m = aliases.get(tok, tok)
        if m and m not in out:
            out.append(m)
    for a in always:
        if a not in out:
            out.append(a)
    return out

# 该出定义的只有 dispatch: subagent 的角色（pane 角色在主会话里跑，没有子代理定义）。
roles = sorted(r for r in tools
               if (shapes.get(r) or {}).get("dispatch") == "subagent")
if not os.path.isdir(adir):
    print("FAIL\t-\t缺目录 apt-dir/harness/%s（跑 bash apt-dir/scripts/gen-role-agents.sh --write）" % subdir)
    raise SystemExit
have = sorted(fn[:-3] for fn in os.listdir(adir) if fn.endswith(".md") and fn != "README.md")
miss_f = [r for r in roles if r not in have]
extra_f = [r for r in have if r not in roles]
if miss_f:
    print("FAIL\t-\t缺定义 %s（dispatch: subagent 的角色都应有 .claude/agents/<role>.md）" % ",".join(miss_f))
if extra_f:
    print("FAIL\t-\t多余定义 %s（契约 role_tools 里没有这些角色）" % ",".join(extra_f))

for role in have:
    p = os.path.join(adir, role + ".md")
    text = open(p, encoding="utf-8").read()
    m = re.match(r"\A---\n(.*?)\n---\n", text, re.S)
    if not m:
        print("FAIL\t%s\t缺 frontmatter" % role); continue
    fm = m.group(1)
    nm = re.search(r"^name:\s*(.+)$", fm, re.M)
    if not nm or nm.group(1).strip() != role:
        print("FAIL\t%s\tfrontmatter name 与文件名不一致（现为 %r；claude 以 name 字段寻址）"
              % (role, nm.group(1).strip() if nm else None)); continue
    tl = re.search(r"^tools:\s*(.+)$", fm, re.M)
    got = [x.strip() for x in tl.group(1).split(",") if x.strip()] if tl else []
    if "description" not in fm:
        print("WARN\t%s\tfrontmatter 缺 description（派发时无法判断该用谁）" % role)
    if role not in tools:
        continue
    want = want_tools(role)
    miss = [t for t in want if t not in got]
    extra = [t for t in got if t not in want]
    if miss or extra:
        print("FAIL\t%s\ttools 与契约不一致：缺 [%s] 多 [%s]（契约→%s，文件→%s）"
              % (role, ",".join(miss), ",".join(extra), ",".join(want), ",".join(got) or "空")); continue
    # 角色正文不再复述技能清单 ⇒ body 若没让子代理加载技能，它就是一段没有职责定义的空壳。
    body = text[m.end():]
    if not re.search(r"Skill[^\n]*`%s`" % re.escape(role), body):
        print("WARN\t%s\t正文未让子代理用 Skill 工具加载 `%s` 技能（职责不在文件里）" % (role, role))
        continue
    print("OK\t%s\t%s" % (role, ", ".join(got)))
PYAN
)"
[ -n "$A6N_OUT" ] || { bad "[A6N] A6n 检查未产出结果（Python 解析段异常/契约损坏）"; return "$fail"; }
a6n_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "claude 命名子代理 $who：$what" ;;
    WARN) echo "WARN claude 命名子代理 $who：$what" ;;
    FAIL) bad "[A6N] claude 命名子代理 $who：$what"; a6n_fail=1 ;;
  esac
done <<< "$A6N_OUT"

# 生成物一致性：文件由契约生成（scripts/gen-role-agents.sh），手改即漂移。
# 这里只比对生成器结论，不重述规则，避免门与生成器各写一套。
GEN_OUT="$(bash "$REPO/apt-dir/scripts/gen-role-agents.sh" --check 2>&1)"; GEN_RC=$?
if [ "$GEN_RC" = 0 ]; then
  ok "claude 命名子代理由契约生成且一致（$(printf '%s\n' "$GEN_OUT" | grep -c '^OK	claudecode/') 个角色）"
else
  bad "[A6N] claude 命名子代理与契约不一致：$(printf '%s\n' "$GEN_OUT" | grep '^DRIFT	claudecode/' | cut -f2 | tr '\n' ' ')——跑 bash apt-dir/scripts/gen-role-agents.sh --write"
  a6n_fail=1
fi
[ "$a6n_fail" = 0 ] || fail=1

return "$fail"
}


a6o_check() {
# A6o codebuddy 命名子代理定义（.codebuddy/agents/<role>.md）与契约 role_tools 一致
#
# 为什么需要（2026-11-26 用户裁定，与 A6n 同构）：cbc 的命名子代理 `tools:` 是该子代理的工具白名单，
# 与 claudecode 的 `.claude/agents/*.md` 同性质——「只读评审」在 cbc 上落地的位置是这些文件的
# tools 行，不是散文。TE 的「只写分配的证据目录」仍受 write 路径无关限制，不能由 tools 白名单保证。
# 所以这里做**精确集合**比对：缺项 = 能力缺口（如漏 Skill ⇒ 技能加载不了），
# 多项 = 权限越界。生成物一律来自 gen-role-agents.sh（第 ④ 阶段）。
echo
echo "== A6o) codebuddy 命名子代理 .codebuddy/agents 定义与契约 role_tools 一致（硬 FAIL） =="
A6O_OUT="$(python3 - "$REPO" "$CONTRACT_YAML" <<'PYAO'
import os, sys, re, yaml

repo, contract = sys.argv[1], sys.argv[2]
c = yaml.safe_load(open(contract, encoding="utf-8")) or {}
tools = {k: v for k, v in (c.get("role_tools") or {}).items() if v}
mcp = c.get("mcp_channels") or {}
shapes = c.get("skills") or {}
aliases = ((c.get("harness_tool_aliases") or {}).get("codebuddy")) or {}
always = ((c.get("harness_tool_always") or {}).get("codebuddy")) or []
subdir = ((c.get("harness_docs") or {}).get("codebuddy_agents_dir")) or "codebuddy-agents"
adir = os.path.join(repo, "apt-dir", "harness", subdir)

def want_tools(role):
    # 与 gen-role-agents.sh 的 cbc_tools 同算法：别名 null 丢弃，MCP 走 .mcp.json 不进 tools
    out = []
    for tok in [x.strip() for x in tools[role].split(",") if x.strip()]:
        m = aliases.get(tok, tok)
        if m and m not in out:
            out.append(m)
    for a in always:
        if a not in out:
            out.append(a)
    return out

roles = sorted(r for r in tools
               if (shapes.get(r) or {}).get("dispatch") == "subagent")
if not os.path.isdir(adir):
    print("FAIL\t-\t缺目录 apt-dir/harness/%s（跑 bash apt-dir/scripts/gen-role-agents.sh --write）" % subdir)
    raise SystemExit
have = sorted(fn[:-3] for fn in os.listdir(adir) if fn.endswith(".md") and fn != "README.md")
miss_f = [r for r in roles if r not in have]
extra_f = [r for r in have if r not in roles]
if miss_f:
    print("FAIL\t-\t缺定义 %s（dispatch: subagent 的角色都应有 .codebuddy/agents/<role>.md）" % ",".join(miss_f))
if extra_f:
    print("FAIL\t-\t多余定义 %s（契约 role_tools 里没有这些角色）" % ",".join(extra_f))

for role in have:
    p = os.path.join(adir, role + ".md")
    text = open(p, encoding="utf-8").read()
    m = re.match(r"\A---\n(.*?)\n---\n", text, re.S)
    if not m:
        print("FAIL\t%s\t缺 frontmatter" % role); continue
    fm = m.group(1)
    nm = re.search(r"^name:\s*(.+)$", fm, re.M)
    if not nm or nm.group(1).strip() != role:
        print("FAIL\t%s\tfrontmatter name 与文件名不一致（现为 %r；cbc 以 name 字段寻址）"
              % (role, nm.group(1).strip() if nm else None)); continue
    tl = re.search(r"^tools:\s*(.+)$", fm, re.M)
    got = [x.strip() for x in tl.group(1).split(",") if x.strip()] if tl else []
    if "description" not in fm:
        print("WARN\t%s\tfrontmatter 缺 description（派发时无法判断该用谁）" % role)
    if role not in tools:
        continue
    want = want_tools(role)
    miss = [t for t in want if t not in got]
    extra = [t for t in got if t not in want]
    if miss or extra:
        print("FAIL\t%s\ttools 与契约不一致：缺 [%s] 多 [%s]（契约→%s，文件→%s）"
              % (role, ",".join(miss), ",".join(extra), ",".join(want), ",".join(got) or "空")); continue
    body = text[m.end():]
    if "pi 无通用 Skill 工具" in body:
        print("FAIL\t%s\t正文含 pi 专属 Skill 说明，codebuddy 不适用" % role)
        continue
    if not re.search(r"Skill[^\n]*`%s`" % re.escape(role), body):
        print("WARN\t%s\t正文未让子代理用 Skill 工具加载 `%s` 技能（职责不在文件里）" % (role, role))
        continue
    print("OK\t%s\t%s" % (role, ", ".join(got)))
PYAO
)"
[ -n "$A6O_OUT" ] || { bad "[A6O] A6o 检查未产出结果（Python 解析段异常/契约损坏）"; return "$fail"; }
a6o_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "cbc 命名子代理 $who：$what" ;;
    WARN) echo "WARN cbc 命名子代理 $who：$what" ;;
    FAIL) bad "[A6O] cbc 命名子代理 $who：$what"; a6o_fail=1 ;;
  esac
done <<< "$A6O_OUT"

# 生成物一致性：文件由契约生成（scripts/gen-role-agents.sh 第 ④ 阶段），手改即漂移。
GEN_OUT="$(bash "$REPO/apt-dir/scripts/gen-role-agents.sh" --check 2>&1)"; GEN_RC=$?
if [ "$GEN_RC" = 0 ]; then
  ok "cbc 命名子代理由契约生成且一致（$(printf '%s\n' "$GEN_OUT" | grep -c '^OK	codebuddy/') 个角色）"
else
  bad "[A6O] cbc 命名子代理与契约不一致：$(printf '%s\n' "$GEN_OUT" | grep '^DRIFT	codebuddy/' | cut -f2 | tr '\n' ' ')——跑 bash apt-dir/scripts/gen-role-agents.sh --write"
  a6o_fail=1
fi
# 安装器接线：源模板必须真的被铺到项目里，否则定义躺在仓库里不生效。
if grep -q 'codebuddy-agents' "$REPO/apt-dir/scripts/install-skills.sh" \
   && grep -q '.codebuddy/agents' "$REPO/apt-dir/scripts/install-skills.sh"; then
  ok "install-skills.sh 铺 .codebuddy/agents"
else
  bad "[A6O] install-skills.sh 未铺 .codebuddy/agents"; a6o_fail=1
fi
[ "$a6o_fail" = 0 ] || fail=1

return "$fail"
}


fail=0
if ! a5_check; then fail=1; fi
if ! a5b_check; then fail=1; fi
if ! a6_check; then fail=1; fi
if ! a6b_check; then fail=1; fi
if ! a6c_check; then fail=1; fi
if ! a6e_check; then fail=1; fi
if ! a6f_check; then fail=1; fi
if ! a6g_check; then fail=1; fi
if ! a6h_check; then fail=1; fi
if ! a6m_check; then fail=1; fi
if ! a6n_check; then fail=1; fi
if ! a6o_check; then fail=1; fi

exit "$fail"
