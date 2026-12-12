"""A13 验收处置表门自证：正控 + 负控 + SKIP。

为什么要测：处置表是本仓新增的签收清单；如果门只认「有文件」而不认状态/必填项，
「把 DEFERRED 写成 PASS」或「删掉 owner/due」就会静默通过。
"""

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
GATE = REPO / "apt-dir/checks/32-a13-disposition.sh"
HEADER = "criterion\tstatus\tevidence\towner\tdue\trisk\tnote\n"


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


class DispositionGateTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        (self.root / "docs/handoff").mkdir(parents=True)
        self.path = self.root / "docs/handoff/001-disposition-251205T1710-V1.tsv"

    def tearDown(self):
        self.tmp.cleanup()

    def write_rows(self, *rows: str):
        self.path.write_text(HEADER + "".join(r + "\n" for r in rows), encoding="utf-8")

    def test_skip_when_no_disposition_file(self):
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("SKIP", result.stdout + result.stderr)

    def test_valid_table_passes(self):
        self.write_rows(
            "001.ac01\tPASS\tdocs/evidence.md\t-\t-\t-\tok",
            "001.ac02\tDEFERRED\t-\tdm\t2026-12-06\trisk accepted\ttrack",
        )
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("OK A13", result.stdout + result.stderr)

    def test_bad_status_fails(self):
        self.write_rows("001.ac01\tNOT-A-STATUS\tx\tdm\t2026-12-06\t-\t")
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("状态非法", result.stderr)

    def test_deferred_requires_owner_due_risk(self):
        self.write_rows("001.ac02\tDEFERRED\tx\t-\t-\t-\t")
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("DEFERRED 缺 owner,due,risk", result.stderr)

    def test_pass_requires_evidence(self):
        self.write_rows("001.ac03\tPASS\t-\t-\t-\t-\t")
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("PASS 缺 evidence", result.stderr)

    def test_duplicate_criterion_fails(self):
        self.write_rows(
            "001.ac01\tPASS\tdocs/e.md\t-\t-\t-\t",
            "001.ac01\tPASS\tdocs/e.md\t-\t-\t-\t",
        )
        result = run_gate(self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("criterion 重复", result.stderr)


if __name__ == "__main__":
    unittest.main()
