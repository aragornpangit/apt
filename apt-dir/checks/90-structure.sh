#!/usr/bin/env bash
# structure 模块：A1/A2/A2b/A3/A3b/A3c/A4/A6d/A7/A8 十项结构门物理合并（W3）。
# 每段包函数、段内判据一律用 return；_lib.sh 只在模块头 source 一次。
source "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"
echo

a1_check() {
# A1 版本同号（含公共引言）
# 切片自 check-apt.sh 59-80（2026-11-21 P1 门拆分；语义未改）
echo

# ---------- A. 结构断言（原 check-apt-structure.sh） ----------
echo "===== A. 结构断言 ====="

echo "== A1) 版本同号（apt_contract.yaml.version = 全部 version_sources） =="
# 2026-12-16 再瘦身：一次 python 读 version + version_sources（原先起两次）。
A1_META="$(python3 -c 'import os,yaml
c = yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"], encoding="utf-8"))
print(c["version"])
for x in c["version_sources"]: print(x)' 2>/dev/null)" || A1_META=""
ver="$(printf '%s\n' "$A1_META" | sed -n 1p)"
A1_SRCS="$(printf '%s\n' "$A1_META" | sed -n '2,$p')"
echo "契约版本：$ver"
while IFS= read -r f; do
  [ -n "$f" ] || continue
  # 按档裁剪（2026-12-02）：版本源是角色 SKILL.md 时，未在本档安装的角色不校验同号。
  # apt-dir/team.md 是非角色维护件，始终校验；无 APT_PROFILE（维护仓）= 全量。
  case "$f" in
    apt-dir/team.md) ;;
    apt-*/SKILL.md)
      sk="$(basename "$(dirname "$f")")"
      [ -z "${APT_PROFILE:-}" ] || { apt_installed_roles | grep -qx "$sk" || continue; }
      ;;
  esac
  path="$REPO/$f"
  if [ ! -f "$path" ]; then
    sk="$(basename "$(dirname "$f")")"; path="$SKILLS_DIR/$sk/SKILL.md"
  fi
  [ -f "$path" ] || { bad "[STRUCTURE] 版本源缺失：$f"; continue; }
  case "$f" in
    apt-dir/team.md) tp="$path"; [ -f "$tp" ] || tp="$DOCS_DIR/team.md"; got="$(head -5 "$tp" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)" ;;
    *) got="$(sed -n 's/^version: *//p' "$path" | head -1)" ;;
  esac
  if [ "$got" = "$ver" ]; then ok "版本同号 $f ($got)"; else bad "[STRUCTURE] 版本不同号 $f：$got ≠ $ver"; fi
done <<< "$A1_SRCS"
}

a2_check() {
# A2 技能 frontmatter 与声明清单
# 切片自 check-apt.sh 81-112（2026-11-21 P1 门拆分；语义未改）
echo
echo "== A2) 技能 frontmatter 与声明清单 =="
# 2026-12-16 再瘦身：所有已装技能一次 python 校验（原先每个技能起一个 python 解析契约 ≈ 9×0.16s）。
A2_OUT="$(python3 - "$SKILLS_DIR" "$CONTRACT_YAML" "$APT_PROFILE" "$APT_ROLES" <<'PYFM'
import os, re, sys, yaml
skills_dir, contract_path, profile, roles_arg = sys.argv[1:5]
c = yaml.safe_load(open(contract_path, encoding="utf-8")) or {}
explicit = (roles_arg or "").replace(",", " ").split()
p = (profile or "").strip()
if explicit:
    roles = list(dict.fromkeys(explicit))
elif not p:
    roles = list((c.get("skills") or {}).keys())
else:
    roles = ((c.get("profiles") or {}).get(p) or {}).get("roles") or []
hi_all = c.get("hermes_index") or {}
for skill in roles:
    path = os.path.join(skills_dir, skill, "SKILL.md")
    if not os.path.isfile(path):
        print("FAIL\t%s\t技能缺失 %s（%s）" % (skill, skill, path)); continue
    text = open(path, encoding="utf-8").read()
    m = re.match(r"\A---\s*\n(.*?)\n---\s*(?:\n|$)", text, re.S)
    if not m:
        err = "缺少合法 frontmatter"
    else:
        try:
            data = yaml.safe_load(m.group(1)) or {}
        except Exception as exc:
            err = f"frontmatter YAML 错误：{exc}"
        else:
            errors = []
            if data.get("name") != skill:
                errors.append(f"name={data.get('name')!r}，应为 {skill!r}")
            if not isinstance(data.get("version"), (str, int, float)):
                errors.append("version 缺失或类型错误")
            desc = data.get("description")
            if not isinstance(desc, str) or not desc.strip():
                errors.append("description 缺失或为空")
            else:
                if "何时使用" not in desc:
                    errors.append("description 缺「何时使用」触发句")
                if len(desc) > 250:
                    errors.append(f"description 过长（{len(desc)} 字符 > 250）")
            hi = hi_all.get(skill)
            if not isinstance(hi, str) or not hi.strip():
                errors.append("契约 hermes_index 缺该角色的短索引")
            elif len(hi) > 60:
                errors.append(f"hermes_index 超 60 字符（{len(hi)}）")
            err = "；".join(errors)
    if err:
        print("FAIL\t%s\t%s" % (skill, err))
    else:
        print("OK\t%s frontmatter" % skill)
PYFM
)"
if [ -z "$A2_OUT" ]; then bad "[STRUCTURE] A2 检查未产出结果（Python 解析段异常/契约损坏）"; return "$fail"; fi
while IFS=$'\t' read -r st a b; do
  [ -n "${st:-}" ] || continue
  if [ "$st" = OK ]; then ok "技能 $a"; else bad "[STRUCTURE] 技能 $a：$b"; fi
done <<< "$A2_OUT"
}

a2b_check() {
# A2b 契约条目字段格式与跨文件引用
# 切片自 check-apt.sh 113-162（2026-11-21 P1 门拆分；语义未改）
# 2026-12-06 扩写：原只校验 skills.* 条目自身格式；追加「契约声明必须有人消费」五段——
#   ① *_gate 门名 → 磁盘 + registry ② profiles.<档>.gates 可解析 ③ standard.artifacts ⊆ full
#   ④ profiles 正交开关取值受控 ⑤ resource_locks / reproducibility 与 07-discipline.md 一致。
# 动机统一：契约里「只有声明、没有消费者」的字段改名/写错都静默通过，等于装饰。
echo
echo "== A2b) 契约条目字段格式与跨文件引用 =="
# 2026-11-17 修：skills.* 的 kind / run_id / pane 此前从未被任何代码消费 —— 纯装饰字段，
# 写错了也没人发现。现校验其格式与自洽性（run_id 模板、pane 与 kind 的一致性）。
A2B_OUT="$(python3 - "$CONTRACT_YAML" <<'PYK'
import os, re, sys, yaml
c = yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"], encoding="utf-8"))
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
[ -n "$A2B_OUT" ] || { bad "[STRUCTURE] A2b 检查未产出结果（Python 解析段异常/契约损坏）"; return "$fail"; }
a2b_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)  ok "契约角色 $who：$what" ;;
    FAIL) bad "[STRUCTURE] 契约角色 $who：$what"; a2b_fail=1 ;;
  esac
done <<< "$A2B_OUT"
[ "$a2b_fail" = 0 ] || fail=1

# ---- ② 跨文件引用字段（2026-12-06）----
# 审计发现：workflow_contract 的 verification_readiness_gate 门名与 profiles.<档>.{artifacts,gates}
# 从未被任何脚本读取 —— 纯装饰字段。改名门文件、写错档位都会静默通过。
# 这里把它们变成可机检的事实：门名必须指向真实存在且已登记的门；档位声明的门必须可解析。
A2B_REF="$(python3 - "$CONTRACT_YAML" "$REPO/apt-dir/checks" "$REPO" "${REPO_MODE:-0}" <<'PYREF'
import os, sys, yaml
contract_path, checks_dir, repo, repo_mode = sys.argv[1:5]
repo_mode = str(repo_mode).strip() == "1"
c = yaml.safe_load(open(contract_path, encoding="utf-8")) or {}
flow = c.get("workflow_contract") or {}
reg_path = os.path.join(checks_dir, "registry.yaml")
try:
    reg = yaml.safe_load(open(reg_path, encoding="utf-8")) or {}
except OSError:
    print("FAIL\tregistry.yaml 不可读，无法校验门名引用"); raise SystemExit
reg_files = {str(e.get("file", "")) for e in (reg.get("checks") or [])}
reg_ids = set()
# file -> ids，供 runtime_ids 反查「这个 id 到底会选中哪道门」（诊断用）。
ids_by_file = {}
for _e in (reg.get("checks") or []):
    _f = str(_e.get("file", ""))
    _ids = [str(x) for x in (_e.get("ids") or [])]
    ids_by_file[_f] = _ids
    reg_ids.update(_ids)
ids = c.get("check_registry") or {}

# ① 门名引用：契约点名的门必须在磁盘上且已登记（门名漂移会静默通过，正是装饰字段的成因）。
for key in ("verification_readiness_gate", "evidence_loop_gate"):
    name = str(flow.get(key) or "")
    if not name:
        print("FAIL\t%s 未声明" % key)
    elif not os.path.isfile(os.path.join(checks_dir, name)):
        print("FAIL\t%s 指向不存在的门：%s" % (key, name))
    elif name not in reg_files:
        print("FAIL\t%s=%s 未登记进 registry.yaml" % (key, name))
    else:
        print("OK\t%s=%s（存在且已登记）" % (key, name))

# ② 档位 gates：每个 token 必须解析到真实入口（免得写个不存在的门名当装饰）。
# 注意仓级入口（evals → scripts/run-behavior-evals.sh）**不随安装分发**（契约 repo_scripts
# 明说不进副本），所以在 copy 安装的项目里它必然不存在。那不是漂移，是预期布局 ——
# 只在维护仓（REPO_MODE=1）核它；副本里记为跳过，不能据「文件不存在」判红
# （2026-12-06 实测：不区分时 copy 安装副本 A2b 恒红）。
runtime_ids = ids.get("runtime_ids") or []

# ①b runtime_ids 的每个 id 必须真实存在于 registry（2026-12-07 加）。
# 为什么：--runtime 面是日常开发与安装末尾的默认面，按 id 与 registry 条目求交选出文件。
# 写错一个 id（拼错 / 门改名后忘改 / 收敛别名时漏改）不会报错，只会让那道门从此选不中，
# 于是「门存在且在 CI 全量里跑」与「日常循环里它在跑」是两回事，而没人发现。这与 ①
# 的 *_gate 门名漂移是同一类病：声明必须有人消费，且消费失败必须可见。
# 反面：不要在这里断言「文件名号段前缀 == id」（31-a11 的 id 是 A12、29-a-neg-tokens 是 A10），
# 那是历史错位，断言会大面积误报；唯一性由 21-registry.sh（REG）负责。
bad_rt = [str(x) for x in runtime_ids if str(x) not in reg_ids]
if not runtime_ids:
    print("FAIL\tcheck_registry.runtime_ids 为空（--runtime 面会退化为 INCONCLUSIVE）")
elif bad_rt:
    known = sorted(reg_ids)
    print("FAIL\tcheck_registry.runtime_ids 含 registry 未声明的 id：%s（写错的 id 会让那道门永远选不中；registry 现有 id：%s）"
          % (",".join(bad_rt), ",".join(known)))
else:
    hit = sorted(f for f, fl in ids_by_file.items() if set(fl) & set(str(x) for x in runtime_ids))
    print("OK\truntime_ids=%s 全部存在于 registry（选中 %d 道门）"
          % (",".join(str(x) for x in runtime_ids), len(hit)))
entrypoints = {
    # W3 入口收敛（2026-12-12）：全量门调度并入唯一 CLI apt-dir/bin/apt。
    # 旧 check-all.sh 已删；下列路径同样按 repo 解析。
    "all": os.path.join(repo, "apt-dir", "bin", "apt"),
    "check": os.path.join(repo, "apt-dir", "bin", "apt"),
    "negative": os.path.join(checks_dir, "run-negative.sh"),
    "evals": os.path.join(repo, "scripts", "run-behavior-evals.sh"),
}
repo_level = {"evals"}
profiles = c.get("profiles") or {}
full_artifacts = list((profiles.get("full") or {}).get("artifacts") or [])
for pname in ("standard", "lean", "full"):
    prof = profiles.get(pname) or {}
    gates = [str(g) for g in (prof.get("gates") or [])]
    if not gates:
        print("FAIL\tprofiles.%s.gates 为空" % pname)
    skipped = []
    for g in gates:
        if g == "runtime":
            ok = bool(runtime_ids)
            hint = "check_registry.runtime_ids 为空"
        elif g in entrypoints:
            if g in repo_level and not repo_mode:
                skipped.append(g)
                continue
            ok = os.path.isfile(entrypoints[g])
            hint = entrypoints[g] + " 不存在"
        else:
            ok = os.path.isfile(os.path.join(repo, "apt-dir", "scripts", g + ".sh"))
            hint = "apt-dir/scripts/%s.sh 不存在" % g
        if not ok:
            print("FAIL\tprofiles.%s.gates 的 %r 无法解析（%s）" % (pname, g, hint))
    if gates and all(
        (bool(runtime_ids) if g == "runtime" else
         (True if (g in repo_level and not repo_mode) else
          os.path.isfile(entrypoints.get(g, os.path.join(repo, "apt-dir", "scripts", g + ".sh")))))
        for g in gates):
        tail = "（副本不含仓级入口 %s，跳过）" % ",".join(skipped) if skipped else ""
        print("OK\tprofiles.%s.gates=%s 全部可解析%s" % (pname, ",".join(gates), tail))
    # ③ standard 的产物面必须是 full 的子集（升档只增不减，否则「标准档缺产物」无从发现）。
    arts = [str(a) for a in (prof.get("artifacts") or [])]
    if not arts:
        print("FAIL\tprofiles.%s.artifacts 为空" % pname)
    elif pname in ("standard", "lean"):
        extra = [a for a in arts if a not in full_artifacts]
        if extra:
            print("FAIL\tprofiles.%s.artifacts 有 full 档不含的项：%s" % (pname, ",".join(extra)))
        else:
            print("OK\tprofiles.%s.artifacts 是 full 的子集（%d 项）" % (pname, len(arts)))
    # ④ 正交能力开关：issue_tracking / research / handoff 此前也无消费者，改成取值受控的声明。
    #    允许值有限集合，写错（如 "on-demand" / true / 空）静默无效，正是装饰字段的病根。
    for opt, allowed in (("issue_tracking", {"optional", "required", "off"}),
                         ("research", {"optional", "on_demand", "off"}),
                         ("handoff", {"optional", "on_demand", "off"})):
        if opt not in prof:
            print("FAIL\tprofiles.%s 缺 %s 声明" % (pname, opt))
        elif str(prof.get(opt)) not in allowed:
            print("FAIL\tprofiles.%s.%s=%r 不在允许值 %s 内"
                  % (pname, opt, prof.get(opt), "/".join(sorted(allowed))))
    if all(str(prof.get(o)) in a for o, a in (("issue_tracking", {"optional", "required", "off"}),
                                              ("research", {"optional", "on_demand", "off"}),
                                              ("handoff", {"optional", "on_demand", "off"}))):
        print("OK\tprofiles.%s 正交开关取值合法" % pname)

# ⑤ 纪律参数：resource_locks / reproducibility 两段此前只在 team/07-discipline.md 里以散文存在，
#    契约值改了没人跟、文档改了契约不改也不会报错 —— 同一份纪律两处真相源。
#    这里要求「契约声明的数/模式」必须能在纪律文档里找到，文档漂移即红。
disc_path = os.path.join(os.path.dirname(contract_path), "team", "07-discipline.md")
try:
    disc = open(disc_path, encoding="utf-8").read()
except OSError:
    disc = ""
locks = c.get("resource_locks") or {}
repro = c.get("reproducibility") or {}
if not disc:
    print("FAIL\tteam/07-discipline.md 不可读，无法交叉校验 resource_locks / reproducibility")
else:
    idle = locks.get("max_idle_minutes")
    if idle is None:
        print("FAIL\tresource_locks.max_idle_minutes 未声明")
    elif ("超过 %s 分钟" % idle) not in disc:
        print("FAIL\tresource_locks.max_idle_minutes=%s 未在 07-discipline.md 出现（文档与契约漂移）" % idle)
    else:
        print("OK\tresource_locks.max_idle_minutes=%s 与纪律文档一致" % idle)
    if str(locks.get("owner") or "") != "dispatcher":
        print("FAIL\tresource_locks.owner 必须是 dispatcher（谁派发谁持锁）")
    elif "谁派发谁持有" not in disc:
        print("FAIL\tresource_locks.owner=dispatcher 未在 07-discipline.md 出现（文档与契约漂移）")
    else:
        print("OK\tresource_locks.owner=dispatcher 与纪律文档一致")
    mode = str(repro.get("default") or "")
    if not mode:
        print("FAIL\treproducibility.default 未声明")
    elif mode not in str(disc):
        print("FAIL\treproducibility.default=%s 未在 07-discipline.md 出现（文档与契约漂移）" % mode)
    else:
        print("OK\treproducibility.default=%s 与纪律文档一致" % mode)
    for m in (repro.get("modes") or {}):
        if str(m) not in str(disc):
            print("FAIL\treproducibility.modes.%s 未在 07-discipline.md 出现（文档与契约漂移）" % m)
PYREF
)"
[ -n "$A2B_REF" ] || { bad "[STRUCTURE] A2b 引用校验未产出结果（Python 解析段异常）"; return "$fail"; }
while IFS=$'\t' read -r st msg; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "契约引用 $msg" ;;
    FAIL) bad "[STRUCTURE] 契约引用 $msg"; a2b_fail=1 ;;
  esac
done <<< "$A2B_REF"
[ "$a2b_fail" = 0 ] || fail=1
}

a3_check() {
# A3 产物目录 / 运行时目录
# 切片自 check-apt.sh 163-179（2026-11-21 P1 门拆分；语义未改）
echo
echo "== A3) 产物目录 / 运行时目录 =="
if [ "$REPO_MODE" = 1 ]; then
  echo "SKIP 维护仓自身（存在契约 repo_scripts 仓级脚本）—— 不要求装产物目录"
elif [ "${APT_CHECK_ARTIFACTS:-0}" = 0 ]; then
  echo "SKIP 仅安装技能 —— 项目目录由 init-project.sh 显式建立"
else
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    if [ -d "$ROOT/$d" ]; then ok "目录 $d"; else bad "[STRUCTURE] 目录缺失 $d"; fi
  done < <(python3 -c 'import sys,yaml;print("\n".join((yaml.safe_load(open(sys.argv[1],encoding="utf-8")).get("artifact_dirs") or [])))' "$MATRIX_YAML")
  # 2026-11-22 删死断言：这里原先读契约 `runtime_dirs`，而契约从未有过该键（循环体一次都不执行，
  # 形同虚设 —— 审计面板把它记为「这条门从未真正检查过任何东西」）。运行时状态目录（inbox/、locks/、
  # helper 派生资源）按 OPS.md 属**可选**运行状态，要求其存在本身就是错的，故不做机检。
fi
}

a3b_check() {
# A3b 操作手册任务拆分与技能预算
# 切片自 check-apt.sh 180-198（2026-11-21 P1 门拆分；语义未改）
echo
echo "== A3b) 操作手册任务拆分与技能预算 =="
if [ "$REPO_MODE" = 1 ]; then
  OPS_SRC="$REPO/apt-dir/ops"
else
  OPS_SRC="$ROOT/apt-dir/ops"
fi
# 2026-12-16 再瘦身：ops_docs / skill_budgets / lite_skill 一次 python 取齐（原先 3 次解析契约）。
A3B_META="$(python3 - "${APT_CONTRACT_YAML:-$CONTRACT_YAML}" "$CONTRACT_YAML" <<'PYB'
import sys, yaml
c = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
for x in c.get("ops_docs", []): print("OPS\t" + str(x))
for k, v in (c.get("skill_budgets", {}) or {}).items(): print("BUD\t" + str(k) + "\t" + str(v))
l = c.get("lite_skill") or {}
print("LITE\t" + str(l.get("name", "")) + "\t" + str(l.get("budget", 0)) + "\t" + str(l.get("path", "")))
PYB
)"
while IFS=$'\t' read -r kind a b c; do
  [ -n "${kind:-}" ] || continue
  case "$kind" in
    OPS)
      if [ -f "$OPS_SRC/$a" ]; then ok "操作手册 $a"; else bad "[STRUCTURE] 操作手册缺失 $a"; fi ;;
    BUD)
      skill="$a"; budget="$b"
      f="$SKILLS_DIR/$skill/SKILL.md"
      [ -f "$f" ] || continue
      size="$(wc -c < "$f")"
      head=$((budget - size)); pct=$(( size * 100 / budget ))
      if [ "$size" -le "$budget" ]; then
        if [ "$head" -le 32 ]; then
          echo "WARN 技能预算 $skill ($size <= $budget B，余 $head B / ${pct}%) —— 涨预算要 AUTHORIZED-BY，改前先瘦身"
        else
          ok "技能预算 $skill ($size <= $budget B，余 $head B / ${pct}%)"
        fi
      else
        bad "[STRUCTURE] 技能超预算 $skill ($size > $budget B)"
      fi ;;
    LITE)
      lskill="$a"; lbudget="$b"; lrel="$c"
      [ -n "$lskill" ] || continue
      # lite 不是 Standard/Full 角色；只有 lite 档或维护仓全量模式才要求该技能落盘。
      [ -z "${APT_PROFILE:-}" ] || [ "$APT_PROFILE" = "lite" ] || continue
      lf="$SKILLS_DIR/$lrel/SKILL.md"
      [ -f "$lf" ] || { bad "[STRUCTURE] lite 技能缺失 $lskill（$lf）"; continue; }
      lsize="$(wc -c < "$lf")"
      if [ "$lsize" -le "$lbudget" ]; then
        ok "技能预算 $lskill ($lsize <= $lbudget B，lite)"
      else
        bad "[STRUCTURE] 技能超预算 $lskill ($lsize > $lbudget B，lite)"
      fi ;;
  esac
done <<< "$A3B_META"
}

a3c_check() {
# A3c 预算棘轮：skill_budgets 涨价须显式授权（AUTHORIZED-BY），删减不设限
# 基线取自 git（默认 origin/master，缺失回落 HEAD~1；APT_RATCHET_BASE 可覆盖）。
# 判据：涨 > 0 就必须带 AUTHORIZED-BY: 提交标记，否则 FAIL；涨 > 降（净增）而没标记同样 FAIL。
#   只看净增不够：贬 100 抵 100 加，总量没动，但确实有预算涨了，得说明理由。
#   净 0 且有涨价但没标记时只 WARN（不阻断），确保涨价项不会悄悄溜过去。
#
# APT_RATCHET_BASE_YAML=<文件>：直接把该文件当基线契约（非 git 环境 / 负控副本用；
#   副本没有 .git，取不到 origin/master）。此时授权只认当前提交自身（HEAD 一条）。
echo
echo "== A3c) 预算棘轮（skill_budgets 涨价须授权） =="
# 项目副本没有维护仓的基线（repo_scripts / origin/master），预算棘轮不适用；
# 但若副本本身有 git 基线（如单元测试的临时仓），仍按正常判据跑。
if [ "${REPO_MODE:-0}" = 0 ] \
   && ! git -C "$REPO" rev-parse --verify -q HEAD~1 >/dev/null 2>&1 \
   && ! git -C "$REPO" rev-parse --verify -q origin/master >/dev/null 2>&1; then
  echo "SKIP 预算棘轮：项目副本无维护基线"
  return 0
fi

BASE_YAML_FILE="${APT_RATCHET_BASE_YAML:-}"
BASE=""
if [ -n "$BASE_YAML_FILE" ]; then
  if [ ! -f "$BASE_YAML_FILE" ]; then
    bad "[STRUCTURE] 预算棘轮：APT_RATCHET_BASE_YAML 指向的基线契约不存在：$BASE_YAML_FILE"
    return "$fail"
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
    return 4
  fi
  if ! git -C "$REPO" rev-parse --verify -q "$BASE" >/dev/null 2>&1; then
    echo "INCONCLUSIVE 预算棘轮：基线 $BASE 不存在，无法判定"
    return 4
  fi
  # 契约路径取**当前**契约的实际路径：可以是契约目录（apt-dir）下的同名文件，
  # 也可以是仓库根的同名文件（`_lib.sh` 默认就是后者，临时仓库/换位部署都靠这一条）。
  BASE_YAML=""
  for cand in "$BASE:apt-dir/apt_contract.yaml" "$BASE:apt_contract.yaml"; do
    if git -C "$REPO" cat-file -e "$cand" 2>/dev/null; then BASE_YAML="$cand"; break; fi
  done
  if [ -z "$BASE_YAML" ]; then
    echo "INCONCLUSIVE 预算棘轮：基线 $BASE 无契约文件，无法判定"
    return 4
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
')" || { bad "[STRUCTURE] 预算棘轮：契约解析失败"; return "$fail"; }

UP="$(printf '%s\n' "$RESULT" | sed -n 1p)"
DOWN="$(printf '%s\n' "$RESULT" | sed -n 2p)"
NEW_UP="$(printf '%s\n' "$RESULT" | sed -n 3p)"
DETAIL="$(printf '%s\n' "$RESULT" | sed -n '4,$p')"

if [ -z "$DETAIL" ]; then
  ok "预算棘轮：基线 $BASE 以来 skill_budgets 无变化"
  return "$fail"
fi
while IFS=$'\t' read -r k old new d; do
  [ -n "$k" ] || continue
  if [ "$d" -gt 0 ]; then echo "  ↑ $k: $old → $new (+$d)"; fi
  if [ "$d" -lt 0 ]; then echo "  ↓ $k: $old → $new ($d)"; fi
done <<< "$DETAIL"

if [ "$UP" -eq 0 ]; then
  ok "预算棘轮：已有角色无涨价（新增角色预算 $NEW_UP，降 $DOWN）"
  return "$fail"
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
  bad "[STRUCTURE] 预算棘轮：skill_budgets 涨 $UP / 降 $DOWN（净增 $((UP - DOWN))）且无 AUTHORIZED-BY 授权；请等额删减或加授权标记"
fi
}

a4_check() {
# A4 脚本齐备可执行 + 已废止不得回潮
# 切片自 check-apt.sh 199-217（2026-11-21 P1 门拆分；语义未改）
echo
echo "== A4) 主流程 / 可选适配器脚本齐备且可执行 + 已废止脚本不得回潮 =="
# 2026-12-16 提速：契约只解析一次（原先对每个脚本各起一个 python3，53 文件 × ~0.15s ≈ 8s）。
A4_LAYERS="$(python3 -c 'import os,yaml;c=yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"],encoding="utf-8"));[print(k+"\t"+x) for k in ("core_scripts","optional_scripts") for x in (c.get(k) or [])];[print("FORBIDDEN\t"+x) for x in (c.get("forbidden_scripts") or [])]')"
A4_REGISTERED="$(printf '%s\n' "$A4_LAYERS" | awk -F'\t' '$1!="FORBIDDEN"{print $2}')"
# 一次构建「已登记」集合（原先每个磁盘脚本各起 1 次 grep ≈ 50 次子进程）。
declare -A A4_REG=()
while IFS= read -r _s; do [ -n "$_s" ] && A4_REG["$_s"]=1; done <<< "$A4_REGISTERED"
while IFS=$'\t' read -r layer s; do
  [ -n "$s" ] || continue
  [ "$layer" = FORBIDDEN ] && continue
  f="$SCRIPT_DIR/$s"
  if [ -x "$f" ]; then ok "$layer 脚本可执行 $s"; else bad "[STRUCTURE] $layer 脚本缺失或不可执行 $s"; fi
done <<< "$A4_LAYERS"
while IFS= read -r s; do
  [ -n "$s" ] || continue
  f="$SCRIPT_DIR/$s"
  if [ -e "$f" ] && [ -z "${A4_REG[$s]:-}" ]; then
    bad "[STRUCTURE] 脚本未登记分层 $s"
  fi
done < <(find "$SCRIPT_DIR" -maxdepth 1 -type f -name '*.sh' -printf '%f\n' | sort)
while IFS=$'\t' read -r layer s; do
  [ "$layer" = FORBIDDEN ] || continue
  [ -n "$s" ] || continue
  if [ -e "$SCRIPT_DIR/$s" ]; then bad "[STRUCTURE] 已废止脚本回潮 $s"; else ok "已废止脚本未回潮 $s"; fi
done <<< "$A4_LAYERS"
}

a6d_a7_check() {
# A6d 仓级脚本登记
# 切片自 check-apt.sh 1158-1225（2026-11-21 P1 门拆分；语义未改）
echo
echo "== A6d) 仓级脚本登记（仅维护仓） =="
# 判据同 _lib.sh 的 REPO_MODE（ROOT 里带齐契约 repo_scripts 才算维护仓）。
# 旧写法 `[ -d "$REPO/apt-dm" ] && [ -d "$REPO/scripts" ]` 判的是「门文件落在哪个仓」：
# link 安装时 $REPO 恒为维护仓，真项目也进这一支；负控副本里又变成假维护仓。
if [ "$REPO_MODE" = 1 ] && [ -d "$ROOT/scripts" ]; then
  while IFS= read -r rp; do
    [ -n "$rp" ] || continue
    if [ -f "$ROOT/$rp" ]; then
      [ -x "$ROOT/$rp" ] && ok "仓级脚本 $rp" || bad "[STRUCTURE] 仓级脚本 $rp 不可执行"
    else
      bad "[STRUCTURE] 仓级脚本缺失 $rp"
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
    grep -q "$rel" "$CONTRACT_YAML" || bad "[STRUCTURE] 仓级脚本未登记：$rel"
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
    bad "[STRUCTURE] 断链 ${src#$REPO/} -> $target（按源文件目录解析）"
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
}

a8_check() {
# A8 硬规则执行者映射（确定性审计，2026-11-22 新增）
#
# 为什么需要：md 正文里的「必须/不得」是**概率性**的——模型服从与否没人管。一条约束的确定性
# 等于它最靠前那个执行者的确定性：平台工具面 > 服务端 CI > 本地 hook > 门 > 数据/生成物 > 散文。
# 这条门把「散文里的硬规则」逼到台面上：每条都要声明执行者，且声明的执行者会被**真去核**；
# 没有执行者的（enforced_by: none）一律 WARN 并计数为 debt，不许当"已保证"讲。
echo
echo "== A8) 硬规则 → 执行者映射（确定性审计；无执行者计 debt） =="

A8_OUT="$(python3 - "$REPO" "$CONTRACT_YAML" <<'PYA8'
import os, re, sys, yaml

repo, contract = sys.argv[1], sys.argv[2]
c = yaml.safe_load(open(contract, encoding="utf-8")) or {}
rp = c.get("role_permissions") or {}
kinds = {"pi_coding_agent_tools", "claudecode_agent_tools", "codebuddy_agent_tools",
         "cbc_flags", "ci_gate", "gate", "hook", "evals", "none"}
CLAUDE_SUBDIR = ((c.get("harness_docs") or {}).get("claudecode_agents_dir")
                 or "claudecode-agents")
CBC_SUBDIR = ((c.get("harness_docs") or {}).get("codebuddy_agents_dir")
              or "codebuddy-agents")

# 2026-11-23 修（安装到项目的副本实测 HAS_FAIL）：仓级执行者（ci_gate / evals）
# 依赖**维护仓**里的文件（.gitlab-ci.yml、scripts/run-behavior-evals.sh）。
# 仓级维护脚本按契约 repo_scripts「不随安装分发」⇒ 装到项目里的副本根本没有这些文件，
# 于是行为用例与 CI job 断言必然判 FAIL —— 项目根本管不了 CI，装了 APT 反而全门禁红。
# 判据：仓级执行者只在维护仓里核；项目模式下标 SKIP（执行者仍在上游仓生效，不是 debt）。
# 与 _lib.sh 的 REPO_MODE 不是一回事：本变量只判「仓级执行者(ci_gate/evals)的载体是否齐全」，
# 即能不能在本仓真正核到 CI job / 行为用例，而 _lib.sh 那个判「被检目录是不是维护仓」。
CI_CAPABLE = os.path.isfile(os.path.join(repo, ".gitlab-ci.yml")) and os.path.isfile(
    os.path.join(repo, "scripts", "run-behavior-evals.sh"))

def tools_of(role):
    p = os.path.join(repo, "apt-dir", "harness", "pi-coding-agent-agents", role + ".md")
    if not os.path.isfile(p):
        return None
    m = re.search(r"^tools:\s*(.+)$", open(p, encoding="utf-8").read(), re.M)
    return [x.strip() for x in m.group(1).split(",") if x.strip()] if m else None

def ci_text():
    p = os.path.join(repo, ".gitlab-ci.yml")
    return open(p, encoding="utf-8").read() if os.path.isfile(p) else ""

def registry_levels():
    p = os.path.join(repo, "apt-dir", "checks", "registry.yaml")
    reg = yaml.safe_load(open(p, encoding="utf-8")) or {}
    return {str(e.get("file")): e.get("level") for e in (reg.get("checks") or [])}

def cbc_tools(role):
    """cbc 侧工具面 = role_tools × harness_tool_aliases.codebuddy + always（与生成器同算法）。"""
    al = (c.get("harness_tool_aliases") or {}).get("codebuddy") or {}
    aw = (c.get("harness_tool_always") or {}).get("codebuddy") or []
    out = []
    for tok in [x.strip() for x in (c.get("role_tools") or {}).get(role, "").split(",") if x.strip()]:
        m = al.get(tok, tok)
        if m and m not in out:
            out.append(m)
    for a in aw:
        if a not in out:
            out.append(a)
    return out

LEVELS = registry_levels()

def cbc_agent_tools(role):
    """codebuddy 命名子代理的工具面：读 `harness/codebuddy-agents/<role>.md` 的 tools 行。

    与 `cbc_tools()` 的区别：那个按契约推导（用于 `general-purpose` 退回态的 `--tools`），
    这个读**引擎真会执行的**定义文件 —— 文件与契约漂移由 A6o 抓，这里只判「白名单里真没那项」。
    """
    p = os.path.join(repo, "apt-dir", "harness", CBC_SUBDIR, role + ".md")
    if not os.path.isfile(p):
        return None
    m = re.search(r"^tools:\s*(.+)$", open(p, encoding="utf-8").read(), re.M)
    return [x.strip() for x in m.group(1).split(",") if x.strip()] if m else None

def claude_tools(role):
    """claudecode 侧工具面 = role_tools × harness_tool_aliases.claudecode + always（与生成器同算法）。

    直接读 `.claude/agents/<role>.md` 的 tools 行 —— 那才是引擎实际执行的白名单。
    """
    p = os.path.join(repo, "apt-dir", "harness", CLAUDE_SUBDIR, role + ".md")
    if not os.path.isfile(p):
        return None
    m = re.search(r"^tools:\s*(.+)$", open(p, encoding="utf-8").read(), re.M)
    return [x.strip() for x in m.group(1).split(",") if x.strip()] if m else None
debt = enforced = 0

for role in sorted(rp):
    for ent in (rp[role] or []):
        if not isinstance(ent, dict) or not ent.get("rule") or not ent.get("enforced_by"):
            print("FAIL\t%s\t条目缺 rule/enforced_by：%r" % (role, ent)); continue
        kind = str(ent["enforced_by"])
        chk = str(ent.get("check") or "")
        label = "%s: %s" % (role, ent["rule"][:38])
        if kind not in kinds:
            print("FAIL\t%s\t执行者类型非法：%s（want %s）" % (role, kind, "/".join(sorted(kinds))))
            continue
        # 声明了 check 就必须真核到；核不到 = 声明是假的。
        if chk.startswith("pi_coding_agent_tools_exclude:"):
            need = [x.strip() for x in chk.split(":", 1)[1].split(",") if x.strip()]
            got = tools_of(role)
            if got is None:
                print("FAIL\t%s\t声明 pi_coding_agent_tools 强制，但 %s.md 没有 tools 行" % (label, role)); continue
            bad = [t for t in need if t in got]
            if bad:
                print("FAIL\t%s\tpi 模板 tools 仍含 %s（执行者未真在执行）" % (label, ",".join(bad))); continue
        elif chk.startswith("cbc_deny:"):
            tpl = (c.get("harness_deny_map") or {}).get("codebuddy")
            if not tpl:
                print("FAIL\t%s\t契约缺 harness_deny_map.codebuddy" % label); continue
            cmds = (c.get("role_denied_commands") or {}).get(role) or []
            got = [tpl.format(cmd=x) for x in cmds]
            need = [x.strip() for x in chk.split(":", 1)[1].split(",") if x.strip()]
            bad = [x for x in need if x not in got]
            if bad:
                print("FAIL\t%s\tcbc deny 未声明 %s（现为 %s）" % (label, ",".join(bad), ",".join(got) or "空")); continue
        elif chk.startswith("claudecode_tools_exclude:"):
            need = [x.strip() for x in chk.split(":", 1)[1].split(",") if x.strip()]
            got = claude_tools(role)
            if got is None:
                print("FAIL\t%s\t声明 claudecode_agent_tools 强制，但 %s/%s.md 不存在或无 tools 行"
                      % (label, CLAUDE_SUBDIR, role)); continue
            bad = [t for t in need if t in got]
            if bad:
                print("FAIL\t%s\tclaude 命名子代理 tools 仍含 %s（执行者未真在执行）" % (label, ",".join(bad))); continue
        elif chk.startswith("codebuddy_tools_exclude:"):
            need = [x.strip() for x in chk.split(":", 1)[1].split(",") if x.strip()]
            got = cbc_agent_tools(role)
            if got is None:
                print("FAIL\t%s\t声明 codebuddy_agent_tools 强制，但 %s/%s.md 不存在或无 tools 行"
                      % (label, CBC_SUBDIR, role)); continue
            bad = [t for t in need if t in got]
            if bad:
                print("FAIL\t%s\tcbc 命名子代理 tools 仍含 %s（执行者未真在执行）" % (label, ",".join(bad))); continue
        elif chk.startswith("cbc_tools_exclude:"):
            need = [x.strip() for x in chk.split(":", 1)[1].split(",") if x.strip()]
            got = cbc_tools(role)
            bad = [t for t in need if t in got]
            if bad:
                print("FAIL\t%s\tcbc 工具面仍含 %s（执行者未真在执行）" % (label, ",".join(bad))); continue
        elif chk.startswith("install_renders:"):
            rel = chk.split(":", 1)[1].strip()
            script = os.path.join(repo, "apt-dir", "scripts", "install-skills.sh")
            txt = open(script, encoding="utf-8").read() if os.path.isfile(script) else ""
            declared = [(v or {}).get("project_settings") for v in (c.get("harness_permission_files") or {}).values()]
            if "harness_permission_files" not in txt or rel not in [d for d in declared if d]:
                print("FAIL\t%s\tinstall-skills.sh 未按契约渲染项目级权限文件 %s" % (label, rel)); continue
        elif chk.startswith("path_deny_renders:"):
            # 路径 deny 的弱强制（2026-12-07）：声明为 cbc_flags 就必须真有渲染路径——
            # 契约有 role_write_denies、渲染模板有 harness_path_deny_map、安装器真渲染它，
            # 三者缺一即说明"执行者"只是声明。只在每角色 role-settings 里生效，故核 role_settings_dir。
            rel = chk.split(":", 1)[1].strip()
            script = os.path.join(repo, "apt-dir", "scripts", "install-skills.sh")
            txt = open(script, encoding="utf-8").read() if os.path.isfile(script) else ""
            declares = (c.get("role_write_denies") or {}).get(role) or []
            tpls = c.get("harness_path_deny_map") or {}
            rdirs = [(v or {}).get("role_settings_dir") for v in (c.get("harness_permission_files") or {}).values()]
            missing = []
            if not declares:
                missing.append("契约 role_write_denies.%s 为空" % role)
            if not [t for t in tpls.values() if t]:
                missing.append("契约缺 harness_path_deny_map")
            if rel not in [d for d in rdirs if d]:
                missing.append("harness_permission_files 无 role_settings_dir=%s" % rel)
            if "role_write_denies" not in txt or "harness_path_deny_map" not in txt:
                missing.append("install-skills.sh 未读取 role_write_denies / harness_path_deny_map")
            if missing:
                print("FAIL\t%s\t%s" % (label, "；".join(missing))); continue
        elif chk.startswith("behavior_case:"):
            name = chk.split(":", 1)[1].strip()
            if not CI_CAPABLE:
                print("SKIP\t%s\t行为用例 %s 在上游维护仓核（项目副本无仓级脚本）" % (label, name))
                enforced += 1
                continue
            runner = os.path.join(repo, "scripts", "run-behavior-evals.sh")
            txt = open(runner, encoding="utf-8").read() if os.path.isfile(runner) else ""
            # 2026-12-14 修：原判据 `and ("%s" % name) not in txt` 是恒假兜底
            # （用例名必然出现在 CASES/need_case 文本中），使这条 FAIL 永远不触发，
            # A8 对 evals 执行者的核验是死的。改为只认精确锚点 need_case <name>。
            if ("need_case %s" % name) not in txt:
                print("FAIL\t%s\t行为用例 %s 不存在于 scripts/run-behavior-evals.sh" % (label, name)); continue
        elif chk.startswith("script_registered:"):
            name = chk.split(":", 1)[1].strip()
            p = os.path.join(repo, "apt-dir", "scripts", name)
            tiers = (c.get("core_scripts") or []) + (c.get("optional_scripts") or [])
            if not os.path.isfile(p) or name not in tiers:
                print("FAIL\t%s\t脚本 %s 不存在或未在 core/optional_scripts 登记" % (label, name)); continue
        elif chk.startswith("ci_job_exists:"):
            want = chk.split(":", 1)[1].strip()
            if not CI_CAPABLE:
                print("SKIP\t%s\tCI job %s 在上游维护仓核（项目副本无 CI 配置）" % (label, want))
                enforced += 1
                continue
            if want not in ci_text():
                print("FAIL\t%s\tCI 未跑 %s（声明 ci_gate 但 CI 里没有）" % (label, want)); continue
        elif chk.startswith("gate_exists:"):
            f = chk.split(":", 1)[1].strip()
            if LEVELS.get(f) != "block":
                print("FAIL\t%s\t门 %s 不存在或不是 block 级" % (label, f)); continue
        elif chk:
            print("FAIL\t%s\t未知 check 类型：%s" % (label, chk)); continue
        if kind == "none":
            debt += 1
            print("WARN\t%s\t无执行者（debt）%s" % (label, ("｜" + ent["gap"]) if ent.get("gap") else ""))
        else:
            enforced += 1
            print("OK\t%s\t%s%s" % (label, kind, ("｜" + chk) if chk else ""))
print("SUMMARY\t硬规则 %d 条：有执行者 %d / 无执行者 %d（debt）" % (debt + enforced, enforced, debt))
PYA8
)"
a8_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)      ok "$who — $what" ;;
    WARN)    echo "WARN $who：$what" ;;
    SKIP)    echo "SKIP $who：$what" ;;
    SUMMARY) echo "---  $who $what" ;;
    FAIL)          bad "[STRUCTURE] $who：$what"; a8_fail=1 ;;
  esac
done <<< "$A8_OUT"
[ -n "$A8_OUT" ] || { bad "[STRUCTURE] A8 检查未产出结果（Python 解析段异常/契约损坏）"; return "$fail"; }
[ "$a8_fail" = 0 ] || fail=1

# ---- A8b) 已退役旧角色名的残留扫描（工单 04：TM/TE/开发评审改名） ----
# 正式新名是 apt-tm / apt-te / apt-de；旧名 apt-tm / apt-testleader /
# apt-htm / apt-hte / apt-reviewer 一律清零。不要把新名 apt-tm 当旧名扫红。
A8B_FAIL=0
apt_scan_removed_roles() {
  python3 - "$REPO" <<'PYA8B'
import os, re, sys
repo = sys.argv[1]
# 只认工单 04 裁定退役的旧角色名；字面量拼接避免判据本体自扫。
NEEDLES = tuple("apt" + "-" + x for x in ("t" + "l", "testleader", "htm", "hte", "reviewer"))
ABBREV = ("t" + "l", "h" + "tm", "h" + "te")  # 成词才判，避开 itemize/system 之类
# ALLOW_FILES：判据本体/登记处/历史变更记录；新门的对应文件名按 W3 合并后布局。
ALLOW_FILES = {"90-structure.sh", "registry.yaml", "CHANGELOG.md", "README.md",
               "91-naming.sh", "10-a6b-perharness.sh", "15-a6h-baseline.sh",
               "16-a6i-workflow.sh", "apt_contract.yaml",
               "QUICKSTART.md", "test_apt.py", "test_matrix_herdr_thirdparty.sh",
               "test_spawn_helper.sh"}
BEHAVIOR_FILES = {"10-a6b-perharness.sh", "test_apt.py"}
REJECT_HINTS = ("dir_case", "assertEqual", "assertNotEqual", "assertNotIn",
                "assertFalse", "returncode", "rc=2", "rc = 2", "拒绝", "拒发")
REMOVAL_HINTS = ("移出", "退役", "不恢复", "改名", "旧名", "旧角色")
SCAN_DIRS = ["apt-dir", "tests", "scripts", "evals",
             "README.md", "DESIGN.md", "QUICKSTART.md"] + sorted(
    d for d in os.listdir(repo) if d.startswith("apt-"))
OLD_WORDS = tuple(re.escape(x) for x in ("testleader", "htm", "hte", "tl", "reviewer"))
for d in SCAN_DIRS:
    base = os.path.join(repo, d)
    if os.path.isfile(base):
        files_iter = [(repo, [], [d])]
    elif os.path.isdir(base):
        files_iter = os.walk(base)
    else:
        continue
    for root, dirs, files in files_iter:
        dirs[:] = [x for x in dirs if x != "attic" and not x.startswith(".")]
        for fn in files:
            if fn in ALLOW_FILES:
                continue
            p = os.path.join(root, fn)
            try:
                text = open(p, encoding="utf-8").read()
            except (UnicodeDecodeError, OSError):
                continue
            in_behavior = fn in BEHAVIOR_FILES
            # vendored 第三方参考文档里的英文缩写（如 tl;dr）不是角色名；不扫。
            if "references" in root.split(os.sep):
                continue
            for i, line in enumerate(text.splitlines(), 1):
                if any(h in line for h in REMOVAL_HINTS):
                    continue
                bare = re.sub(r"[A-Za-z0-9_]*apt.?(" + "|".join(OLD_WORDS) + r")[A-Za-z0-9_]*",
                              " ", line, flags=re.I)
                low = bare.lower()
                hit = any(n in low for n in NEEDLES) or any(
                    re.search(r"(?<![A-Za-z0-9_])" + a + r"(?![A-Za-z0-9_])", low) for a in ABBREV)
                if not hit:
                    continue
                if in_behavior and any(h in line for h in REJECT_HINTS):
                    continue
                print("FAIL\t旧角色名残留 %s:%d\t%s" % (os.path.relpath(p, repo), i, line.strip()[:100]))
print("SUMMARY\t旧角色名残留扫描完成")
PYA8B
}
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    FAIL) bad "[STRUCTURE] $who：$what"; A8B_FAIL=1 ;;
    SUMMARY) echo "---  $who $what" ;;
  esac
done <<< "$(apt_scan_removed_roles)"
[ "$A8B_FAIL" = 0 ] || fail=1
}


# 所有段跑完才汇总退出码：任一段的 return 都不会截断后面的段。
# 不能用 `if ! fn` —— 它会把 A3c 的 rc=4（无 git 基线 ⇒ INCONCLUSIVE）布尔化成 FAIL。
# 分类与 apt-dir/bin/apt 顶层一致：0=PASS；1|2=FAIL；3|4=INCONCLUSIVE；其它=门自身异常，按 FAIL。
fail=0
inconclusive=0
record_check_rc() {
  local rc="$1" name="$2"
  case "$rc" in
    0) : ;;
    1|2) fail=1 ;;
    3|4) inconclusive=1 ;;
    *) echo "门异常退出 rc=$rc：$name" >&3; fail=1 ;;
  esac
}
a1_check;     record_check_rc $? a1_check
a2_check;     record_check_rc $? a2_check
a2b_check;    record_check_rc $? a2b_check
a3_check;     record_check_rc $? a3_check
a3b_check;    record_check_rc $? a3b_check
a3c_check; record_check_rc "$?" a3c_check
a4_check;     record_check_rc $? a4_check
a6d_a7_check; record_check_rc $? a6d_a7_check
a8_check;     record_check_rc $? a8_check

if [ "$fail" != 0 ]; then
  echo "HAS_FAIL" >&3
  exit 1
elif [ "$inconclusive" = 1 ]; then
  echo "INCONCLUSIVE" >&3
  exit 4
fi
exit 0
