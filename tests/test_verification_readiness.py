"""A14 验证就绪门自证。

工单 04/06 删除 A15/A16 与独立 acceptance/change-order 产物：验收判据现在内嵌
SPEC 的 `## 验收判据` yaml 块，判定面唯一来源是同篇 SPEC 的 `## 验证面` yaml 块。
readiness 随 testplan 一份 YAML 两节（`readiness:` / `plan:`）；RO V1 结构就绪、
开发线补用例后升 V2。本文件按 04 口径逐项自证，不测已删机制。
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
A14 = REPO / "apt-dir/checks/33-a14-verification-readiness.sh"
TIMESTAMP = "251205T1700"


def run_gate(gate: Path, root: Path):
    env = os.environ.copy()
    env["APT_CHECK_ROOT"] = str(root)
    env["APT_CHECK_VERBOSE"] = "1"
    env.setdefault("APT_PYTHON", sys.executable)
    return subprocess.run(
        ["bash", str(gate)],
        cwd=REPO,
        env=env,
        text=True,
        capture_output=True,
        timeout=60,
    )


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


class VerificationReadinessGateTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        for rel in (
            "docs/pd/spec",
            "docs/test/plan",
            "docs/dev/tickets",
            "docs/dev/evidence",
        ):
            (self.root / rel).mkdir(parents=True, exist_ok=True)
        self.spec = self.root / f"docs/pd/spec/016.spc-demo-{TIMESTAMP}-V1.md"
        self.plan_path = self.root / f"docs/test/plan/016.tp01-demo-{TIMESTAMP}-V1.yaml"
        self.write_spec()

    def tearDown(self):
        self.tmp.cleanup()

    def write_spec(self, acs=("016.ac01", "016.ac02"), track="software", scopes=None, statuses=None,
                   grill="yes", grill_reason="", unresolved="已收敛"):
        scopes = scopes or {}
        statuses = statuses or {}
        items = []
        for i, ac in enumerate(acs, 1):
            items.append({
                "id": ac,
                "scope": scopes.get(ac, "IN_SCOPE"),
                "status": statuses.get(ac, "CONFIRMED"),
                "claim": f"判据{i}",
                "source": f"用户需求{i}",
            })
        if grill == "yes":
            grill_block = "grill: yes\n未决: 无\nrounds:\n  - 问: 边界是什么？\n    用户裁定: 以 SPEC 为准\n"
        else:
            grill_block = f"grill: none\n未决: 无\nreason: {grill_reason}\n"
        surfaces = [self.surface(ac) for ac in acs if scopes.get(ac, "IN_SCOPE") != "OUT_OF_SCOPE"]
        verification = {
            "track": track,
            "created_by": "apt-pde",
            "surfaces": surfaces,
            "delivery_chain": [{
                "type": "walking-skeleton",
                "tickets": ["016.tck01"],
                "exit_criteria": "016.ac01 可观察",
            }],
            "wip_policy": {"new_scope": "next_batch", "verification_debt_only": True},
            "first_de_ticket": "016.tck01",
        }
        body = (
            "# 016 示例 SPEC\n\n"
            "## 需求溯源（grill）\n\n"
            f"{grill_block}\n"
            "## 需求\n\n交付一个可验证的示例。\n\n"
            "## 验收判据\n\n"
            "```yaml\n"
            + yaml.safe_dump({"items": items}, sort_keys=False, allow_unicode=True)
            + "```\n\n"
            "## 验证面\n\n"
            "```yaml\n"
            + yaml.safe_dump({"verification": verification}, sort_keys=False, allow_unicode=True)
            + "```\n"
        )
        self.spec.write_text(body, encoding="utf-8")

    def surface(self, ac="016.ac01"):
        return {
            "spec_ac": ac,
            "surface": "software",
            "command": f"bash tests/check-{ac.split('.')[-1]}.sh",
            "evidence": f"docs/dev/evidence/016.{ac.split('.')[-1]}.md",
            "owner": "apt-de",
            "state": "READY",
        }

    def readiness(self, acs=("016.ac01", "016.ac02")):
        return {
            "created_by": "apt-tm",
            "spec": self.spec.relative_to(self.root).as_posix(),
            "spec_sha256": sha(self.spec),
            "surfaces": [self.surface(ac) for ac in acs],
            "delivery_chain": [{
                "type": "walking-skeleton",
                "tickets": ["016.tck01"],
                "exit_criteria": "016.ac01 可观察",
            }],
            "wip_policy": {"new_scope": "next_batch", "verification_debt_only": True},
            "first_de_ticket": "016.tck01",
        }

    def plan(self, doc=None, readiness=None, devices=False):
        result = {
            "seq": "016",
            "status": "READY",
            "version": "V1",
            "track": "device" if devices else "software",
            "readiness": self.readiness() if readiness is None else readiness,
            "plan": {"cases": []},
        }
        if devices:
            result["device_matrix"] = [{
                "id": "phone-a",
                "model": "demo",
                "os": "android-16",
                "role": "primary",
                "capability_evidence": "docs/dev/evidence/016.ev01-capability/",
            }]
        if doc is not None:
            result.update(doc)
        return result

    def write_plan(self, doc=None):
        self.plan_path.write_text(yaml.safe_dump(doc or self.plan(), sort_keys=False, allow_unicode=True), encoding="utf-8")

    def result(self):
        return run_gate(A14, self.root)

    def test_a14_skip_on_software_track_without_plan(self):
        r = self.result()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("软件轨 SPEC verification 通过", r.stdout)

    def test_a14_device_track_without_plan_fails(self):
        self.write_spec(track="device")
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("device 轨缺 testplan", r.stderr)

    def test_a14_ready_plan_passes(self):
        self.write_plan()
        r = self.result()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("OK A14", r.stdout)

    def test_a14_software_track_does_not_require_device_artifacts(self):
        doc = self.plan()
        self.write_plan(doc)
        r = self.result()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("OK A14", r.stdout)

    def test_a14_software_track_still_requires_per_ac_command(self):
        doc = self.plan()
        doc["readiness"]["surfaces"][0]["command"] = ""
        self.write_plan(doc)
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("surfaces[1] 缺：command", r.stderr)

    def test_a14_unknown_track_fails(self):
        self.write_plan(self.plan({"track": "manual"}))
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("track 必须是 software|device", r.stderr)

    def test_a14_track_mismatch_between_spec_and_testplan_fails(self):
        self.write_spec(track="device")
        self.write_plan(self.plan(devices=True, doc={"track": "software"}))
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("track 与 SPEC verification.track 不一致", r.stderr)

    def test_a14_blocked_plan_fails_even_when_complete(self):
        self.write_plan(self.plan({"status": "BLOCKED"}))
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("未就绪计划不得进入实现线", r.stderr)

    def test_a14_missing_ac_surface_fails(self):
        self.write_spec()
        self.write_plan(self.plan(readiness=self.readiness(("016.ac01",))))
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("漏 SPEC AC 判定面：016.ac02", r.stderr)

    def test_a14_spec_acceptance_criteria_truth_is_enforced(self):
        """SPEC 内嵌判据是唯一真值：确认项 ac02 漏判定面必须红。"""
        self.write_spec(acs=("016.ac01", "016.ac02"))
        self.write_plan(self.plan(readiness=self.readiness(("016.ac01",))))
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("漏 SPEC AC 判定面：016.ac02", r.stderr)

    def test_a14_approved_by_is_forbidden_after_ticket04(self):
        """04 删除 approval 链：PDE 落盘即定稿，任何二次批准字段都红。"""
        doc = self.plan()
        doc["readiness"]["approved_by"] = "apt-dir"
        self.write_plan(doc)
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("approved_by", r.stderr)

    def test_a14_missing_spec_section_fails(self):
        body = self.spec.read_text(encoding="utf-8").replace("## 验收判据\n\n", "## 判据\n\n", 1)
        self.spec.write_text(body, encoding="utf-8")
        self.write_plan()
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("缺 ## 验收判据 yaml 围栏块", r.stderr)

    def test_a14_filename_seq_mismatch_fails(self):
        self.plan_path = self.root / f"docs/test/plan/017.tp01-demo-{TIMESTAMP}-V1.yaml"
        self.write_plan()
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("文件名 seq 与内容 seq", r.stderr)

    def test_a14_duplicate_plan_seq_fails(self):
        dup = self.root / f"docs/test/plan/016.tp02-demo-{TIMESTAMP}-V1.yaml"
        dup.write_text(yaml.safe_dump(self.plan(), sort_keys=False), encoding="utf-8")
        self.write_plan()
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("同一 seq 有多份 testplan", r.stderr)

    def test_a14_out_of_scope_ac_needs_no_surface(self):
        """SPEC 内 scope=OUT_OF_SCOPE 的判据不要求判定面；无 testplan 软件轨照样绿。"""
        self.write_spec(scopes={"016.ac02": "OUT_OF_SCOPE"})
        r = self.result()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_a14_out_of_scope_surface_requires_evidence(self):
        doc = self.plan()
        row = doc["readiness"]["surfaces"][1]
        row["state"] = "OUT-OF-SCOPE"
        self.write_plan(doc)
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("OUT-OF-SCOPE 缺：out_of_scope_evidence", r.stderr)

    def test_a14_readiness_section_is_optional_on_software_track(self):
        """B2a：软件轨判定面唯一来源是 SPEC，testplan 只有 plan 节仍合法。"""
        doc = self.plan()
        doc.pop("readiness")
        self.write_plan(doc)
        r = self.result()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("OK A14", r.stdout)

    def test_a14_readiness_surface_set_must_match_spec(self):
        self.write_plan(self.plan(readiness=self.readiness(("016.ac01",))))
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("readiness AC 集合与 SPEC 不一致", r.stderr)

    def test_a14_missing_plan_section_fails(self):
        doc = self.plan()
        doc.pop("plan")
        self.write_plan(doc)
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("缺 plan 节", r.stderr)

    def test_a14_version_must_match_filename(self):
        self.write_plan(self.plan({"version": "V2"}))
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("文件名版本与内容 version", r.stderr)

    def test_a14_spec_sha256_must_match_embedded_spec(self):
        doc = self.plan()
        doc["readiness"]["spec_sha256"] = "0" * 64
        self.write_plan(doc)
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("spec_sha256 与当前 SPEC 不一致", r.stderr)

    def test_a14_case_missing_keys_fail(self):
        doc = self.plan({"version": "V2"})
        doc["plan"]["cases"] = [{"id": "016.tc01", "seam": "demo", "expected": "pass"}]
        self.write_plan(doc)
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("plan.cases[1] 缺：", r.stderr)

    def test_a14_complete_cases_pass_at_v2(self):
        self.plan_path = self.root / f"docs/test/plan/016.tp01-demo-{TIMESTAMP}-V2.yaml"
        doc = self.plan({"version": "V2"})
        doc["plan"]["cases"] = [{
            "id": "016.tc01",
            "seam": "demo",
            "precondition": "READY plan",
            "steps": ["运行命令"],
            "expected": "通过",
            "evidence": "docs/dev/evidence/016.tc01.md",
            "criterion": "016.ac01",
        }]
        self.write_plan(doc)
        r = self.result()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("OK A14", r.stdout)

    def test_a14_cases_require_version_bump(self):
        doc = self.plan()
        doc["plan"]["cases"] = [{
            "id": "016.tc01",
            "seam": "demo",
            "precondition": "READY plan",
            "steps": ["运行命令"],
            "expected": "通过",
            "evidence": "docs/dev/evidence/016.tc01.md",
            "criterion": "016.ac01",
        }]
        self.write_plan(doc)
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("补用例必须升版到 V2", r.stderr)

    def test_a14_cases_cannot_erase_readiness(self):
        doc = self.plan({"version": "V2"})
        doc.pop("readiness")
        doc["plan"]["cases"] = [{
            "id": "016.tc01",
            "seam": "demo",
            "precondition": "READY plan",
            "steps": ["运行命令"],
            "expected": "通过",
            "evidence": "docs/dev/evidence/016.tc01.md",
            "criterion": "016.ac01",
        }]
        self.write_plan(doc)
        r = self.result()
        self.assertEqual(r.returncode, 1)
        self.assertIn("补用例不得抹掉已批准判定面", r.stderr)

    def test_a14_device_track_requires_device_matrix(self):
        self.write_spec(track="device")
        self.write_plan(self.plan(devices=True, doc={"track": "device"}, readiness=self.readiness(("016.ac01", "016.ac02"))))
        r = self.result()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)


if __name__ == "__main__":
    unittest.main()
