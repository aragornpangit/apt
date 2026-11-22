#!/usr/bin/env bash
# hook-run.sh —— 生命周期钩子执行器：把"记得去跑"变成"到点必跑"。
#
# 为什么需要：2026-11-21 落地的哨兵与公告板本体都在，但触发点靠文档提醒人去调；
# 同一类检查散落在 team/07-discipline.md 与 ops/*.md，没有任何统一入口。
# 代价实例：BCR 那次运行时重启后三个 pane 静默近两小时，没人"到点"去看一眼。
#
# 能力边界：只按配置**执行检查并记账**。不派活、不起 pane、不改判据、不自动修；
#   钩子**不得替代** review-gate.sh —— gate 必须在钩子之后独立跑一次（防用钩子把红变绿）。
#   condition 一律不交给 shell 求值（防注入），只支持白名单 `status=<状态词>` / `role=<角色>`。
#
# 用法：bash hook-run.sh <stage> [--root DIR] [--role ROLE] [--dry-run] [--verbose]
#   stage ∈ before_claim | before_done | before_merge | after_review
# 配置：<root>/.apdt/hooks.yml（不存在 ⇒ 视为未启用钩子，rc=0）
# 退出码：0=全通过或未配置；2=用法/配置错/越权脚本/未知条件；其它=必选钩子的退出码（透传）
set -u

STAGE=""; ROOT=""; ROLE=""; DRY=0; VERBOSE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2:-}"; shift 2 ;;
    --role) ROLE="${2:-}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    --verbose|-v) VERBOSE=1; shift ;;
    -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
    -*) echo "用法错：未知参数 $1" >&2; exit 2 ;;
    *) if [ -z "$STAGE" ]; then STAGE="$1"; else echo "用法错：多余参数 $1" >&2; exit 2; fi; shift ;;
  esac
done
case "$STAGE" in
  before_claim|before_done|before_merge|after_review) ;;
  '') echo "用法错：缺 <stage>" >&2; exit 2 ;;
  *) echo "用法错：未知 stage：$STAGE（允许 before_claim|before_done|before_merge|after_review）" >&2; exit 2 ;;
esac
# 权限归属：合流前钩子只允许 dm 触发（team.md 原则 4 最小写权）
if [ "$STAGE" = "before_merge" ] && [ -n "$ROLE" ] && [ "$ROLE" != "apdt-dm" ]; then
  echo "拒绝：before_merge 只允许 apdt-dm 触发（当前 role=$ROLE）" >&2
  exit 2
fi

SELF_DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
# shellcheck disable=SC1091
. "$SELF_DIR/lib-apdt.sh"
[ -n "$ROOT" ] || ROOT="$(apdt_root)"
[ -d "$ROOT" ] || { echo "用法错：--root 不是目录：$ROOT" >&2; exit 2; }
CFG="$ROOT/.apdt/hooks.yml"

if [ ! -f "$CFG" ]; then
  [ "$VERBOSE" = "1" ] && echo "ok  未配置钩子（$CFG 不存在）"
  exit 0
fi

# ---- 解析配置 → TSV（python，输出 name/script/optional/enabled/condition）----
PARSE_ERR=""
# 解释器解析：与 harness-matrix / checks 同一套规则（APDT_PYTHON 优先，否则挑一个带 PyYAML 的 python3）。
PY="${APDT_PYTHON:-}"
if [ -z "$PY" ] || ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
  for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY="$c"; break; fi
  done
fi
PY="${PY:-${APDT_PYTHON:-python3}}"
[ -n "${APDT_PYTHON:-}" ] && PY="$APDT_PYTHON"
# 解析错误的落点用 mktemp：写死 /tmp/.hookparse.err 在共享 /tmp 的机器上会撞权限
# （CI runner 与别人共用一个 /tmp 时：/tmp/.hookparse.err: 权限不够 → 钩子全 rc=2）。
ERRLOG="$(mktemp "${TMPDIR:-/tmp}/apdt-hookparse.XXXXXX" 2>/dev/null || echo "${TMPDIR:-/tmp}/apdt-hookparse.$$.err")"
trap 'rm -f "$ERRLOG"' EXIT
TSV="$(CFG="$CFG" STAGE="$STAGE" "$PY" - <<'PY' 2>"$ERRLOG"
import os,sys,yaml
cfg=os.environ['CFG']; stage=os.environ['STAGE']
try:
    d=yaml.safe_load(open(cfg,encoding='utf-8')) or {}
except Exception as e:
    print(f"ERR 配置 YAML 无法解析：{e}",file=sys.stderr); sys.exit(5)
hooks=(d.get('hooks') or {}).get(stage) or []
for h in hooks:
    if not isinstance(h,dict): continue
    name=str(h.get('name') or '')[:60]
    script=str(h.get('script') or '')
    opt='true' if h.get('optional') is True else 'false'
    en='false' if h.get('enabled') is False else 'true'
    cond=str(h.get('condition') or '')
    print('\t'.join([name,script,opt,en,cond]))
PY
)"; PRC=$?
if [ "$PRC" != "0" ]; then
  sed 's/^/  /' "$ERRLOG" 2>/dev/null | head -3 >&2
  exit 2
fi
[ -n "$TSV" ] || { [ "$VERBOSE" = "1" ] && echo "ok  stage=$STAGE 无钩子"; exit 0; }

# 已登记脚本白名单（只认仓内已登记，防越权执行）
CONTRACT="$SELF_DIR/../apdt_contract.yaml"
REGISTERED="$(CONTRACT="$CONTRACT" "$PY" - <<'PY' 2>/dev/null || true
import os,yaml
c=yaml.safe_load(open(os.environ['CONTRACT'],encoding='utf-8')) or {}
for k in ('core_scripts','optional_scripts'):
    for x in (c.get(k) or []): print(x)
PY
)"

cond_ok() { # $1=condition ；返回 0=可执行 1=应跳过 2=无法判定
  local c="$1" k v
  [ -z "$c" ] && return 0
  case "$c" in
    *=*) k="${c%%=*}"; v="${c#*=}" ;;
    *) return 2 ;;
  esac
  case "$k" in
    role) [ -n "$ROLE" ] || return 2; [ "$ROLE" = "$v" ] && return 0 || return 1 ;;
    status) return 2 ;;   # 本阶段拿不到票面状态 ⇒ 无法判定，交给调用方跳过并告警
    *) return 2 ;;
  esac
}

alerts=0; blocked=0
while IFS=$'\t' read -r name script optional enabled cond; do
  [ -n "$name" ] || continue
  if [ "$enabled" = "false" ]; then
    [ "$VERBOSE" = "1" ] && echo "skip $name（enabled: false）"
    continue
  fi
  cond_ok "$cond"; cr=$?
  if [ "$cr" = "1" ]; then [ "$VERBOSE" = "1" ] && echo "skip $name（condition 不满足：$cond）"; continue; fi
  if [ "$cr" = "2" ]; then
    echo "warn $name：condition 无法按白名单判定（'$cond'）⇒ 跳过，未静默" >&2
    continue
  fi
  case "$script" in
    /*) echo "拒绝 $name：script 必须是仓内相对路径（$script）" >&2; exit 2 ;;
    *..*) echo "拒绝 $name：script 不得含 ..（$script）" >&2; exit 2 ;;
  esac
  # 项目自带的钩子脚本（.apdt/hooks/ 下）视为已评审件，不要求技能仓登记；
  # 引用技能仓脚本则必须登记 —— 防越权执行仓外/未登记代码。
  case "$script" in
    .apdt/hooks/*) ;;
    *)
      case "$REGISTERED" in
        *"$(basename "$script")"*) ;;
        *) echo "拒绝 $name：script 未在契约登记（$script）" >&2; exit 2 ;;
      esac ;;
  esac
  f="$ROOT/$script"
  [ -f "$f" ] || f="$SELF_DIR/$(basename "$script")"   # 技能仓内未安装到项目根时兜底
  if [ ! -f "$f" ] || [ ! -x "$f" ]; then
    echo "拒绝 $name：script 不存在或不可执行（$script）" >&2; exit 2
  fi

  if [ "$DRY" = "1" ]; then echo "dry-run $name → $script"; continue; fi

  # 给钩子脚本的上下文（只读环境变量）：脚本自己据此拼参数，避免"钩子没法知道该传什么"
  # 而写成永远失败的可选钩子（2026-11-21 实跑暴露：示例里的 board-log 缺 --role，每轮留一条假 block）。
  out="$(APDT_HOOK_STAGE="$STAGE" APDT_HOOK_ROLE="${ROLE:-}" APDT_HOOK_ROOT="$ROOT" \
         APDT_HOOK_NAME="$name" bash "$f" 2>&1)"; rc=$?
  if [ "$rc" = "0" ]; then
    [ "$VERBOSE" = "1" ] && echo "ok   $name"
    continue
  fi
  tail5="$(printf '%s' "$out" | tail -5)"
  if [ "$optional" = "true" ]; then
    alerts=$((alerts + 1))
    echo "warn $name（可选钩子失败，继续）：hook=$name script=$script rc=$rc"
    printf '%s\n' "$tail5" | sed 's/^/     /'
    if [ -x "$SELF_DIR/board-append.sh" ]; then
      bash "$SELF_DIR/board-append.sh" --root "$ROOT" --role "${ROLE:-apdt-dir}" --type block \
        --summary "hook 失败（可选）：$name rc=$rc" --ref "$script" >/dev/null 2>&1 || true
    fi
  else
    blocked=$((blocked + 1))
    echo "HOOK BLOCK：$name 失败 ⇒ 阻断 $STAGE（hook=$name script=$script rc=$rc）" >&2
    printf '%s\n' "$tail5" | sed 's/^/     /' >&2
    exit "$rc"
  fi
done <<EOF
$TSV
EOF

[ "$VERBOSE" = "1" ] && echo "done stage=$STAGE 可选失败=$alerts 阻断=$blocked"
exit 0
