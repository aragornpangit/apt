#!/usr/bin/env bash
# gitlab-issue.sh —— 把 docs/dev/tickets/ 里的票同步成 GitLab issue，并刷新状态。
#
# 为什么要有这个脚本：2026-11-26 用户裁定工作流里「票要成为 GitLab issue（含问题描述、
# 用户故事、解决方案、ADR、验收判据），合流后 DM 刷新 issue 状态」。此前全仓没有任何
# GitLab API 调用点，DM 每次手敲 glab 参数不可审计，也不好让门去校验。
#
# 用法：
#   bash gitlab-issue.sh create --ticket <票路径> [--root <项目根>] [--milestone <名>] [--label <名>] [--adopt-existing] [--dry-run]
#   bash gitlab-issue.sh state  --ticket <票路径> --to <review|merged|done|open> [--root <项目根>] [--dry-run]
#   bash gitlab-issue.sh show   --ticket <票路径> [--root <项目根>]
#
# create 与「票面已带号」：票面**已经**有 `gitlab_issue:` 时，create **默认硬失败**（rc=2，
# 零创建、票面一字节不改）。2026-12-01 建 d29 时预填了 `gitlab_issue: 185`，旧版静默跳过
# 创建却回显 `ISSUE=185`、还写了页脚，而远端当时没有该号 —— 随后 d28 真创建占了 185，
# 编号错配。「静默跳过但回显成功」比报错更坏，故默认必须硬失败。要沿用已有号必须显式
# 加 `--adopt-existing`：脚本先 `glab api projects/<enc>/issues/<n>` 取远端 `title` 与票面
# `title:` 比对，一致才走「写页脚/打标签」收尾（rc=0），不一致或取不到即 rc=4、零写入。
# create 成功收尾总会多打一行 `ISSUE_VERIFIED=created|adopted`（紧跟 `ISSUE=`/`URL=`），
# 让「这个号到底存不存在、是新建还是沿用」可机检。
#
# 票面 frontmatter 约定（create 成功后由脚本回写，幂等：已存在则只更新页脚块）：
#   ---
#   ---
#   ticket: 089.tck01
#   title: ...
#   ---
#
# 正文必填段：问题描述 / 用户故事 / 解决方案 / ADR / 验收判据（缺一即拒发）。
#   兼容两套标题：旧模板直接用这五个段名；271 起的新模板（`## 1 事实`／`## 2 修法`／
#   `## 3 验收`／`## 5 ADR`）按**编号或关键词**映射到对应段（`事实|背景|现状`→问题描述、
#   `修法|改动`→解决方案、`验收|判据`→验收判据）。**用户故事可缺省**（不造段）。
#
# 状态映射（脚本独占，别的角色不改）：
#   open → 保持打开；review → label `apt:review`；merged → label `apt:merged` 且保持打开；
#   done → 加 label `apt:done` 后关闭。
#
# 载具：`glab`（已登录项目远端即用）。`--dry-run` 只打印将执行的命令，不联网，供门与测试使用。
# 退出码：0 成功 / 2 用法或票面不合规 / 3 缺 glab 或未登录 / 4 glab 调用失败。
set -eu

DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
. "$DIR/lib-apt.sh"

usage() { sed -n '3,36p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
die() { echo "gitlab-issue: $*" >&2; exit 2; }

CMD="${1:-}"; [ -n "$CMD" ] || usage; shift || true
TICKET=""; ROOT=""; MILESTONE=""; LABEL="apt"; TO=""; DRY=0; ADOPT=0
# ISSUE_VERIFIED：create 路径的机读结论（created｜adopted），收尾必打。
ISSUE_VERIFIED=""
while [ $# -gt 0 ]; do
  case "$1" in
    --ticket) TICKET="${2:?missing --ticket value}"; shift ;;
    --root)   ROOT="${2:?missing --root value}"; shift ;;
    --milestone) MILESTONE="${2:?missing --milestone value}"; shift ;;
    --label)  LABEL="${2:?missing --label value}"; shift ;;
    --to)     TO="${2:?missing --to value}"; shift ;;
    --adopt-existing) ADOPT=1 ;;
    --dry-run) DRY=1 ;;
    -h|--help) usage ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done
[ -n "$TICKET" ] || die "缺 --ticket（用法见 --help）"
[ -f "$TICKET" ] || die "票不存在：$TICKET"
[ -z "$ROOT" ] && ROOT="$(apt_root)"
[ -d "$ROOT" ] || die "项目根不存在：$ROOT"

GLAB_BIN="${GLAB_BIN:-glab}"
if [ "$DRY" = 0 ]; then
  command -v "$GLAB_BIN" >/dev/null 2>&1 || { echo "gitlab-issue: 缺 glab（未安装）" >&2; exit 3; }
  "$GLAB_BIN" auth status >/dev/null 2>&1 || { echo "gitlab-issue: glab 未登录项目远端，先 glab auth login" >&2; exit 3; }
fi

PY=""
for c in python3 /usr/bin/python3 python3.12 python3.13 python3.11; do
  if command -v "$c" >/dev/null 2>&1; then PY="$c"; break; fi
done
[ -n "$PY" ] || die "需要 python3"

# ---- 票面解析：frontmatter 键值 + 五个必需段 + 正文（去掉 frontmatter 后的内容）----
PARSED="$("$PY" - "$TICKET" "$CMD" "$MILESTONE" "$LABEL" <<'PYT'
import json, re, sys
path, cmd, milestone, label = sys.argv[1:5]
text = open(path, encoding="utf-8").read()
# 首行是 --- 时，frontmatter 到**下一个独占一行的 ---** 为止；用非贪婪 + MULTILINE，
# 别让正文里的 ## 标题被吃进 frontmatter。
m = re.match(r"\A---[ \t]*\n(.*?)^---[ \t]*\n", text, re.S | re.M)
meta, body = ({}, text)
if m:
    body = text[m.end():]
    for line in m.group(1).splitlines():
        mm = re.match(r"^([A-Za-z_][\w-]*):\s*(.*)$", line)
        if mm:
            meta[mm.group(1)] = mm.group(2).strip().strip("\"'")
# 页脚 gen:gitlab-issue 块也是机读元数据（create 回写的位置），键值参与解析但不进 issue 正文
gen = re.search(r"<!-- gen:gitlab-issue[^>]*-->(.*?)<!-- /gen:gitlab-issue -->", body, re.S)
if gen:
    for line in gen.group(1).splitlines():
        mm = re.match(r"^([A-Za-z_][\w-]*):\s*(.*)$", line)
        if mm:
            meta.setdefault(mm.group(1), mm.group(2).strip())
    body = body[:gen.start()] + body[gen.end():]
required = ["问题描述", "用户故事", "解决方案", "ADR", "验收判据"]
heads = set(re.findall(r"^##\s+(.+?)\s*$", body, re.M))
# 段名映射（271 起票面模板改为 `## 1 事实`/`## 2 修法`/`## 3 验收`/`## 5 ADR`）：
# 按标题关键词把新模板的段认成五个必需段里的对应段，不要求改票面、也不造段。
# 关键词按**去编号后的整段名相等**匹配（`事实`／`现状`），或用 `*` 结尾做宽匹配
# （`修法*` 认 `修法`/`修法清单`，但 `验收*` 不会认 `验收判据外的…` 之类的无关段）。
ALIAS = {
    "问题描述": ("事实", "背景", "现状", "来源", "目标", "缺陷", "为什么",
                "一句话", "依据", "硬约束", "硬性要求", "为什么需要"),
    "解决方案": ("修法*", "改动*", "改法*", "解决方案*", "要做的事", "要做的事*",
                "唯一改动*", "改动面*", "代码改动*", "变更*", "本票要改什么*",
                "范围*", "允许改*", "目标*"),
    "验收判据": ("验收", "验收判据", "判据*", "验收命令*", "验收判据*"),
    "ADR": ("ADR", "决策记录", "架构决策", "为什么这样做", "技术选型",
            "裁定*", "定案*", "决策*", "否决*"),
}
# 「用户故事」在两套模板里都没有对应段（241 张新票全无）⇒ 允许缺省；
# 「ADR」同样允许缺省，但缺省时**不造内容**，只在 issue 正文留一行「本票无对应段」说明。
OPTIONAL = ["用户故事", "ADR"]
def norm(h):
    # 去掉开头的编号：`§`／`#`＋数字＋可选小写后缀，后接分隔符（空白、`.`、`、`、`)`、全角）
    # 再截掉第一个括号注释："§1 现状（…）"→"现状"；"1. 事实"→"事实"；"3bis 判据"→"判据"
    h = re.sub(r"^[#§]?\s*\d+(?:\.\d+)*[a-z]?(?![A-Za-z0-9])[\s.、)．:]*", "", h).strip()
    return re.split(r"[（(]", h, maxsplit=1)[0].strip()
def _hit(h, key):
    h = norm(h)
    return h.startswith(key[:-1]) if key.endswith("*") else h == key

# ---- 切段：取每个 `## ` 二级标题下的正文（`###` 及更深留在段内）----
def split_sections(text):
    out, cur, buf = [], None, []
    for line in text.splitlines():
        m = re.match(r"^##\s+(.+?)\s*$", line)
        if m:
            if cur is not None:
                out.append((cur, "\n".join(buf).strip()))
            cur, buf = m.group(1).strip(), []
        elif cur is not None:
            buf.append(line)
    if cur is not None:
        out.append((cur, "\n".join(buf).strip()))
    return out

sections = split_sections(body)
# 每个规范段 → 命中它的票面段（按票面出现顺序，取第一个非空者作主源）
hit = {s: [] for s in required}
for s in required:
    if s in heads:
        hit[s] = [(h, c) for h, c in sections if h.strip() == s]
for s, keys in ALIAS.items():
    for h, c in sections:
        if any(_hit(h, k) for k in keys) and (h, c) not in hit[s]:
            hit[s].append((h, c))
missing = [s for s in required if s not in OPTIONAL and not hit[s]]
if cmd == "create" and missing:
    print("MISSING\t" + ",".join(missing)); raise SystemExit(2)
# 必需段命中了但正文为空 ⇒ 视为缺（不拿空壳段充数）
missing = [s for s in missing if s not in OPTIONAL or not hit[s]]
if cmd == "create" and missing:
    print("MISSING\t" + ",".join(missing)); raise SystemExit(2)

# ---- 组装 issue 正文：五个规范段，每段带来源指针；缺省段写明「本票无对应段」----
def fmt_section(field):
    if not hit[field]:
        return "## %s\n\n（本票票面无对应段，未在 issue 内补写。）" % field
    h, c = hit[field][0]
    src = "（源：票面《%s》）" % h
    if len(hit[field]) > 1:
        src = "（源：票面《%s》等 %d 段）" % (h, len(hit[field]))
    return "## %s\n\n%s\n\n%s" % (field, src, c)

issue_body = "\n\n".join(fmt_section(f) for f in required)
issue_body += ("\n\n---\n\n票面原文：`%s`（本 issue 正文由票面段落**按段名映射**组装，"
               "非逐字复制；每段首行给出源段指针。）" % path)

title = meta.get("title") or ""
if not title:
    h1 = re.search(r"^#\s+(.+)$", body, re.M)
    title = h1.group(1).strip() if h1 else meta.get("ticket", "")
if not title:
    print("MISSING\ttitle"); raise SystemExit(2)
out = {"ticket": meta.get("ticket", ""), "title": title,
       "issue": meta.get("gitlab_issue", ""), "url": meta.get("gitlab_issue_url", ""),
       "project": meta.get("gitlab_project", ""),
       "labels": re.split(r"[,\s]+", meta.get("labels", "")) if meta.get("labels") else [],
       "body": issue_body}
print("OK\t" + json.dumps(out, ensure_ascii=False))
print("----BODY----")
print(issue_body)
PYT
)" || { rc=$?; printf '%s\n' "$PARSED" | grep -q '^MISSING' && echo "gitlab-issue: 票面缺段：$(printf '%s\n' "$PARSED" | sed -n 's/^MISSING\t//p')（五段必填）" >&2; exit "${rc:-2}"; }
JSON="$(printf '%s\n' "$PARSED" | sed -n 's/^OK\t//p')"
BODY="$(printf '%s\n' "$PARSED" | sed '1,/^----BODY----$/d')"

jget() { printf '%s' "$JSON" | "$PY" -c 'import json,sys;d=json.load(sys.stdin);v=d.get(sys.argv[1]) or "";print(v if not isinstance(v,list) else " ".join(v))' "$1"; }
TICKET_ID="$(jget ticket)"; TITLE="$(jget title)"; ISSUE="$(jget issue)"; URL="$(jget url)"; PROJECT="$(jget project)"

# 项目 = 票面 gitlab_project:，缺省取 origin 的 path_with_namespace
if [ -z "$PROJECT" ]; then
  PROJECT="$(git -C "$ROOT" config --get remote.origin.url 2>/dev/null | sed -E 's#^[a-z]+://[^/]+/##; s#\.git$##; s#^.*@[^:]+:##' || true)"
fi
[ -n "$PROJECT" ] || die "无法确定 GitLab 项目（票面写 gitlab_project:，或项目有 origin 远端）"

case "$CMD" in
  show)
    printf 'TICKET=%s\nISSUE=%s\nURL=%s\nPROJECT=%s\nTITLE=%s\n' "$TICKET_ID" "$ISSUE" "$URL" "$PROJECT" "$TITLE"
    exit 0 ;;
  create|state) ;;
  *) usage ;;
esac

# create 遇「票面已带号」：默认硬失败（rc=2，**零** glab issue create、票面一字节不改）。
# 旧行为是整段创建被跳过，但后续照旧 printf 'ISSUE=<n>' 并写页脚 ⇒ 调用者拿到「成功」，
# 而那个号可能根本不属于本票（d29：回显 185，实际 185 被 d28 占了）。
# 这里放在任何联网读写之前，让「用法错」能跟 glab 失败（rc=4）分开。
if [ "$CMD" = create ] && [ -n "$ISSUE" ] && [ "$ADOPT" != 1 ]; then
  echo "gitlab-issue: 票面已带 gitlab_issue=$ISSUE；create 不做创建（如要重建请先删该字段，或加 --adopt-existing）" >&2
  exit 2
fi

run_glab() {
  if [ "$DRY" = 1 ]; then echo "+ glab $*"; return 0; fi
  "$GLAB_BIN" "$@"
}

# 状态族：`state --to X` 只在这四个标签里做增删，其它标签（bug / priority::* 等
# 第三方标签）原样保全 —— label 是**集合**语义，只做并集必然留下 `apt:open` 与
# `apt:done` 并存（2026-11-30 实测 #150/#151/#152 三次收口全中）。
STATE_FAMILY="apt:open apt:review apt:merged apt:done"

# 项目路径转 API 段（bcr/bcr-nh → bcr%2Fbcr-nh）；`glab api` 不替调用方转义。
url_enc() { "$PY" -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1],safe=""))' "$1"; }

# 把 `glab api` / `issue view --output json` 的 JSON 折成一行 TSV：state<TAB>labels<TAB>web_url。
# 解析不出来（非 JSON / 没有 labels 键）⇒ 非零退出，由调用方判失败。
json_state_line() {
  "$PY" -c 'import json,sys
try: d = json.load(sys.stdin)
except Exception: raise SystemExit(1)
if not isinstance(d, dict) or "labels" not in d: raise SystemExit(1)
labels = [x.get("name") if isinstance(x, dict) else x for x in (d.get("labels") or [])]
print("%s\t%s\t%s" % (d.get("state") or "", ",".join(str(x) for x in labels), d.get("web_url") or ""))' 2>/dev/null
}

# 读 issue 现状：优先 `glab api`（可解析、带 web_url）；回退 `issue view --output json`。
# 两个来源都空/解析不了 ⇒ 返回非零（调用方 exit 4，不按「空标签」静默算）。
# 不用人类可读输出：glab 1.130.0 的 `issue view` 没有 `URL:` 行，`sed` 永不命中
# 而页脚被写成 `(未取到)` —— 占位成功比失败更坏。
issue_state() {
  local raw line
  raw="$("$GLAB_BIN" api "projects/$(url_enc "$PROJECT")/issues/$ISSUE" 2>/dev/null || true)"
  line="$(printf '%s' "$raw" | json_state_line)" || line=""
  if [ -z "$line" ]; then
    raw="$("$GLAB_BIN" issue view "$ISSUE" --repo "$PROJECT" --output json 2>/dev/null || true)"
    line="$(printf '%s' "$raw" | json_state_line)" || line=""
  fi
  [ -n "$line" ] || return 1
  printf '%s' "$line"
}

# in_list <needle> <空格分隔的表>
in_list() {
  local needle="$1" x
  for x in $2; do [ "$x" = "$needle" ] && return 0; done
  return 1
}
count_csv() { local n=0 x; for x in $(printf '%s' "$1" | tr ',' ' '); do n=$((n + 1)); done; echo "$n"; }

# 标签按状态映射；先确保存在（已存在时 glab 返回非零也放过）
STATE_LABEL=""; FINAL=""
case "${CMD}:${TO}" in
  create|create:) STATE_LABEL="apt:open" ;;
  state:open)    STATE_LABEL="apt:open" ;;
  state:review)  STATE_LABEL="apt:review" ;;
  state:merged)  STATE_LABEL="apt:merged" ;;
  state:done)    STATE_LABEL="apt:done"; FINAL=done ;;
  *) echo "gitlab-issue: --to 只接受 review|merged|done|open" >&2; exit 2 ;;
esac

if [ "$CMD" = create ] && [ -z "$ISSUE" ]; then
  run_glab issue create --repo "$PROJECT" --title "$TITLE" --description "$BODY" \
    ${MILESTONE:+--milestone "$MILESTONE"} --label "$STATE_LABEL" --yes || exit 4
  if [ "$DRY" = 1 ]; then echo "（dry-run：未回写票面）"; exit 0; fi
  ISSUE="$(run_glab issue list --repo "$PROJECT" --search "$TITLE" --per-page 5 --output json 2>/dev/null \
           | "$PY" -c 'import json,sys
rows=json.load(sys.stdin) or []
hit=[r for r in rows if (r.get("title") or "").strip()==sys.argv[1]]
print(hit[0]["iid"] if hit else "")' "$TITLE")"
  [ -n "$ISSUE" ] || { echo "gitlab-issue: 已建 issue 但回查 iid 失败（按标题 '$TITLE' 未命中）" >&2; exit 4; }
  # 新号是本次真创建出来的（回查又按 title 精确命中） ⇒ created。
  ISSUE_VERIFIED=created
fi

# --adopt-existing：票面已带号且调用者显式同意沿用 ⇒ 必须先拿远端 title 与票面 title 比对。
# 没这一步，「沿用」就等于把票面写的号当真，而 d29 正是号码对不上。取不到（404、非 JSON、
# 空 title）一律当失败：宁可不写页脚，也不留一个未校验的号。
if [ "$CMD" = create ] && [ -n "$ISSUE" ] && [ "$ADOPT" = 1 ]; then
  if [ "$DRY" = 1 ]; then
    echo "+ glab api projects/$(url_enc "$PROJECT")/issues/$ISSUE   # --adopt-existing：取远端 title 与票面比对"
    ISSUE_VERIFIED=adopted
  else
    RAW_ADOPT="$("$GLAB_BIN" api "projects/$(url_enc "$PROJECT")/issues/$ISSUE" 2>/dev/null || true)"
    REMOTE_TITLE="$(printf '%s' "$RAW_ADOPT" | "$PY" -c 'import json,sys
try: d = json.load(sys.stdin)
except Exception: raise SystemExit(1)
if not isinstance(d, dict): raise SystemExit(1)
print((d.get("title") or "").strip())' || true)"
    [ -n "$REMOTE_TITLE" ] || {
      echo "gitlab-issue: --adopt-existing 取不到 issue #$ISSUE 的远端 title（glab api 失败或返回空）；不做任何写入" >&2
      exit 4
    }
    [ "$REMOTE_TITLE" = "$TITLE" ] || {
      echo "gitlab-issue: --adopt-existing 的远端 title 与票面 title 不一致（远端「$REMOTE_TITLE」≠ 票面「$TITLE」）；不做任何写入" >&2
      exit 4
    }
    # 票面已登记过同一个号（gen 块/URL）也好、手填号首次收编也好，本趟都是「沿用已有号
    # 且 title 已比对」⇒ 统一回 adopted。title-match 与 adopted 在 adopt 路径上同义，
    # 两值并存只会让 grep 出歧义（派发判据 d31-2 点名要 adopted）。
    ISSUE_VERIFIED=adopted
  fi
fi
[ -n "$ISSUE" ] || die "state 需要票面已有 gitlab_issue:（先跑 create）"

# 收敛而不是并集：目标集合 = {STATE_LABEL} ∪ {当前非状态族标签}，只做差集动作。
ADDED=""; REMOVED=""; FINAL_LABELS=""; CUR_STATE=""; CUR_LABELS=""; CUR_LIST=""; CUR_URL=""
if [ "$CMD" = state ]; then
  if [ "$DRY" = 1 ]; then
    # --dry-run 仍不联网（判据 4）：算不出差集，就把真跑会发的命令连同触发条件打出来。
    echo "+ glab api projects/$(url_enc "$PROJECT")/issues/$ISSUE   # 读当前标签，算差集"
    echo "+ glab issue update $ISSUE --repo $PROJECT --label $STATE_LABEL   # 仅当 $STATE_LABEL 缺失"
    echo "+ glab issue update $ISSUE --repo $PROJECT --unlabel <$STATE_FAMILY 中非 $STATE_LABEL 者>   # 仅当有残留"
    [ -n "$FINAL" ] && echo "+ glab issue close $ISSUE --repo $PROJECT   # 仅当尚未 closed（已 closed 即成功）"
    echo "（dry-run：以上两条 update 都空则一次调用都不发 —— 已是目标态）"
  else
    ST="$(issue_state)" || ST=""
    [ -n "$ST" ] || { echo "gitlab-issue: 读不到 issue #$ISSUE 的当前标签（glab api / issue view 均失败）；不按空标签算" >&2; exit 4; }
    CUR_STATE="$(printf '%s' "$ST" | cut -f1)"
    CUR_LABELS="$(printf '%s' "$ST" | cut -f2)"
    CUR_URL="$(printf '%s' "$ST" | cut -f3)"
    # 标签在 JSON 里是数组，折成 TSV 时用逗号拼（机检行也用逗号）；遍历前换成空格。
    CUR_LIST="$(printf '%s' "$CUR_LABELS" | tr ',' ' ')"
    in_list "$STATE_LABEL" "$CUR_LIST" || ADDED="$STATE_LABEL"
    for l in $CUR_LIST; do
      in_list "$l" "$STATE_FAMILY" || continue
      [ "$l" = "$STATE_LABEL" ] && continue
      REMOVED="$REMOVED${REMOVED:+,}$l"
    done
    if [ -n "$ADDED" ]; then
      run_glab issue update "$ISSUE" --repo "$PROJECT" --label "$ADDED" || exit 4
    fi
    if [ -n "$REMOVED" ]; then
      run_glab issue update "$ISSUE" --repo "$PROJECT" --unlabel "$REMOVED" || exit 4
    fi
    # 已 closed 时不再发 close：glab 的 close 对已关闭 issue 可能非零，
    # 而「已是目标态」必须零副作用（幂等判据 N3 就数这几条变更调用）。
    if [ -n "$FINAL" ] && [ "$CUR_STATE" != closed ]; then
      run_glab issue close "$ISSUE" --repo "$PROJECT" || exit 4
    fi
    # 收尾的目标集合（供机检）：非状态族标签在前，状态标签收尾。
    for l in $CUR_LIST; do
      in_list "$l" "$STATE_FAMILY" && continue
      FINAL_LABELS="$FINAL_LABELS${FINAL_LABELS:+,}$l"
    done
    FINAL_LABELS="$FINAL_LABELS${FINAL_LABELS:+,}$STATE_LABEL"
  fi
fi

[ "$DRY" = 1 ] && exit 0

# 页脚 URL：`glab api … .web_url` 优先（可解析、稳定），回落 state 路径已读到的 web_url、
# 再回落 `issue view --output json`；**全都取不到就 exit 4**，且不写页脚 —— 以前这里
# 拿 `sed -n 's/^URL: *//p'` 解析人类可读输出，1.130.0 已无 `URL:` 行 ⇒ 落盘 `(未取到)`。
case "$URL" in '' | '(未取到)') URL="" ;; esac
if [ -z "$URL" ]; then
  URL="${CUR_URL:-}"
fi
if [ -z "$URL" ]; then
  URL="$(issue_state 2>/dev/null | cut -f3)" || URL=""
fi
[ -n "$URL" ] || {
  printf 'ISSUE=%s\n' "$ISSUE"
  echo "gitlab-issue: 取不到 issue #$ISSUE 的 URL（glab api web_url / issue view --output json 均为空）；票面页脚未改写" >&2
  exit 4
}

# 回写票面页脚块（幂等）。两种走法：
#   ① 已有 `gen:gitlab-issue` 块 ⇒ **只改 `gitlab_issue_url:` 那一行**，块内其它键与
#      块外正文一个字节都不动（判据：刷新后 `diff` 只 1 增 1 删）；块里若缺这一行则补上。
#      旧版重复追加遗留的第二个块删掉 —— 两个块各写一个号时机读会歧义。
#   ② 无块（首次 create）⇒ 追加整块到文末；票面 frontmatter 里**与本块同值**的
#      `gitlab_issue:`/`gitlab_issue_url:` 行删掉（例：d29 手填号后跑 --adopt-existing）——
#      否则同一个号在票面上出现两次，`grep -c 'gitlab_issue:'` 就不再是 1。只删同值的行：
#      值不同是真冲突，留着给人看。
"$PY" - "$TICKET" "$ISSUE" "$URL" "$PROJECT" <<'PYW'
import re, sys
path, issue, url, project = sys.argv[1:5]
text = open(path, encoding="utf-8").read()
url_line = "gitlab_issue_url: %s" % url
pat = re.compile(r"<!-- gen:gitlab-issue.*?<!-- /gen:gitlab-issue -->", re.S)
blocks = list(pat.finditer(text))
m = blocks[0] if blocks else None
if m:
    blk = m.group(0)
    # 只替换 URL 行（用 lambda 当替换值，避免 `\\1`/反斜杠转义坑）
    new = re.sub(r"(?m)^gitlab_issue_url:.*$", lambda _: url_line, blk, count=1)
    if not re.search(r"(?m)^gitlab_issue_url:", blk):
        new = blk.replace("<!-- /gen:gitlab-issue -->",
                          url_line + "\n<!-- /gen:gitlab-issue -->")
    # gen 块永不重复：第一个块就地改，其余**旧版重复追加遗留**的块删掉 ——
    # 两个块各写一个号时，机读解析（取第一个）与肉眼看到的可能不是同一个号。
    out = [text[:m.start()], new]
    prev_end = m.end()
    for extra in blocks[1:]:
        out.append(text[prev_end:extra.start()])
        prev_end = extra.end()
    out.append(text[prev_end:])
    text = "".join(out)
else:
    block = "<!-- gen:gitlab-issue（由 gitlab-issue.sh 写入，勿手改） -->\n" \
            "gitlab_project: %s\ngitlab_issue: %s\n%s\n" \
            "<!-- /gen:gitlab-issue -->" % (project, issue, url_line)
    # 脚本自己不得造重复：先删 frontmatter 里与本块同值的号/URL 行（手工预填号的形态）
    dup = re.compile(r"(?m)^[ \t]*(gitlab_issue|gitlab_issue_url):[ \t]*([^\n]*)\n?")
    def _drop(mo):
        key, val = mo.group(1), mo.group(2).strip().strip("\"'")
        return "" if val == (issue if key == "gitlab_issue" else url) else mo.group(0)
    text = dup.sub(_drop, text)
    text = text.rstrip("\n") + "\n\n" + block + "\n"
open(path, "w", encoding="utf-8").write(text)
PYW
printf 'ISSUE=%s\nURL=%s\nPROJECT=%s\n' "$ISSUE" "$URL" "$PROJECT"
# 机读行必须紧跟 ISSUE=/URL=（调用者据此判断「这个号到底存不存在、怎么来的」）：
#   created  本次真创建（票面原本不带号，建完又按 title 精确回查到 iid）
#   adopted  --adopt-existing 校验通过（远端 title == 票面 title），沿用票面已带的号
# 第三个词 `title-match` 不单独发：adopt 路径的 title 比对通过就是「沿用成功」，
# 再分一个值出来只会让机检方要判两个词（且判据 d31-2 点名要 adopted）。
if [ "$CMD" = create ] && [ -n "$ISSUE_VERIFIED" ]; then
  printf 'ISSUE_VERIFIED=%s\n' "$ISSUE_VERIFIED"
fi
if [ "$CMD" = state ]; then
  printf 'ISSUE=%s STATE=%s ADDED=%s REMOVED=%s LABELS=%s\n' \
    "$ISSUE" "$TO" "$(count_csv "$ADDED")" "$(count_csv "$REMOVED")" "$FINAL_LABELS"
fi
