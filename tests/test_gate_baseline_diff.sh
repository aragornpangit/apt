#!/usr/bin/env bash
# test_gate_baseline_diff.sh —— review-gate.sh `--baseline-diff` 模式的自证（票 d52 / DIR 137）。
#
# 判据（对应票 d52 §3 六条）：
#   P1 基线树 ⇒ 两个 scope 都 new_fp=0 ok=yes、rc=0、.fp 落盘且文件头 sha 与文件名一致
#   P2 本树新增一条违规 ⇒ new_fp≥1、逐条点名 `### BASELINE_LINT_NEW`、rc=1；撤销后回到 rc=0
#   P3 修掉基线里的错 ⇒ removed_fp≥1、head_fp<base_fp、rc=0（不许因为「值不同」判红）
#   P4 同时新增两条、修掉两条 ⇒ base_fp==head_fp 但 new_fp=2 ⇒ rc=1
#   P5 复用：第二次起不重算基线（`### BASELINE_FP … source=stored`），读数不变
#   P6 不加 --baseline-diff 时四段门读数不变（回归）
#   N1 手改 .fp 里一行指纹（不动文件名 sha）⇒ `### BASELINE_FP_TAMPERED` + rc=1（且不静默重算）
#   N2 .fp 段内 count 与行数不符 ⇒ TAMPERED + rc=1
#   N3 --baseline-ref 不存在 ⇒ rc=2（不静默判绿）
#   N4 非 python 语言 ⇒ UNSUPPORTED + rc=4（空门不得给绿）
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

# ---------- P5：复用（不重算基线）+ 读数不变 ----------
out2="$(GATE 2>&1)"; rc2=$?
{ [ "$rc2" = 0 ] && printf '%s' "$out2" | grep -q 'source=stored'; } \
  && ok "P5 第二次起复用 .fp（source=stored）、rc 仍 0" || bad "P5 复用失败 rc=$rc2"
{ [ "$(printf '%s' "$out" | grep '^### BASELINE_LINT' )" = "$(printf '%s' "$out2" | grep '^### BASELINE_LINT')" ]; } \
  && ok "P5b 复用与重算的 BASELINE_LINT 读数逐字相同" || bad "P5b 复用/重算读数不一致"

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

# ---------- P9：基线 sha 变了（origin/master 前进）⇒ 旧 .fp 被清掉并报 STALE ----------
# 否则 <lang>-<旧 sha>.fp 会变成没任何运行引用的残留件（判据 6 的破口）。
E="$(mktemp -d)"
( cd "$E" && git init -q -b master . && git config user.email t@t && git config user.name t \
  && printf 'def a():\n    u = 1\n    return 0\n' > app.py && git add -A && git commit -qm base1 \
  && git checkout -q -b feat && git commit -q --allow-empty -m f1 )
out="$(bash "$G" --root "$E" --lang python --baseline-diff --baseline-ref=master 2>&1)"
f1="$(printf '%s' "$out" | sed -n 's/^### BASELINE_FP_FILE path=\(.*\) sha256=.*/\1/p')"
# 让 merge-base 前进：master 上再提交一笔，然后把它合进本分支
( cd "$E" && git checkout -q master && echo '# touch' >> app.py && git commit -q -am base2 \
  && git checkout -q feat && git merge -q --no-edit master )
out="$(bash "$G" --root "$E" --lang python --baseline-diff --baseline-ref=master 2>&1)"; rc=$?
n="$(ls "$E/docs/test/baselines" | wc -l)"
{ [ "$rc" = 0 ] && [ "$n" = 1 ] && printf '%s' "$out" | grep -q "^### BASELINE_FP_STALE path=$f1 action=removed"; } \
  && ok "P9 基线 sha 变 ⇒ 旧 .fp 清掉并报 BASELINE_FP_STALE（只剩 1 个件）" \
  || bad "P9 rc=$rc 剩>$n 件 $(printf '%s' "$out" | grep '^### BASELINE_FP' | tr '\n' ' ')"
rm -rf "$E"
rm -rf "$R"

echo "----"
if [ "$fail" = 0 ]; then echo "PASS=$pass FAIL=0"; exit 0; fi
echo "PASS=$pass FAIL=$fail"; exit 1
