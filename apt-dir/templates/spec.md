# SPEC 模板（9.0.0：单一路径 + 验证面唯一来源；TL 只在 device 轨产 testplan）

> 二级标题固定四处、顺序固定：`## 需求` → `## 验证面` → `## 方案` → `## 判据`。
> `## 验证面` 只放一个 ` ```yaml verification ` 围栏块，键名沿用 test-plan.schema 的 `readiness_*`。
> `spec` / `spec_sha256` 不在块内（自己引用自己无意义）；device 轨仍另写 testplan。

# {seq} · {slug}（SPEC V1）

## 背景

<!-- 背景与约束 -->

## 需求

<!-- 原 PRD 四节：目标 / 用户场景 / 范围外 / 开放问题 -->
- 目标：
- 用户场景：
- 范围外：
- 开放问题：

## 验证面

```yaml
verification:
  track: software            # software | device
  acceptance_criteria: docs/pd/acceptance/{seq}.acc-{slug}-{YYMMDD}T{HHMM}-V1.yaml
  acceptance_criteria_sha256: "0000000000000000000000000000000000000000000000000000000000000000"
  created_by: apt-pde
  approved_by: apt-dir
  surfaces:
    - spec_ac: "{seq}.ac01"
      scenario: S01
      spec_acs: ["{seq}.ac01"]
      user_result: 用户可见结果
      surface: host
      command: 运行命令
      evidence: docs/dev/evidence/{seq}/ac01/
      owner: apt-de
      state: READY           # READY | MISSING | OUT-OF-SCOPE
  delivery_chain:
    - type: walking-skeleton
      tickets: ["{seq}.tck01"]
      exit_criteria: 端到端骨架
  ac_freeze:
    state: FROZEN
    acceptance_criteria_sha256: "0000000000000000000000000000000000000000000000000000000000000000"
    spec_sha256: "0000000000000000000000000000000000000000000000000000000000000000"
    first_de_ticket: "{seq}.tck01"
  wip_policy:
    new_scope: next_batch
    verification_debt_only: true
```

## 方案

<!-- 技术方案、边界、依赖 -->

## 判据

<!-- 逐条可测判据与 {seq}.acNN 对应关系 -->
