#!/usr/bin/env bash
# migrate-naming.sh —— 把旧文档命名迁移到契约 naming_contract 的新命名（2026-12-02）。
#
# 用法：
#   bash migrate-naming.sh [--root <项目根>] [--apply] [--no-refs]
#   bash migrate-naming.sh --help
#
# 迁移的旧 → 新（时间戳统一 YYMMDD-HHMM / YYMMDDHHMM -> YYMMDDTHHMM）：
#   {seq}-prd-{slug}-…-V{N}.md / prd{seq}-…（旧时间戳）-> prd{seq}-{slug}-…-V{N}.md  docs/pd/prd/
#       ↑ PRD 交付件已于 6e090a2 退役，历史件只做命名归一、不转 SPEC（2026-12-14 裁决）
#   {seq}-spec-{slug}-…-V{N}.md             -> {seq}.spc-{slug}-…-V{N}.md      docs/pd/spec/
#   {seq}.{NN}-ticket-{slug}-…-V{N}.md      -> {seq}.tck{NN}-{slug}-…         docs/dev/tickets/
#   {seq}-ticket-{slug}-…-V{N}.md           -> {seq}.tck{NN}-{slug}-…         （无父 SPEC，NN 自动分配）
#   spc{seq}.tck{NN}-{slug}-…-V{N}.md       -> {seq}.tck{NN}-{slug}-…         （旧 SPEC 前缀）
#   {seq}.{NN}-ana{NN}-… / -analysis-… / -research-…  -> {seq}.ana{NN}-…   docs/analysisDpt/
#   spc{seq}.tck{NN}.ana{NN}-…              -> {seq}.ana{NN}-…                （旧工单级调研上收到需求级）
#   已是新前缀但时间戳仍是旧写法的，只做时间戳归一。
#
# 行为：
#   - 默认 dry-run，只打印计划；--apply 才移动文件并改写 docs/ 内的引用。
#   - 先算完整计划；**任一目标冲突则整体不写**（rc=1），避免半迁移。
#   - 目标目录不存在时创建（docs/analysisDpt）。
#   - 在 git 工作区内优先 `git mv` 保留历史；未跟踪文件退回 `mv`。
#   - 幂等：已是规范名的文件跳过；重复运行 planned=0。
#
# 退出码：0=成功（含无事可做）；1=存在目标冲突（未写任何文件）；2=用法/环境错误；3=缺 python3。
set -u

ROOT=""; APPLY=0; REFS=1
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2:?missing --root value}"; shift ;;
    --apply) APPLY=1 ;;
    --no-refs) REFS=0 ;;
    -h|--help) sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "migrate-naming: 未知参数 $1" >&2; exit 2 ;;
    *) echo "migrate-naming: 多余的参数 $1" >&2; exit 2 ;;
  esac
  shift
done

SELF_DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
if [ -z "$ROOT" ]; then
  # shellcheck disable=SC1091
  . "$SELF_DIR/lib-apt.sh"
  ROOT="$(apt_root)"
fi
ROOT="$(cd -P "$ROOT" 2>/dev/null && pwd -P)" || { echo "migrate-naming: 项目根不存在" >&2; exit 2; }
PY="$(bash "$SELF_DIR/apt-python.sh" --need plain 2>/dev/null || true)"
[ -n "$PY" ] && command -v "$PY" >/dev/null 2>&1 || { echo "migrate-naming: 需要 python3" >&2; exit 3; }

exec "$PY" - "$ROOT" "$APPLY" "$REFS" <<'PY'
import os
import re
import subprocess
import sys

root, apply_s, refs_s = sys.argv[1], sys.argv[2], sys.argv[3]
apply = apply_s == "1"
do_refs = refs_s == "1"

DOCS = os.path.join(root, "docs")
# 2026-12-14 修：此前 DIR_SPEC 连续赋了两次值（先 pd/prd 再被 pd/spec 覆盖），
# 于是 prd 分支实际扫的是 docs/pd/spec —— docs/pd/prd 里的历史 PRD 件永远扫不到，
# 反倒在 spec 目录里刷出一堆 "SKIP prd ...（未识别的命名）"。两个目录必须分开。
#
# PRD 迁往目标（planM 裁决，随 plans 2026-12-14）：PRD 交付件已于 6e090a2 退役
# （需求正文并入 SPEC）。历史 PRD 件**不删、不改写成 SPEC**，只做命名归一到历史
# 兼容名 prd{seq}-…（时间戳 YYMMDDTHHMM），原地留在 docs/pd/prd/。
DIR_PRD = os.path.join(DOCS, "pd", "prd")
DIR_SPEC = os.path.join(DOCS, "pd", "spec")
DIR_TICKET = os.path.join(DOCS, "dev", "tickets")
DIR_ANALYST = os.path.join(DOCS, "analysisDpt")
DIR_ANALYST_LEGACY = os.path.join(DOCS, "dev", "analyst")
DIR_DEV = os.path.join(DOCS, "dev")

# 旧时间戳三种写法都认：YYMMDD-HHMM（旧分隔）、YYMMDDHHMM（12 位）、已规范的 YYMMDDTHHMM。
# 第二个空组 `hm` 只为让 groupdict() 键集保持稳定（老代码按 g["hm"] 取值）。
TS = r"(?P<ts>\d{6}-\d{4}|\d{12}|\d{8}T\d{4})(?P<hm>)"
CANON = r"\d{8}T\d{4}"


def md_files(d):
    if not os.path.isdir(d):
        return []
    return sorted(f for f in os.listdir(d) if f.endswith(".md"))


def norm(ts, hm=None):
    """归一为 YYMMDDTHHMM（日期与时刻用 T 分隔）。"""
    if "-" in ts:
        a, b = ts.split("-", 1)
        return a + "T" + b
    if "T" in ts:
        return ts
    return ts[:6] + "T" + ts[6:]


plan = []          # dict(kind, src, dst, src_name, dst_name)
conflicts = []


def add(kind, src, dst_name, dst_dir):
    plan.append({
        "kind": kind,
        "src": src,
        "src_name": os.path.basename(src),
        "dst_name": dst_name,
        "dst": os.path.join(dst_dir, dst_name),
    })


# ---- 产品文档：SPEC / SPEC -------------------------------------------------
def prd_name(g):
    return "prd%s-%s-%s-V%s.md" % (g["seq"], g["slug"], norm(g["ts"], g["hm"]), g["v"])


def spec_name(g):
    return "%s.spc-%s-%s-V%s.md" % (g["seq"], g["slug"], norm(g["ts"], g["hm"]), g["v"])


for kind, d, old_prefix, pre_re, mk, canon_re in (
    ("prd", DIR_PRD, "prd", r"^prd(?P<seq>\d+)-(?P<slug>.+)-%s-V(?P<v>\d+)\.md$",
     prd_name, r"^prd\d+-.+-%s-V\d+\.md$"),
    ("spec", DIR_SPEC, "spec", r"^(?P<seq>\d+)\.spc-(?P<slug>.+)-%s-V(?P<v>\d+)\.md$",
     spec_name, r"^\d+\.spc-.+-%s-V\d+\.md$"),
):
    for name in md_files(d):
        m = (re.match(r"^(?P<seq>\d+)-%s-(?P<slug>.+)-%s-V(?P<v>\d+)\.md$" % (old_prefix, TS), name)
             or re.match(pre_re % TS, name))
        if m:
            add(kind, os.path.join(d, name), mk(m.groupdict()), d)
            continue
        # 已规范或未知命名：不计划，若不认识则提示。
        if not re.match(canon_re % CANON, name):
            print("SKIP  %-6s %s（未识别的命名）" % (kind, name))

# ---- 工单：先解析有 NN 的，再给无父 SPEC 的票分配 NN ----------------------
ticket_entries = []   # (seq, nn|None, src, slug, ts, v, kind_tag)
used_nn = {}          # seq -> set(int)

for name in md_files(DIR_TICKET):
    if re.match(r"^(\d+)\.tck(\d+)-.+-%s-V\d+\.md$" % CANON, name):
        m = re.match(r"^(?P<seq>\d+)\.tck(?P<nn>\d+)-", name)
        used_nn.setdefault(m.group("seq"), set()).add(int(m.group("nn")))
        continue
    m = re.match(
        r"^(?P<seq>\d+)\.(?P<nn>\d+)-ticket-(?P<slug>.+)-%s-V(?P<v>\d+)\.md$" % TS, name)
    if m:
        g = m.groupdict()
        used_nn.setdefault(g["seq"], set()).add(int(g["nn"]))
        ticket_entries.append((g["seq"], g["nn"], os.path.join(DIR_TICKET, name),
                               g["slug"], g["ts"], g["hm"], g["v"]))
        continue
    m = re.match(r"^(?P<seq>\d+)-ticket-(?P<slug>.+)-%s-V(?P<v>\d+)\.md$" % TS, name)
    if m:
        g = m.groupdict()
        ticket_entries.append((g["seq"], None, os.path.join(DIR_TICKET, name),
                               g["slug"], g["ts"], g["hm"], g["v"]))
        continue
    m = re.match(
        r"^spc(?P<seq>\d+)\.tck(?P<nn>\d+)-(?P<slug>.+)-%s-V(?P<v>\d+)\.md$" % TS, name)
    if m:
        g = m.groupdict()
        used_nn.setdefault(g["seq"], set()).add(int(g["nn"]))
        ticket_entries.append((g["seq"], g["nn"], os.path.join(DIR_TICKET, name),
                               g["slug"], g["ts"], g["hm"], g["v"]))
        continue
    print("SKIP  ticket %s（未识别的命名）" % name)

# 无父 SPEC 的票：按 seq 分组、时间序分配下一个空闲 .tckNN
standalone = [e for e in ticket_entries if e[1] is None]
for e in sorted((e for e in ticket_entries if e[1] is not None),
                key=lambda x: (x[0], int(x[1]))):
    seq, nn, src, slug, ts, hm, v = e
    add("ticket", src, "%s.tck%02d-%s-%s-V%s.md" % (seq, int(nn), slug, norm(ts, hm), v), DIR_TICKET)

for e in sorted(standalone, key=lambda x: (x[0], x[4], x[5], int(x[6]), x[2])):
    seq, _, src, slug, ts, hm, v = e
    used = used_nn.setdefault(seq, set())
    nn = 1
    while nn in used:
        nn += 1
    used.add(nn)
    add("ticket", src, "%s.tck%02d-%s-%s-V%s.md" % (seq, nn, slug, norm(ts, hm), v), DIR_TICKET)

# ---- 调研报告：需求级，统一落 docs/analysisDpt/{seq}.ana{NN}（2026-12-04 用户裁定）----
# 旧工单级命名（docs/dev/analyst 与 docs/dev 顶层的 spc{seq}.tck{NN}.ana{NN}）一并上收。
ana_used = {}   # seq -> set(int)
research_entries = []

for d in (DIR_ANALYST, DIR_ANALYST_LEGACY, DIR_DEV):
    for name in md_files(d):
        if re.match(r"^(\d+)\.ana(\d+)-.+-%s-V\d+\.md$" % CANON, name):
            m = re.match(r"^(?P<seq>\d+)\.ana(?P<ana>\d+)-", name)
            ana_used.setdefault(m.group("seq"), set()).add(int(m.group("ana")))
            continue
        m = (re.match(
            r"^(?P<seq>\d+)\.(?P<nn>\d+)-ana(?P<ana>\d+)-(?P<slug>.+)-%s-V(?P<v>\d+)\.md$" % TS, name)
            or re.match(
            r"^spc(?P<seq>\d+)\.tck(?P<nn>\d+)\.ana(?P<ana>\d+)-(?P<slug>.+)-%s-V(?P<v>\d+)\.md$" % TS, name))
        if m:
            g = m.groupdict()
            research_entries.append((g["seq"], g["ana"], os.path.join(d, name),
                                     g["slug"], g["ts"], g["hm"], g["v"]))
            continue
        m = re.match(
            r"^(?P<seq>\d+)\.(?P<nn>\d+)-(?:analysis|research)-(?P<slug>.+)-%s-V(?P<v>\d+)\.md$" % TS, name)
        if m:
            g = m.groupdict()
            research_entries.append((g["seq"], None, os.path.join(d, name),
                                     g["slug"], g["ts"], g["hm"], g["v"]))
            continue
        if d == DIR_ANALYST:
            print("SKIP  research %s（未识别的命名）" % name)

for seq, ana, src, slug, ts, hm, v in sorted(
        research_entries, key=lambda x: (x[0], x[1] is None, x[4], x[5], x[3])):
    if ana is None:
        used = ana_used.setdefault(seq, set())
        a = 1
        while a in used:
            a += 1
        used.add(a)
        ana = str(a)
    else:
        ana_used.setdefault(seq, set()).add(int(ana))
    add("research", src,
        "%s.ana%02d-%s-%s-V%s.md" % (seq, int(ana), slug, norm(ts, hm), v),
        DIR_ANALYST)

# ---- 冲突检测：同目标多源 或 目标已存在 -----------------------------------
by_dst = {}
for p in plan:
    if p["src"] == p["dst"]:
        continue
    by_dst.setdefault(p["dst"], []).append(p)
    if os.path.exists(p["dst"]):
        conflicts.append("目标已存在：%s <- %s" % (
            os.path.relpath(p["dst"], root), os.path.relpath(p["src"], root)))
for dst, items in by_dst.items():
    if len(items) > 1:
        conflicts.append("多源映射到同一目标：%s <- %s" % (
            os.path.relpath(dst, root),
            ", ".join(os.path.relpath(i["src"], root) for i in items)))

# 去重（同一 src 只报一次）
plan = [p for p in plan if p["src"] != p["dst"]]
seen = set()
dedup = []
for p in plan:
    if p["src"] in seen:
        continue
    seen.add(p["src"])
    dedup.append(p)
plan = dedup

for p in plan:
    print("PLAN  %-8s %s -> %s" % (
        p["kind"], os.path.relpath(p["src"], root), os.path.relpath(p["dst"], root)))

if conflicts:
    for c in conflicts:
        print("CONFLICT %s" % c, file=sys.stderr)
    print("SUMMARY planned=%d conflicts=%d applied=0（有冲突，未写任何文件）" % (len(plan), len(conflicts)))
    sys.exit(1)

if not apply:
    print("SUMMARY planned=%d conflicts=0 applied=0 refs=0（dry-run；加 --apply 执行）" % len(plan))
    sys.exit(0)

# ---- 执行：git mv / mv ----------------------------------------------------
git_ok = subprocess.run(["git", "-C", root, "rev-parse", "--git-dir"],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
renamed = 0
for p in plan:
    os.makedirs(os.path.dirname(p["dst"]), exist_ok=True)
    rel = os.path.relpath(p["src"], root)
    tracked = git_ok and subprocess.run(
        ["git", "-C", root, "ls-files", "--error-unmatch", rel],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
    if tracked:
        subprocess.run(["git", "-C", root, "mv", rel, os.path.relpath(p["dst"], root)], check=True)
    else:
        os.rename(p["src"], p["dst"])
    renamed += 1

# ---- 改写 docs/ 内引用 ----------------------------------------------------
refs_changed = 0
if do_refs and plan:
    repl = {}
    for p in plan:
        old_rel = os.path.relpath(p["src"], root)
        new_rel = os.path.relpath(p["dst"], root)
        repl[old_rel] = new_rel
        repl[p["src_name"]] = p["dst_name"]
    for dirpath, dirnames, filenames in os.walk(DOCS):
        dirnames[:] = [d for d in dirnames if d not in (".git", "attic", "node_modules")]
        for fn in filenames:
            if not fn.endswith(".md"):
                continue
            path = os.path.join(dirpath, fn)
            try:
                text = open(path, encoding="utf-8").read()
            except (UnicodeDecodeError, OSError):
                continue
            new = text
            for old, nw in sorted(repl.items(), key=lambda kv: -len(kv[0])):
                new = new.replace(old, nw)
            if new != text:
                open(path, "w", encoding="utf-8").write(new)
                refs_changed += 1
                print("REFS  %s" % os.path.relpath(path, root))

print("SUMMARY planned=%d conflicts=0 applied=%d refs=%d%s" % (
    len(plan), renamed, refs_changed, "" if do_refs else "（--no-refs）"))
sys.exit(0)
PY
