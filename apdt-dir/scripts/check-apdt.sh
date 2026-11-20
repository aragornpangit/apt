#!/usr/bin/env bash
# check-apdt.sh —— 数据驱动的结构与行为检查。
# 数据来源：apdt_contract.yaml、harness_matrix.yaml 与实际技能/文档。
# 用法：bash check-apdt.sh [--verbose] [项目根目录]
# 环境变量：APDT_SKILLS_DIR、APDT_CONTRACT_YAML、APDT_CHECK_VERBOSE=1。
# 默认只输出 FAIL 与最终摘要；--verbose 显示全部 OK 和检查过程。
# 退出码：0=ALL_PASS；1=HAS_FAIL；2=用法错；3=缺依赖。
set -u

VERBOSE="${APDT_CHECK_VERBOSE:-0}"
ROOT_ARG="$PWD"
while [ $# -gt 0 ]; do
  case "$1" in
    --verbose) VERBOSE=1 ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) ROOT_ARG="$1" ;;
  esac
  shift
done

SCRIPT_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO="$(cd -P "$SCRIPT_DIR/../.." && pwd -P)"
ROOT="$(cd -P "$ROOT_ARG" && pwd -P)" || exit 2
if [ -n "${APDT_SKILLS_DIR:-}" ]; then
  SKILLS_DIR="$APDT_SKILLS_DIR"
elif [ "$ROOT" = "$REPO" ]; then
  SKILLS_DIR="$REPO"
else
  SKILLS_DIR="$ROOT/.agents/skills"
fi
CONTRACT_YAML="${APDT_CONTRACT_YAML:-$REPO/apdt-dir/apdt_contract.yaml}"
export APDT_CONTRACT_YAML="$CONTRACT_YAML"
MATRIX_YAML="$REPO/apdt-dir/harness_matrix.yaml"

if ! command -v python3 >/dev/null 2>&1 || ! python3 -c 'import yaml' >/dev/null 2>&1; then
  echo "FAIL 需要 python3 + PyYAML"; exit 3
fi
[ -f "$CONTRACT_YAML" ] || { echo "FAIL 结构契约不存在：$CONTRACT_YAML" >&2; exit 2; }

exec 3>&1
if [ "$VERBOSE" != 1 ]; then exec 1>/dev/null; fi
fail=0
ok()  { echo "OK   $*"; }
bad() { echo "FAIL $*" >&2; fail=1; }

# 契约 / OPS 定位：目标项目里 docs/team.md（软链）；仓内维护时用正本目录。
if [ -f "$ROOT/docs/team.md" ]; then
  DOCS_DIR="$ROOT/docs"
elif [ "$ROOT" = "$REPO" ]; then
  DOCS_DIR="$REPO/apdt-dir"   # 维护仓：team.md 在 apdt-dir/ 下
else
  DOCS_DIR="$ROOT/docs"
fi

echo "项目根：    $ROOT"
echo "技能目录：  $SKILLS_DIR"
echo "docs 目录： $DOCS_DIR"
echo "结构契约：  $CONTRACT_YAML"
echo

# ---------- A. 结构断言（原 check-apdt-structure.sh） ----------
echo "===== A. 结构断言 ====="

echo "== A1) 版本同号（apdt_contract.yaml.version = 全部 version_sources） =="
ver="$(python3 -c 'import os,yaml;print(yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"))["version"])')"
echo "契约版本：$ver"
while IFS= read -r f; do
  [ -n "$f" ] || continue
  path="$REPO/$f"
  if [ ! -f "$path" ]; then
    sk="$(basename "$(dirname "$f")")"; path="$SKILLS_DIR/$sk/SKILL.md"
  fi
  [ -f "$path" ] || { bad "版本源缺失：$f"; continue; }
  case "$f" in
    apdt-dir/team.md) tp="$path"; [ -f "$tp" ] || tp="$DOCS_DIR/team.md"; got="$(head -5 "$tp" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)" ;;
    *) got="$(sed -n 's/^version: *//p' "$path" | head -1)" ;;
  esac
  if [ "$got" = "$ver" ]; then ok "版本同号 $f ($got)"; else bad "版本不同号 $f：$got ≠ $ver"; fi
done < <(python3 -c 'import os,yaml;[print(x) for x in yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"))["version_sources"]]')

echo
echo "== A2) 技能 frontmatter 与声明清单 =="
while IFS= read -r skill; do
  skill="${skill% }"; [ -n "$skill" ] || continue
  f="$SKILLS_DIR/$skill/SKILL.md"
  if [ ! -f "$f" ]; then bad "技能缺失 $skill（$f）"; continue; fi
  err="$(python3 - "$f" "$skill" <<'PYFM'
import re, sys, yaml
path, want = sys.argv[1:]
text = open(path, encoding="utf-8").read()
m = re.match(r"\A---\s*\n(.*?)\n---\s*(?:\n|$)", text, re.S)
if not m:
    print("缺少合法 frontmatter")
else:
    try:
        data = yaml.safe_load(m.group(1)) or {}
    except Exception as exc:
        print(f"frontmatter YAML 错误：{exc}")
    else:
        errors = []
        if data.get("name") != want:
            errors.append(f"name={data.get('name')!r}，应为 {want!r}")
        if not isinstance(data.get("version"), (str, int, float)):
            errors.append("version 缺失或类型错误")
        if not isinstance(data.get("description"), str) or not data.get("description", "").strip():
            errors.append("description 缺失或为空")
        print("；".join(errors))
PYFM
)"
  if [ -z "$err" ]; then ok "技能 $skill frontmatter"; else bad "技能 $skill：$err"; fi
done < <(python3 -c 'import os,yaml;[print(k) for k in yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"))["skills"]]')

echo
echo "== A2b) 契约 skills 条目字段格式 =="
# 2026-11-17 修：skills.* 的 kind / run_id / pane 此前从未被任何代码消费 —— 纯装饰字段，
# 写错了也没人发现。现校验其格式与自洽性（run_id 模板、pane 与 kind 的一致性）。
A2B_OUT="$(python3 - "$CONTRACT_YAML" <<'PYK'
import os, re, sys, yaml
c = yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"], encoding="utf-8"))
skills = c.get("skills") or {}
if not skills:
    print("FAIL\t契约缺 skills")
else:
    for role, spec in skills.items():
        if not isinstance(spec, dict):
            print("FAIL\t%s\t条目不是映射" % role); continue
        kind = spec.get("kind")
        if kind not in ("pane", "agent"):
            print("FAIL\t%s\tkind 非法：%r（want pane/agent）" % (role, kind)); continue
        rid = spec.get("run_id")
        if not isinstance(rid, str) or not rid:
            print("FAIL\t%s\trun_id 缺失或类型错误" % role); continue
        # agent 类角色的 run_id 是带 {n} 的模板；pane 类是固定 id。
        if kind == "agent":
            if not re.fullmatch(r"[A-Za-z0-9_-]+\{n\}", rid):
                print("FAIL\t%s\tagent 的 run_id 应为 <前缀>{n} 模板：%r" % (role, rid)); continue
        else:
            if "{" in rid:
                print("FAIL\t%s\tpane 的 run_id 不应含模板：%r" % (role, rid)); continue
        pane = spec.get("pane")
        if not isinstance(pane, bool):
            print("FAIL\t%s\tpane 字段应为布尔" % role); continue
        if (kind == "pane") != pane:
            print("FAIL\t%s\tkind=%s 与 pane=%s 不自洽" % (role, kind, pane)); continue
        # dispatch 是运行形态，不是装饰字段：被派发角色只能是 subagent（2026-11-20 加）。
        want_dispatch = "subagent" if kind == "agent" else "pane"
        if spec.get("dispatch") != want_dispatch:
            print("FAIL\t%s\tdispatch 应为 %s（kind=%s，实为 %r）"
                  % (role, want_dispatch, kind, spec.get("dispatch"))); continue
        print("OK\t%s\tkind=%s run_id=%s dispatch=%s" % (role, kind, rid, want_dispatch))
PYK
)"
a2b_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)  ok "契约角色 $who：$what" ;;
    FAIL) bad "契约角色 $who：$what"; a2b_fail=1 ;;
  esac
done <<< "$A2B_OUT"
[ "$a2b_fail" = 0 ] || fail=1

echo
echo "== A3) 产物目录 / 运行时目录 =="
if [ "$ROOT" = "$REPO" ]; then
  echo "SKIP 维护仓自身 —— 不要求装产物目录"
elif [ "${APDT_CHECK_ARTIFACTS:-0}" = 0 ]; then
  echo "SKIP 仅安装技能 —— 项目目录由 init-project.sh 显式建立"
else
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    if [ -d "$ROOT/$d" ]; then ok "目录 $d"; else bad "目录缺失 $d"; fi
  done < <(python3 -c 'import sys,yaml;print("\n".join((yaml.safe_load(open(sys.argv[1],encoding="utf-8")).get("artifact_dirs") or [])))' "$MATRIX_YAML")
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    if [ -d "$ROOT/$d" ]; then ok "运行时目录 $d"; else bad "运行时目录缺失 $d"; fi
  done < <(python3 -c 'import os,yaml;[print(x) for x in yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8")).get("runtime_dirs",[])]')
fi

echo
echo "== A3b) 操作手册任务拆分与技能预算 =="
if [ "$ROOT" = "$REPO" ]; then
  OPS_SRC="$REPO/apdt-dir/ops"
else
  OPS_SRC="$ROOT/apdt-dir/ops"
fi
while IFS= read -r f; do
  [ -n "$f" ] || continue
  if [ -f "$OPS_SRC/$f" ]; then ok "操作手册 $f"; else bad "操作手册缺失 $f"; fi
done < <(python3 -c 'import os,yaml;[print(x) for x in yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8")).get("ops_docs",[])]')
while IFS=$'\t' read -r skill budget; do
  [ -n "$skill" ] || continue
  f="$SKILLS_DIR/$skill/SKILL.md"
  [ -f "$f" ] || continue
  size="$(wc -c < "$f")"
  if [ "$size" -le "$budget" ]; then ok "技能预算 $skill ($size <= $budget B)"; else bad "技能超预算 $skill ($size > $budget B)"; fi
done < <(python3 -c 'import os,yaml;[print(k+"\t"+str(v)) for k,v in yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8")).get("skill_budgets",{}).items()]')

echo
echo "== A4) 主流程 / 可选适配器脚本齐备且可执行 + 已废止脚本不得回潮 =="
while IFS=$'\t' read -r layer s; do
  [ -n "$s" ] || continue
  f="$SCRIPT_DIR/$s"
  if [ -x "$f" ]; then ok "$layer 脚本可执行 $s"; else bad "$layer 脚本缺失或不可执行 $s"; fi
done < <(python3 -c 'import os,yaml;c=yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"));[print(k+"\t"+x) for k in ("core_scripts","optional_scripts") for x in (c.get(k) or [])]')
while IFS= read -r s; do
  [ -n "$s" ] || continue
  f="$SCRIPT_DIR/$s"
  if [ -e "$f" ] && ! grep -qxF "  - $s" <(python3 -c 'import os,yaml;c=yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"));[print("  - "+x) for k in ("core_scripts","optional_scripts") for x in (c.get(k) or [])]'); then
    bad "脚本未登记分层 $s"
  fi
done < <(find "$SCRIPT_DIR" -maxdepth 1 -type f -name '*.sh' -printf '%f\n' | sort)
while IFS= read -r s; do
  [ -n "$s" ] || continue
  if [ -e "$SCRIPT_DIR/$s" ]; then bad "已废止脚本回潮 $s"; else ok "已废止脚本未回潮 $s"; fi
done < <(python3 -c 'import os,yaml;[print(x) for x in yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"))["forbidden_scripts"]]')

echo
echo "== A5) harness 矩阵完整性 =="
MATRIX="$SCRIPT_DIR/harness-matrix.sh"
if [ ! -x "$MATRIX" ]; then bad "缺 harness-matrix.sh"; else
  while IFS= read -r h; do
    [ -n "$h" ] || continue
    pre="$(bash "$MATRIX" get "$h" slash_prefix 2>/dev/null || true)"
    cmd="$(bash "$MATRIX" get "$h" start_cmd 2>/dev/null || true)"
    dir="$(bash "$MATRIX" get "$h" skills.dir_project 2>/dev/null || true)"
    if [ -n "$pre" ] && [ -n "$cmd" ] && [ -n "$dir" ]; then ok "harness $h（dir=$dir prefix=$pre）"; else bad "harness $h 字段不完整"; fi
    # 启动档可以是自动档，但**必须显式声明**（auto_mode_authorized: true）——
    # 2026-11-17 修：此前机检硬性要求每条 start_cmd 都带自动档参数，等于把
    # 「危险档」定义成合规项；而 team/11-security.md 要求自动档以用户授权为前提，
    # 两者自相矛盾且无人校验授权。现改为：自动档 ⇒ 契约里必须显式登记授权与范围；
    # 未登记 ⇒ FAIL（逼维护者显式表态，而不是默认放开）。
    if printf '%s' "$cmd" | grep -Eq '(^|[ ;])(--dangerously-skip-permissions|--dangerously-bypass-approvals-and-sandbox|--yolo|--auto|--approve|--permission-mode[ =]auto)( |;|$)'; then
      auth="$(python3 -c '
import os,sys,yaml
c=yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"))
h=sys.argv[1]
a=((c.get("harness_authorizations") or {}).get(h) or {})
print("yes" if a.get("auto_mode_authorized") is True else "no")
' "$h")"
      scope="$(python3 -c '
import os,sys,yaml
c=yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"))
h=sys.argv[1]
a=((c.get("harness_authorizations") or {}).get(h) or {})
print((a.get("scope") or "").strip().replace("\n"," "))
' "$h")"
      if [ "$auth" = "yes" ] && [ -n "$scope" ]; then
        ok "harness $h 自动档已登记授权（范围：$scope）"
      else
        bad "harness $h 启动命令带自动档但契约未登记 auto_mode_authorized + scope（见 team/11-security.md 第 3 节）"
      fi
    else
      ok "harness $h 启动命令为非自动档（无需登记授权）"
    fi
  done < <(python3 -c 'import sys,yaml; print("\n".join((yaml.safe_load(open(sys.argv[1],encoding="utf-8")).get("harnesses") or {}).keys()))' "$REPO/apdt-dir/harness_matrix.yaml")
fi

echo
echo "== A5b) harness 运行平台矩阵完整性（runtimes: / ades:，成员带 kind） =="
PLAT="$(bash "$MATRIX" platform-list 2>/dev/null || true)"
if [ -z "$PLAT" ]; then
  bad "platform-list 无输出（矩阵缺 runtimes: / ades: 段）"
else
  while IFS=$'\t' read -r path kind; do
    [ -n "$path" ] || continue
    sec="${path%%/*}"
    case "$sec:$kind" in
      runtimes:pane-runtime|ades:ade) ok "运行平台成员 $path（kind=$kind）" ;;
      *) bad "运行平台成员 $path 的 kind=$kind 与段 $sec 不符" ;;
    esac
  done <<< "$PLAT"
  for sec in runtimes ades; do
    if printf '%s\n' "$PLAT" | grep -q "^$sec/"; then ok "运行平台段 $sec 非空"; else bad "运行平台段 $sec 缺成员"; fi
  done
fi
# 两轴分离：运行平台成员不得混进 harnesses 的 list
for p in herdr orca; do
  if bash "$MATRIX" list | grep -qx "$p"; then bad "运行平台成员 $p 混入 harnesses 列表"; else ok "运行平台成员 $p 未混入 harnesses"; fi
done
# 运行平台适配文档（platform_docs）存在性
while IFS= read -r f; do
  [ -n "$f" ] || continue
  if [ -s "$REPO/apdt-dir/harness/$f" ]; then ok "运行平台适配文档 $f"; else bad "运行平台适配文档缺失或为空：$f"; fi
done < <(python3 -c 'import os,yaml;[print(x) for x in (yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8")).get("platform_docs") or [])]')
# runtime-detect.sh 自测：运行平台判定与 harness 判定正交，unknown 必须 fail-closed
RDETECT="$SCRIPT_DIR/runtime-detect.sh"
if [ -x "$RDETECT" ]; then ok "runtime-detect.sh 可执行"; else bad "runtime-detect.sh 缺失或不可执行"; fi
if [ -x "$RDETECT" ]; then
  rd_case() {
    local var="$1" val="$2" want="$3" wrc="$4" out rc
    out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" "$var=$val" bash "$RDETECT" 2>/dev/null)"; rc=$?
    if [ "$out" = "$want" ] && [ "$rc" = "$wrc" ]; then ok "runtime-detect: $var=$val ⇒ $want（rc=$rc）"; else bad "runtime-detect: $var=$val ⇒ [$out] rc=$rc（期望 $want / $wrc）"; fi
    return 0
  }
  rd_case HERDR_PANE_ID      1-1    herdr  0
  rd_case ORCA_TERMINAL_HANDLE t-1  orca   0
  rd_case APDT_PLATFORM       bogus  ""     2
  none_out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" bash "$RDETECT" 2>/dev/null)"; none_rc=$?
  if [ "$none_out" = "none" ] && [ "$none_rc" = 0 ]; then ok "runtime-detect: 无运行平台标记 ⇒ none（rc=0）"; else bad "runtime-detect: 无运行平台标记应输出 none 且 rc=0（实得 out=$none_out rc=$none_rc）"; fi
  conf_out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" HERDR_PANE_ID=1-1 ORCA_TERMINAL_HANDLE=t-1 bash "$RDETECT" 2>/dev/null)"; conf_rc=$?
  if [ "$conf_out" = "unknown" ] && [ "$conf_rc" = 1 ]; then ok "runtime-detect: 双命中 ⇒ unknown（rc=1，fail-closed）"; else bad "runtime-detect: 双命中应输出 unknown 且 rc=1（实得 out=$conf_out rc=$conf_rc）"; fi
fi

echo
echo "== A6) 技能加载：两轴环境探测 + 无强制初始化 =="
while IFS= read -r skill; do
  skill="${skill% }"; [ -n "$skill" ] || continue
  f="$SKILLS_DIR/$skill/SKILL.md"; [ -f "$f" ] || continue
  if grep -qE '每次加载先做|bash[[:space:]]+.*init-project\.sh' "$f"; then
    bad "技能 $skill 含强制初始化步骤"
  else
    ok "技能 $skill 无强制初始化"
  fi
  if grep -q 'harness-detect\.sh' "$f" && grep -q 'runtime-detect\.sh' "$f"; then
    ok "技能 $skill 含两轴环境探测要求"
  else
    bad "技能 $skill 缺两轴环境探测要求"
  fi
done < <(python3 -c 'import os,yaml;[print(k) for k in yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8"))["skills"]]')

echo
echo "== A6b) 按 harness 加载（一份共性 + 每 harness 一份差异） =="
HARNESS_DIR="$REPO/apdt-dir/harness"
HARNESS_MATRIX="$MATRIX_YAML"
if [ -d "$HARNESS_DIR" ]; then
  for f in $(python3 -c '
import os,yaml
d=yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8")).get("harness_docs") or {}
names=[d.get("readme"), d.get("common")] + list(d.get("per_harness") or [])
print(" ".join(n for n in names if n))'); do
    if [ -s "$HARNESS_DIR/$f" ]; then ok "harness 文件 $f"; else bad "harness 文件缺失或为空：$f"; fi
  done
else
  bad "缺 harness 目录：$HARNESS_DIR"
fi
# 危险沙箱只能显式 opt-in，不能成为默认启动条件。
CODEX_CMD="$(bash "$SCRIPT_DIR/harness-matrix.sh" get codex start_cmd 2>/dev/null || true)"
case "$CODEX_CMD" in
  *danger-full-access*) bad "codex 默认启动不得包含 danger-full-access" ;;
  *) ok "codex 默认启动不含 danger-full-access" ;;
esac

# pi 子代理 agent 定义模板（四份 + README）；install-skills.sh 铺到 <target>/.pi/agents/
PI_AG="$HARNESS_DIR/pi-agents"
if [ -d "$PI_AG" ]; then
  for f in README.md apdt-de.md apdt-ae.md apdt-pde.md apdt-reviewer.md; do
    if [ -s "$PI_AG/$f" ]; then ok "pi agent 定义 $f"; else bad "pi agent 定义缺失或为空：$f"; fi
  done
  # 每份定义都必须用白名单形态（inheritSkills: false + skills:），否则「精确注入」退化为「全量继承」
  for f in "$PI_AG"/apdt-*.md; do
    b="$(basename "$f")"
    if grep -q '^inheritSkills: false' "$f" && grep -q '^skills:' "$f"; then ok "pi agent $b 用白名单（inheritSkills: false + skills:）"; else bad "pi agent $b 缺 inheritSkills: false 或 skills:"; fi
  done
else
  bad "缺 pi agent 定义目录：$PI_AG"
fi
# install-skills.sh 必须会把模板铺到 .pi/agents/
if grep -q '\.pi/agents' "$SCRIPT_DIR/install-skills.sh"; then ok "install-skills.sh 铺 .pi/agents"; else bad "install-skills.sh 未铺 .pi/agents"; fi

# harness 名集合：契约 per_harness ↔ 矩阵 key（两处必须一一对应）
declared="$(python3 -c '
import os,yaml
d=yaml.safe_load(open(os.environ["APDT_CONTRACT_YAML"],encoding="utf-8")).get("harness_docs") or {}
print(" ".join(sorted(x[:-3] for x in (d.get("per_harness") or []) if x.endswith(".md"))))')"
from_matrix="$(python3 -c '
import sys,yaml
print(" ".join(sorted((yaml.safe_load(open(sys.argv[1],encoding="utf-8")).get("harnesses") or {}).keys())))' "$HARNESS_MATRIX")"
if [ "$declared" = "$from_matrix" ]; then ok "harness 差异文件与矩阵 key 一致（$declared）"; else bad "harness 差异文件与矩阵 key 不一致：契约=[$declared] 矩阵=[$from_matrix]"; fi
# 技能加载不要求 harness 检测；仅适配器自身需要自测。
# 检测脚本自测：六 harness + 未知（未知必须 rc=1，不得沉默默认）
DETECT="$SCRIPT_DIR/harness-detect.sh"
if [ -x "$DETECT" ]; then ok "harness-detect.sh 可执行"; else bad "harness-detect.sh 缺失或不可执行"; fi
detect_case() {
  local argv="$1" want="$2" out rc
  out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" APDT_PANE_ARGV="$argv" APDT_DETECT_NO_PARENT=1 bash "$DETECT" 2>/dev/null)"; rc=$?
  if [ "$out" = "$want" ]; then ok "harness-detect: [$argv] ⇒ $want"; else bad "harness-detect: [$argv] ⇒ [$out]（期望 $want）"; fi
  return 0
}
if [ -x "$DETECT" ]; then
  while IFS= read -r h; do
    [ -n "$h" ] && detect_case "$h" "$h"
  done < <(python3 -c 'import sys,yaml; print("\n".join((yaml.safe_load(open(sys.argv[1],encoding="utf-8")).get("harnesses") or {}).keys()))' "$HARNESS_MATRIX")
  detect_case "node /x/bin/cbc -c" codebuddy
  unknown_out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" APDT_PANE_ARGV="/usr/bin/vim" APDT_DETECT_NO_PARENT=1 bash "$DETECT" 2>/dev/null)"; unknown_rc=$?
  if [ "$unknown_out" = "unknown" ] && [ "$unknown_rc" = 1 ]; then ok "harness-detect: 判不出 ⇒ unknown（rc=1）"; else bad "harness-detect: 判不出时应输出 unknown 且 rc=1（实得 out=$unknown_out rc=$unknown_rc）"; fi
fi
# cbc / codebuddy pane 门铃直发判据（只认目标 pane 的 argv，不读发方 $APDT_HARNESS）
LIB="$SCRIPT_DIR/lib-apdt.sh"
if [ -f "$LIB" ]; then
  cbc_case() {
    local argv="$1" want="$2" rc
    APDT_PANE_ARGV="$argv" bash -c '. "$1"; apdt_pane_is_cbc probe >/dev/null 2>&1' _ "$LIB"; rc=$?
    if [ "$rc" = "$want" ]; then ok "apdt_pane_is_cbc: [$argv] ⇒ rc=$rc"; else bad "apdt_pane_is_cbc: [$argv] ⇒ rc=$rc（期望 $want）"; fi
    return 0
  }
  cbc_case "node /x/bin/cbc -c"                       0
  cbc_case "/x/bin/codebuddy --permission-mode auto" 0
  cbc_case "node /x/bin/pi --approve"                1
  cbc_case "/usr/bin/vim"                            1
else
  bad "缺 lib-apdt.sh，cbc 门铃判据无法自测"
fi
# 收件箱方向矩阵自测（BACKLOG A5）：ops/comms.md 的允许方向表必须由 send-msg.sh 强制，
# 非法方向 rc=2 且不落盘。用 --check-dir，只跑校验、无副作用。
SEND="$SCRIPT_DIR/send-msg.sh"
dir_case() {
  local to="$1" from="$2" want="$3" rc
  bash "$SEND" "$to" "$from" probe /dev/null --check-dir >/dev/null 2>&1; rc=$?
  if [ "$rc" = "$want" ]; then ok "send-msg 方向: $from -> $to ⇒ rc=$rc"; else bad "send-msg 方向: $from -> $to ⇒ rc=$rc（期望 $want）"; fi
  return 0
}
if [ -f "$SEND" ]; then
  # 用户裁定：开发线默认由 SPEC 启动，但 apdt-dir 仍可向 apdt-dm 派单（方向合法）。
  dir_case apdt-dm       apdt-dir         0
  dir_case apdt-am       apdt-dir         0
  dir_case apdt-dir   apdt-dm             0
  dir_case apdt-dir   apdt-am             0
  dir_case apdt-dm       apdt-dm-helper      0
  dir_case apdt-dir   apdt-dir-helper  0
  # 退役的 apdt-dl{n} 不得复活：作为收方或发方都应被拒
  dir_case apdt-dl1      apdt-dir         2
  dir_case apdt-dir   apdt-dl1            2
  dir_case apdt-am       apdt-dm             2
  dir_case apdt-dm       apdt-am             2
  dir_case apdt-tm       apdt-dir            0
  dir_case apdt-dir      apdt-tm             0
  dir_case apdt-tm       apdt-dm             2
  dir_case apdt-dm       apdt-tm             2
  dir_case apdt-dm       apdt-dm             2
else
  bad "缺 send-msg.sh，方向矩阵无法自测"
fi

echo
echo "== A6c) pi agent 白名单可注入性 =="
# pi 的 skills 白名单不能包含会被 disable-model-invocation 过滤的技能。
# 找不到技能时只 WARN；可选辅助技能不构成核心安装依赖。
A6C_OUT="$(python3 - "$REPO" "$ROOT" <<'PYSK'
import os, re, sys, glob
repo, root = sys.argv[1], sys.argv[2]
home = os.path.expanduser("~")
roots = [
    os.path.join(root, ".agents", "skills"),
    os.path.join(repo, ""),
    os.path.join(home, ".agents", "skills"),
    os.path.join(home, ".pi", "agent", "skills"),
]

def find(name):
    for r in roots:
        p = os.path.join(r, name, "SKILL.md")
        if os.path.isfile(p):
            return p
    p = os.path.join(repo, name, "SKILL.md")
    return p if os.path.isfile(p) else None

for f in sorted(glob.glob(os.path.join(repo, "apdt-dir", "harness", "pi-agents", "apdt-*.md"))):
    txt = open(f, encoding="utf-8").read()
    m = re.search(r"^skills:\s*(.+)$", txt, re.M)
    base = os.path.basename(f)
    if not m:
        print("WARN\t%s\t(no skills field)" % base)
        continue
    for n in [x.strip() for x in m.group(1).split(",") if x.strip()]:
        p = find(n)
        if not p:
            print("WARN\t%s\t%s\tnot installed in this environment" % (base, n))
            continue
        head = open(p, encoding="utf-8").read()[:1200]
        if re.search(r"^disable-model-invocation:\s*true", head, re.M):
            print("FAIL\t%s\t%s\tfiltered by disable-model-invocation (move to prompt path)" % (base, n))
        else:
            print("OK\t%s\t%s" % (base, n))
PYSK
)"
a6c_fail=0
while IFS=$'\t' read -r st who what extra; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "pi agent $who: $what 可注入" ;;
    WARN) ok "pi agent $who: $what 跳过（$extra）" ;;
    FAIL) bad "pi agent $who: $what —— $extra"; a6c_fail=1 ;;
  esac
done <<< "$A6C_OUT"
[ "$a6c_fail" = 0 ] || fail=1

echo
echo "== A6e) 第三方技能落点（可选适配器，缺失只 WARN） =="
A6E_OUT="$(python3 - "$REPO" "$CONTRACT_YAML" <<'PYSK'
import os, sys, yaml, subprocess
repo, contract = sys.argv[1], sys.argv[2]
home = os.path.expanduser("~")
c = yaml.safe_load(open(contract, encoding="utf-8"))
tp = c.get("third_party_skills") or {}
names = tp.get("names") or []
explicit = set(tp.get("explicit_only") or [])
matrix = os.path.join(repo, "apdt-dir", "scripts", "harness-matrix.sh")

def matrix_get(h, field):
    try:
        return subprocess.check_output(["bash", matrix, "get", h, field], text=True).strip()
    except Exception:
        return ""

dirs = []
for h in ("codebuddy", "claude", "codex", "hermes", "opencode", "pi"):
    d = matrix_get(h, "skills.dir_user")
    if d and d not in dirs:
        dirs.append(d)
    if h == "opencode":
        e = matrix_get(h, "skills.dir_project_extra")
        if e and e not in dirs:
            dirs.append(e)

for rel in dirs:
    d = os.path.join(home, rel)
    for n in names:
        p = os.path.join(d, n, "SKILL.md")
        if not os.path.isfile(p):
            print("WARN\t%s\t%s\tnot linked" % (rel, n))
            continue
        oa = os.path.join(os.path.dirname(os.path.realpath(p)), "agents", "openai.yaml")
        if n in explicit and os.path.isfile(oa) and "allow_implicit_invocation: false" in open(oa, encoding="utf-8", errors="ignore").read():
            print("WARN\t%s\t%s\tstill explicit-only" % (rel, n))
        else:
            print("OK\t%s\t%s" % (rel, n))
PYSK
)"
while IFS=$'\t' read -r st who what extra; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "第三方技能 $who/$what 已落点" ;;
    WARN) ok "第三方技能 $who/$what 跳过（$extra）" ;;
  esac
done <<< "$A6E_OUT"

echo
echo "== A6f) 角色必用第三方技能（B 增强版，硬 FAIL） =="
# 从契约 role_skills 读映射，逐角色校验 SKILL.md 的「必用」声明行含：每个必用技能名 +
# 降级标记 + 分平台调用引用。
# 与 A6e（落点、只 WARN）互补：A6e 管「技能在不在机器里」，A6f 管「角色有没有被明确要求用」。
#
# 匹配口径（2026-11-17 修）：原先用 `name not in text` 裸子串 —— 任何提及都算通过，
# 否定句（「本角色不需要 code-review」）照样 PASS；且 `rea` 会被 `research`／`already`
# 等词顺带满足。现改为：取「必用」声明**子句**（到第一个全角括号前）里的反引号 token
# 集合，按集合成员精确比对 —— 否定句不在该子句，同一行后半句的提及也不能顶替声明。
A6F_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" <<'PYSK'
import os, re, sys, yaml
skills_dir, contract = sys.argv[1], sys.argv[2]
c = yaml.safe_load(open(contract, encoding="utf-8"))
rs = (c.get("third_party_skills") or {}).get("role_skills")
if rs is None:
    print("FAIL\t-\t契约缺 third_party_skills.role_skills")
else:
    for role, names in rs.items():
        f = os.path.join(skills_dir, role, "SKILL.md")
        if not os.path.isfile(f):
            print("FAIL\t%s\t缺 SKILL.md" % role); continue
        t = open(f, encoding="utf-8").read()
        # 声明行：边界段里含「必用」的那一条（角色正文用固定措辞「必用」标注必用技能）
        decl = [ln for ln in t.splitlines() if "必用" in ln]
        if not decl:
            print("FAIL\t%s\tSKILL.md 无「必用」声明行" % role); continue
        tokens = set()
        for ln in decl:
            # 只认「必用」声明子句；同一行后面解释转发链时再提到技能名，不能顶替声明。
            clause = ln.split("（", 1)[0]
            tokens.update(re.findall(r"`([^`]+)`", clause))
        miss = [n for n in names if n not in tokens]
        if miss:
            print("FAIL\t%s\t必用声明行缺 %s（现有 token：%s）"
                  % (role, ",".join(miss), ",".join(sorted(tokens)) or "空")); continue
        if "[SKILL_UNAVAILABLE]" not in t:
            print("FAIL\t%s\tSKILL.md 缺 [SKILL_UNAVAILABLE] 降级" % role); continue
        if "07b-dispatch.md" not in t:
            print("FAIL\t%s\tSKILL.md 缺分平台调用引用 07b-dispatch.md" % role); continue
        print("OK\t%s\t%s" % (role, ",".join(names) or "(无必用技能，含降级与分平台)"))
PYSK
)"
a6f_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "角色 $who 必用技能：$what" ;;
    FAIL) bad "角色 $who：$what"; a6f_fail=1 ;;
  esac
done <<< "$A6F_OUT"
[ "$a6f_fail" = 0 ] || fail=1

echo
echo "== A6g) pi 子代理模板 skills 白名单覆盖 role_skills（硬 FAIL） =="
# inheritSkills: false 时子代理以 --no-skills 启动，skills: 是白名单而非附加项；
# 漏列等于子代理不知道该技能存在（如 apdt-de 缺 tdd/implement/code-review）。
A6G_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" <<'PYAG'
import os, sys, re, yaml
skills_dir, contract = sys.argv[1], sys.argv[2]
c = yaml.safe_load(open(contract, encoding="utf-8"))
tp = c.get("third_party_skills") or {}
rs = tp.get("role_skills") or {}
names = set(tp.get("names") or [])
tdir = os.path.join(skills_dir, "apdt-dir", "harness", "pi-agents")
if not os.path.isdir(tdir):
    print("WARN\t-\t无 pi-agents 目录（copy 安装可能未带），跳过")
    sys.exit(0)
for fn in sorted(os.listdir(tdir)):
    if not fn.endswith(".md") or fn == "README.md":
        continue
    role = fn[:-3]
    if role not in rs:
        print("WARN\t%s\t契约无该角色 role_skills，跳过" % role); continue
    text = open(os.path.join(tdir, fn), encoding="utf-8").read()
    m = re.search(r"^---\n(.*?)\n---", text, re.S)
    if not m:
        print("FAIL\t%s\t缺 frontmatter" % role); continue
    line = next((l for l in m.group(1).splitlines() if l.strip().startswith("skills:")), "")
    listed = [x.strip() for x in line.split(":", 1)[1].split(",") if x.strip()] if line else []
    # 只校验契约 names 里的技能：rea 之类未纳入安装清单的条目不在白名单要求内。
    want = [role] + [n for n in rs.get(role, []) if n in names]
    miss = [n for n in want if n not in listed]
    if miss:
        print("FAIL\t%s\t白名单缺 %s（现有 %s）" % (role, ",".join(miss), ",".join(listed) or "空"))
    else:
        print("OK\t%s\t%s" % (role, ",".join(listed)))
PYAG
)"
a6g_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "pi 模板 $who 白名单：$what" ;;
    WARN) echo "WARN pi 模板 $who：$what" ;;
    FAIL) bad "pi 模板 $who：$what"; a6g_fail=1 ;;
  esac
done <<< "$A6G_OUT"
[ "$a6g_fail" = 0 ] || fail=1

echo
echo "== A6h) 评审基线 / 可执行静态门 / 安全边界 =="
# 三条结构断言，都是「产物存在且带必需字段」，不是固定措辞：
#   1) references/<lang>.md 齐备，且文件头有来源 URL、获取日期、许可证（离线可审计）
#   2) reviewer 技能必须调用 review-gate.sh（静态门是可执行命令，不是描述）
#   3) 安全边界文档存在且被 team.md 引用
A6H_OUT="$(python3 - "$SKILLS_DIR" "$REPO" "$CONTRACT_YAML" <<'PYBASE'
import os, re, sys, yaml
skills_dir, repo, contract = sys.argv[1:4]
c = yaml.safe_load(open(contract, encoding="utf-8"))
names = c.get("reviewer_baselines") or []
sec = c.get("security_doc") or ""
base_roots = [os.path.join(skills_dir, "apdt-reviewer", "references"),
              os.path.join(repo, "apdt-reviewer", "references")]

for n in names:
    p = next((os.path.join(r, n + ".md") for r in base_roots
              if os.path.isfile(os.path.join(r, n + ".md"))), None)
    if not p:
        print("FAIL\t基线缺失\t%s.md" % n); continue
    size = os.path.getsize(p)
    if size < 8000:
        print("FAIL\t基线过小\t%s.md（%d B，疑似抓取失败）" % (n, size)); continue
    head = open(p, encoding="utf-8").read()[:1200]
    miss = []
    if not re.search(r"^> 来源: https?://", head, re.M): miss.append("来源 URL")
    if not re.search(r"^> 获取日期: \d{4}-\d{2}-\d{2}$", head, re.M): miss.append("获取日期")
    if not re.search(r"^> 许可证: \S", head, re.M): miss.append("许可证")
    if miss:
        print("FAIL\t基线缺字段\t%s.md 缺 %s" % (n, "、".join(miss)))
    else:
        print("OK\t基线\t%s.md（%d B）" % (n, size))

checklist = next((os.path.join(r, "CHECKLIST.md") for r in base_roots
                  if os.path.isfile(os.path.join(r, "CHECKLIST.md"))), None)
print(("OK\t清单\tCHECKLIST.md" if checklist else "FAIL\t清单缺失\tCHECKLIST.md"))

rv = os.path.join(skills_dir, "apdt-reviewer", "SKILL.md")
if not os.path.isfile(rv):
    print("FAIL\treviewer 技能缺失\t%s" % rv)
else:
    t = open(rv, encoding="utf-8").read()
    miss = [k for k in ("review-gate.sh", "references/") if k not in t]
    if miss:
        print("FAIL\treviewer 未接可执行门\t缺 %s" % "、".join(miss))
    else:
        print("OK\t可执行门\treviewer 调用 review-gate.sh + 本地 references/")

if sec:
    sp = os.path.join(repo, "apdt-dir", sec)
    if not os.path.isfile(sp):
        print("FAIL\t安全边界缺失\t%s" % sec)
    else:
        team = os.path.join(repo, "apdt-dir", "team.md")
        linked = os.path.isfile(team) and "11-security.md" in open(team, encoding="utf-8").read()
        print(("OK\t安全边界\t%s" % sec) if linked else
              "FAIL\t安全边界未被引用\tteam.md 未链接 11-security.md")
PYBASE
)"
a6h_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "$who：$what" ;;
    FAIL) bad "$who：$what"; a6h_fail=1 ;;
  esac
done <<< "$A6H_OUT"
[ "$a6h_fail" = 0 ] || fail=1

echo
echo "== A6i) 产品 / 调研链与工作区职责 =="
# 断言口径（2026-11-17 改）：原先用固定中文句子（如「不撰写最终调研报告」「起草 PRD」）
# 判定职责是否覆盖 —— 与契约头「不使用固定措辞作为内容正确性的断言」自相矛盾：
# 换个说法就假 FAIL，措辞对了也证明不了职责真的落到位。现改为两类结构断言：
#   ① 归属断言：契约 workflow_contract.artifact_owners 声明每个产物目录的唯一权威写者；
#      写者必须提到该目录，**其他角色不许提到**（提到 = 越权代写）。
#   ② 覆盖断言：契约 workflow_contract.flow_keywords 给同义关键词集合；
#      角色命中任一即算覆盖该职责，不锁定整句。
# 内容是否真正做对由评审与测试验证（见 team/09-check.md），机检只管结构事实。
A6I_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" "$MATRIX_YAML" <<'PYFLOW'
import os, sys, yaml
skills_dir, contract_path, matrix_path = sys.argv[1:4]
contract = yaml.safe_load(open(contract_path, encoding="utf-8"))
matrix = yaml.safe_load(open(matrix_path, encoding="utf-8"))
flow = contract.get("workflow_contract") or {}

def text(role):
    path = os.path.join(skills_dir, role, "SKILL.md")
    try:
        return open(path, encoding="utf-8").read()
    except OSError:
        return ""

roles = {r: text(r) for r in ("apdt-dir", "apdt-am", "apdt-ae", "apdt-pde", "apdt-dm", "apdt-de", "apdt-reviewer", "apdt-tm", "apdt-te")}
am, ae, director, pde, dm = (roles[k] for k in ("apdt-am", "apdt-ae", "apdt-dir", "apdt-pde", "apdt-dm"))
research_dir = flow.get("research_dir", "")
proposal = flow.get("research_report_heading", "")
kw = flow.get("flow_keywords") or {}

def covered(body, key):
    """职责覆盖：命中 flow_keywords[key] 任一同义关键词即算覆盖。"""
    words = kw.get(key) or []
    return any(w in body for w in words)

checks = []

# ---- ① 归属断言：产物目录的唯一权威写者 ----
# 契约声明每个产物目录的唯一写者；写者必须在自己的 SKILL.md 里点名该目录
# （角色知道自己的产物落在哪，是可执行性的一部分）。
# **不**反向断言「其他角色不许提到该目录」—— 交接时引用上游产物路径是合法的
# （DIR 批 SPEC、DM 收 SPEC 路径），反向断言会把正常交接判成越权。
owners = flow.get("artifact_owners") or {}
for artifact, owner in owners.items():
    checks.append((
        "归属 %s→%s" % (artifact, owner),
        artifact in roles.get(owner, ""),
    ))
# 写者必须是契约登记的角色（数据一致性）。
# 2026-11-18 改：原实现拿 owner→artifact 算「重复写者」，等价于要求「一人只能拥有一个产物目录」，
# 测试线上线后 tm 同时拥有 plan/case/report/tests/e2e 四个目录，该断言直接假 FAIL。
# 现在断言真正的不变量：写者已登记、且同一产物不在两处重复声明（dict 键天然唯一，故只查登记）。
registered = set((contract.get("skills") or {}).keys())
for artifact, owner in owners.items():
    checks.append(("写者已登记 %s" % artifact, owner in registered))

# ---- ② 覆盖断言：职责关键词 ----
checks += [
    ("研究目录", research_dir == "docs/analyst" and research_dir in am),
    ("AE 并行", flow.get("research_parallel_agents") == "apdt-ae" and "apdt-ae" in am and covered(am, "parallel")),
    ("Proposal", proposal == "Proposal" and proposal in am and proposal in pde),
    # AE 只产出证据件，不写最终调研报告：报告目录与 Proposal 不该由 AE 认领
    ("AE 不代写报告", research_dir not in ae and "AM" in ae),
    ("PRD 责任", flow.get("prd_owner") == "apdt-dir" and "PRD" in director),
    ("SPEC 输入", flow.get("spec_owner") == "apdt-pde" and "PRD" in pde and "to-spec" in pde and proposal in pde),
    ("SPEC 审批", flow.get("spec_approver") == "apdt-dir" and covered(director, "approve") and "apdt-dm" in director),
    ("DM 输入", covered(dm, "approved_input") and "SPEC" in dm),
    ("Worktree 归 DM", flow.get("worktree_creator") == "apdt-dm" and "worktree.sh" in dm),
    ("GitLab 完成", flow.get("git_remote") == "gitlab" and "gitlab" in dm.lower()
     and "`DONE`" in dm and "merge_commit" in dm and "review_commit" in dm),
]
checks += [
    ("PRD 用户批准", flow.get("prd_approver") == "user" and "用户" in director and "用户" in pde),
]
for op in ("merge", "push", "rollback", "release"):
    checks.append(("%s 仅归 DM" % op, flow.get(op + "_owner") == "apdt-dm"))
android = ((contract.get("third_party_skills") or {}).get("conditional_skills") or {}).get("android_project") or {}
for role in android.get("roles") or []:
    body = roles.get(role, "")
    checks.append(("Android 条件依赖 %s" % role,
                   "android-cli" in body and "Android skills" in body and "platform-tools" in body))
artifact_dirs = matrix.get("artifact_dirs") or []
checks.append(("默认产物目录", all(
    path in artifact_dirs
    for path in (research_dir, "docs/pd/prd", "docs/pd/spec", "docs/dev/tickets")
)))
# 测试线目录也从契约读，不另写一份：测试件目录与用例代码目录都必须在 artifact_dirs。
test_c = flow.get("test_contract") or {}
test_dirs = list((test_c.get("dirs") or {}).values()) + [test_c.get("code_dir") or ""]
checks.append(("测试产物目录", all(d in artifact_dirs for d in test_dirs if d)))
if flow.get("hardware_exit_required_after_test"):
    discipline = open(os.path.join(os.path.dirname(contract_path), "team", "07-discipline.md"), encoding="utf-8").read()
    implementer = roles["apdt-de"]
    reviewer = roles["apdt-reviewer"]
    checks.append(("硬件测试退出", all(
        covered(body, key)
        for body, key in (
            (discipline, "test_exit"),
            (implementer, "test_exit"),
            (dm, "test_exit"),
            (reviewer, "no_pass_without_evidence"),
        )
    )))

# ---- ③ 调研渠道扫描与可复用分档（2026-11-18） ----
# 需求调研不止 GitHub：渠道清单是数据（契约 `research_channels`），这里逐 channel 断言
# token 出现在 AM 正文（AM 负责把 8 个渠道全部拆给 AE），并断言 AE 承接执行与留痕职责；
# 「现成可用 / 接近可借鉴 / 仅思路」三档由 AM 复核后给出，纳入覆盖断言。
# 走关键词集合与 token 精确匹配，不锁定整句 —— 措辞可变，渠道与分档不可省。
chans = flow.get("research_channels") or []
checks.append(("调研渠道已声明", bool(flow.get("research_channels_required")) and len(chans) >= 6))
for ch in chans:
    if not isinstance(ch, dict):
        checks.append(("调研渠道条目非法", False)); continue
    tok = ch.get("token") or ""
    checks.append(("渠道 %s" % (ch.get("name") or "?"), bool(tok) and tok in am))
checks.append(("AE 执行渠道扫描", "渠道" in ae and ("留痕" in ae or "检索式" in ae)))
for tier in (kw.get("reuse_tiers") or []):
    checks.append(("可复用分档 %s" % tier, tier in am))

for name, passed in checks:
    print(("OK" if passed else "FAIL") + "\t" + name)
PYFLOW
)"
a6i_fail=0
while IFS=$'\t' read -r st what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK) ok "流程 $what" ;;
    FAIL) bad "流程 $what"; a6i_fail=1 ;;
  esac
done <<< "$A6I_OUT"
[ "$a6i_fail" = 0 ] || fail=1

echo
echo "== A6k) 测试线：契约 / 命名 / 闭环 / 权限边界（硬 FAIL） =="
# 测试线（tm/te）只产证据不产裁决，所以机检只断言**结构事实**：
#   k1 契约完整性：设计/执行/发起/派发人齐备，gate 取值合法且默认 advisory，flake 重跑≥ 1；
#   k2 角色关键词：从契约 test_contract.keywords 读集合，tm/te 各命中就算覆盖（不锁整句）；
#   k3 提交权与回报线用**正向事实**断言（tm 必须点名 apdt-dm、te 必须点名 apdt-tm），
#      不用 “不得出现 merge_commit” 这种负向子串 —— 禁止句本身就会命中（A6f 已踩过这个坑）；
#   k4 文件名：仅 cross-tickets/cross-spec；tests/e2e 只是通用代码目录；
#   k5 闭环：计划含用例、报告回指计划与 SHA；逐 tier 校验 SPEC/PRD 来源和 cross-spec 真实 SPEC 集；
#      integration handoff 校验命名、READY、完整 SHA 与必需字段。
#   目录不存在则 SKIP（未启用测试线的项目不被这条拖红）。
A6K_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" "$ROOT" <<'PYTK'
import os, re, sys, yaml
skills_dir, contract_path, root = sys.argv[1:4]
c = yaml.safe_load(open(contract_path, encoding="utf-8"))
flow = c.get("workflow_contract") or {}
tc = flow.get("test_contract") or {}
gate = tc.get("gate") or {}
execution = tc.get("execution") or {}
naming = tc.get("naming") or {}
tier_values = naming.get("tier_values") or ["cross-tickets", "cross-spec"]
rows = []
def emit(st, name):
    rows.append("%s\t%s" % (st, name))

def body(role):
    try:
        return open(os.path.join(skills_dir, role, "SKILL.md"), encoding="utf-8").read()
    except OSError:
        return ""

# ---- k1 契约完整性 ----
emit("OK" if tc.get("design_owner") and tc.get("exec_owner") else "FAIL", "契约 测试线角色")
line_dispatcher = tc.get("line_dispatcher") or tc.get("dispatcher")
emit("OK" if line_dispatcher == "apdt-dir" else "FAIL", "契约 测试线发起人 DIR")
emit("OK" if tc.get("te_dispatcher") == "apdt-tm" else "FAIL", "契约 TE 派发人 TM")
emit("OK" if ((c.get("skills") or {}).get("apdt-tm") or {}).get("kind") == "pane" else "FAIL",
     "契约 apdt-tm 为 pane（要派 TE，不能是 subagent）")
emit("OK" if gate.get("judge") == "apdt-dm" else "FAIL", "契约 裁决人为 DM")
emit("OK" if gate.get("default") in (gate.get("allowed") or []) else "FAIL", "契约 门禁取值范围")
emit("OK" if gate.get("default") == "advisory" else "FAIL", "契约 默认 advisory")
emit("OK" if int((execution.get("flaky") or {}).get("retries") or 0) >= 1 else "FAIL", "契约 flake 重跑次数")
tiers = tc.get("tiers") or {}
emit("OK" if set(tiers) == {"cross-tickets", "cross-spec"} and set(tier_values) == set(tiers) else "FAIL",
     "契约 仅 cross-tickets/cross-spec")
emit("OK" if (tiers.get("cross-tickets") or {}).get("derived_from") == "spec"
     and (tiers.get("cross-spec") or {}).get("derived_from") == "prd" else "FAIL", "契约 tier 来源")
emit("OK" if tc.get("default_tier") == "cross-tickets" else "FAIL", "契约 默认 cross-tickets")
handoff = tc.get("integration_handoff") or {}
emit("OK" if handoff.get("writer") == "apdt-dm" and handoff.get("reader") == "apdt-tm"
     and handoff.get("dispatcher") == "apdt-dir" and handoff.get("direct_dm_tm_allowed") is False else "FAIL",
     "契约 integration handoff 单线")
emit("OK" if handoff.get("atomic_write") is True and handoff.get("ready_status") == "READY"
     and set(handoff.get("required_fields") or []) >= {"seq", "spec_version", "status", "merge_commit"} else "FAIL",
     "契约 handoff 原子 READY 字段")
emit("OK" if execution.get("worktree") == "per_te" and execution.get("worktree_creator") == "apdt-tm"
     and execution.get("base") == "merge_commit" and execution.get("lifecycle") == "serial"
     and execution.get("evidence_root") == "main_tree" else "FAIL", "契约 每 TE worktree 生命周期")

# ---- k2 + k3 角色正文 ----
kw = tc.get("keywords") or {}
for role in (tc.get("design_owner"), tc.get("exec_owner")):
    t = body(role or "")
    if not t:
        emit("FAIL", "角色 %s 缺 SKILL.md" % role); continue
    for key, words in kw.items():
        emit("OK" if any(w in t for w in (words or [])) else "FAIL",
             "角色 %s 覆盖 %s" % (role, key))
    permit = {"apdt-tm": "apdt-dm", "apdt-te": "apdt-tm"}.get(role)
    if permit:
        emit("OK" if permit in t else "FAIL", "角色 %s 点名 %s（权限/回报线）" % (role, permit))
emit("OK" if tc.get("design_owner") in body(tc.get("exec_owner") or "") else "FAIL",
     "te 只向 tm 回报")

# ---- k4 + k5 文件系统（仅当项目真的建了测试目录）----
tier_kinds = set(naming.get("tier_kinds") or ["tp", "tr"])
tier_alt = "|".join(re.escape(x) for x in tier_values)
TIER_RE = re.compile(
    r"^\d{2,}\.(tp|tr)\d{2}-(%s)-[^-\s./]+(?:-[^-\s./]+)*-\d{6}-\d{4}-V\d+\.md$" % tier_alt
)
CASE_RE = re.compile(r"^\d{2,}\.tc\d{2}-[^-\s./]+(?:-[^-\s./]+)*-\d{6}-\d{4}-V\d+\.md$")
CODE_RE = re.compile(r"\d{2,}\.tc\d{2}")
case_list_in_plan = tc.get("case_list_in_plan", True)
case_dir_optional = tc.get("case_dir_optional", True)
report_cases_from_plan = tc.get("report_cases_from_plan", True)
test_root = os.path.join(root, "docs", "test")
if not os.path.isdir(test_root):
    emit("SKIP", "无 docs/test（未启用测试线）")
else:
    ids_by_kind, bad = {}, []
    plan_dir = os.path.join(test_root, "plan")
    report_dir = os.path.join(test_root, "report")
    case_dir = os.path.join(test_root, "case")

    # 计划与报告是必需目录；case 目录可选（用例清单在计划内）。
    for kind_dir, kind in (("plan", "tp"), ("report", "tr")):
        d = os.path.join(test_root, kind_dir)
        if not os.path.isdir(d):
            emit("FAIL", "缺目录 docs/test/%s" % kind_dir); continue
        for fn in sorted(os.listdir(d)):
            if not fn.endswith(".md") or fn == "quarantine.md":
                continue
            m = (TIER_RE if kind in tier_kinds else CASE_RE).match(fn)
            if not m:
                bad.append("docs/test/%s/%s" % (kind_dir, fn)); continue
            ids_by_kind.setdefault(kind, []).append(fn.split("-")[0])

    if os.path.isdir(case_dir):
        for fn in sorted(os.listdir(case_dir)):
            if not fn.endswith(".md") or fn == "quarantine.md":
                continue
            if not CASE_RE.match(fn):
                bad.append("docs/test/case/%s" % fn); continue
            ids_by_kind.setdefault("tc", []).append(fn.split("-")[0])
    elif case_dir_optional:
        emit("OK", "docs/test/case 可选（用例清单在计划内）")
    else:
        emit("FAIL", "缺目录 docs/test/case")
    emit("FAIL" if bad else "OK", "文件名 %s" % (",".join(bad) if bad else "全部合规"))

    def read_md(d):
        out = {}
        if not os.path.isdir(d):
            return out
        for fn in sorted(os.listdir(d)):
            if not fn.endswith(".md") or fn == "quarantine.md":
                continue
            try:
                out[fn] = open(os.path.join(d, fn), encoding="utf-8").read()
            except OSError:
                pass
        return out

    plans = read_md(plan_dir)
    reports = read_md(report_dir)
    plan_tc, report_tc = set(), set()
    no_cases = []
    for fn, txt in plans.items():
        if not TIER_RE.match(fn) or ".tp" not in fn:
            continue
        ids = set(re.findall(r"\b\d{2,}\.tc\d{2}\b", txt))
        if not ids:
            no_cases.append(fn)
        plan_tc |= ids
    for fn, txt in reports.items():
        if not TIER_RE.match(fn) or ".tr" not in fn:
            continue
        report_tc |= set(re.findall(r"\b\d{2,}\.tc\d{2}\b", txt))
    if case_list_in_plan:
        emit("FAIL" if no_cases else "OK",
             "计划含用例清单 %s" % (",".join(no_cases) if no_cases else "均含 tc id"))
    else:
        emit("SKIP", "契约 case_list_in_plan=false，跳过计划用例清单")

    case_tc = set(ids_by_kind.get("tc") or [])
    blob = "\n".join(list(plans.values()) + list(reports.values()))
    missing = [i for i in sorted(case_tc) if i not in blob]
    emit("FAIL" if missing else "OK",
         "用例引用闭环 %s" % (",".join(missing) if missing else "全部被引用"))
    if report_cases_from_plan:
        orphan = [i for i in sorted(report_tc) if i not in plan_tc]
        emit("FAIL" if orphan else "OK",
             "报告用例回指计划 %s" % (",".join(orphan) if orphan else "全部在计划内"))
    else:
        emit("SKIP", "契约 report_cases_from_plan=false，跳过报告回指")

    noref = []
    for fn, txt in reports.items():
        if not TIER_RE.match(fn) or ".tr" not in fn:
            continue
        if not re.search(r"\b(?:[0-9a-f]{40}|(?=[0-9a-f]*[a-f])[0-9a-f]{7,39})\b", txt):
            noref.append(fn)
    emit("FAIL" if noref else "OK",
         "报告实跑 ref %s" % (",".join(noref) if noref else "均含 SHA"))

    # 逐 tier 校验派生源：cross-tickets=同号 SPEC；cross-spec=PRD 链号 + 至少两个真实 SPEC。
    spec_dir = os.path.join(root, "docs", "pd", "spec")
    prd_dir = os.path.join(root, "docs", "pd", "prd")
    spec_files = sorted(os.listdir(spec_dir)) if os.path.isdir(spec_dir) else []
    prd_files = sorted(os.listdir(prd_dir)) if os.path.isdir(prd_dir) else []
    spec_seqs = {x.split("-", 1)[0] for x in spec_files if re.match(r"^\d{2,}-spec-", x)}
    nosrc, badrefs = [], []
    for fn, txt in plans.items():
        m = TIER_RE.match(fn)
        if not m or ".tp" not in fn:
            continue
        seq, tier = fn.split(".", 1)[0], m.group(2)
        if tier == "cross-tickets":
            if not any(x.startswith(seq + "-spec-") for x in spec_files): nosrc.append(fn)
        elif tier == "cross-spec":
            if not any(x.startswith(seq + "-prd-") for x in prd_files): nosrc.append(fn)
            refs = set(re.findall(r"\b(\d{2,})-spec-[-\w]+", txt))
            refs |= set(re.findall(r"\bSPEC[- #:](\d{2,})\b", txt, re.I))
            minimum = int((tiers.get("cross-spec") or {}).get("min_spec_refs") or 2)
            if len(refs & spec_seqs) < minimum: badrefs.append(fn)
    emit("FAIL" if nosrc else "OK",
         "计划派生源 %s" % (",".join(nosrc) if nosrc else "逐 tier 来源正确"))
    emit("FAIL" if badrefs else "OK",
         "cross-spec 真实 SPEC 引用 %s" % (",".join(badrefs) if badrefs else "均满足最少引用数"))

    handoff_dir = os.path.join(root, handoff.get("dir") or "docs/handoff")
    bad_handoff = []
    if os.path.isdir(handoff_dir):
        pattern = re.compile(r"^\d{2,}-integration-\d{6}-\d{4}-V\d+\.md$")
        for fn in sorted(os.listdir(handoff_dir)):
            if "integration" not in fn or not fn.endswith(".md"): continue
            if not pattern.match(fn): bad_handoff.append(fn); continue
            try:
                raw = open(os.path.join(handoff_dir, fn), encoding="utf-8").read()
                m = re.match(r"^---\s*\n(.*?)\n---", raw, re.S)
                data = yaml.safe_load(m.group(1)) if m else None
            except Exception:
                data = None
            if not isinstance(data, dict): bad_handoff.append(fn); continue
            if not set(handoff.get("required_fields") or []) <= set(data): bad_handoff.append(fn); continue
            if data.get("status") != handoff.get("ready_status"): bad_handoff.append(fn); continue
            if not re.fullmatch(r"[0-9a-f]{40}", str(data.get("merge_commit") or "")): bad_handoff.append(fn)
    emit("FAIL" if bad_handoff else "OK",
         "integration handoff %s" % (",".join(bad_handoff) if bad_handoff else "命名/READY/SHA 合规"))

    code_dir = os.path.join(root, tc.get("code_dir") or "tests/e2e")
    if os.path.isdir(code_dir):
        files = [f for f in sorted(os.listdir(code_dir)) if not f.startswith(".")]
        badc = [f for f in files if not CODE_RE.search(f)]
        if files:
            emit("FAIL" if badc else "OK",
                 "用例代码命名 %s" % (",".join(badc) if badc else "均含用例 id"))

for r in rows:
    print(r)
PYTK
)"
a6k_fail=0
while IFS=$'\t' read -r st what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK) ok "测试线 $what" ;;
    FAIL) bad "测试线 $what"; a6k_fail=1 ;;
    SKIP) echo "SKIP 测试线 $what" ;;
  esac
done <<< "$A6K_OUT"
[ "$a6k_fail" = 0 ] || fail=1

echo
echo "== A6m) 仓内 vendored 第三方技能（契约 → 磁盘 → 安装器） =="
# 为什么单列一节：vendored 技能不是 apdt 角色，不参与 A2（skills: 遍历），
# 也不会被 A6e 覆盖（A6e 只看用户级落点）。如果三处（契约 / 目录 / 安装器）不对齐，
# 最典型的失效是「apdt-ae 引用了 ../reverse-engineer-anything/SKILL.md，
# 但目标项目里根本没这个目录」—— 安上去了也读不到，静默降级。
A6M_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" "$SCRIPT_DIR/install-skills.sh" <<'PYVD'
import os, re, sys, yaml
try:
    import yaml as _y
except Exception:
    print("FAIL\t-	缺 PyYAML"); sys.exit(0)
skills_dir, contract, installer = sys.argv[1:]
c = yaml.safe_load(open(contract, encoding="utf-8")) or {}
tp = c.get("third_party_skills") or {}
vend = tp.get("vendored") or []
if not vend:
    print("SKIP\t-	契约未登记 vendored 技能"); sys.exit(0)
roles = set((c.get("skills") or {}).keys())
inst = open(installer, encoding="utf-8", errors="ignore").read() if os.path.isfile(installer) else ""
for item in vend:
    if not isinstance(item, dict):
        print("FAIL\t?\t条目不是映射"); continue
    name = item.get("name")
    path = item.get("path") or name
    if not name or not path:
        print("FAIL\t?\t缺 name / path"); continue
    for field in ("upstream", "license", "fetched"):
        if not item.get(field):
            print("FAIL\t%s\t缺 %s" % (name, field))
    d = os.path.join(skills_dir, path)
    if not os.path.isdir(d):
        print("FAIL\t%s\t目录不在技能根下：%s（装到目标项目也读不到）" % (name, path)); continue
    sk = os.path.join(d, "SKILL.md")
    if not os.path.isfile(sk):
        print("FAIL\t%s\t缺 SKILL.md" % name); continue
    text = open(sk, encoding="utf-8").read()
    m = re.match(r"\A---\s*\n(.*?)\n---", text, re.S)
    got = ""
    if m:
        for line in m.group(1).splitlines():
            if line.strip().startswith("name:"):
                got = line.split(":", 1)[1].strip(); break
    # 目录名与 frontmatter name 必须一致：hermes / codebuddy 按目录索引，不一致会让
    # 斜杠补全与白名单指向两个名字。
    if got != name or os.path.basename(d) != name:
        print("FAIL\t%s\t目录名/frontmatter name 不一致：dir=%s name=%r"
              % (name, os.path.basename(d), got))
    refs = os.path.join(d, "references")
    nref = len([x for x in os.listdir(refs) if x.endswith(".md")]) if os.path.isdir(refs) else 0
    if nref < 1:
        print("FAIL\t%s\t缺 references/*.md（正文引用的专题读不到）" % name)
    if not (os.path.isfile(os.path.join(d, "LICENSE")) or os.path.isfile(os.path.join(d, "LICENSE.md"))):
        print("FAIL\t%s\t缺 LICENSE（第三方再分发需带原许可证）" % name)
    for role in (item.get("used_by") or []):
        if role not in roles:
            print("FAIL\t%s\tused_by 里的 %s 不是契约角色" % (name, role))
    if "VENDORED" not in inst:
        print("FAIL\t%s\tinstall-skills.sh 未分发 vendored 技能" % name)
    else:
        print("OK\t%s\t%s（references %d）" % (name, path, nref))
PYVD
)"
a6m_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "vendored $who：$what" ;;
    SKIP) echo "SKIP vendored $who：$what" ;;
    FAIL) bad "vendored $who：$what"; a6m_fail=1 ;;
  esac
done <<< "$A6M_OUT"
[ "$a6m_fail" = 0 ] || fail=1

echo
echo "== A6d) 仓级脚本登记（仅维护仓） =="
if [ -d "$REPO/apdt-dm" ] && [ -d "$REPO/scripts" ]; then
  while IFS= read -r rp; do
    [ -n "$rp" ] || continue
    if [ -f "$REPO/$rp" ]; then
      [ -x "$REPO/$rp" ] && ok "仓级脚本 $rp" || bad "仓级脚本 $rp 不可执行"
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
  for f in "$REPO"/scripts/*; do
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

echo
if [ "$fail" = 0 ]; then echo "ALL_PASS" >&3; else echo "HAS_FAIL" >&3; fi
exit "$fail"
