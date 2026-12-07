#!/usr/bin/env bash
# test_spawn_helper.sh —— helper 继承本体 harness 的自证（2026-12-07 修 D4）。
#
# 背景 bug：spawn-helper.sh 原写 `HARNESS="$(apt_harness_name "$HARNESS_ARG")"`，
# 而 apt_harness_name 的回落链是「显式参数 ⇒ $APT_HARNESS ⇒ codebuddy」，
# 全仓没有任何地方设置 APT_HARNESS ⇒ helper 恒被起成 codebuddy，与本体 harness 不符
# （技能加载方式、权限档全错）。修法：显式 > 进程事实（harness-detect）> 注册表 > 默认。
#
# 判据（四项，全部只用 --dry-run，不起任何真实 pane）：
#   P1 显式 --harness codex        ⇒ 来源=explicit，命令行含 codex
#   P2 注册表第 1 列=apt-dm 第 4 列=claudecode + 无 harness 上下文 ⇒ 来源=registry，命令含 claude
#   P3 无注册表 + 无 harness 上下文 ⇒ 来源=default，命令含 codebuddy，stderr 有回落告警
#   P4 本机不隔离 ⇒ 来源=detected（只在能判出时断言，unknown 时跳过，不制造环境依赖的红）
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
SPAWN="$HERE/../apt-dir/scripts/spawn-helper.sh"
[ -f "$SPAWN" ] || { echo "缺 $SPAWN"; exit 1; }

pass=0; fail=0
ok()  { printf 'PASS  %s\n' "$1"; pass=$((pass + 1)); }
bad() { printf 'FAIL  %s\n' "$1"; fail=$((fail + 1)); }

# 「无 harness 上下文」构造器：harness-detect 的四条判据要逐个掐掉——
#   ① $APT_HARNESS ② herdr argv ③ 环境精确标记 ④ 父进程链（APT_DETECT_NO_PARENT=1）。
# 只设 APT_DETECT_NO_PARENT=1 是不够的：③ 仍在，本机会命中 CLAUDECODE=1 判成 claudecode。
no_ctx() {
  env -u APT_HARNESS -u CLAUDECODE -u CLAUDE_CODE_ENTRYPOINT -u PI_CODING_AGENT \
      -u CODEBUDDY_SETTINGS -u CODEBUDDY_CODE_MAX_CONCURRENT_SUBAGENTS \
      -u CODEX_HOME -u CODEX_SANDBOX -u CODEX_THREAD_ID \
      -u HERMES_SESSION_ID -u HERMES_HOME \
      -u OPENCODE -u OPENCODE_CONFIG -u OPENCODE_CONFIG_CONTENT \
      APT_DETECT_NO_PARENT=1 APT_PLATFORM=orca ORCA_CLI_COMMAND=/bin/true "$@"
}

# 保留真实探测（只清掉 $APT_HARNESS，避免外部注入影响断言）。
plain_ctx() {
  env -u APT_HARNESS APT_PLATFORM=orca ORCA_CLI_COMMAND=/bin/true "$@"
}

# 平台固定成 orca（helper 只在 herdr/orca 下存在），把 orca CLI 换成 /bin/true 只为让
# command -v 通过；--dry-run 下不会真的调用它。
dry() {  # <cwd> <wrapper> [spawn 参数…]
  local cwd="$1" wrap="$2"; shift 2
  ( cd "$cwd" && "$wrap" bash "$SPAWN" apt-dm probe --dry-run "$@" 2>&1 )
}

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

# ---------- P1 显式 ----------
out="$(dry "$T" no_ctx --harness codex)"; rc=$?
if [ "$rc" = 0 ] && case "$out" in *"来源=explicit"*) true;; *) false;; esac \
   && case "$out" in *"harness=codex"*) true;; *) false;; esac; then
  ok "P1 --harness codex ⇒ 来源=explicit，harness=codex"
else
  bad "P1 rc=$rc 输出：$out"
fi

# ---------- P2 注册表 ----------
T2="$(mktemp -d)"
mkdir -p "$T2/.apt"
# 8 列制表符分隔：role/worktree_path/handle/harness/title/tabId/leafId/created_ts
printf 'apt-dm\t%s\th-dm\tclaudecode\ttitle\tt1\tl1\t0\n' "$T2" > "$T2/.apt/panes.tsv"
out="$(dry "$T2" no_ctx)"; rc=$?
if [ "$rc" = 0 ] && case "$out" in *"来源=registry"*) true;; *) false;; esac \
   && case "$out" in *"harness=claudecode"*) true;; *) false;; esac \
   && case "$out" in *"-- claude"*) true;; *) false;; esac \
   && case "$out" in *"bili codebuddy"*) false;; *) true;; esac; then
  ok "P2 无 harness 上下文 + 注册表 harness=claudecode ⇒ 来源=registry，命令含 claude 不含 codebuddy"
else
  bad "P2 rc=$rc 输出：$out"
fi
rm -rf "$T2"

# ---------- P3 默认回落 ----------
T3="$(mktemp -d)"
out="$(dry "$T3" no_ctx)"; rc=$?
if [ "$rc" = 0 ] && case "$out" in *"来源=default"*) true;; *) false;; esac \
   && case "$out" in *"harness=codebuddy"*) true;; *) false;; esac \
   && case "$out" in *"已回落 codebuddy"*) true;; *) false;; esac; then
  ok "P3 无 harness 上下文 + 无注册表 ⇒ 来源=default，回落 codebuddy 且 stderr 有告警"
else
  bad "P3 rc=$rc 输出：$out"
fi
rm -rf "$T3"

# ---------- P4 真探测（用 APT_PANE_ARGV 注入进程事实，避免父进程链深度随调用者变化）----------
# harness-detect.sh 头注明 $APT_PANE_ARGV 是机检逃生舱，优先级仅次于 $APT_HARNESS。
out="$(cd "$T" && env -u APT_HARNESS APT_PANE_ARGV='claude --dangerously-skip-permissions' \
        APT_PLATFORM=orca ORCA_CLI_COMMAND=/bin/true \
        bash "$SPAWN" apt-dm probe --dry-run 2>&1)"
if case "$out" in *"来源=detected"*) true;; *) false;; esac \
   && case "$out" in *"harness=claudecode"*) true;; *) false;; esac; then
  ok "P4 进程事实=claude ⇒ 来源=detected 且 harness=claudecode"
else
  bad "P4 输出：$out"
fi

# ---------- F6 测试夹具：最小 fake orca，只回 terminal list --json ----------
fake_orca_bin() { # $1=临时目录；回显 orca 可执行路径
  local d="$1/bin"; mkdir -p "$d"
  cat > "$d/orca" <<'PY'
#!/usr/bin/env python3
import json, os, sys
args = sys.argv[1:]
try: terms = json.load(open(os.environ["FAKE_STATE"]))
except Exception: terms = []
if args[:2] == ["terminal", "list"]:
    print(json.dumps({"result": {"terminals": terms}}))
elif args[:2] == ["terminal", "create"]:
    print(json.dumps({"result": {"terminal": {"handle": "h-helper", "paneTitle": "x", "tabId": "t", "leafId": "l"}}}))
PY
  chmod +x "$d/orca"
  printf '%s' "$d/orca"
}
# 统一调用：spawner pane 名 / agentIdentity 由 FAKE_STATE 注入
f6run() { # $1=临时目录  $2=state json  [spawn 参数…]
  local d="$1" state="$2"; shift 2
  local bin; bin="$(fake_orca_bin "$d")"
  printf '%s' "$state" > "$d/state.json"
  ( cd "$d" && ORCA_CLI_COMMAND="$bin" FAKE_STATE="$d/state.json" \
      ORCA_TERMINAL_HANDLE=h-spawn APT_PLATFORM=orca \
      bash "$SPAWN" apt-dm probe --dry-run "$@" 2>&1 )
}

# ---------- F6-1 pane 名 = 派生者 pane 名 + -helper ----------
T6="$(mktemp -d)"
out="$(f6run "$T6" '[{"handle":"h-spawn","paneTitle":"dm-bcr","agentIdentity":"claude"}]')"
if case "$out" in *"--title dm-bcr-helper"*) true;; *) false;; esac \
   && case "$out" in *"identity=apt-dm-helper"*) true;; *) false;; esac; then
  ok "F6-1 paneTitle=dm-bcr-helper，规范身份仍 apt-dm-helper"
else
  bad "F6-1 输出：$out"
fi
rm -rf "$T6"

# ---------- F6-2 agentIdentity=pi ⇒ harness=pi-coding-agent（优先于 detect）----------
T7="$(mktemp -d)"
out="$(f6run "$T7" '[{"handle":"h-spawn","paneTitle":"dm-bcr","agentIdentity":"pi"}]')"
if case "$out" in *"来源=agentIdentity"*) true;; *) false;; esac \
   && case "$out" in *"harness=pi-coding-agent"*) true;; *) false;; esac \
   && case "$out" in *"bili pi"*) true;; *) false;; esac; then
  ok "F6-2 agentIdentity=pi ⇒ 来源=agentIdentity，harness=pi-coding-agent，命令含 bili pi"
else
  bad "F6-2 输出：$out"
fi
rm -rf "$T7"

# ---------- F6-2b agentIdentity 无法归一 ⇒ 下一档（不失败）----------
T8="$(mktemp -d)"
out="$(f6run "$T8" '[{"handle":"h-spawn","paneTitle":"dm-bcr","agentIdentity":"unknown-xyz"}]')"
if case "$out" in *"无法归一"*) true;; *) false;; esac \
   && case "$out" in *"来源=detected"*|*"来源=registry"*|*"来源=default"*) true;; *) false;; esac; then
  ok "F6-2b agentIdentity 无法归一 ⇒ 警告后按下一档继承"
else
  bad "F6-2b 输出：$out"
fi
rm -rf "$T8"

# ---------- F6-3 非 first_prompt 不重复发 HARNESS_CMD ----------
T9="$(mktemp -d)"
out="$(f6run "$T9" '[{"handle":"h-spawn","paneTitle":"dm-bcr","agentIdentity":"codex"}]' --harness codebuddy)"
# codebuddy 非 first_prompt：create --command 已启动，dry 只需一条 send（技能提示词）
send_lines="$(printf '%s\n' "$out" | grep -c '^+ \[dry\] send ' || true)"
if [ "$send_lines" = "1" ] \
   && case "$out" in *"harness 已由 create --command 启动"*) true;; *) false;; esac; then
  ok "F6-3 非 first_prompt 只发技能提示词（1 条 send，不再发 HARNESS_CMD）"
else
  bad "F6-3 send 段数=$send_lines，输出：$out"
fi
rm -rf "$T9"

# ---------- A6-1：显示名解耦后 helper 回报仍成功（派得出，也要收得回）----------
TA="$(mktemp -d)"
mkdir -p "$TA/.apt"; printf 'helper 回报正文\n' > "$TA/body.md"
REPORT="$HERE/../apt-dir/scripts/helper-report.sh"
# 注册表：role 列=规范身份 apt-dm-helper，title 列=显示名 dm-bcr-helper
printf 'apt-dm-helper\t%s\th-dm\tclaudecode\tdm-bcr-helper\tt\tl\t0\n' "$TA" > "$TA/.apt/panes.tsv"
out="$(cd "$TA" && ORCA_TERMINAL_HANDLE=h-dm APT_PLATFORM=orca \
  bash "$REPORT" apt-dm "$TA/body.md" --dry-run 2>&1)"; rc=$?
if [ "$rc" = 0 ] && case "$out" in *"apt-dm-helper2apt-dm"*) true;; *) false;; esac; then
  ok "A6-1 role=apt-dm-helper + title=dm-bcr-helper ⇒ helper 回报 rc=0"
else
  bad "A6-1 helper 回报 rc=$rc（应 0）：$out"
fi
# 负控：role 列写成显示名（丢掉规范身份）⇒ 拒绝
printf 'dm-bcr-helper\t%s\th-dm\tclaudecode\tdm-bcr-helper\tt\tl\t0\n' "$TA" > "$TA/.apt/panes.tsv"
out="$(cd "$TA" && ORCA_TERMINAL_HANDLE=h-dm APT_PLATFORM=orca \
  bash "$REPORT" apt-dm "$TA/body.md" --dry-run 2>&1)"; rc=$?
if [ "$rc" = 2 ]; then
  ok "A6-1 负控 role 列=dm-bcr-helper ⇒ helper 回报 rc=2"
else
  bad "A6-1 负控 rc=$rc（应 2）：$out"
fi
# 第二入口：注册表完全缺失 ⇒ 回落 paneTitle，剥掉 -helper 还原规范身份
rm -f "$TA/.apt/panes.tsv"
out="$(cd "$TA" && ORCA_TERMINAL_HANDLE=h-dm ORCA_PANE_TITLE=apt-dm-helper APT_PLATFORM=orca \
  bash "$REPORT" apt-dm "$TA/body.md" --dry-run 2>&1)"; rc=$?
if [ "$rc" = 0 ] && case "$out" in *"apt-dm-helper2apt-dm"*) true;; *) false;; esac; then
  ok "A6-1 无注册表 + paneTitle=apt-dm-helper ⇒ 还原规范身份 rc=0"
else
  bad "A6-1 无注册表回落 rc=$rc（应 0）：$out"
fi
out="$(cd "$TA" && ORCA_TERMINAL_HANDLE=h-dm ORCA_PANE_TITLE=dm-bcr-helper APT_PLATFORM=orca \
  bash "$REPORT" apt-dm "$TA/body.md" --dry-run 2>&1)"; rc=$?
if [ "$rc" = 2 ]; then
  ok "A6-1 无注册表 + 显示名 dm-bcr-helper ⇒ 还原不出规范身份 rc=2"
else
  bad "A6-1 显示名回落 rc=$rc（应 2）：$out"
fi
rm -rf "$TA"

printf -- '---- %d passed, %d failed ----\n' "$pass" "$fail"
[ "$fail" = 0 ]
