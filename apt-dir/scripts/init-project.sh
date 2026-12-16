#!/usr/bin/env bash
# 初始化被服务项目：技能落点 + 核心产物目录 + 可选收件箱，并跑一次机检（幂等）
# 用法：bash init-project.sh [项目根目录] [--no-check] [--skip-skills] [--with-comms]
# 2026-12-16 瘦身：收件箱/locks 是可选运行适配器，默认不建；需要时显式 --with-comms。
set -eu
ROOT=""; CHECK=1; INSTALL=1; COMMS=0
for a in "$@"; do
  case "$a" in
    --no-check) CHECK=0 ;;
    --skip-skills) INSTALL=0; CHECK=0 ;;
    --with-comms) COMMS=1 ;;
    -*) echo "unknown option: $a" >&2; exit 2 ;;
    *) ROOT="$a" ;;
  esac
done
[ -n "$ROOT" ] || ROOT="$PWD"
mkdir -p "$ROOT"
ROOT="$(cd -P "$ROOT" && pwd -P)"
SCRIPT_DIR="$(cd -P "$(dirname "$0")" && pwd -P)"

# 2026-12-16 瘦身：只建当前在用的产物目录（去掉已退役的 prd/changes/human-*）。
mkdir -p "$ROOT"/docs/{pd/{acceptance,spec},dev/{tickets,evidence,reviews},test/{plan,report},analysisDpt,handoff}
if [ "$COMMS" = 1 ]; then
  mkdir -p "$ROOT"/locks
  # 收件箱：前缀走契约 naming.role_prefix，不在这里写死（改名后新建项目要跟新前缀走）
  INBOX_PREFIX="$(awk '/^naming:/ { f=1; next } f && /^[a-zA-Z_]+:/ { f=0 } f && /^  role_prefix:/ { print $2 }' \
    "$SCRIPT_DIR/../apt_contract.yaml" 2>/dev/null || true)"
  [ -n "$INBOX_PREFIX" ] || INBOX_PREFIX="apt-"
  # 收件箱只给常驻角色 dir/dm/am/tm；TE 仍是子代理，不建收件箱。
  mkdir -p "$ROOT"/inbox/${INBOX_PREFIX}{dir,dm,am,tm}
fi

# 装到项目自己的技能目录；--skip-skills 只建目录，供随后显式选择其它 profile。
if [ "$INSTALL" = 1 ]; then
  bash "$SCRIPT_DIR/install-skills.sh" "$ROOT" --no-artifact-check >/dev/null
fi

# 追加前补齐行尾换行（2026-11-20 修）：目标仓 .gitignore 末尾没有换行时，`echo >>` 会把
# 新规则粘到最后一行上 —— 实测 `node_modules` + `inbox/*/` ⇒ `node_modulesinbox/*/`，
# 两条规则一起失效，且后续每条追加都跟着错位。
ensure_trailing_newline() {
  local f="$1"
  [ -s "$f" ] || return 0
  [ -n "$(tail -c 1 "$f" 2>/dev/null)" ] && printf '\n' >> "$f"
  return 0
}

# __pycache__/ 与 *.pyc：2026-11-05 实测——子代理的 python 探针会在目标项目留下 .pyc（不在交付物内）
for line in 'inbox/*/' 'locks/' '.codebuddy/' '.agents/skills/' '.claude/skills/' '.opencode/skills/' '__pycache__/' '*.pyc' 'artifacts/test/'; do
  if ! grep -qxF "$line" "$ROOT/.gitignore" 2>/dev/null; then
    ensure_trailing_newline "$ROOT/.gitignore"
    printf '%s\n' "$line" >> "$ROOT/.gitignore"
  fi
done

echo "initialized: $ROOT"
if [ "$CHECK" = 1 ]; then
  APT_SKILLS_DIR="$ROOT/.agents/skills" bash "$SCRIPT_DIR/check-apt.sh" "$ROOT"
else
  echo "skip check（--no-check 或 --skip-skills；若随后安装或换档技能，请另跑 check-apt）"
fi
