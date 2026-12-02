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
  ( cd "$r" && git add -A && git commit -qm base )
  printf '%s' "$r"
}

R="$(mkrepo)"
GATE() { bash "$G" --root "$R" --lang python --baseline-diff --baseline-ref=master "$@"; }

# ---------- P1：基线树上 new_fp=0 / rc=0 / .fp 落盘 ----------
out="$(GATE 2>&1)"; rc=$?
FP="$(printf '%s' "$out" | sed -n 's/^### BASELINE_FP scope=[^ ]* path=\([^ ]*\).*/\1/p' | head -n 1)"
[ -n "$FP" ] && FP="$R/$FP"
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
cp -a "$FP" "$FP.orig"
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
cp -a "$FP.orig" "$FP"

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
cp -a "$FP.orig" "$FP"
out="$(GATE 2>&1)"; rc=$?
{ [ "$rc" = 0 ]; } && ok "N2b 还原 .fp 后 rc=0（tamper 判定不误伤正常件）" || bad "N2b 还原后 rc=$rc"
rm -f "$FP.orig"

# ---------- F1（判据 7 / 评审 P1 利用路径）：伪造一条 ruff 指纹进段 + count+1 + 重算 fpsha256 ----------
# 旧实现只校验「.fp 自洽」（头 sha/count/fpsha256）⇒ 伪造段自哈希一改就自洽（自证），于是
# 伪造的基线把本树的新增违规洗成「既存欠账」：new_fp=0 ok=yes rc=0。
# 新口径（DIR 154 §二）：默认必须重算基线并与入库 .fp 逐条比对，重算≠存件 ⇒ 判红。
cp -a "$FP" "$FP.orig"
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
cp -a "$FP.orig" "$FP"; rm -f "$FP.orig"

# ---------- D1（判据 8 / P2-2）：.fp 头工具版本与当前 ruff 不一致 ⇒ TOOL_DRIFT + rc≠0 ----------
cp -a "$FP" "$FP.orig"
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
cp -a "$FP.orig" "$FP"; rm -f "$FP.orig"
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
  && git add -A && git commit -qm base )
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
rm -rf "$R"

echo "----"
if [ "$fail" = 0 ]; then echo "PASS=$pass FAIL=0"; exit 0; fi
echo "PASS=$pass FAIL=$fail"; exit 1
