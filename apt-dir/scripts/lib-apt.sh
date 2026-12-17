#!/usr/bin/env bash
# apt 脚本公共库：工作树根 / 角色解析 / pane 查询。被各脚本 source，不单独执行。
# 用法：DIR="$(cd -P "$(dirname "$0")" && pwd -P)"; . "$DIR/lib-apt.sh"
# 目的：同一判据只有一份实现 —— 复制粘贴出来的副本已经分叉过（dry-run 守卫、fail-closed 修复各漏一处）。

# 本库所在目录（source 时解析一次；用于拼「同目录脚本」的绝对路径，免受调用方后续 cd 影响）
APT_SCRIPTS_DIR_REAL="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
APT_SCRIPTS_DIR="$APT_SCRIPTS_DIR_REAL"

# 载入 .env（内网端点等环境私有配置；不覆盖已存在的环境变量）
# 查找顺序：$APT_ENV_FILE → <项目根>/.env → <技能仓根>/.env
apt_load_env() {
  local f="${APT_ENV_FILE:-}"
  if [ -z "$f" ]; then
    local root; root="$(apt_root 2>/dev/null || true)"
    for cand in "$root/.env" "$APT_SCRIPTS_DIR/../../.env"; do
      [ -n "$cand" ] && [ -f "$cand" ] && { f="$cand"; break; }
    done
  fi
  [ -n "$f" ] && [ -f "$f" ] || return 0
  # 只用 KEY=VALUE 行；已导出的环境变量优先（.env 不覆盖）
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|\#*) continue ;; esac
    case "$line" in *=*) ;; *) continue ;; esac
    local k="${line%%=*}" v="${line#*=}"
    case "$k" in [A-Za-z_][A-Za-z0-9_]*) ;; *) continue ;; esac
    # 去掉值两端可能的引号
    case "$v" in \"*\") v="${v#\"}"; v="${v%\"}" ;; \'*\') v="${v#\'}"; v="${v%\'}" ;; esac
    if [ -z "${!k:-}" ]; then export "$k=$v"; fi
  done < "$f"
}

# 主工作树根：git common dir 的父目录（在 worktree 里跑也指回主树）；非 git 目录回退当前目录
apt_root() {
  local r
  r="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
  if [ -n "$r" ]; then
    case "$r" in */.git) r="${r%/.git}" ;; esac
    printf '%s' "$r"
  else
    git rev-parse --show-toplevel 2>/dev/null || pwd
  fi
}

# apt 脚本目录的绝对路径 —— 任意 CWD 都能解析，包括 worktree 内。
#
# 为什么需要（2026-11-17 修）：角色技能原先让子代理跑相对路径 `apt-dir/scripts/*.sh`，
# 但 DE 的工作目录是 `<主工作树>/.worktrees/<ticket>`（独立 checkout，里面没有 apt-dir/）
# ⇒ 每个角色开工第一条命令就「没有那个文件或目录」，随后按纪律回报「环境探测失败」。
#
# 解析顺序：
#   ① $APT_SCRIPTS_OVERRIDE（显式覆盖）
#   ② <主工作树根>/apt-dir/scripts —— 安装器把脚本铺在项目根的 apt-dir/ 下；
#      主工作树根 = git common dir 的父目录，在 worktree 里也指回主树
#   ③ 本库自身所在目录（技能仓内直接跑脚本时的兜底）
apt_scripts_dir() {
  local root cand
  if [ -n "${APT_SCRIPTS_OVERRIDE:-}" ]; then
    printf '%s' "$APT_SCRIPTS_OVERRIDE"; return 0
  fi
  root="$(apt_root 2>/dev/null || true)"
  if [ -n "$root" ]; then
    cand="$root/apt-dir/scripts"
    [ -d "$cand" ] && { printf '%s' "$(cd -P "$cand" && pwd -P)"; return 0; }
  fi
  printf '%s' "$APT_SCRIPTS_DIR_REAL"
}

# 角色解析：参数（空或 "-"）⇒ $APT_ROLE ⇒ $APT_PANE_ROLE ⇒ herdr pane label
apt_role() {
  local r="${1:-}" pane
  case "$r" in ""|-) r="${APT_ROLE:-}" ;; esac
  if [ -z "$r" ] && [ -n "${APT_PANE_ROLE:-}" ]; then r="$APT_PANE_ROLE"; fi
  if [ -z "$r" ] && [ -n "${HERDR_PANE_ID:-}" ]; then
    pane="$(apt_herdr pane list --workspace "${HERDR_WORKSPACE_ID:-}" 2>/dev/null \
      | jq -r --arg p "$HERDR_PANE_ID" '.result.panes[]? | select(.pane_id==$p) | .label' 2>/dev/null | head -1 || true)"
    r="$pane"
  fi
  printf '%s' "$r"
}

# herdr 查询统一入口。$APT_HERDR_SOCKET_PATH 可显式指定当前 workspace 的 socket；
# 其余情况沿用 herdr 的 session 发现。
apt_herdr() {
  # 惰性自愈（2026-11-06 第八十八次）：第一次调用时若当前 herdr 环境连不上，
  # 先按 apt_herdr_env_fix 修正 socket/session —— codex 的常驻 shell 会带着
  # 已废弃 session 的 HERDR_* 进来，裸 `herdr` 每次都失败。用一个哨兵变量防递归。
  if [ -z "${APT_HERDR_BOOTSTRAPPED:-}" ]; then
    APT_HERDR_BOOTSTRAPPED=1
    apt_herdr_env_fix >/dev/null 2>&1 || true
  fi
  if [ -n "${APT_HERDR_SOCKET_PATH:-}" ]; then
    HERDR_SOCKET_PATH="$APT_HERDR_SOCKET_PATH" HERDR_ENV=1 herdr "$@" 2>/dev/null
  else
    HERDR_ENV=1 herdr "$@" 2>/dev/null
  fi
}

# 修正本进程的 herdr 环境（2026-11-06 第八十三次，codex 实证）。
#
# 为什么必须单独一个函数：`pane="$(apt_pane_by_label …)"` 是**子 shell**，函数内的 export
# 传不回父进程 ⇒ 会出现「查到了 pane、发送却仍走陈旧 socket」（实测：codex 第三级查到
# w9:p1 后，随后 herdr agent prompt 仍报 bcr-nihui server_not_running）。
# ⇒ 需要修正时，必须在**父 shell**里先调本函数，再调 apt_pane_by_label。
#
# 判据（都不猜）：当前 $HERDR_SOCKET_PATH 连得上且该 workspace 有 pane ⇒ 不动；
# 否则遍历 $HOME/.config/herdr/sessions/*/herdr.sock，取「含目标 label 且 cwd==$PWD」的唯一命中。
apt_herdr_env_fix() {
  local want="${1:-}" sock sess hit cnt pwd_real
  if [ -n "${HERDR_SOCKET_PATH:-}" ] && [ -S "${HERDR_SOCKET_PATH:-}" ]; then
    if apt_herdr pane list --workspace "${HERDR_WORKSPACE_ID:-}" 2>/dev/null | jq -e '(.result.panes // []) | length > 0' >/dev/null 2>&1; then
      return 0
    fi
  fi
  pwd_real="$(pwd -P 2>/dev/null || pwd)"
  # 二级：祖先进程环境（2026-11-06 实测：codex 进程自身 environ 是正确的 w9/bcr-nh，
  # 只有它复用的常驻 shell 带旧值）⇒ 向上找第一个带可用 HERDR_SOCKET_PATH 的祖先，
  # 校验 socket 存在且该 session 的 pane 列表包含它的 HERDR_PANE_ID（或非空）。
  local ap="$PPID" ai=0 avals asock apane ajson aws
  while [ "$ai" -lt 6 ] && [ -n "$ap" ] && [ "$ap" -gt 1 ]; do
    if [ -r "/proc/$ap/environ" ]; then
      avals="$(tr '\0' '\n' < "/proc/$ap/environ" 2>/dev/null || true)"
      asock="$(printf '%s\n' "$avals" | sed -n 's/^HERDR_SOCKET_PATH=//p' | head -1)"
      apane="$(printf '%s\n' "$avals" | sed -n 's/^HERDR_PANE_ID=//p' | head -1)"
      if [ -n "$asock" ] && [ -S "$asock" ]; then
        ajson="$(HERDR_SOCKET_PATH="$asock" HERDR_ENV=1 herdr pane list 2>/dev/null || true)"
        if [ -n "$apane" ]; then
          printf '%s' "$ajson" | jq -e --arg p "$apane" '[.result.panes[]? | select(.pane_id==$p)] | length > 0' >/dev/null 2>&1 || { ap="$(ps -o ppid= -p "$ap" 2>/dev/null | tr -d ' ')"; ai=$((ai + 1)); continue; }
        else
          printf '%s' "$ajson" | jq -e '(.result.panes // []) | length > 0' >/dev/null 2>&1 || { ap="$(ps -o ppid= -p "$ap" 2>/dev/null | tr -d ' ')"; ai=$((ai + 1)); continue; }
        fi
        aws="$(printf '%s' "$ajson" | jq -r --arg p "$apane" '[.result.panes[]? | select(.pane_id==$p) | .workspace_id] | unique | if length==1 then .[0] else empty end' 2>/dev/null || true)"
        export APT_HERDR_SOCKET_PATH="$asock"
        export HERDR_SOCKET_PATH="$asock"
        export HERDR_SESSION="$(basename "$(dirname "$asock")")"
        [ -n "$aws" ] && export HERDR_WORKSPACE_ID="$aws"
        [ -n "$apane" ] && export HERDR_PANE_ID="$apane"
        return 0
      fi
    fi
    ap="$(ps -o ppid= -p "$ap" 2>/dev/null | tr -d ' ')"
    ai=$((ai + 1))
  done

  # 三级：无目标 label 时（脚本级自愈）：按「pid 的 cwd」定位 session + workspace，
  # 命中必须唯一（多命中一律不猜）。比「恰好一个 session」精确：本机常有 10 个 session。
  if [ -z "$want" ]; then
    local cand="" cws="" n_ok=0 json hit
    for sock in "$HOME"/.config/herdr/sessions/*/herdr.sock; do
      [ -S "$sock" ] || continue
      sess="$(basename "$(dirname "$sock")")"
      json="$(HERDR_SESSION="$sess" HERDR_SOCKET_PATH="$sock" HERDR_ENV=1 herdr pane list 2>/dev/null || true)"
      hit="$(printf '%s' "$json" | jq -r --arg c "$pwd_real" '[.result.panes[]? | select(((.cwd // "")|sub("/$";""))==$c)] | length' 2>/dev/null || echo 0)"
      [ "${hit:-0}" -gt 0 ] || continue
      n_ok=$((n_ok + 1))
      cand="$sock"
      cws="$(printf '%s' "$json" | jq -r --arg c "$pwd_real" '[.result.panes[]? | select(((.cwd // "")|sub("/$";""))==$c) | .workspace_id] | unique | if length==1 then .[0] else empty end' 2>/dev/null || true)"
    done
    [ "$n_ok" = "1" ] || return 1
    export APT_HERDR_SOCKET_PATH="$cand"
    export HERDR_SOCKET_PATH="$cand"
    export HERDR_SESSION="$(basename "$(dirname "$cand")")"
    [ -n "$cws" ] && export HERDR_WORKSPACE_ID="$cws"
    return 0
  fi
  for sock in "$HOME"/.config/herdr/sessions/*/herdr.sock; do
    [ -S "$sock" ] || continue
    sess="$(basename "$(dirname "$sock")")"
    if [ -n "$want" ]; then
      hit="$(HERDR_SESSION="$sess" HERDR_SOCKET_PATH="$sock" HERDR_ENV=1 herdr pane list 2>/dev/null \
        | jq -r --arg l "$want" --arg c "$pwd_real" \
            '.result.panes[]? | select(.label==$l and ((.cwd // "")|sub("/$";""))==$c) | .pane_id' 2>/dev/null || true)"
      cnt="$(printf '%s\n' "$hit" | sed '/^$/d' | wc -l | tr -d ' ')"
      if [ "$cnt" != "1" ]; then continue; fi
    fi
    export APT_HERDR_SOCKET_PATH="$sock"
    export HERDR_SOCKET_PATH="$sock"
    export HERDR_SESSION="$sess"
    return 0
  done
  return 1
}

# pane label -> pane id（不存在给空；herdr 不可用也给空）
#
# 匹配顺序（2026-11-05 第八十一次：多 harness 同 workspace 场景）：
#   ① 精确 label == <角色名>（契约默认写法）
#   ② 否则按「<角色名>-*」前缀回退（如 apt-dir-pi-coding-agent / apt-dm-pi-coding-agent；多套团队同 workspace 时用）
#     回退**必须唯一**：命中多个 ⇒ 给空（不猜，调用方按「label 不符 ⇒ 停下问用户」处置）
apt_pane_by_label() {
  local want="$1" out id hits n
  out="$(apt_herdr pane list --workspace "${HERDR_WORKSPACE_ID:-}" 2>/dev/null || true)"
  id="$(printf '%s' "$out" | jq -r --arg l "$want" '.result.panes[]? | select(.label==$l) | .pane_id' 2>/dev/null | head -1 || true)"
  [ -n "$id" ] && { printf '%s' "$id"; return 0; }
  hits="$(printf '%s' "$out" | jq -r --arg p "${want}-" '.result.panes[]? | select((.label // "") | startswith($p)) | .pane_id' 2>/dev/null || true)"
  n="$(printf '%s\n' "$hits" | sed '/^$/d' | wc -l | tr -d ' ')"
  if [ "$n" = "1" ]; then
    printf '%s' "$(printf '%s\n' "$hits" | sed '/^$/d' | head -1)"
    return 0
  fi

  # ③ 跨 session 回退（2026-11-06 第八十三次，codex 实测）：某些 harness（codex）的 shell 工具
  #    复用**常驻 shell 的旧环境**，$HERDR_SOCKET_PATH / $HERDR_WORKSPACE_ID 指向已废弃的 session
  #    ⇒ 上面两级必空。此时遍历 $HOME/.config/herdr/sessions/*/herdr.sock，
  #    按 **当前目录 ＋ 目标 label** 找唯一命中（不猜：多命中一律给空）。
  local pwd_real sock hit cnt
  pwd_real="$(pwd -P 2>/dev/null || pwd)"
  for sock in "$HOME"/.config/herdr/sessions/*/herdr.sock; do
    [ -S "$sock" ] || continue
    hit="$(HERDR_SOCKET_PATH="$sock" HERDR_ENV=1 herdr pane list 2>/dev/null \
      | jq -r --arg l "$want" --arg c "$pwd_real" \
          '.result.panes[]? | select(.label==$l and ((.cwd // "")|sub("/$";""))==$c) | .pane_id' 2>/dev/null || true)"
    cnt="$(printf '%s\n' "$hit" | sed '/^$/d' | wc -l | tr -d ' ')"
    if [ "$cnt" = "1" ]; then
      local sess; sess="$(basename "$(dirname "$sock")")"
      # 命中即**修正本进程的 herdr 环境**：否则「查到了 pane、发送却仍走陈旧 socket」
      # （2026-11-06 实测：codex 里第三级查到 w9:p1 后，herdr agent prompt 仍报 bcr-nihui server_not_running）。
      export APT_HERDR_SOCKET_PATH="$sock"
      export HERDR_SOCKET_PATH="$sock"
      export HERDR_SESSION="$sess"
      printf '%s' "$(printf '%s\n' "$hit" | sed '/^$/d' | head -1)"
      return 0
    fi
  done
  return 0
}

# ---- Orca 三层识别 -------------------------------------------------------------
# 意图层=paneTitle(+可选 worktree)，寻址层=本次 handle，身份层=orcaSessionId。
# 每次发送都重新执行 resolver；不读台账、title、APT_ORCA_TERMINAL 或上次 handle。
apt_orca_available() { command -v "${ORCA_CLI_COMMAND:-orca}" >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; }

# worktree 维度必带（2026-11-26 用户裁定：门铃默认强制 --worktree）：缺 wt 直接 return 2，
# 不退回全机 terminal list —— 全机同名 pane 是误投的唯一现实来源。
apt_orca_resolve() {
  local pane="${1:-}" wt="${2:-}"
  [ -n "$pane" ] || return 2
  [ -n "$wt" ] || return 2
  [ -x "$APT_SCRIPTS_DIR_REAL/orca-resolve.sh" ] || return 3
  bash "$APT_SCRIPTS_DIR_REAL/orca-resolve.sh" "$pane" "$wt"
}

# pane 的 agent_status（unknown = 该 pane 没有 agent 在跑）
apt_pane_status() {
  apt_herdr pane get "$1" 2>/dev/null \
    | jq -r '.result.pane.agent_status // "unknown"' 2>/dev/null || echo unknown
}

# pane 里前台进程的 argv（空格连接；拿不到给空）
# $APT_PANE_ARGV 可整体覆盖 —— 仅供机检自测判据（与 $APT_HARNESS_CMD 同思路的逃生舱）。
apt_pane_argv() {
  if [ -n "${APT_PANE_ARGV+x}" ]; then printf '%s' "${APT_PANE_ARGV}"; return 0; fi
  apt_herdr pane process-info --pane "$1" 2>/dev/null \
    | jq -r '.result.process_info.foreground_processes[0].argv // [] | join(" ")' 2>/dev/null || true
}

# 目标 pane 的前台 agent 是否是 codebuddy / cbc（按 argv 前几个 token 的 basename 认）。
# 只认收方 pane 的进程事实，不读发方会话的 $APT_HARNESS / 环境标记（那会误判收方）。
# cbc 的 `herdr agent prompt` 会报 agent_not_ready（hook 上报的 cbc 不是 pane 前台进程），
# 门铃须改走 `pane send-text` + `pane send-keys enter`，故调用方要先问本函数。
# 返回：0 = 是 cbc/codebuddy；1 = 不是；2 = 拿不到 argv（无法判定，调用方回退既有门铃逻辑）。
apt_pane_is_cbc() {
  local pane="$1" argv tok n i=0
  argv="$(apt_pane_argv "$pane")"
  [ -n "$argv" ] || return 2
  for tok in $argv; do
    i=$((i + 1)); [ "$i" -gt 3 ] && break
    n="$(basename "$tok" 2>/dev/null || printf '%s' "$tok")"
    case "$n" in
      cbc|codebuddy) return 0 ;;
    esac
  done
  return 1
}

# 该 pane 的前台 harness 是否跑在「自动批准」档位（2026-11-03 第六十三次立规）。
#
# 为什么需要它：apt 全靠 pane 自主跑长任务，一旦 pane 落在 default/manual 档，每次工具调用都撞审批 ——
# 现象是「脚本超时 / 命令失败」（2026-11-03 bcr-nh 实测：33 次工具栏 ASK，脚本本体 57ms 正常，
# 另一 pane 标题直接写着 file-claim.sh 审批超时）。不查档位就查不到根因。
#
# 判据一律读 **argv**，不信屏幕文字：
#   屏幕上的 "auto mode on" 只在手动会话首屏出现，之后被输出顶走；而 argv 是恒定事实。
# 各 harness 的自动档参数 —— 全部以 `<harness> --help` 实测为准（与矩阵 start_cmd 同源）：
#   codebuddy  --permission-mode auto（子代理另配 --subagent-permission-mode auto）
#   claudecode  --dangerously-skip-permissions
#   codex      --dangerously-bypass-approvals-and-sandbox（全放行；-a never 只免审批、仍留沙箱）
#   opencode2   --auto（2026-11-30 起矩阵 start_cmd 已去掉，但 argv 探测仍识别，兼容历史会话）
#   pi-coding-agent --approve（pi --help 无 yolo/审批开关，--approve 即最宽松档）
#   hermes     --yolo
# 返回：0 = 自动档；1 = 非自动档；2 = 拿不到 argv（无法判定，调用方决定是告警还是放过）
apt_pane_auto_mode() {
  local pane="$1" argv tok prev=""
  argv="$(apt_pane_argv "$pane")"
  [ -n "$argv" ] || return 2
  # 逐 token 判，不用 `*"--auto"*` 这种子串匹配 —— 那会把 `--autocompact` 之类误判成自动档。
  for tok in $argv; do
    case "$tok" in
      --permission-mode=auto|--dangerously-skip-permissions|--yolo|--approve) return 0 ;;
      --auto|--dangerously-bypass-approvals-and-sandbox) return 0 ;;
      --ask-for-approval=never) return 0 ;;
      auto) [ "$prev" = "--permission-mode" ] && return 0 ;;
      never) [ "$prev" = "-a" ] || [ "$prev" = "--ask-for-approval" ] && return 0 ;;
    esac
    prev="$tok"
  done
  return 1
}

# 就绪判据：轮询 agent_status 不再是 unknown。
# 不要用 wait-output 匹配屏幕文字 —— 对已在跑的 pane 它会立刻命中历史输出，等于没有判据。
apt_wait_ready() {
  local pane="$1" limit="${2:-60}" i=0 st
  while [ "$i" -lt "$limit" ]; do
    st="$(apt_pane_status "$pane")"
    if [ "$st" != "unknown" ]; then echo "ready ($st): $pane"; return 0; fi
    sleep 1; i=$((i + 1))
  done
  echo "WARN: $pane still unknown after ${limit}s" >&2
  return 1
}

# 生成角色启动说明。技能按 harness 限定名给出，避免 Codex 插件技能短名静默不展开。
apt_skill_prompt() {
  local h="${1:-codebuddy}" name="${2:?apt_skill_prompt <harness> <skill-name>}" extra="${3:-}"
  local label="${4:-$name}" ref tree_mode
  ref="$(apt_skill_ref "$h" "$name")"
  tree_mode="$(apt_tool_mode "$h")"
  if [ "$h" = "codex" ] && [ "$tree_mode" = "herdr" ]; then
    # 2026-12-15：unv-ty + deepseek-v4.1-flash-1017 已验证 spawn_agent / send_message /
    # wait_agent 原生闭环（BACKLOG X3 DONE）。启动文案直接启用原生通道；失败时由
    # harness/codex.md 的当前探测与降级规则处置。
    printf '请立即使用技能 `%s`（%s）。当前 harness 提供 spawn_agent / send_message / wait_agent 时，按契约使用原生 subagent，且只能在本 pane 现有人员架构内派发；原生通道失败时按 `apt-dir/harness/codex.md` 的多 subagent 一节处置，不擅自用 exec 起进程冒充子代理。完全读取并执行技能；角色为 `%s`。%s' \
      "$ref" "$name" "$label" "$extra"
    return 0
  fi
  printf '请立即使用技能 `%s`（%s）。完全读取并执行该技能；角色为 `%s`。%s' \
    "$ref" "$name" "$label" "$extra"
}

# 某技能在当前 harness 的注册名；APT 自身技能不加插件前缀。
apt_skill_ref() {
  local h="${1:-codebuddy}" name="${2:?apt_skill_ref <harness> <skill-name>}" prefix
  if [ "$h" = "codex" ]; then
    skill_policy_ref "$name" || return 1
    return 0
  fi
  prefix="$(apt_harness_field "$h" skill_prefix)"
  if [ -n "$prefix" ]; then printf '%s%s' "$prefix" "$name"; else printf '%s' "$name"; fi
}

# Codex 的注册名取决于当前会话 catalog：配置里有独立条目时是裸名，只有插件时是
# mattpocock-skills:<name>。解析失败回退插件限定名，避免静默变成普通提问。
skill_policy_ref() {
  local name="$1" prefix standalone
  case "$name" in
    apt-*) printf '%s' "$name"; return 0 ;;
  esac
standalone="$(APT_SKILL_NAME="$name" python3 - "${CODEX_HOME:-$HOME/.codex}/config.toml" <<'PY' 2>/dev/null || true
import os, sys, tomllib
try:
    path = sys.argv[1]
    c = tomllib.load(open(path, "rb"))
except Exception:
    c = {}
name = os.environ["APT_SKILL_NAME"]
skills = c.get("skills", {})
enabled = skills.get("enabled", True) if isinstance(skills, dict) else True
for entry in skills.get("config", []) if isinstance(skills, dict) else []:
    if isinstance(entry, dict) and f"/skills/{name}/SKILL.md" in str(entry.get("path", "")):
        enabled = entry.get("enabled", True)
        break
try:
    text = open(path, encoding="utf-8", errors="ignore").read()
except Exception:
    text = ""
if enabled and f"/skills/{name}/SKILL.md" in text:
    print("standalone")
PY
)"
  if [ -n "$standalone" ]; then
    printf '%s' "$name"
    return 0
  fi
  prefix="$(apt_harness_field codex skill_prefix)"
  if [ -n "$prefix" ]; then printf '%s%s' "$prefix" "$name"; else printf '%s' "$name"; fi
}

# 启动器是否支持首轮 prompt；true 时技能与任务必须随启动一次下发。
apt_start_has_first_prompt() {
  [ "$(apt_harness_field "$1" first_prompt)" = "true" ]
}

# harness 白名单与启动命令（默认 codebuddy；备选 pi-coding-agent / opencode2 / codex / claudecode / hermes）。
# 2026-11-03 第六十二次：补齐 claudecode（Claude Code），并把「技能如何被调起」抽成 apt_skill_cmd ——
# 别名表单一来源（2026-12-04 重构阶段 A）：harness-detect.sh（进程事实判定，认 cbc）
# 与 apt_harness_name（技能调用命令生成）此前各写一份，cbc 认证导致同值异判。
# 本函数只做「别名 → canonical」，**不管缺省值、不管 rc** —— 各调用方保留自己的契约。
# canonical 集合：codebuddy|claudecode|codex|pi-coding-agent|opencode2|hermes
apt_canonical_harness() {
  case "${1:-}" in
    codebuddy|claudecode|codex|pi-coding-agent|opencode2|hermes) printf '%s' "$1" ;;
    # cbc 就是 codebuddy CLI（codebuddycli）的进程名，harness-detect 从 argv 拿到它；
    # 归一到 canonical codebuddy —— 不改落点/命令语义。
    cbc)       printf '%s' 'codebuddy' ;;
    pi)        printf '%s' 'pi-coding-agent' ;;
    claude|claude-code) printf '%s' 'claudecode' ;;
    opencode)  printf '%s' 'opencode2' ;;
    hermes-agent) printf '%s' 'hermes' ;;
    *) return 1 ;;
  esac
}

# 六个 harness 的技能发现目录与斜杠写法并不一致，写死一种会在别的 harness 上静默失效。
# 解析优先级：显式参数 ⇒ $APT_HARNESS ⇒ codebuddy。非法值 rc=2（错误写 stderr，便于调用方 fail-fast）。
apt_harness_name() {
  local h="${1:-}" canon=""
  case "$h" in ""|-) h="${APT_HARNESS:-codebuddy}" ;; esac
  canon="$(apt_canonical_harness "$h")" || {
    echo "bad harness: $h (want codebuddy|pi-coding-agent|claudecode|codex|hermes|opencode2)" >&2
    return 2
  }
  printf '%s' "$canon"
}

# 技能调用命令：按 harness 生成「往 pane 里输入的那一行」。
# 前缀**不在这里写死**：由 harness_matrix.yaml 的 slash_prefix 提供（单一来源）。
#   · claudecode / codebuddy / codex ⇒ `/apt-dm`
#   · opencode2                ⇒ `@apt-dm`（仅纯引用生效）
#   · hermes                    ⇒ `/apt-dm`
#   · pi-coding-agent           ⇒ `/skill:apt-dm`
# `pi -p /apt-dm` 不展开；`pi -p /skill:apt-dm` 正常展开 —— 写错前缀会静默变成普通提问。
apt_skill_cmd() {
  local h="${1:-codebuddy}" name="${2:?apt_skill_cmd <harness> <skill-name>}"
  local prefix
  prefix="$(apt_harness_field "$h" slash_prefix)"
  [ -n "$prefix" ] || prefix="/"   # 矩阵不可用时回退 /（仅对 / 系 harness 正确；opencode2/pi-coding-agent 必须读矩阵）
  printf '%s%s' "$prefix" "$name"
}

# 从 harness_matrix.yaml 取字段（经 harness-matrix.sh）；矩阵/依赖不可用时给空、返回非 0。
apt_harness_field() {
  local h="$1" f="$2"
  [ -x "$APT_SCRIPTS_DIR/harness-matrix.sh" ] || return 1
  bash "$APT_SCRIPTS_DIR/harness-matrix.sh" get "$h" "$f" 2>/dev/null
}

# harness 启动命令。$APT_HARNESS_CMD 可整体覆盖（逃生舱：任意 harness / 额外参数）。
# 启动链只做一件事：从 harness_matrix.yaml 取 start_cmd，并**在这里**展开 $APT_SCRIPTS_DIR
# （矩阵里以字面量存放，避免把机器相关绝对路径写进受版本控制的 YAML）。
#
# codebuddy 的 start_cmd 内嵌 `CODEBUDDY_AUTO_REVIEW_TIMEOUT_MS=300000`：auto 模式下每个
# 需审批的工具调用都要过一次复核器（默认 90s 硬上限，含整段会话上下文），企业网关抖动/429 时
# 极易 no verdict ⇒ 整条命令被判失败。用户级 settings.json 的 `env` 块同键兜底，两条路都留。
#
# 注意：`auto-review-model.sh`（本地复核器健康门）**未接入启动链**，它是可选手工脚本；
# 需要时显式运行，或用 APT_HARNESS_CMD 把它前置进启动命令。
# （2026-11-20 修：旧注释把健康门写成启动前必做步骤，与实现不符，① 从未被调用。）
apt_harness_cmd() {
  local h="${1:-codebuddy}"
  if [ -n "${APT_HARNESS_CMD:-}" ]; then printf '%s' "$APT_HARNESS_CMD"; return 0; fi
  local cmd
  cmd="$(apt_harness_field "$h" start_cmd)" || { echo "bad harness: $h" >&2; return 2; }
  [ -n "$cmd" ] || { echo "bad harness: $h" >&2; return 2; }
  # 展开 $APT_SCRIPTS_DIR（矩阵里以字面量存放，避免把机器相关绝对路径写进受版本控制的 YAML）
  printf '%s' "${cmd//\$APT_SCRIPTS_DIR/$APT_SCRIPTS_DIR}"
}

# codex 在 herdr 中若无原生子代理接口，直接内联为单进程 harness；
# 其它容器模式仍走账号配置，不改变普通用户选择。
apt_tool_mode() {
  local h="$1" mode
  mode="$(apt_harness_field "$h" tree_mode)"
  [ -n "$mode" ] || mode='full'
  printf '%s' "$mode"
}

# ---- 收件箱角色白名单：唯一实现 -------------------------------------------
# 只有常驻角色有 inbox；pde/de/ae/reviewer/te 是子代理，由派发者用原生 subagent 起，不经收件箱。
# 这份白名单曾在 send-msg / msg-take / msg-done / spawn-helper / helper-report /
# close-helper 六个脚本里各写一遍 —— lib 头部那句「同一判据只有一份实现」就是为这种分叉写的。
# 2026-11-26 用户裁定（DIR 373）：原测试线收件箱撤销；TE 作为 Full/device add-on 执行子代理存在（lean 无 TE，由 TM 直接执行），仍无收件箱。
# 2026-12-07 用户裁定：apt-tm 改常驻 pane（TM），重新持有收件箱；TE 仍无收件箱。
APT_INBOX_ROLES="${APT_INBOX_ROLES:-apt-dir apt-dm apt-am apt-tm}"

apt_inbox_role_ok() {
  # 判据必须读同一份白名单变量（2026-12-04 清理）：此前 APT_INBOX_ROLES 可被覆盖，
  # 而本函数硬编码三角色 —— 设变量后报错文案承认合法、判据仍拒绝，等于变量失效。
  local want=" $APT_INBOX_ROLES "
  case "$want" in
    *" ${1:-} "*) return 0 ;;
    *) return 1 ;;
  esac
}

# ---- 收件箱目录：前缀由契约命名段决定，存量项目沿用旧前缀 ------------------
# 为什么需要（2026-11-23 实际丢信）：项目改名后 `inbox/` 目录仍是旧前缀
# （`inbox/<旧前缀>dm`），而脚本按当前前缀拼成 `inbox/<新前缀>dm` —— 信落进一个没人读的
# 新目录，发送方还拿到 rc=0。收件箱是**项目内的持久目录**，改名不能靠脚本各自硬编码前缀。
# 本文件与门 NAME 都不写死旧前缀（会被自己扫出来），一律从契约 `naming:` 读。
#
# 规则（按顺序取第一个成立的）：
#   ① 项目里已有 <当前前缀><短名>       → 用它
#   ② 项目里已有 <旧前缀><短名>         → 用它（存量项目，不迁移、不分裂）
#   ③ 都没有                           → 输出当前前缀路径（调用方 mkdir）
# 契约不可读时没有旧前缀可退，只按当前前缀（新项目形态）；前缀缺省取 `apt-`。
# 用法：apt_inbox_dir <root> <角色名，如 apt-dm>
apt_inbox_dir() {
  local root="$1" role="$2" c cur="apt-" old=""
  c="$APT_SCRIPTS_DIR/../apt_contract.yaml"
  if [ -f "$c" ]; then
    local v
    v="$(awk '/^naming:/ { f=1; next } f && /^[a-zA-Z_]+:/ { f=0 } f && /^  role_prefix:/ { print $2 }' "$c")"
    [ -n "$v" ] && cur="$v"
    v="$(awk '/^naming:/ { f=1; next } f && /^[a-zA-Z_]+:/ { f=0 } f && /^  role_prefix_previous:/ { print $2 }' "$c")"
    [ -n "$v" ] && old="$v"
  fi
  # 角色名可能已带旧前缀（存量调用），同样剥掉，避免前缀叠两层
  local base="$role"
  case "$base" in "$cur"*) base="${base#"$cur"}" ;; esac
  if [ -n "$old" ]; then case "$base" in "$old"*) base="${base#"$old"}" ;; esac; fi
  if [ -d "$root/inbox/$cur$base" ]; then printf '%s' "$root/inbox/$cur$base"
  elif [ -n "$old" ] && [ -d "$root/inbox/$old$base" ]; then printf '%s' "$root/inbox/$old$base"
  else printf '%s' "$root/inbox/$cur$base"; fi
}

# <role>[-<suffix>] → 基底角色；不匹配输出空并 rc=1（多 harness 同 workspace 时用）
apt_role_base() {
  case "${1:-}" in
    apt-dir|apt-dir-*) printf 'apt-dir' ;;
    apt-dm|apt-dm-*)   printf 'apt-dm' ;;
    apt-am|apt-am-*)   printf 'apt-am' ;;
    # 2026-12-07：apt-tm 常驻 pane（TM），重新进入收件箱/门铃解析。
    # 顺序无关（正则锚定基底），但必须排在通用分支之前。
    apt-tm|apt-tm-*) printf 'apt-tm' ;;
    # 2026-12-16：DE 与独立评审员仅参与跨线只读/结论消息边（派发边不变），
    # 不是常驻 pane、不建收件箱；由 send-msg.sh 的 dir_ok 限定具体方向。
    apt-de|apt-de-*) printf 'apt-de' ;;
    apt-spec-reviewer|apt-spec-reviewer-*) printf 'apt-spec-reviewer' ;;
    *) return 1 ;;
  esac
}
