#!/usr/bin/env bash
# 收件方认领：把消息从 inbox/<role>/ 移到 inbox/<role>/.doing/（认领在前、读入在后）
# 用法：bash msg-take.sh <role> <file>        file 可为文件名或路径，取 basename
set -eu
ROLE="${1:?usage: msg-take.sh <role> <file>}"
FILE="${2:?missing file}"
# 角色白名单：apt-dir|apt-dm|apt-am|apt-tm，非法 exit 2（helper 无自己的 inbox，不作收件角色）
DIR="$(cd -P "$(dirname "$0")" && pwd -P)"; . "$DIR/lib-apt.sh"
apt_inbox_role_ok "$ROLE" || { echo "bad role: $ROLE (want $APT_INBOX_ROLES)" >&2; exit 2; }
# 收件箱定位到主工作树根
ROOT="$(apt_root)"
BOX="$(apt_inbox_dir "$ROOT" "$ROLE")"
NAME="$(basename "$FILE")"
SRC="$BOX/$NAME"
[ -f "$SRC" ] || { echo "not found: $SRC" >&2; exit 2; }
# 钩子：认领前（before_claim）。未配置 .apt/hooks.yml ⇒ rc=0，行为与旧版一致。
if [ -x "$DIR/hook-run.sh" ]; then
  bash "$DIR/hook-run.sh" before_claim --root "$ROOT" --role "$ROLE" || exit $?
fi
mkdir -p "$BOX/.doing"
[ -e "$BOX/.doing/$NAME" ] && { echo "already taken: $NAME" >&2; exit 3; }
mv "$SRC" "$BOX/.doing/$NAME"
echo "$BOX/.doing/$NAME"
