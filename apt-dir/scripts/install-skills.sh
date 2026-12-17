#!/usr/bin/env bash
# 把 apt 技能装到目标项目（默认软链，--copy 则复制）
# 用法：bash install-skills.sh <project-root> [--copy] [--user] [--harness all|...]
#       [--profile lite|lean|standard|full] [--with pde,am,ae,research,device]
#       [--require-artifacts|--no-artifact-check]
# --with：在基础档位上追加正交能力。重复/空白项会归一化。
# --user：目标固定为 $HOME；技能按矩阵的 dir_user/dir_user_extra 落到各 harness 用户发现根，
#         不写用户级权限配置。pi 子代理白名单落到 $HOME/.pi/agent/agents/（pi-subagents 用户级目录），
#         不是项目级 .pi/agents/ —— 后者在 $HOME 下是死路径，详见下方 pi agents 段落注释。
# 安装前先确保 billion-context（bili）可用，并校验矩阵所有 harness 经 `bili <launcher>` 启动。
#         APT_BILLION_CONTEXT_INSTALL=check 可禁止自动 npm 安装；BILI_BIN 仅供测试/应急定位
#         已安装的 bili，不改变 start_cmd 仍要求 PATH 上有 bili。
# APT_INSTALL_CHECK_ARGS（内部旋钮）：安装末尾 check-apt 的门禁面。
#         默认跑全部门（2026-12-12 取消双速）；设 --runtime 只跑开工门（安装提速），
#         设 --full 额外加单测 + 负控（CI/维护者排障）。只接受空值/--runtime/--full，其他值 rc=2。
#
# 技能落点（2026-11-04 逐 harness 探针实测：各 harness 只认自己的目录，**没有"一处通用"**）：
#   .agents/skills/    ← codex / pi-coding-agent / hermes / opencode2（兼容补丁，见下）
#   .claude/skills/    ← claudecode
#   .opencode/skills/  ← opencode2 原生主落点（2026-12-11 实测优先级最高，见下）
#   .codebuddy/skills/ ← codebuddy
# 默认 --harness all ⇒ 上述四处全装（六个 harness 全覆盖）；--user 时改按各 harness 的
# dir_user/dir_user_extra 落点（hermes 为 .hermes/skills，opencode2 另有 .agents/skills）。
# 不必另装 codex / pi-coding-agent 的私有目录（.codex/skills、.pi/skills）—— 它们已经读 .agents/skills/。
# opencode2 优先级（2026-12-11 v2.5.1 实测）：项目 .opencode/skills > 用户 ~/.opencode/skills
# > 项目 .agents/skills > 用户 ~/.agents/skills。后两者由 ConfigCompatibilityPlugin 兼容扫描
# 才生效，故矩阵把 .opencode/skills 记作 dir_project、.agents/skills 记作 dir_project_extra。
# 两处都装，但用例 prompt 与机检都应指向 dir_project（项目级 .agents 副本会被用户级覆盖）。
#
# 契约与脚本只落在 <target>/apt-dir/，不再生成 docs/ 第二副本。
# link 模式软链、copy 模式复制；两种布局使用相同的相对链接。
set -eu

TARGET=""
MODE=link
HARNESS="all"
PROFILE="lean"
ADDONS=""
CHECK_ARTIFACTS="${APT_CHECK_ARTIFACTS:-auto}"
USER_MODE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --copy|copy) MODE=copy ;;
    link) MODE=link ;;
    --user) USER_MODE=1 ;;
    --harness) HARNESS="${2:?missing harness list}"; shift ;;
    --profile) PROFILE="${2:?missing profile}"; shift ;;
    --with|--addon) ADDONS="${2:?missing addon list}"; shift ;;
    --require-artifacts) CHECK_ARTIFACTS=1 ;;
    --no-artifact-check) CHECK_ARTIFACTS=0 ;;
    -*) echo "unknown arg: $1（只认 --copy、--user、--harness、--profile、--with、--require-artifacts 与 --no-artifact-check）" >&2; exit 2 ;;
    *) TARGET="$1" ;;
  esac
  shift
done
case "$PROFILE" in
  lite|lean|standard|full) ;;
  *) echo "bad profile: $PROFILE（want lite|lean|standard|full）" >&2; exit 2 ;;
esac
ADDONS="$(printf '%s' "$ADDONS" | tr ',' ' ' | tr -s '[:space:]' ' ' | sed 's/^ *//;s/ *$//')"
# --harness 名单的**唯一**判定口（2026-12-11 修 P1-1）：此前四处 `case " $HARNESS " in
# *" codebuddy "*)` 要求名单前后各有空格，于是 `--harness codebuddy,claudecode`（无空格）
# 一条 deny 都不写、`--harness "codebuddy, claudecode"`（带空格）只写 codebuddy 侧 ——
# 全是静默 fail-open，安装照样 rc=0 报成功。改成去空白后按逗号成员判定，与
# harness-matrix.sh 的 install-dirs-for（`.replace(" ","").split(",")`）同口径。
harness_in() { # harness_in <name> [<name>…] → 名单里命中任一即为真；`all` 命中一切
  case ",$(printf '%s' "$HARNESS" | tr -d '[:space:]')," in
    *,all,*) return 0 ;;
  esac
  local n
  for n in "$@"; do
    case ",$(printf '%s' "$HARNESS" | tr -d '[:space:]')," in
      *",$n,"*) return 0 ;;
    esac
  done
  return 1
}
if [ "$USER_MODE" = 1 ]; then
  if [ -n "$TARGET" ] && [ "$TARGET" != "$HOME" ]; then
    echo "拒绝：--user 的目标固定是 $HOME（收到 $TARGET）" >&2; exit 2
  fi
  TARGET="$HOME"
else
  [ -n "$TARGET" ] || { echo "usage: install-skills.sh <project-root> [--copy] [--user] [--harness ...] [--profile lite|lean|standard|full] [--with ...] [--require-artifacts|--no-artifact-check]" >&2; exit 2; }
fi

REPO="$(cd -P "$(dirname "$0")/../.." && pwd -P)"
# 目标目录不存在时自动创建（2026-11-06：此前直接 `cd` 失败，报错落在 set -e 的 line 33，提示无用）
if [ ! -d "$TARGET" ]; then
  mkdir -p "$TARGET" || { echo "install-skills: 无法创建目标目录 $TARGET" >&2; exit 2; }
fi
TARGET="$(cd -P "$TARGET" && pwd -P)"
# 防自引用：target 落在技能仓内时拒绝（否则会把软链建到自身，造出 <repo>/apt-dir/apt-dir 之类残留）
case "$TARGET" in
  "$REPO"|"$REPO"/*) echo "拒绝：target 落在技能仓内（$TARGET）—— 技能仓是维护地，不是安装目标" >&2; exit 2 ;;
esac

USER_LAYOUT=0
if [ "$USER_MODE" = 1 ] || [ "$TARGET" = "$HOME" ]; then
  USER_LAYOUT=1
fi

# billion-context 是启动链的一部分：客户端 endpoint 流量必须由 bili 启动的本地代理承载。
# 三个档位安装后都能启动；测试用 BILI_BIN 指向确定性 fixture。
BC="$REPO/apt-dir/scripts/billion-context.sh"
[ -x "$BC" ] || { echo "install-skills: 缺 billion-context.sh（无法校验启动代理）" >&2; exit 3; }
bash "$BC" install || { echo "install-skills: billion-context/bili 启动链检查失败" >&2; exit 3; }

# harness → 技能落点目录：**单一来源＝harness_matrix.yaml**（经 harness-matrix.sh 读取），
# 不再在脚本里写死 case 分支。`all` 项目级取 install_all_dirs，用户级从各
# harness 的 dir_user/dir_user_extra 去重生成。
MATRIX="$REPO/apt-dir/scripts/harness-matrix.sh"
[ -x "$MATRIX" ] || { echo "install-skills: 缺 harness-matrix.sh（无法解析落点）" >&2; exit 3; }
if [ "$HARNESS" = "all" ]; then
  if [ "$USER_LAYOUT" = 1 ]; then
    out="$(bash "$MATRIX" install-dirs-user)" || exit 2
  else
    out="$(bash "$MATRIX" install-dirs)" || exit 2
  fi
else
  if [ "$USER_LAYOUT" = 1 ]; then
    out="$(bash "$MATRIX" install-dirs-user-for "$HARNESS")" || exit 2
  else
    out="$(bash "$MATRIX" install-dirs-for "$HARNESS")" || exit 2
  fi
fi
DIRS=""
for d in $out; do
  case " $DIRS " in *" $d "*) ;; *) DIRS="$DIRS $d" ;; esac
done
[ -n "$DIRS" ] || { echo "no skill dir resolved for --harness '$HARNESS'" >&2; exit 2; }

# ---- Lite 档（2026-12-15）：单 agent 快速档 ------------------------------------
# 只装 apt-lite 一个技能 + assert-guard + 规范基线；不装角色、checks、team/ops、bin。
# 不跑 check-apt：Lite 没有契约门禁流程，验证靠项目测试 + assert-guard。
if [ "$PROFILE" = "lite" ]; then
  [ -z "$ADDONS" ] || { echo "install-skills: --profile lite 不接受 --with（收到 $ADDONS）" >&2; exit 2; }
  lite_rel=""
  for rel in $DIRS; do
    mkdir -p "$TARGET/$rel"
    rm -rf "$TARGET/$rel/apt-lite"
    if [ "$MODE" = "copy" ]; then
      cp -r "$REPO/apt-lite" "$TARGET/$rel/apt-lite"
    else
      ln -sfn "$REPO/apt-lite" "$TARGET/$rel/apt-lite"
    fi
    [ -n "$lite_rel" ] || lite_rel="$rel"
    echo "lite skill -> $TARGET/$rel/apt-lite ($MODE)"
  done
  mkdir -p "$TARGET/apt-dir/scripts" "$TARGET/apt-dir/references"
  cp "$REPO/apt-dir/apt_contract.yaml" "$REPO/apt-dir/requirements.txt" "$TARGET/apt-dir/"
  cp "$REPO/apt-dir/scripts/assert-guard.sh" "$REPO/apt-dir/scripts/apt-python.sh" "$TARGET/apt-dir/scripts/"
  chmod +x "$TARGET/apt-dir/scripts/"*.sh 2>/dev/null || true
  rm -rf "$TARGET/apt-dir/references"
  mkdir -p "$TARGET/apt-dir/references"
  cp -r "$REPO/apt-de/references/." "$TARGET/apt-dir/references/"
  cat <<EOF
apt-lite ready: $TARGET
  skill    : $TARGET/$lite_rel/apt-lite
  assert   : $TARGET/apt-dir/scripts/assert-guard.sh
  baseline : $TARGET/apt-dir/references
下一步：读 apt-lite/SKILL.md，按「澄清 → 实现 → 验证提交」三步走。
EOF
  exit 0
fi

# bin 必须随安装分发：唯一 CLI apt-dir/bin/apt 在那里，scripts/check-apt.sh 只是转发壳。
CORE_ITEMS="SKILL.md team.md OPS.md apt_contract.yaml harness_matrix.yaml requirements.txt team ops harness bin scripts hooks checks artifacts"
# 装哪些角色技能由契约 profiles.<档>.roles 决定：
#   lean = dir/dm/am/de/tm/spec-reviewer 六角色（默认，删除 PDE/AE/TE）；standard = dir/dm/de/spec-reviewer 四个核心角色；
#   full = 完整角色集，另含 AM/PDE/TM/TE 与 research/evidence；--with 可附加 pde/am/ae/research/device（lean 拒绝引入已删除角色的 add-on）。
# 角色清单是单一来源，脚本不写死。
# 角色集合 = 基础档 roles ∪ --with 选中的 profile_addons roles。
# 用结构化 YAML 解析，避免空格/引号/列表写法变化把组合安装静默装错。
ROLE_PY="$(bash "$REPO/apt-dir/scripts/apt-python.sh" --need yaml 2>/dev/null || true)"
[ -n "$ROLE_PY" ] && "$ROLE_PY" -c 'import yaml' >/dev/null 2>&1 || { echo "install-skills: 找不到 ${ROLE_PY:-python3}（解析 --with 需要 Python + PyYAML）" >&2; exit 3; }
ROLE_PLAN="$("$ROLE_PY" - "$REPO/apt-dir/apt_contract.yaml" "$PROFILE" "$ADDONS" <<'PYROLE'
import sys
import yaml

path, profile, raw = sys.argv[1:]
try:
    contract = yaml.safe_load(open(path, encoding="utf-8")) or {}
except Exception as exc:
    print("ERROR\t" + str(exc))
    raise SystemExit
base = ((contract.get("profiles") or {}).get(profile) or {}).get("roles") or []
addons = ((contract.get("profile_addons") or {}))
selected = [x for x in raw.replace(",", " ").split() if x]
unknown = [x for x in selected if x not in addons]
if unknown:
    print("ERROR\tunknown addon: " + ",".join(unknown))
    raise SystemExit
if profile == "lean":
    removed = {"apt-pde", "apt-ae", "apt-te"}
    rejected = [x for x in selected if removed & set(addons.get(x) or [])]
    if rejected:
        print("ERROR\tlean addon not allowed: " + ",".join(dict.fromkeys(rejected)))
        raise SystemExit
roles = []
for role in base:
    if role not in roles:
        roles.append(role)
for addon in selected:
    for role in addons.get(addon) or []:
        if role not in roles:
            roles.append(role)
for addon in dict.fromkeys(selected):
    print("ADDON\t" + addon)
for role in roles:
    print("ROLE\t" + role)
PYROLE
)" || exit 3
case "$ROLE_PLAN" in
  ERROR$'\t'unknown\ addon:*) echo "install-skills: $ROLE_PLAN" >&2; exit 2 ;;
  ERROR$'\t'lean\ addon\ not\ allowed:*) echo "install-skills: $ROLE_PLAN（lean 档已删除 PDE/AE/TE，改用 --profile standard/full）" >&2; exit 2 ;;
  ERROR$'\t'*) echo "install-skills: 解析契约失败：$ROLE_PLAN" >&2; exit 3 ;;
esac
SKILLS=""
SELECTED_ADDONS=""
while IFS=$'\t' read -r kind value; do
  case "$kind" in
    ROLE) SKILLS="${SKILLS}${SKILLS:+$'\n'}$value" ;;
    ADDON) SELECTED_ADDONS="${SELECTED_ADDONS}${SELECTED_ADDONS:+,}$value" ;;
  esac
done <<< "$ROLE_PLAN"
[ -n "$SKILLS" ] || { echo "install-skills: 契约 profiles.$PROFILE.roles + addons 为空或缺失" >&2; exit 3; }
# 随仓分发的第三方 vendored 技能（契约 third_party_skills.vendored[].path，单一来源）。
# 2026-12-14 REA 已彻底解耦，契约 vendored 为空表；本段保留通用分发逻辑，将来登记
# 其它自包含技能时仍按「契约 → 磁盘 → 落点」走。用 awk 直接读契约，不引入新依赖。
VENDORED=""
VENDORED_ALL="$(awk '
  /^  vendored:/ { inv=1; next }
  inv && /^  [a-zA-Z_]+:/ { inv=0 }
  inv && /^[[:space:]]+path:/ { print $2 }
' "$REPO/apt-dir/apt_contract.yaml")"
# 本档不装时清理上一档残留（例如将来加了随角色裁剪的 vendored 技能）。
VENDORED="$VENDORED_ALL"
SKILLS_SP=" $(printf '%s' "$SKILLS" | tr '\n' ' ') "
role_selected() { case "$SKILLS_SP" in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
# 档位标记在下面 apt-dir/ 重建完成后写（copy 模式会 rm -rf 整个 apt-dir/，
# 早写会被抹掉 —— 实测标准档安装后 .apt-profile 消失 ⇒ check-apt 当全量口径判，误报缺角色）。
ALL_ROLES="$(awk '
  /^skills:/ { f=1; next }
  f && /^[a-zA-Z_]+:/ { f=0 }
  f && /^  apt-[a-z-]+:/ { sub(/^  /,""); sub(/:.*/,""); print }
' "$REPO/apt-dir/apt_contract.yaml")"
# 历史改名遗留：旧技能名不会自动消失（软链会变断链、副本会变孤儿目录），安装时显式清理。
# 名单不写死在这里：由契约 naming 段生成「当前前缀×历史短名 + 旧前缀×全部短名」，
# 因此项目改名只需改契约数据（2026-11-22 项目改名时收拢；用 awk 读契约，不引入新的 python3 依赖）。
LEGACY_SKILLS="$(awk '
  /^naming:/ { f=1; next }
  f && /^[a-zA-Z_]+:/ { f=0 }
  f && /^  role_prefix:/ { cur=$2 }
  f && /^  role_prefix_previous:/ { old=$2 }
  f && /^  roles:/ { gsub(/[][,]/, ""); n=split($0, a, " "); for (i=2;i<=n;i++) roles[++nr]=a[i] }
  f && /^  legacy_role_names:/ { gsub(/[][,]/, ""); n=split($0, a, " "); for (i=2;i<=n;i++) leg[++nl]=a[i] }
  END { out=""; for (i=1;i<=nl;i++) out=out " " cur leg[i]; for (i=1;i<=nr;i++) out=out " " old roles[i]; for (i=1;i<=nl;i++) out=out " " old leg[i]; print out }
' "$REPO/apt-dir/apt_contract.yaml")"
for rel in $DIRS; do
  mkdir -p "$TARGET/$rel"
  for s in $LEGACY_SKILLS; do rm -rf "$TARGET/$rel/$s"; done
  # Lite 档不是角色（不进契约 skills），切到 standard/full 时单独清掉。
  rm -rf "$TARGET/$rel/apt-lite"
  # 换档清理：契约登记、但本档不装的角色技能目录必须删掉（否则 full→lean/standard 会残留）。
  for s in $ALL_ROLES; do
    case "$SKILLS_SP" in *" $s "*) ;; *) rm -rf "$TARGET/$rel/$s" ;; esac
  done
  for s in $SKILLS; do
    # 目标已存在且是实体目录（旧版复制/旧落点）时必须先删，否则 ln -sfn 会把软链建到目录里面
    rm -rf "$TARGET/$rel/$s"
    # copy 模式仍只复制 CORE_ITEMS（维护件如 CHANGELOG 不进项目）。
    # link 模式必须整目录软链：hermes 的 skills_guard 把「真实技能目录 + 指向目录外的软链」
    # 判 symlink_escape（critical/traversal）并隔离整个技能 —— 不进技能索引、不进斜杠命令，
    # 实测 /apt 补全只有 7/9。整目录软链后目录内全是实体文件，扫描判 safe。
    if [ "$s" = "apt-dir" ] && [ "$MODE" = "copy" ]; then
      mkdir -p "$TARGET/$rel/$s"
      for item in $CORE_ITEMS; do
        [ -e "$REPO/$s/$item" ] || continue
        cp -r "$REPO/$s/$item" "$TARGET/$rel/$s/$item"
      done
    elif [ "$MODE" = "copy" ]; then
      cp -r "$REPO/$s" "$TARGET/$rel/$s"
    else
      ln -sfn "$REPO/$s" "$TARGET/$rel/$s"
    fi
  done
  echo "skills -> $TARGET/$rel ($MODE)"
  # vendored 第三方技能：与角色技能同层落点，但**不是** apt 角色（不参与 A2 的 skills 断言）。
  # 同样先删再建：软链模式整目录软链（hermes skills_guard 不跟目录外软链）。
  # 本档不装时也要清掉上一档留下的目录（full→standard）。
  for v in $VENDORED_ALL; do
    case " $VENDORED " in
      *" $v "*) ;;
      *) rm -rf "$TARGET/$rel/$v"; continue ;;
    esac
    [ -d "$REPO/$v" ] || { echo "WARN: 契约登记的 vendored 技能缺目录 $v" >&2; continue; }
    rm -rf "$TARGET/$rel/$v"
    if [ "$MODE" = "copy" ]; then cp -r "$REPO/$v" "$TARGET/$rel/$v"; else ln -sfn "$REPO/$v" "$TARGET/$rel/$v"; fi
    echo "vendored -> $TARGET/$rel/$v ($MODE)"
  done
done

# 只分发运行所需文件；CHANGELOG、维护日志与仓级事故记录不进入目标项目。
# 脚本目录固定为 <target>/apt-dir/scripts/，与契约命令一致。
# link 模式下 apt-dir 是「真实目录 + 逐项软链」的布局，复跑时逐项刷新即可；
# 不要整体 rm -rf，也不要因目录存在就跳过（否则新增条目永远铺不进去）。
if [ "$MODE" = "link" ]; then
  mkdir -p "$TARGET/apt-dir"
  for item in $CORE_ITEMS; do
    [ -e "$REPO/apt-dir/$item" ] || continue
    rm -rf "$TARGET/apt-dir/$item"
    ln -sfn "$REPO/apt-dir/$item" "$TARGET/apt-dir/$item"
  done
else
  rm -rf "$TARGET/apt-dir"
  mkdir -p "$TARGET/apt-dir"
  for item in $CORE_ITEMS; do
    [ -e "$REPO/apt-dir/$item" ] || continue
    cp -r "$REPO/apt-dir/$item" "$TARGET/apt-dir/$item"
  done
  # 版本戳：copy 走的是 rm -rf 重建，重装后必须立刻重写戳，否则戳会一直停在上一版。
  # 写失败不阻断安装（项目照样能用），但要出声 —— 留一个无戳/旧戳的副本等于又回到漂移无声。
  bash "$TARGET/apt-dir/scripts/install-stamp.sh" write --root "$TARGET" --source "$REPO" \
    || echo "WARN: 版本戳写入失败，项目无法自查 copy 版本是否漂移" >&2
fi
chmod +x "$TARGET/apt-dir/scripts/"*.sh 2>/dev/null || true

# 档位标记：放在 apt-dir/ 重建之后（copy 模式 rm -rf 会抹掉早写的标记）。
# 供 check-apt 识别「这是按档裁剪的安装」；维护仓没有该文件 = 全量口径。
printf '%s\n' "$PROFILE" > "$TARGET/apt-dir/.apt-profile"
printf '%s\n' "$SELECTED_ADDONS" > "$TARGET/apt-dir/.apt-addons"
printf '%s\n' "$SKILLS" > "$TARGET/apt-dir/.apt-roles"

# 清理旧版 APT 文档镜像；项目自己的其他 docs 内容不动。
# 唯一入口为 <target>/apt-dir/team.md 与 OPS.md，避免双源和重复上下文。
# 只删 apt 自己铺过且未被 git 跟踪的：软链（旧布局）或标题确为 apt 契约的文件。
# 其他工具链的同名文件（如 pda-team）与已被 git 跟踪的旧 apt 副本一律保留并告警 ——
# 无条件 rm 会删掉别人的受跟踪文件，或替用户制造未预期的删除改动。
for f in "$TARGET/docs/team.md" "$TARGET/docs/OPS.md" "$TARGET/docs/CHANGELOG.md"; do
  [ -e "$f" ] || [ -L "$f" ] || continue
  if [ -L "$f" ]; then rm -f "$f"; continue; fi
  if ! head -3 "$f" 2>/dev/null | grep -qE "^# apt "; then
    echo "WARN: $f 不是 apt 副本，保留（可能是其他工具链的契约）" >&2
    continue
  fi
  if git -C "$TARGET" ls-files --error-unmatch "${f#"$TARGET"/}" >/dev/null 2>&1; then
    echo "WARN: $f 是 apt 旧副本但已被 git 跟踪，保留（需要时自行 git rm）" >&2
    continue
  fi
  rm -f "$f"
done
for d in ops team changelog harness; do
  [ -L "$TARGET/docs/$d" ] && rm -f "$TARGET/docs/$d"
done

# pi-coding-agent 子代理 agent 定义（.pi/agents/）：只装给 pi-coding-agent（或 all）。
# 为什么单列：pi-coding-agent 的 delegate 默认 inheritSkills: false ⇒ 子代理无技能清单；
# 这些定义用 inheritSkills: false + skills: 精确白名单把角色技能注入子代理（见 harness/pi-coding-agent.md「子代理」）。
if harness_in pi-coding-agent; then
    # pi-subagents 的两级 agent 目录（2026-11-30 实测 pi-subagents 1.x）：
    #   项目级 <target>/.pi/agents/        —— 官方项目 agent 目录（test_project_permissions.sh 仍断言此处）
    #   用户级 $HOME/.pi/agent/agents/     —— 官方 user agent 目录
    # 它**不扫** $HOME/.pi/agents/：此前把 `~` 当 target 会静默装到死路径，
    # 现象是主会话有 apt-* 技能、子代理却报 Unknown agent。
    # 因此 TARGET==$HOME（或 --user）时自动切到用户级，项目目标行为不变。
    if [ "$USER_MODE" = 1 ] || [ "$TARGET" = "$HOME" ]; then
      PI_AGENTS_DIR="$HOME/.pi/agent/agents"
    else
      PI_AGENTS_DIR="$TARGET/.pi/agents"
    fi
    mkdir -p "$PI_AGENTS_DIR"
    # 清理源模板中已不存在的旧 agent 定义（改名遗留不会自动消失，不写死旧名）
    for f in "$PI_AGENTS_DIR/"*.md; do
      [ -e "$f" ] || [ -L "$f" ] || continue
      b="$(basename "$f")"
      [ -f "$REPO/apt-dir/harness/pi-coding-agent-agents/$b" ] || rm -f "$f"
    done
    for f in "$REPO/apt-dir/harness/pi-coding-agent-agents/"*.md; do
      b="$(basename "$f")"
      [ "$b" = "README.md" ] && continue
      role="${b%.md}"
      # 按档装配：lean/standard 含 de/reviewer（lean 另含 am/tm）；设备轨 --with device 或 full 再装 te。
      role_selected "$role" || { rm -f "$PI_AGENTS_DIR/$b"; continue; }
      rm -f "$PI_AGENTS_DIR/$b"
      if [ "$MODE" = "copy" ]; then cp "$f" "$PI_AGENTS_DIR/$b"; else ln -sfn "$f" "$PI_AGENTS_DIR/$b"; fi
    done
    echo "pi-coding-agent agents -> $PI_AGENTS_DIR ($MODE)"
fi

# claudecode 命名子代理定义（.claude/agents/）：只装给 claudecode（或 all）。
# 为什么单列：`.claude/agents/<role>.md` 注册后 `subagent_type: <role>` 可直接寻址（2.1.332 实测），
# 且 frontmatter 的 tools 是**引擎级**白名单（没列的 Write 子代理真调不出来）。
# 源模板由 scripts/gen-role-agents.sh 从契约 role_tools 生成，正文与 pi 副本共用。
if harness_in claudecode; then
    mkdir -p "$TARGET/.claude/agents"
    for f in "$TARGET/.claude/agents/"*.md; do
      [ -e "$f" ] || [ -L "$f" ] || continue
      b="$(basename "$f")"
      [ -f "$REPO/apt-dir/harness/claudecode-agents/$b" ] || rm -f "$f"
    done
    for f in "$REPO/apt-dir/harness/claudecode-agents/"*.md; do
      b="$(basename "$f")"
      role="${b%.md}"
      role_selected "$role" || { rm -f "$TARGET/.claude/agents/$b"; continue; }
      rm -f "$TARGET/.claude/agents/$b"
      if [ "$MODE" = "copy" ]; then cp "$f" "$TARGET/.claude/agents/$b"; else ln -sfn "$f" "$TARGET/.claude/agents/$b"; fi
    done
    echo "claudecode agents -> $TARGET/.claude/agents ($MODE)"
fi

# codebuddy 命名子代理定义（.codebuddy/agents/）：只装给 codebuddy（或 all），与 claudecode 同构。
# 为什么单列（2026-11-26 用户裁定）：`type: <role>` 注册后可直接寻址，frontmatter 的 tools
# 由契约 role_tools × codebuddy 别名生成（scripts/gen-role-agents.sh 第 ④ 阶段），A6o 硬校验。
if harness_in codebuddy; then
    mkdir -p "$TARGET/.codebuddy/agents"
    for f in "$TARGET/.codebuddy/agents/"*.md; do
      [ -e "$f" ] || [ -L "$f" ] || continue
      b="$(basename "$f")"
      [ -f "$REPO/apt-dir/harness/codebuddy-agents/$b" ] || rm -f "$f"
    done
    for f in "$REPO/apt-dir/harness/codebuddy-agents/"*.md; do
      b="$(basename "$f")"
      role="${b%.md}"
      role_selected "$role" || { rm -f "$TARGET/.codebuddy/agents/$b"; continue; }
      rm -f "$TARGET/.codebuddy/agents/$b"
      if [ "$MODE" = "copy" ]; then cp "$f" "$TARGET/.codebuddy/agents/$b"; else ln -sfn "$f" "$TARGET/.codebuddy/agents/$b"; fi
    done
    echo "codebuddy agents -> $TARGET/.codebuddy/agents ($MODE)"
fi

# 默认仅检查技能落点；init-project.sh 建立目录后使用 --require-artifacts 校验产物目录。
# APT_SKILLS_DIR 指向本次实际装的第一个落点，避免平台目录不同时误判。
# 安装末尾检查的默认面（2026-12-12 取消双速）：跑**全部门**，与 apt verify 默认档一致。
# 历史：2026-12-03（issue #1）为缩短安装耗时只跑 runtime 面；2026-12-12 W3 用户裁定
# 「取消双速，默认跑全部门，提速靠真手段不靠少跑门」，故默认面改为全量。
# 例外：--require-artifacts 依赖 A3 产物目录门（不在 runtime 面），历史上一律强制全量 ——
# 现在默认即全量，该分支自然满足，保留注释说明因果。
# APT_INSTALL_CHECK_ARGS（内部旋钮）：只接受 "" / --full / --runtime：
#   空 = 全部门（默认）；--full = 全部门 + 单测 + 负控（回归/CI/排障）；
#   --runtime = 只跑开工门（安装提速用，显式选择才降面）。
CHECK_ARGS="${APT_INSTALL_CHECK_ARGS:-}"
case "$CHECK_ARGS" in
  "") CHECK_ARGS="" ;;
  --full) CHECK_ARGS="--full" ;;
  --runtime) CHECK_ARGS="--runtime" ;;
  *) echo "install-skills: APT_INSTALL_CHECK_ARGS 只支持 --full / --runtime（收到 $CHECK_ARGS）" >&2; exit 2 ;;
esac
FIRST_DIR="$(printf '%s' "$DIRS" | awk '{print $1}')"
if [ "$CHECK_ARTIFACTS" = 1 ]; then
  # --require-artifacts 的产物目录校验由 A3 门负责，而 A3 不在 runtime 面：
  # 这里必须强制全量（2026-11-20 修过的空开关回归：空目录也 ALL_PASS）。
  # 2026-12-12 起默认面已是全量，此处仍显式清空，防止调用方同时传 --runtime 把它降面。
  CHECK_ARGS=""
  # 2026-11-20 修：此前 else 分支只传 APT_SKILLS_DIR，check-apt.sh 缺省按 0 处理 ⇒
  # --require-artifacts 实际是空开关（空目录也 ALL_PASS）。这里必须显式置 1。
  APT_CHECK_ARTIFACTS=1 APT_PROFILE="$PROFILE" APT_ROLES="$SKILLS" APT_SKILLS_DIR="$TARGET/$FIRST_DIR" bash "$REPO/apt-dir/scripts/check-apt.sh" $CHECK_ARGS "$TARGET" \
    || { echo "install-skills: 产物目录校验失败（--require-artifacts）；先跑 init-project.sh 建目录" >&2; exit 1; }
else
  # auto / --no-artifact-check：只校验技能落点，产物目录由 init-project.sh 负责。
  APT_CHECK_ARTIFACTS=0 APT_PROFILE="$PROFILE" APT_ROLES="$SKILLS" APT_SKILLS_DIR="$TARGET/$FIRST_DIR" bash "$REPO/apt-dir/scripts/check-apt.sh" $CHECK_ARGS "$TARGET"
fi
# 角色权限面（2026-11-22）：**只写项目级**（契约 enforcement_scope: project）。
# 承载：<target>/.codebuddy/settings.json 与 <target>/.claude/settings.json 的 permissions.deny
# （实测两条都会被引擎拒绝，不是提示），以及每角色一份 <target>/.apt/role-settings/<role>.json
# 供派发时 `--settings` 指定。用户级一律不写。
perm_render() {
  local CONTRACT="$REPO/apt-dir/apt_contract.yaml"
  local py
  py="$(bash "$REPO/apt-dir/scripts/apt-python.sh" --need yaml 2>/dev/null || true)"
  # 2026-12-04 清理：权限规则是安全边界，缺 PyYAML 静默跳过 ⇒ 安装报成功却没写 deny，
  # 属于 fail-open；改为非零退出，让调用方看到安装不完整（装到一半比假成功好排查）。
  [ -n "$py" ] && "$py" -c 'import yaml' >/dev/null 2>&1 || { echo "install-skills: 权限渲染需要 python3 + PyYAML，安装中止（不写权限规则）" >&2; return 3; }
  "$py" - "$CONTRACT" "$TARGET" "$HARNESS" <<'PYPERM'
import json, os, sys, yaml

contract, target, harness = sys.argv[1], sys.argv[2], sys.argv[3]
c = yaml.safe_load(open(contract, encoding="utf-8")) or {}
denied = c.get("role_denied_commands") or {}
# 命令 deny 模板**按 harness 取**（2026-12-11）：矩阵/契约里 claudecode 与 codebuddy 各有条目，
# 两者语法相同（`Bash(<cmd>:*)`）但语义各自独立 —— 之前只取 codebuddy 一份，等于
# 「claudecode 的规则有没有真实执行者」全凭两处格式恰好一致，契约加 claudecode 条目也不会生效。
# 取不到模板的 harness（pi/codex/hermes…）对命令 deny 无执行者，按空集处理，不 fail-open。
deny_tpls = c.get("harness_deny_map") or {}
# 路径 deny（2026-12-07）：te / tm 的写作用域弱强制。两条规则合成每角色 deny：
# Bash 规则（命令）∪ Edit 规则（路径）。实测 claudecode 只认 Edit(<path>)，Write(...) 会被
# 引擎判为不匹配并静默失效（见契约 harness_path_deny_map 注释）。
wdenied = c.get("role_write_denies") or {}
path_tpls = c.get("harness_path_deny_map") or {}
files = c.get("harness_permission_files") or {}
# 名单归一化与 harness-matrix.sh 的 install-dirs-for 同口径（去空白再按逗号切）：
# `--harness "codebuddy, claudecode"` 这类带空格写法曾让 " claudecode" 匹配失败、静默漏写 deny。
_want = [x for x in harness.replace(" ", "").split(",") if x]
picked = [h for h in ("codebuddy", "claudecode") if ("all" in _want or h in _want)]

def cmd_rules(role, tpl):
    """该角色在该 harness 下应被拒的命令规则（模板为空 ⇒ 该 harness 无命令 deny 能力）。"""
    return [tpl.format(cmd=x) for x in (denied.get(role) or [])] if tpl else []

def deny_for(role):
    out = []
    for h in picked:
        for x in cmd_rules(role, deny_tpls.get(h)):
            if x not in out:
                out.append(x)
        ptpl = path_tpls.get(h)
        if not ptpl:
            continue
        for p in (wdenied.get(role) or []):
            r = ptpl.format(path=p)
            if r not in out:
                out.append(r)
    return out

def merge_deny(path, extra):
    cur = {}
    if os.path.isfile(path):
        try:
            cur = json.load(open(path, encoding="utf-8")) or {}
        except Exception:
            cur = {}
    perms = cur.setdefault("permissions", {})
    deny = perms.setdefault("deny", [])
    added = [x for x in extra if x not in deny]
    deny.extend(added)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    json.dump(cur, open(path, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    open(path, "a", encoding="utf-8").write("\n")
    return added

# 项目级只放**所有角色共同**的 deny：即现有 role_denied_commands 的并集（按该 harness 自己的模板渲染）。
# 绝不能把 te/planner 的路径 deny 塞进项目级 —— 项目级 settings 对所有角色生效，
# `Edit(docs/pd/**)` 会连带禁掉 DIR/PDE（它们正是 docs/pd 的唯一写者）。
for h in picked:
    rel = (files.get(h) or {}).get("project_settings")
    if not rel:
        continue
    htpl = deny_tpls.get(h)
    union = []
    for role in sorted(denied):
        for x in cmd_rules(role, htpl):
            if x not in union:
                union.append(x)
    added = merge_deny(os.path.join(target, rel), union)
    print("permissions -> %s (%s) +%d deny" % (rel, h, len(added)))

# 每角色一份（派发时 --settings 指它，用于只给该角色带 deny）。
# 遍历的是「命令 deny ∩ 路径 deny」的**键并集**：只遍历 denied 会让 te/planner
# （只有路径规则、没有命令规则）拿不到 role-settings 文件。
rdir = None
for h in picked:
    rdir = (files.get(h) or {}).get("role_settings_dir") or rdir
if rdir:
    d = os.path.join(target, rdir)
    os.makedirs(d, exist_ok=True)
    roles = sorted(set(denied) | set(wdenied))
    for role in roles:
        out = {"permissions": {"deny": deny_for(role)}}
        json.dump(out, open(os.path.join(d, role + ".json"), "w", encoding="utf-8"),
                  ensure_ascii=False, indent=2)
        open(os.path.join(d, role + ".json"), "a", encoding="utf-8").write("\n")
    print("role settings -> %s (%d 角色)" % (rdir, len(roles)))
PYPERM
}
if [ "$USER_LAYOUT" = 0 ]; then
  # 门与 perm_render 内部的 picked 现在用同一个 harness_in 判据（P1-1），不再各写一套。
  harness_in codebuddy claudecode && perm_render
fi
# 2026-12-14：权限面在部分 harness 上没有引擎级执行者，安装时必须说清，不能让用户
# 以为「四权/写作用域」有引擎保障。pi-coding-agent 的 harness_deny_map 为 null ——
# 只有工具名 deny（--exclude-tools），无法表达「bash 里禁 git push/merge」；
# 路径 deny 也只在以 --settings 启动的会话生效，bash 重定向绕过 Edit 权限面。
if harness_in pi-coding-agent; then
  echo "注意：pi-coding-agent 上权限面为弱强制 —— 契约 role_denied_commands（如 git push/merge）" >&2
  echo "      无引擎级执行者（harness_deny_map.pi-coding-agent=null），路径 deny 仅在 --settings" >&2
  echo "      会话生效且 bash 重定向可绕过；请靠纪律 + write-scope-guard.sh 收尾复核。" >&2
fi

echo "installed ($MODE, --harness $HARNESS) into $TARGET"
