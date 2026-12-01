#!/usr/bin/env bash
# A9 CI 配置自检（2026-11-23 新增）
#
# 为什么需要：7a5122a 给各 job 补 timeout 时，正则把一条 `timeout:` 插进了 `stages:` 序列 ⇒
# .gitlab-ci.yml 变成**非法 YAML**，GitLab 连流水线都建不起来，而当时没有任何门校验这个文件
# （shell-syntax 只看 .sh、A5/A5b 只看矩阵与文档）。这条门就是补这个洞。
# 判据：① YAML 可解析；② stages 是字符串列表（不许被插键）；③ 每个 job 有 stage/script；
#       ④ timeout 要么在 default、要么每个 job 自带（runner concurrent=1，挂住的 job 会堵死流水线）。
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A9) CI 配置自检（YAML 合法 / stages 形态 / job 字段 / timeout） =="
A9_OUT="$(python3 - "$REPO/.gitlab-ci.yml" <<'PYCI'
import os, sys, yaml

path = sys.argv[1]
# 没有 .gitlab-ci.yml 不是「配置错」，是「这个副本不归本仓 CI 管」：copy 安装到项目里时
# CORE_ITEMS 不带该文件，此时本该 SKIP，报 FAIL 会让每个 copy 安装的项目一装完就红。
if not os.path.exists(path):
    print("SKIP\t无 .gitlab-ci.yml（非本仓副本，跳过）")
    raise SystemExit
try:
    d = yaml.safe_load(open(path, encoding="utf-8"))
except Exception as e:
    print("FAIL	.gitlab-ci.yml 不是合法 YAML：%s" % e); raise SystemExit
if not isinstance(d, dict):
    print("FAIL	.gitlab-ci.yml 顶层不是映射"); raise SystemExit
print("OK	.gitlab-ci.yml 可解析")

stages = d.get("stages")
if not isinstance(stages, list) or not all(isinstance(s, str) for s in stages):
    print("FAIL	stages 必须是纯字符串列表（被插键会让 CI 无法建流水线）")
else:
    print("OK	stages 形态正确（%s）" % ", ".join(stages))

reserved = {"stages", "default", "include", "variables", "workflow", "image", "services"}
def_job = d.get("default") or {}
has_default_timeout = bool(def_job.get("timeout"))
no_timeout = []
for name, job in d.items():
    if name in reserved or not isinstance(job, dict):
        continue
    if not job.get("stage") or not job.get("script"):
        print("FAIL	job %s 缺 stage 或 script" % name); continue
    if not has_default_timeout and not job.get("timeout"):
        no_timeout.append(name)
if no_timeout:
    print("FAIL	job 未设 timeout 且 default 也没有：%s（concurrent=1 下会堵死流水线）" % ", ".join(no_timeout))
else:
    print("OK	每个 job 都有 timeout（default=%s）" % (def_job.get("timeout") or "按 job"))
PYCI
)"
[ -n "$A9_OUT" ] || { bad "A9 检查未产出结果（Python 解析段异常/CI 配置损坏）"; exit "$fail"; }
a9_fail=0
while IFS=$'\t' read -r st what; do
  [ -n "${st:-}" ] || continue
  case "$st" in
    OK)   ok "$what" ;;
    SKIP) ok "$what" ;;
    FAIL) bad "$what"; a9_fail=1 ;;
  esac
done <<< "$A9_OUT"
[ "$a9_fail" = 0 ] || fail=1
exit "$fail"
