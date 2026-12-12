#!/usr/bin/env bash
# apt-verify.sh —— apt verify 薄入口的转发壳（A4 脚本登记用）。
# 实现只在 apt-dir/bin/apt，本壳不复制任何判据逻辑。
set -u
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
exec bash "$HERE/../bin/apt" verify "$@"
