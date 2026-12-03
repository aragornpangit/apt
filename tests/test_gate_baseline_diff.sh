#!/usr/bin/env bash
# test_gate_baseline_diff.sh —— review-gate.sh `--baseline-diff` 模式的自证（票 d52 / DIR 137）。
#
# 判据（对应票 d52 §3 六条）：
#   P1 基线树 ⇒ 两个 scope 都 new_fp=0 ok=yes、rc=0、.fp 落盘且文件头 sha 与文件名一致
#   P2 本树新增一条违规 ⇒ new_fp≥1、逐条点名 `### BASELINE_LINT_NEW`、rc=1；撤销后回到 rc=0
#   P3 修掉基线里的错 ⇒ removed_fp≥1、head_fp<base_fp、rc=0（不许因为「值不同」判红）
#   P4 同时新增两条、修掉两条 ⇒ base_fp==head_fp 但 new_fp=2 ⇒ rc=1
#   P5 默认验证：第二次起**仍重算基线**并与存件逐条比对（`source=stored+verified` +
#      `BASELINE_FP_VERIFY … match=yes`），读数与首次逐字相同
#   P6 不加 --baseline-diff 时四段门读数不变（回归）
#   N1 手改 .fp 里一行指纹（不动文件名 sha）⇒ `### BASELINE_FP_TAMPERED` + rc=1（且不静默重算）
#   N2 .fp 段内 count 与行数不符 ⇒ TAMPERED + rc=1
#   N3 --baseline-ref 不存在 ⇒ rc=2（不静默判绿）
#   N4 非 python 语言 ⇒ UNSUPPORTED + rc=4（空门不得给绿）
#   F1 伪造：手写指纹进段 + count+1 + 重算 fpsha256（自哈希自洽）⇒ 默认必须重算基线比对，
#      重算≠存件 ⇒ TAMPERED/MISMATCH + rc≠0；任何情形下都不许 new_fp=0 ok=yes rc=0（判据 7）
#   D1 .fp 头 ruff 版本与当前不一致 ⇒ `### BASELINE_TOOL_DRIFT` + rc≠0；还原后 rc=0（判据 8）
#   P9 STALE 收窄（判据 9）：只清本 lang/本 sha 的遗留件，其它 sha 的 .fp 保留并如实报告
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
G="$HERE/../apt-dir/scripts/review-gate.sh"
[ -f "$G" ] || { echo "缺 $G"; exit 1; }

pass=0; fail=0
ok()   { printf 'PASS  %s\n' "$1"; pass=$((pass+1)); }
bad()  { printf 'FAIL  %s\n' "$1"; fail=$((fail+1)); }
skip() { printf 'SKIP  %s\n' "$1"; }

# 本模式只覆盖 ruff/mypy：缺任一个都判不了，记 SKIP（CI 装了 apt-dir/requirements.txt 后转 PASS）。
HAVE_RUFF=0; HAVE_MYPY=0
command -v ruff >/dev/null 2>&1 && HAVE_RUFF=1
command -v mypy >/dev/null 2>&1 && HAVE_MYPY=1
if [ "$HAVE_RUFF" != 1 ] || [ "$HAVE_MYPY" != 1 ]; then
  echo "SKIP 缺 ruff/mypy（ruff=$HAVE_RUFF mypy=$HAVE_MYPY），--baseline-diff 全组不测"
  exit 0
fi

# 造仓：master 上先有 2 条 ruff 违规 + 1 条 mypy 类型错（= 既存欠账），再开工作分支。
# 基线判据全部靠 --baseline-ref=master（本仓无 origin/master，缺省回退路径另测）。
# 票 d59 P2-1 起：`--baseline-ref` 解析到 HEAD 自身 ⇒ rc=2（自证绿通道）。所以工作必须
# 落在一个**与 master 不同 sha** 的分支上（真实评审形态），否则整套臂都只能测 rc=2。
# 注意：伪 fixture 的 feat 提交只加 README.md（非 python）⇒ 指纹与基线逐字相同。
mkrepo() {
  local r; r="$(mktemp -d)"
  ( cd "$r" && git init -q -b master . \
    && git config user.email t@t && git config user.name t )
  cat > "$r/app.py" <<'EOF'
import os


def unused_one():
    y = 1          # F841
    return 0


def unused_two():
    z = 2          # F841
    return 0


def typed(x: int) -> int:
    return x + "s"  # mypy: Unsupported operand types
EOF
  cat > "$r/test_ok.py" <<'EOF'
def test_ok():
    assert True
EOF
  ( cd "$r" && git add -A && git commit -qm base \
    && git checkout -q -b feat && echo '# feat' > README.md \
    && git add -A && git commit -qm 'feat: 基线之后的正常改动' )
  printf '%s' "$r"
}

R="$(mkrepo)"
GATE() { bash "$G" --root "$R" --lang python --baseline-diff --baseline-ref=master "$@"; }

# ---------- P1：基线树上 new_fp=0 / rc=0 / .fp 落盘 ----------
out="$(GATE 2>&1)"; rc=$?
FP="$(printf '%s' "$out" | sed -n 's/^### BASELINE_FP scope=[^ ]* path=\([^ ]*\).*/\1/p' | head -n 1)"
[ -n "$FP" ] && FP="$R/$FP"
# 测试自己的 .fp 备份目录：**不能**放在 baselines/ 下（票 d59 P2-3 起验证路径也会清
# `.fp.tmp|.fp.orig|.fp.bak`，放在那里会被自己的 STALE 清理当成遗留件删掉）。
SAVE="$(mktemp -d)"
rubase="$(printf '%s' "$out" | sed -n 's/^### BASELINE_LINT scope=ruff .*base_fp=\([0-9]*\).*/\1/p')"
{ [ "$rc" = 0 ] \
  && printf '%s' "$out" | grep -q '^### BASELINE_LINT scope=ruff .*new_fp=0 .*ok=yes' \
  && printf '%s' "$out" | grep -q '^### BASELINE_LINT scope=mypy .*new_fp=0 .*ok=yes'; } \
  && ok "P1 基线树两个 scope 都 new_fp=0 ok=yes，rc=0" \
  || bad "P1 rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
{ [ -n "$FP" ] && [ -f "$FP" ]; } && ok "P1b .fp 落盘：${FP#"$R"/}" || bad "P1b .fp 未落盘（path=$FP）"
fnsha="$(basename "$FP" .fp | sed 's/^[a-z]*-//')"
hdsha="$(sed -n 's/^# sha: //p' "$FP" 2>/dev/null | head -n1)"
{ [ -n "$hdsha" ] && [ "$fnsha" = "$hdsha" ]; } \
  && ok "P1c 文件头 sha=$hdsha 与文件名 sha 一致" || bad "P1c 文件名 sha=$fnsha vs 头 sha=$hdsha"
[ "$rubase" -ge 2 ] 2>/dev/null && ok "P1d 基线 ruff 指纹数 base_fp=$rubase（≥2，说明吃到了既存欠账）" \
  || bad "P1d base_fp 读数异常：'$rubase'"

# ---------- P5：默认重算 + 存件比对（不是「有存件就跳过」）+ 读数不变 ----------
# d52-fix1（DIR 154 §二）：存件自哈希通过也不能直接信任，必须重算基线并与存件逐条比对。
out2="$(GATE 2>&1)"; rc2=$?
{ [ "$rc2" = 0 ] \
  && printf '%s' "$out2" | grep -q 'source=stored+verified' \
  && printf '%s' "$out2" | grep -q '^### BASELINE_FP_VERIFY scope=ruff .*match=yes'; } \
  && ok "P5 第二次起仍重算基线并比对存件（source=stored+verified）、rc 仍 0" \
  || bad "P5 默认验证缺失 rc=$rc2"
{ [ "$(printf '%s' "$out" | grep '^### BASELINE_LINT' )" = "$(printf '%s' "$out2" | grep '^### BASELINE_LINT')" ]; } \
  && ok "P5b 重算+比对与首次生成的 BASELINE_LINT 读数逐字相同" || bad "P5b 复用/重算读数不一致"

# ---------- P2：新增一条违规 ⇒ new_fp≥1、点名、rc=1 ----------
printf '\n\ndef brand_new():\n    leftover = 3  # F841\n    return 0\n' >> "$R/app.py"
out="$(GATE 2>&1)"; rc=$?
{ [ "$rc" = 1 ] \
  && printf '%s' "$out" | grep -q '^### BASELINE_LINT scope=ruff .*new_fp=[1-9]' \
  && printf '%s' "$out" | grep -q '^### BASELINE_LINT_NEW scope=ruff fp=.*file=app.py'; } \
  && ok "P2 新增违规 ⇒ new_fp≥1 且逐条点名 file=app.py，rc=1" \
  || bad "P2 rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
git -C "$R" checkout -q -- app.py
out="$(GATE 2>&1)"; rc=$?
{ [ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'new_fp=0 .*ok=yes'; } \
  && ok "P2b 撤销后回到 rc=0" || bad "P2b 撤销后 rc=$rc"

# ---------- P7：新增一条与既存指纹逐字相同的违规 ⇒ 仍算新增（多重集，不是集合）----------
# 防回归：若有人把 `sort` 改成 `sort -u`，「同码同文件同消息」的新增会被抹平 ⇒ 假绿。
printf '\n\ndef dup_same():\n    y = 1  # F841：变量名与既存那条相同 ⇒ 指纹逐字相同\n    return 0\n' >> "$R/app.py"
out="$(GATE 2>&1)"; rc=$?
{ [ "$rc" = 1 ] && printf '%s' "$out" | grep -q '^### BASELINE_LINT scope=ruff .*new_fp=1 '; } \
  && ok "P7 与既存指纹逐字相同的新增仍计 new_fp=1 ⇒ rc=1（多重集）" \
  || bad "P7 rc=$rc $(printf '%s' "$out" | grep '^### BASELINE_LINT scope=ruff')"
git -C "$R" checkout -q -- app.py

# ---------- P3：修掉基线里的错 ⇒ removed_fp≥2、head<base、rc=0 ----------
python3 - "$R/app.py" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = s.replace("    y = 1          # F841\n", "").replace("    z = 2          # F841\n", "")
s = s.replace('return x + "s"  # mypy: Unsupported operand types', "return x + 1")
open(p, "w", encoding="utf-8").write(s)
PY
out="$(GATE 2>&1)"; rc=$?
{ [ "$rc" = 0 ] \
  && printf '%s' "$out" | grep -q '^### BASELINE_LINT scope=ruff .*removed_fp=[2-9].*ok=yes' \
  && printf '%s' "$out" | grep -q '^### BASELINE_LINT scope=mypy .*removed_fp=1.*ok=yes'; } \
  && ok "P3 修掉基线错 ⇒ removed_fp≥2、head_fp<base_fp、rc=0（不因值不同判红）" \
  || bad "P3 rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
git -C "$R" checkout -q -- app.py

# ---------- P4：新增两条同时修掉两条 ⇒ base==head 但 new_fp=2 ⇒ rc=1 ----------
python3 - "$R/app.py" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s = s.replace("    y = 1          # F841\n", "").replace("    z = 2          # F841\n", "")
s += "\n\ndef two_more():\n    a = 4  # F841\n    b = 5  # F841\n    return 0\n"
open(p, "w", encoding="utf-8").write(s)
PY
out="$(GATE 2>&1)"; rc=$?
{ [ "$rc" = 1 ] \
  && printf '%s' "$out" | grep -qE '^### BASELINE_LINT scope=ruff base_fp=([0-9]+) head_fp=\1 new_fp=2 removed_fp=2 ok=no'; } \
  && ok "P4 净额相等（base_fp==head_fp）但 new_fp=2 ⇒ rc=1" \
  || bad "P4 rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
git -C "$R" checkout -q -- app.py

# ---------- P6：不加 --baseline-diff 时四段门读数不变 ----------
out="$(bash "$G" --root "$R" --lang python --strict 2>&1)"; rc=$?
{ [ "$rc" = 1 ] \
  && printf '%s' "$out" | grep -q '^FAIL typecheck' \
  && printf '%s' "$out" | grep -q '^FAIL lint' \
  && printf '%s' "$out" | grep -q '^GATE FAIL'; } \
  && ok "P6 不带本模式时仍按四段门判（typecheck/lint FAIL ⇒ GATE FAIL rc=1）" \
  || bad "P6 rc=$rc $(printf '%s' "$out" | tail -3 | tr '\n' ' ')"
printf '%s' "$out" | grep -q '^### BASELINE' && bad "P6b 未开模式却输出了 ### BASELINE*" || ok "P6b 未开模式时无 ### BASELINE* 输出"

# ---------- N1/N2：手改 .fp ⇒ TAMPERED + rc=1（不静默重算） ----------
cp -a "$FP" "$SAVE/fp.orig"
python3 - "$FP" <<'PY'
import sys
p = sys.argv[1]
lines = open(p, encoding="utf-8").read().splitlines()
i = max(k for k, l in enumerate(lines) if not l.startswith("#"))
lines[i] = "F841:app.py:（手改掉这一条）"
open(p, "w", encoding="utf-8").write("\n".join(lines) + "\n")
PY
out="$(GATE 2>&1)"; rc=$?
{ [ "$rc" = 1 ] && printf '%s' "$out" | grep -q '^### BASELINE_FP_TAMPERED'; } \
  && ok "N1 手改一行指纹 ⇒ BASELINE_FP_TAMPERED + rc=1（不重算、不放过）" \
  || bad "N1 rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
cp -a "$SAVE/fp.orig" "$FP"

python3 - "$FP" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read().replace("# count: ", "# count: 9", 1)
open(p, "w", encoding="utf-8").write(s)
PY
out="$(GATE 2>&1)"; rc=$?
{ [ "$rc" = 1 ] && printf '%s' "$out" | grep -q '^### BASELINE_FP_TAMPERED'; } \
  && ok "N2 段内 count 与行数不符 ⇒ TAMPERED + rc=1" \
  || bad "N2 rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
cp -a "$SAVE/fp.orig" "$FP"
out="$(GATE 2>&1)"; rc=$?
{ [ "$rc" = 0 ]; } && ok "N2b 还原 .fp 后 rc=0（tamper 判定不误伤正常件）" || bad "N2b 还原后 rc=$rc"
rm -f "$SAVE/fp.orig"

# ---------- F1（判据 7 / 评审 P1 利用路径）：伪造一条 ruff 指纹进段 + count+1 + 重算 fpsha256 ----------
# 旧实现只校验「.fp 自洽」（头 sha/count/fpsha256）⇒ 伪造段自哈希一改就自洽（自证），于是
# 伪造的基线把本树的新增违规洗成「既存欠账」：new_fp=0 ok=yes rc=0。
# 新口径（DIR 154 §二）：默认必须重算基线并与入库 .fp 逐条比对，重算≠存件 ⇒ 判红。
cp -a "$FP" "$SAVE/fp.orig"
python3 - "$FP" <<'PY'
import hashlib, sys
p = sys.argv[1]
lines = open(p, encoding="utf-8").read().splitlines()
i = lines.index("# @scope ruff")
j = i + 1
meta = {}
while lines[j].startswith("#"):
    k, _, v = lines[j].lstrip("#").strip().partition(":")
    meta[k.strip()] = v.strip()
    j += 1
n = int(meta["count"])
body = sorted(lines[j:j + n] + ["F841:app.py:forged baseline entry"])
sha = hashlib.sha256("".join(x + "\n" for x in body).encode()).hexdigest()
head = []
for ln in lines[i + 1:j]:
    if ln.startswith("# count: "):
        ln = "# count: %d" % len(body)
    elif ln.startswith("# fpsha256: "):
        ln = "# fpsha256: %s" % sha
    head.append(ln)
open(p, "w", encoding="utf-8").write(
    "\n".join(lines[:i + 1] + head + body + lines[j + n:]) + "\n")
PY
out="$(GATE 2>&1)"; rc=$?
if [ "$rc" != 0 ] && printf '%s' "$out" | grep -qE '^### BASELINE_FP_(TAMPERED|MISMATCH)'; then
  ok "F1 伪造指纹（count+1、fpsha256 重算）⇒ BASELINE_FP_MISMATCH/TAMPERED + rc=$rc≠0"
else
  bad "F1 rc=$rc（伪造 .fp 被当成可信基线 ⇒ 判据 7 红）$(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
fi
if [ "$rc" = 0 ] && printf '%s' "$out" | grep -qE 'new_fp=0 .*ok=yes'; then
  bad "F1b 出现 new_fp=0 ok=yes rc=0（P1 绕过未堵）"
else
  ok "F1b 未出现 new_fp=0 ok=yes rc=0"
fi
cp -a "$SAVE/fp.orig" "$FP"; rm -f "$SAVE/fp.orig"

# ---------- D1（判据 8 / P2-2）：.fp 头工具版本与当前 ruff 不一致 ⇒ TOOL_DRIFT + rc≠0 ----------
cp -a "$FP" "$SAVE/fp.orig"
python3 - "$FP" <<'PY'
import sys
p = sys.argv[1]
out, done = [], False
for ln in open(p, encoding="utf-8").read().splitlines():
    if not done and ln.startswith("# tool: ruff "):
        ln, done = "# tool: ruff 0.0.1-nonexistent", True
    out.append(ln)
open(p, "w", encoding="utf-8").write("\n".join(out) + "\n")
PY
out="$(GATE 2>&1)"; rc=$?
{ [ "$rc" != 0 ] && printf '%s' "$out" | grep -q '^### BASELINE_TOOL_DRIFT'; } \
  && ok "D1 .fp 头 ruff 版本漂移 ⇒ BASELINE_TOOL_DRIFT + rc=$rc≠0" \
  || bad "D1 rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
cp -a "$SAVE/fp.orig" "$FP"; rm -f "$SAVE/fp.orig"
out="$(GATE 2>&1)"; rc=$?
{ [ "$rc" = 0 ]; } && ok "D1b 还原 .fp 头版本后 rc=0（漂移判定不误伤正常件）" || bad "D1b 还原后 rc=$rc"

# ---------- N3：--baseline-ref 不存在 ⇒ rc=2 ----------
out="$(bash "$G" --root "$R" --lang python --baseline-diff --baseline-ref=nosuchref 2>&1)"; rc=$?
{ [ "$rc" = 2 ]; } && ok "N3 基线 ref 不存在 ⇒ rc=2" || bad "N3 rc=$rc"

# ---------- N4：非 python 语言 ⇒ UNSUPPORTED + rc=4 ----------
J="$(mktemp -d)"; echo '{"name":"x"}' > "$J/package.json"
out="$(bash "$G" --root "$J" --lang javascript --baseline-diff 2>&1)"; rc=$?
{ [ "$rc" = 4 ] && printf '%s' "$out" | grep -q '^### BASELINE_DIFF_UNSUPPORTED'; } \
  && ok "N4 非 python ⇒ BASELINE_DIFF_UNSUPPORTED + rc=4（空门不得给绿）" || bad "N4 rc=$rc"
rm -rf "$J"

# ---------- N5：某个 scope 判不了（mypy 换成跑不起来的桩）⇒ rc=4，另一个 scope 干净也不给绿 ----------
# 否则「摘掉 mypy」就等于拿到该 scope 的全部新增豁免。
S="$(mktemp -d)"
printf '#!/bin/sh\nexit 3\n' > "$S/mypy"; chmod +x "$S/mypy"
out="$(PATH="$S:$PATH" bash "$G" --root "$R" --lang python --baseline-diff --baseline-ref=master 2>&1)"; rc=$?
{ [ "$rc" = 4 ] && printf '%s' "$out" | grep -q '^### BASELINE_DIFF_UNSUPPORTED scope=mypy'; } \
  && ok "N5 单 scope 判不了 ⇒ UNSUPPORTED + rc=4（不给部分绿）" \
  || bad "N5 rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
rm -rf "$S"

# ---------- P8：无行号的 mypy 阻断错误（Duplicate module）也能进指纹 ----------
# bcr-nh 的现状就是这个形态：只看 `file:line: error:` 的解析器会把 abort 当「无发现」⇒ 假绿。
D="$(mktemp -d)"
( cd "$D" && git init -q -b master . && git config user.email t@t && git config user.name t \
  && mkdir -p a b && echo 'x = 1' > a/dup.py && echo 'y = 2' > b/dup.py \
  && git add -A && git commit -qm base \
  && git checkout -q -b feat && echo '# f' > README.md && git add -A && git commit -qm feat )
out="$(bash "$G" --root "$D" --lang python --baseline-diff --baseline-ref=master 2>&1)"; rc=$?
{ [ "$rc" = 0 ] \
  && printf '%s' "$out" | grep -q '^### BASELINE_LINT scope=mypy base_fp=1 head_fp=1 new_fp=0 removed_fp=0 ok=yes'; } \
  && ok "P8 无行号的 mypy 阻断错误进指纹（base_fp=1，不当作无发现）" \
  || bad "P8 rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
rm -rf "$D"

# ---------- P9（判据 9 / DIR 154 §三-1 收窄）：STALE 只许动本 lang、本 sha 的件 ----------
# 旧口径（已作废，DIR 154 §三-2）：基线 sha 一变就把同 lang 的其它 .fp 全 rm ——
# 并行 MR 已入库的基线件会被静默删掉，且「不得删他 sha 文件」是新判据的明文禁止项。
# 新口径：只清本 lang、本 sha 的遗留件（如写到一半的 .fp.tmp）；其它 sha 的件保留并如实报 KEPT。
E="$(mktemp -d)"
( cd "$E" && git init -q -b master . && git config user.email t@t && git config user.name t \
  && printf 'def a():\n    u = 1\n    return 0\n' > app.py && git add -A && git commit -qm base1 \
  && git checkout -q -b feat && git commit -q --allow-empty -m f1 )
out="$(bash "$G" --root "$E" --lang python --baseline-diff --baseline-ref=master 2>&1)"
f1="$(printf '%s' "$out" | sed -n 's/^### BASELINE_FP_FILE path=\(.*\) sha256=.*/\1/p')"
sha1="$(basename "$f1" .fp | sed 's/^python-//')"
# 让 merge-base 前进：master 上再提交一笔，然后把它合进本分支
( cd "$E" && git checkout -q master && echo '# touch' >> app.py && git commit -q -am base2 \
  && git checkout -q feat && git merge -q --no-edit master )
sha2="$(cd "$E" && git rev-parse --short=12 master)"
cp -a "$E/$f1" "$E/f1.before"
# 本 sha 的遗留件（模拟上次写到一半崩掉的临时件）：只许清这个
: > "$E/docs/test/baselines/python-$sha2.fp.tmp"
out="$(bash "$G" --root "$E" --lang python --baseline-diff --baseline-ref=master 2>&1)"; rc=$?
{ [ "$rc" = 0 ] \
  && printf '%s' "$out" | grep -q "^### BASELINE_FP_STALE path=docs/test/baselines/python-$sha2.fp.tmp action=removed" \
  && [ ! -e "$E/docs/test/baselines/python-$sha2.fp.tmp" ]; } \
  && ok "P9 本 sha（$sha2）的遗留件被清并报 BASELINE_FP_STALE" \
  || bad "P9 rc=$rc $(printf '%s' "$out" | grep '^### BASELINE_FP' | tr '\n' ' ')"
# 他 sha 件必须还在、逐字节未动，并如实报 KEPT（不再无声删除）
{ [ -f "$E/$f1" ] && cmp -s "$E/$f1" "$E/f1.before" \
  && printf '%s' "$out" | grep -q "^### BASELINE_FP_KEPT path=docs/test/baselines/python-$sha1.fp action=retained"; } \
  && ok "P9b 他 sha（$sha1）的 .fp 保留：仍在、逐字节未动、如实报 BASELINE_FP_KEPT" \
  || bad "P9b 他 sha 件被动过或未报告 $(printf '%s' "$out" | grep '^### BASELINE_FP' | tr '\n' ' ')"
n="$(ls "$E/docs/test/baselines" | wc -l)"
{ [ "$n" = 2 ]; } && ok "P9c 目录恰好剩 2 个件（本 sha + 他 sha），无未引用件" \
  || bad "P9c 剩 $n 件：$(ls "$E/docs/test/baselines" | tr '\n' ' ')"
# 再跑一次：他 sha 件不得被“顺手清”掉（写新件时不重复清）
bash "$G" --root "$E" --lang python --baseline-diff --baseline-ref=master >/dev/null 2>&1
{ [ -f "$E/$f1" ] && cmp -s "$E/$f1" "$E/f1.before"; } \
  && ok "P9d 重复运行后他 sha 件仍在且未变（STALE 清理不累积成“删光其它件”）" \
  || bad "P9d 重复运行把他 sha 件清掉了"
rm -f "$E/f1.before"; rm -rf "$E"

# =====================================================================
# 票 d59（DIR 156 §二）：--baseline-diff 的 5 条 P2 收口，每件一正一负。
#   T1 自证绿（base==HEAD ⇒ rc=2、不写 .fp；成功路径也打 BASELINE_BASE）
#   T2 KEPT 件结构校验（伪造件 FOREIGN_INVALID + rc≠0；合法他 sha 件逐字节不变）
#   T3 STALE 在验证路径也跑（本 sha 的 .fp.tmp/.orig/.bak 清；他 sha 不删）
#   T4 配置漂移（ruff.toml 不同 ⇒ DRIFT + 判红；三份都不存在 ⇒ rc=0 无 DRIFT）
#   T5 结果行（成功/失败/不可判路径末尾恰 1 行 BASELINE_DIFF_RESULT）
# =====================================================================
K="$(mktemp -d)"
( cd "$K" && git init -q -b master . && git config user.email t@t && git config user.name t )
cat > "$K/app.py" <<'EOF'
import os


def unused_one():
    y = 1          # F841
    return 0


def typed(x: int) -> int:
    return x + "s"  # mypy: Unsupported operand types
EOF
# ruff/mypy 配置：只放一行注释（不改任何规则行为）—— 只给 T4 提供“被改一行”的对象。
printf '# 基线配置（d59 配置漂移用；不改 ruff 默认行为）\n' > "$K/ruff.toml"
( cd "$K" && git add -A && git commit -qm base )
C1="$(git -C "$K" rev-parse --short=12 master)"
( cd "$K" && git checkout -q -b feat && echo '# feat' > README.md && git add -A && git commit -qm feat )
HEADFULL="$(git -C "$K" rev-parse HEAD)"
KGATE() { bash "$G" --root "$K" --lang python --baseline-diff "$@"; }
BL="$K/docs/test/baselines"
sums() { ( cd "$BL" 2>/dev/null && sha256sum * 2>/dev/null | sort | tr '\n' ' ' ); }
lsd()  { ls "$BL" 2>/dev/null | sort | tr '\n' ' '; }

# ---- T1d：成功路径也打 ### BASELINE_BASE（ref/commit 可机读，不再靠 .fp 文件名反推）----
out="$(KGATE --baseline-ref="$C1" 2>&1)"; rc=$?
C1FULL="$(git -C "$K" rev-parse master)"
{ [ "$rc" = 0 ] \
  && printf '%s' "$out" | grep -qx "### BASELINE_BASE ref=$C1 commit=$C1FULL" \
  && printf '%s' "$out" | grep -q '^### BASELINE_LINT scope=ruff .*new_fp=0 .*ok=yes' \
  && printf '%s' "$out" | grep -qx '### BASELINE_DIFF_RESULT rc=0'; } \
  && ok "T1d 正常祖先（--baseline-ref=$C1）⇒ rc=0 且成功路径也打 ### BASELINE_BASE ref=… commit=…" \
  || bad "T1d rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"

# 让 base 前进一格（master 上空提交 ⇒ 树不变、sha 变）⇒ 旧 .fp 成为“合法他 sha 件”
( cd "$K" && git checkout -q master && git commit -q --allow-empty -m base2 && git checkout -q feat )
C2="$(git -C "$K" rev-parse --short=12 master)"
FOREIGN="$BL/python-$C1.fp"
[ -f "$FOREIGN" ] || bad "T2 前置：他 sha 件未生成（$FOREIGN）"
FSHA0="$(sha256sum "$FOREIGN" 2>/dev/null | awk '{print $1}')"

# ---- T2b：合法他 sha 件仍 KEPT 且逐字节不变（只读校验，不重写别人的件）----
out="$(KGATE --baseline-ref=master 2>&1)"; rc=$?
{ [ "$rc" = 0 ] \
  && printf '%s' "$out" | grep -qx "### BASELINE_FP_KEPT path=docs/test/baselines/python-$C1.fp action=retained" \
  && [ -n "$FSHA0" ] && [ "$(sha256sum "$FOREIGN" | awk '{print $1}')" = "$FSHA0" ]; } \
  && ok "T2b 合法他 sha 件（python-$C1.fp）KEPT 且 sha256 前后同值 $FSHA0" \
  || bad "T2b rc=$rc $(printf '%s' "$out" | grep '^### BASELINE_FP' | tr '\n' ' ')"

# ---- T2a：手写伪造件（count 与段内行数不符）⇒ FOREIGN_INVALID + rc≠0 ----
cat > "$BL/python-badc0ffee001.fp" <<'EOF'
# sha: badc0ffee001
# @scope ruff
# tool: ruff 0.0.1-forged
# command: ruff check .
# count: 3
# fpsha256: deadbeef
F841:x.py:forged baseline entry
EOF
out="$(KGATE --baseline-ref=master 2>&1)"; rc=$?
{ [ "$rc" != 0 ] \
  && printf '%s' "$out" | grep -q '^### BASELINE_FP_FOREIGN_INVALID path=docs/test/baselines/python-badc0ffee001.fp reason=.*count' \
  && ! printf '%s' "$out" | grep -q '^### BASELINE_FP_KEPT path=docs/test/baselines/python-badc0ffee001.fp'; } \
  && ok "T2a 伪造他 sha 件 ⇒ BASELINE_FP_FOREIGN_INVALID（reason 点名 count）+ rc=$rc≠0" \
  || bad "T2a rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
rm -f "$BL/python-badc0ffee001.fp"
out="$(KGATE --baseline-ref=master 2>&1)"; rc=$?
{ [ "$rc" = 0 ] && ! printf '%s' "$out" | grep -q '^### BASELINE_FP_FOREIGN_INVALID'; } \
  && ok "T2c 删掉伪造件 ⇒ 回到 rc=0 且无 FOREIGN_INVALID（不误伤合法件）" || bad "T2c rc=$rc"

# ---- T1a/T1b：--baseline-ref 解析到 HEAD 自身 ⇒ rc=2、不写 .fp ----
lsd0="$(lsd)"; sums0="$(sums)"
out="$(KGATE --baseline-ref=HEAD 2>&1)"; rc=$?
{ [ "$rc" = 2 ] && printf '%s' "$out" | grep -qx "### BASELINE_BASE ref=HEAD commit=$HEADFULL" \
  && printf '%s' "$out" | grep -qx '### BASELINE_DIFF_RESULT rc=2' \
  && ! printf '%s' "$out" | grep -q 'written=1' \
  && ! printf '%s' "$out" | grep -q '^### BASELINE_LINT '; } \
  && ok "T1a --baseline-ref=HEAD ⇒ ### BASELINE_BASE ref=HEAD commit=$HEADFULL + rc=2，无 LINT 行" \
  || bad "T1a rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
{ [ "$(lsd)" = "$lsd0" ] && [ "$(sums)" = "$sums0" ]; } \
  && ok "T1b 自证绿路径不写 .fp：目录与各件 sha256 前后同值（written=0）" \
  || bad "T1b .fp 目录被改：before='$lsd0' after='$(lsd)'"
out="$(KGATE --baseline-ref="$HEADFULL" 2>&1)"; rc=$?
{ [ "$rc" = 2 ] && printf '%s' "$out" | grep -qx "### BASELINE_BASE ref=$HEADFULL commit=$HEADFULL"; } \
  && ok "T1c --baseline-ref=<显式 HEAD sha> 同判：rc=2、commit=$HEADFULL（判据键是 commit 不是 ref 文本）" \
  || bad "T1c rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
{ [ "$(lsd)" = "$lsd0" ] && [ "$(sums)" = "$sums0" ]; } \
  && ok "T1e 显式 HEAD sha 路径同样不落 .fp（目录未增件、未改件）" \
  || bad "T1e .fp 目录被改：before='$lsd0' after='$(lsd)'"

# ---- T3a/T3b：canonical .fp 在场（need_write=0）时也清本 sha 遗留件；他 sha 件不删 ----
C2FP="$BL/python-$C2.fp"
[ -f "$C2FP" ] || bad "T3 前置：本 sha 的 canonical .fp 未落盘（$C2FP）"
: > "$C2FP.tmp"; : > "$C2FP.orig"; : > "$C2FP.bak"
: > "$BL/python-$C1.fp.tmp"   # 他 sha 的遗留件：不得被清（別人的证据）
out="$(KGATE --baseline-ref=master 2>&1)"; rc=$?
{ [ "$rc" = 0 ] && [ ! -e "$C2FP.tmp" ] && [ ! -e "$C2FP.orig" ] && [ ! -e "$C2FP.bak" ] \
  && printf '%s' "$out" | grep -qx "### BASELINE_FP_STALE path=docs/test/baselines/python-$C2.fp.tmp action=removed" \
  && printf '%s' "$out" | grep -qx "### BASELINE_FP_STALE path=docs/test/baselines/python-$C2.fp.orig action=removed" \
  && printf '%s' "$out" | grep -qx "### BASELINE_FP_STALE path=docs/test/baselines/python-$C2.fp.bak action=removed" \
  && printf '%s' "$out" | grep -q 'source=stored+verified' \
  && printf '%s' "$out" | grep -q 'written=0'; } \
  && ok "T3a 验证路径（written=0）仍清本 sha 的 .fp.tmp/.orig/.bak 并逐条报 STALE" \
  || bad "T3a rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
{ [ -e "$BL/python-$C1.fp.tmp" ] && [ -f "$FOREIGN" ] \
  && [ "$(sha256sum "$FOREIGN" | awk '{print $1}')" = "$FSHA0" ] \
  && printf '%s' "$out" | grep -qx "### BASELINE_FP_KEPT path=docs/test/baselines/python-$C1.fp action=retained"; } \
  && ok "T3b 他 sha 件（.fp 与 .fp.tmp）都不删，.fp 逐字节不变且报 KEPT" \
  || bad "T3b 他 sha 件被动过 $(printf '%s' "$out" | grep '^### BASELINE_FP' | tr '\n' ' ')"
rm -f "$BL/python-$C1.fp.tmp"

# ---- T4a/T4b：配置漂移判红；还原后回绿 ----
printf '\n# drift: 分支里改一行配置（§4 明文禁止，但得有机检）\n' >> "$K/ruff.toml"
out="$(KGATE --baseline-ref=master 2>&1)"; rc=$?
b_cfg="$(printf '%s' "$out" | sed -n 's/^### BASELINE_CONFIG_DRIFT path=ruff.toml base_sha256=\([0-9a-f]*\) head_sha256=.*/\1/p')"
h_cfg="$(printf '%s' "$out" | sed -n 's/^### BASELINE_CONFIG_DRIFT path=ruff.toml base_sha256=[0-9a-f]* head_sha256=\([0-9a-f]*\).*/\1/p')"
{ [ "$rc" != 0 ] && [ -n "$b_cfg" ] && [ -n "$h_cfg" ] && [ "$b_cfg" != "$h_cfg" ] \
  && printf '%s' "$out" | grep -qx '### BASELINE_DIFF_RESULT rc=1'; } \
  && ok "T4a head 树改 ruff.toml 一行 ⇒ BASELINE_CONFIG_DRIFT（base=${b_cfg:0:12}… head=${h_cfg:0:12}…）+ rc=$rc≠0" \
  || bad "T4a rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
git -C "$K" checkout -q -- ruff.toml
out="$(KGATE --baseline-ref=master 2>&1)"; rc=$?
{ [ "$rc" = 0 ] && ! printf '%s' "$out" | grep -q '^### BASELINE_CONFIG_DRIFT'; } \
  && ok "T4b 还原配置 ⇒ rc=0 且无 CONFIG_DRIFT 行" || bad "T4b rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"

# ---- T4d：配置在分支里“新增”（base 侧不存在）也算漂移，base 侧记 `-` ----
printf '[tool.ruff]\n# 分支里新增的配置（base 侧没有这个文件）\n' > "$K/pyproject.toml"
out="$(KGATE --baseline-ref=master 2>&1)"; rc=$?
{ [ "$rc" != 0 ] && printf '%s' "$out" | grep -qE '^### BASELINE_CONFIG_DRIFT path=pyproject\.toml base_sha256=- head_sha256=[0-9a-f]{64}$'; } \
  && ok "T4d 配置在分支里被新增（base 侧缺失 ⇒ base_sha256=-）同样判漂移 + rc=$rc≠0" \
  || bad "T4d rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
rm -f "$K/pyproject.toml"

# ---- T4c：三份配置都不存在的纯脚本形态 ⇒ 正常 rc=0、无 DRIFT 行 ----
N="$(mktemp -d)"
( cd "$N" && git init -q -b master . && git config user.email t@t && git config user.name t \
  && printf 'def a():\n    return 0\n' > a.py && git add -A && git commit -qm base \
  && git checkout -q -b feat && echo '# f' > README.md && git add -A && git commit -qm feat )
out="$(bash "$G" --root "$N" --lang python --baseline-diff --baseline-ref=master 2>&1)"; rc=$?
{ [ "$rc" = 0 ] && [ "$(printf '%s' "$out" | grep -c '^### BASELINE_CONFIG_DRIFT')" = 0 ] \
  && [ ! -e "$N/pyproject.toml" ] && [ ! -e "$N/ruff.toml" ] && [ ! -e "$N/.ruff.toml" ] \
  && printf '%s' "$out" | grep -qx '### BASELINE_DIFF_RESULT rc=0'; } \
  && ok "T4c 三份配置全无（纯脚本仓）⇒ rc=0 且无 DRIFT 行（不误判）" \
  || bad "T4c rc=$rc $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"
rm -rf "$N"

# ---- T5a：成功路径末尾恰一行结果行 ----
out="$(KGATE --baseline-ref=master 2>&1)"; rc=$?
n_res="$(printf '%s\n' "$out" | grep -c '^### BASELINE_DIFF_RESULT')"
last="$(printf '%s\n' "$out" | tail -n 1)"
{ [ "$rc" = 0 ] && [ "$n_res" = 1 ] && [ "$last" = '### BASELINE_DIFF_RESULT rc=0' ]; } \
  && ok "T5a 成功路径末行恰 1 行 ### BASELINE_DIFF_RESULT rc=0（grep -c=$n_res）" \
  || bad "T5a rc=$rc n_res=$n_res last='$last'"

# ---- T5b：多 scope 同时判红（ruff+mypy 都有新增）仍只 1 行结果行，且是实际码 ----
cat >> "$K/app.py" <<'EOF'


def two_bad() -> int:
    q = 1          # F841：新增 ruff
    return "s"     # mypy：Incompatible return value type
EOF
out="$(KGATE --baseline-ref=master 2>&1)"; rc=$?
n_res="$(printf '%s\n' "$out" | grep -c '^### BASELINE_DIFF_RESULT')"
last="$(printf '%s\n' "$out" | tail -n 1)"
n_red="$(printf '%s\n' "$out" | grep -c '^### BASELINE_LINT .*new_fp=[1-9]')"
{ [ "$rc" = 1 ] && [ "$n_res" = 1 ] && [ "$last" = '### BASELINE_DIFF_RESULT rc=1' ] && [ "$n_red" -ge 2 ]; } \
  && ok "T5b 两 scope 同时判红（new_fp>0 行=$n_red）仍恰 1 行结果行，末行 rc=1（下游不会被半绿误读）" \
  || bad "T5b rc=$rc n_res=$n_res n_red=$n_red last='$last'"
git -C "$K" checkout -q -- app.py

# ---- T5c：判不了（rc=4）时也有且仅有 1 行结果行，且末行就是它 ----
S2="$(mktemp -d)"; printf '#!/bin/sh\nexit 3\n' > "$S2/mypy"; chmod +x "$S2/mypy"
out="$(PATH="$S2:$PATH" KGATE --baseline-ref=master 2>&1)"; rc=$?
n_res="$(printf '%s\n' "$out" | grep -c '^### BASELINE_DIFF_RESULT')"
{ [ "$rc" = 4 ] && [ "$n_res" = 1 ] && [ "$(printf '%s\n' "$out" | tail -n 1)" = '### BASELINE_DIFF_RESULT rc=4' ]; } \
  && ok "T5c rc=4（scope 判不了）路径同样恰 1 行 ### BASELINE_DIFF_RESULT rc=4" \
  || bad "T5c rc=$rc n_res=$n_res last='$(printf '%s\n' "$out" | tail -n 1)'"
rm -rf "$S2"

# ---- T5d：原有 ### BASELINE_LINT / ### BASELINE_FP* 行格式未被改动 ----
out="$(KGATE --baseline-ref=master 2>&1)"
{ printf '%s' "$out" | grep -qE '^### BASELINE_LINT scope=(ruff|mypy) base_fp=[0-9]+ head_fp=[0-9]+ new_fp=[0-9]+ removed_fp=[0-9]+ ok=(yes|no)$' \
  && printf '%s' "$out" | grep -qE '^### BASELINE_FP scope=(ruff|mypy) path=docs/test/baselines/python-[0-9a-f]+\.fp fp_lines=[0-9]+ source=(recomputed|stored\+verified)$' \
  && printf '%s' "$out" | grep -qE '^### BASELINE_FP_FILE path=docs/test/baselines/python-[0-9a-f]+\.fp sha256=[0-9a-f]{64} written=[01]$'; } \
  && ok "T5d ### BASELINE_LINT / BASELINE_FP / BASELINE_FP_FILE 行格式逐字保留" \
  || bad "T5d 行格式被改 $(printf '%s' "$out" | grep '^###' | tr '\n' ' ')"

# ---- C1（2026-12-03）：基线树缓存按 base_commit 命中，且判定一致 ----
# 缓存只省「导出文件树」；指纹重算/存件校验仍每次做（P5 已验证），所以两次判定必须逐字相同。
out1="$(KGATE --baseline-ref=master 2>&1)"; rc1=$?
out2="$(KGATE --baseline-ref=master 2>&1)"; rc2=$?
h1="$(printf '%s\n' "$out1" | sed -n 's/^### BASELINE_CACHE .* hit=\([01]\)$/\1/p' | tail -n1)"
h2="$(printf '%s\n' "$out2" | sed -n 's/^### BASELINE_CACHE .* hit=\([01]\)$/\1/p' | tail -n1)"
grep -v '^### BASELINE_CACHE ' <<<"$out1" > "$SAVE/o1"
grep -v '^### BASELINE_CACHE ' <<<"$out2" > "$SAVE/o2"
{ [ "$rc1" = "$rc2" ] && [ "$h1" = 1 ] && [ "$h2" = 1 ] && cmp -s "$SAVE/o1" "$SAVE/o2"; } \
  && ok "C1 同 base_commit 连跑两次 hit=1/1 且除缓存行外判定逐字一致" \
  || bad "C1 rc=$rc1/$rc2 hit=$h1/$h2 diff=$(diff -u "$SAVE/o1" "$SAVE/o2" | head -5)"

# ---- C2：APT_BASELINE_CACHE=0 强制重导，判定仍与缓存命中时一致 ----
out3="$(APT_BASELINE_CACHE=0 KGATE --baseline-ref=master 2>&1)"; rc3=$?
h3="$(printf '%s\n' "$out3" | sed -n 's/^### BASELINE_CACHE .* hit=\([01]\)$/\1/p' | tail -n1)"
grep -v '^### BASELINE_CACHE ' <<<"$out3" > "$SAVE/o3"
{ [ "$rc3" = "$rc2" ] && [ "$h3" = 0 ] && cmp -s "$SAVE/o2" "$SAVE/o3"; } \
  && ok "C2 APT_BASELINE_CACHE=0 hit=0 且判定与缓存命中时一致" \
  || bad "C2 rc=$rc3 hit=$h3 diff=$(diff -u "$SAVE/o2" "$SAVE/o3" | head -5)"
rm -rf "$K"

rm -rf "$R" "$SAVE"

echo "----"
if [ "$fail" = 0 ]; then echo "PASS=$pass FAIL=0"; exit 0; fi
echo "PASS=$pass FAIL=$fail"; exit 1
