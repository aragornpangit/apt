#!/usr/bin/env bash
# test_matrix_herdr_thirdparty.sh —— herdr 运行时下「harness × 角色」组合能否加载各自所需的第三方技能。
#
# 为什么需要：矩阵是单一来源、门 A6e/A6f/A6g 只查**仓内文本**是否登记，没人验过
#   「装到这台机器之后，某个 harness 下的某个角色 agent 到底能不能看到它要用的第三方技能」。
#   真正的失效点全在**机器安装态**：用户级落点缺技能、或落到上游带 disable-model-invocation
#   的锁定副本（模型看不到）、或 pi-coding-agent 子代理白名单漏列。这些组合缺一，角色就静默降级。
#
# 判据（角色→技能映射一律从契约读，不在此写死）：
#   ① 项目级落点：该 harness 的每个落点目录下都有该角色的 SKILL.md，且 frontmatter name == 目录名
#   ② 用户级落点：契约 role_skills 要求的第三方技能在该 harness 的 skills.dir_user 下存在
#   ③ 解锁副本：explicit_only 的技能不得带 disable-model-invocation: true（带了模型就不会看到它）
#   ④ pi-coding-agent：子代理模板 skills: 白名单必须覆盖 role_skills（pane 角色无模板 ⇒ N/A）
#   ⑤ herdr：能寻址 pane；若本机真有该 harness 的 pane，harness-detect 必须判出同名
#      （没有该 harness 的真实 pane ⇒ SKIP，不假装通过）
#   ⑥ rea 是 REA MCP（不在用户级技能清单）：只验项目级 vendored 离线回退在；MCP 注册状态标 UNKNOWN
#
# 用法：bash tests/test_matrix_herdr_thirdparty.sh [--tsv <路径>] [--harnesses "pi-coding-agent codebuddy"]
# 退出码：0 = 无 FAIL；1 = 有 FAIL；2 = 用法错；3 = 缺依赖（python3+PyYAML / 矩阵）
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
S="$HERE/../apt-dir/scripts"
REPO="$(cd -P "$S/../.." && pwd -P)"
BILI_BIN="${BILI_BIN:-$REPO/tests/fixtures/bili}"; export BILI_BIN
CONTRACT="${APT_CONTRACT_YAML:-$REPO/apt-dir/apt_contract.yaml}"
TSV=""; HARNESSES="pi-coding-agent codebuddy"
while [ $# -gt 0 ]; do
  case "$1" in
    --tsv) TSV="${2:?missing path}"; shift ;;
    --harnesses) HARNESSES="${2:?missing list}"; shift ;;
    -h|--help) sed -n '2,22p' "$0"; exit 0 ;;
    *) echo "用法错：未知参数 $1" >&2; exit 2 ;;
  esac
  shift
done
[ -n "$TSV" ] || TSV="${TMPDIR:-/tmp}/apt-herdr-18-$(date +%Y%m%d-%H%M%S).tsv"

PY="${APT_PYTHON:-}"
if [ -z "$PY" ] || ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
  for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY="$c"; break; fi
  done
fi
[ -n "$PY" ] || { echo "缺 python3+PyYAML（apt-dir/requirements.txt，或设 APT_PYTHON）" >&2; exit 3; }

# 本机是否准备过第三方技能源：没准备过就 SKIP 整轮（缺的不是代码，是这台机器的安装态；
# 先跑 scripts/install-third-party-skills.sh --bootstrap）。装了就必须过，缺一个角色技能就 FAIL。
# 源克隆位置（2026-11-22 起在扫描根之外）；旧位置只作为「尚未迁移」的提示
TP_SRC="${APT_TP_SRC:-$HOME/.agents/skills-src/mattpocock-skills}"
TP_SRC_LEGACY="$HOME/.agents/skills/mattpocock-skills"
if [ -d "$TP_SRC_LEGACY" ] && [ ! -d "$TP_SRC" ]; then
  echo "FAIL：源克隆仍在技能扫描根内（$TP_SRC_LEGACY）——跑一次 scripts/install-third-party-skills.sh 迁移到 $TP_SRC"
  exit 1
fi
if [ ! -d "$TP_SRC" ]; then
  echo "SKIP：本机未准备第三方技能源（$TP_SRC 不存在）——先跑 scripts/install-third-party-skills.sh --bootstrap"
  exit 0
fi

# full 档覆盖当前完整角色集，含 TE。
ROLES="$(cd "$REPO" && ls -d apt-*/ 2>/dev/null | sed 's#/$##' | tr '\n' ' ')"
[ -n "$ROLES" ] || { echo "读不到角色目录（$REPO/apt-*/）" >&2; exit 3; }

# 契约侧事实：角色 → 必用技能；explicit_only；vendored
CONTRACT_TSV="$("$PY" - "$CONTRACT" <<'PY'
import sys, yaml
c = yaml.safe_load(open(sys.argv[1], encoding='utf-8')) or {}
t = c.get('third_party_skills') or {}
for role, skills in (t.get('role_skills') or {}).items():
    print('role\t%s\t%s' % (role, ','.join(skills or [])))
print('names\t-\t%s' % ','.join(t.get('names') or []))
print('explicit\t-\t%s' % ','.join(t.get('explicit_only') or []))
print('vendored\t-\t%s' % ','.join(v.get('name', '') for v in (t.get('vendored') or [])))
PY
)"
[ -n "$CONTRACT_TSV" ] || { echo "契约 third_party_skills 解析失败" >&2; exit 3; }
ks() { printf '%s\n' "$CONTRACT_TSV" | awk -F'\t' -v k="$1" -v r="$2" '$1==k && ($2==r || r=="-"){print $3}'; }

# herdr 可达性 + pane→harness 真事实（⑤）
herdr_ok=0; timeout 20 herdr pane list >/dev/null 2>&1 && herdr_ok=1
PANE_HARNESS=""
if [ "$herdr_ok" = 1 ]; then
  for p in $(herdr pane list 2>/dev/null | "$PY" -c 'import json,sys;print("\n".join(x["pane_id"] for x in json.load(sys.stdin)["result"]["panes"]))' 2>/dev/null); do
    h="$(bash "$S/harness-detect.sh" --pane "$p" 2>/dev/null || true)"
    PANE_HARNESS="$PANE_HARNESS $p=$h"
  done
fi

# 临时项目：真装一次（每个 harness 各自落点）
PROJ="$(mktemp -d "${TMPDIR:-/tmp}/apt-18proj.XXXXXX")"
trap 'rm -rf "$PROJ"' EXIT
for h in $HARNESSES; do
  bash "$S/install-skills.sh" "$PROJ" --harness "$h" --profile full >/dev/null 2>&1 || { echo "install-skills.sh --harness $h 失败" >&2; exit 3; }
done

EXPLICIT="$(ks explicit -)"
TP_NAMES="$(ks names -)"

# 扫描根卫生（2026-11-22）：落点目录里不许出现源克隆（含 .git），explicit-only 的落点不许是软链。
# 理由：源克隆若留在技能扫描根里，客户端会把**上游正本**当候选技能目录；explicit-only 的
# 正本带 disable-model-invocation，一旦赢得同名冲突，模型就看不到该技能（文件系统上却一切正常），
# 谁赢还取决于扫描顺序。这条断言把「源放错地方」变成可机检的失败。
HYGIENE=""
for ud in $(for h in $HARNESSES; do bash "$S/harness-matrix.sh" get "$h" skills.dir_user 2>/dev/null; done | sort -u); do
  d="$HOME/$ud"; [ -d "$d" ] || continue
  while IFS= read -r g; do
    [ -n "$g" ] && HYGIENE="$HYGIENE 扫描根内有源克隆:${g%/.git}"
  done < <(find "$d" -maxdepth 2 -name .git 2>/dev/null)
  for s in $TP_NAMES; do
    [ -L "$d/$s" ] && HYGIENE="$HYGIENE 落点是软链($ud/$s→$(readlink "$d/$s"))"
  done
done
printf 'role\tharness\truntime\tstatus\treason\n' > "$TSV"
pass=0; skip=0; fail=0

for h in $HARNESSES; do
  PROJ_DIRS="$(bash "$S/harness-matrix.sh" install-dirs-for "$h" 2>/dev/null | tr '\n' ' ')"
  USER_DIRS="$(bash "$S/harness-matrix.sh" get "$h" skills.dir_user 2>/dev/null | tr '\n' ' ')"
  for role in $ROLES; do
    need="$(ks role "$role")"
    bad=""; notes=""
    # ① 项目级落点
    for d in $PROJ_DIRS; do
      f="$PROJ/$d/$role/SKILL.md"
      [ -f "$f" ] || { bad="${bad}PROJ-MISSING:$d "; continue; }
      nm="$(sed -n 's/^name:[[:space:]]*//p' "$f" | head -1)"
      [ "$nm" = "$role" ] || bad="${bad}PROJ-NAME:$d=$nm "
    done
    # ②③ 用户级第三方技能 + 解锁副本
    IFS=',' read -r -a want <<< "$need"
    for s in "${want[@]:-}"; do
      [ -n "$s" ] || continue
      if [ "$s" = "rea" ]; then
        # 离线回退：仓内 vendored 技能必须随项目铺到落点（MCP 不可用时直读它）
        found=0
        for d in $PROJ_DIRS; do [ -f "$PROJ/$d/reverse-engineer-anything/SKILL.md" ] && found=1; done
        [ "$found" = 1 ] || bad="${bad}REA-VENDORED-MISSING "
        # MCP 注册态：REA 是 MCP（不是用户级技能目录），查各 client 的配置里有没有 rea server。
        # 注册了但起不来（Node 版本等）在这里看不出来，用 client 自己的 `mcp list` 才验得到，故只报「配置已声明」。
        clients=""
        grep -qs '"rea"' "$HOME/.pi/agent/mcp.json" && clients="$clients pi-coding-agent"
        grep -qs '"rea"' "$HOME/.codebuddy/.mcp.json" && clients="$clients cbc"
        grep -qs '"rea"' "$HOME/.claude.json" && clients="$clients claudecode"
        grep -qs 'rea' "$HOME/.codex/config.toml" && clients="$clients codex"
        grep -qs 'rea' "$HOME/.config/opencode/opencode.json" && clients="$clients opencode2"
        if [ -n "$clients" ]; then notes="${notes}rea=MCP已声明:$clients ";
        else bad="${bad}REA-MCP-NOT-REGISTERED "; notes="${notes}rea=仅 vendored 回退 "; fi
        continue
      fi
      hit=0
      for ud in $USER_DIRS; do
        f="$HOME/$ud/$s/SKILL.md"
        [ -f "$f" ] || continue
        hit=1
        case ",$EXPLICIT," in
          *",$s,"*) grep -q 'disable-model-invocation: *true' "$f" && bad="${bad}TL-LOCKED:$s@$ud " ;;
        esac
      done
      [ "$hit" = 1 ] || bad="${bad}TL-MISSING:$s@[$USER_DIRS] "
    done
    # ④ pi-coding-agent：子代理白名单必须覆盖 role_skills
    if [ "$h" = pi-coding-agent ]; then
      tpl="$REPO/apt-dir/harness/pi-coding-agent-agents/$role.md"
      if [ -f "$tpl" ]; then
        wl="$(sed -n 's/^skills:[[:space:]]*//p' "$tpl" | head -1)"
        tl="$(sed -n 's/^tools:[[:space:]]*//p' "$tpl" | head -1)"
        for s in "${want[@]:-}"; do
          [ -n "$s" ] || continue
          case ",$TP_NAMES," in
            *",$s,"*)
              case ",$(echo "$wl" | tr -d ' ')," in *",$s,"*) ;; *) bad="${bad}PI_CODING_AGENT_WHITELIST_MISS:$s " ;; esac ;;
            *)
              # 不在安装清单里的必用项是 **MCP 通道**（如 rea）：它只能写在 tools: 上以 mcp:<名> 选中。
              # 写进 skills: 白名单解析不到任何东西（2026-11-22 实测：apt-ae 曾这样，子代理零 mcp 工具）。
              case ",$(echo "$tl" | tr -d ' ')," in *",mcp:$s,"*) ;; *) bad="${bad}PI_CODING_AGENT_MCP_UNSELECTED:$s " ;; esac ;;
          esac
        done
      else
        notes="${notes}pi-coding-agent=无模板(pane 角色,用 /skill:<name>) "
      fi
    fi
    # ⑤ herdr 寻址 + 该 harness 的真实 pane
    if [ "$herdr_ok" != 1 ]; then
      st=SKIP; reason="RUNTIME-UNAVAILABLE:herdr"
    else
      found_pane=""
      for kv in $PANE_HARNESS; do
        case "$kv" in "$h"=*|*=*) [ "${kv#*=}" = "$h" ] && found_pane="${kv%%=*}" ;;
        esac
      done
      if [ -n "$bad" ]; then st=FAIL; reason="$(echo $bad)"
      elif [ -n "$HYGIENE" ]; then st=FAIL; reason="$(echo $HYGIENE)"
      elif [ -n "$found_pane" ]; then st=PASS; reason="herdr pane $found_pane 前台判为 $h"
      else st=SKIP; reason="本机 herdr 无 $h pane（接线已验，真会话未起）"
      fi
    fi
    case "$st" in PASS) pass=$((pass+1));; SKIP) skip=$((skip+1));; *) fail=$((fail+1));; esac
    printf '%s\t%s\therdr\t%s\t%s%s\n' "$role" "$h" "$st" "$reason" "$notes" >> "$TSV"
  done
done

echo "组合数：$(($(wc -l < "$TSV") - 1))（角色 $(echo $ROLES | wc -w) × harness $(echo $HARNESSES | wc -w) × runtime herdr）"
echo "PASS=$pass SKIP=$skip FAIL=$fail"
echo "herdr pane→harness：${PANE_HARNESS:-（herdr 不可达）}"
echo "明细：$TSV"
[ "$fail" -eq 0 ] || { echo "--- FAIL ---"; awk -F'\t' 'NR>1 && $4=="FAIL"{printf "  %-14s %-10s %s\n",$1,$2,$5}' "$TSV"; exit 1; }
