#!/usr/bin/env bash
# A6c pi-coding-agent agent 白名单可注入性
# 切片自 check-apt.sh 435-487（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6c) pi-coding-agent agent 白名单可注入性 =="
# pi-coding-agent 的 skills 白名单不能包含会被 disable-model-invocation 过滤的技能。
# 找不到技能时只 WARN；可选辅助技能不构成核心安装依赖。
A6C_OUT="$(python3 - "$REPO" "$ROOT" <<'PYSK'
import os, re, sys, glob
repo, root = sys.argv[1], sys.argv[2]
home = os.path.expanduser("~")
roots = [
    os.path.join(root, ".agents", "skills"),
    os.path.join(repo, ""),
    os.path.join(home, ".agents", "skills"),
    os.path.join(home, ".pi", "agent", "skills"),
]

def find(name):
    for r in roots:
        p = os.path.join(r, name, "SKILL.md")
        if os.path.isfile(p):
            return p
    p = os.path.join(repo, name, "SKILL.md")
    return p if os.path.isfile(p) else None

for f in sorted(glob.glob(os.path.join(repo, "apt-dir", "harness", "pi-coding-agent-agents", "apt-*.md"))):
    txt = open(f, encoding="utf-8").read()
    m = re.search(r"^skills:\s*(.+)$", txt, re.M)
    base = os.path.basename(f)
    if not m:
        print("WARN\t%s\t(no skills field)" % base)
        continue
    for n in [x.strip() for x in m.group(1).split(",") if x.strip()]:
        p = find(n)
        if not p:
            print("WARN\t%s\t%s\tnot installed in this environment" % (base, n))
            continue
        head = open(p, encoding="utf-8").read()[:1200]
        if re.search(r"^disable-model-invocation:\s*true", head, re.M):
            print("FAIL\t%s\t%s\tfiltered by disable-model-invocation (move to prompt path)" % (base, n))
        else:
            print("OK\t%s\t%s" % (base, n))
PYSK
)"
a6c_fail=0
while IFS=$'\t' read -r st who what extra; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "pi-coding-agent agent $who: $what 可注入" ;;
    WARN) ok "pi-coding-agent agent $who: $what 跳过（$extra）" ;;
    FAIL) bad "pi-coding-agent agent $who: $what —— $extra"; a6c_fail=1 ;;
  esac
done <<< "$A6C_OUT"
[ -n "$A6C_OUT" ] || { bad "A6c 检查未产出结果（Python 解析段异常/契约损坏）"; exit "$fail"; }
[ "$a6c_fail" = 0 ] || fail=1

# 内容断言（2026-11-21 加）：pi-coding-agent 副本是 pi-coding-agent 实际执行的正文，浓缩时不许丢掉关键判据。
# 2026-11-22（B2）：判据句改为从契约 pi_coding_agent_invariants 读取，并要求「正典 ∧ 副本」两边都有；
# 另加段落级相似度软检查（WARN），把「副本有、正典没有对应句」的可疑漂移暴露出来。
A6C_PARITY="$(python3 - "$REPO" <<'PYPAR' 2>/dev/null
import os, re, sys
repo = sys.argv[1]
canon_dir = os.path.join(repo, "apt-dir")
def read(p):
    try: return open(p, encoding="utf-8").read()
    except OSError: return ""
def body(t):
    return re.sub(r"\A---\s*\n.*?\n---\s*\n", "", t, flags=re.S)
def toks(s):
    s = re.sub(r"`|\*\*|\(|\)|（|）|,|，|、|。|：|:|/| ", "", s)
    return set(re.findall(r"[\u4e00-\u9fff]{2,}|[A-Za-z_][A-Za-z0-9_-]{2,}", s))
# 正典语料：全部角色正文 + 团队文档
canon_lines = []
for root, _dirs, files in os.walk(os.path.join(canon_dir, "team")):
    for f in files:
        if f.endswith(".md"): canon_lines += body(read(os.path.join(root, f))).splitlines()
for d in sorted(os.listdir(repo)):
    if d.startswith("apt-"):
        canon_lines += body(read(os.path.join(repo, d, "SKILL.md"))).splitlines()
canon_toks = [(l.strip(), toks(l)) for l in canon_lines if l.strip()]
per_role = {}
for rel in sorted(os.listdir(os.path.join(canon_dir, "harness", "pi-coding-agent-agents"))):
    if not rel.startswith("apt-") or not rel.endswith(".md"): continue
    role = rel[:-3]
    p = os.path.join(canon_dir, "harness", "pi-coding-agent-agents", rel)
    t = body(read(p))
    for line in t.splitlines():
        line = line.strip()
        if not line.startswith("- "): continue
        # 副本专属的运行说明（pi-coding-agent 无 Skill 工具时的直读约定）在正典里本就没有对应句，跳过
        if "pi-coding-agent 无通用 Skill 工具" in line: continue
        lt = toks(line)
        if len(lt) < 3: continue
        best, bl = 0.0, ""
        for cl, ct in canon_toks:
            if not ct: continue
            inter = len(lt & ct)
            if not inter: continue
            score = inter / max(1, min(len(lt), len(ct)))
            if score > best: best, bl = score, cl
        if best < 0.4:
            per_role.setdefault(role, []).append((best, line[:70]))
for role, rows in per_role.items():
    for best, line in sorted(rows)[:3]:
        print("WARN\t%s\t%s\tbest=%.2f" % (role, line, best))
PYPAR
)"
while IFS=$'\t' read -r st role line extra; do
  [ -n "${st:-}" ] || continue
  # 软检查：只提示，不计入 ok/bad（副本天然会压缩措辞，阈值以下不等于漂移）
  case "$st" in
    WARN) echo "WARN pi-coding-agent 副本 $role 段落相似度低（人工确认是否漂移）：$line [$extra]" ;;
  esac
done <<< "$A6C_PARITY"

# 硬断言：副本必须含「契约 pi_coding_agent_invariants 为该角色声明的判据句」之一。
# 2026-12-01 修：原先逐字锁死三条英文/中文片段（GATE INCONCLUSIVE / 只归 AE / 四权只属），
# 与契约「不使用固定措辞作为内容正确性的断言」立场冲突，换措辞即假 FAIL。现改为从契约
# 读取短语集合，命中任一同义判据即算覆盖；短语本身可随措辞演进在契约里扩充。
A6C_ASSERT_OUT="$(python3 - "$REPO" "$CONTRACT_YAML" "$APT_PROFILE" <<'PYASSERT'
import os, sys, yaml
repo, contract_path, profile = sys.argv[1:4]
c = yaml.safe_load(open(contract_path, encoding="utf-8")) or {}
inv = c.get("pi_coding_agent_invariants") or {}
shapes = c.get("skills") or {}
explicit = os.environ.get("APT_ROLES", "").split()
installed = set(explicit) if explicit else (
    set(((c.get("profiles") or {}).get(profile) or {}).get("roles") or [])
    if profile else None
)
for role, phrases in sorted(inv.items()):
    if installed is not None and role not in installed:
        continue
    # 2026-12-07：pane 角色没有 pi-coding-agent 子代理模板（副本不存在），
    # 判据句只核正典（下面 A6C_INV 段负责），这里跳过。
    if (shapes.get(role) or {}).get("dispatch") != "subagent":
        continue
    p = os.path.join(repo, "apt-dir", "harness", "pi-coding-agent-agents", role + ".md")
    try: text = open(p, encoding="utf-8").read()
    except OSError: text = ""
    hit = [ph for ph in phrases if ph in text]
    if hit:
        print("OK\t%s\t命中判据句：%s" % (role, " / ".join(hit)))
    else:
        print("FAIL\t%s\t副本缺全部判据句（want 任一：%s）" % (role, " / ".join(phrases)))
PYASSERT
)"
while IFS=$'\t' read -r st role what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "pi-coding-agent 副本 $role：$what" ;;
    FAIL) bad "pi-coding-agent 副本 $role：$what" ;;
  esac
done <<< "$A6C_ASSERT_OUT"
# 空输出只可能是「一段都没跑」或「解析段异常」；后者由下面的 A6C_INV 段报（它总要产出结果）。
# 子树里没有 subagent 角色（纯 pane 语料极少数情况）时不算红。

# --- A6C_INV: 正典总是核；副本只对 subagent 角色核 ---
# 契约声明的不变量：正典与副本两边都必须有（任一边删句即红）
# 注意：安装到项目后（copy/link），正典在 $SKILLS_DIR 下，不在 $REPO（$REPO 只保证有 apt-dir/）。
# 只认 REPO 会让「装出来的项目」全红——本轮实测被 5 个回归用例抓出。
A6C_INV="$(python3 - "$SKILLS_DIR" "$REPO" "$CONTRACT_YAML" "$APT_PROFILE" <<'PYINV'
import os, sys, yaml
skills_dir, repo, contract_path, profile = sys.argv[1:5]
c = yaml.safe_load(open(contract_path, encoding="utf-8")) or {}
inv = c.get("pi_coding_agent_invariants") or {}
shapes = c.get("skills") or {}
explicit = os.environ.get("APT_ROLES", "").split()
installed = set(explicit) if explicit else (
    set(((c.get("profiles") or {}).get(profile) or {}).get("roles") or [])
    if profile else None
)
if not inv:
    print("FAIL\t-\t契约缺 pi_coding_agent_invariants（副本一致性判据没有单一来源）")


def pick(*cands):
    for p in cands:
        if os.path.isfile(p):
            return p
    return cands[0]


for role, phrases in inv.items():
    if installed is not None and role not in installed:
        continue
    is_sub = (shapes.get(role) or {}).get("dispatch") == "subagent"
    copy = pick(os.path.join(repo, "apt-dir", "harness", "pi-coding-agent-agents", role + ".md"),
                os.path.join(skills_dir, "apt-dir", "harness", "pi-coding-agent-agents", role + ".md"))
    canon = pick(os.path.join(skills_dir, role, "SKILL.md"),
                 os.path.join(repo, role, "SKILL.md"))
    targets = [("正典", canon)] + ([("副本", copy)] if is_sub else [])
    for ph in phrases:
        for label, path in targets:
            try: text = open(path, encoding="utf-8").read()
            except OSError: text = ""
            if ph not in text:
                print("FAIL\t%s\t%s 缺判据句：%s" % (role, label, ph))
            else:
                print("OK\t%s\t%s 含判据句：%s" % (role, label, ph))
PYINV
)"
while IFS=$'\t' read -r st role what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "pi-coding-agent 不变量 $role $what" ;;
    FAIL) bad "pi-coding-agent 不变量 $role $what" ;;
  esac
done <<< "$A6C_INV"
[ -n "$A6C_INV" ] || { bad "A6c 不变量检查未产出结果（Python 解析段异常/契约损坏）"; exit "$fail"; }

exit "$fail"
