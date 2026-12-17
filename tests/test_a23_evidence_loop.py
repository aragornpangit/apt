"""A23 取证回路门自证（2026-12-17，BCR/PRD-016 复盘）。

PRD-016 的教训不是「测不出来」，而是判据边测边改、量具带病上阵、同一理由无熔断地重跑。
本文件逐条自证 A23 能咬住这些形状，并且不误伤合规计划（防过度收紧）。

夹具布局刻意贴近真实项目：SPEC（定义阶段冻结）+ testplan（执行阶段台账）+ 真实存在的
量具脚本 / golden fixture / 预检脚本——A23 会核验这些路径真的存在。
"""

import hashlib
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import yaml

REPO = Path(__file__).resolve().parents[1]
GATE = REPO / "apt-dir/checks/42-a23-evidence-loop.sh"
TIMESTAMP = "261217T0000"
PLAN_NAME = f"016.tp01-device-{TIMESTAMP}-V1.yaml"
SPEC_NAME = f"016.spc-demo-{TIMESTAMP}-V1.md"

SPEC_FREEZE = """criteria_freeze:
  frozen_at: "2026-12-10"
  by: apt-dir
  definitions:
    - {ac: "016.ac40", definition: "臂定义=25 拍；样本口径=每拍一行；口径类型=名义；阈值=loss_frames<=0"}
"""


def run_gate(root: Path):
    env = os.environ.copy()
    env["APT_CHECK_ROOT"] = str(root)
    env["APT_CHECK_VERBOSE"] = "1"
    env.setdefault("APT_PYTHON", sys.executable)
    return subprocess.run(
        ["bash", str(GATE)],
        cwd=REPO,
        env=env,
        text=True,
        capture_output=True,
        timeout=60,
    )


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def rnd(n, at, verdict="FAIL", reason="loss_frames=3", window="W1", minutes=10):
    return {
        "round": n,
        "at": at,
        "verdict": verdict,
        "reason": reason,
        "evidence": f"docs/dev/evidence/016.ev{n:02d}/",
        "window": window,
        "minutes": minutes,
    }


class EvidenceLoopGateTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        for rel in ("docs/test/plan", "docs/pd/spec", "tools", "scripts", "fixtures"):
            (self.root / rel).mkdir(parents=True, exist_ok=True)
        self.script = self.root / "tools/collect.sh"
        self.script.write_text("echo collect\n", encoding="utf-8")
        self.fixture = self.root / "fixtures/golden.log"
        self.fixture.write_text("golden\n", encoding="utf-8")
        self.preflight = self.root / "scripts/preflight.sh"
        self.preflight.write_text("#!/usr/bin/env bash\nexit 0\n", encoding="utf-8")
        self.write_spec()

    def tearDown(self):
        self.tmp.cleanup()

    def write_spec(self, freeze=SPEC_FREEZE, name=SPEC_NAME):
        body = (
            "# SPEC\n\n"
            "## 需求溯源（grill）\ngrill: none\n未决: 无\nreason: 夹具\n\n"
            "## 需求\n目标\n\n"
            "## 验收判据\n\n```yaml\n"
            'items:\n  - {id: "016.ac40", scope: IN_SCOPE, status: CONFIRMED, source: grill, claim: c}\n'
            f"{freeze}"
            "```\n\n"
            "## 验证面\n\n```yaml\n"
            "verification:\n  track: device\n  created_by: apt-pde\n"
            '  surfaces:\n    - {spec_ac: "016.ac40", surface: device, command: run, evidence: ev, owner: apt-te, state: READY}\n'
            "  delivery_chain: []\n  wip_policy: {}\n```\n\n"
            "## 方案\nx\n"
        )
        path = self.root / "docs/pd/spec" / name
        path.write_text(body, encoding="utf-8")
        return path

    def plan(self, **overrides):
        doc = {
            "seq": "016",
            "status": "READY",
            "version": "V1",
            "track": "device",
            "plan": {"cases": []},
            "device_matrix": [{"device": "d", "owner": "apt-te"}],
            "evidence_loop": {
                "criteria_freeze": {"frozen_at": "2026-12-10", "spec_version": "V1"},
                "instrument": {
                    "script": "tools/collect.sh",
                    "sha256": sha(self.script),
                    "selfcheck": {"fixture": "fixtures/golden.log", "rc": 0},
                },
                "preflight": {"command": "scripts/preflight.sh", "last_rc": 0},
                "authorization": {
                    "windows": [{"id": "W1", "granted_by": "apt-dir", "rounds": [1, 2, 3]}]
                },
                "risk_first": {"target_acs": ["016.ac40"], "verdict": "feasible"},
                "budget": {"rounds": 3, "wall_minutes": 60, "rulings": 4, "artifacts": 6},
                "rulings": [],
                "rounds": [],
            },
        }
        for key, value in overrides.items():
            if key == "evidence_loop":
                doc["evidence_loop"].update(value)
            else:
                doc[key] = value
        return doc

    def write(self, doc):
        path = self.root / "docs/test/plan" / PLAN_NAME
        path.write_text(yaml.safe_dump(doc, allow_unicode=True, sort_keys=False), encoding="utf-8")
        return path

    # ---------- 绿样本 ----------

    def test_no_device_plan_is_skip_not_fail(self):
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
        self.assertIn("产物面 SKIP", res.stdout)

    def test_compliant_plan_passes(self):
        self.write(self.plan(evidence_loop={"rounds": [
            rnd(1, "2026-12-16"), rnd(2, "2026-12-17"),
        ]}))
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

    def test_software_track_plan_not_checked(self):
        doc = self.plan(track="software")
        doc.pop("device_matrix")
        self.write(doc)
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

    def test_escalated_breaker_passes(self):
        self.write(self.plan(evidence_loop={
            "rounds": [rnd(1, "2026-12-16"), rnd(2, "2026-12-16"), rnd(3, "2026-12-17")],
            "escalation": {
                "at": "2026-12-17",
                "by": "apt-dir",
                "decision": "accept_risk",
                "note": "12.58MP 全分辨率下帧闭合不可达，按风险接受收口",
            },
        }))
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

    # ---------- 红样本：冻结 ----------

    def test_missing_evidence_loop_fails(self):
        doc = self.plan()
        doc.pop("evidence_loop")
        self.write(doc)
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("缺 evidence_loop", res.stdout + res.stderr)

    def test_spec_without_define_stage_freeze_fails(self):
        self.write_spec(freeze="")
        self.write(self.plan())
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("定义阶段", res.stdout + res.stderr)

    def test_missing_spec_fails(self):
        (self.root / "docs/pd/spec" / SPEC_NAME).unlink()
        self.write(self.plan())
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("找不到 SPEC", res.stdout + res.stderr)

    def test_spec_freeze_later_than_plan_freeze_fails(self):
        self.write_spec(freeze=SPEC_FREEZE.replace("2026-12-10", "2026-12-20"))
        self.write(self.plan())
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("晚于执行阶段冻结", res.stdout + res.stderr)

    def test_spec_version_mismatch_fails(self):
        doc = self.plan()
        doc["evidence_loop"]["criteria_freeze"]["spec_version"] = "V2"
        self.write(doc)
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("与 SPEC 文件版本", res.stdout + res.stderr)

    def test_freeze_after_first_round_fails(self):
        doc = self.plan(evidence_loop={"rounds": [rnd(1, "2026-12-16")]})
        doc["evidence_loop"]["criteria_freeze"]["frozen_at"] = "2026-12-17"
        self.write(doc)
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("判据冻结晚于首轮取证", res.stdout + res.stderr)

    def test_criteria_change_without_invalidation_fails(self):
        self.write(self.plan(evidence_loop={
            "rounds": [rnd(1, "2026-12-16"), rnd(2, "2026-12-17", reason="gap 超标")],
            "criteria_change": {
                "at": "2026-12-17",
                "spec_version_bump": "V2",
                "rerun_scope": "016.ac40 全部臂",
                "baseline_note": "名义口径改实测口径",
            },
        }))
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("invalidated_rounds", res.stdout + res.stderr)

    # ---------- 红样本：量具 / 预检 ----------

    def test_instrument_sha_drift_fails(self):
        doc = self.plan()
        doc["evidence_loop"]["instrument"]["sha256"] = "deadbeef" * 8
        self.write(doc)
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("钉版 sha256 与磁盘不一致", res.stdout + res.stderr)

    def test_instrument_without_selfcheck_fails(self):
        doc = self.plan()
        doc["evidence_loop"]["instrument"].pop("selfcheck")
        self.write(doc)
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("golden fixture", res.stdout + res.stderr)

    def test_golden_fixture_missing_file_fails(self):
        self.fixture.unlink()
        self.write(self.plan())
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("selfcheck.fixture 不存在", res.stdout + res.stderr)

    def test_preflight_command_missing_file_fails(self):
        doc = self.plan()
        doc["evidence_loop"]["preflight"]["command"] = "scripts/missing-preflight.sh"
        self.write(doc)
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("preflight.command 指向的脚本不存在", res.stdout + res.stderr)

    def test_preflight_failed_but_ran_fails(self):
        doc = self.plan(evidence_loop={"rounds": [rnd(1, "2026-12-16")]})
        doc["evidence_loop"]["preflight"]["last_rc"] = 1
        self.write(doc)
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("预检未通过却已开跑", res.stdout + res.stderr)

    def test_placeholder_todo_is_rejected(self):
        doc = self.plan()
        doc["evidence_loop"]["instrument"]["sha256"] = "TODO"
        self.write(doc)
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("sha256", res.stdout + res.stderr)

    # ---------- 红样本：轮次 / 窗口 / 风险 ----------

    def test_round_breaker_without_escalation_fails(self):
        self.write(self.plan(evidence_loop={
            "rounds": [rnd(n, "2026-12-16") for n in (1, 2, 3)]
            + [rnd(4, "2026-12-17", window="W2")],
            "authorization": {"windows": [
                {"id": "W1", "granted_by": "apt-dir", "rounds": [1, 2, 3]},
                {"id": "W2", "granted_by": "apt-dir", "rounds": [4]},
            ]},
        }))
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("取证轮次超限未升级", res.stdout + res.stderr)

    def test_rounds_after_escalation_fail(self):
        self.write(self.plan(evidence_loop={
            "rounds": [rnd(1, "2026-12-16"), rnd(2, "2026-12-16"), rnd(3, "2026-12-17"),
                       rnd(4, "2026-12-18", window="W2")],
            "authorization": {"windows": [
                {"id": "W1", "granted_by": "apt-dir", "rounds": [1, 2, 3]},
                {"id": "W2", "granted_by": "apt-dir", "rounds": [4]},
            ]},
            "escalation": {"at": "2026-12-17", "by": "apt-dir", "decision": "defer"},
        }))
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("升级后仍按原理由继续取证", res.stdout + res.stderr)

    def test_window_over_cap_fails(self):
        self.write(self.plan(evidence_loop={
            "rounds": [rnd(n, "2026-12-16", verdict="PASS", reason="ok") for n in (1, 2, 3, 4)],
            "authorization": {"windows": [
                {"id": "W1", "granted_by": "apt-dir", "rounds": [1, 2, 3, 4]},
            ]},
        }))
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("超过上限", res.stdout + res.stderr)

    def test_falsified_risk_without_redefinition_fails(self):
        doc = self.plan(evidence_loop={"rounds": [rnd(1, "2026-12-16", verdict="PASS", reason="ok")]})
        doc["evidence_loop"]["risk_first"]["verdict"] = "infeasible"
        self.write(doc)
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("证伪为不可行却未回定义阶段", res.stdout + res.stderr)

    # ---------- 红样本：裁决台账 ----------

    def test_missing_rulings_ledger_fails(self):
        doc = self.plan()
        doc["evidence_loop"].pop("rulings")
        self.write(doc)
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("缺 rulings", res.stdout + res.stderr)

    def test_ruling_by_must_be_dir_fails(self):
        self.write(self.plan(evidence_loop={
            "rulings": [{"at": "2026-12-16", "by": "apt-dm", "topic": "臂定义口径"}],
        }))
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("rulings[1].by 必须是 apt-dir", res.stdout + res.stderr)

    # ---------- 效率预算（硬判据） ----------

    def test_missing_budget_fails(self):
        doc = self.plan()
        doc["evidence_loop"].pop("budget")
        self.write(doc)
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("缺 budget", res.stdout + res.stderr)

    def test_budget_overrun_without_escalation_fails(self):
        # 理由各不相同 ⇒ 不触发熔断；预算 rounds=2 却被跑满 3 轮 ⇒ 必须升级
        self.write(self.plan(evidence_loop={
            "budget": {"rounds": 2, "wall_minutes": 60, "rulings": 4, "artifacts": 6},
            "rounds": [
                rnd(1, "2026-12-16", reason="臂定义未满足"),
                rnd(2, "2026-12-16", reason="样本口径不一致"),
                rnd(3, "2026-12-17", reason="阈值口径争议"),
            ],
        }))
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("效率预算超支未升级", res.stdout + res.stderr)

    def test_budget_overrun_with_escalation_passes(self):
        self.write(self.plan(evidence_loop={
            "budget": {"rounds": 2, "wall_minutes": 60, "rulings": 4, "artifacts": 6},
            "rounds": [
                rnd(1, "2026-12-16", reason="臂定义未满足"),
                rnd(2, "2026-12-16", reason="样本口径不一致"),
                rnd(3, "2026-12-17", reason="阈值口径争议"),
            ],
            "escalation": {"at": "2026-12-17", "by": "apt-dir", "decision": "change_approach"},
        }))
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

    def test_wall_clock_overrun_fails(self):
        self.write(self.plan(evidence_loop={
            "budget": {"rounds": 3, "wall_minutes": 30, "rulings": 4, "artifacts": 6},
            "rounds": [rnd(1, "2026-12-16", minutes=20), rnd(2, "2026-12-17", minutes=20)],
        }))
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("墙钟 40/30 分钟", res.stdout + res.stderr)

    def test_overrun_but_last_round_pass_is_not_penalised(self):
        self.write(self.plan(evidence_loop={
            "budget": {"rounds": 1, "wall_minutes": 60, "rulings": 4, "artifacts": 6},
            "rounds": [rnd(1, "2026-12-16"), rnd(2, "2026-12-17", verdict="PASS", reason="ok")],
        }))
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 0, res.stdout + res.stderr)

    def test_budget_looser_than_breaker_fails(self):
        doc = self.plan()
        doc["evidence_loop"]["budget"]["rounds"] = 9
        self.write(doc)
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("预算不得比熔断更松", res.stdout + res.stderr)

    def test_budget_rulings_looser_than_contract_cap_fails(self):
        doc = self.plan()
        doc["evidence_loop"]["budget"]["rulings"] = 99
        self.write(doc)
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("比契约裁决上限", res.stdout + res.stderr)

    def test_round_without_minutes_fails(self):
        row = rnd(1, "2026-12-16")
        row.pop("minutes")
        self.write(self.plan(evidence_loop={"rounds": [row]}))
        res = run_gate(self.root)
        self.assertEqual(res.returncode, 1)
        self.assertIn("minutes", res.stdout + res.stderr)


if __name__ == "__main__":
    unittest.main()
