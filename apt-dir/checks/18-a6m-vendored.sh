#!/usr/bin/env bash
# A6m vendored 三方技能三处对齐
# 切片自 check-apt.sh 1084-1157（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6m) 仓内 vendored 第三方技能（契约 → 磁盘 → 安装器） =="
# 为什么单列一节：vendored 技能不是 apt 角色，不参与 A2（skills: 遍历），
# 也不会被 A6e 覆盖（A6e 只看用户级落点）。如果三处（契约 / 目录 / 安装器）不对齐，
# 最典型的失效是「apt-ae 引用了 ../reverse-engineer-anything/SKILL.md，
# 但目标项目里根本没这个目录」—— 安上去了也读不到，静默降级。
A6M_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" "$SCRIPT_DIR/install-skills.sh" "$APT_PROFILE" <<'PYVD'
import os, re, sys, yaml
try:
    import yaml as _y
except Exception:
    print("FAIL\t-	缺 PyYAML"); sys.exit(0)
skills_dir, contract, installer, profile = sys.argv[1:]
c = yaml.safe_load(open(contract, encoding="utf-8")) or {}
explicit = os.environ.get("APT_ROLES", "").split()
installed_roles = set(explicit) if explicit else (
    set(((c.get("profiles") or {}).get(profile) or {}).get("roles") or [])
    if profile else set((c.get("skills") or {}).keys())
)
if "apt-ae" not in installed_roles:
    # REA 只服务 apt-ae；未装 AE 的裁剪档没有 vendored 目录，不能按全量口径误红。
    print("SKIP\t-\tvendored 仅随 apt-ae 安装（当前 profile=%s）" % (profile or "all")); sys.exit(0)
tp = c.get("third_party_skills") or {}
vend = tp.get("vendored") or []
if not vend:
    print("SKIP\t-	契约未登记 vendored 技能"); sys.exit(0)
roles = set((c.get("skills") or {}).keys())
inst = open(installer, encoding="utf-8", errors="ignore").read() if os.path.isfile(installer) else ""
for item in vend:
    if not isinstance(item, dict):
        print("FAIL\t?\t条目不是映射"); continue
    name = item.get("name")
    path = item.get("path") or name
    if not name or not path:
        print("FAIL\t?\t缺 name / path"); continue
    for field in ("upstream", "license", "fetched"):
        if not item.get(field):
            print("FAIL\t%s\t缺 %s" % (name, field))
    d = os.path.join(skills_dir, path)
    if not os.path.isdir(d):
        print("FAIL\t%s\t目录不在技能根下：%s（装到目标项目也读不到）" % (name, path)); continue
    sk = os.path.join(d, "SKILL.md")
    if not os.path.isfile(sk):
        print("FAIL\t%s\t缺 SKILL.md" % name); continue
    text = open(sk, encoding="utf-8").read()
    m = re.match(r"\A---\s*\n(.*?)\n---", text, re.S)
    got = ""
    if m:
        for line in m.group(1).splitlines():
            if line.strip().startswith("name:"):
                got = line.split(":", 1)[1].strip(); break
    # 目录名与 frontmatter name 必须一致：hermes / codebuddy 按目录索引，不一致会让
    # 斜杠补全与白名单指向两个名字。
    if got != name or os.path.basename(d) != name:
        print("FAIL\t%s\t目录名/frontmatter name 不一致：dir=%s name=%r"
              % (name, os.path.basename(d), got))
    refs = os.path.join(d, "references")
    nref = len([x for x in os.listdir(refs) if x.endswith(".md")]) if os.path.isdir(refs) else 0
    if nref < 1:
        print("FAIL\t%s\t缺 references/*.md（正文引用的专题读不到）" % name)
    if not (os.path.isfile(os.path.join(d, "LICENSE")) or os.path.isfile(os.path.join(d, "LICENSE.md"))):
        print("FAIL\t%s\t缺 LICENSE（第三方再分发需带原许可证）" % name)
    for role in (item.get("used_by") or []):
        if role not in roles:
            print("FAIL\t%s\tused_by 里的 %s 不是契约角色" % (name, role))
    if "VENDORED" not in inst:
        print("FAIL\t%s\tinstall-skills.sh 未分发 vendored 技能" % name)
    else:
        print("OK\t%s\t%s（references %d）" % (name, path, nref))
PYVD
)"
[ -n "$A6M_OUT" ] || { bad "A6m 检查未产出结果（Python 解析段异常/契约损坏）"; exit "$fail"; }
a6m_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "vendored $who：$what" ;;
    SKIP) echo "SKIP vendored $who：$what" ;;
    FAIL) bad "vendored $who：$what"; a6m_fail=1 ;;
  esac
done <<< "$A6M_OUT"
[ "$a6m_fail" = 0 ] || fail=1

exit "$fail"
