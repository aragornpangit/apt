#!/usr/bin/env bash
# A18 —— 收件箱序号唯一性与高水位一致性（2026-12-06，BCR/PRD-016 教训）。
#
# 为什么需要：`send-msg.sh` 取号有三重保护（`.seq.lock` 串行化、扫描根目录+`.doing/` 取最大值、
# `10#` 强制十进制防前导零打回），但**只有走脚本才生效**。BCR/PRD-016 实测 6 天里 29 组重号、
# 58 个文件（`inbox/apt-dm/235`–`247` 连续 13 号全撞），共同指纹都是「手写文件名落盘」：
# 文件序号超过 `.seq` 高水位，而 `.seq` 的 mtime 停在更早的时刻。
# 撞号本身无害（靠 slug 与时间戳仍可区分），但它被当成「编号归谁裁定」的权责凭证，
# 每次撞号都换一轮跨角色裁定往返，裁定件本身又手写又再撞号 —— 自我放大。
# 而此前 `apt-dir/checks/` 里没有任何门看得见它：`board-verify.sh` 的 SEQ-GAP/SEQ-DUP 只管
# 公告板 `#000123`，不管 inbox。缺陷不可见 ⇒ 规则存在但没人执行。
#
# 判据（读真实产物，不是假绿门）：
#   - $ROOT/inbox 不存在或没有任何 `<seq>-*` 消息 → SKIP（技能库自身/未启用收件箱）；
#   - 同一 inbox（根 + `.doing/` 合并计算）内序号不得重复 → SEQ-DUP；
#   - 实际最大序号不得高于 `.seq` 高水位 → SEQ-HIGHWATER（含缺 `.seq`，= 绕过 send-msg.sh 手写）；
#   - 方向段必须是 `<收件方>2<发件方>`，收件方与所在 inbox 一致、发件方是登记角色或其 helper
#     → SEQ-DIRECTION。
# 不做的事：不校验消息正文、不校验方向白名单是否被遵守（那是 `send-msg.sh` 的 `dir_ok()` 职责），
# 也不去改号 —— 改号会连带顺延后续序号，属于人工裁定面（与 `ticket_number_authority` 同理）。
# 退出码：0=PASS/SKIP；1=FAIL；2=用法错；3=缺依赖。
set -u
. "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"

INBOX_ROOT="$ROOT/inbox"
if [ ! -d "$INBOX_ROOT" ]; then
  ok "A18 收件箱序号：无 inbox 目录，SKIP"
  exit 0
fi
shopt -s nullglob
_probe=("$INBOX_ROOT"/*/[0-9]*-*)
shopt -u nullglob
if [ "${#_probe[@]}" = 0 ]; then
  ok "A18 收件箱序号：inbox 内无消息，SKIP"
  exit 0
fi
unset _probe

python3 - "$CONTRACT_YAML" "$INBOX_ROOT" <<'PY'
import os
import re
import sys

import yaml

contract_path, inbox_root = sys.argv[1:]
with open(contract_path, encoding='utf-8') as fh:
    contract = yaml.safe_load(fh) or {}

prefix = str((contract.get('naming') or {}).get('role_prefix') or 'apt-')
old_prefix = str((contract.get('naming') or {}).get('role_prefix_previous') or '')
roles = set((contract.get('skills') or {}).keys())
bases = {r[len(prefix):] if r.startswith(prefix) else r for r in roles}


def norm(token):
    """把 `dir` / `apt-dir` / 历史前缀名（契约 naming.role_prefix_previous）都归一成登记角色名。"""
    for p in (prefix, old_prefix):
        if p and token.startswith(p):
            token = token[len(p):]
            break
    if token.endswith('-helper'):
        token = token[: -len('-helper')]
    full = prefix + token
    return full if full in roles else token


# 方向段是 `<发件方>2<收件方>`（与 send-msg.sh 的 `${FROM}2${TO}` 一致）。
# 角色名本身可能含 `-`（`apt-dir`）、可能带历史前缀（契约 `naming.role_prefix_previous`）、
# 也可能被手写成裸名（`dir`），所以不能简单按 `-` 或 `2` 切一刀
# （BCR 实测：`apt-am2apt-dir-...` 先按 `-` 切会切出 `apt`）。
# 用「已知名字 + `2`」做最长优先匹配。
def _names(with_user=False):
    out = set()
    for r in roles:
        out.add(r)
        out.add(r + '-helper')
        if prefix and r.startswith(prefix):
            out.add(r[len(prefix):])
            out.add(r[len(prefix):] + '-helper')
        if old_prefix and r.startswith(old_prefix):
            out.add(old_prefix + r[len(prefix):])
    if with_user:
        out.add('user')
    return sorted(out, key=len, reverse=True)


SENDERS = _names(with_user=True)
RECEIVERS = _names(with_user=True)


def split_direction(rest):
    for fr in SENDERS:
        if not rest.startswith(fr + '2'):
            continue
        tail = rest[len(fr) + 1:]
        for to in RECEIVERS:
            if tail == to or tail.startswith(to + '-'):
                return norm(fr), norm(to)
    return None


SEQ_RE = re.compile(r'^(\d+)-(.+)$')

dups = []
highwater = []
badname = []
checked = 0
boxes = 0

for box in sorted(os.listdir(inbox_root)):
    box_path = os.path.join(inbox_root, box)
    if not os.path.isdir(box_path):
        continue
    # 只审「登记角色的收件箱」；inbox/ 下其它角色目录（如 discussion）不在本门范围。
    # 但形如 <role_prefix>*: 却不登记的目录要报 —— 角色改名/退役后遗留的收件箱正是重号温床。
    if box not in roles:
        if box.startswith(prefix):
            badname.append(f'inbox/{box} 不是契约 skills 里登记的角色收件箱')
        continue
    boxes += 1
    seen = {}
    for sub in ('', '.doing'):
        d = os.path.join(box_path, sub) if sub else box_path
        if not os.path.isdir(d):
            continue
        rel_dir = f'{box}/{sub}/' if sub else f'{box}/'
        for name in sorted(os.listdir(d)):
            if not name[0].isdigit():
                continue
            rel = f'{rel_dir}{name}'
            m = SEQ_RE.match(name)
            if not m:
                badname.append(f'{rel} 序号后缺方向段')
                continue
            checked += 1
            num = int(m.group(1))
            seen.setdefault(num, []).append(rel)
            pair = split_direction(m.group(2))
            if pair is None:
                badname.append(f'{rel} 方向段无法解析成 <发件方>2<收件方>')
                continue
            from_role, to_role = pair
            if to_role != box:
                badname.append(f'{rel} 方向段收件方 {to_role} 与所在 inbox {box} 不一致')
            if from_role == to_role:
                badname.append(f'{rel} 发件方与收件方相同（{to_role}）')
    for num, files in sorted(seen.items()):
        if len(files) > 1:
            dups.append(f'{box} #{num}: {len(files)} 份（{", ".join(files)}）')
    if not seen:
        continue
    actual_max = max(seen)
    seq_file = os.path.join(box_path, '.seq')
    raw = ''
    if os.path.isfile(seq_file):
        with open(seq_file, encoding='utf-8', errors='replace') as fh:
            raw = fh.read().strip()
    if not raw:
        highwater.append(f'{box} 有 {actual_max} 号消息但缺 .seq 高水位（取号会从 1 重来）')
    elif not raw.isdigit():
        highwater.append(f'{box}/.seq 不是十进制整数：{raw!r}')
    elif actual_max > int(raw):
        highwater.append(f'{box} 实际最大序号 {actual_max} 高于 .seq 高水位 {raw}'
                         f'（{actual_max - int(raw)} 份是绕过 send-msg.sh 手写落盘的）')
    # 高水位领先实际最大号是正常态（消息归档/清理后 .seq 不回退），不报。

if badname:
    for b in badname:
        print(f'FAIL A18 SEQ-DIRECTION {b}', file=sys.stderr)
if dups:
    for d in dups:
        print(f'FAIL A18 SEQ-DUP {d}', file=sys.stderr)
if highwater:
    for h in highwater:
        print(f'FAIL A18 SEQ-HIGHWATER {h}', file=sys.stderr)

fail = 1 if (badname or dups or highwater) else 0
if fail == 0:
    print(f'OK A18 收件箱序号：{boxes} 个 inbox / {checked} 条消息无重号且未越过高水位')
sys.exit(fail)
PY
rc=$?
if [ "$rc" = 0 ]; then
  ok "A18 收件箱序号：唯一性与高水位一致"
else
  bad "A18 收件箱序号：重号/越过高水位/方向段不合规（见上）"
fi
exit "$rc"
