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
# 留档必须是「真落地且完整」（2026-12-07 加）：
#   早先只判断提交说明里出现过 `evals/results/` 这个字符串 —— 空门给绿的变体：路径写成什么样都算，
#   指向的文件不存在也算，指向**不完整**的留档（有用例 SKIP、红线根本没测到）也算。实测 C5
#   `dir_blocks_unapproved_spec` 自 2026-12-06 起连续三次因 harness 超时被 SKIP，留档仍被当合格证据。
#   现在要求：该路径在仓里真实存在，且文件名不以 `-incomplete.md` 结尾（脚本 --record 有 SKIP 时
#   自动加这个后缀 —— 只看后缀不看正文，因为脚本是唯一写者、后缀机械可判，正文措辞会漂）。
#   不满足 → 该提交照旧计入 missing，处置提示里给出两条路：跑到 skip=0，或 A11-COVERED 显式承担。
#
# 承担机制（2026-12-06 加）：不改写别人已 push 的历史。
#   若某提交自身说明缺留档，但**它之后的某个提交**在说明里同时写了 `evals/results/` 路径与
#   `A11-COVERED: <被覆盖的 short/full sha>`，则该提交视为已被覆盖，不再计入 missing。
#   为什么需要这条路：留档是「改完之后才能跑」的动作，同一轮里常由后一个提交承担；
#   而改写已 push 的历史（amend / rebase）会破坏对家已经引用过的 SHA。
#   为什么不是「一律放行」：承担提交必须**显式点名**被覆盖的 sha，并自带留档路径 ——
#   有了名字就有了可追溯的责任主体，比 amend 更好审计。
#   承担通道不因「留档必须完整」而收紧（2026-12-07）：环境长期跑不通时（例：原生 subagent
#   通道不可用），必须留一条人工明示的口子，否则改角色 SKILL.md 的提交会被永久堵死。
#   ——即：留档引用要真实完整，人工承担只要写明 sha 即可。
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

# 2026-12-16 再瘦身（第二轮）：全历史只起一次 git log 取 (sha, short, subject, body)，
# 相关提交集合用 path/-G 范围查询一次拿齐（原先每个提交 2 次 git show + 1 次 git log -1，
# 实测 166 个提交 ≈ 506 次 git 子进程、1.9s）。记录以 NUL 分隔、字段以 \x1f 分隔
# （正文可含换行，不能用行分隔）。
declare -A SHORT_OF_ARR=() SUBJ_OF_ARR=() MSG_OF_ARR=()
SHAS=""
while IFS= read -r -d '' _rec; do
  _rec="${_rec%$'\n'}"
  [ -n "$_rec" ] || continue
  _sha="${_rec%%$'\x1f'*}"; _rest="${_rec#*$'\x1f'}"
  _short="${_rest%%$'\x1f'*}"; _rest="${_rest#*$'\x1f'}"
  _subj="${_rest%%$'\x1f'*}"; _rest="${_rest#*$'\x1f'}"
  _body="$_rest"
  [ -n "$_sha" ] || continue
  SHAS="${SHAS}${SHAS:+$'\n'}${_sha}"
  SHORT_OF_ARR["$_sha"]="$_short"
  SUBJ_OF_ARR["$_sha"]="$_subj"
  MSG_OF_ARR["$_sha"]="$_body"
done < <(git log -z --format='%H%x1f%h%x1f%s%x1f%b' "$INTRO"..HEAD)
# 说明里带 evals/results/ 路径的提交，收集其 A11-COVERED 声明的 sha 列表（不逐提交起 git）。
covered="$(while IFS= read -r sha; do
  [ -n "$sha" ] || continue
  msg="${MSG_OF_ARR[$sha]:-}"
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
done <<< "$SHAS" | sed '/^$/d')"

# 从提交说明里抽出留档路径（只看 evals/results/ 下的 .md；去重）。
record_paths() { # record_paths <msg>
  printf '%s\n' "$1" | grep -oE 'evals/results/[A-Za-z0-9._/-]+\.md' | sort -u || true
}

# 说明里的留档引用是否「真落地且完整」：路径存在、且不是 -incomplete 留档。
# 只看文件名后缀、不看正文：后缀由 run-behavior-evals.sh 的 --record 生成，机械可判；
# 正文里「结论：不完整」的同义写法太多，grep 中文措辞不可靠，改了措辞门就漏。
has_complete_record() { # has_complete_record <msg>
  local p
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    case "$p" in *-incomplete.md) continue ;; esac
    [ -f "$ROOT/$p" ] && return 0
  done < <(record_paths "$1")
  return 1
}

is_covered() {
  # 精确匹配 short sha（≥7 位）或 full sha；避免前缀误命中。
  _sha="$1"
  _short="${SHORT_OF_ARR[$_sha]:-}"
  printf '%s\n' "$covered" | while IFS= read -r c; do
    [ -n "$c" ] || continue
    if [ "$c" = "$_sha" ] || [ "$c" = "$_short" ]; then echo hit; break; fi
    # full sha 允许由短 sha 前置匹配（c 是短前缀且长度 ≥7）
    case "$_sha" in
      "$c"*) [ "${#c}" -ge 7 ] && { echo hit; break; } ;;
    esac
  done | grep -q hit
}

# 逐提交检查：只有改了角色 SKILL.md 或改了契约 role_permissions 段的提交才需要留档。
# 两个集合各用一次范围查询（与旧逐提交 git show -G 同判据；实测提交集合完全一致）。
declare -A CAND=()
while IFS= read -r _s; do [ -n "$_s" ] && CAND["$_s"]=1; done \
  < <(git log --format=%H "$INTRO"..HEAD -- 'apt-*/SKILL.md')
while IFS= read -r _s; do [ -n "$_s" ] && CAND["$_s"]=1; done \
  < <(git log -G'role_permissions' --format=%H "$INTRO"..HEAD -- apt-dir/apt_contract.yaml)

# 逐提交检查：改动相关文件 && 提交说明缺 evals/results/ && 未被后续提交点名承担 ⇒ FAIL。
missing=""
while IFS= read -r sha; do
  [ -n "$sha" ] || continue
  [ -n "${CAND[$sha]:-}" ] || continue
  msg="${MSG_OF_ARR[$sha]:-}"
  # 留档引用必须真落地且完整（-incomplete 不算）。写成什么样的路径都算数，才算旧口径的病。
  has_complete_record "$msg" && continue
  # 自身没写留档，但被后续提交显式点名承担 ⇒ 放过（不改写已 push 历史）。
  if is_covered "$sha"; then
    continue
  fi
  short="${SHORT_OF_ARR[$sha]:-}"
  subj="${SUBJ_OF_ARR[$sha]:-}"
  why="无留档引用"
  if [ -n "$(record_paths "$msg")" ]; then
    why="引用的留档不存在或不完整（-incomplete）"
  fi
  missing="${missing}${short} ${subj}（${why}）"$'\n'
done <<< "$SHAS"

if [ -n "$missing" ]; then
  bad "A11 行为评测留档：以下提交改了契约 role_permissions 或角色 SKILL.md，但没有可用留档（缺引用 / 文件不存在 / 只有 -incomplete 不完整留档）"
  printf '%s' "$missing" >&2
  echo "   处置：补跑 bash scripts/run-behavior-evals.sh --record（须 skip=0，rc=3 即未跑完）并把结果路径写进提交说明；" >&2
  echo "         已 push 的历史不要改写 —— 在后续提交里写 evals/results/ 路径 + 'A11-COVERED: <sha>'" >&2
  exit 1
fi
_cn=0
[ -n "$covered" ] && _cn="$(printf '%s\n' "$covered" | sed '/^$/d' | wc -l | tr -d ' ')"
ok "A11 行为评测留档：$INTRO..HEAD 内相关提交均已留档（承担声明 $_cn 条）"
exit 0
