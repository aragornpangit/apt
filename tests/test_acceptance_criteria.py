"""A16 PRD 前置 acceptance_criteria 门自证。"""

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import yaml

REPO = Path(__file__).resolve().parents[1]
GATE = REPO / "apt-dir/checks/35-a16-acceptance-criteria.sh"
TS = "251205T1700"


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


class AcceptanceCriteriaGateTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        (self.root / "docs/pd/acceptance").mkdir(parents=True)
        (self.root / "docs/pd/prd").mkdir(parents=True)
        self.acc = self.root / f"docs/pd/acceptance/016.acc-demo-{TS}-V1.yaml"
        self.prd = self.root / "docs/pd/prd/prd016-demo.md"

    def tearDown(self):
        self.tmp.cleanup()

    def write_acc(
        self,
        status="CONFIRMED",
        ids=("016.ac01", "016.ac02"),
        confirmed_at="2026-12-05T17:00:00+08:00",
        path=None,
        seq="016",
        version="V1",
        scope="IN_SCOPE",
    ):
        doc = {
            "seq": seq,
            "status": status,
            "version": version,
            "confirmed_by": "user" if status == "CONFIRMED" else "-",
            "confirmed_at": confirmed_at if status == "CONFIRMED" else "-",
            "source": "user request",
            "items": [
                {
                    "id": ac,
                    "scenario": f"S{i:02d}",
                    "user_outcome": "visible outcome",
                    "steps": ["step"],
                    "pass_condition": "pass",
                    "fail_condition": "fail",
                    "evidence_expectation": "evidence",
                    "scope": scope,
                }
                for i, ac in enumerate(ids, 1)
            ],
        }
        (path or self.acc).write_text(yaml.safe_dump(doc, sort_keys=False), encoding="utf-8")

    def write_prd(self, ids=("016.ac01", "016.ac02"), reference=True):
        ref = f"acceptance_criteria: {self.acc.relative_to(self.root)}\n\n" if reference else ""
        self.prd.write_text(ref + "# PRD\n\n" + "\n".join(ids) + "\n", encoding="utf-8")

    def test_skip_without_prd(self):
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("SKIP", result.stdout + result.stderr)

    def test_prd_without_confirmed_criteria_fails(self):
        self.write_prd()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("没有 CONFIRMED acceptance_criteria", result.stderr)

    def test_confirmed_criteria_and_matching_prd_pass(self):
        self.write_acc()
        self.write_prd()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("OK A16", result.stdout + result.stderr)

    def test_draft_criteria_fails(self):
        self.write_acc(status="DRAFT")
        self.write_prd()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("没有 CONFIRMED acceptance_criteria", result.stderr)

    def test_prd_missing_reference_fails(self):
        self.write_acc()
        self.write_prd(reference=False)
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("缺 acceptance_criteria 引用", result.stderr)

    def test_prd_extra_ac_fails(self):
        self.write_acc(ids=("016.ac01",))
        self.write_prd(ids=("016.ac01", "016.ac02"))
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("出现未确认 AC：016.ac02", result.stderr)

    def test_multiple_confirmed_criteria_for_same_seq_fails(self):
        self.write_acc()
        self.write_acc(path=self.acc.with_name(f"016.acc-demo-{TS}-V2.yaml"))
        self.write_prd()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("有多份 CONFIRMED acceptance_criteria", result.stderr)

    def test_invalid_confirmed_at_fails(self):
        self.write_acc(confirmed_at="yesterday")
        self.write_prd()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("confirmed_at 非法", result.stderr)

    def test_filename_seq_mismatch_fails(self):
        self.write_acc(seq="017")
        self.write_prd()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("文件名 seq=016 与内容 seq=017 不一致", result.stderr)

    def test_empty_version_fails(self):
        self.write_acc(version="")
        self.write_prd()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("缺字段：version", result.stderr)

    def test_invalid_scope_fails(self):
        self.write_acc(scope="IN-SCOPE")
        self.write_prd()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("scope 非法", result.stderr)

    def test_filename_version_must_match_content(self):
        self.write_acc(version="V2")
        self.write_prd()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("文件名 version=V1 与内容 version='V2' 不一致", result.stderr)


if __name__ == "__main__":
    unittest.main()
