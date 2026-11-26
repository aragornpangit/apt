#!/usr/bin/env bash
# gitlab-issue.sh —— 把 docs/dev/tickets/ 里的票同步成 GitLab issue，并刷新状态。
#
# 为什么要有这个脚本：2026-11-26 用户裁定工作流里「票要成为 GitLab issue（含问题描述、
# 用户故事、解决方案、ADR、验收判据），合流后 DM 刷新 issue 状态」。此前全仓没有任何
# GitLab API 调用点，DM 每次手敲 glab 参数不可审计，也不好让门去校验。
#
# 用法：
#   bash gitlab-issue.sh create --ticket <票路径> [--root <项目根>] [--milestone <名>] [--label <名>] [--dry-run]
#   bash gitlab-issue.sh state  --ticket <票路径> --to <review|merged|done|open> [--root <项目根>] [--dry-run]
#   bash gitlab-issue.sh show   --ticket <票路径> [--root <项目根>]
#
# 票面 frontmatter 约定（create 成功后由脚本回写，幂等：已存在则只更新页脚块）：
#   ---
#   ticket: 089-01
#   title: ...
#   ## 问题描述 / ## 用户故事 / ## 解决方案 / ## ADR / ## 验收判据   ← 五个二级标题，缺一即拒发
#   ---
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

usage() { sed -n '3,26p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
die() { echo "gitlab-issue: $*" >&2; exit 2; }

CMD="${1:-}"; [ -n "$CMD" ] || usage; shift || true
TICKET=""; ROOT=""; MILESTONE=""; LABEL="apt"; TO=""; DRY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --ticket) TICKET="${2:?missing --ticket value}"; shift ;;
    --root)   ROOT="${2:?missing --root value}"; shift ;;
    --milestone) MILESTONE="${2:?missing --milestone value}"; shift ;;
    --label)  LABEL="${2:?missing --label value}"; shift ;;
    --to)     TO="${2:?missing --to value}"; shift ;;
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
missing = [s for s in required if s not in heads]
if cmd == "create" and missing:
    print("MISSING\t" + ",".join(missing)); raise SystemExit(2)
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
       "body": body}
print("OK\t" + json.dumps(out, ensure_ascii=False))
print("----BODY----")
print(body)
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

run_glab() {
  if [ "$DRY" = 1 ]; then echo "+ glab $*"; return 0; fi
  "$GLAB_BIN" "$@"
}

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
fi
[ -n "$ISSUE" ] || die "state 需要票面已有 gitlab_issue:（先跑 create）"

if [ "$CMD" = state ]; then
  run_glab issue update "$ISSUE" --repo "$PROJECT" --label "$STATE_LABEL" || exit 4
  [ -n "$FINAL" ] && { run_glab issue close "$ISSUE" --repo "$PROJECT" || exit 4; }
fi

[ "$DRY" = 1 ] && exit 0

# 回写票面页脚块（幂等：已存在则替换整块，不存在则追加到文末）
URL="${URL:-$(run_glab issue view "$ISSUE" --repo "$PROJECT" 2>/dev/null | sed -n 's/^URL: *//p' | head -1)}"
"$PY" - "$TICKET" "$ISSUE" "$URL" "$PROJECT" <<'PYW'
import re, sys
path, issue, url, project = sys.argv[1:5]
text = open(path, encoding="utf-8").read()
block = "<!-- gen:gitlab-issue（由 gitlab-issue.sh 写入，勿手改） -->\n" \
        "gitlab_project: %s\ngitlab_issue: %s\ngitlab_issue_url: %s\n" \
        "<!-- /gen:gitlab-issue -->" % (project, issue, url or "(未取到)")
pat = re.compile(r"<!-- gen:gitlab-issue.*?<!-- /gen:gitlab-issue -->", re.S)
if pat.search(text):
    text = pat.sub(lambda _: block, text)
else:
    text = text.rstrip("\n") + "\n\n" + block + "\n"
open(path, "w", encoding="utf-8").write(text)
PYW
printf 'ISSUE=%s\nURL=%s\nPROJECT=%s\n' "$ISSUE" "$URL" "$PROJECT"
