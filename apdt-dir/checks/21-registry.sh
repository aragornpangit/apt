#!/usr/bin/env bash
# 21-registry.sh —— 门目录完整性（P1 新增，2026-11-21）
#
# 为什么需要：拆成 checks/ 之后，"某个检查文件漏登记" 会静默通过——registry 说有一套门，
# 磁盘上却是另一套。这条就是让两者必须一一对应。
# 判据：① 每个 checks/[0-9]*.sh 都有 registry 条目；② 每条 registry 的文件都存在；
#       ③ 每条都有 ids / level / desc / negative 四个键；④ level ∈ {block,warn}。
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"

echo "== REG) 门目录 registry 与文件一一对应 =="
# 解析失败必须当场变红：脚本自己崩掉不能算通过。
if ! python3 -c 'import yaml,sys; yaml.safe_load(open(sys.argv[1],encoding="utf-8"))' "$REPO/apdt-dir/checks/registry.yaml" >/dev/null 2>&1; then
  bad "registry.yaml 无法解析"; exit "$fail"
fi
REG_OUT="$(python3 - "$REPO/apdt-dir/checks" <<'PYREG'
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
print(f'OK\tregistry 条目 {len(entries)} 条 / 检查文件 {len(files)} 个')
PYREG
)"
# 用 here-string 而不是管道：管道里的 while 跑在子 shell，bad 改的 fail 传不回本进程，
# 门会「打印 FAIL 但 rc=0」。曾经就是这样：registry 缺键、指向不存在的文件都静默通过。
while IFS=$'\t' read -r tag msg; do
  [ -n "${tag:-}" ] || continue
  case "$tag" in
    OK)   ok "$msg" ;;
    WARN) echo "WARN $msg" ;;   # 只报告，不阻断
    FAIL) bad "$msg" ;;
  esac
done <<< "$REG_OUT"
# 解析成功至少会产出一条 OK；空输出说明 python 段异常退出，不能当通过。
[ -n "$REG_OUT" ] || bad "registry 检查未产出结果（解析段异常）"
exit "$fail"
