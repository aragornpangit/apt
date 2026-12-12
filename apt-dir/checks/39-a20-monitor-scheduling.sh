#!/usr/bin/env bash
# A20（WARN，2026-12-07）—— monitor 调度责任：ROLE_BACKLOG 的「可见」必须有触发主体。
#
# F1 让积压对 DM 可见的前提是 monitor-tick.sh 周期性运行；本机默认没有 cron，
# 且「挂 cron」是共享状态、须用户裁定，本门不代挂、也不改系统 crontab。
# 口径：helper 已启用时，要么 monitor-tick.sh 已挂 cron，要么 ops/helper.md
# 明确交代人工挂载责任（触发义务归谁、何时跑）。两者都没有 ⇒ WARN（不阻断）。
set -u
. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"
echo
echo "== A20) monitor 调度责任（helper 启用时必须有触发主体，WARN） =="

# helper 未安装的项目不检查（门随技能安装，但删掉 spawn-helper.sh 的项目视为未启用）
[ -f "$ROOT/apt-dir/scripts/spawn-helper.sh" ] || {
  ok "A20 monitor 调度：未启用 helper，SKIP"
  exit 0
}

doc_ok=0
HELPER_DOC="$ROOT/apt-dir/ops/helper.md"
if [ -f "$HELPER_DOC" ] \
   && grep -q '触发义务归' "$HELPER_DOC" \
   && grep -q 'monitor-tick.sh' "$HELPER_DOC"; then
  doc_ok=1
fi

cron_ok=0
if command -v crontab >/dev/null 2>&1; then
  crontab -l 2>/dev/null | grep -F 'monitor-tick.sh' >/dev/null 2>&1 && cron_ok=1
fi

if [ "$cron_ok" = 1 ]; then
  ok "A20 monitor 调度：monitor-tick.sh 已挂 cron"
elif [ "$doc_ok" = 1 ]; then
  ok "A20 monitor 调度：未挂 cron，但 ops/helper.md 已交代人工挂载责任（触发义务归当班 DIR）"
else
  # WARN 级：rc=0，输出 WARN 标识供 registry 负控断言。
  echo "WARN A20 monitor 调度：helper 已启用但 monitor-tick.sh 未挂 cron，且 ops/helper.md 未交代人工挂载责任 —— ROLE_BACKLOG 不会触发" >&2
fi
exit 0
