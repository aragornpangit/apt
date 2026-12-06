#!/usr/bin/env bash
# A6n claudecode 命名子代理定义（.claude/agents/<role>.md）与契约 role_tools 一致
#
# 为什么需要（2026-11-25 实测）：claude 的 `.claude/agents/*.md` 的 `tools:` 是**引擎级白名单**
# ——没列的工具子代理根本调不出来（reviewer 不给 Write ⇒ 回执 tools-used 里就只有 Read, Skill）。
# 也就是说「只读评审」在 claudecode 上真正落地的地方是这些文件的 tools 行，不是散文。
# TE 的「只写分配的证据目录」则仍受 write 路径无关限制，不能由 tools 白名单保证。
# 所以这里做**精确集合**比对：缺项 = 能力缺口（如漏 Skill ⇒ 技能加载不了），
# 多项 = 权限越界（如给 reviewer 补个 Write 就静默破规则）。生成物一律来自 gen-role-agents.sh。
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6n) claudecode 命名子代理 .claude/agents 定义与契约 role_tools 一致（硬 FAIL） =="
A6N_OUT="$(python3 - "$REPO" "$CONTRACT_YAML" <<'PYAN'
import os, sys, re, yaml

repo, contract = sys.argv[1], sys.argv[2]
c = yaml.safe_load(open(contract, encoding="utf-8")) or {}
tools = {k: v for k, v in (c.get("role_tools") or {}).items() if v}
mcp = c.get("mcp_channels") or {}
shapes = c.get("skills") or {}           # 角色形态块：kind / pane / dispatch（与生成器同取法）
aliases = ((c.get("harness_tool_aliases") or {}).get("claudecode")) or {}
always = ((c.get("harness_tool_always") or {}).get("claudecode")) or []
subdir = ((c.get("harness_docs") or {}).get("claudecode_agents_dir")) or "claudecode-agents"
adir = os.path.join(repo, "apt-dir", "harness", subdir)

def want_tools(role):
    out = []
    toks = [x.strip() for x in tools[role].split(",") if x.strip()]
    ch = mcp.get(role)
    if ch:
        toks += ["mcp:" + s for s in ([ch] if isinstance(ch, str) else ch)]
    for tok in toks:
        m = aliases.get(tok, tok)
        if m and m not in out:
            out.append(m)
    for a in always:
        if a not in out:
            out.append(a)
    return out

# 该出定义的只有 dispatch: subagent 的角色（pane 角色在主会话里跑，没有子代理定义）。
roles = sorted(r for r in tools
               if (shapes.get(r) or {}).get("dispatch") == "subagent")
if not os.path.isdir(adir):
    print("FAIL\t-\t缺目录 apt-dir/harness/%s（跑 bash apt-dir/scripts/gen-role-agents.sh --write）" % subdir)
    sys.exit(0)
have = sorted(fn[:-3] for fn in os.listdir(adir) if fn.endswith(".md") and fn != "README.md")
miss_f = [r for r in roles if r not in have]
extra_f = [r for r in have if r not in roles]
if miss_f:
    print("FAIL\t-\t缺定义 %s（dispatch: subagent 的角色都应有 .claude/agents/<role>.md）" % ",".join(miss_f))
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
        print("FAIL\t%s\tfrontmatter name 与文件名不一致（现为 %r；claude 以 name 字段寻址）"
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
    # 角色正文不再复述技能清单 ⇒ body 若没让子代理加载技能，它就是一段没有职责定义的空壳。
    body = text[m.end():]
    if not re.search(r"Skill[^\n]*`%s`" % re.escape(role), body):
        print("WARN\t%s\t正文未让子代理用 Skill 工具加载 `%s` 技能（职责不在文件里）" % (role, role))
        continue
    print("OK\t%s\t%s" % (role, ", ".join(got)))
PYAN
)"
[ -n "$A6N_OUT" ] || { bad "A6n 检查未产出结果（Python 解析段异常/契约损坏）"; exit "$fail"; }
a6n_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "claude 命名子代理 $who：$what" ;;
    WARN) echo "WARN claude 命名子代理 $who：$what" ;;
    FAIL) bad "claude 命名子代理 $who：$what"; a6n_fail=1 ;;
  esac
done <<< "$A6N_OUT"

# 生成物一致性：文件由契约生成（scripts/gen-role-agents.sh），手改即漂移。
# 这里只比对生成器结论，不重述规则，避免门与生成器各写一套。
GEN_OUT="$(bash "$REPO/apt-dir/scripts/gen-role-agents.sh" --check 2>&1)"; GEN_RC=$?
if [ "$GEN_RC" = 0 ]; then
  ok "claude 命名子代理由契约生成且一致（$(printf '%s\n' "$GEN_OUT" | grep -c '^OK	claudecode/') 个角色）"
else
  bad "claude 命名子代理与契约不一致：$(printf '%s\n' "$GEN_OUT" | grep '^DRIFT	claudecode/' | cut -f2 | tr '\n' ' ')——跑 bash apt-dir/scripts/gen-role-agents.sh --write"
  a6n_fail=1
fi
[ "$a6n_fail" = 0 ] || fail=1

exit "$fail"
