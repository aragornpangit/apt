#!/usr/bin/env bash
# A6b 按 harness 加载（共性 + 差异）
# 切片自 check-apt.sh 322-434（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6b) 按 harness 加载（一份共性 + 每 harness 一份差异） =="
HARNESS_DIR="$REPO/apt-dir/harness"
HARNESS_MATRIX="$MATRIX_YAML"
# 2026-12-16 再瘦身：一次 python 取齐契约/矩阵的 5 组元数据（原先 6 次 python + 2 次
# harness-matrix.sh 子进程，每次解析一遍 yaml）。
META="$(python3 - "$CONTRACT_YAML" "$HARNESS_MATRIX" <<'PYM'
import sys, yaml
c = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
m = yaml.safe_load(open(sys.argv[2], encoding="utf-8")) or {}
d = c.get("harness_docs") or {}
names = [d.get("readme"), d.get("common")] + list(d.get("per_harness") or [])
print("HARNESS_FILES\t" + " ".join(n for n in names if n))
print("WANT_AG\t" + " ".join(sorted(r for r, v in (c.get("skills") or {}).items() if (v or {}).get("dispatch") == "subagent")))
print("DECLARED\t" + " ".join(sorted(x[:-3] for x in (d.get("per_harness") or []) if x.endswith(".md"))))
hs = m.get("harnesses") or {}
print("MATRIX_KEYS\t" + " ".join(sorted(hs.keys())))
for h in ("codex", "claudecode"):
    print("START_CMD_%s\t%s" % (h.upper(), (hs.get(h) or {}).get("start_cmd") or ""))
PYM
)"
META_GET() { printf '%s\n' "$META" | sed -n "s/^$1	//p" | head -1; }
if [ -d "$HARNESS_DIR" ]; then
  for f in $(META_GET HARNESS_FILES); do
    if [ -s "$HARNESS_DIR/$f" ]; then ok "harness 文件 $f"; else bad "harness 文件缺失或为空：$f"; fi
  done
else
  bad "缺 harness 目录：$HARNESS_DIR"
fi
# 危险沙箱只能显式 opt-in，不能成为默认启动条件。
CODEX_CMD="$(META_GET START_CMD_CODEX)"
case "$CODEX_CMD" in
  *danger-full-access*) bad "codex 默认启动不得包含 danger-full-access" ;;
  *) ok "codex 默认启动不含 danger-full-access" ;;
esac

# claudecode 主会话与子代理的 yolo 档（2026-11-23 加）：
# 子代理继承父会话档位（Claude Code 2.1.330 实测）——主会话 bypassPermissions ⇒ 子代理同档。
# 因此只要 start_cmd 在 yolo，APT 派出的全部 subagent 自动在 yolo；这条断言防止
# start_cmd 被改成非 yolo 后无人察觉（子代理会退回逐次审批，表现为「脚本超时/命令失败」）。
CLAUDE_CMD="$(META_GET START_CMD_CLAUDECODE)"
case "$CLAUDE_CMD" in
  *--dangerously-skip-permissions*|*--permission-mode*bypassPermissions*) ok "claudecode start_cmd 在 yolo 档（子代理继承同档）" ;;
  *) bad "claudecode start_cmd 不在 yolo 档：$CLAUDE_CMD（子代理会退回逐次审批）" ;;
esac
# 继承规则必须写进差异文档：只写 argv 不写继承语义，换版本/换 harness 时会丢。
if grep -q "继承父会话权限档" "$HARNESS_DIR/claudecode.md" 2>/dev/null; then
  ok "harness/claudecode.md 记录子代理继承父会话权限档"
else
  bad "harness/claudecode.md 未记录子代理继承父会话权限档（实测规则丢失处）"
fi

# pi-coding-agent 子代理 agent 定义模板：**哪几个角色要有模板由契约决定**（形态块 dispatch: subagent），
# 门里不再手抄清单（2026-11-22：旧清单手抄四份 + README，漏了一个角色，删 README 后又误报）。
# install-skills.sh 铺到 <target>/.pi/agents/；frontmatter 由 scripts/gen-role-agents.sh 从契约生成。
PI_AG="$HARNESS_DIR/pi-coding-agent-agents"
if [ -d "$PI_AG" ]; then
  WANT_AG="$(META_GET WANT_AG)"
  [ -n "$WANT_AG" ] || { bad "A6b 检查未产出结果（契约 skills 解析段异常/损坏）"; exit "$fail"; }
  for r in $WANT_AG; do
    if [ -s "$PI_AG/$r.md" ]; then ok "pi-coding-agent agent 定义 $r.md"; else bad "pi-coding-agent agent 定义缺失或为空：$r.md（契约标了 dispatch: subagent）"; fi
  done
  for f in "$PI_AG"/*.md; do
    [ -e "$f" ] || continue
    b="$(basename "$f" .md)"
    case " $WANT_AG " in *" $b "*) ;; *) bad "pi-coding-agent-agents 有契约未标 subagent 的模板：$(basename "$f")" ;; esac
  done
  # 每份定义都必须用白名单形态（inheritSkills: false + skills:），否则「精确注入」退化为「全量继承」
  for f in "$PI_AG"/apt-*.md; do
    b="$(basename "$f")"
    if grep -q '^inheritSkills: false' "$f" && grep -q '^skills:' "$f"; then ok "pi-coding-agent agent $b 用白名单（inheritSkills: false + skills:）"; else bad "pi-coding-agent agent $b 缺 inheritSkills: false 或 skills:"; fi
  done
else
  bad "缺 pi-coding-agent agent 定义目录：$PI_AG"
fi
# install-skills.sh 必须会把模板铺到 .pi/agents/
if grep -q '\.pi/agents' "$SCRIPT_DIR/install-skills.sh"; then ok "install-skills.sh 铺 .pi/agents"; else bad "install-skills.sh 未铺 .pi/agents"; fi

# harness 名集合：契约 per_harness ↔ 矩阵 key（两处必须一一对应）
declared="$(META_GET DECLARED)"
from_matrix="$(META_GET MATRIX_KEYS)"
if [ "$declared" = "$from_matrix" ]; then ok "harness 差异文件与矩阵 key 一致（$declared）"; else bad "harness 差异文件与矩阵 key 不一致：契约=[$declared] 矩阵=[$from_matrix]"; fi
# 技能加载不要求 harness 检测；仅适配器自身需要自测。
# 检测脚本自测：六 harness + 未知（未知必须 rc=1，不得沉默默认）
DETECT="$SCRIPT_DIR/harness-detect.sh"
if [ -x "$DETECT" ]; then ok "harness-detect.sh 可执行"; else bad "harness-detect.sh 缺失或不可执行"; fi
detect_case() {
  local argv="$1" want="$2" out rc
  out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" APT_PANE_ARGV="$argv" APT_DETECT_NO_PARENT=1 bash "$DETECT" 2>/dev/null)"; rc=$?
  if [ "$out" = "$want" ] && [ "$rc" = 0 ]; then ok "harness-detect: [$argv] ⇒ $want"; else bad "harness-detect: [$argv] ⇒ [$out] rc=$rc（期望 $want rc=0）"; fi
  return 0
}
if [ -x "$DETECT" ]; then
  for h in $(META_GET MATRIX_KEYS); do
    detect_case "$h" "$h"
  done
  detect_case "node /x/bin/cbc -c" codebuddy
  unknown_out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" APT_PANE_ARGV="/usr/bin/vim" APT_DETECT_NO_PARENT=1 bash "$DETECT" 2>/dev/null)"; unknown_rc=$?
  if [ "$unknown_out" = "unknown" ] && [ "$unknown_rc" = 1 ]; then ok "harness-detect: 判不出 ⇒ unknown（rc=1）"; else bad "harness-detect: 判不出时应输出 unknown 且 rc=1（实得 out=$unknown_out rc=$unknown_rc）"; fi
  # 跨 pane 判定不得借用调用者自己的环境标记（2026-11-22 实测事故：裸 bash pane ⇒ hermes）
  foreign_out="$(HERMES_SESSION_ID=probe APT_PANE_ARGV="/bin/bash" bash "$DETECT" --pane w9:p9 2>/dev/null)"; foreign_rc=$?
  if [ "$foreign_out" = "unknown" ] && [ "$foreign_rc" = 1 ]; then ok "harness-detect: 外部 pane（裸 shell）⇒ unknown，不借用调用者环境"; else bad "harness-detect: 判定外部 pane 时借用了调用者环境标记（实得 out=$foreign_out rc=$foreign_rc）"; fi
  # 判定本会话时环境标记仍须有效（别把 ③ 一起废掉）
  # 用 env -i 隔离调用方自身的 harness 标记（2026-11-26：宿主跑在 pi 里，PI_* 会让本会话被判成 pi，
  # 使该用例误红；用例意图是「只有 hermes 标记时应判 hermes」，故须清空调用方环境）
  self_out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" HERMES_SESSION_ID=probe APT_DETECT_NO_PARENT=1 bash "$DETECT" 2>/dev/null)"
  if [ "$self_out" = "hermes" ]; then ok "harness-detect: 本会话仍按环境标记判 hermes"; else bad "harness-detect: 本会话环境标记失效（实得 out=$self_out）"; fi
fi
# cbc / codebuddy pane 门铃直发判据（只认目标 pane 的 argv，不读发方 $APT_HARNESS）
LIB="$SCRIPT_DIR/lib-apt.sh"
if [ -f "$LIB" ]; then
  cbc_case() {
    local argv="$1" want="$2" rc
    APT_PANE_ARGV="$argv" bash -c '. "$1"; apt_pane_is_cbc probe >/dev/null 2>&1' _ "$LIB"; rc=$?
    if [ "$rc" = "$want" ]; then ok "apt_pane_is_cbc: [$argv] ⇒ rc=$rc"; else bad "apt_pane_is_cbc: [$argv] ⇒ rc=$rc（期望 $want）"; fi
    return 0
  }
  cbc_case "node /x/bin/cbc -c"                       0
  cbc_case "/x/bin/codebuddy --permission-mode auto" 0
  cbc_case "node /x/bin/pi --approve"                1
  cbc_case "/usr/bin/vim"                            1
else
  bad "缺 lib-apt.sh，cbc 门铃判据无法自测"
fi
# 收件箱方向矩阵自测（BACKLOG A5）：ops/comms.md 的允许方向表必须由 send-msg.sh 强制，
# 非法方向 rc=2 且不落盘。用 --check-dir，只跑校验、无副作用。
SEND="$SCRIPT_DIR/send-msg.sh"
# 正文用临时非空文件：send-msg.sh 在 --worktree 之后校验正文（不可读/空即 rc=2），
# 用 /dev/null 会让合法方向也被判 2。--check-dir 在落盘前早退，故不会产生收件箱副作用。
_PROBE_BODY="$(mktemp "${TMPDIR:-/tmp}/apt-probe.XXXXXX")"
trap 'rm -f "$_PROBE_BODY"' EXIT
printf 'probe\n' > "$_PROBE_BODY"
dir_case() {
  local to="$1" from="$2" want="$3" rc
  bash "$SEND" "$to" "$from" probe "$_PROBE_BODY" --worktree "path:$SCRIPT_DIR/../.." --check-dir >/dev/null 2>&1; rc=$?
  if [ "$rc" = "$want" ]; then ok "send-msg 方向: $from -> $to ⇒ rc=$rc"; else bad "send-msg 方向: $from -> $to ⇒ rc=$rc（期望 $want）"; fi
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
    printf 'apt-dm-helper\t%s\th-dm\tclaudecode\tdm-bcr-helper\tt\tm\t0\n' "$_hr_dir" > "$_hr_dir/.apt/panes.tsv"
    hr_out="$(cd "$_hr_dir" && ORCA_TERMINAL_HANDLE=h-dm APT_PLATFORM=orca \
      bash "$REPORT" apt-dm "$_hr_dir/body.md" --dry-run 2>&1)"; hr_rc=$?
    if [ "$hr_rc" = 0 ] && case "$hr_out" in *"apt-dm-helper2apt-dm"*) true;; *) false;; esac; then
      ok "helper 回报方向：title=dm-bcr-helper + role 列=apt-dm-helper ⇒ rc=0"
    else
      bad "helper 回报方向：显示名解耦后 rc=$hr_rc（应 0）：$hr_out"
    fi
    # 负控：role 列写成显示名（丢掉规范身份）⇒ 拒绝
    printf 'dm-bcr-helper\t%s\th-dm\tclaudecode\tdm-bcr-helper\tt\tm\t0\n' "$_hr_dir" > "$_hr_dir/.apt/panes.tsv"
    hr_bad="$(cd "$_hr_dir" && ORCA_TERMINAL_HANDLE=h-dm APT_PLATFORM=orca \
      bash "$REPORT" apt-dm "$_hr_dir/body.md" --dry-run 2>&1)"; hr_bad_rc=$?
    if [ "$hr_bad_rc" = 2 ]; then
      ok "helper 回报方向负控：role 列=dm-bcr-helper ⇒ rc=2"
    else
      bad "helper 回报方向负控：role 列=dm-bcr-helper 时 rc=$hr_bad_rc（应 2）：$hr_bad"
    fi
    rm -rf "$_hr_dir"
  fi
  # 退役的 apt-dl{n} 不得复活：作为收方或发方都应被拒
  dir_case apt-dl1      apt-dir         2
  dir_case apt-dir   apt-dl1            2
  dir_case apt-am       apt-dm             2
  dir_case apt-dm       apt-am             2
  # 工单 04：旧测试经理角色已改名；TE 作为 TM 子代理仍无收件箱、无 pane。
  # 方向规则对旧角色名地址一律按**未知角色**拒绝，作为收方或发方都应 rc=2。
  # A8b 残留门扫全仓，直写旧角色名会自中；拼出地址既避开它，也证明「只认字符不认构造」。
  gone_tl="apt-""t""l"
  dir_case "$gone_tl"   apt-dir            2
  dir_case apt-dir      "$gone_tl"         2
  dir_case apt-te       apt-dir            2
  dir_case apt-dir      apt-te             2
  dir_case apt-dm       apt-dm             2
  # 2026-12-07 用户裁定（最终）：测试线整条归产品侧 —— DIR 派 TM、TM 回报 DIR（双向）；
  # 2026-12-14 用户裁定：direct_dm_tm_allowed 放开 —— DM ↔ TM 有消息边（测试结论直达），
  # 派发边不变（DM 仍不派 TM）；AM 仍不直连 TM。
  # 注意 dir_case 的参数序是 (to, from, want)：第一列是收方。
  dir_case apt-tm apt-dir          0
  dir_case apt-dir         apt-tm 0
  dir_case apt-dm          apt-tm 0
  dir_case apt-tm apt-dm          0
  dir_case apt-am          apt-tm 2
  # 2026-12-16 direct_message_edges 推广：DE↔TM、DE↔apt-spec-reviewer 跨线只读/结论直连；
  # 派发边不变（DE 不派活、reviewer 仍只由 DM 派、TM 仍由 DIR 派），其余跨线仍拒。
  dir_case apt-tm              apt-de              0
  dir_case apt-de              apt-tm              0
  dir_case apt-spec-reviewer   apt-de              0
  dir_case apt-de              apt-spec-reviewer  0
  dir_case apt-de              apt-dm              2
  dir_case apt-dm              apt-spec-reviewer   2
  dir_case apt-spec-reviewer   apt-tm              2
  dir_case apt-de              apt-dir             2
  dir_case apt-am              apt-de              2
  dir_case apt-de              apt-de              2
else
  bad "缺 send-msg.sh，方向矩阵无法自测"
fi

exit "$fail"
