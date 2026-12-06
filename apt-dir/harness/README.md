# 可选 harness 适配器

## 术语（两轴，不得混用）

- **harness** = 承载 agent 的 CLI，共 6 个：`pi-coding-agent` / `codebuddy`(cbc) / `claudecode` / `codex` / `hermes` / `opencode2`。判据：有自己的技能发现目录、slash 前缀、子代理机制与启动档，即矩阵 `harnesses:` 段。
- **harness 运行平台（harness-runtime-platform）** = 承载 harness 运行的环境，只提供 pane / worktree / 界面 / 编排 / 通信原语，里面跑的仍是某个 harness，**不是 harness**。矩阵分两段、成员各带 `kind`：`runtimes:`（herdr，`kind: pane-runtime`）与 `ades:`（Orca，`kind: ade`）；两段可叠加，不合并成单一枚举。

`harness-detect.sh` 只判定 harness，`runtime-detect.sh` 只判定 harness 运行平台；两者正交，不合并成单一枚举。

实际使用某个平台时读取 [`COMMON.md`](COMMON.md) 与对应一份差异文档：

- [`pi-coding-agent.md`](pi-coding-agent.md)
- [`codebuddy.md`](codebuddy.md)
- [`claudecode.md`](claudecode.md)
- [`codex.md`](codex.md)
- [`hermes.md`](hermes.md)
- [`opencode2.md`](opencode2.md)

技能目录、调用前缀、启动命令和并发能力以 [`../harness_matrix.yaml`](../harness_matrix.yaml) 为唯一机器事实。命名子代理定义有三处：pi-coding-agent 的模板在 `pi-coding-agent-agents/`，claudecode 的 `.claude/agents/` 定义在 `claudecode-agents/`，codebuddy 的定义在 `codebuddy-agents/`（frontmatter 均由契约 `role_tools`/`role_skills` 生成，见 [`pi-coding-agent.md`](pi-coding-agent.md)、[`claudecode.md`](claudecode.md) 与 [`codebuddy.md`](codebuddy.md)）。

## 可选 harness 运行平台适配器

运行平台成员不是 harness：其中运行的仍是上面某个 agent。默认协作不依赖它们；只有实际需要多 pane、终端编排或对应运行平台能力时，才另读适配器。机器事实分别在矩阵 `runtimes:` / `ades:` 段，`harnesses:` 段与 `per_harness` 不变：

- [`orca.md`](orca.md) —— Orca 运行平台：Orca worktree、编排派发与终端消息映射（`ades.orca`）。
- herdr 侧（`runtimes.herdr`）见 [`../ops/runtime.md`](../ops/runtime.md)，归 `ops_docs`；`runtime-detect.sh` ⇒ herdr 时启用。

两个运行平台二选一，由 `runtime-detect.sh` 判定后按需读取；都不作为角色开工前置。

`BACKLOG.md` 是维护资料，不进入角色加载路径。加载角色技能后先按 [`../team/02-runtime.md`](../team/02-runtime.md) 第 1 步探测 harness 与其运行平台；本目录仅在任务需要平台能力时读取。
