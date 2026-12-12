#!/usr/bin/env bash
# A2b 契约条目字段格式与跨文件引用
# 切片自 check-apt.sh 113-162（2026-11-21 P1 门拆分；语义未改）
# 2026-12-06 扩写：原只校验 skills.* 条目自身格式；追加「契约声明必须有人消费」五段——
#   ① *_gate 门名 → 磁盘 + registry ② profiles.<档>.gates 可解析 ③ standard.artifacts ⊆ full
#   ④ profiles 正交开关取值受控 ⑤ resource_locks / reproducibility 与 07-discipline.md 一致。
# 动机统一：契约里「只有声明、没有消费者」的字段改名/写错都静默通过，等于装饰。
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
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
[ -n "$A2B_OUT" ] || { bad "A2b 检查未产出结果（Python 解析段异常/契约损坏）"; exit "$fail"; }
a2b_fail=0
while IFS=$'\t' read -r st who what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)  ok "契约角色 $who：$what" ;;
    FAIL) bad "契约角色 $who：$what"; a2b_fail=1 ;;
  esac
done <<< "$A2B_OUT"
[ "$a2b_fail" = 0 ] || fail=1

# ---- ② 跨文件引用字段（2026-12-06）----
# 审计发现：workflow_contract 里的 * _gate 门名（acceptance_criteria_gate /
# verification_readiness_gate / change_control_gate）与 profiles.<档>.{artifacts,gates}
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
for key in ("acceptance_criteria_gate", "verification_readiness_gate", "change_control_gate"):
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
for pname in ("standard", "full"):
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
    elif pname == "standard":
        extra = [a for a in arts if a not in full_artifacts]
        if extra:
            print("FAIL\tprofiles.standard.artifacts 有 full 档不含的项：%s" % ",".join(extra))
        else:
            print("OK\tprofiles.standard.artifacts 是 full 的子集（%d 项）" % len(arts))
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
[ -n "$A2B_REF" ] || { bad "A2b 引用校验未产出结果（Python 解析段异常）"; exit "$fail"; }
while IFS=$'\t' read -r st msg; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "契约引用 $msg" ;;
    FAIL) bad "契约引用 $msg"; a2b_fail=1 ;;
  esac
done <<< "$A2B_REF"
[ "$a2b_fail" = 0 ] || fail=1

exit "$fail"
