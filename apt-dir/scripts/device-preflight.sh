#!/usr/bin/env bash
# device-preflight.sh —— 取证前预检（契约 evidence_loop.authorization_window.preflight_checks）。
#
# 为什么需要：PRD-016 的 10 轮取证里，有几轮根本不是产品问题，而是设备状态不对——
# 断电掉线、IP 在 42095↔5555 跳变、三套 adb server 互相覆盖、连接在但命令返回空（假空）。
# 预检不通过就开跑，等于把噪声当信号再重跑一轮。
#
# 用法：
#   device-preflight.sh [--serial <adb-serial>] [--max-skew <秒>] [--adb <adb 路径>] [--json]
#   device-preflight.sh --help
#
# 退出码：0=预检通过（可以开跑）；1=预检不通过（不得开跑）；2=用法错；3=依赖缺失（找不到 adb）。
#
# 检查四项（与契约 preflight_checks 一一对应）：
#   single_adb_server  本机只有一个 adb server 进程（多 server 会让设备状态互相覆盖）
#   device_online      目标设备 state == device（offline / unauthorized / 无设备 一律不过）
#   no_phantom_empty   探针命令能回真值（连接在、但 shell 返回空 = 假空）
#   clock_sync         设备与主机时钟偏差 <= --max-skew（默认 5 秒；偏差会让按时间戳的记账全错）
set -u

ADB="${ADB:-adb}"
SERIAL=""
MAX_SKEW=5
JSON=0

usage() { sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    --serial) SERIAL="${2:?missing value}"; shift 2 ;;
    --max-skew) MAX_SKEW="${2:?missing value}"; shift 2 ;;
    --adb) ADB="${2:?missing value}"; shift 2 ;;
    --json) JSON=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "device-preflight: 未知参数 $1" >&2; usage >&2; exit 2 ;;
  esac
done
case "$MAX_SKEW" in ''|*[!0-9]*) echo "device-preflight: --max-skew 需为非负整数" >&2; exit 2 ;; esac

command -v "$ADB" >/dev/null 2>&1 || { echo "device-preflight: 找不到 adb（$ADB）；装 platform-tools 或用 --adb 指路" >&2; exit 3; }

fail=0
results=""

record() { # name status detail
  results="${results}${1}=${2}(${3}) "
  if [ "$2" != ok ]; then
    fail=1
    echo "PREFLIGHT FAIL ${1}: ${3}" >&2
  else
    echo "PREFLIGHT OK   ${1}: ${3}"
  fi
}

# ① single_adb_server
servers="$(ps -eo args 2>/dev/null | grep -c '[a]db .*fork-server' || true)"
[ -n "$servers" ] || servers=0
if [ "$servers" -le 1 ]; then
  record single_adb_server ok "adb server 进程数=${servers}"
else
  record single_adb_server fail "发现 ${servers} 个 adb server（多 server 会互相覆盖设备状态；先 adb kill-server 再起一个）"
fi

# ② device_online
if [ -z "$SERIAL" ]; then
  SERIAL="$("$ADB" devices 2>/dev/null | awk 'NR>1 && $2=="device" {print $1; exit}')"
fi
if [ -z "$SERIAL" ]; then
  record device_online fail "没有 state=device 的设备（offline/unauthorized/无设备）"
else
  state="$("$ADB" -s "$SERIAL" get-state 2>/dev/null || true)"
  if [ "$state" = "device" ]; then
    record device_online ok "${SERIAL} state=device"
  else
    record device_online fail "${SERIAL} state=${state:-unknown}（需为 device）"
  fi
fi

# ③ no_phantom_empty ④ clock_sync —— 只有拿到设备才查
if [ -n "$SERIAL" ]; then
  probe="$("$ADB" -s "$SERIAL" shell echo apt-preflight-ok 2>/dev/null | tr -d '\r' || true)"
  if [ "$probe" = "apt-preflight-ok" ]; then
    record no_phantom_empty ok "探针返回真值"
  else
    record no_phantom_empty fail "探针返回空或异常（假空：连接在但 shell 不可用）"
  fi

  dev_ts="$("$ADB" -s "$SERIAL" shell date +%s 2>/dev/null | tr -d '\r' | grep -Eo '^[0-9]+' || true)"
  host_ts="$(date +%s)"
  if [ -n "$dev_ts" ]; then
    skew=$(( dev_ts > host_ts ? dev_ts - host_ts : host_ts - dev_ts ))
    if [ "$skew" -le "$MAX_SKEW" ]; then
      record clock_sync ok "偏差 ${skew}s <= ${MAX_SKEW}s"
    else
      record clock_sync fail "偏差 ${skew}s > ${MAX_SKEW}s（按时间戳的帧/attempt 记账会全错）"
    fi
  else
    record clock_sync fail "取不到设备时间（date +%s 无输出）"
  fi
fi

if [ "$JSON" = 1 ]; then
  printf 'preflight: {serial: %s, ok: %s, results: "%s"}\n' "${SERIAL:-none}" "$([ "$fail" = 0 ] && echo true || echo false)" "${results% }"
fi

if [ "$fail" = 0 ]; then
  echo "PREFLIGHT PASS：可以开跑（把本行贴进证据）"
  exit 0
fi
echo "PREFLIGHT FAIL：不得开跑（预检未过却开跑会被 A23 判红）" >&2
exit 1
