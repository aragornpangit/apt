#!/usr/bin/env bash
# install-git-hooks.sh —— 安装 apdt 的 git hooks（工程卫生 §6：防内网地址 / 凭证入库）
#
# 做法：把 core.hooksPath 指向 <目标仓>/apdt-dir/hooks（受版本控制、随技能分发），
# 不依赖 .git/hooks 的本地副本。
#
# 用法：bash apdt-dir/scripts/install-git-hooks.sh [--root <目标仓>] [--uninstall] [--dry-run]
#
# --root 缺省 $PWD，必须指向被服务项目。软链安装（默认）时脚本目录会被 cd -P 解析回
# 技能仓，用脚本位置推断仓根会把 hooks 装进技能仓而不是目标仓（2026-11-20 修）。
set -eu
ROOT="$PWD"; DRY=0; UNINSTALL=0
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2:?missing dir}"; shift ;;
    --dry-run) DRY=1 ;;
    --uninstall) UNINSTALL=1 ;;
    *) echo "unknown arg: $1（只认 --root、--uninstall、--dry-run）" >&2; exit 2 ;;
  esac
  shift
done

ROOT="$(cd -P "$ROOT" 2>/dev/null && pwd -P)" || { echo "install-git-hooks: 目录不存在：$ROOT" >&2; exit 2; }
git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1 \
  || { echo "install-git-hooks: 不是 git 仓库：$ROOT" >&2; exit 2; }
HOOKS="$ROOT/apdt-dir/hooks"
[ -d "$HOOKS" ] || { echo "install-git-hooks: 缺 $HOOKS（先安装 apdt 技能）" >&2; exit 2; }
chmod +x "$HOOKS"/* 2>/dev/null || true

# core.hooksPath 是「整目录替换」：直接写会把目标仓已有的 husky / commit-msg / pre-push
# 一起顶掉（2026-11-20 修）。因此覆盖前把原值存进 apdt.hooksPathBackup，--uninstall 时恢复。
BACKUP_KEY="apdt.hooksPathBackup"
OURS="apdt-dir/hooks"
CURRENT="$(git -C "$ROOT" config --local --get core.hooksPath 2>/dev/null || true)"
BACKUP="$(git -C "$ROOT" config --local --get "$BACKUP_KEY" 2>/dev/null || true)"

if [ "$UNINSTALL" = 1 ]; then
  if [ -n "$BACKUP" ]; then
    if [ "$DRY" = 1 ]; then
      echo "+ git -C $ROOT config core.hooksPath $BACKUP（恢复安装前原值）"
      echo "+ git -C $ROOT config --unset $BACKUP_KEY"
    else
      git -C "$ROOT" config --local core.hooksPath "$BACKUP"
      git -C "$ROOT" config --local --unset "$BACKUP_KEY" 2>/dev/null || true
      echo "已卸载（$ROOT 的 core.hooksPath 恢复为 $BACKUP）"
    fi
  elif [ "$DRY" = 1 ]; then
    echo "+ git -C $ROOT config --unset core.hooksPath"
  else
    git -C "$ROOT" config --local --unset core.hooksPath 2>/dev/null || true
    echo "已卸载（$ROOT 的 core.hooksPath 清除；回退到 .git/hooks）"
  fi
  exit 0
fi

if [ "$CURRENT" = "$OURS" ]; then
  echo "已启用（幂等）：$ROOT 的 core.hooksPath=$OURS"
  exit 0
fi
if [ -n "$CURRENT" ]; then
  echo "WARN: 覆盖目标仓已有的 core.hooksPath=$CURRENT（原值存入 $BACKUP_KEY，--uninstall 时恢复）" >&2
  [ "$DRY" = 1 ] || git -C "$ROOT" config --local "$BACKUP_KEY" "$CURRENT"
fi
# hooksPath 生效后 .git/hooks 不再被执行 —— 只告警，不擅自迁移别人的 hook。
HOOKS_DIR="$(git -C "$ROOT" rev-parse --path-format=absolute --git-path hooks 2>/dev/null || true)"
[ -n "$HOOKS_DIR" ] || HOOKS_DIR="$ROOT/.git/hooks"
REAL_HOOKS="$(find "$HOOKS_DIR" -maxdepth 1 -type f ! -name '*.sample' 2>/dev/null | head -3 || true)"
if [ -n "$REAL_HOOKS" ]; then
  echo "WARN: 目标仓 .git/hooks 下有既有 hook，启用后不再运行：$(printf '%s ' $REAL_HOOKS)" >&2
fi

if [ "$DRY" = 1 ]; then echo "+ git -C $ROOT config core.hooksPath $OURS"; exit 0; fi
git -C "$ROOT" config --local core.hooksPath "$OURS"
echo "已启用 apdt hooks：$ROOT 的 core.hooksPath=$OURS（pre-commit 防内网地址 / 凭证 / .env）"
