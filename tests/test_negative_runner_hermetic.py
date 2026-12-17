"""run-negative.sh 的样本必须 hermetic：调用方导出的门变量不得改变样本语义。

2026-12-17 回归（盲负控根因）：`bin/apt --full` 会 `export APT_REPO_MODE=1`，而 `_lib.sh`
见值即信任、不再按 repo_scripts 现算；于是 A3 这类「样本自己在 env 片段里把副本改成项目模式」
的负控被压成 SKIP —— 门照样红（别的断言红），但永远打不出声明的 token，计入 blind。
修法：运行器在跑样本前把 APT_REPO_MODE 一并清空。本文件钉住这个行为。
"""

import os
import subprocess
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
RUNNER = REPO / "apt-dir/checks/run-negative.sh"


class NegativeRunnerHermeticTest(unittest.TestCase):
    def test_runner_clears_repo_mode(self):
        body = RUNNER.read_text(encoding="utf-8")
        self.assertIn('APT_REPO_MODE=""', body)

    def test_repo_mode_leak_does_not_blind_samples(self):
        env = os.environ.copy()
        env["APT_REPO_MODE"] = "1"  # 模拟 bin/apt --full 的导出
        res = subprocess.run(
            ["bash", str(RUNNER), "--only", "90-structure.sh"],
            cwd=REPO,
            env=env,
            text=True,
            capture_output=True,
            timeout=300,
        )
        out = res.stdout + res.stderr
        self.assertIn("blind=0", out, out)
        self.assertEqual(res.returncode, 0, out)


if __name__ == "__main__":
    unittest.main()
