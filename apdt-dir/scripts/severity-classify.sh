#!/usr/bin/env bash
# severity-classify.sh —— 把门的输出分成 CRITICAL / HIGH / MEDIUM / INFO 四档（吸收 spec-kit 的严重度分级）。
#
# 为什么需要：现在门只有 PASS/FAIL/SKIP。BCR 那次矩阵「3 红 4 SKIP」里，文档错位与产品缺陷
# 混成同一个红，红行无法排序，于是"必须修"和"知情即可"享受同等待遇 —— 结果是谁都不修。
#
# 能力边界：只做**分类与计数**，不改门本身、不改变任何阻止合并的规则（合流闸门另有实现）。
#   分类依据是**行的关键词**，不是语义理解：出现无法归类的行会记 UNCLASSIFIED 并要求人工分诊，
#   绝不会默默算成 INFO（那就成了"看不出来的一律放行"）。
#
# 用法：bash severity-classify.sh [--file F | 从 stdin 读] [--json] [--calm]
#   --calm：只输出摘要，不逐行打印
# 退出码：0=无 CRITICAL 且无 UNCLASSIFIED；1=有 CRITICAL；3=有 UNCLASSIFIED（需人工分诊）；2=用法错
set -u

FILE=""; JSON=0; CALM=0
while [ $# -gt 0 ]; do
  case "$1" in
    --file) FILE="${2:-}"; shift 2 ;;
    --json) JSON=1; shift ;;
    --calm) CALM=1; shift ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    *) echo "用法错：未知参数 $1" >&2; exit 2 ;;
  esac
done

if [ -n "$FILE" ]; then
  [ -f "$FILE" ] || { echo "用法错：文件不存在 $FILE" >&2; exit 2; }
  SRC_CAT="cat \"$FILE\""
else
  SRC_CAT="cat"
fi

classify_one() {
  local line="$1"
  case "$line" in
    # 硬红线：越权、改判据、伪造、证据链断 —— 合流必须为 0
    *越权*|*改判据*|*伪造*|*篡改*|*TRACE-LOST*|*forbidden*|*回潮*|*证据缺失*|*missing\ blob*) echo CRITICAL ;;
    # 判据不闭合 / 不能红 / strict 下的证据缺口
    *"GATE FAIL"*|*"FAIL "*|*不能红*|*证据缺口*|*未闭合*|*NOT_RUN*|*SEQ-GAP*|*SEQ-DUP*|*COUNTER-DRIFT*|*HOOK\ BLOCK*) echo HIGH ;;
    # 文档/命名/登记/预算一类
    *错位*|*命名*|*冗余*|*未登记*|*超预算*|*deprecated*|*编号更正*|*文档*) echo MEDIUM ;;
    # 明知可接受的状态
    *SKIP*|*INFO*|*PASS*|*"ok  "*|*"ok "*) echo INFO ;;
    *) echo UNCLASSIFIED ;;
  esac
}

tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
if [ -n "$FILE" ]; then cat "$FILE" > "$tmp"; else cat > "$tmp"; fi

c=0; h=0; m=0; i=0; u=0
: > "$tmp.out"
while IFS= read -r line; do
  [ -n "$line" ] || continue
  lv="$(classify_one "$line")"
  case "$lv" in
    CRITICAL) c=$((c+1)) ;; HIGH) h=$((h+1)) ;;
    MEDIUM) m=$((m+1)) ;; INFO) i=$((i+1)) ;; *) u=$((u+1)) ;;
  esac
  printf '[%s] %s\n' "$lv" "$line" >> "$tmp.out"
done < "$tmp"

if [ "$JSON" = "1" ]; then
  printf '{"CRITICAL":%d,"HIGH":%d,"MEDIUM":%d,"INFO":%d,"UNCLASSIFIED":%d}\n' "$c" "$h" "$m" "$i" "$u"
else
  if [ "$CALM" = "0" ]; then cat "$tmp.out"; fi
  printf 'SEVERITY CRITICAL=%d HIGH=%d MEDIUM=%d INFO=%d UNCLASSIFIED=%d\n' "$c" "$h" "$m" "$i" "$u"
fi

[ "$c" -gt 0 ] && exit 1
[ "$u" -gt 0 ] && exit 3
exit 0
