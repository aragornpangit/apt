#!/usr/bin/env bash
# A5b 运行平台矩阵完整性
# 切片自 check-apt.sh 259-304（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo
echo "== A5b) harness 运行平台矩阵完整性（runtimes: / ades:，成员带 kind） =="
# 一次 python 解析矩阵（runtimes/ades 成员、harness 名单、平台 status、doorbell）；
# 原先 platform-list/list/get + 三次 python ≈ 4 个子进程。
A5B_ONE="$(python3 - "$MATRIX_YAML" <<'PYA'
import sys, yaml
m = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
def clean(v):
    return str(v).replace("\x1f", " ").replace("\x1e", " ")
for sec in ("runtimes", "ades"):
    for name, node in (m.get(sec) or {}).items():
        kind = (node or {}).get("kind", "")
        print("PLAT\t" + clean(sec + "/" + str(name)) + "\t" + clean(kind))
for h in (m.get("harnesses") or {}):
    print("HARNESS\t" + clean(h))
for p in ("herdr", "orca"):
    st = (((m.get("runtimes") or {}).get(p) or {}).get("status")) or (((m.get("ades") or {}).get(p) or {}).get("status")) or ""
    print("STATUS\t" + p + "\t" + clean(st))
print("DOORBELL\t" + clean((((m.get("runtimes") or {}).get("herdr") or {}).get("doorbell") or "")))
PYA
)"
PLAT="$(printf '%s\n' "$A5B_ONE" | sed -n 's/^PLAT\t//p')"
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
HARNESS_LIST="$(printf '%s\n' "$A5B_ONE" | sed -n 's/^HARNESS\t//p')"
for p in herdr orca; do
  if printf '%s\n' "$HARNESS_LIST" | grep -qx "$p"; then bad "运行平台成员 $p 混入 harnesses 列表"; else ok "运行平台成员 $p 未混入 harnesses"; fi
done
# 两平台都必须是已启用状态（不得被标成 disabled 而实际仍有文档/脚本宣称可用）
while IFS=$'\t' read -r p st; do
  [ -n "$p" ] || continue
  if [ "$st" = "active" ]; then ok "运行平台 $p status=active"; else bad "运行平台 $p status 应为 active（实得 [$st]）"; fi
done < <(printf '%s\n' "$A5B_ONE" | sed -n 's/^STATUS\t//p')
# platform_docs 单独解析契约（矩阵已在 A5B_ONE 一次取齐）。
A5B_META="$(python3 - "$CONTRACT_YAML" <<'PYM'
import sys, yaml
c = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
for x in c.get("platform_docs") or []:
    print("DOC\t" + str(x))
PYM
)"
# 运行平台适配文档（platform_docs）存在性
while IFS=$'\t' read -r kind val; do
  [ "${kind:-}" = DOC ] || continue
  [ -n "$val" ] || continue
  if [ -s "$REPO/apt-dir/harness/$val" ]; then ok "运行平台适配文档 $val"; else bad "运行平台适配文档缺失或为空：$val"; fi
done <<< "$A5B_META"

# herdr 门铃唯一通道（2026-12-14 用户裁定：harness 跑在 herdr 上就用 `herdr agent prompt`，
# 即 CLI 自己描述的 "Submit a prompt to an agent"）。此前 send-msg.sh 在拿不到 agent_prompted
# 时会退回 `pane send-text` + `pane send-keys enter`——那是敲终端，不经过 agent 提交面、
# 输入框被占时 Enter 会被吞，于是「命令没报错」被当成送达。该失效模式必须由门守，不靠 review 记得。
# 判据只查实现与矩阵/文档不再宣称降级，不去锁中文句子。
SENDMSG="$REPO/apt-dir/scripts/send-msg.sh"
if [ -f "$SENDMSG" ]; then
  if grep -q 'agent prompt' "$SENDMSG" && grep -q 'agent_prompted' "$SENDMSG"; then
    ok "门铃 send-msg.sh 用 herdr agent prompt 且以 agent_prompted 为送达判据"
  else
    bad "门铃 send-msg.sh 未用 herdr agent prompt / 无 agent_prompted 判据（herdr 唯一门铃通道）"
  fi
  # 只允许 agent_prompted 失败分支里出现 pane 级发送作**诊断**不算：直接禁掉两个 pane 发送动词的降级用法。
  if grep -nE '(apt_herdr|herdr)[[:space:]]+pane[[:space:]]+send-(text|keys)' "$SENDMSG" >/dev/null 2>&1; then
    bad "门铃 send-msg.sh 仍存在 pane send-text / send-keys 降级（herdr 唯一通道不得踩键盘）"
  else
    ok "门铃 send-msg.sh 无 pane send-text / send-keys 降级"
  fi
  # 失败必须如实报未送达（rc=5），不得静默成功。
  if grep -q 'exit 5' "$SENDMSG"; then ok "门铃 send-msg.sh 未送达时 rc=5（不假称已通知）"; else bad "门铃 send-msg.sh 缺 exit 5（未送达静默成功）"; fi
else
  bad "缺 send-msg.sh，门铃通道无法校验"
fi

# 运行适配器私有退出码必须自带「退出码」说明段（2026-11-22 审计遗留，2026-12-14 收口）。
# 门禁类退出码由契约 `exit_codes` 统一；但运行适配器另有私有码 —— close-helper 的 rc=3
# 「有未读回报不关」、ctx-budget 的 rc=5「已达动作线」、spawn-helper 的 rc=5「建了但解析不到
# handle」——这些从契约表推不出来，不写头部就只能读源码猜。判据取「用了 exit 4/5 就必须有
# 声明段」：只用 0/1/2/3 的与契约表一致，不强制重写。
_nodecl=""
for f in "$REPO"/apt-dir/scripts/*.sh; do
  [ -f "$f" ] || continue
  if grep -qE 'exit (4|5)\b' "$f" && ! grep -q '退出码' "$f"; then
    _nodecl="${_nodecl:+$_nodecl,}$(basename "$f")"
  fi
done
if [ -z "$_nodecl" ]; then
  ok "运行适配器私有退出码均已声明（用 exit 4/5 的脚本头部须有「退出码」段）"
else
  bad "以下脚本用私有退出码 exit 4/5 但头部未声明含义：$_nodecl"
fi
DB="$(printf '%s\n' "$A5B_ONE" | sed -n 's/^DOORBELL\t//p' | head -1)"
case "$DB" in
  *'agent prompt'*) ok "矩阵 runtimes.herdr.doorbell 指向 herdr agent prompt" ;;
  *) bad "矩阵 runtimes.herdr.doorbell 应指向 herdr agent prompt（实得 [$DB]）" ;;
esac
case "$DB" in
  *'send-text'*) bad "矩阵 runtimes.herdr.doorbell 仍宣称退回 pane send-text" ;;
  *) ok "矩阵 runtimes.herdr.doorbell 未宣称 pane send-text 降级" ;;
esac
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
  rd_case APT_PLATFORM       bogus  ""     2
  none_out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" bash "$RDETECT" 2>/dev/null)"; none_rc=$?
  if [ "$none_out" = "none" ] && [ "$none_rc" = 0 ]; then ok "runtime-detect: 无运行平台标记 ⇒ none（rc=0）"; else bad "runtime-detect: 无运行平台标记应输出 none 且 rc=0（实得 out=$none_out rc=$none_rc）"; fi
  conf_out="$(env -i PATH="$PATH" HOME="${HOME:-/tmp}" HERDR_PANE_ID=1-1 ORCA_TERMINAL_HANDLE=t-1 bash "$RDETECT" 2>/dev/null)"; conf_rc=$?
  if [ "$conf_out" = "unknown" ] && [ "$conf_rc" = 1 ]; then ok "runtime-detect: 双命中 ⇒ unknown（rc=1，fail-closed）"; else bad "runtime-detect: 双命中应输出 unknown 且 rc=1（实得 out=$conf_out rc=$conf_rc）"; fi
fi

exit "$fail"
