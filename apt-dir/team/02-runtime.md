# 可选：harness 运行平台适配

角色技能不绑定运行平台，协作通道固定为 harness 原生 subagent（被派发角色没有 pane 备选）。加载后先完成第 1 步的两轴环境探测；只有任务需要平台特定的技能调用、子代理或多 pane 编排时，才加载对应适配器。

1. 加载后探测两轴：`$APT_SCRIPTS/harness-detect.sh` 判定当前 harness（清单以 `harness_matrix.yaml` 的 `harnesses:` 为准，不在此写死），`$APT_SCRIPTS/runtime-detect.sh` 判定 harness 运行平台（herdr / orca / none）；无法识别时报告派发者，不猜默认值。四个常驻角色（dir/dm/am/tm）的默认运行平台为 **herdr**（契约 `default_runtime`；bare run 探测为 `none` 时常驻部署默认仍按 herdr，显式指定或环境事实为 Orca 时从其指定）。
   - **两个脚本都用绝对路径跑**（`$APT_SCRIPTS/harness-detect.sh`）。相对路径 `apt-dir/scripts/...` 只在项目根成立：DE 的工作目录是 `<主工作树>/.worktrees/<ticket>`（独立 checkout，里面没有 `apt-dir/`），相对路径必然「没有那个文件或目录」。
   - `$APT_SCRIPTS` 的来源二选一：派发 prompt 里 `worktree.sh add` 输出的 `APT_SCRIPTS=`；或自行跑 `bash <任意能定位到的>/apt-paths.sh`（输出 `APT_ROOT` / `APT_SCRIPTS` / `APT_SKILLS`）。
   - 判为 herdr / orca 时，身份、寻址与 pane 规则**只按** [`00-runtime-boundary.md`](00-runtime-boundary.md) 第 2 节执行（稳定角色标签、不以 tab 为判据、每次现查不缓存）；helper 分身（`{角色}-helper`，非角色）见 [`../ops/helper.md`](../ops/helper.md)。平台命令细节按需读：herdr 见 [`../ops/runtime.md`](../ops/runtime.md)，Orca 见 [`../harness/orca.md`](../harness/orca.md)；两者都按「回执三步」复核提交。
2. 读取 [`../harness/COMMON.md`](../harness/COMMON.md) 和当前平台的一份差异文档。
3. 启动命令、技能目录、调用前缀和并发能力以 [`../harness_matrix.yaml`](../harness_matrix.yaml) 为准。
4. 子代理的命名、技能注入和等待方式使用平台原生能力；不可用时明确降级，不伪造多代理。
5. 并发数量按依赖与容量决定；**遇容量瓶颈先派生同角色 helper**（常驻角色的扩容器，不得以同角色额外 subagent 替代）；helper 仍不足再开更多同角色 subagent。`apt-dm` 接到工单后对无依赖单元用 workflow 或多个 subagents **一次性开满**、直接派 `apt-de`（见 `apt-dm/SKILL.md` 与 [`07-discipline.md`](07-discipline.md)），有依赖或共享资源才串行并写明理由。配置值只是全局上限。
6. 使用 harness 运行平台时另读 [`../harness/README.md`](../harness/README.md) 列出的适配器；herdr / Orca 都不是 harness，不改矩阵 `harnesses:` 段，也不新增 `per_harness` 条目。运行平台分 `runtimes:`（herdr）与 `ades:`（Orca）两段，成员各带 `kind`；`harness-detect.sh` 只判 harness，`runtime-detect.sh` 只判运行平台。

投递通道由第 1 步的运行平台判定结果决定，不按 harness 猜：判为 herdr 时走 [`../ops/runtime.md`](../ops/runtime.md) 的 pane 三步；判为 orca 时读 [`../harness/orca.md`](../harness/orca.md) 的 `terminal send --enter --wait-submit` 三步；两者都须按 [`03-comms.md`](03-comms.md) 的「回执三步」复核提交。

herdr pane 生命周期见 [`../ops/runtime.md`](../ops/runtime.md)。加载角色技能后执行第 1 步；第 2–6 步仅在任务需要平台能力时执行。
