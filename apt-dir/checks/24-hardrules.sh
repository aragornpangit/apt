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
# 与 _lib.sh 的 REPO_MODE 不是一回事：本变量只判「仓级执行者(ci_gate/evals)的载体是否齐全」，
# 即能不能在本仓真正核到 CI job / 行为用例，而 _lib.sh 那个判「被检目录是不是维护仓」。
CI_CAPABLE = os.path.isfile(os.path.join(repo, ".gitlab-ci.yml")) and os.path.isfile(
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
        elif chk.startswith("path_deny_renders:"):
            # 路径 deny 的弱强制（2026-12-07）：声明为 cbc_flags 就必须真有渲染路径——
            # 契约有 role_write_denies、渲染模板有 harness_path_deny_map、安装器真渲染它，
            # 三者缺一即说明"执行者"只是声明。只在每角色 role-settings 里生效，故核 role_settings_dir。
            rel = chk.split(":", 1)[1].strip()
            script = os.path.join(repo, "apt-dir", "scripts", "install-skills.sh")
            txt = open(script, encoding="utf-8").read() if os.path.isfile(script) else ""
            declares = (c.get("role_write_denies") or {}).get(role) or []
            tpls = c.get("harness_path_deny_map") or {}
            rdirs = [(v or {}).get("role_settings_dir") for v in (c.get("harness_permission_files") or {}).values()]
            missing = []
            if not declares:
                missing.append("契约 role_write_denies.%s 为空" % role)
            if not [t for t in tpls.values() if t]:
                missing.append("契约缺 harness_path_deny_map")
            if rel not in [d for d in rdirs if d]:
                missing.append("harness_permission_files 无 role_settings_dir=%s" % rel)
            if "role_write_denies" not in txt or "harness_path_deny_map" not in txt:
                missing.append("install-skills.sh 未读取 role_write_denies / harness_path_deny_map")
            if missing:
                print("FAIL\t%s\t%s" % (label, "；".join(missing))); continue
        elif chk.startswith("behavior_case:"):
            name = chk.split(":", 1)[1].strip()
            if not CI_CAPABLE:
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
            if not CI_CAPABLE:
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
    FAIL)          bad "$who：$what"; a8_fail=1 ;;
  esac
done <<< "$A8_OUT"
[ -n "$A8_OUT" ] || { bad "A8 检查未产出结果（Python 解析段异常/契约损坏）"; exit "$fail"; }
[ "$a8_fail" = 0 ] || fail=1

# ---- A8b) 已移除 TM 的残留扫描（2026-11-26 用户裁定，DIR 373） ----
# 为什么放在这里：TM 是「整体移出」而不是「改名」——任何一处 apt-tm 字样
# 都意味着还有人按旧结构工作（派单给不存在的收件箱、引用不存在的模板）。
# 2026-12-05 只有限恢复 apt-te（Full/device 或已有 READY plan 的 te 执行子代理），故 TE 不再属于移除残留。
# 这类残留不产生报错，只会静默失效，所以必须有确定性执行者。
A8B_FAIL=0
apt_scan_removed_roles() {
  python3 - "$REPO" <<'PYA8B'
import os, re, sys
repo = sys.argv[1]
needles = ("apt" + "-t" + "m", "apt" + "_t" + "m")
# 纯角色缩写（TM）同样算残留：文档里写「派 TM」时链接、目录、模板都查不出问题，
# 但读的人会去找一个不存在的角色。只在**成词**时判（前后非字母数字/下划线），
# 避免命中 tmux / system / itemize 之类的普通词。
ABBREV = ("t" + "m",)
# 收容目录、变更记录、门自身与它的登记处（本文件与 registry 必须点名才能扫）。
# needles 用字面量拼接：门文本自身也在扫描范围内，直写字样会自己命中自己。
ALLOW_FILES = {"24-hardrules.sh", "registry.yaml", "CHANGELOG.md", "README.md"}
# 行为断言文件里的旧名是**判据本体**（断言「旧地址发不出去」必须直写旧名），不是残留。
# 但整文件放行会留下死角：同类文件里真写一句「派给旧角色」也扫不到。故按**行**放行：
# 只有该行同时带拒绝语义的 token 才免判；其余行照扫。
BEHAVIOR_FILES = {"10-a6b-perharness.sh", "test_apt.py"}
# 旧名的**专用形态**免判：`apt-tm` / `gone_tm` 这类把两个词拼起来的标识符——它们是
# 「如何识别旧名」的实现，不是「要求派给旧角色」。只豁免紧贴的形态，不豁免纯缩写。
IDENT = re.compile(r"[A-Za-z0-9_]*apt.?tm[A-Za-z0-9_]*")
# 删除裁定本身必须点名被删之物（「TM/TE 移出」「xxx 于 2026-11-26 移出」）：
# 同一行里有删除语义的 token 即算记录，不算残留。
REMOVAL_HINTS = ("移出", "退役", "不恢复", "attic/")
REJECT_HINTS = ("dir_case", "assertEqual", "assertNotEqual", "assertNotIn",
                "assertFalse", "returncode", "rc=2", "rc = 2", "拒绝", "拒发")
# 扫描根：只扫随仓分发的文本（脚本/门/文档/测试/角色技能），不扫项目业务代码与临时目录。
SCAN_DIRS = ["apt-dir", "tests", "scripts", "evals",
             "README.md", "DESIGN.md"] + sorted(
    d for d in os.listdir(repo) if d.startswith("apt-"))
for d in SCAN_DIRS:
    base = os.path.join(repo, d)
    if os.path.isfile(base):
        files_iter = [(repo, [], [d])]   # 与 os.walk 同形：（根、子目录、文件）
    elif os.path.isdir(base):
        files_iter = os.walk(base)
    else:
        continue
    for root, dirs, files in files_iter:
        dirs[:] = [x for x in dirs if x != "attic" and not x.startswith(".")]
        for fn in files:
            if fn in ALLOW_FILES:
                continue
            p = os.path.join(root, fn)
            try:
                text = open(p, encoding="utf-8").read()
            except (UnicodeDecodeError, OSError):
                continue
            in_behavior = fn in BEHAVIOR_FILES
            for i, line in enumerate(text.splitlines(), 1):
                if any(h in line for h in REMOVAL_HINTS):
                    continue  # 删除裁定/历史记录：点名被删之物是必须的
                bare = IDENT.sub(" ", line)   # 去掉 apt-tm / gone_tm 这类拼接标识符
                # 大小写不敏感（2026-12-01 修）：此前只匹配小写 tm/te，team.md 的
                # 「DM/TM」大写写法漏网——所谓「整体移出」残留扫描因此留了盲区。
                bare_ci = bare.lower()
                hit = any(n in bare_ci for n in needles) or any(
                    re.search(r"(?<![A-Za-z0-9_])" + a + r"(?![A-Za-z0-9_])", bare_ci) for a in ABBREV)
                if not hit:
                    continue
                if in_behavior and any(h in line for h in REJECT_HINTS):
                    continue  # 行为断言：直写旧名才判得出来
                print("FAIL\t残留 %s:%d\t%s" % (os.path.relpath(p, repo), i, line.strip()[:100]))
print("SUMMARY\t已移除角色残留扫描完成")
PYA8B
}
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    FAIL) bad "$who：$what"; A8B_FAIL=1 ;;
    SUMMARY) echo "---  $who $what" ;;
  esac
done <<< "$(apt_scan_removed_roles)"
[ "$A8B_FAIL" = 0 ] || fail=1

exit "$fail"
