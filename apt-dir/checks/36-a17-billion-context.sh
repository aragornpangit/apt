#!/usr/bin/env bash
# A17 billion-context 依赖与 endpoint 代理启动链。
#
# 判据：
#   - bili 可执行且 --version 成功；
#   - 矩阵声明 billion-context 为 launcher 依赖；
#   - 每个 harness 的 start_cmd 在环境赋值后必须是 `bili <期望 launcher> -- <client>`；
#   - 不允许用只装 MCP shell 的 `bili plugin install` 冒充 endpoint 代理。
set -u
. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"

out="$(APT_HARNESS_MATRIX="$MATRIX_YAML" bash "$SCRIPT_DIR/billion-context.sh" check 2>&1)"
rc=$?
saw=0
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in
    "OK "*) ok "A17 ${line#OK }"; saw=1 ;;
    "FAIL "*) bad "A17 ${line#FAIL }"; saw=1 ;;
  esac
done <<EOF
$out
EOF
if [ "$saw" = 0 ]; then
  bad "A17 billion-context 门未给出判定（rc=$rc）"
elif [ "$rc" != 0 ] && [ "$fail" = 0 ]; then
  bad "A17 billion-context 门 rc=$rc 但未报告失败项"
fi
exit "$fail"
