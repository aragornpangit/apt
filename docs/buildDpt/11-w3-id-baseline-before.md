# W3 合并前 id 全覆盖基线（阶段 0 留档）

- worktree：`/home/pxy/skills/apt-dev/apt/.worktrees/opt-b7-lightweight-261210`
- 分支：`apt/opt-b7-lightweight-261210`，HEAD `5189342`，工作区干净
- 执行命令：`bash apt-dir/bin/apt verify --id <ID> .`，逐条取真实 rc 与输出末行
- 用途：42→8 物理合并后逐条对比 `--id` 读数，唯一依据；本表在合并前采集，脚本为临时脚本（未提交）

## 一、id 全覆盖基线表（registry 全部 40 个 id）

| id | rc | 耗时 ms | 输出末行 |
|---|---|---|---|
| `A1` | 0 | 863 | `ALL_PASS` |
| `A10` | 0 | 736 | `ALL_PASS` |
| `A11` | 0 | 2266 | `ALL_PASS` |
| `A12` | 0 | 500 | `ALL_PASS` |
| `A13` | 0 | 538 | `ALL_PASS` |
| `A14` | 0 | 5298 | `ALL_PASS` |
| `A15` | 0 | 2544 | `ALL_PASS` |
| `A16` | 0 | 792 | `ALL_PASS` |
| `A17` | 0 | 989 | `ALL_PASS` |
| `A18` | 0 | 515 | `ALL_PASS` |
| `A19` | 0 | 643 | `ALL_PASS` |
| `A2` | 0 | 2117 | `ALL_PASS` |
| `A20` | 0 | 538 | `ALL_PASS` |
| `A21` | 0 | 835 | `ALL_PASS` |
| `A22` | 0 | 827 | `ALL_PASS` |
| `A2b` | 0 | 889 | `ALL_PASS` |
| `A3` | 0 | 506 | `ALL_PASS` |
| `A3b` | 0 | 839 | `ALL_PASS` |
| `A3c` | 0 | 795 | `ALL_PASS` |
| `A4` | 0 | 9378 | `ALL_PASS` |
| `A5` | 0 | 12370 | `ALL_PASS` |
| `A5b` | 0 | 1580 | `ALL_PASS` |
| `A6` | 0 | 715 | `ALL_PASS` |
| `A6b` | 0 | 1898 | `ALL_PASS` |
| `A6c` | 0 | 891 | `ALL_PASS` |
| `A6d` | 0 | 751 | `ALL_PASS` |
| `A6e` | 0 | 855 | `ALL_PASS` |
| `A6f` | 0 | 653 | `ALL_PASS` |
| `A6g` | 0 | 882 | `ALL_PASS` |
| `A6h` | 0 | 652 | `ALL_PASS` |
| `A6i` | 0 | 1624 | `ALL_PASS` |
| `A6m` | 0 | 652 | `ALL_PASS` |
| `A6n` | 0 | 911 | `ALL_PASS` |
| `A6o` | 0 | 895 | `ALL_PASS` |
| `A7` | 0 | 729 | `ALL_PASS` |
| `A8` | 0 | 1126 | `ALL_PASS` |
| `A9` | 0 | 551 | `ALL_PASS` |
| `CLOSURE` | 0 | 718 | `ALL_PASS` |
| `NAME` | 0 | 1922 | `ALL_PASS` |
| `REG` | 0 | 1239 | `ALL_PASS` |

**读数汇总**：40/40 条 rc=0，末行一律 `ALL_PASS`；无 rc≠0、无未知 id、无 `--id` 不可用或行为异常。
rc 取值集合：0。总耗时 64022 ms（逐条独立进程，含 40 次解释器启动开销，不代表整门耗时）。

## 二、合并前规模基线

| 指标 | 命令 | 读数 |
|---|---|---|
| `checks/` 下 `*.sh` 计数 | `find . -name '*.sh' -path '*/checks/*' \| wc -l` | 42 |
| `apt-dir/checks/` 全部 `*.sh` 行数 | `wc -l apt-dir/checks/*.sh` | 5582 |
| `apt-dir/checks/` 目录全部文件行数 | `find apt-dir/checks -type f \| xargs wc -l` | 6505 |
| 其中 `registry.yaml` | `wc -l apt-dir/checks/registry.yaml` | 894 |
| 其中 `modules.yaml` | `wc -l apt-dir/checks/modules.yaml` | 29 |
| 其中 `_lib.sh` | `wc -l apt-dir/checks/_lib.sh` | 114 |
| 受版本控制文件数 | `git ls-files \| wc -l` | 252 |
| 受版本控制总行数 | `git ls-files \| xargs cat \| wc -l` | 50238 |
| 唯一入口行数 | `wc -l apt-dir/bin/apt` | 134 |

### 2b、阶段 1（入口收敛）完成后的同口径读数

本阶段**不做** 42→8 物理合并（那是下一阶段），但入口收敛与零引用文件删除已落地，故同口径读数发生变化，一并留档以便后续对比：

| 指标 | before | after（阶段 1 后） | 差异来源 |
|---|---|---|---|
| `checks/` 下 `*.sh` 计数 | 42 | 41 | 删 `checks/check-all.sh`（调度并入 `bin/apt`） |
| `apt-dir/checks/` 全部 `*.sh` 行数 | 5582 | 5427 | 同上（check-all.sh 155 行） |
| `apt-dir/checks/` 目录全部文件行数 | 6505 | 6298 | 另删 `checks/modules.yaml`（29 行，零引用） |
| `registry.yaml` 行数 | 894 | 871 | 删 23 处已无消费者的 `fast:` 分流字段 |
| 受版本控制文件数 | 252 | 247 | 删 5 个文件（`scripts/apt.sh`、`scripts/apt-verify.sh`、`checks/check-all.sh`、`checks/modules.yaml`、`bin/lib/parse.py`） |
| 受版本控制总行数 | 50238 | 50020 | 上述删除 − `bin/apt` 增长（134→259）后的净额 |
| 唯一入口行数 | 134 | 259 | 并入 `scripts/apt.sh` 的子命令路由 + `checks/check-all.sh` 的调度实现与 `--runtime` 支持 |

**入口数：5 → 2**（`bin/apt` 唯一实现 + `scripts/check-apt.sh` 兼容转发壳；后者只有 6 行，其中仅 1 行是 `exec`，无任何判据）。

## 二·补、阶段 1 完成后 id 全覆盖复跑（对比用）

在阶段 1 改动全部落地后，用同一脚本对同一 40 个 id 复跑 `apt-dir/bin/apt verify --id <ID> .`：

```
diff <(before 的 id/rc/末行) <(after 的 id/rc/末行)
→ IDENTICAL：40/40 条 rc 与末行完全一致（全 0 / ALL_PASS）
```

本阶段只做入口收敛、不动门实现，故逐 id 读数理应与 before 完全一致；这条恰好证明「收敛入口没有悄悄改变任何门的判定」。42→8 物理合并阶段完成后需再跑一次同表对比。

## 三、registry 与磁盘的对账（合并前）

```
registry 条目 64，distinct file 39（同一文件挂多个 id）
磁盘 checks/*.sh 42 = 39 门 + _lib.sh + check-all.sh + run-negative.sh
磁盘有而 registry 无：_lib.sh、check-all.sh、run-negative.sh（预期：库 / 调度 / 负控运行器）
registry 有而磁盘无：无
fast: true 条目 23，默认档排除 16 个文件
```

## 四、合并前的已知缺口（本阶段入口收敛要修的）

1. `apt-dir/bin/apt verify --runtime .` → `rc=2`，stderr `apt verify: 未知选项 --runtime`（静默拒绝，违反返工单 §2 第 3 条）。
2. `bash apt-dir/scripts/check-apt.sh --runtime .` → `rc=0 ALL_PASS`（旧入口支持，与新入口参数面不兼容）。
3. 5 个入口并存：`bin/apt`(134) + `scripts/apt.sh`(80) + `scripts/apt-verify.sh`(6) + `scripts/check-apt.sh`(6) + `checks/check-all.sh`(158)。
4. `apt-dir/checks/modules.yaml`、`apt-dir/bin/lib/parse.py` 全仓零引用（含 `--include` 全类型 grep 与 `apt-dir/checks/*.sh` 扫描均 0 命中）。
