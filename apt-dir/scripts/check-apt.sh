#!/usr/bin/env bash
# check-apt.sh —— 薄壳（2026-11-21 P1）：真正的检查在 apt-dir/checks/。
# 用法与退出码保持不变：bash check-apt.sh [--verbose] [--runtime] [项目根目录]
set -u
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
exec bash "$HERE/../checks/check-all.sh" "$@"
