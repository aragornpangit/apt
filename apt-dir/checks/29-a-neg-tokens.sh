#!/usr/bin/env bash
# 29-a-neg-tokens.sh —— 负控样本的「失败标识」完整性（A10，2026-11-28）
#
# 为什么需要（P0-1 的后半）：负控只判「门变红了吗」，抓不到「断言被删掉后由别的断言顺带变红」——
# 退出码照样是 1，负控打 OK，而那条规则已经没人守。修法是每条样本声明 `expect_token`
# （被注入那条规则的失败标识），由 run-negative.sh 校验它出现在门输出里。这条门保证**每条样本
# 都声明了 token**，否则新加的门又会绕过这条纪律（和 pending 一样：没有样本 = 没实现）。
# 判据：① 非 pending 条目必须有非空 expect_token；② 长度 ≤ 60 且不含换行；
#       ③ inject_must_change 只许是 0/1（或省略）。
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"

echo
echo "== A10) 负控样本声明了「失败标识」（expect_token） =="
if ! python3 -c 'import yaml,sys; yaml.safe_load(open(sys.argv[1],encoding="utf-8"))' "$REPO/apt-dir/checks/registry.yaml" >/dev/null 2>&1; then
  bad "registry.yaml 无法解析"; exit "$fail"
fi
A10_OUT="$(python3 - "$REPO/apt-dir/checks/registry.yaml" <<'PYNEGTOK'
import sys, yaml
try:
    reg = yaml.safe_load(open(sys.argv[1], encoding='utf-8')) or {}
except Exception as e:
    print('FAIL\tregistry.yaml 读取失败：%s' % e); raise SystemExit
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
    bad = [v for v in vals if '\n' in v or len(v) > 60]
    if bad:
        print('FAIL\t%s expect_token 过长或含换行（≤60 字符、单行）：%r' % (f, bad[0][:40]))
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
exit "$fail"
