#!/usr/bin/env bash
# monitor-install.sh —— 挂上哨兵的定时任务（每 N 分钟一次，默认 3）。
#
# 语义：幂等。已存在同项目条目时先删后加，**不动** crontab 里别人的行。
# 能力边界：只增删本项目的 crontab 行。不碰 systemd timer、不碰别项目行；crontab 不可写时 rc=4。
# 用法：bash monitor-install.sh [--root DIR] [--every MIN] [--dry-run]
# 退出码：0=已挂上；2=用法错；4=crontab 写入被拒
set -u

ROOT=""
EVERY=3
DRY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2:-}"; shift 2 ;;
    --every) EVERY="${2:-3}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "用法错：未知参数 $1" >&2; exit 2 ;;
  esac
done

case "$EVERY" in ''|*[!0-9]*) echo "用法错：--every 须为正整数" >&2; exit 2 ;; esac
[ "$EVERY" -ge 1 ] || { echo "用法错：--every 须 ≥1" >&2; exit 2; }

SELF_DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
if [ -z "$ROOT" ]; then
  # shellcheck disable=SC1091
  . "$SELF_DIR/lib-apdt.sh"
  ROOT="$(apdt_root)"
fi
[ -d "$ROOT" ] || { echo "用法错：--root 不是目录：$ROOT" >&2; exit 2; }
ROOT="$(cd -P "$ROOT" && pwd -P)"
TAG="# apdt-monitor:$ROOT"

mkdir -p "$ROOT/monitor"
LINE="*/$EVERY * * * * bash $SELF_DIR/monitor-tick.sh --root $ROOT >> $ROOT/monitor/cron.log 2>&1 $TAG"

if [ "$DRY" = "1" ]; then
  echo "dry-run：将写入"
  echo "$LINE"
  exit 0
fi

cur="$(crontab -l 2>/dev/null || true)"
new="$(printf '%s\n' "$cur" | grep -vF "$TAG" || true)"
new="$(printf '%s\n%s\n' "$new" "$LINE" | sed '/^$/d')"

if printf '%s\n' "$new" | crontab - 2>/dev/null; then
  echo "已挂上哨兵任务（每 $EVERY 分钟，$ROOT）"
  exit 0
fi
echo "挂载失败：crontab 写入被拒" >&2
exit 4
