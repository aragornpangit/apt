#!/usr/bin/env bash
# apt.sh —— APT 薄 CLI（2026-12-03 审计提速）：把 DESIGN 里写在纸面上的
# `apt check --id A6f` / `apt init` 等命令变成可执行入口。
#
# 设计立场：本脚本只做「路由 + 参数透传」，不复制任何业务逻辑 —— 事实源仍是
# apt-dir/scripts/ 下的各脚本与契约。这样新增子命令不需要同步判据，也不会出现
# 两个实现漂移。
#
# 用法：
#   bash apt-dir/scripts/apt.sh check [--runtime] [--verbose] [--id ID[,ID...]] [root]
#   bash apt-dir/scripts/apt.sh init <root> [--skip-skills] [--no-check]
#   bash apt-dir/scripts/apt.sh install <root> [--profile standard|full] [--with ADDON[,ADDON...]]
#                                                 [--harness H] [--copy] [--user] [--require-artifacts|--no-artifact-check]
#   bash apt-dir/scripts/apt.sh trace <ticket>     # 尚未实现（BACKLOG D3），明确 rc=2
#   bash apt-dir/scripts/apt.sh write-scope --role <role> [--root DIR] [--base <ref>] [--extra <path>]...
#   bash apt-dir/scripts/apt.sh help
#
# 退出码：透传被调脚本的退出码；用法错=2；trace 未实现=2（不假装成功）。
set -u
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SCRIPTS="$HERE"

usage() {
  # 只打「用法：」段（第一次出现的行）到第一个非注释行之前。
  awk '/^# 用法：/{p=1; sub(/^# ?/, ""); print; next} p && /^# /{sub(/^# ?/, ""); print; next} p{exit}' "$0"
}

usage_cmd() {
  awk -v pat="^#   bash apt-dir/scripts/apt.sh $1([[:space:]]|$)" '
    $0 ~ pat {on=1; sub(/^#   /, ""); print; next}
    on && /^#   bash / {exit}
    on && /^#/ {sub(/^# ?/, ""); print; next}
    on {exit}
  ' "$0"
}

CMD="${1:-}"
[ -n "$CMD" ] || { usage >&2; exit 2; }
shift

case "$CMD" in
  check)
    exec bash "$SCRIPTS/check-apt.sh" "$@"
    ;;
  init)
    [ "$#" -ge 1 ] || { echo "apt init: 缺 <root>" >&2; usage >&2; exit 2; }
    exec bash "$SCRIPTS/init-project.sh" "$@"
    ;;
  install)
    [ "$#" -ge 1 ] || { echo "apt install: 缺 <root>" >&2; usage >&2; exit 2; }
    exec bash "$SCRIPTS/install-skills.sh" "$@"
    ;;
  trace)
    # DESIGN §7 / BACKLOG D3 设计项尚未落地；这里只给明确的可观测缺口提示，
    # 绝不用「查不到就算完成」伪造结论（同 INCONCLUSIVE 不得判 PASS 的口径）。
    echo "apt trace: 尚未实现（DESIGN.md §7 / BACKLOG.md D3）。" >&2
    echo "临时替代：git worktree list + git log --all --grep '<ticket>' + docs/handoff/ 下按票号查找。" >&2
    exit 2
    ;;
  write-scope)
    exec bash "$SCRIPTS/write-scope-guard.sh" "$@"
    ;;
  help|-h|--help)
    if [ "$#" -gt 0 ]; then
      # help <cmd>：只打该子命令的用法行，不淹在总览里（2026-12-04 审计 P2-9）。
      case "$1" in
        check|init|install|trace|write-scope|help) usage_cmd "$1" ;;
        *) echo "apt help: 未知子命令 '$1'" >&2; usage >&2; exit 2 ;;
      esac
      exit 0
    fi
    usage
    exit 0
    ;;
  *)
    echo "apt: 未知子命令 '$CMD'" >&2
    usage >&2
    exit 2
    ;;
esac
