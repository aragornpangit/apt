#!/usr/bin/env bash
# billion-context runtime dependency and launcher contract.
#
# Usage:
#   billion-context.sh check
#   billion-context.sh ensure
#   billion-context.sh install
#
# check:   bili must be executable and every harness start_cmd must enter through
#          the expected `bili <launcher> -- <client>` path.
# ensure:  same as check, but install the npm package when bili is absent.
# install: preferred name used by install-skills.sh; defaults to automatic install.
# Set APT_BILLION_CONTEXT_INSTALL=check to forbid network/package installation.
# BILI_BIN is a test/emergency override for locating the binary; harness start_cmd
# still requires `bili` on PATH so a temporary override cannot mask a broken launch.
set -eu

DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
MATRIX_SCRIPT="$DIR/harness-matrix.sh"
MATRIX="${APT_HARNESS_MATRIX:-$DIR/../harness_matrix.yaml}"

usage() {
  sed -n '2,12p' "$0"
}

resolve_bili() {
  local spec="${BILI_BIN:-bili}"
  if case "$spec" in */*) true ;; *) false ;; esac; then
    [ -x "$spec" ] && printf '%s\n' "$spec"
  else
    command -v "$spec" 2>/dev/null
  fi
}

check_bili() {
  local path version
  path="$(resolve_bili || true)"
  if [ -z "$path" ]; then
    echo "FAIL billion-context 未安装或 bili 不在 PATH（安装：npm install -g billion-context --prefix=~/.local）" >&2
    return 1
  fi
  version="$("$path" --version 2>&1)" || {
    echo "FAIL billion-context bili 无法执行 --version：$path" >&2
    printf '%s\n' "$version" >&2
    return 1
  }
  [ -n "$version" ] || { echo "FAIL billion-context bili --version 无输出：$path" >&2; return 1; }
  echo "OK billion-context $path ($version)"
}

check_matrix() {
  local py
  py="$(bash "$DIR/apt-python.sh" --need yaml --fallback python3)" || return 3
  command -v "$py" >/dev/null 2>&1 || {
    echo "FAIL billion-context 需要 python3 读取 harness_matrix.yaml" >&2
    return 3
  }
  "$py" -c 'import yaml' >/dev/null 2>&1 || {
    echo "FAIL billion-context 需要 PyYAML（apt-dir/requirements.txt）" >&2
    return 3
  }
  [ -f "$MATRIX" ] || { echo "FAIL billion-context 矩阵文件不存在：$MATRIX" >&2; return 3; }
  APT_MATRIX_PATH="$MATRIX" "$py" - <<'PY'
import os
import shlex
import sys
import yaml

matrix = yaml.safe_load(open(os.environ["APT_MATRIX_PATH"], encoding="utf-8")) or {}
bc = matrix.get("billion_context") or {}
harnesses = matrix.get("harnesses") or {}
launchers = bc.get("launchers") or {}
expected = {
    "codebuddy": "codebuddy",
    "claudecode": "claude",
    "codex": "codex",
    "opencode2": "opencode",
    "hermes": "hermes",
    "pi-coding-agent": "pi",
}
errors = []

def fail(message):
    errors.append(message)

for key, value in (
    ("package", "billion-context"),
    ("command", "bili"),
    ("mode", "launcher"),
):
    if bc.get(key) != value:
        fail(f"billion_context.{key} 必须是 {value}（收到 {bc.get(key)!r}）")

missing_harnesses = [h for h in expected if h not in harnesses]
if missing_harnesses:
    fail("矩阵缺 harness：" + ", ".join(missing_harnesses))
unexpected_launchers = sorted(set(launchers) - set(expected))
if unexpected_launchers:
    fail("billion_context.launchers 有未知 harness：" + ", ".join(unexpected_launchers))

for harness, launcher in expected.items():
    mapped = launchers.get(harness)
    if mapped != launcher:
        fail(f"billion_context.launchers.{harness} 必须是 {launcher}（收到 {mapped!r}）")

    node = harnesses.get(harness)
    if node is None:
        continue
    cmd = str(node.get("start_cmd") or "")
    if "plugin install" in cmd:
        fail(f"harness {harness} 使用 bili plugin install，只装 MCP shell，不能代理 endpoint 流量")
        continue
    try:
        tokens = shlex.split(cmd)
    except ValueError as exc:
        fail(f"harness {harness} start_cmd 无法解析：{exc}")
        continue
    i = 0
    while i < len(tokens) and "=" in tokens[i] and tokens[i].split("=", 1)[0].replace("_", "a").isalnum():
        i += 1
    if i >= len(tokens) or tokens[i] != "bili":
        fail(f"harness {harness} 未以 bili 启动：{cmd}")
        continue
    if i + 1 >= len(tokens) or tokens[i + 1] != launcher:
        actual = tokens[i + 1] if i + 1 < len(tokens) else "<missing>"
        fail(f"harness {harness} 未使用 bili {launcher} 启动（收到 {actual}）：{cmd}")
        continue
    client_args = tokens[i + 2 :]
    if client_args and client_args[0] != "--":
        fail(f"harness {harness} 的 client 参数必须放在 -- 之后：{cmd}")

if errors:
    for message in errors:
        print("FAIL " + message)
    raise SystemExit(1)

print(f"OK billion-context launcher contract ({len(expected)} harnesses)")
PY
}

check_all() {
  local rc1=0 rc2=0
  check_bili || rc1=$?
  check_matrix || rc2=$?
  [ "$rc1" = 0 ] && [ "$rc2" = 0 ]
}

install_dependency() {
  local mode="${APT_BILLION_CONTEXT_INSTALL:-auto}"
  local prefix="${BILI_INSTALL_PREFIX:-$HOME/.local}"
  local candidate npm
  case "$mode" in
    auto) ;;
    check)
      echo "FAIL billion-context 未安装；APT_BILLION_CONTEXT_INSTALL=check 禁止自动安装" >&2
      return 3
      ;;
    *)
      echo "FAIL APT_BILLION_CONTEXT_INSTALL 只支持 auto|check（收到 $mode）" >&2
      return 2
      ;;
  esac
  if [ -n "${BILI_BIN:-}" ]; then
    echo "FAIL BILI_BIN 指向的 billion-context 不可用：$BILI_BIN" >&2
    return 3
  fi
  npm="$(command -v npm 2>/dev/null || true)"
  if [ -z "$npm" ]; then
    echo "FAIL billion-context 未安装且找不到 npm（需要 Node.js >=20 与 npm）" >&2
    return 3
  fi
  echo "billion-context -> installing npm package into $prefix" >&2
  "$npm" install -g billion-context --prefix="$prefix" >&2 || {
    echo "FAIL billion-context npm 安装失败" >&2
    return 3
  }
  candidate="$prefix/bin/bili"
  if [ ! -x "$candidate" ]; then
    echo "FAIL billion-context 安装后找不到 $candidate" >&2
    return 3
  fi
  case ":$PATH:" in
    *":$prefix/bin:"*) ;;
    *)
      echo "FAIL billion-context 已装到 $candidate，但 $prefix/bin 不在 PATH；harness start_cmd 会找不到 bili" >&2
      return 3
      ;;
  esac
  BILI_BIN="$candidate" check_all
}

ACTION="${1:-check}"
case "$ACTION" in
  check)
    check_all
    ;;
  ensure|install)
    if path="$(resolve_bili)"; then
      check_all
      exit $?
    fi
    install_dependency
    ;;
  -h|--help)
    usage
    ;;
  *)
    echo "usage: billion-context.sh {check|ensure|install}" >&2
    exit 2
    ;;
esac
