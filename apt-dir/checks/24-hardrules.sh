#!/usr/bin/env bash
# A8 硬规则执行者映射（确定性审计，2026-11-22 新增）
#
# 为什么需要：md 正文里的「必须/不得」是**概率性**的——模型服从与否没人管。一条约束的确定性
# 等于它最靠前那个执行者的确定性：平台工具面 > 服务端 CI > 本地 hook > 门 > 数据/生成物 > 散文。
# 这条门把「散文里的硬规则」逼到台面上：每条都要声明执行者，且声明的执行者会被**真去核**；
# 没有执行者的（enforced_by: none）一律 WARN 并计数为 debt，不许当"已保证"讲。
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A8) 硬规则 → 执行者映射（确定性审计；无执行者计 debt） =="

A8_OUT="$(python3 - "$REPO" "$CONTRACT_YAML" <<'PYA8'
import os, re, sys, yaml

repo, contract = sys.argv[1], sys.argv[2]
c = yaml.safe_load(open(contract, encoding="utf-8")) or {}
rp = c.get("role_permissions") or {}
kinds = {"pi_coding_agent_tools", "claudecode_agent_tools", "codebuddy_agent_tools",
         "cbc_flags", "ci_gate", "gate", "hook", "evals", "none"}
CLAUDE_SUBDIR = ((c.get("harness_docs") or {}).get("claudecode_agents_dir")
                 or "claudecode-agents")
CBC_SUBDIR = ((c.get("harness_docs") or {}).get("codebuddy_agents_dir")
              or "codebuddy-agents")

# 2026-11-23 修（安装到项目的副本实测 HAS_FAIL）：仓级执行者（ci_gate / evals）
# 依赖**维护仓**里的文件（.gitlab-ci.yml、scripts/run-behavior-evals.sh）。
# 仓级维护脚本按契约 repo_scripts「不随安装分发」⇒ 装到项目里的副本根本没有这些文件，
# 于是行为用例与 CI job 断言必然判 FAIL —— 项目根本管不了 CI，装了 APT 反而全门禁红。
# 判据：仓级执行者只在维护仓里核；项目模式下标 SKIP（执行者仍在上游仓生效，不是 debt）。
REPO_MODE = os.path.isfile(os.path.join(repo, ".gitlab-ci.yml")) and os.path.isfile(
    os.path.join(repo, "scripts", "run-behavior-evals.sh"))

def tools_of(role):
    p = os.path.join(repo, "apt-dir", "harness", "pi-coding-agent-agents", role + ".md")
    if not os.path.isfile(p):
        return None
    m = re.search(r"^tools:\s*(.+)$", open(p, encoding="utf-8").read(), re.M)
    return [x.strip() for x in m.group(1).split(",") if x.strip()] if m else None

def ci_text():
    p = os.path.join(repo, ".gitlab-ci.yml")
    return open(p, encoding="utf-8").read() if os.path.isfile(p) else ""

def registry_levels():
    p = os.path.join(repo, "apt-dir", "checks", "registry.yaml")
    reg = yaml.safe_load(open(p, encoding="utf-8")) or {}
    return {str(e.get("file")): e.get("level") for e in (reg.get("checks") or [])}

def cbc_tools(role):
    """cbc 侧工具面 = role_tools × harness_tool_aliases.codebuddy + always（与生成器同算法）。"""
    al = (c.get("harness_tool_aliases") or {}).get("codebuddy") or {}
    aw = (c.get("harness_tool_always") or {}).get("codebuddy") or []
    out = []
    for tok in [x.strip() for x in (c.get("role_tools") or {}).get(role, "").split(",") if x.strip()]:
        m = al.get(tok, tok)
        if m and m not in out:
            out.append(m)
    for a in aw:
        if a not in out:
            out.append(a)
    return out

LEVELS = registry_levels()

def cbc_agent_tools(role):
    """codebuddy 命名子代理的工具面：读 `harness/codebuddy-agents/<role>.md` 的 tools 行。

    与 `cbc_tools()` 的区别：那个按契约推导（用于 `general-purpose` 退回态的 `--tools`），
    这个读**引擎真会执行的**定义文件 —— 文件与契约漂移由 A6o 抓，这里只判「白名单里真没那项」。
    """
    p = os.path.join(repo, "apt-dir", "harness", CBC_SUBDIR, role + ".md")
    if not os.path.isfile(p):
        return None
    m = re.search(r"^tools:\s*(.+)$", open(p, encoding="utf-8").read(), re.M)
    return [x.strip() for x in m.group(1).split(",") if x.strip()] if m else None

def claude_tools(role):
    """claudecode 侧工具面 = role_tools × harness_tool_aliases.claudecode + always（与生成器同算法）。

    直接读 `.claude/agents/<role>.md` 的 tools 行 —— 那才是引擎实际执行的白名单。
    """
    p = os.path.join(repo, "apt-dir", "harness", CLAUDE_SUBDIR, role + ".md")
    if not os.path.isfile(p):
        return None
    m = re.search(r"^tools:\s*(.+)$", open(p, encoding="utf-8").read(), re.M)
    return [x.strip() for x in m.group(1).split(",") if x.strip()] if m else None
debt = enforced = 0

for role in sorted(rp):
    for ent in (rp[role] or []):
        if not isinstance(ent, dict) or not ent.get("rule") or not ent.get("enforced_by"):
            print("FAIL\t%s\t条目缺 rule/enforced_by：%r" % (role, ent)); continue
        kind = str(ent["enforced_by"])
        chk = str(ent.get("check") or "")
        label = "%s: %s" % (role, ent["rule"][:38])
        if kind not in kinds:
            print("FAIL\t%s\t执行者类型非法：%s（want %s）" % (role, kind, "/".join(sorted(kinds))))
            continue
        # 声明了 check 就必须真核到；核不到 = 声明是假的。
        if chk.startswith("pi_coding_agent_tools_exclude:"):
            need = [x.strip() for x in chk.split(":", 1)[1].split(",") if x.strip()]
            got = tools_of(role)
            if got is None:
                print("FAIL\t%s\t声明 pi_coding_agent_tools 强制，但 %s.md 没有 tools 行" % (label, role)); continue
            bad = [t for t in need if t in got]
            if bad:
                print("FAIL\t%s\tpi 模板 tools 仍含 %s（执行者未真在执行）" % (label, ",".join(bad))); continue
        elif chk.startswith("cbc_deny:"):
            tpl = (c.get("harness_deny_map") or {}).get("codebuddy")
            if not tpl:
                print("FAIL\t%s\t契约缺 harness_deny_map.codebuddy" % label); continue
            cmds = (c.get("role_denied_commands") or {}).get(role) or []
            got = [tpl.format(cmd=x) for x in cmds]
            need = [x.strip() for x in chk.split(":", 1)[1].split(",") if x.strip()]
            bad = [x for x in need if x not in got]
            if bad:
                print("FAIL\t%s\tcbc deny 未声明 %s（现为 %s）" % (label, ",".join(bad), ",".join(got) or "空")); continue
        elif chk.startswith("claudecode_tools_exclude:"):
            need = [x.strip() for x in chk.split(":", 1)[1].split(",") if x.strip()]
            got = claude_tools(role)
            if got is None:
                print("FAIL\t%s\t声明 claudecode_agent_tools 强制，但 %s/%s.md 不存在或无 tools 行"
                      % (label, CLAUDE_SUBDIR, role)); continue
            bad = [t for t in need if t in got]
            if bad:
                print("FAIL\t%s\tclaude 命名子代理 tools 仍含 %s（执行者未真在执行）" % (label, ",".join(bad))); continue
        elif chk.startswith("codebuddy_tools_exclude:"):
            need = [x.strip() for x in chk.split(":", 1)[1].split(",") if x.strip()]
            got = cbc_agent_tools(role)
            if got is None:
                print("FAIL\t%s\t声明 codebuddy_agent_tools 强制，但 %s/%s.md 不存在或无 tools 行"
                      % (label, CBC_SUBDIR, role)); continue
            bad = [t for t in need if t in got]
            if bad:
                print("FAIL\t%s\tcbc 命名子代理 tools 仍含 %s（执行者未真在执行）" % (label, ",".join(bad))); continue
        elif chk.startswith("cbc_tools_exclude:"):
            need = [x.strip() for x in chk.split(":", 1)[1].split(",") if x.strip()]
            got = cbc_tools(role)
            bad = [t for t in need if t in got]
            if bad:
                print("FAIL\t%s\tcbc 工具面仍含 %s（执行者未真在执行）" % (label, ",".join(bad))); continue
        elif chk.startswith("install_renders:"):
            rel = chk.split(":", 1)[1].strip()
            script = os.path.join(repo, "apt-dir", "scripts", "install-skills.sh")
            txt = open(script, encoding="utf-8").read() if os.path.isfile(script) else ""
            declared = [(v or {}).get("project_settings") for v in (c.get("harness_permission_files") or {}).values()]
            if "harness_permission_files" not in txt or rel not in [d for d in declared if d]:
                print("FAIL\t%s\tinstall-skills.sh 未按契约渲染项目级权限文件 %s" % (label, rel)); continue
        elif chk.startswith("behavior_case:"):
            name = chk.split(":", 1)[1].strip()
            if not REPO_MODE:
                print("SKIP\t%s\t行为用例 %s 在上游维护仓核（项目副本无仓级脚本）" % (label, name))
                enforced += 1
                continue
            runner = os.path.join(repo, "scripts", "run-behavior-evals.sh")
            txt = open(runner, encoding="utf-8").read() if os.path.isfile(runner) else ""
            if ("need_case %s" % name) not in txt and ("%s" % name) not in txt:
                print("FAIL\t%s\t行为用例 %s 不存在于 scripts/run-behavior-evals.sh" % (label, name)); continue
        elif chk.startswith("script_registered:"):
            name = chk.split(":", 1)[1].strip()
            p = os.path.join(repo, "apt-dir", "scripts", name)
            tiers = (c.get("core_scripts") or []) + (c.get("optional_scripts") or [])
            if not os.path.isfile(p) or name not in tiers:
                print("FAIL\t%s\t脚本 %s 不存在或未在 core/optional_scripts 登记" % (label, name)); continue
        elif chk.startswith("ci_job_exists:"):
            want = chk.split(":", 1)[1].strip()
            if not REPO_MODE:
                print("SKIP\t%s\tCI job %s 在上游维护仓核（项目副本无 CI 配置）" % (label, want))
                enforced += 1
                continue
            if want not in ci_text():
                print("FAIL\t%s\tCI 未跑 %s（声明 ci_gate 但 CI 里没有）" % (label, want)); continue
        elif chk.startswith("gate_exists:"):
            f = chk.split(":", 1)[1].strip()
            if LEVELS.get(f) != "block":
                print("FAIL\t%s\t门 %s 不存在或不是 block 级" % (label, f)); continue
        elif chk:
            print("FAIL\t%s\t未知 check 类型：%s" % (label, chk)); continue
        if kind == "none":
            debt += 1
            print("WARN\t%s\t无执行者（debt）%s" % (label, ("｜" + ent["gap"]) if ent.get("gap") else ""))
        else:
            enforced += 1
            print("OK\t%s\t%s%s" % (label, kind, ("｜" + chk) if chk else ""))
print("SUMMARY\t硬规则 %d 条：有执行者 %d / 无执行者 %d（debt）" % (debt + enforced, enforced, debt))
PYA8
)"
a8_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)      ok "$who — $what" ;;
    WARN)    echo "WARN $who：$what" ;;
    SKIP)    echo "SKIP $who：$what" ;;
    SUMMARY) echo "---  $who $what" ;;
    FAIL)    bad "$who：$what"; a8_fail=1 ;;
  esac
done <<< "$A8_OUT"
[ "$a8_fail" = 0 ] || fail=1

exit "$fail"
