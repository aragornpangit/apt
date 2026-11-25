#!/usr/bin/env bash
# A6 两轴环境探测 + 无强制初始化
# 切片自 check-apt.sh 305-321（2026-11-21 P1 门拆分；语义未改）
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
  # 两轴探测要求允许「本文件写了」或「指向 team/00-runtime-boundary.md」两种载体：
  # 细则统一放在边界文档后，SKILL.md 只留指针（2026-11-25 收敛，此前六份复述已漂移）。
  # 但只有指针不算数 —— 被指的那份文档里必须真写着两个脚本名，否则等于什么都没要求。
  bf="$SKILLS_DIR/$skill/apt-dir/team/00-runtime-boundary.md"
  [ -f "$bf" ] || bf="$REPO/apt-dir/team/00-runtime-boundary.md"
  if grep -q 'harness-detect\.sh' "$f" && grep -q 'runtime-detect\.sh' "$f"; then
    ok "技能 $skill 含两轴环境探测要求"
  elif grep -q '00-runtime-boundary\.md' "$f" && [ -f "$bf" ] \
       && grep -q 'harness-detect\.sh' "$bf" && grep -q 'runtime-detect\.sh' "$bf"; then
    ok "技能 $skill 指向两轴环境探测要求（边界文档）"
  else
    bad "技能 $skill 缺两轴环境探测要求"
  fi
done < <(python3 -c 'import os,yaml;[print(k) for k in yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"],encoding="utf-8"))["skills"]]')

exit "$fail"
