#!/usr/bin/env bash
# A3c 预算棘轮：skill_budgets 涨价须显式授权（AUTHORIZED-BY），删减不设限
# 基线取自 git（默认 origin/master，缺失回落 HEAD~1；APT_RATCHET_BASE 可覆盖）。
# 判据：涨 > 0 就必须带 AUTHORIZED-BY: 提交标记，否则 FAIL；涨 > 降（净增）而没标记同样 FAIL。
#   只看净增不够：贬 100 抵 100 加，总量没动，但确实有预算涨了，得说明理由。
#   净 0 且有涨价但没标记时只 WARN（不阻断），确保涨价项不会悄悄溜过去。
#
# APT_RATCHET_BASE_YAML=<文件>：直接把该文件当基线契约（非 git 环境 / 负控副本用；
#   副本没有 .git，取不到 origin/master）。此时授权只认当前提交自身（HEAD 一条）。
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A3c) 预算棘轮（skill_budgets 涨价须授权） =="
# 项目副本没有维护仓的基线（repo_scripts / origin/master），预算棘轮不适用；
# 但若副本本身有 git 基线（如单元测试的临时仓），仍按正常判据跑。
if [ "${REPO_MODE:-0}" = 0 ] \
   && ! git -C "$REPO" rev-parse --verify -q HEAD~1 >/dev/null 2>&1 \
   && ! git -C "$REPO" rev-parse --verify -q origin/master >/dev/null 2>&1; then
  echo "SKIP 预算棘轮：项目副本无维护基线"
  exit 0
fi

BASE_YAML_FILE="${APT_RATCHET_BASE_YAML:-}"
BASE=""
if [ -n "$BASE_YAML_FILE" ]; then
  if [ ! -f "$BASE_YAML_FILE" ]; then
    bad "预算棘轮：APT_RATCHET_BASE_YAML 指向的基线契约不存在：$BASE_YAML_FILE"
    exit "$fail"
  fi
  BASE="file:$(basename "$BASE_YAML_FILE")"
else
  BASE="${APT_RATCHET_BASE:-}"
  if [ -z "$BASE" ]; then
    if git -C "$REPO" rev-parse --verify -q origin/master >/dev/null 2>&1; then
      BASE="origin/master"
    elif git -C "$REPO" rev-parse --verify -q HEAD~1 >/dev/null 2>&1; then
      BASE="HEAD~1"
    fi
  fi
  if [ -z "$BASE" ]; then
    # 无基线 ⇒ 本门一段可执行判据都没跑，按契约 exit_codes 是 INCONCLUSIVE(4)，
    # 不得报 PASS（否则「删掉整个棘轮执行逻辑」在缺 .git 的副本里照样绿，负控也测不到）。
    echo "INCONCLUSIVE 预算棘轮：无可用 git 基线（origin/master / HEAD~1 均缺失），无法判定"
    exit 4
  fi
  if ! git -C "$REPO" rev-parse --verify -q "$BASE" >/dev/null 2>&1; then
    echo "INCONCLUSIVE 预算棘轮：基线 $BASE 不存在，无法判定"
    exit 4
  fi
  # 契约路径取**当前**契约的实际路径：可以是契约目录（apt-dir）下的同名文件，
  # 也可以是仓库根的同名文件（`_lib.sh` 默认就是后者，临时仓库/换位部署都靠这一条）。
  BASE_YAML=""
  for cand in "$BASE:apt-dir/apt_contract.yaml" "$BASE:apt_contract.yaml"; do
    if git -C "$REPO" cat-file -e "$cand" 2>/dev/null; then BASE_YAML="$cand"; break; fi
  done
  if [ -z "$BASE_YAML" ]; then
    echo "INCONCLUSIVE 预算棘轮：基线 $BASE 无契约文件，无法判定"
    exit 4
  fi
fi

RESULT="$({ if [ -n "$BASE_YAML_FILE" ]; then cat "$BASE_YAML_FILE"; else git -C "$REPO" show "$BASE_YAML"; fi; } | BASE_CUR_YAML="$CONTRACT_YAML" python3 -c '
import os, sys, yaml
base = yaml.safe_load(sys.stdin.read()) or {}
cur  = yaml.safe_load(open(os.environ["BASE_CUR_YAML"], encoding="utf-8")) or {}
b = {k: v for k, v in (base.get("skill_budgets") or {}).items()}
c = {k: v for k, v in (cur.get("skill_budgets") or {}).items()}
up = down = new_up = 0
detail = []
current_roles = set((cur.get("skills") or {}).keys())
version_sources = set(cur.get("version_sources") or [])
for k in sorted(set(b) | set(c)):
    old = b.get(k); new = c.get(k)
    if old == new: continue
    if old is None: old = 0
    if new is None: new = 0
    d = new - old
    if d > 0:
        # 新增角色本身需要预算。新角色必须同时登记在 skills 与 version_sources，
        # 防止把已有角色的预算「删名重加」伪装成新角色绕过授权。
        if old == 0 and k in current_roles and (k + "/SKILL.md") in version_sources:
            new_up += d
        else:
            up += d
    elif d < 0: down += -d
    detail.append("%s\t%d\t%d\t%d" % (k, old, new, d))
print(up)
print(down)
print(new_up)
for line in detail: print(line)
')" || { bad "预算棘轮：契约解析失败"; exit "$fail"; }

UP="$(printf '%s\n' "$RESULT" | sed -n 1p)"
DOWN="$(printf '%s\n' "$RESULT" | sed -n 2p)"
NEW_UP="$(printf '%s\n' "$RESULT" | sed -n 3p)"
DETAIL="$(printf '%s\n' "$RESULT" | sed -n '4,$p')"

if [ -z "$DETAIL" ]; then
  ok "预算棘轮：基线 $BASE 以来 skill_budgets 无变化"
  exit "$fail"
fi
while IFS=$'\t' read -r k old new d; do
  [ -n "$k" ] || continue
  if [ "$d" -gt 0 ]; then echo "  ↑ $k: $old → $new (+$d)"; fi
  if [ "$d" -lt 0 ]; then echo "  ↓ $k: $old → $new ($d)"; fi
done <<< "$DETAIL"

if [ "$UP" -eq 0 ]; then
  ok "预算棘轮：已有角色无涨价（新增角色预算 $NEW_UP，降 $DOWN）"
  exit "$fail"
fi

# 净增：检查基线之后的提交是否带 AUTHORIZED-BY 标记。
# 文件基线（APT_RATCHET_BASE_YAML）没有区间可比，只认当前提交自身（HEAD 一条）。
if [ -n "$BASE_YAML_FILE" ]; then
  AUTH_LOG="$(git -C "$REPO" log -1 --format='%B' HEAD 2>/dev/null || true)"
else
  AUTH_LOG="$(git -C "$REPO" log --format='%B' "$BASE..HEAD" 2>/dev/null || true)"
fi
if printf '%s\n' "$AUTH_LOG" | grep -qE '^AUTHORIZED-BY:[[:space:]]*\S'; then
  ok "预算棘轮：涨 $UP / 降 $DOWN（净 $((UP - DOWN))），带 AUTHORIZED-BY 授权"
elif [ "$UP" -le "$DOWN" ]; then
  # 总量没涨，但涨了的地方没说明理由：放行不等于该涨，提示补标记。
  echo "WARN 预算棘轮：涨 $UP / 降 $DOWN（净 $((UP - DOWN))，总量未涨）但有涨价项且无 AUTHORIZED-BY 标记；建议补授权说明" >&3
else
  bad "预算棘轮：skill_budgets 涨 $UP / 降 $DOWN（净增 $((UP - DOWN))）且无 AUTHORIZED-BY 授权；请等额删减或加授权标记"
fi

exit "$fail"
