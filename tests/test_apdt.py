import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
CHECK = REPO / "apdt-dir/scripts/check-apdt.sh"
INSTALL = REPO / "apdt-dir/scripts/install-skills.sh"
SEND = REPO / "apdt-dir/scripts/send-msg.sh"
GATE = REPO / "apdt-dir/scripts/review-gate.sh"
WORKTREE = REPO / "apdt-dir/scripts/worktree.sh"
INIT = REPO / "apdt-dir/scripts/init-project.sh"


def run(*args, cwd=REPO, env=None):
    merged = os.environ.copy()
    if env:
        merged.update(env)
    return subprocess.run(
        [str(a) for a in args],
        cwd=cwd,
        env=merged,
        text=True,
        capture_output=True,
        timeout=120,
    )


class ApdtRegressionTests(unittest.TestCase):
    def assert_pass(self, result):
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(result.stdout.strip().splitlines()[-1], "ALL_PASS")

    def install(self, target, copy=False):
        # 产物目录由 init-project.sh 显式建立；技能安装只负责技能与检查。
        init = run("bash", INIT, target, "--no-check")
        self.assertEqual(init.returncode, 0, init.stdout + init.stderr)
        args = ["bash", INSTALL, target, "--harness", "codebuddy"]
        if copy:
            args.append("--copy")
        result = run(*args)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("ALL_PASS", result.stdout.splitlines())
        return target / ".codebuddy/skills"

    def installed_check(self, target, skills):
        return run(
            "bash",
            target / "apdt-dir/scripts/check-apdt.sh",
            target,
            env={"APDT_SKILLS_DIR": str(skills)},
        )

    def test_repository_check_is_quiet(self):
        result = run("bash", CHECK, REPO, env={"APDT_SKILLS_DIR": str(REPO)})
        self.assert_pass(result)
        self.assertEqual(result.stdout.strip(), "ALL_PASS")
        self.assertEqual(result.stderr, "")

    def test_verbose_check_shows_ok_details(self):
        result = run(
            "bash", CHECK, "--verbose", REPO, env={"APDT_SKILLS_DIR": str(REPO)}
        )
        self.assert_pass(result)
        self.assertIn("OK ", result.stdout)
        self.assertGreater(len(result.stdout.splitlines()), 10)

    def test_skill_entries_are_small_and_have_no_forced_startup(self):
        # 角色清单从契约读，不 glob 磁盘：磁盘上未登记的 WIP 技能目录（如尚未纳入契约的
        # 新角色）会把这个断言变成“谁先建目录谁弄红 CI”，而登记与否由契约 A2 管。
        import yaml
        declared = yaml.safe_load(
            (REPO / "apdt-dir/apdt_contract.yaml").read_text()
        )["skills"]
        entries = sorted(REPO / role / "SKILL.md" for role in declared)
        self.assertEqual(len(entries), len(declared))
        self.assertLessEqual(sum(len(p.read_text().splitlines()) for p in entries), 260)
        self.assertLessEqual(len((REPO / "apdt-dir/SKILL.md").read_text().splitlines()), 32)
        for path in entries:
            text = path.read_text()
            self.assertNotIn("每次加载先做", text)
            self.assertIn("harness-detect.sh", text)
            self.assertIn("runtime-detect.sh", text)
            self.assertNotRegex(text, r"bash\s+\S*init-project\.sh")
            # B 增强版：每个角色自带必用技能要求、降级标记与分平台调用引用
            self.assertIn("[SKILL_UNAVAILABLE]", text)
            self.assertIn("07b-dispatch.md", text)

    def test_role_skills_from_contract_are_declared_in_each_skill(self):
        # 与 check-apdt.sh A6f 同源：从契约读映射，不在测试里另写一份角色表
        import yaml
        contract = yaml.safe_load((REPO / "apdt-dir/apdt_contract.yaml").read_text())
        role_skills = contract["third_party_skills"]["role_skills"]
        for role, names in role_skills.items():
            text = (REPO / role / "SKILL.md").read_text()
            for name in names:
                self.assertIn(name, text, f"{role}/SKILL.md 缺必用技能 {name}")

    def test_link_install_needs_no_fixed_project_directories(self):
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "generic-project"
            raw = run("bash", INSTALL, target, "--harness", "codebuddy")
            self.assertEqual(raw.returncode, 0, raw.stdout + raw.stderr)
            self.assertFalse((target / "docs/pd").exists())
            skills = target / ".codebuddy/skills"
            self.assertFalse((target / "docs/pd").exists())
            self.assertFalse((target / "inbox").exists())
            self.assertFalse((target / "apdt-dir/CHANGELOG.md").exists())
            # link 模式下 apdt-dir 也是整目录软链（与其余角色一致）：hermes 的 skills_guard 把
            # 「真实目录 + 指向目录外的软链」判 symlink_escape 并隔离整个技能。
            self.assertTrue((skills / "apdt-dir").is_symlink())
            result = self.installed_check(target, skills)
            self.assert_pass(result)
            self.assertEqual(result.stdout.strip(), "ALL_PASS")

    def test_copy_install_is_self_contained(self):
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "copy-project"
            raw = run("bash", INSTALL, target, "--harness", "codebuddy", "--copy")
            self.assertEqual(raw.returncode, 0, raw.stdout + raw.stderr)
            skills = target / ".codebuddy/skills"
            self.assertFalse((target / "apdt-dir/CHANGELOG.md").exists())
            # copy 模式仍按 CORE_ITEMS 裁剪：技能落点里也不带维护件
            self.assertFalse((skills / "apdt-dir/CHANGELOG.md").exists())
            result = self.installed_check(target, skills)
            self.assert_pass(result)
            self.assertEqual(result.stdout.strip(), "ALL_PASS")

    def test_vendored_skills_align_contract_disk_and_installer(self):
        """仓内 vendored 第三方技能必须三处对齐：契约 ∈ 磁盘 ∈ 安装器。

        典型失效（本次新增的反向锁）：`apdt-ae` 正文引用
        `../reverse-engineer-anything/SKILL.md` 作为 `rea` 不可用时的直读回退，
        但目标项目根本没铺这个目录 —— 引用悬空、AE 静默降级，且机检不会报错（A2 只遍历角色）。
        """
        import yaml
        contract = yaml.safe_load(
            (REPO / "apdt-dir/apdt_contract.yaml").read_text(encoding="utf-8")
        )
        vendored = (contract.get("third_party_skills") or {}).get("vendored") or []
        self.assertTrue(vendored, "契约 third_party_skills.vendored 为空")
        installer = (REPO / "apdt-dir/scripts/install-skills.sh").read_text(encoding="utf-8")
        self.assertIn("VENDORED", installer)
        for item in vendored:
            name = item["name"]
            rel = item.get("path") or name
            src = REPO / rel
            self.assertTrue((src / "SKILL.md").is_file(), rel)
            text = (src / "SKILL.md").read_text(encoding="utf-8")
            front = re.match(r"\A---\s*\n(.*?)\n---", text, re.S)
            self.assertIsNotNone(front, "%s 缺 frontmatter" % rel)
            names = [l.strip() for l in front.group(1).splitlines() if l.strip().startswith("name:")]
            self.assertEqual(names, ["name: %s" % name], "目录名与 frontmatter name 不一致")
            self.assertTrue(list((src / "references").glob("*.md")), "%s 缺 references/*.md" % rel)
            self.assertTrue((src / "LICENSE").is_file(), "%s 缺 LICENSE" % rel)
            for role in item.get("used_by") or []:
                self.assertIn(role, contract["skills"])
                self.assertIn(
                    "../%s/SKILL.md" % rel,
                    (REPO / role / "SKILL.md").read_text(encoding="utf-8"),
                    "%s 未给出可解析的仓内路径" % role,
                )
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "vendored-project"
            raw = run("bash", INSTALL, target, "--harness", "codebuddy")
            self.assertEqual(raw.returncode, 0, raw.stdout + raw.stderr)
            skills = target / ".codebuddy/skills"
            rel = vendored[0].get("path") or vendored[0]["name"]
            self.assertTrue((skills / rel / "SKILL.md").is_file(), "%s 未随安装铺到目标" % rel)
            # 角色正文里的相对引用必须在落点解析成功（与 A7 同口径）
            for role in vendored[0].get("used_by") or []:
                self.assertTrue((skills / role / ".." / rel / "SKILL.md").resolve().is_file())

    def test_broken_relative_link_fails_from_source_directory(self):
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "broken-link-project"
            raw = run("bash", INSTALL, target, "--harness", "codebuddy")
            self.assertEqual(raw.returncode, 0, raw.stdout + raw.stderr)
            skills = target / ".codebuddy/skills"
            (target / "docs").mkdir()
            (target / "docs/broken.md").write_text(
                "[missing](../definitely-not-present.md)\n", encoding="utf-8"
            )
            result = self.installed_check(target, skills)
            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("断链", result.stderr)
            self.assertIn("definitely-not-present.md", result.stderr)
            self.assertEqual(result.stdout.strip(), "HAS_FAIL")

    def test_message_sequence_padding_and_growth(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            body = root / "body.md"
            body.write_text("test\n", encoding="utf-8")
            box = root / "inbox/apdt-dir"
            box.mkdir(parents=True)
            for current, expected in ((9, "010"), (99, "100"), (999, "1000")):
                with self.subTest(current=current):
                    (box / ".seq").write_text(f"{current}\n", encoding="utf-8")
                    result = run(
                        "bash",
                        SEND,
                        "apdt-dir",
                        "apdt-dir-helper",
                        "sequence-test",
                        body,
                        cwd=root,
                        env={"APDT_HERDR_SOCKET_PATH": str(root / "no-herdr.sock")},
                    )
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertTrue(result.stdout.strip().startswith(expected + "-"))
                    self.assertEqual((box / ".seq").read_text().strip(), str(int(expected)))

    def test_message_direction_allows_dir_to_tm(self):
        """测试线挂 DIR：DIR→TM 合法；DM/TM 横向直连仍拒绝。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            body = root / "body.md"
            body.write_text("test\n", encoding="utf-8")
            ok = run("bash", SEND, "apdt-tm", "apdt-dir", "dispatch", body, "--check-dir", cwd=root)
            self.assertEqual(ok.returncode, 0, ok.stdout + ok.stderr)
            self.assertEqual(ok.stdout.strip(), "OK")
            bad = run("bash", SEND, "apdt-tm", "apdt-dm", "cross", body, "--check-dir", cwd=root)
            self.assertEqual(bad.returncode, 2, bad.stdout + bad.stderr)

    def _runtime_detect(self, env):
        return subprocess.run(
            ["bash", str(REPO / "apdt-dir/scripts/runtime-detect.sh")],
            cwd=REPO,
            env=env,
            text=True,
            capture_output=True,
            timeout=30,
        )

    def test_harness_and_platform_are_separate_axes(self):
        matrix = REPO / "apdt-dir/scripts/harness-matrix.sh"
        listed = run("bash", matrix, "list")
        self.assertEqual(listed.returncode, 0, listed.stderr)
        names = set(listed.stdout.split())
        self.assertEqual(names, {"pi", "codebuddy", "claude", "codex", "hermes", "opencode"})
        self.assertFalse({"herdr", "orca"} & names)

        platforms = run("bash", matrix, "platform-list")
        self.assertEqual(platforms.returncode, 0, platforms.stderr)
        kinds = dict(
            line.split("\t")
            for line in platforms.stdout.strip().splitlines()
            if "\t" in line
        )
        self.assertEqual(kinds.get("runtimes/herdr"), "pane-runtime")
        self.assertEqual(kinds.get("ades/orca"), "ade")

        got = run("bash", matrix, "get", "runtimes.herdr", "kind")
        self.assertEqual(got.returncode, 0, got.stderr)
        self.assertEqual(got.stdout.strip(), "pane-runtime")

        detected = run(
            "bash",
            REPO / "apdt-dir/scripts/harness-detect.sh",
            env={"APDT_HARNESS": "hermes"},
        )
        self.assertEqual(detected.returncode, 0, detected.stderr)
        self.assertEqual(detected.stdout.strip(), "hermes")

    def test_runtime_detect_is_fail_closed(self):
        base = {"PATH": os.environ.get("PATH", ""), "HOME": "/tmp"}
        cases = [
            ({"HERDR_PANE_ID": "1-1"}, "herdr", 0),
            ({"ORCA_TERMINAL_HANDLE": "t-1"}, "orca", 0),
            ({}, "none", 0),
            ({"HERDR_PANE_ID": "1-1", "ORCA_TERMINAL_HANDLE": "t-1"}, "unknown", 1),
            ({"APDT_PLATFORM": "bogus"}, "", 2),
        ]
        for extra, want, rc in cases:
            with self.subTest(extra=extra):
                result = self._runtime_detect({**base, **extra})
                self.assertEqual(result.returncode, rc, result.stdout + result.stderr)
                self.assertEqual(result.stdout.strip(), want)

    def test_reviewer_has_local_style_baselines(self):
        """规范基线必须离线可读、带来源与许可证；评审不再联网检索规范。"""
        refs = REPO / "apdt-reviewer/references"
        for name in ("python", "java", "javascript", "typescript", "cpp"):
            with self.subTest(lang=name):
                f = refs / f"{name}.md"
                self.assertTrue(f.is_file(), f"缺基线 {f}")
                self.assertGreater(f.stat().st_size, 8000, f"基线过小：{f}")
                head = f.read_text(encoding="utf-8")[:1200]
                self.assertIn("来源: http", head)
                self.assertRegex(head, r"获取日期: \d{4}-\d{2}-\d{2}")
                self.assertIn("许可证:", head)
        self.assertTrue((refs / "CHECKLIST.md").is_file())
        reviewer = (REPO / "apdt-reviewer/SKILL.md").read_text(encoding="utf-8")
        self.assertIn("review-gate.sh", reviewer)
        self.assertIn("references/", reviewer)
        self.assertNotIn("联网核对编码规范", reviewer)

    def test_review_gate_blocks_lint_failure(self):
        """静态门是真实退出码：lint 失败必须判 FAIL，修好后必须判 PASS。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "a.py").write_text("x=1\n", encoding="utf-8")
            bindir = root / "bin"
            bindir.mkdir()
            for name, body in (("mypy", "exit 0"), ("pytest", "exit 0"),
                               ("ruff", "echo 'E501 line too long'; exit 1")):
                p = bindir / name
                p.write_text(f"#!/bin/sh\n{body}\n", encoding="utf-8")
                p.chmod(0o755)
            env = {"PATH": f"{bindir}:{os.environ.get('PATH', '')}"}
            bad = run("bash", GATE, "--root", root, env=env)
            self.assertEqual(bad.returncode, 1, bad.stdout + bad.stderr)
            self.assertIn("FAIL lint", bad.stdout)
            self.assertIn("GATE FAIL", bad.stdout)

            (bindir / "ruff").write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            good = run("bash", GATE, "--root", root, env=env)
            self.assertEqual(good.returncode, 0, good.stdout + good.stderr)
            self.assertIn("GATE PASS", good.stdout)

    def test_review_gate_override_runs_without_installed_default_tool(self):
        """--cmd 是项目自定义命令，不能被“默认工具未安装”提前吞成 SKIP。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "a.py").write_text("x=1\n", encoding="utf-8")
            bad = run("bash", GATE, "--root", root, "--cmd", "lint=false",
                      "--cmd", "test=true")
            self.assertEqual(bad.returncode, 1, bad.stdout + bad.stderr)
            self.assertRegex(bad.stdout, r"FAIL lint\s+false")
            self.assertIn("GATE FAIL", bad.stdout)

            good = run("bash", GATE, "--root", root, "--cmd", "lint=true",
                       "--cmd", "test=true")
            self.assertEqual(good.returncode, 0, good.stdout + good.stderr)
            self.assertRegex(good.stdout, r"PASS lint\s+true")
            self.assertIn("GATE PASS", good.stdout)

    def test_init_project_creates_research_and_product_dirs(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "project"
            result = run("bash", INIT, root, "--no-check")
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            for rel in ("docs/analyst", "docs/pd/prd", "docs/pd/spec",
                        "docs/dev/tickets", "docs/handoff"):
                self.assertTrue((root / rel).is_dir(), rel)
            self.assertFalse((root / "research").exists())
            ignored = (root / ".gitignore").read_text(encoding="utf-8").splitlines()
            for rel in (".codebuddy/", ".agents/skills/", ".claude/skills/"):
                self.assertIn(rel, ignored)

    # ---- 2026-11-17 新增：审计发现项的回归锁 ----

    def test_every_script_on_disk_is_registered_in_contract(self):
        """磁盘上的每个脚本都必须登记进契约分层 —— 漂移会让 check-apdt.sh 自身变红。

        这条是「契约与磁盘不许漂移」的硬锁：新增脚本忘了登记 ⇒ 直接失败，
        而不是像 2026-11-17 那样让漂移进 master、把 7 个回归测试带红。
        """
        import yaml
        contract = yaml.safe_load(
            (REPO / "apdt-dir/apdt_contract.yaml").read_text(encoding="utf-8")
        )
        registered = set(contract.get("core_scripts") or [])
        registered |= set(contract.get("optional_scripts") or [])
        on_disk = {p.name for p in (REPO / "apdt-dir/scripts").glob("*.sh")}
        self.assertEqual(
            on_disk - registered, set(),
            "未登记进契约的脚本：%s" % sorted(on_disk - registered),
        )

    def test_gate_reports_inconclusive_when_nothing_actually_ran(self):
        """工具全缺 ⇒ 静态门必须报 INCONCLUSIVE（退出码 4），不得给空门 PASS。

        审计发现：此前三段全 SKIP 却输出 GATE PASS，等于「没跑过」被当成「跑过了」。
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "a.py").write_text("x=1\n", encoding="utf-8")
            # 干净的 PATH：确保 mypy/ruff/pytest 都找不到（未安装或被 PATH 屏蔽）。
            env = {"PATH": "/usr/bin:/bin"}
            result = run("bash", GATE, "--root", root, env=env)
            self.assertEqual(result.returncode, 4, result.stdout + result.stderr)
            self.assertIn("GATE INCONCLUSIVE", result.stdout)
            self.assertNotIn("GATE PASS", result.stdout)

    def test_gate_strict_turns_skip_into_failure(self):
        """--strict：SKIP（该跑却没跑成）算失败 —— 缺证据不能当通过。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "a.py").write_text("x=1\n", encoding="utf-8")
            env = {"PATH": "/usr/bin:/bin"}
            result = run("bash", GATE, "--root", root, "--strict", env=env)
            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("GATE FAIL", result.stdout)

    def test_gate_probe_and_execution_use_same_interpreter(self):
        """探测与执行必须一致：`pytest` 二进制存在但 python3 无该模块时不得假 FAIL。

        审计发现：原先探测 `pytest` 二进制、执行 `python3 -m pytest` ——
        二者指向不同解释器时会报 "No module named pytest" 假失败。
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "a.py").write_text("x=1\n", encoding="utf-8")
            bindir = root / "bin"
            bindir.mkdir()
            # 伪造一个 pytest 二进制，但它不是当前 python3 的模块 —— 正是原先假 FAIL 的场景。
            (bindir / "pytest").write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            (bindir / "pytest").chmod(0o755)
            env = {"PATH": f"{bindir}:/usr/bin:/bin"}
            result = run("bash", GATE, "--root", root, env=env)
            self.assertNotIn("No module named pytest", result.stdout + result.stderr)
            self.assertNotIn("FAIL test", result.stdout)

    def test_gate_finds_baseline_in_copy_install_from_worktree_root(self):
        """copy 模式安装 + worktree 根 ⇒ 基线必须被找到（曾静默 SKIP 掉 ⇒ 空门给绿）。

        基线目录在 <install-root>/.codebuddy/skills/apdt-reviewer/references，
        而评审的 --root 指向 worktree（不含技能目录）—— 两者不一致。
        """
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "copy-proj"
            raw = run("bash", INSTALL, target, "--harness", "codebuddy", "--copy")
            self.assertEqual(raw.returncode, 0, raw.stdout + raw.stderr)
            run("git", "init", "-q", ".", cwd=target)
            run("git", "-c", "user.email=t@t", "-c", "user.name=t",
                "commit", "--allow-empty", "-q", "-m", "init", cwd=target)
            added = run("bash", WORKTREE, "add", "089.01", "--root", target)
            self.assertEqual(added.returncode, 0, added.stdout + added.stderr)
            wt = target / ".worktrees/089.01"
            (wt / "a.py").write_text("x=1\n", encoding="utf-8")
            result = run("bash", target / "apdt-dir/scripts/review-gate.sh",
                         "--root", wt)
            self.assertIn("PASS baseline", result.stdout,
                          "基线未找到：" + result.stdout + result.stderr)

    def test_apdt_paths_resolves_scripts_dir_inside_worktree(self):
        """worktree 内必须能解析出 apdt 脚本目录（相对路径 apdt-dir/ 在此必然失效）。

        审计发现：所有角色 SKILL.md 让子代理跑相对路径 `apdt-dir/scripts/*.sh`，
        而 DE 的工作目录是独立 checkout，里面没有 apdt-dir/ ⇒ 开工第一条命令就失败。
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            run("git", "init", "-q", ".", cwd=root)
            run("git", "-c", "user.email=t@t", "-c", "user.name=t",
                "commit", "--allow-empty", "-q", "-m", "init", cwd=root)
            added = run("bash", WORKTREE, "add", "089.01", "--root", root)
            self.assertEqual(added.returncode, 0, added.stdout + added.stderr)
            # worktree.sh 必须把脚本目录的绝对路径交给派发者。
            self.assertIn("APDT_SCRIPTS=", added.stdout)
            wt = root / ".worktrees/089.01"
            paths = run("bash", REPO / "apdt-dir/scripts/apdt-paths.sh", cwd=wt)
            self.assertEqual(paths.returncode, 0, paths.stdout + paths.stderr)
            self.assertIn("APDT_SCRIPTS=", paths.stdout)
            scripts = next(l.split("=", 1)[1] for l in paths.stdout.splitlines()
                           if l.startswith("APDT_SCRIPTS="))
            self.assertTrue(Path(scripts).is_dir(), scripts)
            # 从 worktree 里用解析出的绝对路径必须真的能跑起两轴探测。
            for probe in ("harness-detect.sh", "runtime-detect.sh"):
                r = run("bash", str(Path(scripts) / probe), cwd=wt)
                self.assertIn(r.returncode, (0, 1), r.stdout + r.stderr)

    def test_role_skills_do_not_use_unresolvable_relative_script_path(self):
        """worktree 内的角色不得再用裸相对路径调脚本 —— 那必然失效。

        审计发现：所有角色 SKILL.md 让子代理跑相对路径 `apdt-dir/scripts/*.sh`，
        而 DE 的工作目录是独立 checkout，里面没有 apdt-dir/ ⇒ 开工第一条命令就失败。

        判据只针对**在 worktree 内工作**的角色（de / reviewer）：它们的 CWD 不含 apdt-dir/。
        apdt-dm / apdt-dir 等在项目根工作的角色，相对路径可用，不在此断言范围内。
        """
        worktree_roles = ("apdt-de", "apdt-reviewer")
        for role in worktree_roles:
            path = REPO / role / "SKILL.md"
            text = path.read_text(encoding="utf-8")
            self.assertNotRegex(
                text, r"bash\s+apdt-dir/scripts/",
                "%s 仍用裸相对路径调脚本" % path,
            )
        # 所有角色都必须说明绝对路径从哪来。
        for path in sorted(REPO.glob("apdt-*/SKILL.md")):
            text = path.read_text(encoding="utf-8")
            self.assertIn("APDT_SCRIPTS", text, "%s 未说明绝对路径来源" % path)

    def test_a6f_requires_declaration_not_mention(self):
        """A6f 必须按「必用声明行」判定，不能被任意提及（含否定句）顶替。

        审计发现：原先 `name not in text` 是裸子串匹配 —— 写「本角色不需要
        code-review」照样 PASS；且 `rea` 会被 `research` 顺带满足。
        """
        import re
        import yaml
        contract = yaml.safe_load(
            (REPO / "apdt-dir/apdt_contract.yaml").read_text(encoding="utf-8")
        )
        role_skills = contract["third_party_skills"]["role_skills"]
        source = REPO / "apdt-de/SKILL.md"
        backup = source.read_text(encoding="utf-8")
        # 把必用声明里的 implement / code-review 去掉（保留别处提及）。
        stripped = backup.replace(
            "- 必用 `tdd` / `implement` / `code-review`",
            "- 必用 `tdd`",
        ).replace(
            "`implement` 与 `grill-*` 转发的 `tdd` / `code-review` / `grilling` 须一并可用",
            "转发链随角色约定",
        )
        self.assertNotEqual(stripped, backup, "测试前提不成立：声明行未匹配")
        # 不修改工作树里的受跟踪文件：在临时技能目录里放一份被改坏的 apdt-de，
        # 其余角色用软链。并发跑测试时不会互相看到中间态，也不会因中断留下半成品。
        with tempfile.TemporaryDirectory() as tmp:
            skills = Path(tmp) / "skills"
            skills.mkdir()
            for role_dir in REPO.glob("apdt-*"):
                if not role_dir.is_dir() or role_dir.name == "apdt-de":
                    continue
                (skills / role_dir.name).symlink_to(
                    role_dir, target_is_directory=True
                )
            de = skills / "apdt-de"
            de.mkdir()
            (de / "SKILL.md").write_text(stripped, encoding="utf-8")
            result = run("bash", CHECK, REPO, env={"APDT_SKILLS_DIR": str(skills)})
            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("必用声明行缺", result.stderr)
        # 工作树从未被改写；原仓检查必须保持绿灯
        again = run("bash", CHECK, REPO, env={"APDT_SKILLS_DIR": str(REPO)})
        self.assertEqual(again.returncode, 0, again.stdout + again.stderr)

    def test_a6i_does_not_rely_on_fixed_chinese_sentences(self):
        """A6i 的断言不得用固定中文句子 —— 换个说法就假 FAIL 是坏门禁。

        判据：
        ① 契约里声明了 flow_keywords（职责关键词集合）与 artifact_owners（产物唯一写者）；
        ② 机检脚本的**可执行代码**里不再有旧的整句断言（注释里提及「原先用过什么」
            是允许的 —— 那是在解释改动，不是在断言）。
        """
        import yaml
        contract = yaml.safe_load(
            (REPO / "apdt-dir/apdt_contract.yaml").read_text(encoding="utf-8")
        )
        flow = contract["workflow_contract"]
        self.assertIn("flow_keywords", flow)
        self.assertIn("artifact_owners", flow)
        self.assertTrue(flow["artifact_owners"], "artifact_owners 不得为空")
        # 剥掉注释行与行内注释后再查「是否仍在断言这些整句」。
        code_lines = []
        for line in (REPO / "apdt-dir/scripts/check-apdt.sh").read_text(
            encoding="utf-8"
        ).splitlines():
            stripped = line.strip()
            if stripped.startswith("#"):
                continue
            code_lines.append(line.split("  #")[0])
        code = "\n".join(code_lines)
        for phrase in ("不撰写最终调研报告", "起草 PRD", "已批准的 PRD",
                       "DE 不自建 worktree"):
            self.assertNotIn(
                phrase, code,
                "A6i 仍在用固定中文句子做断言：%s" % phrase,
            )
        # 关键词集合必须真的被用到（否则等于把断言删了）。
        self.assertIn("flow_keywords", code)
        self.assertIn("artifact_owners", code)

    def test_harness_auto_mode_requires_explicit_authorization(self):
        """自动档必须显式登记授权与范围 —— 不能把危险档默认成合规项。

        审计发现：机检原先硬性要求每条 start_cmd 都带自动档参数，
        而 team/11-security.md 说自动档以用户授权为前提 —— 两者自相矛盾且无人校验。
        """
        import yaml
        contract = yaml.safe_load(
            (REPO / "apdt-dir/apdt_contract.yaml").read_text(encoding="utf-8")
        )
        auth = contract.get("harness_authorizations") or {}
        matrix = yaml.safe_load(
            (REPO / "apdt-dir/harness_matrix.yaml").read_text(encoding="utf-8")
        )
        for name, spec in (matrix.get("harnesses") or {}).items():
            cmd = spec.get("start_cmd") or ""
            auto = bool(re.search(
                r"(^|[ ;])(--dangerously-skip-permissions|"
                r"--dangerously-bypass-approvals-and-sandbox|--yolo|--auto|"
                r"--approve|--permission-mode[ =]auto)( |;|$)", cmd))
            entry = auth.get(name) or {}
            self.assertTrue(
                entry.get("auto_mode_authorized") is True,
                "%s 用自动档但未登记 auto_mode_authorized" % name,
            )
            self.assertTrue(
                (entry.get("scope") or "").strip(),
                "%s 未登记授权范围 scope" % name,
            )

    def test_ci_runs_structure_check_and_tests(self):
        """必须有 CI 强制跑自检与回归测试 —— 否则契约漂移会再次进 master。

        审计发现：仓库把 check-apdt.sh + unittest 当作质量体系，却没有任何 CI 强制，
        于是「4 个脚本未登记」这类漂移直接进了 master。
        """
        ci = REPO / ".gitlab-ci.yml"
        self.assertTrue(ci.is_file(), "缺 .gitlab-ci.yml")
        text = ci.read_text(encoding="utf-8")
        self.assertIn("check-apdt.sh", text)
        self.assertIn("unittest discover", text)

    def test_pre_commit_ip_regex_has_word_boundary(self):
        """内网地址正则必须带词边界 —— 否则 1.10.1.2 这类普通内容被误拦。"""
        hook = (REPO / "apdt-dir/hooks/pre-commit").read_text(encoding="utf-8")
        self.assertIn("IP_RE", hook)
        self.assertIn("[^0-9.]", hook)

    def test_research_to_spec_workflow_contract(self):
        import yaml
        contract = yaml.safe_load(
            (REPO / "apdt-dir/apdt_contract.yaml").read_text()
        )
        flow = contract["workflow_contract"]
        self.assertEqual(flow["research_dir"], "docs/analyst")
        self.assertEqual(flow["research_report_heading"], "Proposal")
        self.assertEqual(flow["spec_owner"], "apdt-pde")
        self.assertEqual(flow["spec_approver"], "apdt-dir")
        self.assertEqual(flow["worktree_creator"], "apdt-dm")
        self.assertTrue(flow["hardware_exit_required_after_test"])

        am = (REPO / "apdt-am/SKILL.md").read_text()
        self.assertIn("docs/analyst/", am)
        self.assertIn("Proposal", am)
        self.assertIn("apdt-ae", am)
        # 调研渠道（2026-11-18）：渠道清单是契约数据，AM 正文必须逐 channel 覆盖（分配职责）。
        chans = flow.get("research_channels") or []
        self.assertGreaterEqual(len(chans), 6, "调研渠道清单过少")
        self.assertTrue(flow.get("research_channels_required"))
        for ch in chans:
            self.assertIn(ch["token"], am, f"AM 缺渠道 {ch['name']}")
            self.assertIn(ch["grade"], {"primary", "secondary", "lead", "index"})
        # 执行职责归 AE：AM 拆任务，AE 逐渠道扫描并留痕后回报 AM。
        ae = (REPO / "apdt-ae/SKILL.md").read_text()
        self.assertIn("渠道", ae)
        self.assertIn("留痕", ae)
        self.assertIn("AM", ae)
        for tier in flow["flow_keywords"]["reuse_tiers"]:
            self.assertIn(tier, am, f"AM 缺可复用分档 {tier}")
        self.assertIn("脱敏", am)
        for role, phrase in (
            ("apdt-dir", "亲自起草 PRD"),
            ("apdt-pde", "已批准的 PRD"),
            ("apdt-dm", "DE 不自建 worktree"),
            ("apdt-dm", "gitlab"),
            ("apdt-de", "测试结束"),
            ("apdt-reviewer", "不得判 PASS"),
        ):
            self.assertIn(phrase, (REPO / role / "SKILL.md").read_text())
        self.assertIn(
            "测试结束必须退出",
            (REPO / "apdt-dir/team/07-discipline.md").read_text(),
        )

    def test_test_line_is_registered_across_contract_and_installers(self):
        """测试线（apdt-tm / apdt-te）必须是登记过的角色，不能只是目录里躺着的草稿。"""
        import yaml
        contract = yaml.safe_load((REPO / "apdt-dir/apdt_contract.yaml").read_text())
        for role in ("apdt-tm", "apdt-te"):
            self.assertIn(role, contract["skills"])
            self.assertIn(f"{role}/SKILL.md", contract["version_sources"])
            self.assertIn(role, contract["skill_budgets"])
            self.assertIn(role, contract["third_party_skills"]["role_skills"])
            text = (REPO / role / "SKILL.md").read_text()
            self.assertLessEqual(len(text.encode()), contract["skill_budgets"][role], role)
            self.assertIn("不判 PASS", text)
        install = (REPO / "apdt-dir/scripts/install-skills.sh").read_text()
        self.assertIn("apdt-tm apdt-te", install)

        # TM 要派多个 TE、跨 T1/T2 持续协调：必须是 pane，不能是 subagent。
        self.assertEqual(contract["skills"]["apdt-tm"]["kind"], "pane")
        self.assertTrue(contract["skills"]["apdt-tm"]["pane"])
        self.assertEqual(contract["skills"]["apdt-te"]["kind"], "agent")
        self.assertFalse((REPO / "apdt-dir/harness/pi-agents/apdt-tm.md").exists())

        tc = contract["workflow_contract"]["test_contract"]
        self.assertEqual(tc["design_owner"], "apdt-tm")
        self.assertEqual(tc["exec_owner"], "apdt-te")
        self.assertEqual(tc["line_dispatcher"], "apdt-dir")
        self.assertEqual(tc["te_dispatcher"], "apdt-tm")
        self.assertEqual(tc["default_tier"], "cross-ticket")
        self.assertIn(tc["default_tier"], tc["naming"]["tier_values"])
        self.assertTrue(tc["case_list_in_plan"])
        self.assertTrue(tc["case_dir_optional"])
        self.assertTrue(tc["traceability"]["report_cases_from_plan"])
        self.assertEqual(tc["gate"]["judge"], "apdt-dir")
        self.assertEqual(tc["gate"]["e2e_release_gate"], "advisory")
        self.assertIn(tc["gate"]["e2e_release_gate"], tc["gate"]["allowed"])
        self.assertEqual(tc["dirs"], {
            "plan": "docs/test/plan",
            "case": "docs/test/case",
            "report": "docs/test/report",
        })
        self.assertEqual(tc["code_dir"], "tests/e2e")
        self.assertIn("artifacts/test", tc["evidence_dir"])
        self.assertIn("ac", tc["naming"]["prd_acceptance_kind"])
        matrix = yaml.safe_load((REPO / "apdt-dir/harness_matrix.yaml").read_text())
        for path in list(tc["dirs"].values()) + [tc["code_dir"]]:
            self.assertIn(path, matrix["artifact_dirs"], path)

        naming = (REPO / "apdt-dir/team/04-naming.md").read_text()
        for token in ("{seq}.tp{NN}", "{seq}.tc{NN}", "{seq}.tr{NN}", "{seq}.ac{NN}"):
            self.assertIn(token, naming)
        self.assertIn("保留字集合只此五个", naming)

        tpl = (REPO / "apdt-dir/harness/pi-agents/apdt-te.md").read_text()
        self.assertIn("inheritSkills: false", tpl)
        self.assertIn("\nskills: apdt-te\n", tpl)

    def test_pane_roles_rename_titles_and_own_one_tab(self):
        """启动正名：四个 pane 角色各占一个 tab 的一个 pane，标题用角色名。"""
        for role in ("apdt-dir", "apdt-dm", "apdt-am", "apdt-tm"):
            text = (REPO / role / "SKILL.md").read_text()
            self.assertIn("一角色一 tab 一 pane", text, role)
            self.assertIn("标题改为本角色名", text, role)
        setup = (REPO / "apdt-dir/scripts/setup-team.sh").read_text()
        self.assertIn('tab rename "$HERDR_TAB_ID" apdt-dir', setup)
        for role in ("apdt-am", "apdt-dm", "apdt-tm"):
            self.assertIn(f"--label {role}", setup)
        self.assertNotIn("pane split", setup)

    def test_a6k_flags_test_artifact_drift(self):
        """A6k 只断言结构事实：文件名、用例闭环、报告写实跑 ref、用例代码含用例 id。"""
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp)
            skills = self.install(target)
            env = {"APDT_SKILLS_DIR": str(skills), "APDT_CHECK_ARTIFACTS": "1"}
            for d in ("docs/test/plan", "docs/test/case", "docs/test/report", "tests/e2e"):
                self.assertTrue((target / d).is_dir(), d)

            plan = target / "docs/test/plan/089.tp01-e2e-checkout-260118-1100-V1.md"
            case = target / "docs/test/case/089.tc01-checkout-260118-1100-V1.md"
            (target / "docs/pd/spec/089-spec-checkout-260118-1100-V1.md").write_text("# 089 spec\n")
            case.write_text("# 089.tc01\n")
            result = run("bash", CHECK, target, "--verbose", env=env)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("用例引用闭环", result.stdout + result.stderr)

            plan.write_text("# 089.tp01\n覆盖 089.tc01 / 089.ac01\n")
            report = target / "docs/test/report/089.tr01-e2e-checkout-260118-1100-V1.md"
            report.write_text("# 089.tr01\n覆盖 089.tc01\n")
            result = run("bash", CHECK, target, "--verbose", env=env)
            self.assertIn("报告实跑 ref", result.stdout + result.stderr)
            self.assertNotEqual(result.returncode, 0)

            report.write_text("# 089.tr01\n覆盖 089.tc01\nref: 0123abc4567\n")
            (target / "docs/test/plan/bad-name.md").write_text("# x\n")
            (target / "tests/e2e/checkout.spec.ts").write_text("// no id\n")
            result = run("bash", CHECK, target, "--verbose", env=env)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("bad-name.md", result.stdout + result.stderr)
            self.assertIn("checkout.spec.ts", result.stdout + result.stderr)

            (target / "docs/test/plan/bad-name.md").unlink()
            (target / "tests/e2e/checkout.spec.ts").unlink()
            (target / "tests/e2e/test_089.tc01_checkout.py").write_text("# ok\n")
            result = run("bash", CHECK, target, "--verbose", env=env)
            self.assert_pass(result)

            # 中文 slug 不应被文件名正则误杀。
            (target / "docs/test/plan/089.tp02-cross-ticket-支付对账-260118-1100-V1.md").write_text(
                "# 089.tp02\n覆盖 089.tc01\n"
            )
            result = run("bash", CHECK, target, "--verbose", env=env)
            self.assert_pass(result)

            # case 单文件可选：用例清单已在计划内，删掉单文件仍应闭环
            (target / "docs/test/case/089.tc01-checkout-260118-1100-V1.md").unlink()
            result = run("bash", CHECK, target, "--verbose", env=env)
            self.assert_pass(result)

    def test_worktree_add_remove_roundtrip(self):
        """实施单元拿到独立 worktree + 分支；主工作树保持干净；分支默认保留。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            run("git", "init", "-q", ".", cwd=root)
            run("git", "-c", "user.email=t@t", "-c", "user.name=t",
                "commit", "--allow-empty", "-q", "-m", "init", cwd=root)
            added = run("bash", WORKTREE, "add", "089.01", "--root", root)
            self.assertEqual(added.returncode, 0, added.stdout + added.stderr)
            self.assertIn("WORKTREE=", added.stdout)
            self.assertIn("BRANCH=apdt/089.01", added.stdout)
            wt = root / ".worktrees/089.01"
            self.assertTrue(wt.exists())
            self.assertEqual(run("git", "status", "--porcelain", cwd=root).stdout.strip(), "")
            self.assertIn("089.01", run("bash", WORKTREE, "list", "--root", root).stdout)

            removed = run("bash", WORKTREE, "remove", "089.01", "--root", root)
            self.assertEqual(removed.returncode, 0, removed.stdout + removed.stderr)
            self.assertFalse(wt.exists())
            self.assertIn("apdt/089.01", run("git", "branch", "--list", "apdt/089.01", cwd=root).stdout)


if __name__ == "__main__":
    unittest.main()
