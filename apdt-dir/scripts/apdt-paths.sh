#!/usr/bin/env bash
# apdt-paths.sh —— 打印 apdt 的关键绝对路径（供角色 / 子代理在任意 CWD 解析）。
#
# 为什么需要（2026-11-17 修）：角色技能原先让子代理跑相对路径 `apdt-dir/scripts/*.sh`，
# 但 DE 的工作目录是 `<主工作树>/.worktrees/<ticket>` —— 独立 git checkout，里面没有
# apdt-dir/ ⇒ 开工第一条命令就「没有那个文件或目录」，随后按纪律回报「环境探测失败」。
# 本脚本把「主工作树根 / 脚本目录 / 技能目录」一次性解析出来，角色只按变量引用。
#
# 用法：
#   bash <脚本目录>/apdt-paths.sh            # 输出 KEY=VALUE 行
#   eval "$(bash <脚本目录>/apdt-paths.sh)"  # 导出为 shell 变量
#
# 输出：
#   APDT_ROOT=<主工作树根绝对路径>
#   APDT_SCRIPTS=<apdt 脚本目录绝对路径>
#   APDT_SKILLS=<apdt 技能目录绝对路径（apdt-dir/ 的上一级，含各角色目录）>
#
# 退出码：0=全部解析成功；2=脚本目录找不到（调用方应报告派发者，不猜默认值）。
set -eu

DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
. "$DIR/lib-apdt.sh"

ROOT="$(apdt_root)"
SCRIPTS="$(apdt_scripts_dir)"
[ -d "$SCRIPTS" ] || { echo "apdt-paths: 找不到 apdt 脚本目录" >&2; exit 2; }

# 技能目录：向上找第一个含「兄弟角色目录」的祖先（技能仓本体 = 仓根；
# 安装后的项目里角色落在各 harness 的技能目录，仓根下没有 apdt-de/ ⇒ 留空）。
SKILLS=""
probe="$SCRIPTS"
while [ "$probe" != "/" ] && [ -n "$probe" ]; do
  if [ -f "$probe/apdt-de/SKILL.md" ]; then SKILLS="$probe"; break; fi
  probe="$(dirname "$probe")"
done

printf 'APDT_ROOT=%s\n' "$ROOT"
printf 'APDT_SCRIPTS=%s\n' "$SCRIPTS"
[ -n "$SKILLS" ] && printf 'APDT_SKILLS=%s\n' "$SKILLS"
exit 0
