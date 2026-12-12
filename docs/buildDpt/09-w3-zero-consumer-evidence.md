# W3 零消费者判据清理留档（2026-12-12）

## 判据：`verification_readiness.tracks` / `default_track`

**结论**：`tracks` 键本身在契约里被 A6i/A14 间接使用（作为「轨集合」声明来源），但 W1/W2 已把 `default_track: software` 删除；本次不改 `tracks`，仅核实「曾提议删除的 `default_track` 判据」确为零消费者，不留残留键。

**查找证据**（在 worktree `apt/opt-b7-lightweight-261210` HEAD `9af41d7` 上执行）：

```
$ grep -rn "default_track\|\.tracks\|tracks:" . --exclude-dir=.git --exclude-dir=.worktrees --exclude-dir=__pycache__
apt-dir/apt_contract.yaml:861:  # 故轨集合只剩 device，原先的 `default_track: software` 一并删除 —— 留着它会让人
apt-dir/apt_contract.yaml:863:  tracks: [device]
apt-dir/CHANGELOG.md:10:- **TL 计划收窄到 device 轨**：`verification_readiness.tracks` 由 `[software, device]` 收敛为 `[device]`，删除 `default_track: software`；...

$ grep -rn "tracks" apt-dir/checks/*.sh tests apt-dir/scripts/*.sh apt-dir/artifacts/*.yaml
(0 hits)
```

**为什么可删**：`default_track` 在 W1/W2 之前的契约里声明「默认软件轨」，但 A14 每次都从 SPEC 的 `verification.track` 显式读取轨道，never fallback 到契约默认值；testplan 顶层 `track` 必填，且与 SPEC 一致性由 A14 断言。留着该键只会制造「可以不写 track」的错误暗示。W1/W2 已删除键本体，本组只核实零消费者并留档，不趁机删别的判据（如 `tracks: [device]` 仍被契约声明与文档引用，不动）。

**连带核验**：`grep -rn "default_track" . ...` 除 CHANGELOG 与本留档外 0 命中；本次未改 `tracks` 结构。
