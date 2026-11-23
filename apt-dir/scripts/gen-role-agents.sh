#!/usr/bin/env bash
# 生成「角色→harness 启动参数」的产物（单一来源 = apt-dir/apt_contract.yaml）：
#   ① pi-coding-agent：子代理模板的 frontmatter（tools/skills/description）
#   ② codebuddy：派 teammate 时要带的 --tools（标记块写进 harness/codebuddy.md）
#
# 用法：bash apt-dir/scripts/gen-role-agents.sh [--write|--check]   （默认 --check）
#   --check 只比对，不一致打印 DRIFT 并以 rc=1 退出（A6g 门用它抓漂移）
#   --write 就地重写 frontmatter，正文本体原样保留
#
# 为什么需要：`tools:` / `skills:` / `description` 原先手抄在 5 个 pi-coding-agent 模板里，改一次契约要
# 同步多处、还得靠门抓漂移（2026-11-22 反复踩）。现在契约是唯一来源，模板是生成物。
# 正文本体（判断与教学）不在生成范围——那是散文该待的地方。
set -u
MODE="${1:---check}"
case "$MODE" in --write|--check) ;; *) echo "usage: $0 [--write|--check]" >&2; exit 2 ;; esac
REPO="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
CONTRACT="$REPO/apt-dir/apt_contract.yaml"
OUTDIR="$REPO/apt-dir/harness/pi-coding-agent-agents"
CBC_DOC="$REPO/apt-dir/harness/codebuddy.md"

# 解释器解析（同 checks/_lib.sh）：PATH 上第一个 python3 未必带 PyYAML。
PY=""
for c in python3 /usr/bin/python3 python3.12 python3.13 python3.11; do
  if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY="$c"; break; fi
done
[ -n "$PY" ] || { echo "gen-role-agents: 需要 python3 + PyYAML（apt-dir/requirements.txt）" >&2; exit 3; }

"$PY" - "$MODE" "$CONTRACT" "$OUTDIR" "$CBC_DOC" <<'PYGEN'
import os, re, sys, yaml

mode, contract, outdir, cbc_doc = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
c = yaml.safe_load(open(contract, encoding="utf-8")) or {}
tp = c.get("third_party_skills") or {}
shapes = c.get("skills") or {}          # 角色形态：kind / pane / dispatch（这里的 skills 是角色形态块）
role_skills = tp.get("role_skills") or {}
names = set(tp.get("names") or [])
tools = c.get("role_tools") or {}
mcp = c.get("mcp_channels") or {}
extra = c.get("pi_coding_agent_extra_skills") or {}
index = c.get("hermes_index") or {}
aliases = (c.get("harness_tool_aliases") or {}).get("codebuddy") or {}
always = (c.get("harness_tool_always") or {}).get("codebuddy") or []
denied = c.get("role_denied_commands") or {}
deny_tpl = (c.get("harness_deny_map") or {}).get("codebuddy")

def quote(s):
    s = s.strip()
    return '"%s"' % s.replace('"', '\\"') if (":" in s or s.startswith(("-", "?", "*", "&", "!", "%", "@"))) else s

def render(role):
    """返回该角色的 frontmatter 行；数据不全时返回 None（由调用方报 SKIP）。"""
    if role not in tools or not index.get(role):
        return None
    t = tools[role].strip()
    ch = mcp.get(role)
    if ch:
        t = ", ".join([x for x in [t, *[("mcp:" + s) for s in ([ch] if isinstance(ch, str) else ch)]] if x])
    sk = [role, *[n for n in role_skills.get(role, []) if n in names], *(extra.get(role) or [])]
    seen = []
    for x in sk:                      # 去重保序
        if x not in seen: seen.append(x)
    return [
        "---",
        "name: %s" % role,
        "description: %s" % quote("%s（pi-coding-agent 命名子代理）" % index[role].strip()),
        "tools: %s" % t,
        "inheritProjectContext: true",
        "inheritSkills: false",
        "skills: %s" % ", ".join(seen),
        "systemPromptMode: append",
        "---",
    ]

def cbc_tools(role):
    """pi-coding-agent 工具名 → cbc 内置工具名（null 丢弃），再补必带工具。"""
    out = []
    for tok in [x.strip() for x in tools.get(role, "").split(",") if x.strip()]:
        m = aliases.get(tok, tok)
        if m and m not in out:
            out.append(m)
    for a in always:
        if a not in out:
            out.append(a)
    return ",".join(out)

def cbc_deny(role):
    """cbc 命令级 deny 参数；没有映射（或该 harness 表达不了）时返回空串。"""
    if not deny_tpl:
        return ""
    return ",".join(deny_tpl.format(cmd=c) for c in (denied.get(role) or []))

def cbc_block():
    lines = ["<!-- gen:role-tools:codebuddy（由 gen-role-agents.sh 生成，勿手改） -->",
             "派 teammate 时带的参数（由契约 `role_tools` / `role_denied_commands` 生成）：", "",
             "| 角色 | `--tools` | `--disallowedTools` |", "|---|---|---|"]
    for role in sorted(r for r in shapes if (shapes[r] or {}).get("dispatch") == "subagent"):
        lines.append("| `%s` | `%s` | `%s` |" % (role, cbc_tools(role), cbc_deny(role) or "（无）"))
    lines.append("")
    lines.append("（`Skill` 用来调用技能、`ToolSearch` 用来发现工具；MCP 如 REA 由 `.mcp.json` 注册，不进 `--tools`。"
                 "`--disallowedTools` 是**引擎级**拒绝：实测 `Bash(git push:*)` 直接报 deny rule，命令根本跑不出去。）")
    lines.append("<!-- /gen:role-tools:codebuddy -->")
    return "\n".join(lines)

rc = 0
for role in sorted(shapes):
    if (shapes[role] or {}).get("dispatch") != "subagent":
        continue                      # pane 角色没有 pi-coding-agent 子代理模板
    path = os.path.join(outdir, role + ".md")
    head = render(role)
    if head is None:
        print("SKIP\t%s\t契约缺 role_tools/hermes_index" % role); continue
    body = ""
    if os.path.isfile(path):
        txt = open(path, encoding="utf-8").read()
        m = re.match(r"\A---\n.*?\n---\n", txt, re.S)
        body = txt[m.end():] if m else ""      # 正文本体原样保留
    new = "\n".join(head) + "\n" + body
    if mode == "--write":
        os.makedirs(outdir, exist_ok=True)
        open(path, "w", encoding="utf-8").write(new)
        print("WROTE\t%s" % role)
    else:
        cur = open(path, encoding="utf-8").read() if os.path.isfile(path) else ""
        if cur == new:
            print("OK\t%s" % role)
        else:
            print("DRIFT\t%s\trun: bash apt-dir/scripts/gen-role-agents.sh --write" % role)
            rc = 1
# ② codebuddy 的 --tools 块（标记块替换；标记不存在则跳过并提示）
if os.path.isfile(cbc_doc):
    txt = open(cbc_doc, encoding="utf-8").read()
    m = re.search(r"<!-- gen:role-tools:codebuddy.*?-->.*?<!-- /gen:role-tools:codebuddy -->", txt, re.S)
    new_blk = cbc_block()
    if not m:
        print("SKIP\tcodebuddy\t缺标记块（<!-- gen:role-tools:codebuddy -->）")
    else:
        new_txt = txt[:m.start()] + new_blk + txt[m.end():]
        if mode == "--write":
            if new_txt != txt:
                open(cbc_doc, "w", encoding="utf-8").write(new_txt)
            print("WROTE\tcodebuddy --tools 块")
        elif new_txt == txt:
            print("OK\tcodebuddy --tools 块")
        else:
            print("DRIFT\tcodebuddy\trun: bash apt-dir/scripts/gen-role-agents.sh --write")
            rc = 1
sys.exit(rc)
PYGEN
