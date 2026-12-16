#!/usr/bin/env bash
# switch-model.sh —— 给某个角色换模型（吸收 agy /swarm 的「额度耗尽不销毁，换模型接着干」）。
#
# **能力边界（必须印在输出里，不许含糊）**：
#   正在跑的会话**不能热换模型**——那是宿主的运行时能力，不是技能包能做的。
#   本脚本做的是**下一次启动用新模型**，并把交接位置（公告板序号）准备好：
#   「上下文可以丢，序号不能丢」。所以它是**受控接力**，不是原地续跑。
#
# 用法：bash switch-model.sh <role> <model> [--harness H] [--root DIR] [--dry-run] [--check]
#   --check  只校验模型名与配置文件可写，不改任何文件
#   --harness 不指定时按 $APT_HARNESS、再按 harness_matrix 默认
# 退出码：0=已切换；2=用法/模型名非法或 harness 未知；3=角色正忙（有在办消息）；4=写配置失败
set -u

ROLE=""; MODEL=""; HARNESS=""; ROOT=""; DRY=0; CHECK=0
while [ $# -gt 0 ]; do
  case "$1" in
    --harness) HARNESS="${2:-}"; shift 2 ;;
    --root) ROOT="${2:-}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    --check) CHECK=1; shift ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    -*) echo "用法错：未知参数 $1" >&2; exit 2 ;;
    *) if [ -z "$ROLE" ]; then ROLE="$1"; elif [ -z "$MODEL" ]; then MODEL="$1"; else echo "用法错：多余参数 $1" >&2; exit 2; fi; shift ;;
  esac
done
[ -n "$ROLE" ] && [ -n "$MODEL" ] || { echo "用法错：switch-model.sh <role> <model>" >&2; exit 2; }

# 模型名形状：非空、无空白、只允许 [A-Za-z0-9._:/@-]（网关 id 里常见的字符）
case "$MODEL" in
  *[[:space:]]*) echo "用法错：模型名不得含空白：'$MODEL'" >&2; exit 2 ;;
  '') echo "用法错：模型名为空" >&2; exit 2 ;;
esac
printf '%s' "$MODEL" | grep -qE '^[A-Za-z0-9][A-Za-z0-9._:/@-]*$' || { echo "用法错：模型名含非法字符：$MODEL" >&2; exit 2; }

SELF_DIR="$(cd -P "$(dirname "$0")" && pwd -P)"
# shellcheck disable=SC1091
. "$SELF_DIR/lib-apt.sh"
[ -n "$ROOT" ] || ROOT="$(apt_root)"
[ -d "$ROOT" ] || { echo "用法错：--root 不是目录：$ROOT" >&2; exit 2; }

# ---- 1. 解析 harness --------------------------------------------------------
if [ -z "$HARNESS" ]; then
  HARNESS="${APT_HARNESS:-}"
fi
if [ -z "$HARNESS" ]; then
  HARNESS="codebuddy"   # 与 lib-apt.sh 的默认一致；显式给出便于审计
fi
case "$HARNESS" in
  codebuddy|claudecode|codex|hermes|pi-coding-agent|opencode2) ;;
  *) echo "用法错：未知 harness：$HARNESS（允许 codebuddy|claudecode|codex|hermes|pi-coding-agent|opencode2）" >&2; exit 2 ;;
esac

# ---- 2. 忙则拒（在办消息存在就是有人正在用这个角色的上下文）--------------------
BUSY=""
for p in "$ROOT/inbox/$ROLE/.doing" ; do
  [ -d "$p" ] || continue
  if [ -n "$(find "$p" -maxdepth 1 -name '*.md' -print -quit 2>/dev/null || true)" ]; then BUSY="$p"; fi
done
if [ -n "$BUSY" ] && [ "$CHECK" = "0" ]; then
  echo "拒绝：$ROLE 正忙（$BUSY 有在办消息）。先收口或用 --check 只看不改。" >&2
  exit 3
fi

# ---- 3. 各 harness 的模型落点（改配置文件，不改运行中的进程）------------------
cfg_for() {
  case "$HARNESS" in
    codebuddy) printf '%s' "${CODEBUDDY_SETTINGS:-$HOME/.codebuddy/settings.json}|json|model" ;;
    claudecode) printf '%s' "${CLAUDE_SETTINGS:-$HOME/.claude/settings.json}|json|model" ;;
    codex)     printf '%s' "${CODEX_CONFIG:-$HOME/.codex/config.toml}|toml|model" ;;
    hermes)    printf '%s' "${HERMES_CONFIG:-$HOME/.hermes/config.yaml}|yaml|model.default" ;;
    pi-coding-agent) printf '%s' "${PI_CONFIG:-$HOME/.pi/config.json}|json|model" ;;
    opencode2)  printf '%s' "${OPENCODE_CONFIG:-$HOME/.config/opencode/opencode.json}|json|model" ;;
  esac
}
IFS='|' read -r CFG FMT KEY <<EOF
$(cfg_for)
EOF

sha_now() { [ -f "$CFG" ] && sha256sum "$CFG" | cut -d' ' -f1 || echo "absent"; }
BEFORE="$(sha_now)"

echo "role    : $ROLE"
echo "harness : $HARNESS"
echo "model   : $MODEL"
echo "config  : $CFG  ($FMT, key=$KEY)"
echo "注意    : 本脚本改的是**下次启动**的模型；正在跑的会话不会热换。"

if [ "$CHECK" = "1" ]; then
  d="$(dirname "$CFG")"
  [ -d "$d" ] && [ -w "$d" ] || { echo "check: 目录不可写 $d" >&2; exit 4; }
  echo "check  : OK（目录可写，模型名合法）"
  exit 0
fi

if [ "$DRY" = "1" ]; then
  echo "dry-run: 将写入 $KEY = $MODEL（sha 现在 $BEFORE）"
  exit 0
fi

mkdir -p "$(dirname "$CFG")" || exit 4
[ -f "$CFG" ] || : > "$CFG"
cp -a "$CFG" "$CFG.bak-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true

PY="$(bash "$SELF_DIR/apt-python.sh" --need yaml --fallback python3 2>/dev/null || true)"
CFG="$CFG" FMT="$FMT" KEY="$KEY" MODEL="$MODEL" "$PY" - <<'PY' || exit 4
import json,os,sys
cfg=os.environ['CFG']; fmt=os.environ['FMT']; key=os.environ['KEY']; model=os.environ['MODEL']
def setpath(d,key,val):
    cur=d
    parts=key.split('.')
    for p in parts[:-1]:
        if not isinstance(cur.get(p),dict): cur[p]={}
        cur=cur[p]
    cur[parts[-1]]=val
try:
    if fmt=='json':
        d=json.load(open(cfg,encoding='utf-8')) if os.path.getsize(cfg) else {}
        setpath(d,key,model)
        json.dump(d,open(cfg,'w',encoding='utf-8'),ensure_ascii=False,indent=2)
        open(cfg,'a',encoding='utf-8').write('\n')
    elif fmt=='yaml':
        try: import yaml
        except ImportError: print('ERR 需要 PyYAML 才能改 yaml 配置', file=sys.stderr); sys.exit(4)
        d=yaml.safe_load(open(cfg,encoding='utf-8')) or {}
        setpath(d,key,model)
        yaml.safe_dump(d,open(cfg,'w',encoding='utf-8'),allow_unicode=True,sort_keys=False)
    else:  # toml
        try: import tomllib
        except ImportError: tomllib=None
        lines=open(cfg,encoding='utf-8').read().splitlines() if os.path.getsize(cfg) else []
        out=[]; done=False; sect=''
        for ln in lines:
            st=ln.strip()
            if st.startswith('[') and st.endswith(']'): sect=st[1:-1].strip()
            if sect=='' and st.split('=')[0].strip()==key:
                out.append(f'{key} = "{model}"'); done=True; continue
            out.append(ln)
        if not done: out.insert(0,f'{key} = "{model}"')
        open(cfg,'w',encoding='utf-8').write('\n'.join(out)+'\n')
except Exception as e:
    print('ERR 写配置失败:',e,file=sys.stderr); sys.exit(4)
PY

AFTER="$(sha_now)"
[ "$AFTER" != "$BEFORE" ] || { echo "写配置失败：文件未变化（$CFG）" >&2; exit 4; }

# ---- 4. 交接位置：公告板最后一条 --------------------------------------------
LAST="0"
if [ -f "$ROOT/board/.seq" ]; then LAST="$(cat "$ROOT/board/.seq" 2>/dev/null || echo 0)"; fi
case "$LAST" in ''|*[!0-9]*) LAST=0 ;; esac

echo "已写入 : $CFG（sha ${BEFORE:0:12} → ${AFTER:0:12}，已留 .bak）"
echo "交接位 : #$(printf '%06d' "$LAST")"
echo "下一步 : 重启该角色 pane 后用新模型接上；接上后先补读公告板——"
echo "         bash $SELF_DIR/board-tail.sh --root $ROOT --from $LAST"
echo "纪律    : 上下文可以丢，序号不能丢；补读后再开工，别凭记忆推进。"
exit 0
