#!/usr/bin/env bash
# instrument-selfcheck.sh —— 量具自证（契约 evidence_loop.instrument.selfcheck = golden_fixture）。
#
# 为什么需要：PRD-016 的量具（采集/分析脚本）是带 bug 上阵的——logcat 缺 -T 致 raw 污染、
# host/设备侧归属错、attempt join 用同义反复自检。每个 bug 的代价是「一轮真跑 + 一整条裁决链」。
# 判词所依据的脚本必须先在一份**已知夹具**上跑出预期结果，才允许拿去判真机读数。
#
# 用法：
#   instrument-selfcheck.sh --script <采集/分析脚本> --fixture <已知夹具> [--expect-rc <N>] [-- <脚本参数>]
#   instrument-selfcheck.sh --help
#
# 行为：执行 `bash <script> <fixture> [参数]`（夹具路径同时以 APT_FIXTURE 导出），
#       核对退出码，并打印一行可直接贴进 testplan 的 selfcheck 记录（含脚本与夹具的 sha256）。
#
# 退出码：0=自证通过；1=自证失败（rc 与预期不符）；2=用法错；3=依赖缺失（脚本或夹具不存在）。
set -u

SCRIPT=""
FIXTURE=""
EXPECT_RC=0
ARGS=()

usage() { sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    --script) SCRIPT="${2:?missing value}"; shift 2 ;;
    --fixture) FIXTURE="${2:?missing value}"; shift 2 ;;
    --expect-rc) EXPECT_RC="${2:?missing value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    --) shift; ARGS=("$@"); break ;;
    *) echo "instrument-selfcheck: 未知参数 $1" >&2; usage >&2; exit 2 ;;
  esac
done

[ -n "$SCRIPT" ] && [ -n "$FIXTURE" ] || { echo "instrument-selfcheck: --script 与 --fixture 必填" >&2; usage >&2; exit 2; }
case "$EXPECT_RC" in ''|*[!0-9]*) echo "instrument-selfcheck: --expect-rc 需为非负整数" >&2; exit 2 ;; esac
[ -f "$SCRIPT" ] || { echo "instrument-selfcheck: 脚本不存在：$SCRIPT" >&2; exit 3; }
[ -f "$FIXTURE" ] || { echo "instrument-selfcheck: 夹具不存在：$FIXTURE" >&2; exit 3; }

sha_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | awk '{print $1}'
  else echo "unavailable"; fi
}

APT_FIXTURE="$FIXTURE" bash "$SCRIPT" "$FIXTURE" "${ARGS[@]+"${ARGS[@]}"}"
rc=$?

script_sha="$(sha_of "$SCRIPT")"
fixture_sha="$(sha_of "$FIXTURE")"

# 这行是给 testplan 的 evidence_loop.instrument 用的：贴进去即可，别手抄。
echo "selfcheck: {script: ${SCRIPT}, script_sha256: ${script_sha}, fixture: ${FIXTURE}, fixture_sha256: ${fixture_sha}, rc: ${rc}, expect_rc: ${EXPECT_RC}}"

if [ "$rc" = "$EXPECT_RC" ]; then
  echo "SELFCHECK PASS：量具在已知夹具上行为符合预期（rc=${rc}）"
  exit 0
fi
echo "SELFCHECK FAIL：量具在已知夹具上 rc=${rc}，预期 ${EXPECT_RC} —— 不得用这个脚本判真机读数" >&2
exit 1
