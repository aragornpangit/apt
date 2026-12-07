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

# ---------- P4 真探测（不隔离；判不出就跳过，不让环境差异变成假红）----------
detected="$(bash "$HERE/../apt-dir/scripts/harness-detect.sh" 2>/dev/null || true)"
if [ -n "$detected" ] && [ "$detected" != unknown ]; then
  out="$(dry "$T" plain_ctx)"
  if case "$out" in *"来源=detected"*) true;; *) false;; esac \
     && case "$out" in *"harness=$detected"*) true;; *) false;; esac; then
    ok "P4 本机 detect=$detected ⇒ 来源=detected 且 harness 与 detect 一致"
  else
    bad "P4 输出：$out"
  fi
else
  printf 'SKIP  P4 本机 harness-detect 判不出（%s），不制造环境依赖的红\n' "${detected:-空}"
fi

printf -- '---- %d passed, %d failed ----\n' "$pass" "$fail"
[ "$fail" = 0 ]
