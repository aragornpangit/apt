#!/usr/bin/env bash
# A2b 契约 skills 条目字段格式
# 切片自 check-apt.sh 113-162（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A2b) 契约 skills 条目字段格式 =="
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

exit "$fail"
