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
#   - 状态取值必须在 schema.status_values 里（2026-12-07 补：此前只有 REVIEW/DONE 两条
#     条件规则，`状态：OPEN` 既不触发条件也不报错，失败回路无落点）；
#   - conditional（按状态分期必填）：REVIEW 要候选/评审/证据提交，REOPEN 要 candidate_commit
#     与 reopen_reason，BLOCKED 要 reopen_reason，DONE 要全部五个证据字段；
#   - 文件名不符合 naming_contract.ticket → FAIL（身份错会让追溯断链）。
# 状态行可能带注解（`状态：REVIEW（待评审）`）：统一取首个 token 再比对枚举与条件正则。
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
status_values = schema.get('status_values') or []
status_field = '状态'

fail = 0
for p in paths:
    name = os.path.basename(p)
    if not pattern.match(name):
        print(f'FAIL 产物 schema：{name} 文件名不符合命名契约', file=sys.stderr)
        fail = 1
    text = open(p, encoding='utf-8', errors='replace').read()
    # 字段判定：行首允许 markdown 标题/列表前缀；字段后紧跟冒号 + 非空值。
    def value_of(key):
        rx = re.compile(r'^\s*(?:[-*#]+\s*)*' + re.escape(key) + r'\s*[：:]\s*(\S.*)$', re.M)
        m = rx.search(text)
        return m.group(1).strip() if m else None

    def has_value(key):
        v = value_of(key)
        return bool(v and v not in ('待填', 'TBD', 'N/A'))

    # 状态枚举（2026-12-07 补）：schema.status_values 是合法取值集合。
    # 取状态行的**首个 token** 再比对，允许 `REVIEW（待评审）` 这类带注解写法；
    # 集合为空表示该产物类型未定义状态机（跳过校验），不猜默认值。
    if status_values:
        raw = value_of(status_field)
        if raw:
            head = re.split(r'[\s（(【\[,，、;；/|]+', raw.strip(), maxsplit=1)[0]
            if head not in status_values:
                print(f'FAIL 产物 schema：{name} 状态「{head}」不在合法取值 [{", ".join(status_values)}]',
                      file=sys.stderr)
                fail = 1

    for key in required:
        if not has_value(key):
            print(f'FAIL 产物 schema：{name} 缺必填字段「{key}」', file=sys.stderr)
            fail = 1
    for cond in conds:
        when, matches = cond.get('when_field'), cond.get('matches') or ''
        # 状态行取值：与枚举校验同一口径（取首个 token），否则 `REVIEW（待评审）`
        # 这类带注解写法会绕过条件必填，等于给返工态留后门。
        raw = value_of(when or '')
        if not raw:
            continue
        head = re.split(r'[\s（(【\[,，、;；/|]+', raw.strip(), maxsplit=1)[0]
        if not re.search(matches, head):
            continue
        for key in cond.get('require') or []:
            if not has_value(key):
                print(f'FAIL 产物 schema：{name} 状态为 {head} 但缺证据字段「{key}」', file=sys.stderr)
                fail = 1
            elif key.endswith('_commit') and not sha_re.search(value_of(key) or ''):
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
