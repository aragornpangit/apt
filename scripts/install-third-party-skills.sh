#!/usr/bin/env bash
# 可选第三方适配器：启用后，契约 names 是硬依赖；--bootstrap 显式联网准备来源。
set -euo pipefail

REPO="$(cd -P "$(dirname "$0")/.." && pwd -P)"
MATRIX="$REPO/apt-dir/scripts/harness-matrix.sh"
CONTRACT="$REPO/apt-dir/apt_contract.yaml"
HOME_DIR="${HOME:?HOME unset}"
UNLOCKED="$HOME_DIR/.agents/skills-unlocked"
# 源克隆目录：**必须在技能扫描根之外**（2026-11-22 实测教训）。
# 旧位置 $HOME/.agents/skills/… 落在扫描根里，客户端会把上游正本当成候选技能目录：
# explicit-only 的 6 个技能（含 2026-11-23 加入的 handoff）在那里带 disable-model-invocation，一旦它赢得同名冲突，
# 模型就看不到该技能，而文件系统上看起来一切正常（谁赢还取决于扫描顺序）。
SRC_ROOT="$HOME_DIR/.agents/skills-src"
MATT_ROOT="$SRC_ROOT/mattpocock-skills"
CANONICAL="$MATT_ROOT/skills"
REA_ROOT="$SRC_ROOT/rea"
LEGACY_MATT_ROOT="$HOME_DIR/.agents/skills/mattpocock-skills"   # 旧位置（扫描根内），启动时迁移
LEGACY_REA_ROOT="$HOME_DIR/.agents/skills/rea"
REA_SKILL_SRC="$REA_ROOT/.agents/skills/reverse-engineer-anything"
REA_LINK="$HOME_DIR/.agents/skills/reverse-engineer-anything"

usage() {
  printf '%s\n' \
    "Usage: $0 [--bootstrap] [--dry-run|--check] [--harness all|pi-coding-agent,codex,...] [--prune-broken]" \
    "  --bootstrap     显式 clone mattpocock/REA、生成 explicit-only 解锁副本并链接" \
    "  --dry-run       只打印动作，不联网、不写文件" \
    "  --check         只读校验全部落点、解锁来源和 REA 可发现性" \
    "  --harness       只处理指定 harness（默认 all）" \
    "  --prune-broken  删除落点内断链的 apt-* 软链"
}

MODE=link; HARNESS=all; PRUNE=0; BOOTSTRAP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --bootstrap) BOOTSTRAP=1 ;;
    --dry-run) MODE=dry ;;
    --check) MODE=check ;;
    --harness) HARNESS="${2:?missing harness list}"; shift ;;
    --prune-broken) PRUNE=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown arg: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

[ -x "$MATRIX" ] || { echo "install-third-party-skills: 缺 $MATRIX" >&2; exit 3; }
[ -f "$CONTRACT" ] || { echo "install-third-party-skills: 缺 $CONTRACT" >&2; exit 3; }

# 解释器解析：与 apt-dir 侧同一套规则（APT_PYTHON 优先，否则挑一个真能 import yaml 的 python3）。
# 为什么需要：PATH 上第一个 python3 未必带 PyYAML（miniconda / Hermes venv / 系统 python3 并存），
# 写死 python3 会在别的机器上直接 traceback「No module named yaml」。
PY="${APT_PYTHON:-}"
if [ -z "$PY" ] || ! "$PY" -c 'import yaml' >/dev/null 2>&1; then
  for c in python3 python3.12 python3.13 python3.11 python3.10 /usr/bin/python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import yaml' >/dev/null 2>&1; then PY="$c"; break; fi
  done
fi
PY="${PY:-${APT_PYTHON:-python3}}"
[ -n "${APT_PYTHON:-}" ] && PY="$APT_PYTHON"
command -v "$PY" >/dev/null 2>&1 && "$PY" -c 'import yaml' >/dev/null 2>&1 || {
  echo "install-third-party-skills: 需要 python3 + PyYAML（python3 -m pip install -r apt-dir/requirements.txt，或设 APT_PYTHON）" >&2; exit 3; }

NAMES="$("$PY" - "$CONTRACT" <<'PY'
import sys, yaml
c = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
for n in (c.get("third_party_skills") or {}).get("names", []): print(n)
PY
)"
EXPLICIT="$("$PY" - "$CONTRACT" <<'PY'
import sys, yaml
c = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
for n in (c.get("third_party_skills") or {}).get("explicit_only", []): print(n)
PY
)"
DEFAULT_MATT_URL="$("$PY" - "$CONTRACT" <<'PY'
import sys, yaml
c = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
print((c.get("third_party_skills") or {}).get("source_url") or "https://github.com/mattpocock/skills.git")
PY
)"
DEFAULT_REA_URL="$("$PY" - "$CONTRACT" <<'PY'
import sys, yaml
c = yaml.safe_load(open(sys.argv[1], encoding="utf-8"))
print((c.get("third_party_skills") or {}).get("rea_source_url") or "https://github.com/morluto/rea.git")
PY
)"
MATT_URL="${APT_MATTPOCOCK_SOURCE_URL:-$DEFAULT_MATT_URL}"
REA_URL="${APT_REA_SOURCE_URL:-$DEFAULT_REA_URL}"
[ -n "$NAMES" ] || { echo "契约 third_party_skills.names 为空" >&2; exit 3; }

if [ "$HARNESS" = all ]; then HS="$(bash "$MATRIX" list)"; else HS="$(printf '%s' "$HARNESS" | tr ',' '\n')"; fi
DIRS=""
for h in $HS; do
  d="$(bash "$MATRIX" get "$h" skills.dir_user)"
  [ -n "$d" ] && DIRS="$DIRS $d"
  if [ "$h" = opencode2 ]; then
    e="$(bash "$MATRIX" get "$h" skills.dir_project_extra)"
    [ -n "$e" ] && DIRS="$DIRS $e"
  fi
done
TARGETS=""
for d in $DIRS; do case " $TARGETS " in *" $d "*) ;; *) TARGETS="$TARGETS $d" ;; esac; done
[ -n "$TARGETS" ] || { echo "未解析到任何落点" >&2; exit 3; }

is_explicit() { local n="$1" x; for x in $EXPLICIT; do [ "$x" = "$n" ] && return 0; done; return 1; }
canonical_src() {
  local n="$1" sub
  for sub in engineering productivity misc in-progress deprecated; do
    if [ -f "$CANONICAL/$sub/$n/SKILL.md" ]; then printf '%s' "$CANONICAL/$sub/$n"; return 0; fi
  done
  return 1
}
resolve_src() {
  local n="$1"
  if is_explicit "$n"; then
    [ -f "$UNLOCKED/$n/SKILL.md" ] && { printf '%s' "$UNLOCKED/$n"; return 0; }
    echo "explicit-only 技能 $n 缺解锁副本 $UNLOCKED/$n；先显式运行 --bootstrap" >&2
    return 1
  fi
  canonical_src "$n"
}

# 把旧位置（扫描根内）的源克隆搬到 SRC_ROOT。幂等；新位置已存在则删旧。
migrate_sources() {
  [ "$MODE" = check ] && return 0
  local pair old new
  for pair in "$LEGACY_MATT_ROOT:$MATT_ROOT" "$LEGACY_REA_ROOT:$REA_ROOT"; do
    old="${pair%%:*}"; new="${pair#*:}"
    [ -e "$old" ] || continue
    if [ "$MODE" = dry ]; then echo "  would move $old -> $new"; continue; fi
    if [ -e "$new" ]; then echo "  RM 旧位置的源克隆（新位置已存在）：$old"; rm -rf -- "$old"; continue; fi
    mkdir -p "$(dirname "$new")"; mv -- "$old" "$new"; echo "  MOVE $old -> $new"
  done
}

fetch_repo() {
  local url="$1" dst="$2"
  if [ -d "$dst/.git" ]; then echo "SKIP clone $dst（已存在，不自动 pull）"; return 0; fi
  [ ! -e "$dst" ] || { echo "目标已存在但不是 git clone：$dst" >&2; return 1; }
  mkdir -p "$(dirname "$dst")"
  git clone --depth 1 "$url" "$dst"
}

unlock_copy() {
  local n="$1" src="$2" stage="$UNLOCKED/.bootstrap-$n.$$"
  rm -rf "$stage"; cp -a "$src" "$stage"
  "$PY" - "$stage" <<'PY'
import pathlib, re, sys
root = pathlib.Path(sys.argv[1])
p = root / "SKILL.md"
lines = p.read_text(encoding="utf-8").splitlines(keepends=True)
out = []; in_fm = bool(lines and lines[0].strip() == "---"); seen_open = not in_fm
for line in lines:
    if not seen_open:
        out.append(line); seen_open = True; continue
    if in_fm and line.strip() == "---" and out:
        in_fm = False; out.append(line); continue
    if in_fm and re.match(r"^\s*(disable-model-invocation|disable)\s*:\s*true\s*(?:#.*)?$", line.strip()):
        continue
    out.append(line)
p.write_text("".join(out), encoding="utf-8")
oa = root / "agents/openai.yaml"
if oa.exists():
    lines = oa.read_text(encoding="utf-8").splitlines(keepends=True)
    oa.write_text("".join(x for x in lines if not re.match(r"^\s*allow_implicit_invocation\s*:\s*false\s*$", x.strip())), encoding="utf-8")
PY
  rm -rf "$UNLOCKED/$n"; mv "$stage" "$UNLOCKED/$n"
  echo "UNLOCKED $n"
}

ensure_rea_link() {
  [ -f "$REA_SKILL_SRC/SKILL.md" ] || { echo "REA 真正技能目录缺失：$REA_SKILL_SRC" >&2; return 1; }
  # 落点做成自包含副本（不是指向根外的软链）：软链指向技能根之外会被 hermes 的
  # skills_guard 判 symlink_escape，指向根内的源克隆又会与上游正本撞名。
  if [ -L "$REA_LINK" ] && [ "$MODE" = check ]; then
    echo "FAIL REA 落点是软链（应为自包含副本）：$REA_LINK" >&2; return 1
  fi
  if [ "$MODE" = dry ]; then echo "  would copy $REA_SKILL_SRC -> $REA_LINK"; return 0; fi
  if [ -d "$REA_LINK" ] && [ ! -L "$REA_LINK" ] && cmp -s "$REA_LINK/SKILL.md" "$REA_SKILL_SRC/SKILL.md"; then
    echo "OK REA 已是自包含副本：$REA_LINK"; return 0
  fi
  rm -rf -- "$REA_LINK"; mkdir -p "$(dirname "$REA_LINK")"
  cp -a "$REA_SKILL_SRC" "$REA_LINK"; echo "COPY REA -> $REA_LINK（自包含）"
}

if [ "$BOOTSTRAP" = 1 ] && [ "$MODE" = dry ]; then
  echo "would clone $MATT_URL -> $MATT_ROOT (if missing)"
  echo "would clone $REA_URL -> $REA_ROOT (if missing)"
  for n in $EXPLICIT; do echo "would generate $UNLOCKED/$n"; done
  echo "would link $REA_LINK -> $REA_SKILL_SRC"
  exit 0
fi

if [ "$BOOTSTRAP" = 1 ]; then
  migrate_sources
  command -v git >/dev/null 2>&1 || { echo "bootstrap 需要 git" >&2; exit 3; }
  fetch_repo "$MATT_URL" "$MATT_ROOT"
  fetch_repo "$REA_URL" "$REA_ROOT"
  # 先验证完整上游，再写解锁副本，避免半套安装。
  for n in $NAMES; do canonical_src "$n" >/dev/null || { echo "上游技能缺失：$n" >&2; exit 3; }; done
  [ -f "$REA_SKILL_SRC/SKILL.md" ] || { echo "REA 技能缺失：$REA_SKILL_SRC" >&2; exit 3; }
  mkdir -p "$UNLOCKED"
  for n in $EXPLICIT; do src="$(canonical_src "$n")"; unlock_copy "$n" "$src"; done
fi

migrate_sources

# --check 对 REA 只读；link/bootstrap 建立真正技能目录的可发现链接。
if [ "$MODE" = check ]; then
  bad=0
  # 源克隆还在扫描根里 ⇒ 直接点出来并给可执行解法（这是本项要防的回归）。
  for pair in "$LEGACY_MATT_ROOT:$MATT_ROOT" "$LEGACY_REA_ROOT:$REA_ROOT"; do
    old="${pair%%:*}"; new="${pair#*:}"
    if [ -e "$old" ] && [ ! -e "$new" ]; then
      echo "FAIL 源克隆仍在技能扫描根内：$old（先跑 --bootstrap 或 --link 迁移到 $new）" >&2; bad=1
    fi
  done
  if [ ! -f "$REA_LINK/SKILL.md" ]; then echo "MISS REA $REA_LINK/SKILL.md"; bad=1; else echo "OK REA $REA_LINK"; fi
else
  ensure_rea_link
fi

skill_hidden() {
  local f="$1/SKILL.md"
  [ -f "$f" ] || return 1
  grep -qE '^[[:space:]]*(disable-model-invocation|disable)[[:space:]]*:[[:space:]]*true[[:space:]]*$' "$f"
}

# 2026-11-20 修：pi-coding-agent 同时扫 `~/.pi/agent/skills`（agentDir/skills）与 `~/.agents/skills`
# （userAgentsSkillsDir）。旧版把同一批技能同时链进两处 ⇒ 同名技能重复登记（pi-coding-agent 报
# name collision）并多占上下文。pi-coding-agent 的用户级落点已统一到 .agents/skills，这里顺手清掉
# 旧版铺在 ~/.pi/agent/skills 的链接 —— 只删本脚本建的（软链且指向 $MATT_ROOT/$UNLOCKED）。
prune_legacy_pi_coding_agent_links() {
  [ "$MODE" = check ] && return 0
  case " $TARGETS " in *" .agents/skills "*) ;; *) return 0 ;; esac
  local dir="$HOME_DIR/.pi/agent/skills" n real
  [ -d "$dir" ] || return 0
  for n in $NAMES; do
    [ -L "$dir/$n" ] || continue
    real="$(readlink -f "$dir/$n" 2>/dev/null || true)"
    case "$real" in
      # 迁移前铺的旧链指向 LEGACY_MATT_ROOT（源搬走后成为断链）；新的指向 MATT_ROOT/UNLOCKED。
      # 断链一并清掉：它加载不到任何技能，留着只会让客户端报 name collision。
      "$MATT_ROOT"/*|"$UNLOCKED"/*|"$LEGACY_MATT_ROOT"/*|"$LEGACY_REA_ROOT"/*) ;;
      *) [ -e "$dir/$n" ] && continue ;;
    esac
    if [ "$MODE" = dry ]; then
      echo "  would unlink $dir/$n（pi-coding-agent 已从 .agents/skills 读到）"
      continue
    fi
    rm -- "$dir/$n"
    echo "  UNLINK $dir/$n（pi-coding-agent 已从 .agents/skills 读到）"
  done
}
prune_legacy_pi_coding_agent_links

for rel in $TARGETS; do
  dir="$HOME_DIR/$rel"; echo "--- $rel ---"
  for n in $NAMES; do
    src="$(resolve_src "$n")" || { echo "源技能缺失：$n" >&2; exit 3; }
    dst="$dir/$n"
    case "$MODE" in
      check)
        if [ -L "$dst" ]; then
          echo "  FAIL $n 落点是软链（应为自包含副本）：$(readlink -f "$dst")"; bad=1; continue
        fi
        if [ ! -f "$dst/SKILL.md" ]; then echo "  MISS $n"; bad=1; continue; fi
        oa="$dst/agents/openai.yaml"
        if is_explicit "$n" && [ -f "$oa" ] && grep -q 'allow_implicit_invocation: false' "$oa"; then
          echo "  FAIL $n 仍带 allow_implicit_invocation: false"; bad=1; continue
        fi
        if skill_hidden "$dst"; then echo "  FAIL $n 仍带隐藏标记（模型看不到）"; bad=1; continue; fi
        echo "  OK   $n"
        ;;
      dry) echo "  would copy $n -> $dst（自包含）" ;;
      link)
        mkdir -p "$dir"
        # 落点 = 自包含副本。软链形态有两个坏处：指向根外被 hermes 判 symlink_escape；
        # 指向根内的源克隆则会与同名上游正本冲突（锁定副本可能赢，模型看不到技能）。
        if [ -d "$dst" ] && [ ! -L "$dst" ] && cmp -s "$dst/SKILL.md" "$src/SKILL.md"; then
          echo "  SKIP $n"; continue
        fi
        rm -rf -- "$dst"
        cp -a "$src" "$dst"; echo "  COPY $n（自包含）"
        ;;
    esac
  done
done

if [ "$PRUNE" = 1 ]; then
  for rel in $TARGETS .codex/skills; do
    dir="$HOME_DIR/$rel"; [ -d "$dir" ] || continue
    for l in "$dir"/apt-*; do
      [ -L "$l" ] && [ ! -e "$l" ] || continue
      echo "PRUNE $l"
      if [ "$MODE" != dry ] && [ "$MODE" != check ]; then rm -- "$l"; fi
    done
  done
fi

# 扫描根卫生：落点目录里不许出现源克隆（含 .git）。这正是「锁定副本赢」的根因，
# 也是唯一能机检「源没放错地方」的断言。
if [ "$MODE" != dry ]; then
  for rel in $TARGETS; do
    dir="$HOME_DIR/$rel"; [ -d "$dir" ] || continue
    while IFS= read -r g; do
      [ -n "$g" ] || continue
      echo "FAIL 扫描根内有源克隆：${g%/.git}"
      [ "$MODE" = check ] && bad=1
    done < <(find "$dir" -maxdepth 2 -name .git 2>/dev/null)
  done
fi

if [ "$MODE" = check ]; then
  if [ "${bad:-0}" = 0 ]; then echo "ALL_LINKED"; else echo "HAS_GAP" >&2; exit 1; fi
else
  echo "第三方适配器已链接；前缀以 apt-dir/harness_matrix.yaml 为准。"
fi
