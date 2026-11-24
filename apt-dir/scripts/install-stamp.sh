#!/usr/bin/env bash
# install-stamp.sh —— copy 安装的版本戳：写入 / 读取 / 漂移检测。
#
# 为什么需要（2026-11-24）：
#   copy 安装把 apt-dir/ 整份复制到目标项目，此后**没有任何东西**知道它是哪一版的。
#   技能仓升级后，项目里那份依旧安静地按旧判据跑 —— 项目「看起来有 apt-dir/」，
#   跑出来的结论却是旧的。v7.2.0 收件箱修复就是这样差点漏在存量项目外的：
#   只有真正用旧 lib-apt.sh 发信时才会暴露，而发信脚本不会自报版本。
#
# 戳的形态：<项目根>/apt-dir/.apt-install.json（copy 模式由 install-skills.sh 写入）。
#   link 布局是「真实目录 + 逐项软链」，apt-dir 本身不是软链；此时写出来的戳落在项目目录，
#   不会污染技能仓（判定条件就是 apt-dir 是否为软链）。
#   字段：version / commit / date / installed_at / source（技能仓绝对路径）。
#   `.apt-install.json` 不在 install-skills.sh 的 CORE_ITEMS 里，镜像替换时**不会被删**
#   （否则每次重装都先删戳再写戳，中途失败就丢版本信息）；install-skills.sh 主动覆盖它。
#
# 判据（check）：戳里的 version ≠ 当前 apt-dir/apt_contract.yaml 的 version ⇒ 漂移。
#   这里比较的是「戳声称的版本」与「磁盘上真实的契约版本」，两者必须一致 ——
#   戳被手改、或 copy 时只部分更新了文件，都会被抓到。
#
# 用法：
#   bash install-stamp.sh write   [--root <项目根>] [--source <技能仓>]
#   bash install-stamp.sh read    [--root <项目根>] [--json]
#   bash install-stamp.sh check   [--root <项目根>] [--quiet]
#
# 退出码：0 = 无漂移 / 写入成功 / 非 copy 安装（无戳是正常形态）；
#         1 = 漂移（check）；2 = 用法错；3 = 缺依赖（python3 + PyYAML）；
#         4 = INCONCLUSIVE（有 apt-dir/ 却读不到契约版本，无法判定）。
set -u

MODE="${1:-}"; shift 2>/dev/null || true
ROOT=""; SOURCE=""; JSON=0; QUIET=0
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="${2:?missing root}"; shift 2 ;;
    --source) SOURCE="${2:?missing source}"; shift 2 ;;
    --json) JSON=1; shift ;;
    --quiet) QUIET=1; shift ;;
    -*) echo "install-stamp: unknown arg $1" >&2; exit 2 ;;
    *) echo "install-stamp: 多余参数 $1" >&2; exit 2 ;;
  esac
done
SELF_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
case "$MODE" in
  write|read|check) ;;
  *) sed -n '2,28p' "$0"; exit 2 ;;
esac

# 项目根解析：--root 优先；否则用 lib-apt 的 apt_root（worktree 里也指回主树）；
# 再不行就按本脚本位置推（<项目根>/apt-dir/scripts/install-stamp.sh）。
if [ -z "$ROOT" ]; then
  if [ -f "$SELF_DIR/lib-apt.sh" ]; then
    # shellcheck disable=SC1091
    . "$SELF_DIR/lib-apt.sh"
    ROOT="$(apt_root 2>/dev/null || true)"
  fi
  [ -n "$ROOT" ] || ROOT="$(cd -P "$SELF_DIR/../.." && pwd -P)"
fi
[ -d "$ROOT" ] || { echo "install-stamp: 项目根不存在：$ROOT" >&2; exit 2; }
ROOT="$(cd -P "$ROOT" && pwd -P)"
STAMP="$ROOT/apt-dir/.apt-install.json"
CONTRACT="$ROOT/apt-dir/apt_contract.yaml"

PY="${APT_PYTHON:-}"
if [ -z "$PY" ] || ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
  for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY="$c"; break; fi
  done
fi
if [ -z "$PY" ] || ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
  echo "install-stamp: 需要 python3 + PyYAML（python3 -m pip install -r apt-dir/requirements.txt，或设 APT_PYTHON）" >&2
  exit 3
fi

if [ "$MODE" = "write" ]; then
  # 只给 copy 安装写戳：link 模式下 apt-dir 是指向技能仓的软链，写进去就是污染技能仓。
  if [ -L "$ROOT/apt-dir" ]; then
    [ "$QUIET" = 1 ] || echo "install-stamp: 软链安装，不写戳（版本始终跟随技能仓）"
    exit 0
  fi
  [ -f "$CONTRACT" ] || { echo "install-stamp: 缺 $CONTRACT，拒绝写戳" >&2; exit 4; }
  if [ -z "$SOURCE" ]; then SOURCE="$SELF_DIR/../.."; fi
  SOURCE="$(cd -P "$SOURCE" 2>/dev/null && pwd -P)" || SOURCE=""
  "$PY" - "$CONTRACT" "$STAMP" "$SOURCE" <<'PYWRITE'
import datetime, json, os, subprocess, sys, yaml

contract, stamp, source = sys.argv[1], sys.argv[2], sys.argv[3]
c = yaml.safe_load(open(contract, encoding="utf-8")) or {}
version = str(c.get("version") or "").strip()
if not version:
    sys.exit("install-stamp: 契约缺 version，拒绝写戳")
commit = ""
if source:
    try:
        commit = subprocess.run(
            ["git", "-C", source, "rev-parse", "--short", "HEAD"],
            capture_output=True, text=True, timeout=10,
        ).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        commit = ""
data = {
    "version": version,
    "date": str(c.get("date") or ""),
    "commit": commit,
    "source": source,
    "installed_at": datetime.datetime.now().astimezone().isoformat(timespec="seconds"),
}
tmp = stamp + ".tmp"
with open(tmp, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
os.replace(tmp, stamp)   # 原子替换：写到一半被打断不会留半截 JSON
print(f"install-stamp: 已写 {stamp}（version {version}{', commit ' + commit if commit else ''}）")
PYWRITE
  exit $?
fi

# read / check：没有 apt-dir/ 或没有戳，都不算漂移。
# 为什么「无戳」不判红：v7.2.0 之前安装的项目本来就没有戳，把它判红等于让存量项目一升级就先红一片。
# 无戳只在 check 的 verbose 输出里提示一次「未安装版本戳，建议重装」。
if [ ! -f "$CONTRACT" ]; then
  echo "install-stamp: 没有 apt-dir/apt_contract.yaml（非 apt 安装），跳过" >&2
  exit 0
fi
if [ ! -f "$STAMP" ]; then
  if [ "$MODE" = "read" ]; then
    echo "null"
  elif [ "$QUIET" != 1 ]; then
    echo "install-stamp: 无版本戳（v7.2.0 之前的安装）；重跑 install-skills.sh 即可写入"
  fi
  # 无戳时至少给出磁盘契约的版本：只报「不知道」等于把信息藏起来，而契约版本就在手边。
  "$PY" - "$CONTRACT" <<'PYVER'
import sys, yaml
cur = yaml.safe_load(open(sys.argv[1], encoding="utf-8")) or {}
print("install-stamp: 当前 apt-dir 契约版本 %s" % (str(cur.get("version") or "?").strip()))
PYVER
  exit 0
fi

"$PY" - "$STAMP" "$CONTRACT" "$MODE" "$JSON" <<'PYCHECK'
import json, sys, yaml

stamp, contract, mode, as_json = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4] == "1"
try:
    data = json.load(open(stamp, encoding="utf-8"))
except Exception as exc:
    print(f"install-stamp: 戳不可解析：{stamp}（{exc}）", file=sys.stderr)
    raise SystemExit(4)
cur = yaml.safe_load(open(contract, encoding="utf-8")) or {}
current = str(cur.get("version") or "").strip()
stamped = str(data.get("version") or "").strip()

if mode == "read":
    if as_json:
        data["current_version"] = current
        data["drift"] = stamped != current
        print(json.dumps(data, ensure_ascii=False))
    else:
        print(stamped)
    raise SystemExit(0)

if not stamped:
    print(f"install-stamp: 戳缺 version 字段：{stamp}", file=sys.stderr)
    raise SystemExit(4)
if stamped != current:
    commit = data.get("commit") or "-"
    print(
        f"install-stamp: 版本漂移 —— 安装时为 {stamped}（commit {commit}），"
        f"当前 apt-dir 为 {current}；请重跑 install-skills.sh --copy 升级",
        file=sys.stderr,
    )
    raise SystemExit(1)
print(f"install-stamp: 版本一致（{current}）")
PYCHECK
