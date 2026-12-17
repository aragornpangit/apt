#!/usr/bin/env bash
# evidence-loop-scaffold.sh —— 存量 device 轨 testplan 的取证回路迁移脚手架（2026-12-17）。
#
# 为什么需要：A23 要求 device 轨 testplan 必须带 `evidence_loop`（判据冻结 / 量具自证 / 预检 /
# 授权窗口 / 轮次台账 / 效率预算 / 裁决台账）。老计划一条没有，升级即红。手工补容易漏键，
# 脚手架负责补**形状**，不补**事实**：所有占位符都写成 TODO，而 A23 会把 TODO 当占位拒掉，
# 逼人真填——复制占位过不了门，这正是我们要的。
#
# 用法：
#   evidence-loop-scaffold.sh <项目根> [--check] [--emit-tools]
#   evidence-loop-scaffold.sh --help
#
# 退出码：0=无需迁移或已补骨架；1=--check 模式下发现待迁移计划；2=用法错；3=依赖缺失（python3+PyYAML）。
#
# --check       只列出待迁移的 testplan，不写盘（CI / 升级前体检用）。
# --emit-tools  额外把技能仓的 device-preflight.sh / instrument-selfcheck.sh 复制到 <项目根>/tools/
#               （已存在则不覆盖）。golden fixture 不代建——那份必须由项目自己提供已知采集。
set -u

ROOT=""
CHECK=0
EMIT=0

usage() { sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    --check) CHECK=1; shift ;;
    --emit-tools) EMIT=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "evidence-loop-scaffold: 未知参数 $1" >&2; usage >&2; exit 2 ;;
    *) ROOT="$1"; shift ;;
  esac
done
[ -n "$ROOT" ] || { echo "evidence-loop-scaffold: 缺 <项目根>" >&2; usage >&2; exit 2; }
[ -d "$ROOT" ] || { echo "evidence-loop-scaffold: 目录不存在：$ROOT" >&2; exit 2; }

command -v python3 >/dev/null 2>&1 && python3 -c 'import yaml' >/dev/null 2>&1 \
  || { echo "evidence-loop-scaffold: 需要 python3 + PyYAML" >&2; exit 3; }

SELF_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

TODO_PLANS="$(python3 - "$ROOT" <<'PY'
import glob, os, sys, yaml
root = sys.argv[1]
out = []
for path in sorted(glob.glob(os.path.join(root, "docs", "test", "plan", "*.tp*.yaml"))):
    try:
        doc = yaml.safe_load(open(path, encoding="utf-8")) or {}
    except Exception:
        continue
    if not isinstance(doc, dict):
        continue
    track = str(doc.get("track") or "").strip()
    if track != "device":
        # 2026-12-17 修：缺 track 的计划不能静默跳过——它既进不了 A23（A23 只看 device 轨），
        # 也会被 A14 判红，迁移清单若不点名就会漏掉整整一批（bcr-nh 实测有 4 份）。
        if track not in ("software",):
            out.append("NOTRACK\t" + path)
        continue
    if isinstance(doc.get("evidence_loop"), dict) and doc.get("evidence_loop"):
        continue
    out.append("TODO\t" + path)
print("\n".join(out))
PY
)"

TODO_LIST="$(printf '%s\n' "$TODO_PLANS" | awk -F'\t' '$1=="TODO"{print $2}')"
NOTRACK_LIST="$(printf '%s\n' "$TODO_PLANS" | awk -F'\t' '$1=="NOTRACK"{print $2}')"

if [ -z "$TODO_LIST" ] && [ -z "$NOTRACK_LIST" ]; then
  echo "evidence-loop-scaffold: 没有待迁移的 device 轨 testplan（无需动）"
  [ "$EMIT" = 1 ] || exit 0
fi

if [ -n "$NOTRACK_LIST" ]; then
  echo "缺 track（无法判定轨，A14 也会红；本脚本不改它们，先补 track: device|software）："
  printf '%s\n' "$NOTRACK_LIST" | sed 's/^/  - /'
fi

if [ "$CHECK" = 1 ]; then
  if [ -n "$TODO_LIST" ]; then
    echo "待迁移（缺 evidence_loop）："
    printf '%s\n' "$TODO_LIST" | sed 's/^/  - /'
    echo "处理：去掉 --check 重跑以补骨架，然后逐项把 TODO 换成真值（A23 会拒占位符）。"
  fi
  [ -n "$TODO_LIST" ] || [ -n "$NOTRACK_LIST" ] && exit 1
  exit 0
fi

while IFS= read -r plan; do
  [ -n "$plan" ] || continue
  cat >> "$plan" <<'BLOCK'

# —— 取证回路骨架（evidence-loop-scaffold.sh 生成；TODO 占位一律被 A23 拒，必须真填）——
# 判据冻结的**权威声明在 SPEC** 的 `## 验收判据` yaml 块（criteria_freeze: frozen_at / by: apt-dir /
# definitions），本节只能引用；SPEC 冻结必须早于这里的 frozen_at。
evidence_loop:
  criteria_freeze:
    frozen_at: "TODO"          # ISO 日期；必须与 SPEC 的 criteria_freeze.frozen_at 一致
    spec_version: "TODO"       # 与 SPEC 文件名 -V{N} 一致
  instrument:
    script: "TODO"             # 采集/分析脚本（项目内真实存在）
    sha256: "TODO"             # 64 位十六进制；改脚本必须重跑自证并更新
    selfcheck:
      fixture: "TODO"          # golden fixture 路径（必须真实存在；不代建）
      rc: 0
  preflight:
    command: "TODO"            # 例：bash tools/device-preflight.sh --serial <S>
    last_rc: 0
  authorization:
    windows: []                # 开跑后每轮必须归属某个已授权窗口（granted_by: apt-dir）
  risk_first:
    target_acs: []             # 能力上限类 AC（必须非空）
    verdict: pending           # feasible | infeasible | pending
  budget:
    rounds: 3
    wall_minutes: 60
    rulings: 4
    artifacts: 6
  rulings: []                  # 裁决台账：at / by: apt-dir / topic
  rounds: []                   # 轮次台账：round / at / verdict / reason / evidence / window / minutes
BLOCK
  echo "已补骨架：$plan"
done <<< "$TODO_LIST"

if [ "$EMIT" = 1 ]; then
  mkdir -p "$ROOT/tools"
  for tool in device-preflight.sh instrument-selfcheck.sh; do
    if [ -f "$ROOT/tools/$tool" ]; then
      echo "已存在，不覆盖：tools/$tool"
    elif [ -f "$SELF_DIR/$tool" ]; then
      cp "$SELF_DIR/$tool" "$ROOT/tools/$tool"
      chmod +x "$ROOT/tools/$tool" 2>/dev/null || true
      echo "已复制参考实现：tools/$tool"
    else
      echo "技能仓缺 $tool，跳过" >&2
    fi
  done
  echo "golden fixture 未代建：fixtures/ 下的已知采集必须由项目自己提供。"
fi

echo "下一步：① 在 SPEC 的 \`## 验收判据\` 块补 criteria_freeze（frozen_at / by: apt-dir / definitions）；"
echo "        ② 把骨架里的 TODO 逐项换成真值；③ 跑 apt verify --runtime 直到 A23 转绿。"
exit 0
