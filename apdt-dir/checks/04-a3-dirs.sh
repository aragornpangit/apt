#!/usr/bin/env bash
# A3 产物目录 / 运行时目录
# 切片自 check-apdt.sh 163-179（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A3) 产物目录 / 运行时目录 =="
if [ "$ROOT" = "$REPO" ]; then
  echo "SKIP 维护仓自身 —— 不要求装产物目录"
elif [ "${APDT_CHECK_ARTIFACTS:-0}" = 0 ]; then
  echo "SKIP 仅安装技能 —— 项目目录由 init-project.sh 显式建立"
else
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    if [ -d "$ROOT/$d" ]; then ok "目录 $d"; else bad "目录缺失 $d"; fi
  done < <(python3 -c 'import sys,yaml;print("\n".join((yaml.safe_load(open(sys.argv[1],encoding="utf-8")).get("artifact_dirs") or [])))' "$MATRIX_YAML")
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    if [ -d "$ROOT/$d" ]; then ok "运行时目录 $d"; else bad "运行时目录缺失 $d"; fi
  done < <(python3 -c 'import os,yaml;[print(x) for x in yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8")).get("runtime_dirs",[])]')
fi

exit "$fail"
