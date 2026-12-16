#!/usr/bin/env bash
# A22 —— apt-spec-reviewer 独立评审的 review-verify 机检入口（O2 负控宿主，2026-12-07）。
# A21 已由 O1 的 verdict 产物门占用；本门只负责把 CHECKLIST IR-1a~1g 的
# 自动化脚本 review-verify.sh 接进门链，使负控能进 run-negative.sh 语料。
set -u
. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"
echo
echo "== A22) review-verify（IR-1a~1g 一条命令） =="

TICKET_DIR="$ROOT/docs/dev/tickets"
shopt -s nullglob
tickets=("$TICKET_DIR"/*.md)
shopt -u nullglob
if [ "${#tickets[@]}" = 0 ]; then
  ok "A22 review-verify：无 ticket 产物，SKIP"
  exit 0
fi

bash "$REPO/apt-dir/scripts/review-verify.sh" --root "$ROOT"
rc=$?
if [ "$rc" = 0 ]; then
  ok "A22 review-verify：全部通过"
else
  bad "A22 review-verify：有失败项（见上 FAIL 行）"
fi
exit "$rc"
