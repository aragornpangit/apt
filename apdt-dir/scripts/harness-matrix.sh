#!/usr/bin/env bash
# harness-matrix.sh —— 读取 apdt-dir/harness_matrix.yaml（单一来源）
#
# 用法：
#   harness-matrix.sh list                            # 列出全部 harness 名（每行一个）
#   harness-matrix.sh get <harness> <field>           # 取某字段（点路径，如 skills.dir_project / slash_prefix / start_cmd / max_subagents_conc）
#   harness-matrix.sh get <runtimes|ades>.<name> <field>  # 取 harness 运行平台成员字段
#   harness-matrix.sh platform-list                  # 列出运行平台成员（输出 section/name<TAB>kind）
#   harness-matrix.sh json                           # 输出整份矩阵 JSON（供 jq / 其它脚本消费）
#   harness-matrix.sh install-dirs                   # install-skills.sh --harness all 的落点目录（每行一个）
#   harness-matrix.sh install-dirs-for <h1,h2,…>     # 指定 harness 的落点目录（去重，每行一个）
#   harness-matrix.sh doorbell <harness>             # 门铃通道名
#
# 依赖 python3 + PyYAML（矩阵是 YAML）。找不到时 rc=3，调用方应 fail-fast。
# 本脚本是矩阵的唯一读取口：lib-apdt.sh / install-skills.sh / 机检都经它取，
# 不再各写一份 case 分支。list / install-dirs* / doorbell 只服务 harnesses:，
# harness 运行平台 runtimes: / ades: 由 get 的点路径与 platform-list 单独消费，两者不混。
set -eu
DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
MATRIX="${APDT_HARNESS_MATRIX:-$DIR/../harness_matrix.yaml}"
# 解释器解析：APDT_PYTHON 优先；否则在常见 python3 里挑一个真能 import yaml 的。
# 为什么必须自动挑：多解释器机器（miniconda / hermes venv / 系统 python3）里 PATH 上第一个
# python3 未必带 PyYAML，逐脚本手写 python3 会成片假红。
PY="${APDT_PYTHON:-}"
if [ -z "$PY" ] || ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
  for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY="$c"; break; fi
  done
fi
PY="${PY:-${APDT_PYTHON:-python3}}"
[ -n "${APDT_PYTHON:-}" ] && PY="$APDT_PYTHON"

if ! command -v "$PY" >/dev/null 2>&1; then
  echo "harness-matrix: 需要 python3（读取 harness_matrix.yaml）；可用 APDT_PYTHON 指定解释器" >&2; exit 3
fi
if ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
  echo "harness-matrix: 需要 PyYAML（python3 -m pip install -r apdt-dir/requirements.txt，或用 APDT_PYTHON 指向已装 PyYAML 的解释器）" >&2; exit 3
fi
[ -f "$MATRIX" ] || { echo "harness-matrix: 矩阵文件不存在：$MATRIX" >&2; exit 3; }

CMD="${1:-}"; shift || true
export APDT_MATRIX_PATH="$MATRIX"

case "$CMD" in
  list)
    "$PY" - <<'PY'
import os, yaml, sys
m = yaml.safe_load(open(os.environ["APDT_MATRIX_PATH"], encoding="utf-8"))
for h in m.get("harnesses", {}):
    print(h)
PY
    ;;
  get)
    H="${1:?usage: harness-matrix.sh get <harness>|<runtimes|ades>.<name> <field>}"; F="${2:?missing field}"
    H="$H" F="$F" "$PY" - <<'PY'
import os, yaml
m = yaml.safe_load(open(os.environ["APDT_MATRIX_PATH"], encoding="utf-8"))
h = os.environ["H"]; f = os.environ["F"]
if "." in h and h.split(".", 1)[0] in ("runtimes", "ades"):
    sec, name = h.split(".", 1)
    node = (m.get(sec) or {}).get(name)
    label = "运行平台成员 " + h
else:
    node = (m.get("harnesses") or {}).get(h)
    label = "harness " + h
if node is None:
    raise SystemExit(f"harness-matrix: 未知 {label}")
for key in f.split("."):
    if not isinstance(node, dict) or key not in node:
        raise SystemExit(f"harness-matrix: {h} 无字段 {f}")
    node = node[key]
if node is None:
    print("")            # null 输出空串（调用方按空判「无/未知」）
elif isinstance(node, bool):
    print("true" if node else "false")
else:
    print(node)
PY
    ;;
  platform-list)
    "$PY" - <<'PY'
import os, yaml
m = yaml.safe_load(open(os.environ["APDT_MATRIX_PATH"], encoding="utf-8"))
for sec in ("runtimes", "ades"):
    for name, node in (m.get(sec) or {}).items():
        print(f"{sec}/{name}\t{(node or {}).get('kind', '')}")
PY
    ;;
  json)
    "$PY" -c 'import os,yaml,json;print(json.dumps(yaml.safe_load(open(os.environ["APDT_MATRIX_PATH"],encoding="utf-8")),ensure_ascii=False))'
    ;;
  install-dirs)
    "$PY" - <<'PY'
import os, yaml
m = yaml.safe_load(open(os.environ["APDT_MATRIX_PATH"], encoding="utf-8"))
for d in m.get("install_all_dirs", []):
    print(d)
PY
    ;;
  install-dirs-for)
    HS="${1:?usage: harness-matrix.sh install-dirs-for <h1,h2,…>}"
    APDT_HS="$HS" "$PY" - <<'PY'
import os, yaml
m = yaml.safe_load(open(os.environ["APDT_MATRIX_PATH"], encoding="utf-8"))
want = [x for x in os.environ["APDT_HS"].replace(" ", "").split(",") if x]
seen = []
for h in want:
    node = m.get("harnesses", {}).get(h)
    if node is None:
        raise SystemExit(f"harness-matrix: 未知 harness: {h}")
    sk = node.get("skills", {})
    for d in (sk.get("dir_project"), sk.get("dir_project_extra")):
        if d and d not in seen:
            seen.append(d)
for d in seen:
    print(d)
PY
    ;;
  doorbell)
    H="${1:?usage: harness-matrix.sh doorbell <harness>}"
    H="$H" "$PY" - <<'PY'
import os, yaml
m = yaml.safe_load(open(os.environ["APDT_MATRIX_PATH"], encoding="utf-8"))
n = m.get("harnesses", {}).get(os.environ["H"])
if n is None: raise SystemExit("harness-matrix: 未知 harness")
print(n.get("doorbell", os.environ["H"]))
PY
    ;;
  *)
    echo "usage: harness-matrix.sh {list|get <h> <field>|get <runtimes|ades>.<name> <field>|platform-list|json|install-dirs|install-dirs-for <h,…>|doorbell <h>}" >&2
    exit 2
    ;;
esac
