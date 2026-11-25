#!/usr/bin/env bash
# A3 产物目录 / 运行时目录
# 切片自 check-apt.sh 163-179（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A3) 产物目录 / 运行时目录 =="
if [ "$REPO_MODE" = 1 ]; then
  echo "SKIP 维护仓自身（存在契约 repo_scripts 仓级脚本）—— 不要求装产物目录"
elif [ "${APT_CHECK_ARTIFACTS:-0}" = 0 ]; then
  echo "SKIP 仅安装技能 —— 项目目录由 init-project.sh 显式建立"
else
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    if [ -d "$ROOT/$d" ]; then ok "目录 $d"; else bad "目录缺失 $d"; fi
  done < <(python3 -c 'import sys,yaml;print("\n".join((yaml.safe_load(open(sys.argv[1],encoding="utf-8")).get("artifact_dirs") or [])))' "$MATRIX_YAML")
  # 2026-11-22 删死断言：这里原先读契约 `runtime_dirs`，而契约从未有过该键（循环体一次都不执行，
  # 形同虚设 —— 审计面板把它记为「这条门从未真正检查过任何东西」）。运行时状态目录（inbox/、locks/、
  # helper 派生资源）按 OPS.md 属**可选**运行状态，要求其存在本身就是错的，故不做机检。
fi

exit "$fail"
