#!/usr/bin/env bash
# run-negative.sh —— 负控运行器（P1，2026-11-21）
#
# 为什么需要：一道门如果只会变绿，就不是门。每个 check 的 registry 条目要带 `negative`：
# 一段在**仓库副本**里制造违规的 shell 命令；跑完这段再跑该 check，必须按声明的方式失败：
#   默认（block 级门）期望 rc=1（判据失败）。rc=0 说明门抓不到；rc=2/3/4 说明门根本
#   没跑到判据（用法错 / 缺依赖 / INCONCLUSIVE）—— 这两种都不算负控通过。
#   条目可声明 `expect: warn`（warn 级门：必须 rc=0 且输出里真出现 WARN）或 `expect: <码>`。
#   2026-11-22 修：此前只判「退出码非 0」，门因缺依赖崩掉也算「按预期变红」。
# 没有负控样本的条目（negative: pending）本脚本只报 PENDING，不算通过。
#
# 用法：bash apt-dir/checks/run-negative.sh [--only <file>] [--keep]
# 退出码：0 = 所有已声明的负控都按预期变红；1 = 有负控没红 / 门没跑起来；2 = 用法错。
set -u
ONLY=""
KEEP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --only) ONLY="${2:?missing value}"; shift ;;
    --keep) KEEP=1 ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
  shift
done

# 解释器解析（同 checks/_lib.sh）：PATH 上第一个 python3 未必带 PyYAML。
PY="${APT_PYTHON:-}"
if [ -z "$PY" ] || ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
  for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY="$c"; break; fi
  done
fi
[ -n "${APT_PYTHON:-}" ] && PY="$APT_PYTHON"
command -v "${PY:-python3}" >/dev/null 2>&1 && "${PY:-python3}" -c 'import yaml' >/dev/null 2>&1 \
  || { echo "run-negative: 需要 python3 + PyYAML（apt-dir/requirements.txt，或设 APT_PYTHON）" >&2; exit 3; }

CHECKS_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO="$(cd -P "$CHECKS_DIR/../.." && pwd -P)"
TMPROOT="$(mktemp -d "${TMPDIR:-/tmp}/apt-neg.XXXXXX")"
cleanup() { [ "$KEEP" = 1 ] || rm -rf "$TMPROOT"; }
trap cleanup EXIT

# 样本命令里的裸 `python3` 必须落在带 PyYAML 的解释器上（同 checks/_lib.sh 的 PATH shim 思路）。
PY_SHIM="$(mktemp -d "${TMPDIR:-/tmp}/apt-neg-py.XXXXXX")"
ln -sf "$(command -v "$PY")" "$PY_SHIM/python3" 2>/dev/null || true
trap 'rm -rf "$PY_SHIM"; cleanup' EXIT

pass=0; failn=0; pending=0
while IFS=$'\t' read -r file neg level expect; do
  [ -n "$file" ] || continue
  if [ -n "$ONLY" ] && [ "$file" != "$ONLY" ]; then continue; fi
  if [ "$neg" = "pending" ] || [ -z "$neg" ]; then
    printf 'PENDING  %-26s 负控未声明\n' "$file"
    pending=$((pending+1))
    continue
  fi
  work="$TMPROOT/$file"
  mkdir -p "$work"
  # 仓库副本（排除 .git 与 node_modules 之外的重量目录，保持检查可跑）
  ( cd "$REPO" && tar --exclude=.git -cf - . ) | ( cd "$work" && tar -xf - )
  # 制造违规（样本里可能直接写 `python3 -c`，用 shim 把 python3 钉到带 PyYAML 的解释器）
  if ! ( cd "$work" && PATH="$PY_SHIM:$PATH" bash -c "$neg" ) >/dev/null 2>&1; then
    printf 'FAIL     %-26s 负控样本本身执行失败：%s\n' "$file" "$neg"
    failn=$((failn+1)); continue
  fi
  # 跑该门，并按声明核对「失败形态」。
  # 必须显式清空 APT_SKILLS_DIR / APT_CHECK_ROOT / APT_CONTRACT_YAML：调用者若按
  # 「检查被服务项目」的用法导出过它们，门会去校验那个项目而不是本副本 —— 注入无效、负控假绿。
  # expect=warn 时必须开 verbose：WARN 走的是 ok()（stdout），而 _lib.sh 在 VERBOSE=0 时把
  # stdout 整个丢进 /dev/null —— 不开 verbose，负控看不见 WARN，会误报「输出里没有 WARN」。
  v=0; [ "${expect:-}" = warn ] && v=1
  out="$( cd "$work" && APT_CHECK_VERBOSE=$v APT_SKILLS_DIR= APT_CHECK_ROOT= APT_CONTRACT_YAML= \
           bash "apt-dir/checks/$file" 2>&1 )"; rc=$?
  case "${expect:-}" in
    warn)
      if [ "$rc" = 0 ] && printf '%s' "$out" | grep -q 'WARN'; then
        printf 'OK       %-26s 注入后按预期告警（rc=0 且有 WARN）\n' "$file"; pass=$((pass+1))
      else
        printf 'FAIL     %-26s 期望 rc=0 且输出含 WARN，实得 rc=%s%s\n' "$file" "$rc" \
          "$(printf '%s' "$out" | grep -q 'WARN' || printf '，输出里没有 WARN')"
        failn=$((failn+1))
      fi ;;
    ''|1)
      if [ "$rc" = 1 ]; then
        printf 'OK       %-26s 注入后按预期变红（rc=1 判据失败）\n' "$file"; pass=$((pass+1))
      elif [ "$rc" = 0 ]; then
        printf 'FAIL     %-26s 注入违规后仍然全绿（这条门抓不到）\n' "$file"; failn=$((failn+1))
      else
        printf 'FAIL     %-26s 期望 rc=1（判据失败），实得 rc=%s —— 门没跑到判据（用法/依赖/INCONCLUSIVE），不算负控通过\n' "$file" "$rc"
        failn=$((failn+1))
      fi ;;
    *)
      if [ "$rc" = "$expect" ]; then
        printf 'OK       %-26s 注入后 rc=%s（按条目声明）\n' "$file" "$rc"; pass=$((pass+1))
      else
        printf 'FAIL     %-26s 期望 rc=%s，实得 rc=%s\n' "$file" "$expect" "$rc"; failn=$((failn+1))
      fi ;;
  esac
done < <("$PY" - "$CHECKS_DIR/registry.yaml" <<'PYNEG'
import sys, yaml
reg = yaml.safe_load(open(sys.argv[1], encoding='utf-8')) or {}
for e in reg.get('checks') or []:
    print(f"{e.get('file','')}\t{e.get('negative','pending')}\t{e.get('level','')}\t{e.get('expect','')}")
PYNEG
)

echo
echo "负控结果：ok=$pass fail=$failn pending=$pending"
[ "$failn" = 0 ] || exit 1
exit 0
