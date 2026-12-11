#!/usr/bin/env bash
# harness-matrix.sh —— 读取 apt-dir/harness_matrix.yaml（单一来源）
#
# 用法：
#   harness-matrix.sh list                            # 列出全部 harness 名（每行一个）
#   harness-matrix.sh get <harness> <field>           # 取某字段（点路径，如 skills.dir_project / slash_prefix / start_cmd）
#   harness-matrix.sh get <runtimes|ades>.<name> <field>  # 取 harness 运行平台成员字段
#   harness-matrix.sh platform-list                  # 列出运行平台成员（输出 section/name<TAB>kind）
#   harness-matrix.sh json                           # 输出整份矩阵 JSON（供 jq / 其它脚本消费）
#   harness-matrix.sh install-dirs                   # install-skills.sh --harness all 的落点目录（每行一个）
#   harness-matrix.sh install-dirs-for <h1,h2,…>     # 指定 harness 的落点目录（去重，每行一个）
#   harness-matrix.sh install-dirs-user              # 全部 harness 的用户级落点目录（去重，每行一个）
#   harness-matrix.sh install-dirs-user-for <h1,…>   # 指定 harness 的用户级落点目录（去重，每行一个）
#   harness-matrix.sh doorbell <harness>             # 门铃通道名
#   harness-matrix.sh headless <harness>             # 非交互一次性派发口径（5 行，见下）
#
# headless 输出五行（bash 直接 read 即可，不必再依赖 python）：
#   1. prompt 传法：positional（位置参数）| flag（用第 2 行的开关）
#   2. prompt 开关名（positional 时为空行）
#   3. deny：true|false —— 该 harness 是否有**引擎级命令 deny**（由安装生成的项目权限文件承载）
#   4. 二进制名（claudecode→claude、pi-coding-agent→pi…与 billion_context.launchers 一致）
#   5. 固定参数（已 shell 引用，可 `eval "args=($LINE5)"`；可能为空行；**不含 prompt**）
# 为什么单列一个子命令：矩阵里 headless.args 是 YAML 列表，`get` 会打印成 python repr
# （`['exec', '--flag']`），bash 无法安全地当命令行用；这里统一用 shlex 引用输出。
#
# 依赖 python3 + PyYAML（矩阵是 YAML）。找不到时 rc=3，调用方应 fail-fast。
# 本脚本是矩阵的唯一读取口：lib-apt.sh / install-skills.sh / 机检都经它取，
# 不再各写一份 case 分支。list / install-dirs* / doorbell 只服务 harnesses:，
# harness 运行平台 runtimes: / ades: 由 get 的点路径与 platform-list 单独消费，两者不混。
set -eu
DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
MATRIX="${APT_HARNESS_MATRIX:-$DIR/../harness_matrix.yaml}"
# 解释器解析：APT_PYTHON 优先；否则在常见 python3 里挑一个真能 import yaml 的。
# 为什么必须自动挑：多解释器机器（miniconda / hermes venv / 系统 python3）里 PATH 上第一个
# python3 未必带 PyYAML，逐脚本手写 python3 会成片假红。
# 探测统一走 apt-python.sh；APT_PYTHON 强制与「找不到时回退 python3 让后续校验报错」
# 的语义由 --fallback python3 保留（2026-12-04 重构 B2）。
PY="$(bash "$DIR/apt-python.sh" --need yaml --fallback python3)"

if ! command -v "$PY" >/dev/null 2>&1; then
  echo "harness-matrix: 需要 python3（读取 harness_matrix.yaml）；可用 APT_PYTHON 指定解释器" >&2; exit 3
fi
if ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
  echo "harness-matrix: 需要 PyYAML（python3 -m pip install -r apt-dir/requirements.txt，或用 APT_PYTHON 指向已装 PyYAML 的解释器）" >&2; exit 3
fi
[ -f "$MATRIX" ] || { echo "harness-matrix: 矩阵文件不存在：$MATRIX" >&2; exit 3; }

CMD="${1:-}"; shift || true
export APT_MATRIX_PATH="$MATRIX"

case "$CMD" in
  list)
    "$PY" - <<'PY'
import os, yaml, sys
m = yaml.safe_load(open(os.environ["APT_MATRIX_PATH"], encoding="utf-8"))
for h in m.get("harnesses", {}):
    print(h)
PY
    ;;
  get)
    H="${1:?usage: harness-matrix.sh get <harness>|<runtimes|ades>.<name> <field>}"; F="${2:?missing field}"
    H="$H" F="$F" "$PY" - <<'PY'
import os, yaml
m = yaml.safe_load(open(os.environ["APT_MATRIX_PATH"], encoding="utf-8"))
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
m = yaml.safe_load(open(os.environ["APT_MATRIX_PATH"], encoding="utf-8"))
for sec in ("runtimes", "ades"):
    for name, node in (m.get(sec) or {}).items():
        print(f"{sec}/{name}\t{(node or {}).get('kind', '')}")
PY
    ;;
  json)
    "$PY" -c 'import os,yaml,json;print(json.dumps(yaml.safe_load(open(os.environ["APT_MATRIX_PATH"],encoding="utf-8")),ensure_ascii=False))'
    ;;
  install-dirs)
    "$PY" - <<'PY'
import os, yaml
m = yaml.safe_load(open(os.environ["APT_MATRIX_PATH"], encoding="utf-8"))
for d in m.get("install_all_dirs", []):
    print(d)
PY
    ;;
  install-dirs-for)
    HS="${1:?usage: harness-matrix.sh install-dirs-for <h1,h2,…>}"
    APT_HS="$HS" "$PY" - <<'PY'
import os, yaml
m = yaml.safe_load(open(os.environ["APT_MATRIX_PATH"], encoding="utf-8"))
want = [x for x in os.environ["APT_HS"].replace(" ", "").split(",") if x]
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
  install-dirs-user)
    "$PY" - <<'PY'
import os, yaml
m = yaml.safe_load(open(os.environ["APT_MATRIX_PATH"], encoding="utf-8"))
seen = []
for node in (m.get("harnesses") or {}).values():
    sk = node.get("skills", {})
    for d in (sk.get("dir_user"), sk.get("dir_user_extra")):
        if d and d not in seen:
            seen.append(d)
for d in seen:
    print(d)
PY
    ;;
  install-dirs-user-for)
    HS="${1:?usage: harness-matrix.sh install-dirs-user-for <h1,h2,…>}"
    APT_HS="$HS" "$PY" - <<'PY'
import os, yaml
m = yaml.safe_load(open(os.environ["APT_MATRIX_PATH"], encoding="utf-8"))
want = [x for x in os.environ["APT_HS"].replace(" ", "").split(",") if x]
seen = []
for h in want:
    node = m.get("harnesses", {}).get(h)
    if node is None:
        raise SystemExit(f"harness-matrix: 未知 harness: {h}")
    sk = node.get("skills", {})
    for d in (sk.get("dir_user"), sk.get("dir_user_extra")):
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
m = yaml.safe_load(open(os.environ["APT_MATRIX_PATH"], encoding="utf-8"))
n = m.get("harnesses", {}).get(os.environ["H"])
if n is None: raise SystemExit("harness-matrix: 未知 harness")
print(n.get("doorbell", os.environ["H"]))
PY
    ;;
  headless)
    H="${1:?usage: harness-matrix.sh headless <harness>}"
    H="$H" "$PY" - <<'PY'
import os, shlex, sys, yaml
m = yaml.safe_load(open(os.environ["APT_MATRIX_PATH"], encoding="utf-8"))
h = os.environ["H"]
n = (m.get("harnesses") or {}).get(h)
if n is None:
    raise SystemExit("harness-matrix: 未知 harness " + h)
hl = n.get("headless")
if not isinstance(hl, dict):
    # 缺字段不是空值而是契约缺口：宁可让调用方 fail-fast，也不默不作声退化成
    # 「拿 harness 名当命令」（2026-12-11 之前 run-behavior-evals.sh 就是这么坏的）。
    raise SystemExit("harness-matrix: harness %s 缺 headless 段（非交互派发口径）" % h)
bin_ = hl.get("bin")
if not bin_:
    raise SystemExit("harness-matrix: harness %s 的 headless.bin 为空" % h)
mode = hl.get("prompt") or "positional"
if mode not in ("positional", "flag"):
    raise SystemExit("harness-matrix: harness %s 的 headless.prompt 只支持 positional|flag，现为 %r" % (h, mode))
pf = hl.get("prompt_flag") or ""
if mode == "flag" and not pf:
    raise SystemExit("harness-matrix: harness %s 用 prompt: flag 但缺 prompt_flag" % h)
# 类型必须严格（2026-12-11 加）：`args: "--permission-mode auto"` 写成字符串时
# `[str(x) for x in ...]` 会逐字符迭代，输出 `- - p e r m …` 却 rc=0；`deny: "false"`
# 会被 bool() 当成 True 从而让该 harness 去跑「de 不得 push」红线；arg 元素含换行会
# 破坏「恰好 5 行」的输出契约（调用方 sed -n 5p 只拿到前半）。三种都是静默错值 ⇒ fail-fast。
if not isinstance(hl.get("args", []), list):
    raise SystemExit("harness-matrix: harness %s 的 headless.args 必须是列表，现为 %s"
                     % (h, type(hl.get("args")).__name__))
if "deny" in hl and not isinstance(hl.get("deny"), bool):
    raise SystemExit("harness-matrix: harness %s 的 headless.deny 必须是 true/false，现为 %r"
                     % (h, hl.get("deny")))
for a in (hl.get("args") or []):
    if not isinstance(a, str):
        raise SystemExit("harness-matrix: harness %s 的 headless.args 元素必须是字符串，现为 %r" % (h, a))
    if "\n" in a:
        raise SystemExit("harness-matrix: harness %s 的 headless.args 元素不得含换行（会破坏 5 行输出契约）：%r" % (h, a))
if isinstance(bin_, str) and "\n" in bin_:
    raise SystemExit("harness-matrix: harness %s 的 headless.bin 不得含换行" % h)
if mode == "flag" and "\n" in pf:
    raise SystemExit("harness-matrix: harness %s 的 headless.prompt_flag 不得含换行" % h)
deny = bool(hl.get("deny"))
argv = [str(x) for x in (hl.get("args") or [])]
print(mode)
print(pf)
print("true" if deny else "false")
print(bin_)
print(" ".join(shlex.quote(a) for a in argv))
PY
    ;;
  *)
    echo "usage: harness-matrix.sh {list|get <h> <field>|get <runtimes|ades>.<name> <field>|platform-list|json|install-dirs|install-dirs-for <h,…>|install-dirs-user|install-dirs-user-for <h,…>|doorbell <h>|headless <h>}" >&2
    exit 2
    ;;
esac
