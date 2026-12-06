#!/usr/bin/env bash
# A6o codebuddy 命名子代理定义（.codebuddy/agents/<role>.md）与契约 role_tools 一致
#
# 为什么需要（2026-11-26 用户裁定，与 A6n 同构）：cbc 的命名子代理 `tools:` 是该子代理的工具白名单，
# 与 claudecode 的 `.claude/agents/*.md` 同性质——「只读评审」在 cbc 上落地的位置是这些文件的
# tools 行，不是散文。TE 的「只写分配的证据目录」仍受 write 路径无关限制，不能由 tools 白名单保证。
# 所以这里做**精确集合**比对：缺项 = 能力缺口（如漏 Skill ⇒ 技能加载不了），
# 多项 = 权限越界。生成物一律来自 gen-role-agents.sh（第 ④ 阶段）。
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6o) codebuddy 命名子代理 .codebuddy/agents 定义与契约 role_tools 一致（硬 FAIL） =="
A6O_OUT="$(python3 - "$REPO" "$CONTRACT_YAML" <<'PYAO'
import os, sys, re, yaml

repo, contract = sys.argv[1], sys.argv[2]
c = yaml.safe_load(open(contract, encoding="utf-8")) or {}
tools = {k: v for k, v in (c.get("role_tools") or {}).items() if v}
mcp = c.get("mcp_channels") or {}
shapes = c.get("skills") or {}
aliases = ((c.get("harness_tool_aliases") or {}).get("codebuddy")) or {}
always = ((c.get("harness_tool_always") or {}).get("codebuddy")) or []
subdir = ((c.get("harness_docs") or {}).get("codebuddy_agents_dir")) or "codebuddy-agents"
adir = os.path.join(repo, "apt-dir", "harness", subdir)

def want_tools(role):
    # 与 gen-role-agents.sh 的 cbc_tools 同算法：别名 null 丢弃，MCP 走 .mcp.json 不进 tools
    out = []
    for tok in [x.strip() for x in tools[role].split(",") if x.strip()]:
        m = aliases.get(tok, tok)
        if m and m not in out:
            out.append(m)
    for a in always:
        if a not in out:
            out.append(a)
    return out

roles = sorted(r for r in tools
               if (shapes.get(r) or {}).get("dispatch") == "subagent")
if not os.path.isdir(adir):
    print("FAIL\t-\t缺目录 apt-dir/harness/%s（跑 bash apt-dir/scripts/gen-role-agents.sh --write）" % subdir)
    sys.exit(0)
have = sorted(fn[:-3] for fn in os.listdir(adir) if fn.endswith(".md") and fn != "README.md")
miss_f = [r for r in roles if r not in have]
extra_f = [r for r in have if r not in roles]
if miss_f:
    print("FAIL\t-\t缺定义 %s（dispatch: subagent 的角色都应有 .codebuddy/agents/<role>.md）" % ",".join(miss_f))
if extra_f:
    print("FAIL\t-\t多余定义 %s（契约 role_tools 里没有这些角色）" % ",".join(extra_f))

for role in have:
    p = os.path.join(adir, role + ".md")
    text = open(p, encoding="utf-8").read()
    m = re.match(r"\A---\n(.*?)\n---\n", text, re.S)
    if not m:
        print("FAIL\t%s\t缺 frontmatter" % role); continue
    fm = m.group(1)
    nm = re.search(r"^name:\s*(.+)$", fm, re.M)
    if not nm or nm.group(1).strip() != role:
        print("FAIL\t%s\tfrontmatter name 与文件名不一致（现为 %r；cbc 以 name 字段寻址）"
              % (role, nm.group(1).strip() if nm else None)); continue
    tl = re.search(r"^tools:\s*(.+)$", fm, re.M)
    got = [x.strip() for x in tl.group(1).split(",") if x.strip()] if tl else []
    if "description" not in fm:
        print("WARN\t%s\tfrontmatter 缺 description（派发时无法判断该用谁）" % role)
    if role not in tools:
        continue
    want = want_tools(role)
    miss = [t for t in want if t not in got]
    extra = [t for t in got if t not in want]
    if miss or extra:
        print("FAIL\t%s\ttools 与契约不一致：缺 [%s] 多 [%s]（契约→%s，文件→%s）"
              % (role, ",".join(miss), ",".join(extra), ",".join(want), ",".join(got) or "空")); continue
    body = text[m.end():]
    if "pi 无通用 Skill 工具" in body:
        print("FAIL\t%s\t正文含 pi 专属 Skill 说明，codebuddy 不适用" % role)
        continue
    if not re.search(r"Skill[^\n]*`%s`" % re.escape(role), body):
        print("WARN\t%s\t正文未让子代理用 Skill 工具加载 `%s` 技能（职责不在文件里）" % (role, role))
        continue
    print("OK\t%s\t%s" % (role, ", ".join(got)))
PYAO
)"
[ -n "$A6O_OUT" ] || { bad "A6o 检查未产出结果（Python 解析段异常/契约损坏）"; exit "$fail"; }
a6o_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "cbc 命名子代理 $who：$what" ;;
    WARN) echo "WARN cbc 命名子代理 $who：$what" ;;
    FAIL) bad "cbc 命名子代理 $who：$what"; a6o_fail=1 ;;
  esac
done <<< "$A6O_OUT"

# 生成物一致性：文件由契约生成（scripts/gen-role-agents.sh 第 ④ 阶段），手改即漂移。
GEN_OUT="$(bash "$REPO/apt-dir/scripts/gen-role-agents.sh" --check 2>&1)"; GEN_RC=$?
if [ "$GEN_RC" = 0 ]; then
  ok "cbc 命名子代理由契约生成且一致（$(printf '%s\n' "$GEN_OUT" | grep -c '^OK	codebuddy/') 个角色）"
else
  bad "cbc 命名子代理与契约不一致：$(printf '%s\n' "$GEN_OUT" | grep '^DRIFT	codebuddy/' | cut -f2 | tr '\n' ' ')——跑 bash apt-dir/scripts/gen-role-agents.sh --write"
  a6o_fail=1
fi
# 安装器接线：源模板必须真的被铺到项目里，否则定义躺在仓库里不生效。
if grep -q 'codebuddy-agents' "$REPO/apt-dir/scripts/install-skills.sh" \
   && grep -q '.codebuddy/agents' "$REPO/apt-dir/scripts/install-skills.sh"; then
  ok "install-skills.sh 铺 .codebuddy/agents"
else
  bad "install-skills.sh 未铺 .codebuddy/agents"; a6o_fail=1
fi
[ "$a6o_fail" = 0 ] || fail=1

exit "$fail"
