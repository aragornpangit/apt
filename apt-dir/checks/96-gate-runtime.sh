#!/usr/bin/env bash
# gate-runtime 模块：REG / A9 / A10 / A17 / A18 五项运行时门物理合并（W3）。
# 每段包函数、段内判据一律用 return；_lib.sh 只在模块头 source 一次。
source "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"
echo

reg_check() {
# REG 门目录完整性（原 21-registry.sh）
echo "== REG) 门目录 registry 与文件一一对应 =="
# 解析失败必须当场变红：脚本自己崩掉不能算通过。
if ! python3 -c 'import yaml,sys; yaml.safe_load(open(sys.argv[1],encoding="utf-8"))' "$REPO/apt-dir/checks/registry.yaml" >/dev/null 2>&1; then
  bad "registry.yaml 无法解析"; return "$fail"
fi
REG_OUT="$(python3 - "$REPO/apt-dir/checks" <<'PYREG'
import os, sys, yaml
d = sys.argv[1]
reg_path = os.path.join(d, 'registry.yaml')
try:
    reg = yaml.safe_load(open(reg_path, encoding='utf-8')) or {}
except FileNotFoundError:
    print('FAIL\tregistry.yaml 不存在'); raise SystemExit
entries = reg.get('checks') or []
files = sorted(f for f in os.listdir(d) if f[0].isdigit() and f.endswith('.sh'))
declared = [str(e.get('file', '')) for e in entries]
for f in files:
    if f not in declared:
        print(f'FAIL\t检查文件未登记：{f}')
for e in entries:
    f = str(e.get('file', ''))
    if f not in files:
        print(f'FAIL\tregistry 指向不存在的文件：{f}')
        continue
    for key in ('ids', 'level', 'desc', 'negative'):
        if key not in e:
            print(f'FAIL\t{f} 缺键：{key}')
    lvl = e.get('level')
    if lvl not in ('block', 'warn'):
        print(f'FAIL\t{f} level 非法：{lvl!r}（want block/warn）')
    if lvl == 'warn' and not str(e.get('why', '')).strip():
        print(f'FAIL\t{f} 判 warn 但未写 why')
    neg = e.get('negative')
    if neg in (None, '', 'pending'):
        why = str(e.get('why_pending', '')).strip()
        print(f"WARN\t{f} 负控未补（pending）{('：' + why) if why else ''}")
owner = {}
for e in entries:
    f = str(e.get('file', ''))
    for i in (e.get('ids') or []):
        owner.setdefault(str(i), []).append(f)
for i, fs in owner.items():
    files_for_id = sorted(set(fs))
    if len(files_for_id) > 1:
        print(f"FAIL\t门 id 重复：{i} 同时由 {', '.join(files_for_id)} 声明")
print(f'OK\tregistry 条目 {len(entries)} 条 / 检查文件 {len(files)} 个 / 门 id {len(owner)} 个')
PYREG
)"
# 用 here-string 而不是管道：管道里的 while 跑在子 shell，bad 改的 fail 传不回本进程。
# 门会「打印 FAIL 但 rc=0」。曾经就是这样：registry 缺键、指向不存在的文件都静默通过。
while IFS=$'\t' read -r tag msg; do
  [ -n "${tag:-}" ] || continue
  case "$tag" in
    OK)   ok "$msg" ;;
    WARN) echo "WARN $msg" ;;   # 只报告，不阻断
    FAIL) bad "$msg" ;;
  esac
done <<< "$REG_OUT"
[ -n "$REG_OUT" ] || bad "registry 检查未产出结果（解析段异常）"
return "$fail"
}

neg_check() {
# A9 CI 配置自检（原 25-ci-yaml.sh）
echo
echo "== A9) CI 配置自检（YAML 合法 / stages 形态 / job 字段 / timeout） =="
A9_OUT="$(python3 - "$REPO/.gitlab-ci.yml" <<'PYCI'
import os, sys, yaml

path = sys.argv[1]
if not os.path.exists(path):
    print("SKIP\t无 .gitlab-ci.yml（非本仓副本，跳过）")
    raise SystemExit
try:
    d = yaml.safe_load(open(path, encoding="utf-8"))
except Exception as e:
    print("FAIL	.gitlab-ci.yml 不是合法 YAML：%s" % e); raise SystemExit
if not isinstance(d, dict):
    print("FAIL	.gitlab-ci.yml 顶层不是映射"); raise SystemExit
print("OK	.gitlab-ci.yml 可解析")

stages = d.get("stages")
if not isinstance(stages, list) or not all(isinstance(s, str) for s in stages):
    print("FAIL	stages 必须是纯字符串列表（被插键会让 CI 无法建流水线）")
else:
    print("OK	stages 形态正确（%s）" % ", ".join(stages))

reserved = {"stages", "default", "include", "variables", "workflow", "image", "services"}
def_job = d.get("default") or {}
has_default_timeout = bool(def_job.get("timeout"))
no_timeout = []
for name, job in d.items():
    if name in reserved or not isinstance(job, dict):
        continue
    if not job.get("stage") or not job.get("script"):
        print("FAIL	job %s 缺 stage 或 script" % name); continue
    if not has_default_timeout and not job.get("timeout"):
        no_timeout.append(name)
if no_timeout:
    print("FAIL	job 未设 timeout 且 default 也没有：%s（concurrent=1 下会堵死流水线）" % ", ".join(no_timeout))
else:
    print("OK	每个 job 都有 timeout（default=%s）" % (def_job.get("timeout") or "按 job"))
PYCI
)"
[ -n "$A9_OUT" ] || { bad "A9 检查未产出结果（Python 解析段异常/CI 配置损坏）"; return "$fail"; }
a9_fail=0
while IFS=$'\t' read -r st what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "$what" ;;
    SKIP) ok "$what" ;;
    FAIL) bad "$what"; a9_fail=1 ;;
  esac
done <<< "$A9_OUT"
[ "$a9_fail" = 0 ] || fail=1
return "$fail"
}

a10_check() {
# A10 负控样本声明「失败标识」（原 29-a-neg-tokens.sh）
echo
echo "== A10) 负控样本声明了「失败标识」（expect_token） =="
if ! python3 -c 'import yaml,sys; yaml.safe_load(open(sys.argv[1],encoding="utf-8"))' "$REPO/apt-dir/checks/registry.yaml" >/dev/null 2>&1; then
  bad "registry.yaml 无法解析"; return "$fail"
fi
A10_OUT="$(python3 - "$REPO/apt-dir/checks/registry.yaml" <<'PYNEGTOK'
import sys, yaml
try:
    reg = yaml.safe_load(open(sys.argv[1], encoding='utf-8')) or {}
except Exception as e:
    print('FAIL\tregistry.yaml 读取失败：%s' % e)
    raise SystemExit
entries = reg.get('checks') or []
n_tok = 0
for e in entries:
    f = str(e.get('file', '?'))
    neg = e.get('negative')
    if neg in (None, '', 'pending'):
        continue                      # pending 由 run-negative.sh 阻断，这里不重复报
    tok = e.get('expect_token')
    vals = tok if isinstance(tok, (list, tuple)) else ([tok] if tok is not None else [])
    vals = [str(v) for v in vals if str(v).strip()]
    if not vals:
        print('FAIL\t%s 负控缺 expect_token —— 只验 rc 抓不到「断言被删后由别的断言变红」' % f)
        continue
    bad_vals = [v for v in vals if '\n' in v or len(v) > 60]
    if bad_vals:
        print('FAIL\t%s expect_token 过长或含换行（≤60 字符、单行）：%r' % (f, bad_vals[0][:40]))
        continue
    mc = e.get('inject_must_change', None)
    if mc is not None and str(mc) not in ('0', '1', 'True', 'False', 'true', 'false'):
        print('FAIL\t%s inject_must_change 取值非法：%r（要 0/1 或省略）' % (f, mc))
        continue
    n_tok += 1
print('OK\t%d 条非 pending 负控全部声明了 expect_token（共 %d 条条目）' % (n_tok, len(entries)))
PYNEGTOK
)"
while IFS=$'\t' read -r tag msg; do
  [ -n "${tag:-}" ] || continue
  case "$tag" in
    OK)   ok "$msg" ;;
    FAIL) bad "$msg" ;;
  esac
done <<< "$A10_OUT"
[ -n "$A10_OUT" ] || bad "A10 检查未产出结果（解析段异常）"
return "$fail"
}

a17_check() {
# A17 billion-context 依赖与 endpoint 代理启动链（原 36-a17-billion-context.sh）
out="$(APT_HARNESS_MATRIX="$MATRIX_YAML" bash "$SCRIPT_DIR/billion-context.sh" check 2>&1)"
rc=$?
saw=0
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in
    "OK "*) ok "A17 ${line#OK }"; saw=1 ;;
    "FAIL "*) bad "A17 ${line#FAIL }"; saw=1 ;;
  esac
done <<EOF
$out
EOF
if [ "$saw" = 0 ]; then
  bad "A17 billion-context 门未给出判定（rc=$rc）"
elif [ "$rc" != 0 ] && [ "$fail" = 0 ]; then
  bad "A17 billion-context 门 rc=$rc 但未报告失败项"
fi
return "$fail"
}

a18_check() {
# A18 收件箱序号唯一性与高水位一致性（原 37-a18-inbox-seq.sh）
INBOX_ROOT="$ROOT/inbox"
if [ ! -d "$INBOX_ROOT" ]; then
  ok "A18 收件箱序号：无 inbox 目录，SKIP"
  return 0
fi
shopt -s nullglob
_probe=("$INBOX_ROOT"/*/[0-9]*-*)
shopt -u nullglob
if [ "${#_probe[@]}" = 0 ]; then
  ok "A18 收件箱序号：inbox 内无消息，SKIP"
  return 0
fi
unset _probe

python3 - "$CONTRACT_YAML" "$INBOX_ROOT" <<'PYA18'
import os
import re
import sys

import yaml

contract_path, inbox_root = sys.argv[1:]
with open(contract_path, encoding='utf-8') as fh:
    contract = yaml.safe_load(fh) or {}

prefix = str((contract.get('naming') or {}).get('role_prefix') or 'apt-')
old_prefix = str((contract.get('naming') or {}).get('role_prefix_previous') or '')
roles = set((contract.get('skills') or {}).keys())
bases = {r[len(prefix):] if r.startswith(prefix) else r for r in roles}


def norm(token):
    for p in (prefix, old_prefix):
        if p and token.startswith(p):
            token = token[len(p):]
            break
    if token.endswith('-helper'):
        token = token[: -len('-helper')]
    full = prefix + token
    return full if full in roles else token


def _names(with_user=False):
    out = set()
    for r in roles:
        out.add(r)
        out.add(r + '-helper')
        if prefix and r.startswith(prefix):
            out.add(r[len(prefix):])
            out.add(r[len(prefix):] + '-helper')
        if old_prefix and r.startswith(old_prefix):
            out.add(old_prefix + r[len(prefix):])
    if with_user:
        out.add('user')
    return sorted(out, key=len, reverse=True)


SENDERS = _names(with_user=True)
RECEIVERS = _names(with_user=True)


def split_direction(rest):
    for fr in SENDERS:
        if not rest.startswith(fr + '2'):
            continue
        tail = rest[len(fr) + 1:]
        for to in RECEIVERS:
            if tail == to or tail.startswith(to + '-'):
                return norm(fr), norm(to)
    return None


SEQ_RE = re.compile(r'^(\d+)-(.+)$')

dups = []
highwater = []
badname = []
checked = 0
boxes = 0

for box in sorted(os.listdir(inbox_root)):
    box_path = os.path.join(inbox_root, box)
    if not os.path.isdir(box_path):
        continue
    if box not in roles:
        if box.startswith(prefix):
            badname.append(f'inbox/{box} 不是契约 skills 里登记的角色收件箱')
        continue
    boxes += 1
    seen = {}
    for sub in ('', '.doing'):
        d = os.path.join(box_path, sub) if sub else box_path
        if not os.path.isdir(d):
            continue
        rel_dir = f'{box}/{sub}/' if sub else f'{box}/'
        for name in sorted(os.listdir(d)):
            if not name[0].isdigit():
                continue
            rel = f'{rel_dir}{name}'
            m = SEQ_RE.match(name)
            if not m:
                badname.append(f'{rel} 序号后缺方向段')
                continue
            checked += 1
            num = int(m.group(1))
            seen.setdefault(num, []).append(rel)
            pair = split_direction(m.group(2))
            if pair is None:
                badname.append(f'{rel} 方向段无法解析成 <发件方>2<收件方>')
                continue
            from_role, to_role = pair
            if to_role != box:
                badname.append(f'{rel} 方向段收件方 {to_role} 与所在 inbox {box} 不一致')
            if from_role == to_role:
                badname.append(f'{rel} 发件方与收件方相同（{to_role}）')
    for num, files in sorted(seen.items()):
        if len(files) > 1:
            dups.append(f'{box} #{num}: {len(files)} 份（{", ".join(files)}）')
    if not seen:
        continue
    actual_max = max(seen)
    seq_file = os.path.join(box_path, '.seq')
    raw = ''
    if os.path.isfile(seq_file):
        with open(seq_file, encoding='utf-8', errors='replace') as fh:
            raw = fh.read().strip()
    if not raw:
        highwater.append(f'{box} 有 {actual_max} 号消息但缺 .seq 高水位（取号会从 1 重来）')
    elif not raw.isdigit():
        highwater.append(f'{box}/.seq 不是十进制整数：{raw!r}')
    elif actual_max > int(raw):
        highwater.append(f'{box} 实际最大序号 {actual_max} 高于 .seq 高水位 {raw}'
                         f'（{actual_max - int(raw)} 份是绕过 send-msg.sh 手写落盘的）')

if badname:
    for b in badname:
        print(f'FAIL A18 SEQ-DIRECTION {b}', file=sys.stderr)
if dups:
    for d in dups:
        print(f'FAIL A18 SEQ-DUP {d}', file=sys.stderr)
if highwater:
    for h in highwater:
        print(f'FAIL A18 SEQ-HIGHWATER {h}', file=sys.stderr)

fail = 1 if (badname or dups or highwater) else 0
if fail == 0:
    print(f'OK A18 收件箱序号：{boxes} 个 inbox / {checked} 条消息无重号且未越过高水位')
raise SystemExit(fail)
PYA18
rc=$?
if [ "$rc" = 0 ]; then
  ok "A18 收件箱序号：唯一性与高水位一致"
else
  bad "A18 收件箱序号：重号/越过高水位/方向段不合规（见上）"
fi
return "$fail"
}


fail=0
if ! reg_check; then fail=1; fi
if ! neg_check; then fail=1; fi
if ! a10_check; then fail=1; fi
if ! a17_check; then fail=1; fi
if ! a18_check; then fail=1; fi

exit "$fail"
