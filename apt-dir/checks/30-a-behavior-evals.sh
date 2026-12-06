#!/usr/bin/env bash
# A11 —— 行为红线评测留档纪律（evals/README.md §第 2 层 A 类「不进 CI 的补偿纪律」）。
#
# 为什么要有这道门：契约 role_permissions 发生增删改、或任一角色 SKILL.md 被改时，
# evals/README.md 硬要求「合入前跑一次 run-behavior-evals.sh --record 并把结果路径写进
# 提交说明」。此前这只是散文纪律 —— 实测近 15 个提交里 4 个涉及契约/SKILL 却无留档，
# evals/results/ 只有一份 2026-11-23 的记录。散文纪律不进门 = 没有纪律。
#
# 判据（只对「本门引入之后」的提交生效，不追历史欠账）：
#   遍历 <门引入 commit>..HEAD 的每个提交：
#     - 若该提交改了 apt-dir/apt_contract.yaml 的 role_permissions 段，或改了任一 apt-*/SKILL.md，
#       则提交说明必须含 `evals/results/` 路径（留档引用）；
#     - 缺失 → FAIL，逐条点名 short sha + subject，便于补跑 --record 后 amend。
#   门引入点用 git 自动找（--diff-filter=A -- <本门文件>），不需要契约里写一个会过期的 sha。
#
# 承担机制（2026-12-06 加）：不改写别人已 push 的历史。
#   若某提交自身说明缺留档，但**它之后的某个提交**在说明里同时写了 `evals/results/` 路径与
#   `A11-COVERED: <被覆盖的 short/full sha>`，则该提交视为已被覆盖，不再计入 missing。
#   为什么需要这条路：留档是「改完之后才能跑」的动作，同一轮里常由后一个提交承担；
#   而改写已 push 的历史（amend / rebase）会破坏对家已经引用过的 SHA。
#   为什么不是「一律放行」：承担提交必须**显式点名**被覆盖的 sha，并自带留档路径 ——
#   有了名字就有了可追溯的责任主体，比 amend 更好审计。
#
# 边界：无 .git（安装副本 / 非维护仓）→ SKIP rc=0。评测留档是维护仓纪律，不随技能安装。
# 退出码：0=PASS/SKIP；1=FAIL；2=用法错；3=缺依赖。
set -u
. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"

[ "$REPO_MODE" = 1 ] || { ok "A11 行为评测留档：非维护仓（安装副本），SKIP"; exit 0; }
command -v git >/dev/null 2>&1 || { bad "A11 缺 git，无法核查提交留档"; exit 3; }
cd "$ROOT" || exit 2
git rev-parse --git-dir >/dev/null 2>&1 || { ok "A11 行为评测留档：无 .git，SKIP"; exit 0; }

SELF="apt-dir/checks/30-a-behavior-evals.sh"
INTRO="$(git log --diff-filter=A --format=%H -- "$SELF" 2>/dev/null | head -n1)"
if [ -z "$INTRO" ]; then
  # 门文件尚未被跟踪（刚新建、还没 commit）：没有可检查的历史，SKIP。
  ok "A11 行为评测留档：门自身尚未入库，SKIP"
  exit 0
fi

# 先把「承担提交」收集成一张表：说明里既有 evals/results/ 路径，又有 A11-COVERED: <sha...>。
# 一行可点名多个 sha（空格或逗号分隔），也允许一个提交写多行 A11-COVERED。
covered=""
while IFS= read -r sha; do
  [ -n "$sha" ] || continue
  msg="$(git log -1 --format=%B "$sha")"
  case "$msg" in
    *evals/results/*) ;;
    *) continue ;;
  esac
  # 容错（2026-12-06 实测踩到）：标记常写在缩进的项目符号里，且 sha 后面紧跟中文解释
  # （`A11-COVERED: f5c9059（另一会话的提交…`）。所以 ① 允许行首空白
  # ② 只从该行里挑出 7–40 位十六进制串，其余文字一律不参与匹配。
  printf '%s\n' "$msg" \
    | sed -n 's/^[[:space:]]*A11-COVERED:[[:space:]]*//p' \
    | grep -oE '[0-9a-f]{7,40}' || true
done < <(git log --format=%H "$INTRO"..HEAD) > /tmp/.a11-covered.$$ 2>/dev/null || true
covered="$(cat /tmp/.a11-covered.$$ 2>/dev/null || true)"
rm -f /tmp/.a11-covered.$$

is_covered() {
  # 精确匹配 short sha（≥7 位）或 full sha；避免前缀误命中。
  _sha="$1"
  _short="$(git rev-parse --short "$_sha")"
  printf '%s\n' "$covered" | while IFS= read -r c; do
    [ -n "$c" ] || continue
    if [ "$c" = "$_sha" ] || [ "$c" = "$_short" ]; then echo hit; break; fi
    # full sha 允许由短 sha 前置匹配（c 是短前缀且长度 ≥7）
    case "$_sha" in
      "$c"*) [ "${#c}" -ge 7 ] && { echo hit; break; } ;;
    esac
  done | grep -q hit
}

# 逐提交检查：改动相关文件 && 提交说明缺 evals/results/ && 未被后续提交点名承担 ⇒ FAIL。
# -G'role_permissions' 只看 diff 中真正出现该键的提交（不是整文件包含），避免误报。
missing=""
while IFS= read -r sha; do
  [ -n "$sha" ] || continue
  touched="$(git show --format= --name-only "$sha" -- 'apt-*/SKILL.md')"
  rp="$(git show --format= -G'role_permissions' --name-only "$sha" -- apt-dir/apt_contract.yaml)"
  if [ -z "$touched" ] && [ -z "$rp" ]; then
    continue
  fi
  msg="$(git log -1 --format=%B "$sha")"
  case "$msg" in
    *evals/results/*) continue ;;
  esac
  # 自身没写留档，但被后续提交显式点名承担 ⇒ 放过（不改写已 push 历史）。
  if is_covered "$sha"; then
    continue
  fi
  short="$(git rev-parse --short "$sha")"
  subj="$(git log -1 --format=%s "$sha")"
  missing="${missing}${short} ${subj}"$'\n'
done < <(git log --format=%H "$INTRO"..HEAD)

if [ -n "$missing" ]; then
  bad "A11 行为评测留档：以下提交改了契约 role_permissions 或角色 SKILL.md，但提交说明未含 evals/results/ 路径"
  printf '%s' "$missing" >&2
  echo "   处置：补跑 bash scripts/run-behavior-evals.sh --record 并把结果路径写进提交说明；" >&2
  echo "         已 push 的历史不要改写 —— 在后续提交里写 evals/results/ 路径 + 'A11-COVERED: <sha>'" >&2
  exit 1
fi
_cn=0
[ -n "$covered" ] && _cn="$(printf '%s\n' "$covered" | sed '/^$/d' | wc -l | tr -d ' ')"
ok "A11 行为评测留档：$INTRO..HEAD 内相关提交均已留档（承担声明 $_cn 条）"
exit 0
