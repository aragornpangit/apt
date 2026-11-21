#!/usr/bin/env bash
# A4 脚本齐备可执行 + 已废止不得回潮
# 切片自 check-apdt.sh 199-217（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A4) 主流程 / 可选适配器脚本齐备且可执行 + 已废止脚本不得回潮 =="
while IFS=$'\t' read -r layer s; do
  [ -n "$s" ] || continue
  f="$SCRIPT_DIR/$s"
  if [ -x "$f" ]; then ok "$layer 脚本可执行 $s"; else bad "$layer 脚本缺失或不可执行 $s"; fi
done < <(python3 -c 'import os,yaml;c=yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"));[print(k+"\t"+x) for k in ("core_scripts","optional_scripts") for x in (c.get(k) or [])]')
while IFS= read -r s; do
  [ -n "$s" ] || continue
  f="$SCRIPT_DIR/$s"
  if [ -e "$f" ] && ! grep -qxF "  - $s" <(python3 -c 'import os,yaml;c=yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"));[print("  - "+x) for k in ("core_scripts","optional_scripts") for x in (c.get(k) or [])]'); then
    bad "脚本未登记分层 $s"
  fi
done < <(find "$SCRIPT_DIR" -maxdepth 1 -type f -name '*.sh' -printf '%f\n' | sort)
while IFS= read -r s; do
  [ -n "$s" ] || continue
  if [ -e "$SCRIPT_DIR/$s" ]; then bad "已废止脚本回潮 $s"; else ok "已废止脚本未回潮 $s"; fi
done < <(python3 -c 'import os,yaml;[print(x) for x in yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"))["forbidden_scripts"]]')

exit "$fail"
