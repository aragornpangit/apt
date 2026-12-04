#!/usr/bin/env bash
# apt-python.sh —— Python 解释器探测的单一来源（2026-12-04 重构阶段 A）。
#
# 为什么需要：19 个脚本各自复制了同一段 `for c in python3 python3.12 ...` 探测，
# 候选顺序和 APT_PYTHON 处理细节已经漂移。本脚本只做「探测 + 特性校验」，
# **不决定**失败文案与退出码语义 —— 调用方保留自己的提示与 rc（有的 rc=3、有的 rc=2）。
#
# 用法：
#   bash apt-python.sh [--need plain|yaml|pytest] [--fallback <path>]
#   --need      缺省 yaml（绝大多数调用方要 PyYAML）；plain 只验解释器可执行；
#               pytest 验解释器带 pytest（review-gate test 段用，但 B4 暂缓）。
#   --fallback  找不到合格解释器时，若给了该路径则输出它并 rc=0（「找不到也不报错」的
#               调用方专用）；不给则 stdout 为空、rc=3。
#   APT_PYTHON  显式指定时优先且强制：即使不带所需模块也原样输出（调用方自己决定怎么处理）。
#
# 输出：stdout 一行解释器名/路径（成功时）；失败时 stdout 为空、诊断写 stderr。
# 退出码：0=找到；3=找不到合格解释器；2=用法错。
set -u
NEED="yaml"; FALLBACK=""
while [ $# -gt 0 ]; do
  case "$1" in
    --need) NEED="${2:?missing need}"; shift ;;
    --fallback) FALLBACK="${2:?missing fallback}"; shift ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "apt-python: unknown arg: $1" >&2; exit 2 ;;
  esac
  shift
done
case "$NEED" in plain|yaml|pytest) ;; *) echo "apt-python: --need 只认 plain|yaml|pytest，得到 '$NEED'" >&2; exit 2 ;; esac

probe() { command -v "$1" >/dev/null 2>&1 && "$1" -c "import $2" >/dev/null 2>&1; }

PY="${APT_PYTHON:-}"
if [ -n "$PY" ]; then
  printf '%s\n' "$PY"; exit 0
fi
for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
  case "$NEED" in
    plain)  probe "$c" sys    && { printf '%s\n' "$c"; exit 0; } ;;
    yaml)   probe "$c" yaml   && { printf '%s\n' "$c"; exit 0; } ;;
    pytest) probe "$c" pytest && { printf '%s\n' "$c"; exit 0; } ;;
  esac
done
if [ -n "$FALLBACK" ]; then printf '%s\n' "$FALLBACK"; exit 0; fi
echo "apt-python: 找不到带 $NEED 支持的 python3（可用 APT_PYTHON 指定）" >&2
exit 3
