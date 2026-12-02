#!/usr/bin/env bash
# A1 版本同号（含公共引言）
# 切片自 check-apt.sh 59-80（2026-11-21 P1 门拆分；语义未改）
source "$(dirname "${BASH_SOURCE[0]}")/_lib.sh"
echo

# ---------- A. 结构断言（原 check-apt-structure.sh） ----------
echo "===== A. 结构断言 ====="

echo "== A1) 版本同号（apt_contract.yaml.version = 全部 version_sources） =="
ver="$(python3 -c 'import os,yaml;print(yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"],encoding="utf-8"))["version"])')"
echo "契约版本：$ver"
while IFS= read -r f; do
  [ -n "$f" ] || continue
  # 按档裁剪（2026-12-02）：版本源是角色 SKILL.md 时，未在本档安装的角色不校验同号。
  # apt-dir/team.md 是非角色维护件，始终校验；无 APT_PROFILE（维护仓）= 全量。
  case "$f" in
    apt-dir/team.md) ;;
    apt-*/SKILL.md)
      sk="$(basename "$(dirname "$f")")"
      [ -z "${APT_PROFILE:-}" ] || { apt_installed_roles | grep -qx "$sk" || continue; }
      ;;
  esac
  path="$REPO/$f"
  if [ ! -f "$path" ]; then
    sk="$(basename "$(dirname "$f")")"; path="$SKILLS_DIR/$sk/SKILL.md"
  fi
  [ -f "$path" ] || { bad "版本源缺失：$f"; continue; }
  case "$f" in
    apt-dir/team.md) tp="$path"; [ -f "$tp" ] || tp="$DOCS_DIR/team.md"; got="$(head -5 "$tp" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)" ;;
    *) got="$(sed -n 's/^version: *//p' "$path" | head -1)" ;;
  esac
  if [ "$got" = "$ver" ]; then ok "版本同号 $f ($got)"; else bad "版本不同号 $f：$got ≠ $ver"; fi
done < <(python3 -c 'import os,yaml;[print(x) for x in yaml.safe_load(open(os.environ["APT_CONTRACT_YAML"],encoding="utf-8"))["version_sources"]]')

exit "$fail"
