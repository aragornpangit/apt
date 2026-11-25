#!/usr/bin/env bash
# A6d 仓级脚本登记
# 切片自 check-apt.sh 1158-1225（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A6d) 仓级脚本登记（仅维护仓） =="
# 判据同 _lib.sh 的 REPO_MODE（ROOT 里带齐契约 repo_scripts 才算维护仓）。
# 旧写法 `[ -d "$REPO/apt-dm" ] && [ -d "$REPO/scripts" ]` 判的是「门文件落在哪个仓」：
# link 安装时 $REPO 恒为维护仓，真项目也进这一支；负控副本里又变成假维护仓。
if [ "$REPO_MODE" = 1 ] && [ -d "$ROOT/scripts" ]; then
  while IFS= read -r rp; do
    [ -n "$rp" ] || continue
    if [ -f "$ROOT/$rp" ]; then
      [ -x "$ROOT/$rp" ] && ok "仓级脚本 $rp" || bad "仓级脚本 $rp 不可执行"
    else
      bad "仓级脚本缺失 $rp"
    fi
  done < <(python3 - "$CONTRACT_YAML" <<'PYCS'
import sys, yaml
c = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
for p in (c.get("repo_scripts") or []):
    print(p)
PYCS
)
  for f in "$ROOT"/scripts/*; do
    [ -e "$f" ] || continue
    rel="scripts/$(basename "$f")"
    grep -q "$rel" "$CONTRACT_YAML" || bad "仓级脚本未登记：$rel"
  done
else
  echo "SKIP 安装项目无仓级维护脚本"
fi

echo "== A7) 文档相对链接可达 =="
while IFS=$'\t' read -r src target dest; do
  [ -n "$src" ] || continue
  if [ -e "$dest" ]; then
    ok "链接 ${src#$REPO/} -> $target"
  else
    bad "断链 ${src#$REPO/} -> $target（按源文件目录解析）"
  fi
done < <(python3 - "$REPO" "$DOCS_DIR" <<'PY'
import os, re, sys
roots = list(dict.fromkeys(map(os.path.abspath, sys.argv[1:])))
files = []
for root in roots:
    for dirpath, dirnames, names in os.walk(root, followlinks=False):
        dirnames[:] = [d for d in dirnames if d not in {
            ".git", ".archify", ".worktrees", "changelog", "logs", "node_modules"
        }]
        files.extend(os.path.join(dirpath, name) for name in names if name.endswith(".md"))
pattern = re.compile(r"!?\[[^\]]*\]\(([^)\s]+)(?:\s+[^)]*)?\)")
seen = set()
for src in sorted(set(files)):
    try:
        text = open(src, encoding="utf-8").read()
    except OSError:
        continue
    text = re.sub(r"```.*?```", " ", text, flags=re.S)
    text = re.sub(r"`[^`]*`", " ", text)
    for raw in pattern.findall(text):
        target = raw.split("#", 1)[0].split("?", 1)[0].strip()
        if len(target) >= 2 and target[0] == "<" and target[-1] == ">":
            target = target[1:-1]
        if not target or target.startswith(("http://", "https://", "mailto:", "/")):
            continue
        key = (src, target)
        if key in seen:
            continue
        seen.add(key)
        dest = os.path.abspath(os.path.join(os.path.dirname(src), target))
        print(f"{src}\t{target}\t{dest}")
PY
)

exit "$fail"
