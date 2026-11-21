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
  err="$(python3 - "$f" "$skill" <<'PYFM'
import re, sys, yaml
path, want = sys.argv[1:]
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
        if not isinstance(data.get("description"), str) or not data.get("description", "").strip():
            errors.append("description 缺失或为空")
        print("；".join(errors))
PYFM
)"
  if [ -z "$err" ]; then ok "技能 $skill frontmatter"; else bad "技能 $skill：$err"; fi
done < <(python3 -c 'import os,yaml;[print(k) for k in yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"))["skills"]]')

exit "$fail"
