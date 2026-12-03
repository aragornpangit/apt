#!/usr/bin/env bash
# A12 —— 产物 schema 校验（DESIGN §3 / BACKLOG D1 最小闭环第一步：ticket 类）。
#
# 与 A6i 的区别（关键）：A6i 只读角色 SKILL.md 的「职责词」，不读真实产物；
# 本门**真正读产物文件**，所以「删掉 ticket 的必填字段」会变红，能作为能力评测语料。
#
# 单一来源：字段名/分类/条件规则全部来自 apt-dir/artifacts/ticket.schema.yaml，
# 门里不写死中文键名。改 schema 即改判据，无需改门。
#
# 判据：
#   - $ROOT/docs/dev/tickets/*.md 不存在 → SKIP（技能库自身与未拆票项目没有产物可查）；
#   - 每份 ticket：identity + content 字段必须以「字段：非空值」出现；
#   - conditional（状态含 DONE/REVIEW）：evidence 字段齐备且含完整 40 位 sha；
#   - 文件名不符合 naming_contract.ticket → FAIL（身份错会让追溯断链）。
# 退出码：0=PASS/SKIP；1=FAIL；2=用法错；3=缺依赖。
set -u
. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"

SCHEMA="$REPO/apt-dir/artifacts/ticket.schema.yaml"
[ -f "$SCHEMA" ] || { bad "A12 缺 ticket schema：$SCHEMA"; exit 3; }
TICKET_DIR="$ROOT/docs/dev/tickets"
shopt -s nullglob
tickets=("$TICKET_DIR"/*.md)
shopt -u nullglob
if [ "${#tickets[@]}" = 0 ]; then
  ok "A12 产物 schema：无 ticket 产物，SKIP"
  exit 0
fi

python3 - "$SCHEMA" "${tickets[@]}" <<'PY'
import os, re, sys
import yaml

schema_path, *paths = sys.argv[1:]
with open(schema_path, encoding='utf-8') as fh:
    schema = yaml.safe_load(fh) or {}
fields = schema.get('fields') or {}
required = []
for group in ('identity', 'content'):
    required += fields.get(group) or []
pattern = re.compile(schema.get('filename_pattern') or r'.*')
conds = schema.get('conditional') or []
sha_re = re.compile(r'\b[0-9a-fA-F]{40}\b')

fail = 0
for p in paths:
    name = os.path.basename(p)
    if not pattern.match(name):
        print(f'FAIL 产物 schema：{name} 文件名不符合命名契约', file=sys.stderr)
        fail = 1
    text = open(p, encoding='utf-8', errors='replace').read()
    # 字段判定：行首允许 markdown 标题/列表前缀；字段后紧跟冒号 + 非空值。
    def has_value(key):
        rx = re.compile(r'^\s*(?:[-*#]+\s*)*' + re.escape(key) + r'\s*[：:]\s*(\S.*)$', re.M)
        m = rx.search(text)
        return bool(m and m.group(1).strip() not in ('待填', 'TBD', 'N/A'))
    for key in required:
        if not has_value(key):
            print(f'FAIL 产物 schema：{name} 缺必填字段「{key}」', file=sys.stderr)
            fail = 1
    for cond in conds:
        when, matches = cond.get('when_field'), cond.get('matches') or ''
        # 状态行取值：找到状态字段，看它是否命中 matches（正则）。
        m = re.search(r'^\s*(?:[-*#]+\s*)*' + re.escape(when or '') + r'\s*[：:]\s*(\S.*)$', text, re.M)
        if not m or not re.search(matches, m.group(1)):
            continue
        for key in fields.get(cond.get('require') or '') or []:
            if not has_value(key):
                print(f'FAIL 产物 schema：{name} 状态为 {m.group(1).strip()} 但缺证据字段「{key}」', file=sys.stderr)
                fail = 1
            elif key in ('review_commit', 'merge_commit') and not sha_re.search(
                re.search(r'^\s*(?:[-*#]+\s*)*' + re.escape(key) + r'\s*[：:]\s*(\S.*)$', text, re.M).group(1)
            ):
                print(f'FAIL 产物 schema：{name} 证据字段「{key}」不是完整 40 位 sha', file=sys.stderr)
                fail = 1

if fail == 0:
    print(f'OK   产物 schema：{len(paths)} 份 ticket 字段齐备')
sys.exit(fail)
PY
rc=$?
if [ "$rc" = 0 ]; then
  ok "A12 产物 schema：校验通过"
else
  bad "A12 产物 schema：有 ticket 字段缺失（见上）"
fi
exit "$rc"
