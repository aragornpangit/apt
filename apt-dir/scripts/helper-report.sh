#!/usr/bin/env bash
# helper-report.sh —— helper 分身向主体单向汇报（补全 helper 机制的回报通道）
#
# 背景：helper 是本体纯分身，成果「单向汇报给主体」（写 inbox/<主体>/，方向 {角色}-helper2{角色}-）。
# 此前只有契约文字、没有执行脚本 —— helper 干完活无从回报，close-helper.sh 的方向过滤永远查不到
# 消息，回收门槛形同虚设（详见 ops/helper.md）。本脚本补上这条通道。
#
# 用法：bash helper-report.sh <主体角色> <正文文件> [--dry-run]
#   <主体角色> ∈ apt-dir | apt-dm | apt-am（helper 的创建者）
#   <正文文件>  自包含的回报正文（结论 / 逐条判据读数 / 一 手出处 / 未决项）
#   无需传「发送方」—— helper 身份由 HERDR_PANE_ID 的 label（{角色}-helper）推导；
#   非 helper pane 调用会被拒绝（只有 helper 走这条单向通道）。
#
# 落点：inbox/<主体>/{seq}-{角色}-helper2{主体}-{slug}-{YYMMDD}T{HHMM}.md
#   方向码固定 {角色}-helper2{角色}（发送方主体 == 收件方，因为是「分身 → 本体」）。
# 本脚本**不发门铃**：helper 不走门铃互通、也不接受回程输入；主体靠收工扫收件箱发现回报。
set -eu

ROLE="${1:?usage: helper-report.sh <apt-dir|apt-dm|apt-am> <body-file> [--dry-run]}"
BODY="${2:?usage: helper-report.sh <apt-dir|apt-dm|apt-am> <body-file> [--dry-run]}"
DRY=0; [ "${3:-}" = "--dry-run" ] && DRY=1
DIR="$(cd -P "$(dirname "$0")" && pwd -P)"; . "$DIR/lib-apt.sh"
apt_inbox_role_ok "$ROLE" || { echo "bad role: $ROLE (want $APT_INBOX_ROLES)" >&2; exit 2; }
[ -f "$BODY" ] || { echo "正文文件不存在：$BODY" >&2; exit 2; }
[ -s "$BODY" ] || { echo "正文文件为空：$BODY" >&2; exit 2; }


# 发送方身份（F6-1 修正 2026-12-07）：规范身份必须是 ${ROLE}-helper。
# 显示名（paneTitle / 注册表 title 列）可能是「派生者 pane 名-helper」（如 dm-bcr-helper），
# **不能当身份** —— 否则 F6 落地后 helper 回报 rc=2「派得出、收不回」。
#   $APT_HELPER_ROLE 是自测逃生舱（传规范角色，无 herdr 环境时模拟 helper 身份）。
# orca 侧：按 handle 命中注册表 ⇒ 认 role 列（规范身份），title 列仅作显示；
#   注册表完全缺失才回落 paneTitle，并剥掉 "-helper" 后缀还原规范身份；还原不出即拒。
IDENTITY=""
if [ -n "${APT_HELPER_ROLE:-}" ]; then
  IDENTITY="${APT_HELPER_ROLE}-helper"
else
  PLATFORM="$(bash "$APT_SCRIPTS_DIR_REAL/runtime-detect.sh" 2>/dev/null || true)"
  case "$PLATFORM" in
    orca)
      IDENTITY="$(REG="$(apt_root)/.apt/panes.tsv" HANDLE="${ORCA_TERMINAL_HANDLE:-}" python3 -c '
import os
reg, h = os.environ["REG"], os.environ.get("HANDLE", "")
try:
    rows = [l.rstrip("\n").split("\t") for l in open(reg, encoding="utf-8")]
except OSError:
    rows = []
hit = [r for r in rows if h and len(r) > 2 and r[2] == h]
# 只认 role 列（col 0=规范身份）；title 列（col 4）是显示名，绝不当身份。
print(hit[-1][0] if hit else "")' 2>/dev/null || true)"
      if [ -z "$IDENTITY" ]; then
        PT="${ORCA_PANE_TITLE:-}"
        base="${PT%-helper}"          # dm-bcr-helper → dm-bcr；apt-dm-helper → apt-dm
        case "$base" in
          apt-dir|apt-dm|apt-am) IDENTITY="${base}-helper" ;;
          *) IDENTITY="" ;;           # 显示名还原不出规范身份 ⇒ 拒绝（不猜）
        esac
      fi
      ;;
    *)
      R="$(apt_role "" 2>/dev/null || true)"   # 空参数 ⇒ 从 $HERDR_PANE_ID / $APT_PANE_ROLE 解析
      case "$R" in
        *-helper) IDENTITY="$R" ;;
        "")       IDENTITY="" ;;
        *)        IDENTITY="${R}-helper" ;;
      esac
      ;;
  esac
fi
if [ "$IDENTITY" != "${ROLE}-helper" ]; then
  echo "拒绝：本脚本只由 ${ROLE}-helper 分身调用（当前规范身份='${IDENTITY:-空}'；显示名不当身份）" >&2
  exit 2
fi

root="$(apt_root)"
inbox="$(apt_inbox_dir "$root" "$ROLE")"
[ "$DRY" = 1 ] || mkdir -p "$inbox" "$inbox/.doing"

# 取号：max(扫描 inbox 含 .doing 的最大号, .seq 高水位) + 1（与 send-msg.sh 同口径）
seq_file="$inbox/.seq"
cur="$(cat "$seq_file" 2>/dev/null || echo 0)"
case "$cur" in ''|*[!0-9]*) cur=0 ;; esac
max=0
for f in "$inbox"/*.md "$inbox/.doing"/*.md; do
  [ -e "$f" ] || continue
  n="$(basename "$f" | sed -n 's/^\([0-9]\{1,\}\)-.*/\1/p')"
  [ -n "$n" ] || continue
  n=$((10#$n))
  [ "$n" -gt "$max" ] && max="$n"
done
[ "$cur" -gt "$max" ] && max=$cur
seq_num=$((max + 1))
seq3="$(printf '%03d' "$seq_num")"

now="$(date +%y%m%d%H%M)"
slug="$(basename "$BODY" .md | tr -c 'a-z0-9-' '-' | sed 's/-\{2,\}/-/g; s/^-//; s/-$//' | cut -c1-40)"
[ -n "$slug" ] || slug="helper-report"
name="${seq3}-${ROLE}-helper2${ROLE}-${slug}-${now}.md"

if [ "$DRY" = 1 ]; then
  echo "+ cp $BODY $inbox/$name"; echo "+ printf '%d\\n' $seq_num > $seq_file"; exit 0
fi
cp "$BODY" "$inbox/$name"
printf '%d\n' "$seq_num" > "$seq_file.tmp" && mv "$seq_file.tmp" "$seq_file"
echo "reported $name（${ROLE}-helper → ${ROLE}；无门铃，主体扫收件箱收取）"
