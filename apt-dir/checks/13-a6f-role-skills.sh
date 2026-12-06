#!/usr/bin/env bash
# A6f 角色必用第三方技能（硬 FAIL）
# 切片自 check-apt.sh 538-590（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6f) 角色必用第三方技能（B 增强版，硬 FAIL） =="
# 从契约 role_skills 读映射，逐角色校验 SKILL.md 的「必用」声明行含：每个必用技能名 +
# 降级标记 + 分平台调用引用。
# 与 A6e（落点、只 WARN）互补：A6e 管「技能在不在机器里」，A6f 管「角色有没有被明确要求用」。
#
# 匹配口径（2026-11-17 修）：原先用 `name not in text` 裸子串 —— 任何提及都算通过，
# 否定句（「本角色不需要 code-review」）照样 PASS；且 `rea` 会被 `research`／`already`
# 等词顺带满足。现改为：取「必用」声明**子句**（到第一个全角括号前）里的反引号 token
# 集合，按集合成员精确比对 —— 否定句不在该子句，同一行后半句的提及也不能顶替声明。
A6F_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" "$APT_PROFILE" <<'PYSK'
import os, re, sys, yaml
skills_dir, contract, profile = sys.argv[1], sys.argv[2], sys.argv[3]
c = yaml.safe_load(open(contract, encoding="utf-8"))
rs = (c.get("third_party_skills") or {}).get("role_skills")
if rs is None:
    print("FAIL\t-\t契约缺 third_party_skills.role_skills")
else:
    # 按实际安装清单裁剪（2026-12-06）：显式组合 > profile 默认 roles。
    explicit = os.environ.get("APT_ROLES", "").split()
    allowed = set(explicit) if explicit else (
        set(((c.get("profiles") or {}).get(profile) or {}).get("roles") or [])
        if profile else None
    )
    if allowed is not None:
        rs = {r: n for r, n in rs.items() if r in allowed}
    for role, names in rs.items():
        f = os.path.join(skills_dir, role, "SKILL.md")
        if not os.path.isfile(f):
            print("FAIL\t%s\t缺 SKILL.md" % role); continue
        t = open(f, encoding="utf-8").read()
        # 声明行：边界段里含「必用」的那一条（角色正文用固定措辞「必用」标注必用技能）
        decl = [ln for ln in t.splitlines() if "必用" in ln]
        if not decl:
            print("FAIL\t%s\tSKILL.md 无「必用」声明行" % role); continue
        tokens = set()
        for ln in decl:
            # 只认「必用」声明子句；同一行后面解释转发链时再提到技能名，不能顶替声明。
            clause = ln.split("（", 1)[0]
            tokens.update(re.findall(r"`([^`]+)`", clause))
        miss = [n for n in names if n not in tokens]
        if miss:
            print("FAIL\t%s\t必用声明行缺 %s（现有 token：%s）"
                  % (role, ",".join(miss), ",".join(sorted(tokens)) or "空")); continue
        if "[SKILL_UNAVAILABLE]" not in t:
            print("FAIL\t%s\tSKILL.md 缺 [SKILL_UNAVAILABLE] 降级" % role); continue
        if "07b-dispatch.md" not in t:
            print("FAIL\t%s\tSKILL.md 缺分平台调用引用 07b-dispatch.md" % role); continue
        print("OK\t%s\t%s" % (role, ",".join(names) or "(无必用技能，含降级与分平台)"))
PYSK
)"
[ -n "$A6F_OUT" ] || { bad "A6f 检查未产出结果（Python 解析段异常/契约损坏）"; exit "$fail"; }
a6f_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "角色 $who 必用技能：$what" ;;
    FAIL) bad "角色 $who：$what"; a6f_fail=1 ;;
  esac
done <<< "$A6F_OUT"
[ "$a6f_fail" = 0 ] || fail=1

exit "$fail"
