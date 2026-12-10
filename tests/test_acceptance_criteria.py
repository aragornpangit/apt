"""A16 AC ↔ SPEC 覆盖门自证（2026-12-10 删除 PRD 后重写）。"""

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
AC_KEY = "acceptance_criteria"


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
        (self.root / "docs/pd/spec").mkdir(parents=True)
        (self.root / "docs/dev/tickets").mkdir(parents=True)
        self.acc = self.root / f"docs/pd/acceptance/016.acc-demo-{TS}-V1.yaml"
        self.spec = self.root / "docs/pd/spec/016.spc-demo-V1.md"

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

    def write_spec(self, ids=("016.ac01", "016.ac02"), reference=True, path=None):
        ref = f"{AC_KEY}: {self.acc.relative_to(self.root)}\n\n" if reference else ""
        (path or self.spec).write_text(ref + "# SPEC\n\n" + "\n".join(ids) + "\n", encoding="utf-8")

    def test_skip_without_spec(self):
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("无 SPEC 产物", result.stdout + result.stderr)

    def test_spec_without_confirmed_criteria_fails(self):
        self.write_spec()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("出现未确认/不存在 AC", result.stderr)

    def test_confirmed_criteria_and_matching_spec_pass(self):
        self.write_acc()
        self.write_spec()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("OK A16", result.stdout + result.stderr)

    def test_draft_criteria_fails(self):
        self.write_acc(status="DRAFT")
        self.write_spec()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("出现未确认/不存在 AC", result.stderr)

    def test_spec_missing_reference_fails(self):
        self.write_acc()
        self.write_spec(reference=False)
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("缺 acceptance_criteria 引用", result.stderr)

    def test_spec_extra_ac_fails(self):
        """SPEC 引用不存在的 AC 必须红（派工新增断言 2）。"""
        self.write_acc(ids=("016.ac01",))
        self.write_spec(ids=("016.ac01", "016.ac02"))
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("出现未确认/不存在 AC：016.ac02", result.stderr)

    def test_spec_missing_confirmed_ac_fails(self):
        """SPEC 未覆盖任一 CONFIRMED AC 必须红（派工新增断言 1）。"""
        self.write_acc()
        self.write_spec(ids=("016.ac01",))
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("漏已确认 AC：016.ac02", result.stderr)

    def test_multiple_confirmed_criteria_for_same_seq_fails(self):
        self.write_acc()
        self.write_acc(path=self.acc.with_name(f"016.acc-demo-{TS}-V2.yaml"))
        self.write_spec()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("有多份 CONFIRMED acceptance_criteria", result.stderr)

    def test_invalid_confirmed_at_fails(self):
        self.write_acc(confirmed_at="yesterday")
        self.write_spec()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("confirmed_at 非法", result.stderr)

    def test_filename_seq_mismatch_fails(self):
        self.write_acc(seq="017")
        self.write_spec()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("文件名 seq=016 与内容 seq=017 不一致", result.stderr)

    def test_empty_version_fails(self):
        self.write_acc(version="")
        self.write_spec()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("缺字段：version", result.stderr)

    def test_invalid_scope_fails(self):
        self.write_acc(scope="IN-SCOPE")
        self.write_spec()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("scope 非法", result.stderr)

    def test_filename_version_must_match_content(self):
        self.write_acc(version="V2")
        self.write_spec()
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("文件名 version=V1 与内容 version='V2' 不一致", result.stderr)

    def test_ticket_references_unknown_ac_fails(self):
        """ticket 引用不存在的 AC 必须红（A16 新语义 ③）。"""
        self.write_acc()
        self.write_spec()
        (self.root / "docs/dev/tickets/016.tck01-demo-251205T1700-V1.md").write_text(
            "状态：REVIEW\n判据：016.ac01 016.ac99\n", encoding="utf-8"
        )
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("引用不存在的 AC：016.ac99", result.stderr)


if __name__ == "__main__":
    unittest.main()
