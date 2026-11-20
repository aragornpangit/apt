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

if [ "$UNINSTALL" = 1 ]; then
  if [ "$DRY" = 1 ]; then echo "+ git -C $ROOT config --unset core.hooksPath"; else
    git -C "$ROOT" config --unset core.hooksPath 2>/dev/null || true
    echo "已卸载（$ROOT 的 core.hooksPath 清除；回退到 .git/hooks）"
  fi
  exit 0
fi

if [ "$DRY" = 1 ]; then echo "+ git -C $ROOT config core.hooksPath apdt-dir/hooks"; exit 0; fi
git -C "$ROOT" config core.hooksPath apdt-dir/hooks
echo "已启用 apdt hooks：$ROOT 的 core.hooksPath=apdt-dir/hooks（pre-commit 防内网地址 / 凭证 / .env）"
