#!/usr/bin/env bash
# A6g pi-coding-agent 子代理模板白名单覆盖 role_skills
# 切片自 check-apt.sh 591-637（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6g) pi-coding-agent 子代理模板 skills 白名单覆盖 role_skills（硬 FAIL） =="
# inheritSkills: false 时子代理以 --no-skills 启动，skills: 是白名单而非附加项；
# 漏列等于子代理不知道该技能存在（如 apt-de 缺 tdd/implement/code-review）。
A6G_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" <<'PYAG'
import os, sys, re, yaml
skills_dir, contract = sys.argv[1], sys.argv[2]
c = yaml.safe_load(open(contract, encoding="utf-8"))
tp = c.get("third_party_skills") or {}
rs = tp.get("role_skills") or {}
names = set(tp.get("names") or [])
tdir = os.path.join(skills_dir, "apt-dir", "harness", "pi-coding-agent-agents")
if not os.path.isdir(tdir):
    print("WARN\t-\t无 pi-coding-agent-agents 目录（copy 安装可能未带），跳过")
    sys.exit(0)
for fn in sorted(os.listdir(tdir)):
    if not fn.endswith(".md") or fn == "README.md":
        continue
    role = fn[:-3]
    if role not in rs:
        print("WARN\t%s\t契约无该角色 role_skills，跳过" % role); continue
    text = open(os.path.join(tdir, fn), encoding="utf-8").read()
    m = re.search(r"^---\n(.*?)\n---", text, re.S)
    if not m:
        print("FAIL\t%s\t缺 frontmatter" % role); continue
    line = next((l for l in m.group(1).splitlines() if l.strip().startswith("skills:")), "")
    listed = [x.strip() for x in line.split(":", 1)[1].split(",") if x.strip()] if line else []
    # 只校验契约 names 里的技能：rea 之类未纳入安装清单的条目不在白名单要求内。
    want = [role] + [n for n in rs.get(role, []) if n in names]
    miss = [n for n in want if n not in listed]
    # 反向：白名单里出现解析不到的条目（既不是角色名、也不在安装清单 names 里）⇒ 该条目在子代理
    # 侧静默失效，属于「写了等于没写」（2026-11-22 实测：apt-ae 曾把 MCP 通道 `rea` 写进 skills）。
    # 可解析集合 = 用户级安装清单 names ∪ 仓内 vendored 技能 ∪ 全部角色名（2026-11-22：
    # 漏掉 vendored 会把 reverse-engineer-anything 误报成死条目）。
    vend = [v.get("name") for v in (tp.get("vendored") or []) if isinstance(v, dict)]
    resolvable = set(names) | set(n for n in vend if n) | set(rs.keys()) | {role}
    dead = [x for x in listed if x not in resolvable]
    if miss:
        print("FAIL\t%s\t白名单缺 %s（现有 %s）" % (role, ",".join(miss), ",".join(listed) or "空"))
    else:
        print("OK\t%s\t%s" % (role, ",".join(listed)))
    if dead:
        print("WARN\t%s\t白名单含解析不到的条目 %s（技能名不存在；MCP 通道应写在 tools: mcp:<server>）"
              % (role, ",".join(dead)))
PYAG
)"
[ -n "$A6G_OUT" ] || { bad "A6g 检查未产出结果（Python 解析段异常/契约损坏）"; exit "$fail"; }
a6g_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "pi-coding-agent 模板 $who 白名单：$what" ;;
    WARN) echo "WARN pi-coding-agent 模板 $who：$what" ;;
    FAIL) bad "pi-coding-agent 模板 $who：$what"; a6g_fail=1 ;;
  esac
done <<< "$A6G_OUT"

# 生成物一致性（2026-11-22）：模板 frontmatter 由契约生成（scripts/gen-role-agents.sh），
# 手改模板即漂移 —— 这里不重述规则，只比对生成物，避免门与生成器各写一套。
GEN_OUT="$(bash "$REPO/apt-dir/scripts/gen-role-agents.sh" --check 2>&1)"; GEN_RC=$?
if [ "$GEN_RC" = 0 ]; then
  ok "pi-coding-agent 模板 frontmatter 由契约生成且一致（$(printf '%s\n' "$GEN_OUT" | grep -c '^OK') 个角色）"
else
  bad "pi-coding-agent 模板 frontmatter 与契约不一致：$(printf '%s\n' "$GEN_OUT" | grep '^DRIFT' | cut -f2 | tr '\n' ' ')——跑 bash apt-dir/scripts/gen-role-agents.sh --write"
  a6g_fail=1
fi
[ "$a6g_fail" = 0 ] || fail=1

exit "$fail"
