#!/usr/bin/env bash
# A3b 操作手册任务拆分与技能预算
# 切片自 check-apt.sh 180-198（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A3b) 操作手册任务拆分与技能预算 =="
if [ "$ROOT" = "$REPO" ]; then
  OPS_SRC="$REPO/apt-dir/ops"
else
  OPS_SRC="$ROOT/apt-dir/ops"
fi
while IFS= read -r f; do
  [ -n "$f" ] || continue
  if [ -f "$OPS_SRC/$f" ]; then ok "操作手册 $f"; else bad "操作手册缺失 $f"; fi
done < <(python3 -c 'import os,yaml;[print(x) for x in yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"],encoding="utf-8")).get("ops_docs",[])]')
while IFS=$'\t' read -r skill budget; do
  [ -n "$skill" ] || continue
  f="$SKILLS_DIR/$skill/SKILL.md"
  [ -f "$f" ] || continue
  size="$(wc -c < "$f")"
  # 输出余量：预算棘轮（26-a3c，涨价须 AUTHORIZED-BY）会让预算实质冻结，压力必须每次可见，
  # 而不是等改动时才发现。
  head=$((budget - size)); pct=$(( size * 100 / budget ))
  if [ "$size" -le "$budget" ]; then
    if [ "$head" -le 32 ]; then
      echo "WARN 技能预算 $skill ($size <= $budget B，余 $head B / ${pct}%) —— 涨预算要 AUTHORIZED-BY，改前先瘦身"
    else
      ok "技能预算 $skill ($size <= $budget B，余 $head B / ${pct}%)"
    fi
  else
    bad "技能超预算 $skill ($size > $budget B)"
  fi
done < <(python3 -c 'import os,yaml;[print(k+"\t"+str(v)) for k,v in yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"],encoding="utf-8")).get("skill_budgets",{}).items()]')

exit "$fail"
