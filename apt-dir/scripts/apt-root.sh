#!/usr/bin/env bash
# apt-root.sh —— 主工作树根解析的单一来源（2026-12-04 重构阶段 A）。
#
# 为什么需要：6 个脚本各自写 `git rev-parse --path-format=absolute --git-common-dir
# | sed 's#/\.git$##'`，fallback 各不相同（|| pwd / || true / 无）。本脚本收敛形状，
# 用 --fallback 参数保留各调用方的差异语义。
#
# 用法：
#   bash apt-root.sh [--root <cwd>] [--fallback pwd|empty]
#   --root      解析起点（缺省当前目录）；必须是目录。
#   --fallback  解析失败时：pwd = 输出 --root 的绝对路径且 rc=0；
#               empty = stdout 为空且 rc=0（调用方自行判断）；缺省 = stdout 空、rc=4。
#
# 输出：stdout 一行主工作树根绝对路径；退出码 0=成功/fallback；2=用法错；4=解析失败无 fallback。
set -u
ROOT="${PWD}"; FALLBACK="fail"
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2:?missing dir}"; shift ;;
    --fallback) FALLBACK="${2:?missing fallback}"; shift ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    *) echo "apt-root: unknown arg: $1" >&2; exit 2 ;;
  esac
  shift
done
case "$FALLBACK" in pwd|empty|fail) ;; *) echo "apt-root: --fallback 只认 pwd|empty|fail" >&2; exit 2 ;; esac
ROOT="$(cd -P "$ROOT" 2>/dev/null && pwd -P)" || { echo "apt-root: --root 不是目录：$ROOT" >&2; exit 2; }

gd="$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || gd=""
if [ -n "$gd" ]; then
  printf '%s\n' "${gd%/.git}"
  exit 0
fi
case "$FALLBACK" in
  pwd)   printf '%s\n' "$ROOT"; exit 0 ;;
  empty) printf '\n'; exit 0 ;;
  fail)  echo "apt-root: $ROOT 不在 git 仓库中" >&2; exit 4 ;;
esac
