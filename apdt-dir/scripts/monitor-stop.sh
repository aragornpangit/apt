#!/usr/bin/env bash
# monitor-stop.sh —— 撤掉哨兵的定时任务（吸收 agy /swarm 的「任务结束自动撤」）。
#
# 语义：**只删除本项目的哨兵行**，不动 crontab 里任何别人的条目。
# 幂等：没有该条目时正常退出 0（便于收口脚本无脑调用）。
#
# 能力边界：只删本项目的 crontab 行，幂等；不会回收已产生的 monitor/*.log 与 state。
# 用法：bash monitor-stop.sh [--root DIR] [--dry-run]
# 退出码：0=已无哨兵任务（或成功移除）；2=用法错；4=找到了条目但移除失败
set -u

ROOT=""
DRY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2:-}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "用法错：未知参数 $1" >&2; exit 2 ;;
  esac
done

if [ -z "$ROOT" ]; then
  SELF_DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
  # shellcheck disable=SC1091
  . "$SELF_DIR/lib-apdt.sh"
  ROOT="$(apdt_root)"
fi
[ -d "$ROOT" ] || { echo "用法错：--root 不是目录：$ROOT" >&2; exit 2; }
ROOT="$(cd -P "$ROOT" && pwd -P)"
TAG="# apdt-monitor:$ROOT"

cur="$(crontab -l 2>/dev/null || true)"
case "$cur" in
  *"$TAG"*) ;;
  *) echo "无哨兵任务（$ROOT）"; exit 0 ;;
esac

new="$(printf '%s\n' "$cur" | grep -vF "$TAG" || true)"
if [ "$DRY" = "1" ]; then
  echo "dry-run：将移除以下行"
  printf '%s\n' "$cur" | grep -F "$TAG"
  exit 0
fi

if printf '%s\n' "$new" | crontab - 2>/dev/null; then
  echo "已移除哨兵任务（$ROOT）"
  exit 0
fi
echo "移除失败：crontab 写入被拒" >&2
exit 4
