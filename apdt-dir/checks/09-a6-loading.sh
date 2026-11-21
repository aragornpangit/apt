#!/usr/bin/env bash
# A6 两轴环境探测 + 无强制初始化
# 切片自 check-apdt.sh 305-321（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6) 技能加载：两轴环境探测 + 无强制初始化 =="
while IFS= read -r skill; do
  skill="${skill% }"; [ -n "$skill" ] || continue
  f="$SKILLS_DIR/$skill/SKILL.md"; [ -f "$f" ] || continue
  if grep -qE '每次加载先做|bash[[:space:]]+.*init-project\.sh' "$f"; then
    bad "技能 $skill 含强制初始化步骤"
  else
    ok "技能 $skill 无强制初始化"
  fi
  if grep -q 'harness-detect\.sh' "$f" && grep -q 'runtime-detect\.sh' "$f"; then
    ok "技能 $skill 含两轴环境探测要求"
  else
    bad "技能 $skill 缺两轴环境探测要求"
  fi
done < <(python3 -c 'import os,yaml;[print(k) for k in yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"))["skills"]]')

exit "$fail"
