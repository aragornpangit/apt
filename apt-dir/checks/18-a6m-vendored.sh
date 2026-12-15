#!/usr/bin/env bash
# A6m 仓内 vendored 三方技能：对齐 + 禁止 REA 回流
# 切片自 check-apt.sh 1084-1157（2026-11-21 P1 门拆分）。
# 2026-12-14 重构：REA 已从 apt-ae 彻底解耦（用户裁定），本门从「三处对齐」升级为
#   ① 契约若登记 vendored 技能，仍做「契约 → 磁盘 → 安装器」三处对齐（通用部分不变）；
#   ② REA 相关工件（目录 / 契约键 / mcp channels / 模板 skills 行）在五处禁止回流。
# 只校验结构事实，不靠散文；与 A6f/A6g 的「角色不引用 REA」互补。
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6m) 仓内 vendored 三方技能对齐 + REA 解耦护栏 =="
# 为什么单列一节：vendored 技能不是 apt 角色，不参与 A2（skills: 遍历），
# 也不会被 A6e 覆盖（A6e 只看用户级落点）。
A6M_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" "$SCRIPT_DIR/install-skills.sh" "$APT_PROFILE" "$REPO" <<'PYVD'
import os, re, sys, yaml
try:
    import yaml as _y
except Exception:
    print("FAIL\t-	缺 PyYAML"); sys.exit(0)
skills_dir, contract, installer, profile, repo = sys.argv[1:]
c = yaml.safe_load(open(contract, encoding="utf-8")) or {}
explicit = os.environ.get("APT_ROLES", "").split()
installed_roles = set(explicit) if explicit else (
    set(((c.get("profiles") or {}).get(profile) or {}).get("roles") or [])
    if profile else set((c.get("skills") or {}).keys())
)
tp = c.get("third_party_skills") or {}
vend = tp.get("vendored") or []

# --- ① 通用三处对齐（当前无 vendored 技能时只 SKIP，不误红）---
if not vend:
    print("SKIP\t-\t契约未登记 vendored 技能（REA 已于 2026-12-14 移除）")
else:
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

# --- ② REA 回流护栏（2026-12-14）---
# 契约侧：这三个键不得重新出现 rea / reverse-engineer-anything。
for key in ("mcp_channels", "mcp_channels_optional", "pi_coding_agent_extra_skills"):
    block = c.get(key) or {}
    flat = []
    for v in block.values():
        flat += [v] if isinstance(v, str) else (v or [])
    bad = [x for x in flat if "rea" in str(x).lower() or "reverse-engineer" in str(x).lower()]
    if bad:
        print("FAIL\t-\t契约 %s 重新引入 REA：%s" % (key, ",".join(map(str, bad))))
# 角色必用技能不得含 rea。
for role, skills in (tp.get("role_skills") or {}).items():
    if any("rea" in str(s).lower() or "reverse-engineer" in str(s).lower() for s in (skills or [])):
        print("FAIL\t-\t契约 role_skills[%s] 重新引入 REA" % role)
# 磁盘侧：仓根不得再有 vendored 目录（维护仓），目标技能根也不得出现。
for base in (repo, skills_dir):
    p = os.path.join(base, "reverse-engineer-anything")
    if os.path.exists(p):
        print("FAIL\t-\tREA vendored 目录回流：%s" % p)
# 模板侧：pi 子代理 skills: 白名单不得含 reverse-engineer-anything。
tdir = os.path.join(repo or skills_dir, "apt-dir", "harness", "pi-coding-agent-agents")
if os.path.isdir(tdir):
    for fn in os.listdir(tdir):
        if not fn.endswith(".md"): continue
        txt = open(os.path.join(tdir, fn), encoding="utf-8", errors="ignore").read()
        mline = next((l for l in txt.splitlines() if l.strip().startswith("skills:")), "")
        if "reverse-engineer-anything" in mline:
            print("FAIL\t-\t模板 %s 的 skills 白名单重新引入 REA" % fn)
print("OK\t-\tREA 解耦护栏：契约 / 磁盘 / 模板均无 REA 回流")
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
