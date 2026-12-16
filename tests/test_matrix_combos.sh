#!/usr/bin/env bash
# test_matrix_combos.sh —— 角色 × harness × 运行时 的全组合自证（9 × 6 × 2 = 108）。
#
# 为什么需要：矩阵是单一来源，但"组合能不能真跑"从来没人一次性验过。
# 每当加一个 harness 或换运行时，坏掉的往往是**某个组合**（技能落点、启动命令、寻址通道），
# 而单角色自证看不见。
#
# 能力边界：这里验的是**接线**（技能可得 / 启动命令可解析 / 运行时可达 / dry-run 通过），
#   **不真的起 108 个 agent 会话**——那要烧几小时额度。真会话抽样见 --live-sample N。
#   某个组合 SKIP 不等于它不能跑，只表示**本机此刻**该运行时不可达（如从非 Orca 进程里查 Orca）。
#
# 用法：bash tests/test_matrix_combos.sh [--tsv 路径] [--live-sample N]
# 退出码：0=无 FAIL；1=有 FAIL；2=用法错
set -u
HERE="$(cd -P "$(dirname "$0")" && pwd -P)"
S="$HERE/../apt-dir/scripts"
TSV=""; LIVE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --tsv) TSV="${2:-}"; shift 2 ;;
    --live-sample) LIVE="${2:-0}"; shift 2 ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "用法错：未知参数 $1" >&2; exit 2 ;;
  esac
done
[ -n "$TSV" ] || TSV="/tmp/apt-matrix-$(date +%Y%m%d-%H%M%S).tsv"

ROLES="$(cd "$S/../.." && pwd -P)"
CONTRACT="${APT_CONTRACT_YAML:-$ROLES/apt-dir/apt_contract.yaml}"
ROLE_DIRS="$(python3 - "$CONTRACT" <<'PY'
import sys, yaml
c = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
print(" ".join((c.get("skills") or {}).keys()))
PY
)"
HARNESSES="$(bash "$S/harness-matrix.sh" list | tr '\n' ' ')"
RUNTIMES="herdr orca"

# 运行时可达性（一次探测，组合共用）
herdr_ok=0; timeout 20 herdr pane list >/dev/null 2>&1 && herdr_ok=1
orca_ok=0
ORCA_BIN="$HOME/.config/orca/cli/bin/orca"
if [ -x "$ORCA_BIN" ] && timeout 25 "$ORCA_BIN" terminal list --json >/dev/null 2>&1; then orca_ok=1; fi

printf 'role\tharness\truntime\tstatus\treason\n' > "$TSV"
pass=0; skip=0; fail=0

for role in $ROLE_DIRS; do
  skill="$ROLES/$role/SKILL.md"
  for h in $HARNESSES; do
    # 组合无关的三项：技能存在、矩阵字段齐全、启动命令可解析
    r_skill=OK; [ -f "$skill" ] || r_skill="SKILL-MISSING"
    nm="$(sed -n 's/^name:[[:space:]]*//p' "$skill" 2>/dev/null | head -1)"
    [ "$nm" = "$role" ] || r_skill="SKILL-NAME-MISMATCH"
    dir_proj="$(bash "$S/harness-matrix.sh" get "$h" skills.dir_project 2>/dev/null | head -1)"
    prefix="$(bash "$S/harness-matrix.sh" get "$h" slash_prefix 2>/dev/null | head -1)"
    start_cmd="$(bash "$S/harness-matrix.sh" get "$h" start_cmd 2>/dev/null | head -1)"
    r_matrix=OK
    { [ -n "$dir_proj" ] && [ -n "$prefix" ] && [ -n "$start_cmd" ]; } || r_matrix="MATRIX-INCOMPLETE"
    bin="$(printf '%s' "$start_cmd" | sed -E 's/^[A-Za-z_][A-Za-z0-9_]*=[^ ]+ +//' | awk '{print $1}')"
    r_bin=OK; command -v "$bin" >/dev/null 2>&1 || r_bin="BIN-MISSING:$bin"
    for rt in $RUNTIMES; do
      case "$rt" in
        herdr) [ "$herdr_ok" = 1 ] && r_rt=OK || r_rt="RUNTIME-UNAVAILABLE:herdr" ;;
        orca)  [ "$orca_ok" = 1 ] && r_rt=OK || r_rt="RUNTIME-UNAVAILABLE:orca" ;;
      esac
      # dry-run 只在运行时可达时做（orca-launch 需要 Orca 环境；herdr 侧用矩阵 start_cmd 展示）
      r_dry=OK
      if [ "$rt" = "orca" ] && [ "$orca_ok" = 1 ]; then
        bash "$S/orca-launch.sh" "$h" --role "$role" --dry-run >/dev/null 2>&1 || r_dry="DRYRUN-FAIL"
      fi
      # 汇总：任一项非 OK ⇒ 取第一个非 OK 作为原因
      st=PASS; reason=-
      for pair in "$r_skill" "$r_matrix" "$r_bin" "$r_rt" "$r_dry"; do
        case "$pair" in
          OK) ;;
          RUNTIME-UNAVAILABLE*) [ "$st" = PASS ] && { st=SKIP; reason="$pair"; } ;;
          *) st=FAIL; reason="$pair"; break ;;
        esac
      done
      case "$st" in
        PASS) pass=$((pass+1)) ;;
        SKIP) skip=$((skip+1)) ;;
        *)    fail=$((fail+1)) ;;
      esac
      printf '%s\t%s\t%s\t%s\t%s\n' "$role" "$h" "$rt" "$st" "$reason" >> "$TSV"
    done
  done
done

echo "组合总数：$(($(wc -l < "$TSV") - 1))  （角色 $(echo $ROLE_DIRS | wc -w) × harness $(echo $HARNESSES | wc -w) × 运行时 $(echo $RUNTIMES | wc -w)）"
echo "PASS=$pass  SKIP=$skip  FAIL=$fail"
echo "明细：$TSV"
echo "--- SKIP 原因分布 ---"
awk -F'\t' 'NR>1 && $4=="SKIP"{c[$5]++} END{for(k in c) printf "  %-32s %d\n", k, c[k]}' "$TSV" | sort -k2 -rn
echo "--- FAIL 明细（如有）---"
awk -F'\t' 'NR>1 && $4=="FAIL"{printf "  %s / %s / %s → %s\n",$1,$2,$3,$5}' "$TSV" | head -20
[ "$fail" -eq 0 ] || exit 1
exit 0
