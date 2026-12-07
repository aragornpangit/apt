#!/usr/bin/env bash
# tests/test_project_permissions.sh —— 项目级权限面自证
# 要求（2026-11-22 用户裁定）：工具白名单 / deny 规则 / 钩子**只落项目级**，用户级一律不写。
# 本用例：装一次项目 → 断言项目内权限文件存在且内容正确 → 断言**用户级文件未被改动**。
set -u
REPO="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
BILI_BIN="${BILI_BIN:-$REPO/tests/fixtures/bili}"; export BILI_BIN
T="$(mktemp -d "${TMPDIR:-/tmp}/apt-perm.XXXXXX")"
trap 'rm -rf "$T"' EXIT
fail=0
say() { printf '%s\n' "$*"; }
chk() { if [ "$1" = 0 ]; then say "  ok   $2"; else say "  FAIL $2"; fail=1; fi; }

# 记录用户级文件的 mtime（若存在），装完后必须一致 ⇒ 证明没写用户级
declare -A BEFORE
for f in "$HOME/.codebuddy/settings.json" "$HOME/.claude/settings.json"; do
  BEFORE["$f"]="$(stat -c '%Y:%s' "$f" 2>/dev/null || echo absent)"
done

bash "$REPO/apt-dir/scripts/init-project.sh" "$T" --no-check >/dev/null 2>&1
bash "$REPO/apt-dir/scripts/install-skills.sh" "$T" --harness all >/dev/null 2>&1
chk $? "install-skills --harness all 成功"

say "① 项目级权限文件存在且含 deny"
for f in ".codebuddy/settings.json" ".claude/settings.json"; do
  if [ -f "$T/$f" ] && grep -q 'Bash(git push:\*)' "$T/$f" && grep -q 'Bash(git merge:\*)' "$T/$f"; then
    chk 0 "$f 含 git push/merge 的 deny"
  else
    chk 1 "$f 缺失或不含 deny"
  fi
  # JSON 必须可解析（不能被写成半截文件）
  /usr/bin/python3 -c "import json,sys;json.load(open(sys.argv[1],encoding='utf-8'))" "$T/$f" 2>/dev/null
  chk $? "$f 是合法 JSON"
done

say "② 每角色一份（派发时 --settings 指定）"
[ -f "$T/.apt/role-settings/apt-de.json" ] && grep -q 'git push' "$T/.apt/role-settings/apt-de.json"
chk $? ".apt/role-settings/apt-de.json 存在且含 deny"

say "②b 路径 deny 只进每角色文件，不污染项目级（2026-12-07）"
for r in apt-te apt-testplanner; do
  if [ -f "$T/.apt/role-settings/$r.json" ] && grep -q '"Edit(' "$T/.apt/role-settings/$r.json"; then
    chk 0 ".apt/role-settings/$r.json 含 Edit( 路径 deny"
  else
    chk 1 ".apt/role-settings/$r.json 缺失或不含 Edit( 路径 deny"
  fi
done
# 项目级 settings 对所有角色生效：te/planner 的 Edit(docs/pd/**) 若泄进去，会连带禁掉 DIR/PDE。
for f in ".codebuddy/settings.json" ".claude/settings.json"; do
  if grep -q 'Edit(docs/pd/\*\*)' "$T/$f"; then
    chk 1 "$f 被 te/planner 的路径 deny 污染（项目级不得含 Edit(docs/pd/**)）"
  else
    chk 0 "$f 未含 te/planner 专属路径 deny"
  fi
done

say "③ 幂等：复跑不重复追加"
bash "$REPO/apt-dir/scripts/install-skills.sh" "$T" --harness all >/dev/null 2>&1
n="$(grep -c 'Bash(git push:\*)' "$T/.codebuddy/settings.json")"
[ "$n" = 1 ]; chk $? "复跑后 deny 条目仍只有 1 条（实得 $n）"

say "④ 用户级未被写入（用户裁定：权限不落用户级）"
for f in "$HOME/.codebuddy/settings.json" "$HOME/.claude/settings.json"; do
  now="$(stat -c '%Y:%s' "$f" 2>/dev/null || echo absent)"
  [ "$now" = "${BEFORE[$f]}" ]; chk $? "用户级 $f 未被改动（$now）"
done

say "⑤ pi-coding-agent 的角色白名单在项目级（.pi/agents/*.md）"
[ -f "$T/.pi/agents/apt-de.md" ] && grep -q '^skills:' "$T/.pi/agents/apt-de.md"
chk $? ".pi/agents/apt-de.md 存在且带 skills 白名单"

[ "$fail" = 0 ] && say "项目级权限面自证：全部通过" || say "项目级权限面自证：有失败"
exit "$fail"
