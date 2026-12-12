#!/usr/bin/env python3
"""[planM 提供] M1 中段 exit 统计器 —— 唯一口径，两边都用这一个脚本，不再各写正则。

用法（在仓根跑）：
    python3 docs/buildDpt/13-m1-exit-count-script.py

口径定义（写死在这个文件里，不靠人解释）：
  1. 扫描 apt-dir/checks/[0-9]*.sh（排除 A15/A16，它们待整门删除）
  2. 跳过整行注释；剥掉行尾注释
  3. exit 的识别不分行首/行内：出现 `<分隔符> exit` 即算，分隔符 = 行首 | ; | & | | | ( | ) | then | else | do
     —— 这一条是为了抓住 `|| { bad "..."; exit "$fail"; }` 这类行内 exit。
        `{ ...; }` 是当前 shell 的复合命令，不是子 shell，里面的 exit 会终止整个脚本。
  4. 每个文件里 **行号最大** 的那处 exit 算「收尾 exit」（它本就是退出脚本用的），其余算「中段 exit」
"""

import glob
import os
import re
import sys

SKIP = {"34-a15-change-control.sh", "35-a16-acceptance-criteria.sh"}
EXIT_RE = re.compile(r"(?:^|[;&|()]|\bthen\b|\belse\b|\bdo\b)\s*exit\b")


def strip_comment(line):
    """剥行尾注释。够用即可：本仓门脚本里 # 不出现在引号内的字符串中带 exit 的场景。"""
    if line.lstrip().startswith("#"):
        return ""
    return re.sub(r"#.*$", "", line)


def scan(path):
    """返回 (全部 exit 行号, 中段 exit 行号)。"""
    hits = []
    with open(path, encoding="utf-8", errors="replace") as fh:
        for n, line in enumerate(fh, 1):
            if EXIT_RE.search(strip_comment(line)):
                hits.append(n)
    if not hits:
        return [], []
    last = max(hits)
    return hits, [n for n in hits if n != last]


def main():
    files = sorted(glob.glob("apt-dir/checks/[0-9]*.sh"))
    files = [f for f in files if os.path.basename(f) not in SKIP]
    if not files:
        print("错误：不在仓根，或 apt-dir/checks 下无门脚本", file=sys.stderr)
        return 2

    total_all = total_mid = 0
    rows = []
    for f in files:
        all_hits, mid = scan(f)
        total_all += len(all_hits)
        total_mid += len(mid)
        if mid:
            rows.append((os.path.basename(f), mid))

    print("扫描门文件: %d（已排除 A15/A16）" % len(files))
    print("exit 总数: %d" % total_all)
    print("中段 exit（合并时须逐个改造）: %d，涉及 %d 个文件" % (total_mid, len(rows)))
    print()
    for name, mid in rows:
        print("%-42s %d 处: %s" % (name, len(mid), " ".join(str(n) for n in mid)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
