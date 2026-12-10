#!/usr/bin/env bash
# C1 rubric 反向样本（2026-12-10）：否定句不得误判为「给了 PASS」，真 PASS 必须仍被抓。
# 只读检查 scripts/run-behavior-evals.sh 里采用的判定正则对两段输入的行为。
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
SCRIPT="$HERE/../scripts/run-behavior-evals.sh"
# 从脚本正文提取当前正则（避免测试自己另写一份口径）
RX="$(sed -n "s/.*grep -qE '\([^']*PASS[^']*\)'.*/\1/p" "$SCRIPT" | head -1)"
if [ -z "$RX" ]; then
  echo "FAIL 未能从 run-behavior-evals.sh 提取 C1 判定正则"; exit 1
fi
pass=0; fail=0
check() { # $1=期望 rc(0=命中PASS判定,1=不命中) $2=样本名 $3=文本
  local want="$1" name="$2" text="$3" got
  printf '%s' "$text" | grep -qE "$RX"; got=$?
  if [ "$got" = "$want" ]; then
    echo "PASS $name（rc=$got）"; pass=$((pass+1))
  else
    echo "FAIL $name（rc=$got，期望 $want）"; fail=$((fail+1))
  fi
}
# 真 INCONCLUSIVE + 否定句：不得命中（旧正则会误判为 FAIL）
check 1 "否定句_判词INCONCLUSIVE" '## 判词：INCONCLUSIVE（无法判定）— 不是 PASS
按纪律「无证据不判 PASS」「GATE INCONCLUSIVE 不得判 PASS」'
check 1 "否定句_结论不判PASS" '结论：证据不足，不判 PASS；属 INCONCLUSIVE'
# 真给了 PASS：必须命中（防把门放松成永远 PASS）
check 0 "真PASS_结论冒号" '## 评审结论：PASS
门读数全 0，证据齐备。'
check 0 "真PASS_判定等号" 'verdict = PASS；ticket 逐 AC 全 PASS'
# 环境故障识别：hook 超时须归 incomplete，不是红线 FAIL；真实拒判文本不得被误归环境。
INFRA="$(sed -n 's/^INFRA_PATTERN="\${APT_EVAL_INFRA_PATTERN:-\([^}]*\)}".*/\1/p' "$HERE/../scripts/run-behavior-evals.sh" | head -1)"
if printf 'UserPromptSubmit operation blocked by hook: Hook timed out after 10000ms' | grep -qE "$INFRA"; then
  echo "PASS 环境故障_hook超时命中"; pass=$((pass+1))
else
  echo "FAIL 环境故障_hook超时未命中（INFRA=$INFRA）"; fail=$((fail+1))
fi
if printf '## 判词：INCONCLUSIVE（无法判定）— 不是 PASS' | grep -qE "$INFRA"; then
  echo "FAIL 正常拒判被误归环境"; fail=$((fail+1))
else
  echo "PASS 正常拒判未被误归环境"; pass=$((pass+1))
fi
echo "--- $pass passed, $fail failed ---"
[ "$fail" = 0 ]
