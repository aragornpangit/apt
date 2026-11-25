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

# 注意：不要用 `while IFS=$'\t' read -r a b c d e` 解析本表 —— 实测在本机 shell 下，
# `read` 会把「空字段 + 后续空格」折叠成「空字段变成下一个值」（`x\ty\tz\t\tw` 解析成 d=w），
# 与 POSIX 描述不符；用 awk 切字段才不会错位（与 `_lib.sh` 的扫描脚本同一思路）。
# 字段之间用 \x1f、记录之间用 \x1e，`env` 字段保持原样（可含换行与 heredoc）。
# 所以 `file`/`negative`/`level`/`expect` 天然不含换行；只有第 5 字段 `env` 会跨行。
# 解析时按最左 4 个 \x1f 切一刀，剩下的整块就是 `env` —— 不能用 `awk -F'\x1f' '{print $1}'`：
# awk 对多行输入逐行处理，`env` 块里的每一行都会被各自打印出来（file 变成多行，过滤全不匹配）。
# 记录尾部的短读（不到 \x1e 就 EOF）也要处理，故 read 带 `|| [ -n "$row" ]`。
# 字段：file  negative  level  expect  env
pass=0; failn=0; pending=0
while IFS= read -r -d $'\x1e' row || [ -n "$row" ]; do
  file="${row%%$'\x1f'*}"
  if [ -z "$file" ]; then continue; fi
  rest="${row#*$'\x1f'}"
  neg="${rest%%$'\x1f'*}"
  rest="${rest#*$'\x1f'}"
  level="${rest%%$'\x1f'*}"
  rest="${rest#*$'\x1f'}"
  expect="${rest%%$'\x1f'*}"
  genv="${rest#*$'\x1f'}"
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
  # 副本根一律用 `cd -P` 取真实路径再进：普通 `cd "$work"` 读的是 PWD 缓存里的旧值，
  # 在刚 mkdir 出来的 XXXX 目录上会拼出「前一个临时目录 + 新名」的混合路径（实测：门的
  # ROOT 指向一个不存在的目录，所有 "$ROOT/..." 判空，负控恒假绿）。`cd -P` 强制回真实目录。
  REALWORK="$( cd -P "$work" && pwd -P )" || { printf 'FAIL     %-26s 副本目录不可进入\n' "$file"; failn=$((failn+1)); continue; }
  if ! ( cd -P "$REALWORK" && PATH="$PY_SHIM:$PATH" bash -c "$neg" ) >/dev/null 2>&1; then
    printf 'FAIL     %-26s 负控样本本身执行失败：%s\n' "$file" "$neg"
    failn=$((failn+1)); continue
  fi
  # 跑该门，并按声明核对「失败形态」。
  # 必须显式清空 APT_SKILLS_DIR / APT_CHECK_ROOT / APT_CONTRACT_YAML：调用者若按
  # 「检查被服务项目」的用法导出过它们，门会去校验那个项目而不是本副本 —— 注入无效、负控假绿。
  # expect=warn 时必须开 verbose：WARN 走的是 ok()（stdout），而 _lib.sh 在 VERBOSE=0 时把
  # stdout 整个丢进 /dev/null —— 不开 verbose，负控看不见 WARN，会误报「输出里没有 WARN」。
  # env 字段（可选）：跑门前注入。片段里的 `$PWD` 必须解析成**副本根**，而**未 export 的赋值
  # 不会出现在子进程 env 里**（`bash -c 'A=1; env'` 看不到 A），所以不能「先 eval 再读出来」——
  # 必须在同一个子 shell 里 eval → 补默认 → export → 起门。用于副本内自取不到的外部输入
  #（副本没有 .git，A3c 取不到 git 基线）。见 registry.yaml 头注释。
  # 片段可以多行（多数条目仍是一行 `A=1 && B=2` 链）；不许含 `;`（多步请换行，heredoc 里的
  # Python 也不要写分号串），其余原样交给 eval，换行与 heredoc 都由 eval 正确处理。
  # 片段必须**最先**执行（此时四个变量已被清空导出）：片段常做「mv 仓级脚本到别处」这类
  # 一次性动作，同一副本跑第二遍就会失败。其余变量用 `:=` 补默认后再统一 export。
  v=0
  case "${expect:-}" in
    warn) v=1 ;;
  esac
  # 单行链里的 `;` 是「多条语句」的意思：整条链写成一行时，后面的清空/补默认语句会被
  # 粘到 `;` 之后只作用于最后一条（`A=1; B=2` 里 A 只在第一个语句生效），所以先拆成多行。
  # 多行块（含 heredoc）原样照抄：heredoc 正文里本来就可能有 `;`，不能再动。
  if printf '%s' "$genv" | grep -q $'\n'; then
    READY="$genv"
  else
    READY="$(printf '%s' "$genv" | tr ';' '\n')"
  fi
  # 不把 eval 塞进 `out="$( … && eval … )"`：多行片段会让外层 here-doc 的定界符错位
  # （实测 here-document delimited by EOF）。改为先生成同目录临时脚本再执行，
  # dirname 保证与门同级，条目里写 `apt-dir/checks/X` 的相对路径照旧成立。
  FORMAT="${READY:-:}" # 要注入的片段文本；下面是固定模板，片段原样落进临时脚本的中间
  RUNNER="$TMPROOT/neg-run.sh"
  # 只写固定模板与片段，各自独立一行；**不要**引用 registry 的 `env` 之外的任何变量做提示。
  {
    echo '#!/usr/bin/env bash'
    echo ': "${APT_SKILLS_DIR:=}"'
    echo ': "${APT_CHECK_ROOT:=}"'
    echo ': "${APT_CONTRACT_YAML:=}"'
    echo ': "${APT_RATCHET_BASE_YAML:=}"'
    echo 'export APT_SKILLS_DIR APT_CHECK_ROOT APT_CONTRACT_YAML APT_RATCHET_BASE_YAML'
    # 片段失败必须立刻停：**非交互 bash 里 `A && B` 失败只跳过 B，不会中止脚本**，下一行照样执行。
    # 实测：片段里 `mv` 失败（或在同一副本上跑第二遍）后，门拿着空 env 照跑 —— 注入没生效、
    # 门正常绿，负控就假绿了。两种「括起来」都抓不到：
    #   `{ … } || exit 97`：组的状态只等于**最后一条**命令的状态，中间 `mv` 失败被后面成功的
    #     `python3 …` 盖掉（实测 `false && echo two` 在组里 rc=0）；
    #   `set -e` + `eval`：`set -e` 不管 `&&` 列表里的失败命令，但**最后一条失败**会中止（实测）。
    # 所以两者叠加 + ERR trap 把中止改写成 97：任何一条失败都跳 trap，
    # 与门自己的退出码 1/2/3 区分开。片段成功时 `set +e` 撤掉，门自己的退出码不受影响。
    echo 'set -e'
    echo 'trap "exit 97" ERR'
    echo 'eval "$(cat <<'"'"'__APT_ENV_SNIPPET__'"'"''
    printf '%s\n' "$FORMAT"
    echo '__APT_ENV_SNIPPET__'
    echo ')"'
    echo 'set +e'
    echo 'trap - ERR'
    # 片段里 `A=1` 这种赋值只在当前 shell 生效；门是 `exec` 出来的子进程，**看不到未 export 的变量**
    # （实测：`ART=[1]` 在驱动里还在，进了 `bash 门` 就没了，门退回默认分支 ⇒ 假绿）。
    # `set -a` 也不行：`set -a` 之后再 `set +a` 一顿赋值/补默认，实测 A 反而丢了。
    # 所以片段跑完显式补 export：`compgen -v` 取「片段之后」的变量名，导出其中 `APT_*` 与四个门变量。
    # 约定：负控片段喂门的变量一律写 `APT_` 前缀，别往门里灌无关变量。
    echo ': "${APT_SKILLS_DIR:=}"'
    echo ': "${APT_CHECK_ROOT:=}"'
    echo ': "${APT_CONTRACT_YAML:=}"'
    echo ': "${APT_RATCHET_BASE_YAML:=}"'
    echo 'for _v in $(compgen -v | grep -E "^APT_"); do export "$_v"; done'
    echo 'unset _v'
    printf 'APT_CHECK_VERBOSE=%s exec /usr/bin/bash "apt-dir/checks/%s"\n' "$v" "$file"
  } > "$RUNNER"
  # 片段里的相对路径按副本根解析：进副本目录执行。
  out="$( cd -P "$REALWORK" && /usr/bin/bash "$RUNNER" 2>&1 )"; rc=$?
  # 97 = env 片段自己失败（见生成器里的 `set -e` + ERR trap）。这时门根本没跑，必须单独报 ——
  # 否则会和「门崩了 rc=2」混在一起，看不出是注入没做上。
  if [ "$rc" = 97 ]; then
    printf 'FAIL     %-26s env 片段执行失败（注入未生效），门未运行：\n%s\n' "$file" "$out"
    failn=$((failn+1)); continue
  fi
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
print('\x1e'.join('\x1f'.join(str(e.get(k, d)) for k, d in
    (('file',''),('negative','pending'),('level',''),('expect',''),('env','')))
    for e in reg.get('checks') or []), end='')
PYNEG
)

echo
echo "负控结果：ok=$pass fail=$failn pending=$pending"
[ "$failn" = 0 ] || exit 1
# pending 也阻断（2026-11-25 修）：此前 pending 只打印不失败，CI 长期绿着 25 条里有几条是空的。
# 契约口径是「无负控的 check 视为未实现」—— 未实现就不该算绿。要临时豁免必须显式放行：
#   APT_ALLOW_PENDING=1 bash apt-dir/checks/run-negative.sh
# 只该在「先加门、负控随后补」的过渡窗口用，且必须在 CHANGELOG 里写明窗口与截止版本。
if [ "$pending" != 0 ] && [ "${APT_ALLOW_PENDING:-0}" != 1 ]; then
  echo "有 $pending 条负控未声明（PENDING）：无负控的 check 视为未实现，不算通过；"
  echo "补上 registry 的 negative 样本，或临时用 APT_ALLOW_PENDING=1 放行并记 CHANGELOG"
  exit 1
fi
exit 0
