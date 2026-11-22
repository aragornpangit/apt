#!/usr/bin/env bash
# A2 技能 frontmatter 与声明清单
# 切片自 check-apdt.sh 81-112（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A2) 技能 frontmatter 与声明清单 =="
while IFS= read -r skill; do
  skill="${skill% }"; [ -n "$skill" ] || continue
  f="$SKILLS_DIR/$skill/SKILL.md"
  if [ ! -f "$f" ]; then bad "技能缺失 $skill（$f）"; continue; fi
  err="$(python3 - "$f" "$skill" "$CONTRACT_YAML" <<'PYFM'
import re, sys, yaml
path, want, contract_path = sys.argv[1:4]
text = open(path, encoding="utf-8").read()
m = re.match(r"\A---\s*\n(.*?)\n---\s*(?:\n|$)", text, re.S)
if not m:
    print("缺少合法 frontmatter")
else:
    try:
        data = yaml.safe_load(m.group(1)) or {}
    except Exception as exc:
        print(f"frontmatter YAML 错误：{exc}")
    else:
        errors = []
        if data.get("name") != want:
            errors.append(f"name={data.get('name')!r}，应为 {want!r}")
        if not isinstance(data.get("version"), (str, int, float)):
            errors.append("version 缺失或类型错误")
        desc = data.get("description")
        if not isinstance(desc, str) or not desc.strip():
            errors.append("description 缺失或为空")
        else:
            # 触发面（2026-11-22 加）：Claude 等按 description 选技能，缺「何时使用」就不只是信息少，
            # 而是会选错/不选；同时别为了下游短索引去削正典（短索引在契约 hermes_index）。
            if "何时使用" not in desc:
                errors.append("description 缺「何时使用」触发句")
            if len(desc) > 250:
                errors.append(f"description 过长（{len(desc)} 字符 > 250）")
        try:
            contract = yaml.safe_load(open(contract_path, encoding="utf-8")) or {}
        except Exception:
            contract = {}
        hi = (contract.get("hermes_index") or {}).get(want)
        if not isinstance(hi, str) or not hi.strip():
            errors.append("契约 hermes_index 缺该角色的短索引")
        elif len(hi) > 60:
            errors.append(f"hermes_index 超 60 字符（{len(hi)}）")
        print("；".join(errors))
PYFM
)"
  if [ -z "$err" ]; then ok "技能 $skill frontmatter"; else bad "技能 $skill：$err"; fi
done < <(python3 -c 'import os,yaml;[print(k) for k in yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"))["skills"]]')

exit "$fail"
