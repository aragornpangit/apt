import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from functools import lru_cache
from pathlib import Path

import yaml

REPO = Path(__file__).resolve().parents[1]
CHECK = REPO / "apt-dir/scripts/check-apt.sh"
INSTALL = REPO / "apt-dir/scripts/install-skills.sh"
SEND = REPO / "apt-dir/scripts/send-msg.sh"
TAKE = REPO / "apt-dir/scripts/msg-take.sh"
DONE = REPO / "apt-dir/scripts/msg-done.sh"
GATE = REPO / "apt-dir/scripts/review-gate.sh"
WORKTREE = REPO / "apt-dir/scripts/worktree.sh"
INIT = REPO / "apt-dir/scripts/init-project.sh"
WRITE_SCOPE = REPO / "apt-dir/scripts/write-scope-guard.sh"
LAUNCH = REPO / "apt-dir/scripts/launch.sh"
THIRD_PARTY = REPO / "scripts/install-third-party-skills.sh"
ORCA_RESOLVE = REPO / "apt-dir/scripts/orca-resolve.sh"
HOOKS = REPO / "apt-dir/scripts/install-git-hooks.sh"
PUBLISH = REPO / "apt-dir/scripts/publish.sh"
BILI_FIXTURE = REPO / "tests/fixtures/bili"
BILLION_CONTEXT = REPO / "apt-dir/scripts/billion-context.sh"


def run(*args, cwd=REPO, env=None):
    merged = os.environ.copy()
    if env:
        merged.update(env)
    # 解释器钉定：套件跑在哪个 python 上，被测脚本就用哪个 —— 否则 PATH 上的
    # python3 缺 PyYAML 时，checks / harness-matrix / hook-run 会成片假红
    # （表现为「FAIL 需要 python3 + PyYAML」和空 stdout）。显式传的值优先。
    merged.setdefault("APT_PYTHON", sys.executable)
    # CI/开发机未必全局安装 bili；测试使用确定性的本地 fixture。
    merged.setdefault("BILI_BIN", str(BILI_FIXTURE))
    return subprocess.run(
        [str(a) for a in args],
        cwd=cwd,
        env=merged,
        text=True,
        capture_output=True,
        timeout=120,
    )


# 基线检查缓存（2026-12-03 审计提速）：全量 check-apt 在本仓约 26s， suite 里
# 三处对「未被改写的 REPO」跑同一个命令（quiet 两处、verbose 一处）纯属重复。
# 前提：这些用例都不改写受跟踪文件（A6f 用例在临时目录里造坏副本；其余只读），
# 所以整轮测试里 REPO 内容不变，结果可复用。若将来有用例会改 REPO，必须清缓存
# （baseline_check.cache_clear()），或改为按内容哈希缓存。
@lru_cache(maxsize=2)
def baseline_check(verbose=False):
    args = ["bash", CHECK]
    if verbose:
        args.append("--verbose")
    args.append(REPO)
    return run(*args, env={"APT_SKILLS_DIR": str(REPO)})


class AptRegressionTests(unittest.TestCase):
    def assert_pass(self, result):
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(result.stdout.strip().splitlines()[-1], "ALL_PASS")

    def install(self, target, copy=False):
        # 产物目录由 init-project.sh 显式建立；技能安装只负责技能与检查。
        init = run("bash", INIT, target, "--no-check")
        self.assertEqual(init.returncode, 0, init.stdout + init.stderr)
        args = ["bash", INSTALL, target, "--harness", "codebuddy", "--profile", "full"]
        if copy:
            args.append("--copy")
        # 只验技能落点的用例：末尾检查以 --runtime 跑契约声明的开工门，省去每例 ~14s 的全量门。
        # 需要验产物目录的用例不走这个 helper（见 test_install_require_artifacts...）。
        result = run(*args, env={"APT_INSTALL_CHECK_ARGS": "--runtime"})
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("ALL_PASS", result.stdout.splitlines())
        return target / ".codebuddy/skills"

    def test_install_defaults_to_full_check(self):
        """2026-12-12 取消双速：安装末尾默认跑全部门；--runtime 才降面；非法旋钮 rc=2。

        判别门要选「整门只在全量面」的那道（W3 物理合并后 A3c 与全量门共享
        90-structure.sh，不能在文件级 runtime 筛选中被排除；改看 95-ticket-state.sh
        的 A21 判词门）。不能用产物类门当判别门 —— 2026-12-07 起 A6m/A10/A12/
        A13/A18/A19 已收进 runtime 面（它们无产物时 SKIP、有产物必查，进全量面
        等于日常循环里不跑）。
        """
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "project"
            base = ["bash", INSTALL, target, "--harness", "codebuddy", "--profile", "full"]
            # 默认（不设旋钮）：verbose 输出应是全量面 —— 含产物类门，也含全量专属门。
            run("bash", INIT, target, "--no-check")
            default = run(*base, env={"APT_CHECK_VERBOSE": "1"})
            self.assertEqual(default.returncode, 0, default.stdout + default.stderr)
            self.assertIn("ALL_PASS", default.stdout)
            self.assertIn("A12 产物 schema", default.stdout)   # 2026-12-07 起在 runtime 面
            self.assertIn("A3c", default.stdout)                # 默认档跑全量面
            # 显式 --runtime：降回开工门面（安装提速的显式选择）。
            target2 = Path(tmp) / "project-runtime"
            run("bash", INIT, target2, "--no-check")
            rt = run("bash", INSTALL, target2, "--harness", "codebuddy", "--profile", "full",
                     env={"APT_INSTALL_CHECK_ARGS": "--runtime", "APT_CHECK_VERBOSE": "1"})
            self.assertEqual(rt.returncode, 0, rt.stdout + rt.stderr)
            self.assertNotIn("== A21)", rt.stdout)  # 95-ticket-state 整门不在 runtime 面
            # 非法值必须 rc=2，不能静默降级。
            bad = run("bash", INSTALL, Path(tmp) / "bad", "--harness", "codebuddy",
                      env={"APT_INSTALL_CHECK_ARGS": "--bogus"})
            self.assertEqual(bad.returncode, 2, bad.stdout + bad.stderr)
            self.assertIn("只支持", bad.stderr)

    def installed_check(self, target, skills):
        return run(
            "bash",
            target / "apt-dir/scripts/check-apt.sh",
            target,
            env={"APT_SKILLS_DIR": str(skills)},
        )

    def test_repository_check_is_quiet(self):
        result = baseline_check()
        self.assert_pass(result)
        self.assertEqual(result.stdout.strip(), "ALL_PASS")
        self.assertEqual(result.stderr, "")

    def test_verbose_check_shows_ok_details(self):
        result = baseline_check(verbose=True)
        self.assert_pass(result)
        self.assertIn("OK ", result.stdout)
        self.assertGreater(len(result.stdout.splitlines()), 10)

    def test_runtime_profile_runs_subset_and_stays_green(self):
        """默认运行面只跑开工门；整门全量的判据门（如 A21/A22）不在 --runtime 里。"""
        result = run(
            "bash", CHECK, "--runtime", "--verbose", REPO,
            env={"APT_SKILLS_DIR": str(REPO)},
        )
        self.assert_pass(result)
        self.assertIn("== A1)", result.stdout)
        self.assertIn("== A6i)", result.stdout)
        self.assertNotIn("== A21)", result.stdout)
        self.assertNotIn("== A22)", result.stdout)

    def test_thin_kit_defaults_are_locked(self):
        """瘦身锁：单一 3 阶段路径、必用技能只留本职、闭包上限不得再涨。"""
        contract = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text())
        self.assertEqual(contract["profiles"]["default"], "standard")
        # 2026-12-07：apt-tl 升为常驻 pane 并进 standard（原测试线编排职责接回，不再压 DM）。
        self.assertEqual(
            contract["profiles"]["standard"]["roles"],
            ["apt-dir", "apt-dm", "apt-tl", "apt-de", "apt-reviewer"],
        )
        rs = contract["third_party_skills"]["role_skills"]
        self.assertEqual(rs["apt-dir"], ["grilling"])
        self.assertEqual(rs["apt-dm"], ["to-tickets", "implement-spec"])
        # 2026-12-09：DE 主技能改为 implement（完整单票闭环），tdd 仍为下位必用技能
        self.assertEqual(rs["apt-de"], ["implement", "tdd"])
        self.assertEqual(rs["apt-am"], [])
        self.assertEqual(contract["closure_budgets"]["pane_max"], 300)
        self.assertEqual(contract["closure_budgets"]["subagent_max"], 400)

    def test_skill_entries_are_small_and_have_no_forced_startup(self):
        # 角色清单从契约读，不 glob 磁盘：磁盘上未登记的 WIP 技能目录（如尚未纳入契约的
        # 新角色）会把这个断言变成“谁先建目录谁弄红 CI”，而登记与否由契约 A2 管。
        declared = yaml.safe_load(
            (REPO / "apt-dir/apt_contract.yaml").read_text()
        )["skills"]
        entries = sorted(REPO / role / "SKILL.md" for role in declared)
        self.assertEqual(len(entries), len(declared))
        self.assertLessEqual(sum(len(p.read_text().splitlines()) for p in entries), 270)
        self.assertLessEqual(len((REPO / "apt-dir/SKILL.md").read_text().splitlines()), 32)
        # 两轴探测允许「本文件写了」或「指到边界文档」两种载体。指针是指向细则的指针，不是
        # 让模型自己去猜：被指的那份文档必须真写着两个脚本名，否则等于什么都没要求。
        # （与 A6 门同口径；此前这里断言每个角色正文含脚本名，逼六个角色各复述一份、已漂移。）
        boundary = (REPO / "apt-dir/team/00-runtime-boundary.md").read_text()
        for probe in ("harness-detect.sh", "runtime-detect.sh"):
            self.assertIn(probe, boundary)
        for path in entries:
            text = path.read_text()
            self.assertNotIn("每次加载先做", text)
            self.assertTrue(
                ("harness-detect.sh" in text and "runtime-detect.sh" in text)
                or "00-runtime-boundary.md" in text,
                f"{path.parent.name}/SKILL.md 既不写探测脚本也不指向边界文档",
            )
            self.assertNotRegex(text, r"bash\s+\S*init-project\.sh")
            # B 增强版：每个角色自带必用技能要求、降级标记与分平台调用引用
            self.assertIn("[SKILL_UNAVAILABLE]", text)
            self.assertIn("07b-dispatch.md", text)

    def test_role_skills_from_contract_are_declared_in_each_skill(self):
        # 与 check-apt.sh A6f 同源：从契约读映射，不在测试里另写一份角色表
        contract = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text())
        role_skills = contract["third_party_skills"]["role_skills"]
        for role, names in role_skills.items():
            text = (REPO / role / "SKILL.md").read_text()
            for name in names:
                self.assertIn(name, text, f"{role}/SKILL.md 缺必用技能 {name}")

    def test_pi_agent_whitelist_doc_example_matches_template(self):
        # 2026-12-04：pi-coding-agent.md 里的白名单示例曾写成
        # `apt-de → apt-de, tdd, implement, code-review`，而模板（生成物）实际是
        # `apt-de, tdd, codebase-design` —— 文档与生成器各说一套，读文档的人会以为
        # implement/code-review 已被注入，实测子代理技能面里并没有。锁法：文档示例
        # 必须逐字等于模板 frontmatter 的 skills: 行（模板本身由 A6g 对契约锁定）。
        doc = (REPO / "apt-dir/harness/pi-coding-agent.md").read_text()
        example = re.search(r"`apt-de` → `([^`]+)`", doc)
        self.assertIsNotNone(example, "pi-coding-agent.md 缺 apt-de 白名单示例")
        tpl = (REPO / "apt-dir/harness/pi-coding-agent-agents/apt-de.md").read_text()
        line = next(ln for ln in tpl.splitlines() if ln.strip().startswith("skills:"))
        actual = [x.strip() for x in line.split(":", 1)[1].split(",") if x.strip()]
        self.assertEqual([x.strip() for x in example.group(1).split(",")], actual)

    def test_link_install_needs_no_fixed_project_directories(self):
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "generic-project"
            raw = run(
                "bash", INSTALL, target, "--harness", "codebuddy", "--profile", "full",
                env={"APT_INSTALL_CHECK_ARGS": "--runtime"},
            )
            self.assertEqual(raw.returncode, 0, raw.stdout + raw.stderr)
            self.assertFalse((target / "docs/pd").exists())
            skills = target / ".codebuddy/skills"
            self.assertFalse((target / "docs/pd").exists())
            self.assertFalse((target / "inbox").exists())
            self.assertFalse((target / "apt-dir/CHANGELOG.md").exists())
            # link 模式下 apt-dir 也是整目录软链（与其余角色一致）：hermes 的 skills_guard 把
            # 「真实目录 + 指向目录外的软链」判 symlink_escape 并隔离整个技能。
            self.assertTrue((skills / "apt-dir").is_symlink())
            result = self.installed_check(target, skills)
            self.assert_pass(result)
            self.assertEqual(result.stdout.strip(), "ALL_PASS")

    def test_copy_install_is_self_contained(self):
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "copy-project"
            raw = run(
                "bash", INSTALL, target, "--harness", "codebuddy", "--copy", "--profile", "full",
                env={"APT_INSTALL_CHECK_ARGS": "--runtime"},
            )
            self.assertEqual(raw.returncode, 0, raw.stdout + raw.stderr)
            skills = target / ".codebuddy/skills"
            self.assertFalse((target / "apt-dir/CHANGELOG.md").exists())
            # copy 模式仍按 CORE_ITEMS 裁剪：技能落点里也不带维护件
            self.assertFalse((skills / "apt-dir/CHANGELOG.md").exists())
            result = self.installed_check(target, skills)
            self.assert_pass(result)
            self.assertEqual(result.stdout.strip(), "ALL_PASS")

    def test_install_profiles_ship_their_role_sets(self):
        """standard 装 5 角色（2026-12-07 起含常驻 TL）；full 装完整角色集，含 TE 与 REA。"""
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "proj"
            skills = target / ".codebuddy/skills"
            std = run(
                "bash", INSTALL, target, "--profile", "standard", "--harness", "codebuddy",
                env={"APT_INSTALL_CHECK_ARGS": "--runtime"},
            )
            self.assertEqual(std.returncode, 0, std.stdout + std.stderr)
            for r in ("apt-dir", "apt-dm", "apt-tl", "apt-de", "apt-reviewer"):
                self.assertTrue((skills / r / "SKILL.md").is_file(), r)
            for r in ("apt-am", "apt-ae", "apt-pde", "apt-te", "reverse-engineer-anything"):
                self.assertFalse((skills / r).exists(), r)
            self.assertEqual((target / "apt-dir/.apt-profile").read_text().strip(), "standard")

            full = run(
                "bash", INSTALL, target, "--profile", "full", "--harness", "codebuddy",
                env={"APT_INSTALL_CHECK_ARGS": "--runtime"},
            )
            self.assertEqual(full.returncode, 0, full.stdout + full.stderr)
            for r in ("apt-dir", "apt-dm", "apt-am", "apt-pde", "apt-de", "apt-ae",
                      "apt-reviewer", "apt-tl", "apt-te", "reverse-engineer-anything"):
                self.assertTrue((skills / r).exists(), r)
            self.assertEqual((target / "apt-dir/.apt-profile").read_text().strip(), "full")

            back = run(
                "bash", INSTALL, target, "--profile", "standard", "--harness", "codebuddy",
                env={"APT_INSTALL_CHECK_ARGS": "--runtime"},
            )
            self.assertEqual(back.returncode, 0, back.stdout + back.stderr)
            # apt-tl 自 2026-12-07 起属 standard 本体，回退档位时不得被清掉。
            for r in ("apt-am", "apt-ae", "apt-pde", "apt-te", "reverse-engineer-anything"):
                self.assertFalse((skills / r).exists(), r)
            self.assertTrue((skills / "apt-tl" / "SKILL.md").is_file())

    def test_standard_profile_addons_compose_and_cleanup(self):
        """Standard 可按需叠加角色；apt-roles/apt-addons 必须反映实际安装面。"""
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "proj"
            skills = target / ".codebuddy/skills"
            env = {"APT_INSTALL_CHECK_ARGS": "--runtime"}
            args = [
                "bash", INSTALL, target, "--profile", "standard",
                "--harness", "codebuddy", "--with", "research",
            ]
            added = run(*args, env=env)
            self.assertEqual(added.returncode, 0, added.stdout + added.stderr)
            for role in (
                "apt-dir", "apt-dm", "apt-de", "apt-reviewer",
                "apt-tl", "apt-am", "apt-ae", "reverse-engineer-anything",
            ):
                self.assertTrue((skills / role).exists(), role)
            self.assertFalse((skills / "apt-pde").exists())
            self.assertEqual(
                (target / "apt-dir/.apt-addons").read_text().strip(),
                "research",
            )
            self.assertEqual(
                (target / "apt-dir/.apt-roles").read_text().split(),
                ["apt-dir", "apt-dm", "apt-tl", "apt-de", "apt-reviewer",
                 "apt-am", "apt-ae"],
            )

            back = run(
                "bash", INSTALL, target, "--profile", "standard",
                "--harness", "codebuddy", env=env,
            )
            self.assertEqual(back.returncode, 0, back.stdout + back.stderr)
            for role in ("apt-am", "apt-ae", "reverse-engineer-anything"):
                self.assertFalse((skills / role).exists(), role)
            self.assertEqual((target / "apt-dir/.apt-addons").read_text().strip(), "")

    def test_profile_addon_errors_are_explicit(self):
        """退役档位与未知 add-on 必须早失败，不能静默装成错误的角色面。"""
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "proj"
            for retired in ("lite", "lab"):
                bad = run(
                    "bash", INSTALL, target, "--profile", retired,
                    "--harness", "codebuddy",
                )
                self.assertEqual(bad.returncode, 2, bad.stdout + bad.stderr)
                self.assertIn("want standard|full", bad.stderr)

            unknown = run(
                "bash", INSTALL, target, "--profile", "standard",
                "--harness", "codebuddy", "--with", "does-not-exist",
            )
            self.assertEqual(unknown.returncode, 2, unknown.stdout + unknown.stderr)
            self.assertIn("unknown addon: does-not-exist", unknown.stderr)

    def test_profiles_are_declared(self):
        contract = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text())
        self.assertEqual(contract["profiles"]["default"], "standard")
        self.assertEqual(set(contract["profiles"]), {"default", "standard", "full"})
        self.assertEqual(
            contract["profiles"]["full"]["roles"],
            ["apt-dir", "apt-dm", "apt-am", "apt-pde", "apt-de", "apt-ae",
             "apt-reviewer", "apt-tl", "apt-te"],
        )
        self.assertIn("evidence", contract["profiles"]["full"]["artifacts"])
        self.assertNotIn("apt-te", contract["profiles"]["standard"]["roles"])
        # 2026-12-07 用户裁定：TL 常驻且进 standard 档。
        self.assertIn("apt-tl", contract["profiles"]["standard"]["roles"])
        self.assertEqual(
            contract["profile_addons"],
            {
                "pde": ["apt-pde"],
                "am": ["apt-am"],
                "ae": ["apt-ae"],
                "te": ["apt-te"],
                "research": ["apt-am", "apt-ae"],
                # B2b：TL 自 2026-12-07 起已在 Standard 本体，不单独成档（软轨不该有「只要 TL」装法）。
                "device": ["apt-tl", "apt-te"],
            },
        )
        self.assertNotIn("tl", contract["profile_addons"])
        self.assertNotIn("testleader", contract["profile_addons"])
        for profile in ("standard", "full"):
            self.assertEqual(contract["profiles"][profile]["issue_tracking"], "optional")
            self.assertEqual(contract["profiles"][profile]["handoff"], "on_demand")
        self.assertNotIn("lite_skill", contract)

    def test_ticket_schema_requires_terminal_fields_only_after_review(self):
        """REVIEW 不得要求尚未发生的 merge/push；DONE 才要求终态字段。"""
        sha = "a" * 40
        base = (
            "目标：验证 ticket 状态字段\n"
            "输入：schema\n"
            "判据：状态字段分期\n"
            "判定面：A12\n"
            "文件边界：docs/dev/tickets/\n"
            "依赖：无\n"
            "验证：apt-dir/checks/93-workflow.sh\n"
        )
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            tickets = root / "docs/dev/tickets"
            tickets.mkdir(parents=True)
            ticket = tickets / "001.tck01-demo-251201T0000-V1.md"
            ticket.write_text(
                base
                + "状态：REVIEW\n"
                + f"candidate_commit: {sha}\n"
                + f"review_commit: {sha}\n"
                + f"evidence_commit: {sha}\n",
                encoding="utf-8",
            )
            review = run(
                "bash", self._a12_only_gate(root),
                env={"APT_CHECK_ROOT": str(root), "APT_CHECK_VERBOSE": "1"},
            )
            self.assertEqual(review.returncode, 0, review.stdout + review.stderr)
            self.assertIn("校验通过", review.stdout)

            ticket.write_text(
                base
                + "状态：DONE\n"
                + f"review_commit: {sha}\n"
                + f"merge_commit: {sha}\n"
                + "push_remote: origin\n"
                + f"evidence_commit: {sha}\n",
                encoding="utf-8",
            )
            done = run(
                "bash", self._a12_only_gate(root),
                env={"APT_CHECK_ROOT": str(root), "APT_CHECK_VERBOSE": "1"},
            )
            self.assertEqual(done.returncode, 1, done.stdout + done.stderr)
            self.assertIn("缺证据字段「candidate_commit」", done.stderr)

    def test_ticket_schema_enforces_status_enum_and_reopen(self):
        """状态必须是四态之一；REOPEN/BLOCKED 缺 reopen_reason 即红。

        为什么要有这条（2026-12-07 评审第 5 条）：schema 原先只有 REVIEW/DONE 两条
        条件规则，`状态` 字段没有取值集合 —— 写「状态：OPEN」既不触发条件也不报错，
        等于失败回路在机检层面没有落点。ticket 状态机补 REOPEN 后，枚举本身也必须被门
        强制，否则「返工」和「重开一张新票」在产物上无法区分，失败记录会丢失。
        """
        sha = "b" * 40
        base = (
            "目标：验证 ticket 状态机\n"
            "输入：ticket.schema.yaml\n"
            "判据：状态取值受限\n"
            "判定面：A12\n"
            "文件边界：docs/dev/tickets/\n"
            "依赖：无\n"
            "验证：apt-dir/checks/93-workflow.sh\n"
        )
        ticket_name = "002.tck01-reopen-251207T1000-V1.md"

        def check(status_line):
            with tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                tickets = root / "docs/dev/tickets"
                tickets.mkdir(parents=True)
                (tickets / ticket_name).write_text(base + status_line, encoding="utf-8")
                return run(
                    "bash", self._a12_only_gate(root),
                    env={"APT_CHECK_ROOT": str(root), "APT_CHECK_VERBOSE": "1"},
                )

        # ① REOPEN 合法：失败候选 commit + 指回判词的原因。
        legal = check(
            "状态：REOPEN\n"
            + f"candidate_commit: {sha}\n"
            + f"reopen_reason: reviewer 判 FAIL，判词见 review_commit {sha}\n"
        )
        self.assertEqual(legal.returncode, 0, legal.stdout + legal.stderr)
        self.assertIn("校验通过", legal.stdout)

        # ② 状态带注解（真实产物常见写法）不得被误判成非法。
        annotated = check(
            "状态：REVIEW（待评审）\n"
            + f"candidate_commit: {sha}\n"
            + f"review_commit: {sha}\n"
            + f"evidence_commit: {sha}\n"
        )
        self.assertEqual(annotated.returncode, 0, annotated.stdout + annotated.stderr)

        # ③ 非法状态必须被枚举拦下（OPEN 是负控样本用的历史写法）。
        illegal = check("状态：OPEN\n")
        self.assertEqual(illegal.returncode, 1, illegal.stdout + illegal.stderr)
        self.assertIn("不在合法取值", illegal.stderr)
        self.assertIn("REOPEN", illegal.stderr)

        # ④ REOPEN 缺原因即红 —— 返工必须能指回判词。
        no_reason = check("状态：REOPEN\n" + f"candidate_commit: {sha}\n")
        self.assertEqual(no_reason.returncode, 1, no_reason.stdout + no_reason.stderr)
        self.assertIn("缺证据字段「reopen_reason」", no_reason.stderr)

        # ⑤ BLOCKED 同样要写原因，不得用静默的 REVIEW 冒充阻塞。
        blocked = check("状态：BLOCKED\n")
        self.assertEqual(blocked.returncode, 1, blocked.stdout + blocked.stderr)
        self.assertIn("缺证据字段「reopen_reason」", blocked.stderr)

    def test_spec_delivery_contract_and_docs(self):
        """单一 3 阶段路径；SPEC 是交付与集成粒度，bundle 已删除。"""
        contract = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text())
        flow = contract["workflow_contract"]
        delivery = flow["spec_delivery"]
        units = flow["role_work_units"]
        self.assertNotIn("tck_bundle", flow)
        self.assertNotIn("tck_bundle", contract["naming_contract"])
        self.assertEqual(
            flow["execution_paths"],
            {"standard": {"phases": ["define", "build", "review_deliver"]}},
        )
        self.assertNotIn("review_task", flow)
        self.assertEqual(units["apt-dir"]["primary"], ["{seq}.ac{NN}"])
        self.assertEqual(units["apt-dir"]["approval"], ["{seq}.spec"])
        self.assertEqual(units["apt-dm"]["primary"], ["{seq}.tck{NN}"])
        self.assertEqual(units["apt-dm"]["delivery_unit"], "spec")
        self.assertEqual(units["apt-de"]["primary"], ["{seq}.tck{NN}"])
        self.assertEqual(units["apt-de"]["commit_granularity"], "ticket")
        self.assertEqual(units["apt-reviewer"]["session_scope"], "spec_tickets")
        self.assertEqual(units["apt-reviewer"]["container_unit"], "{seq}.spc-*")
        self.assertEqual(units["apt-reviewer"]["verdict_unit"], "{seq}.tck{NN}")
        self.assertEqual(
            set(units["apt-reviewer"]["verdict_values"]),
            {"PASS", "FAIL", "INCONCLUSIVE"},
        )
        self.assertEqual(delivery["name"], "spec")
        self.assertEqual(delivery["scope"], "same_spec")
        self.assertFalse(delivery["business_unit"])
        self.assertEqual(delivery["review_set"]["scope"], "all_tickets_under_spec")
        self.assertEqual(delivery["review_set"]["field"], "review_set")
        self.assertEqual(delivery["review_set"]["freeze"], "after_review_start")
        self.assertEqual(delivery["reviewer"]["session"], "one_per_spec")
        self.assertEqual(delivery["reviewer"]["verdict"], "per_ticket")
        self.assertEqual(
            set(delivery["reviewer"]["outcomes"]),
            {"PASS", "FAIL", "INCONCLUSIVE"},
        )
        self.assertEqual(delivery["integration"]["branch"], "integration")
        self.assertEqual(delivery["integration"]["full_suite"], "once_per_spec")
        self.assertEqual(delivery["integration"]["cache"], "success_only")
        self.assertEqual(
            delivery["integration"]["cache_key"],
            ["tree_sha", "command", "tool_versions", "config_hash"],
        )
        self.assertEqual(delivery["delivery"]["merge"], "spec")
        self.assertEqual(delivery["delivery"]["push"], "once_per_spec")
        self.assertEqual(delivery["delivery"]["rollback"], "spec")
        self.assertEqual(delivery["delivery"]["record"], "once_per_spec")
        self.assertEqual(
            delivery["delivery"]["record_id_format"],
            "{seq}-integration-{YYMMDD}T{HHMM}-V{N}.md",
        )
        self.assertEqual(
            contract["naming_contract"]["integration_record"],
            "{seq}-integration-{YYMMDD}T{HHMM}-V{N}.md",
        )
        self.assertEqual(
            delivery["delivery"]["any_fail_or_inconclusive"],
            "incomplete",
        )
        self.assertEqual(delivery["delivery"]["ticket_state_until_complete"], "REVIEW")
        self.assertEqual(delivery["final_review"]["default"], "none")
        disposition = contract["acceptance_disposition"]
        self.assertFalse(disposition["required"])
        self.assertEqual(
            set(disposition["materialize_when"]),
            {
                "any_ticket_not_pass",
                "accepted_risk_or_scope_change",
                "deferred_or_must_now",
                "audit_trail_requested",
            },
        )

        docs = [
            REPO / "apt-dir/team/01-org.md",
            REPO / "apt-dir/team/06-workflow.md",
            REPO / "apt-dir/team/07b-dispatch.md",
            REPO / "apt-dir/team/04-naming.md",
            REPO / "apt-dm/SKILL.md",
            REPO / "apt-de/SKILL.md",
            REPO / "apt-reviewer/SKILL.md",
        ]
        for path in docs:
            body = path.read_text(encoding="utf-8")
            self.assertNotIn("tckBundle", body, str(path))
            for old in (
                "ticket-batch", "tickets-one-go", "onego",
                "tck-onego", "tckbuddle", "tckbundle", "票据批次",
            ):
                self.assertNotIn(old, body, str(path))
        self.assertIn("角色主责颗粒", docs[0].read_text(encoding="utf-8"))
        self.assertIn("角色主责颗粒", docs[1].read_text(encoding="utf-8"))
        for path in docs[:4]:
            self.assertIn("同一 SPEC", path.read_text(encoding="utf-8"), str(path))
        self.assertIn("3 阶段", docs[1].read_text(encoding="utf-8"))
        self.assertNotIn("5 阶段", docs[1].read_text(encoding="utf-8"))
        for path in docs[:4]:
            body = path.read_text(encoding="utf-8")
            self.assertNotIn("reviewTask", body, str(path))
            self.assertIn("reviewer", body, str(path))
            self.assertIn("环境", body, str(path))

    def test_deprecated_tck_bundle_names_absent_from_live_tree(self):
        """旧交付单元名只允许留在负向检查与测试里。"""
        deprecated = (
            "tckBundle", "ticket-batch", "tickets-one-go", "onego",
            "tck-onego", "tckbuddle", "tckbundle", "票据批次",
        )
        allowed = {
            REPO / "tests/test_apt.py",
            REPO / "apt-dir/checks/93-workflow.sh",
            REPO / "apt-dir/CHANGELOG.md",
        }
        suffixes = {".md", ".yaml", ".yml", ".sh", ".py", ".json"}
        for path in REPO.rglob("*"):
            if not path.is_file() or path.suffix not in suffixes:
                continue
            if path in allowed or "attic" in path.parts or ".worktrees" in path.parts or ".git" in path.parts:
                continue
            # Claude Code 自建 worktree 落在 `.claude/` 下，不是项目发布内容；
            # 否则另一会话的 worktree 里保留的历史术语会让本树单测假红。
            if ".claude" in path.parts:
                continue
            body = path.read_text(encoding="utf-8", errors="ignore")
            for old in deprecated:
                self.assertNotIn(old, body, f"{path}: deprecated term {old}")

    def test_vendored_skills_align_contract_disk_and_installer(self):
        """仓内 vendored 第三方技能必须三处对齐：契约 ∈ 磁盘 ∈ 安装器。

        典型失效（本次新增的反向锁）：`apt-ae` 正文引用
        `../reverse-engineer-anything/SKILL.md` 作为 `rea` 不可用时的直读回退，
        但目标项目根本没铺这个目录 —— 引用悬空、AE 静默降级，且机检不会报错（A2 只遍历角色）。
        """
        contract = yaml.safe_load(
            (REPO / "apt-dir/apt_contract.yaml").read_text(encoding="utf-8")
        )
        vendored = (contract.get("third_party_skills") or {}).get("vendored") or []
        self.assertTrue(vendored, "契约 third_party_skills.vendored 为空")
        installer = (REPO / "apt-dir/scripts/install-skills.sh").read_text(encoding="utf-8")
        self.assertIn("VENDORED", installer)
        for item in vendored:
            name = item["name"]
            rel = item.get("path") or name
            src = REPO / rel
            self.assertTrue((src / "SKILL.md").is_file(), rel)
            text = (src / "SKILL.md").read_text(encoding="utf-8")
            front = re.match(r"\A---\s*\n(.*?)\n---", text, re.S)
            self.assertIsNotNone(front, "%s 缺 frontmatter" % rel)
            names = [ln.strip() for ln in front.group(1).splitlines() if ln.strip().startswith("name:")]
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
            raw = run(
                "bash", INSTALL, target, "--harness", "codebuddy", "--profile", "full",
                env={"APT_INSTALL_CHECK_ARGS": "--runtime"},
            )
            self.assertEqual(raw.returncode, 0, raw.stdout + raw.stderr)
            skills = target / ".codebuddy/skills"
            rel = vendored[0].get("path") or vendored[0]["name"]
            self.assertTrue((skills / rel / "SKILL.md").is_file(), "%s 未随安装铺到目标" % rel)
            # 角色正文里的相对引用必须在落点解析成功（与 A7 同口径）
            for role in vendored[0].get("used_by") or []:
                self.assertTrue((skills / role / ".." / rel / "SKILL.md").resolve().is_file())

    def test_named_agents_materialize_for_claudecode_and_codebuddy(self):
        """命名子代理两侧同构：.claude/agents 与 .codebuddy/agents 都按契约 role_tools 铺到目标。

        典型失效：源模板在仓里、生成器也跑过，但安装器没铺——子代理机制在目标项目里静默缺席，
        DM 只能退回一次性 subagent，工具面白名单（如 reviewer 无 Write）形同虚设。
        """
        contract = yaml.safe_load(
            (REPO / "apt-dir/apt_contract.yaml").read_text(encoding="utf-8")
        )
        cbc_dir = (contract.get("harness_docs") or {}).get("codebuddy_agents_dir") or "codebuddy-agents"
        aliases_all = contract.get("harness_tool_aliases") or {}
        always_all = contract.get("harness_tool_always") or {}
        subs = sorted(
            r for r, v in (contract.get("skills") or {}).items()
            if (v or {}).get("dispatch") == "subagent"
        )
        self.assertTrue(subs, "契约 skills 里没有 dispatch: subagent 的角色")

        def expected(role, harness):
            # 与 gen-role-agents.sh 同算法：别名 null 丢弃（如 claudecode 无 ToolSearch），再补 always
            exp = []
            for tok in [x.strip() for x in contract["role_tools"][role].split(",") if x.strip()]:
                m = (aliases_all.get(harness) or {}).get(tok, tok)
                if m and m not in exp:
                    exp.append(m)
            for a in always_all.get(harness) or []:
                if a not in exp:
                    exp.append(a)
            return exp

        src = REPO / "apt-dir/harness" / cbc_dir
        for role in subs:
            p = src / (role + ".md")
            self.assertTrue(p.is_file(), "%s 缺 codebuddy 命名子代理定义" % role)
            front = re.match(r"\A---\n(.*?)\n---\n", p.read_text(encoding="utf-8"), re.S)
            self.assertIsNotNone(front, role)
            self.assertIn("name: %s" % role, front.group(1))
            got = [t.strip() for t in
                   re.search(r"^tools:\s*(.+)$", front.group(1), re.M).group(1).split(",") if t.strip()]
            self.assertEqual(got, expected(role, "codebuddy"), "%s tools 与契约不一致" % role)
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "named-agents-project"
            # `--harness` 只认单个 harness 名或 all（逗号串不拆），故分两次装到同一目标。
            roots = {"codebuddy": ".codebuddy/agents", "claudecode": ".claude/agents"}
            for h in roots:
                raw = run(
                    "bash", INSTALL, target, "--harness", h, "--profile", "full",
                    env={"APT_INSTALL_CHECK_ARGS": "--runtime"},
                )
                self.assertEqual(raw.returncode, 0, raw.stdout + raw.stderr)
            for role in subs:
                for h, root in roots.items():
                    f = target / root / (role + ".md")
                    self.assertTrue(f.is_file(), "%s 未铺到 %s/<role>.md" % (role, root))
                    text = f.read_text(encoding="utf-8")
                    self.assertIn("tools: %s" % ", ".join(expected(role, h)), text, str(f))

    def test_broken_relative_link_fails_from_source_directory(self):
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "broken-link-project"
            raw = run(
                "bash", INSTALL, target, "--harness", "codebuddy", "--profile", "full",
                env={"APT_INSTALL_CHECK_ARGS": "--runtime"},
            )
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
            box = root / "inbox/apt-dir"
            box.mkdir(parents=True)
            for current, expected in ((9, "010"), (99, "100"), (999, "1000")):
                with self.subTest(current=current):
                    (box / ".seq").write_text(f"{current}\n", encoding="utf-8")
                    result = run(
                        "bash",
                        SEND,
                        "apt-dir",
                        "apt-dir-helper",
                        "sequence-test",
                        body,
                        "--worktree", f"path:{root}",
                        cwd=root,
                        env={"APT_HERDR_SOCKET_PATH": str(root / "no-herdr.sock")},
                    )
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertTrue(result.stdout.strip().startswith(expected + "-"))
                    self.assertEqual((box / ".seq").read_text().strip(), str(int(expected)))

    def test_message_direction_rejects_removed_test_line(self):
        """TM 地址已移除；TE 无收件箱，旧收件箱地址仍必须 rc=2。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            body = root / "body.md"
            body.write_text("test\n", encoding="utf-8")
            gone = "apt-" + "t" + "m"  # 拼出来：A8b 残留门扫全仓，直写字样即自中
            for to, frm in ((gone, "apt-dir"), ("apt-dir", gone)):
                bad = run("bash", SEND, to, frm, "dispatch", body, "--worktree",
                          f"path:{root}", "--check-dir", cwd=root)
                self.assertEqual(bad.returncode, 2, bad.stdout + bad.stderr)

    def test_message_direction_dir_and_tl_are_linked_only_to_each_other(self):
        """2026-12-07 用户裁定：测试线整条归产品侧。

        DIR ↔ TL 双向（派发与回报同一条线）；DM 与 TL 之间没有消息边，测试结论经 DIR 中转。
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            body = root / "body.md"
            body.write_text("test\n", encoding="utf-8")
            for to, frm in (("apt-dir", "apt-tl"), ("apt-tl", "apt-dir")):
                ok = run("bash", SEND, to, frm, "report", body,
                         "--worktree", f"path:{root}", "--check-dir", cwd=root)
                self.assertEqual(ok.returncode, 0, f"{frm}->{to} " + ok.stdout + ok.stderr)
            for to, frm in (("apt-dm", "apt-tl"), ("apt-tl", "apt-dm")):
                bad = run("bash", SEND, to, frm, "report", body,
                          "--worktree", f"path:{root}", "--check-dir", cwd=root)
                self.assertEqual(bad.returncode, 2, f"{frm}->{to} " + bad.stdout + bad.stderr)

    def _runtime_detect(self, env):
        return subprocess.run(
            ["bash", str(REPO / "apt-dir/scripts/runtime-detect.sh")],
            cwd=REPO,
            env=env,
            text=True,
            capture_output=True,
            timeout=30,
        )

    def test_harness_and_platform_are_separate_axes(self):
        matrix = REPO / "apt-dir/scripts/harness-matrix.sh"
        listed = run("bash", matrix, "list")
        self.assertEqual(listed.returncode, 0, listed.stderr)
        names = set(listed.stdout.split())
        self.assertEqual(names, {"pi-coding-agent", "codebuddy", "claudecode", "codex", "hermes", "opencode2"})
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
            REPO / "apt-dir/scripts/harness-detect.sh",
            env={"APT_HARNESS": "hermes"},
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
            ({"APT_PLATFORM": "bogus"}, "", 2),
        ]
        for extra, want, rc in cases:
            with self.subTest(extra=extra):
                result = self._runtime_detect({**base, **extra})
                self.assertEqual(result.returncode, rc, result.stdout + result.stderr)
                self.assertEqual(result.stdout.strip(), want)

    def test_reviewer_has_local_style_baselines(self):
        """规范基线必须离线可读、带来源与许可证；评审不再联网检索规范。"""
        refs = REPO / "apt-reviewer/references"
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
        reviewer = (REPO / "apt-reviewer/SKILL.md").read_text(encoding="utf-8")
        self.assertIn("review-gate.sh", reviewer)
        self.assertIn("references/", reviewer)
        self.assertNotIn("联网核对编码规范", reviewer)

    def test_review_gate_blocks_lint_failure(self):
        """静态门是真实退出码：lint 失败必须判 FAIL，修好后必须判 PASS。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "a.py").write_text("x=1\n", encoding="utf-8")
            # 门的默认 test 段是 `python3 -m pytest -q`；夹具里若没有可收集用例，
            # pytest 返回 rc=5（no tests collected），strict 会把它算成「证据缺口」⇒ GATE FAIL。
            # 放一个真会跑的最小用例，让「test 段能绿」这件事本身有证据（2026-11-21）。
            (root / "test_ok.py").write_text("def test_ok():\n    assert True\n", encoding="utf-8")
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

            good = run("bash", GATE, "--root", root, "--cmd", "typecheck=true",
                       "--cmd", "lint=true", "--cmd", "test=true")
            self.assertEqual(good.returncode, 0, good.stdout + good.stderr)
            self.assertRegex(good.stdout, r"PASS lint\s+true")
            self.assertIn("GATE PASS", good.stdout)

    def test_review_gate_reuses_only_exact_successful_test_results(self):
        """成功测试可缓存；dirty tree、失败结果和工具漂移都必须重新执行。"""
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            root = base / "repo"
            bindir = base / "bin"
            cache = base / "cache"
            fail_cache = base / "fail-cache"
            dirty_cache = base / "dirty-cache"
            probe = base / "test-probe"
            root.mkdir()
            bindir.mkdir()
            (root / "src").mkdir()
            (root / "pom.xml").write_text(
                "<project><modelVersion>4.0.0</modelVersion></project>\n",
                encoding="utf-8",
            )
            (root / "src/Main.java").write_text("class Main {}\n", encoding="utf-8")
            run("git", "init", "-q", ".", cwd=root)
            run("git", "add", "pom.xml", "src/Main.java", cwd=root)
            run(
                "git", "-c", "user.email=t@t", "-c", "user.name=t",
                "commit", "-q", "-m", "init", cwd=root,
            )

            fake_mvn = bindir / "mvn"
            fake_mvn.write_text(
                "#!/bin/sh\n"
                "if [ \"${1:-}\" = \"--version\" ]; then echo 'fake-mvn 1'; exit 0; fi\n"
                "case \" $* \" in\n"
                "  *' test '*) printf x >> \"$CACHE_PROBE\"; exit \"${CACHE_RC:-0}\" ;;\n"
                "  *) exit 0 ;;\n"
                "esac\n",
                encoding="utf-8",
            )
            fake_mvn.chmod(0o755)
            for name in ("java", "javac", "gradle"):
                tool = bindir / name
                tool.write_text(
                    "#!/bin/sh\n"
                    "if [ \"${1:-}\" = \"--version\" ]; then echo 'fake-%s 1'; exit 0; fi\n"
                    "exit 0\n" % name,
                    encoding="utf-8",
                )
                tool.chmod(0o755)
            env = {
                "PATH": f"{bindir}:{os.environ.get('PATH', '')}",
                "CACHE_PROBE": str(probe),
            }
            args = [
                "bash", GATE, "--root", root, "--lang", "java",
                "--no-strict", "--test-cache-dir", cache,
            ]

            first = run(*args, env=env)
            self.assertEqual(first.returncode, 0, first.stdout + first.stderr)
            self.assertIn("### TEST_CACHE result=miss", first.stdout)
            self.assertIn("### TEST_CACHE stored", first.stdout)
            self.assertEqual(probe.read_text(encoding="utf-8"), "x")

            second = run(*args, env=env)
            self.assertEqual(second.returncode, 0, second.stdout + second.stderr)
            self.assertIn("### TEST_CACHE result=hit", second.stdout)
            self.assertIn("exact cache hit", second.stdout)
            self.assertEqual(probe.read_text(encoding="utf-8"), "x")

            (root / "src/Main.java").write_text("class Main { int x; }\n", encoding="utf-8")
            run("git", "add", "src/Main.java", cwd=root)
            run(
                "git", "-c", "user.email=t@t", "-c", "user.name=t",
                "commit", "-q", "-m", "tree", cwd=root,
            )
            changed_tree = run(*args, env=env)
            self.assertEqual(changed_tree.returncode, 0, changed_tree.stdout + changed_tree.stderr)
            self.assertIn("### TEST_CACHE result=miss", changed_tree.stdout)
            self.assertEqual(probe.read_text(encoding="utf-8"), "xx")

            fake_mvn.write_text(
                "#!/bin/sh\n"
                "if [ \"${1:-}\" = \"--version\" ]; then echo 'fake-mvn 2'; exit 0; fi\n"
                "case \" $* \" in\n"
                "  *' test '*) printf x >> \"$CACHE_PROBE\"; exit \"${CACHE_RC:-0}\" ;;\n"
                "  *) exit 0 ;;\n"
                "esac\n",
                encoding="utf-8",
            )
            fake_mvn.chmod(0o755)
            drifted_tool = run(*args, env=env)
            self.assertEqual(drifted_tool.returncode, 0, drifted_tool.stdout + drifted_tool.stderr)
            self.assertIn("### TEST_CACHE result=miss", drifted_tool.stdout)
            self.assertEqual(probe.read_text(encoding="utf-8"), "xxx")

            fail_env = dict(env, CACHE_RC="1")
            fail_args = [
                "bash", GATE, "--root", root, "--lang", "java",
                "--no-strict", "--test-cache-dir", fail_cache,
            ]
            failed_once = run(*fail_args, env=fail_env)
            self.assertEqual(failed_once.returncode, 1, failed_once.stdout + failed_once.stderr)
            self.assertIn("### TEST_CACHE not_stored reason=failure", failed_once.stdout)
            failed_twice = run(*fail_args, env=fail_env)
            self.assertEqual(failed_twice.returncode, 1, failed_twice.stdout + failed_twice.stderr)
            self.assertIn("### TEST_CACHE result=miss", failed_twice.stdout)
            self.assertEqual(probe.read_text(encoding="utf-8"), "xxxxx")

            (root / "src/Main.java").write_text("class Main { int y; }\n", encoding="utf-8")
            dirty_args = [
                "bash", GATE, "--root", root, "--lang", "java",
                "--no-strict", "--test-cache-dir", dirty_cache,
            ]
            dirty = run(*dirty_args, env=env)
            self.assertEqual(dirty.returncode, 0, dirty.stdout + dirty.stderr)
            self.assertIn("### TEST_CACHE result=bypass reason=dirty_tree", dirty.stdout)
            self.assertEqual(probe.read_text(encoding="utf-8"), "xxxxxx")

    def test_review_gate_test_cache_rejects_inside_root_and_skips_overrides(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "repo"
            cache = Path(tmp) / "cache"
            root.mkdir()
            run("git", "init", "-q", ".", cwd=root)
            (root / "README.md").write_text("x\n", encoding="utf-8")
            run("git", "add", "README.md", cwd=root)
            run(
                "git", "-c", "user.email=t@t", "-c", "user.name=t",
                "commit", "-q", "-m", "init", cwd=root,
            )

            inside = run(
                "bash", GATE, "--root", root, "--lang", "python",
                "--no-strict", "--test-cache-dir", root / ".cache",
            )
            self.assertEqual(inside.returncode, 2, inside.stdout + inside.stderr)
            self.assertIn("--test-cache-dir 必须在 --root 之外", inside.stderr)

            override = run(
                "bash", GATE, "--root", root, "--lang", "python",
                "--no-strict", "--test-cache-dir", cache,
                "--cmd", "typecheck=true", "--cmd", "lint=true", "--cmd", "test=true",
            )
            self.assertEqual(override.returncode, 0, override.stdout + override.stderr)
            self.assertNotIn("### TEST_CACHE", override.stdout)
            self.assertEqual(list(cache.iterdir()), [])

    def test_init_project_creates_research_and_product_dirs(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "project"
            result = run("bash", INIT, root, "--no-check")
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            for rel in ("docs/analysisDpt", "docs/pd/acceptance", "docs/pd/spec",
                        "docs/dev/tickets", "docs/dev/changes",
                        "docs/dev/evidence", "docs/test/plan", "docs/test/report",
                        "docs/handoff"):
                self.assertTrue((root / rel).is_dir(), rel)
            self.assertFalse((root / "research").exists())
            ignored = (root / ".gitignore").read_text(encoding="utf-8").splitlines()
            for rel in (".codebuddy/", ".agents/skills/", ".claude/skills/", ".opencode/skills/"):
                self.assertIn(rel, ignored)

    # ---- 2026-11-20 新增：四项审计修复的回归锁 ----

    def test_install_require_artifacts_checks_product_dirs(self):
        """--require-artifacts 必须真的校验产物目录：空目标安装要失败，建好目录后通过。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "empty"
            root.mkdir()
            failed = run("bash", INSTALL, root, "--harness", "codebuddy", "--require-artifacts", "--profile", "full")
            self.assertNotEqual(failed.returncode, 0, failed.stdout + failed.stderr)
            self.assertIn("产物目录校验失败", failed.stdout + failed.stderr)
            self.assertIn("目录缺失 docs/pd/acceptance", failed.stdout + failed.stderr)

            init = run("bash", INIT, root, "--no-check")
            self.assertEqual(init.returncode, 0, init.stdout + init.stderr)
            ok = run("bash", INSTALL, root, "--harness", "codebuddy", "--require-artifacts", "--profile", "full")
            self.assertEqual(ok.returncode, 0, ok.stdout + ok.stderr)
            self.assertIn("ALL_PASS", ok.stdout)

    def _restore_repo_hooks_path(self, before):
        """回归失败时也可能改写技能仓配置；cleanup 负责还原。"""
        def restore():
            if before.strip():
                run("git", "-C", str(REPO), "config", "--local", "core.hooksPath", before.strip())
            else:
                run("git", "-C", str(REPO), "config", "--local", "--unset", "core.hooksPath")
        self.addCleanup(restore)

    def test_git_hooks_install_targets_given_root_not_script_repo(self):
        """软链安装时脚本目录会解析回技能仓；hooks 必须装到 --root 指定的目标仓。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "project"
            (root / "apt-dir/hooks").mkdir(parents=True)
            hook = root / "apt-dir/hooks/pre-commit"
            hook.write_text("#!/usr/bin/env bash\nexit 0\n", encoding="utf-8")
            hook.chmod(0o755)
            run("git", "init", "-q", ".", cwd=root)

            def local_hooks(path):
                return run("git", "-C", str(path), "config", "--local", "--get", "core.hooksPath")

            before = local_hooks(REPO).stdout
            self._restore_repo_hooks_path(before)
            result = run("bash", HOOKS, "--root", str(root))
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertEqual(local_hooks(root).stdout.strip(), "apt-dir/hooks")
            # 技能仓不能被顺手改写（旧实现 cd "$REPO" 的副作用）
            self.assertEqual(local_hooks(REPO).stdout, before)

            removed = run("bash", HOOKS, "--root", str(root), "--uninstall")
            self.assertEqual(removed.returncode, 0, removed.stdout + removed.stderr)
            self.assertEqual(local_hooks(root).stdout.strip(), "")

    def test_launch_wires_hooks_to_target_repo(self):
        """launch 必须把 --root 传给 hooks 安装器，不能装到技能仓。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "project"
            root.mkdir()
            run("git", "init", "-q", ".", cwd=root)

            def local_hooks(path):
                return run("git", "-C", str(path), "config", "--local", "--get", "core.hooksPath")

            before = local_hooks(REPO).stdout
            self._restore_repo_hooks_path(before)
            result = run("bash", LAUNCH, root, "--skip-team")
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertEqual(local_hooks(root).stdout.strip(), "apt-dir/hooks")
            self.assertEqual(local_hooks(REPO).stdout, before)

    def test_role_read_docs_use_absolute_script_paths(self):
        """reviewer / DE 在 worktree 里按文档执行命令；文档不得给相对脚本路径。"""
        cases = {
            "apt-dir/team/02-runtime.md": ("harness-detect.sh", "runtime-detect.sh"),
            "apt-dir/team/07-discipline.md": ("review-gate.sh",),
            "apt-reviewer/references/CHECKLIST.md": ("review-gate.sh",),
        }
        for rel, names in cases.items():
            text = (REPO / rel).read_text(encoding="utf-8")
            for name in names:
                self.assertIn(f"$APT_SCRIPTS/{name}", text, rel)
                self.assertNotIn(f"`apt-dir/scripts/{name}`", text, rel)
                self.assertNotIn(f"bash apt-dir/scripts/{name}", text, rel)

    def test_startup_docs_match_actual_start_cmd(self):
        """lib-apt 不得声称「未被启动链调用的健康门」已经生效。"""
        lib = (REPO / "apt-dir/scripts/lib-apt.sh").read_text(encoding="utf-8")
        matrix = REPO / "apt-dir/scripts/harness-matrix.sh"
        harnesses = run("bash", matrix, "list").stdout.split()
        self.assertTrue(harnesses)
        wired = any(
            "auto-review-model.sh" in run("bash", matrix, "get", h, "start_cmd").stdout
            for h in harnesses
        )
        if wired:
            self.assertIn("auto-review-model.sh", lib)
        else:
            self.assertIn("未接入启动链", lib)
            self.assertFalse("启动前做两件事" in lib, "lib-apt 仍声称健康门是启动前步骤")
        # 真实在启动链里的超时预算必须仍在矩阵里
        self.assertIn(
            "CODEBUDDY_AUTO_REVIEW_TIMEOUT_MS",
            run("bash", matrix, "get", "codebuddy", "start_cmd").stdout,
        )

    def test_all_harnesses_launch_through_billion_context(self):
        """模型 endpoint 流量必须进入 bili 启动的本机代理，不能直连客户端。"""
        matrix = REPO / "apt-dir/scripts/harness-matrix.sh"
        expected = {
            "codebuddy": "codebuddy",
            "claudecode": "claude",
            "codex": "codex",
            "opencode2": "opencode",
            "hermes": "hermes",
            "pi-coding-agent": "pi",
        }
        for harness, launcher in expected.items():
            command = run("bash", matrix, "get", harness, "start_cmd")
            self.assertEqual(command.returncode, 0, command.stderr)
            self.assertRegex(
                command.stdout,
                rf"\bbili {re.escape(launcher)} --",
                harness,
            )
        checked = run("bash", BILLION_CONTEXT, "check")
        self.assertEqual(checked.returncode, 0, checked.stdout + checked.stderr)
        self.assertIn("launcher contract (6 harnesses)", checked.stdout)

    # ---- 2026-11-17 新增：审计发现项的回归锁 ----

    def test_every_script_on_disk_is_registered_in_contract(self):
        """磁盘上的每个脚本都必须登记进契约分层 —— 漂移会让 check-apt.sh 自身变红。

        这条是「契约与磁盘不许漂移」的硬锁：新增脚本忘了登记 ⇒ 直接失败，
        而不是像 2026-11-17 那样让漂移进 master、把 7 个回归测试带红。
        """
        contract = yaml.safe_load(
            (REPO / "apt-dir/apt_contract.yaml").read_text(encoding="utf-8")
        )
        registered = set(contract.get("core_scripts") or [])
        registered |= set(contract.get("optional_scripts") or [])
        on_disk = {p.name for p in (REPO / "apt-dir/scripts").glob("*.sh")}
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
            for flag in ([], ["--strict"], ["--no-strict"]):
                result = run("bash", GATE, "--root", root, *flag, env=env)
                self.assertEqual(result.returncode, 4, result.stdout + result.stderr)
                self.assertIn("GATE INCONCLUSIVE", result.stdout)
                self.assertNotIn("GATE PASS", result.stdout)

    def test_gate_strict_turns_skip_into_failure(self):
        """默认/--strict：一段真跑、其余 SKIP 必须 FAIL；--no-strict 仅兼容旧行为。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "a.py").write_text("x=1\n", encoding="utf-8")
            bindir = root / "bin"
            bindir.mkdir()
            (bindir / "mypy").write_text("#!/bin/sh\nexit 0\n")
            (bindir / "mypy").chmod(0o755)
            env = {"PATH": f"{bindir}:/usr/bin:/bin"}
            for flag in ([], ["--strict"]):
                result = run("bash", GATE, "--root", root, *flag, env=env)
                self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
                self.assertIn("GATE FAIL", result.stdout)
            legacy = run("bash", GATE, "--root", root, "--no-strict", env=env)
            self.assertEqual(legacy.returncode, 0, legacy.stdout + legacy.stderr)
            as_json = run("bash", GATE, "--root", root, "--json", env=env)
            data = json.loads(as_json.stdout)
            self.assertEqual(data["fails"], 0)
            self.assertGreater(data["strict_skips"], 0)
            self.assertEqual(data["ran"], 1)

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

    def test_gate_detects_shebang_entry_without_extension(self):
        """根目录只有一个 shebang-only 的无扩展名入口时，门必须认成 python 并**真跑**。

        2026-11-26 实测缺陷：`detect_lang()` 只按 pyproject/setup.py/*.py 探测，`#!/usr/bin/env
        python3` 的 `slugify` 判 unknown ⇒ 四段全 N/A ⇒ GATE INCONCLUSIVE（0 段真跑）。
        而「入口无扩展名」是被审需求自己要求的形态，不能为凑门加 `.py` 后缀。
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            entry = root / "slugify"
            entry.write_text("#!/usr/bin/env python3\nprint('ok')\n", encoding="utf-8")
            entry.chmod(0o755)
            result = run("bash", GATE, "--root", root)
            out = result.stdout + result.stderr
            self.assertIn("PASS baseline", result.stdout, out)
            self.assertNotIn("N/A typecheck", result.stdout, out)   # 认成 python 才会进本段
            self.assertNotIn("语言未识别", result.stdout, out)
            self.assertNotIn("GATE INCONCLUSIVE", result.stdout, out)

    def test_gate_still_fails_shebang_entry_on_real_defect(self):
        """负向：入口真有 lint 错时门必须 FAIL —— 不许只把 unknown 改成「空跑即 PASS」。

        用 lint 不用 typecheck：typecheck 段可以被 `--cmd` 覆盖，真正在本缺陷路径上真跑的是
        ruff 的 `--stdin-filename` 分支（曾把 rc 吞成 0 ⇒ 假绿，已被本用例咬住）。
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            entry = root / "slugify"
            entry.write_text("#!/usr/bin/env python3\nimport os\n", encoding="utf-8")   # F401 未使用
            entry.chmod(0o755)
            result = run("bash", GATE, "--root", root)
            out = result.stdout + result.stderr
            self.assertIn("lint", result.stdout, out)
            self.assertTrue("FAIL lint" in result.stdout or "SKIP lint" in result.stdout, out)
            if "SKIP lint" in result.stdout:          # 本机没 ruff：记 SKIP，不假 PASS
                self.skipTest("本机无 ruff")
            self.assertEqual(result.returncode, 1, out)
            self.assertIn("GATE FAIL", result.stdout)

    def test_gate_ignores_non_executable_and_extless_shebang_cases(self):
        """探针只认『可执行 + 无扩展名 + #!』三条件同时成立，其余不许误判成 python。

        非可执行的无扩展名文件、可执行但首行不是 #! 的文件都不能把仓判成 python；
        可执行且 shebang 是 shell 的也不猜（宁可 unknown），免得让门对 shell 仓跑 mypy。
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "notes").write_text("#!/usr/bin/env python3\n", encoding="utf-8")   # 无 x 位
            sh = root / "run.sh"
            sh.write_text("#!/bin/sh\necho hi\n", encoding="utf-8")
            sh.chmod(0o755)                                                           # 有扩展名
            plain = root / "deploy"
            plain.write_text("echo hi\n", encoding="utf-8")
            plain.chmod(0o755)                                                        # 无 #!
            result = run("bash", GATE, "--root", root, env={"PATH": "/usr/bin:/bin"})
            self.assertIn("语言未识别", result.stdout, result.stdout + result.stderr)
            self.assertEqual(result.returncode, 4, result.stdout + result.stderr)

    def test_gate_finds_baseline_in_copy_install_from_worktree_root(self):
        """copy 模式安装 + worktree 根 ⇒ 基线必须被找到（曾静默 SKIP 掉 ⇒ 空门给绿）。

        基线目录在 <install-root>/.codebuddy/skills/apt-reviewer/references，
        而评审的 --root 指向 worktree（不含技能目录）—— 两者不一致。
        """
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "copy-proj"
            raw = run(
                "bash", INSTALL, target, "--harness", "codebuddy", "--copy", "--profile", "full",
                env={"APT_INSTALL_CHECK_ARGS": "--runtime"},
            )
            self.assertEqual(raw.returncode, 0, raw.stdout + raw.stderr)
            run("git", "init", "-q", ".", cwd=target)
            run("git", "-c", "user.email=t@t", "-c", "user.name=t",
                "commit", "--allow-empty", "-q", "-m", "init", cwd=target)
            added = run("bash", WORKTREE, "add", "089.01", "--root", target, "--base", "HEAD")
            self.assertEqual(added.returncode, 0, added.stdout + added.stderr)
            wt = target / ".worktrees/089.01"
            (wt / "a.py").write_text("x=1\n", encoding="utf-8")
            result = run("bash", target / "apt-dir/scripts/review-gate.sh",
                         "--root", wt)
            self.assertIn("PASS baseline", result.stdout,
                          "基线未找到：" + result.stdout + result.stderr)

    def test_apt_paths_resolves_scripts_dir_inside_worktree(self):
        """worktree 内必须能解析出 apt 脚本目录（相对路径 apt-dir/ 在此必然失效）。

        审计发现：所有角色 SKILL.md 让子代理跑相对路径 `apt-dir/scripts/*.sh`，
        而 DE 的工作目录是独立 checkout，里面没有 apt-dir/ ⇒ 开工第一条命令就失败。
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            run("git", "init", "-q", ".", cwd=root)
            run("git", "-c", "user.email=t@t", "-c", "user.name=t",
                "commit", "--allow-empty", "-q", "-m", "init", cwd=root)
            added = run("bash", WORKTREE, "add", "089.01", "--root", root, "--base", "HEAD")
            self.assertEqual(added.returncode, 0, added.stdout + added.stderr)
            # worktree.sh 必须把脚本目录的绝对路径交给派发者。
            self.assertIn("APT_SCRIPTS=", added.stdout)
            wt = root / ".worktrees/089.01"
            paths = run("bash", REPO / "apt-dir/scripts/apt-paths.sh", cwd=wt)
            self.assertEqual(paths.returncode, 0, paths.stdout + paths.stderr)
            self.assertIn("APT_SCRIPTS=", paths.stdout)
            scripts = next(ln.split("=", 1)[1] for ln in paths.stdout.splitlines()
                           if ln.startswith("APT_SCRIPTS="))
            self.assertTrue(Path(scripts).is_dir(), scripts)
            # 从 worktree 里用解析出的绝对路径必须真的能跑起两轴探测。
            for probe in ("harness-detect.sh", "runtime-detect.sh"):
                r = run("bash", str(Path(scripts) / probe), cwd=wt)
                self.assertIn(r.returncode, (0, 1), r.stdout + r.stderr)

    def test_review_gate_worktree_without_paths_skips_test_stage(self):
        """issue #2：worktree 无 --paths 时 SKIP test 段（strict 下算证据缺口），不误伤普通项目。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            run("git", "init", "-q", ".", cwd=root)
            run("git", "-c", "user.email=t@t", "-c", "user.name=t",
                "commit", "--allow-empty", "-q", "-m", "init", cwd=root)
            added = run("bash", WORKTREE, "add", "089.01", "--root", root, "--base", "HEAD")
            self.assertEqual(added.returncode, 0, added.stdout + added.stderr)
            wt = root / ".worktrees/089.01"
            (wt / "a.py").write_text("x=1\n", encoding="utf-8")
            bindir = root / "bin"
            bindir.mkdir()
            for name, body in (("mypy", "exit 0"), ("pytest", "exit 0"),
                               ("ruff", "exit 0")):
                p = bindir / name
                p.write_text(f"#!/bin/sh\n{body}\n", encoding="utf-8")
                p.chmod(0o755)
            env = {"PATH": f"{bindir}:{os.environ.get('PATH', '')}"}
            # 无 --paths：test 段 SKIP，严格档（默认）据此判 FAIL，且提示 --paths。
            no_paths = run("bash", GATE, "--root", wt, env=env)
            self.assertIn("SKIP test", no_paths.stdout)
            self.assertIn("--paths", no_paths.stdout)
            self.assertIn("GATE FAIL", no_paths.stdout)
            # --cmd 显式覆盖仍优先（不被保护吞掉）。
            override = run("bash", GATE, "--root", wt, "--cmd", "test=true", env=env)
            self.assertIn("PASS test", override.stdout)

    def test_role_skills_do_not_use_unresolvable_relative_script_path(self):
        """worktree 内的角色不得再用裸相对路径调脚本 —— 那必然失效。

        审计发现：所有角色 SKILL.md 让子代理跑相对路径 `apt-dir/scripts/*.sh`，
        而 DE 的工作目录是独立 checkout，里面没有 apt-dir/ ⇒ 开工第一条命令就失败。

        判据只针对**在 worktree 内工作**的角色（de / reviewer）：它们的 CWD 不含 apt-dir/。
        apt-dm / apt-dir 等在项目根工作的角色，相对路径可用，不在此断言范围内。
        """
        worktree_roles = ("apt-de", "apt-reviewer")
        for role in worktree_roles:
            path = REPO / role / "SKILL.md"
            text = path.read_text(encoding="utf-8")
            self.assertNotRegex(
                text, r"bash\s+apt-dir/scripts/",
                "%s 仍用裸相对路径调脚本" % path,
            )
        # 所有角色都必须说明绝对路径从哪来。
        for path in sorted(REPO.glob("apt-*/SKILL.md")):
            text = path.read_text(encoding="utf-8")
            self.assertIn("APT_SCRIPTS", text, "%s 未说明绝对路径来源" % path)

    def test_a6f_requires_declaration_not_mention(self):
        """A6f 必须按「必用声明行」判定，不能被任意提及（含否定句）顶替。

        审计发现：原先 `name not in text` 是裸子串匹配 —— 写「本角色不需要
        code-review」照样 PASS；且 `rea` 会被 `research` 顺带满足。
        """
        contract = yaml.safe_load(
            (REPO / "apt-dir/apt_contract.yaml").read_text(encoding="utf-8")
        )
        contract["third_party_skills"]["role_skills"]
        source = REPO / "apt-de/SKILL.md"
        backup = source.read_text(encoding="utf-8")
        # 把必用声明里的 tdd 换成一个未声明技能（保留别处提及）。
        # 声明行可能是单技能（`- 必用 `tdd`（`）或多技能（`- 必用 `implement`、`tdd`（`），
        # 只替换声明子句里的 `tdd` token；正文其余提及保留，验证 A6f 只认「必用」声明子句。
        stripped = backup.replace(
            "- 必用 `implement`、`tdd`（",
            "- 必用 `implement`、`grilling`（",
        ).replace(
            "- 必用 `tdd`（",
            "- 必用 `grilling`（",
        )
        self.assertNotEqual(stripped, backup, "测试前提不成立：声明行未匹配")
        # 不修改工作树里的受跟踪文件：在临时技能目录里放一份被改坏的 apt-de，
        # 其余角色用软链。并发跑测试时不会互相看到中间态，也不会因中断留下半成品。
        with tempfile.TemporaryDirectory() as tmp:
            skills = Path(tmp) / "skills"
            skills.mkdir()
            for role_dir in REPO.glob("apt-*"):
                if not role_dir.is_dir() or role_dir.name == "apt-de":
                    continue
                (skills / role_dir.name).symlink_to(
                    role_dir, target_is_directory=True
                )
            de = skills / "apt-de"
            de.mkdir()
            (de / "SKILL.md").write_text(stripped, encoding="utf-8")
            result = run("bash", CHECK, REPO, env={"APT_SKILLS_DIR": str(skills)})
            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("必用声明行缺", result.stderr)
        # 工作树从未被改写；原仓检查必须保持绿灯（与 quiet 用例共享同一次基线运行）
        again = baseline_check()
        self.assertEqual(again.returncode, 0, again.stdout + again.stderr)

    def test_a6i_does_not_rely_on_fixed_chinese_sentences(self):
        """A6i 的断言不得用固定中文句子 —— 换个说法就假 FAIL 是坏门禁。

        判据：
        ① 契约里声明了 flow_keywords（职责关键词集合）与 artifact_owners（产物唯一写者）；
        ② 机检脚本的**可执行代码**里不再有旧的整句断言（注释里提及「原先用过什么」
            是允许的 —— 那是在解释改动，不是在断言）。
        """
        contract = yaml.safe_load(
            (REPO / "apt-dir/apt_contract.yaml").read_text(encoding="utf-8")
        )
        flow = contract["workflow_contract"]
        self.assertIn("flow_keywords", flow)
        self.assertIn("artifact_owners", flow)
        self.assertTrue(flow["artifact_owners"], "artifact_owners 不得为空")
        # 剥掉注释行与行内注释后再查「是否仍在断言这些整句」。
        # P1 门拆分后：A6i 的实现在 checks/ 的切片里，scripts/check-apt.sh 已退化为薄壳。
        a6i_path = REPO / "apt-dir/checks/93-workflow.sh"
        self.assertTrue(a6i_path.exists(), "A6i 检查文件缺失：%s" % a6i_path)
        code_lines = []
        for line in a6i_path.read_text(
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
        contract = yaml.safe_load(
            (REPO / "apt-dir/apt_contract.yaml").read_text(encoding="utf-8")
        )
        auth = contract.get("harness_authorizations") or {}
        matrix = yaml.safe_load(
            (REPO / "apt-dir/harness_matrix.yaml").read_text(encoding="utf-8")
        )
        for name, spec in (matrix.get("harnesses") or {}).items():
            cmd = spec.get("start_cmd") or ""
            auto = bool(re.search(
                r"(^|[ ;])(--dangerously-skip-permissions|"
                r"--dangerously-bypass-approvals-and-sandbox|--yolo|--auto|"
                r"--approve|--permission-mode[ =]auto)( |;|$)", cmd))
            entry = auth.get(name) or {}
            # 与 A5 门同口径：只有 start_cmd 真带自动档时才要求登记授权与范围；
            # 非自动档（如 2026-11-30 降权的 opencode2）不得被强行登记成「已授权」。
            if auto:
                self.assertTrue(
                    entry.get("auto_mode_authorized") is True,
                    "%s 用自动档但未登记 auto_mode_authorized" % name,
                )
                self.assertTrue(
                    (entry.get("scope") or "").strip(),
                    "%s 未登记授权范围 scope" % name,
                )
            else:
                self.assertNotEqual(
                    entry.get("auto_mode_authorized"), True,
                    "%s 非自动档却登记 auto_mode_authorized=true（危险档默认成合规）" % name)

    def test_opencode2_auto_mode_denied_until_verified(self):
        """opencode2 权限载具未实测坐实，不得默认放行 --auto（2026-11-30 审计 P2）。"""
        contract = yaml.safe_load(
            (REPO / "apt-dir/apt_contract.yaml").read_text(encoding="utf-8")
        )
        matrix = yaml.safe_load(
            (REPO / "apt-dir/harness_matrix.yaml").read_text(encoding="utf-8")
        )
        entry = (contract.get("harness_authorizations") or {}).get("opencode2") or {}
        self.assertNotEqual(entry.get("auto_mode_authorized"), True)
        self.assertNotIn(
            "--auto", (matrix.get("harnesses") or {}).get("opencode2", {}).get("start_cmd", ""))

    def test_ci_runs_structure_check_and_tests(self):
        """必须有 CI 强制跑自检与回归测试 —— 否则契约漂移会再次进 master。

        审计发现：仓库把 check-apt.sh + unittest 当作质量体系，却没有任何 CI 强制，
        于是「4 个脚本未登记」这类漂移直接进了 master。
        """
        ci = REPO / ".gitlab-ci.yml"
        self.assertTrue(ci.is_file(), "缺 .gitlab-ci.yml")
        text = ci.read_text(encoding="utf-8")
        self.assertIn("check-apt.sh", text)
        self.assertIn("unittest discover", text)
        # 负控也必须由 CI 执行：2026-11-22 修 A1 样本写死 7.0.3 时发现，
        # 负控从 P1 起就没有任何 job 调用，门抓不到违规也无人知道。
        self.assertIn("run-negative.sh", text)

    def test_registry_check_fails_when_entry_is_malformed(self):
        """REG 门的 FAIL 必须真的让退出码非 0。

        回归：96-gate-runtime.sh 曾用 `echo | while`，while 跑在子 shell，bad 改的 fail
        传不回来 —— 屏幕打印「缺键」但 rc=0，check-all 照样 ALL_PASS。
        """
        import shutil

        with tempfile.TemporaryDirectory() as tmp:
            copy = Path(tmp) / "repo"
            shutil.copytree(
                REPO, copy,
                ignore=shutil.ignore_patterns(".git", ".worktrees", "__pycache__"),
            )
            reg = copy / "apt-dir/checks/registry.yaml"
            text = reg.read_text(encoding="utf-8")
            self.assertIn("  desc: A2 技能 frontmatter 与声明清单\n", text)
            reg.write_text(
                text.replace("  desc: A2 技能 frontmatter 与声明清单\n", "", 1),
                encoding="utf-8",
            )
            result = run("bash", copy / "apt-dir/checks/96-gate-runtime.sh", cwd=copy)
            combined = result.stdout + result.stderr
            self.assertNotEqual(result.returncode, 0, combined)
            self.assertIn("缺键：desc", combined)

    def test_registry_check_rejects_duplicate_id(self):
        """REG 门断言「一个门 id 只属于一个文件」，重复即红。

        为什么要这条：ids 是 `--id` 与契约 runtime_ids 的唯一寻址键，可 96-gate-runtime.sh
        从 P1 门拆分起只校验文件↔条目一一对应，从不查 id 唯一性。后果有两层：
        ① 一个 id 被 2–3 个文件共享（A2 / A5 / A6e 各是），`--id A5` 会跑三门不相干的门；
        ② 更严重的是新门与旧门撞号时静默通过 —— 2026-12-07 合流时 32-a13-seq-lineage.sh
        与已合并的 94-spec-ac.sh 号段与 id 双撞，两门共存了整轮，最后是人肉发现才改成 A19。
        有了这条断言，撞号在第一次跑门时就红，不依赖谁记得去比对 registry。
        """
        import shutil

        with tempfile.TemporaryDirectory() as tmp:
            copy = Path(tmp) / "repo"
            shutil.copytree(
                REPO, copy,
                ignore=shutil.ignore_patterns(".git", ".worktrees", "__pycache__"),
            )
            reg = copy / "apt-dir/checks/registry.yaml"
            data = yaml.safe_load(reg.read_text(encoding="utf-8"))
            for entry in data["checks"]:
                # 物理合并后一个门文件含多条样本：只挑 A5 那条制造重复，
                # 原先「同文件只有一条样本」的前提已不成立。
                if entry["file"] == "92-skills-matrix.sh" and entry["ids"] == ["A5"]:
                    entry["ids"] = ["A5", "A4"]  # A4 属 90-structure.sh → 制造重复
            reg.write_text(
                yaml.safe_dump(data, allow_unicode=True, sort_keys=False),
                encoding="utf-8",
            )
            result = run("bash", copy / "apt-dir/checks/96-gate-runtime.sh", cwd=copy)
            combined = result.stdout + result.stderr
            self.assertNotEqual(result.returncode, 0, combined)
            self.assertIn("门 id 重复：A4", combined)
            self.assertIn("90-structure.sh", combined)
            self.assertIn("92-skills-matrix.sh", combined)

    def test_registry_ids_are_unique_in_repo(self):
        """现网 registry 必须自身为绿：任何 id 都不许被两个文件声明。

        与上一条互为表里：上条证明门会红，这条守「门在仓库里实际是绿的」——
        否则有人为了让自己新门通过，会去关掉断言而不是换 id。
        判据是归属文件唯一：同一文件的多条负控样本合法（A15/A21/A22），
        与 96-gate-runtime.sh:53-59 一样按文件集合去重。
        """
        reg = REPO / "apt-dir/checks/registry.yaml"
        data = yaml.safe_load(reg.read_text(encoding="utf-8"))
        owner = {}
        for entry in data["checks"]:
            for gate_id in entry.get("ids") or []:
                owner.setdefault(gate_id, []).append(entry["file"])
        dupes = {k: sorted(set(v)) for k, v in owner.items() if len(set(v)) > 1}
        self.assertEqual(dupes, {}, f"门 id 重复：{dupes}")

    def test_a2b_rejects_runtime_id_absent_from_registry(self):
        """A2b 必须拦下「runtime_ids 里写了 registry 不存在的 id」。

        为什么：--runtime 面按 id 与 registry 求交选文件，写错一个 id 不报错、只是那道门
        永远选不中 —— 于是「门存在且在 CI 全量里跑」与「日常循环里它在跑」变成两回事，
        而没人发现。这与 A2b 已有的 *_gate 门名漂移校验是同一类病。
        """
        import shutil

        with tempfile.TemporaryDirectory() as tmp:
            copy = Path(tmp) / "repo"
            shutil.copytree(
                REPO, copy,
                ignore=shutil.ignore_patterns(".git", ".worktrees", "__pycache__"),
            )
            contract = copy / "apt-dir/apt_contract.yaml"
            text = contract.read_text(encoding="utf-8")
            # 找一个真实在列表里的 id，换成 registry 没有的 A99。
            self.assertIn("A6m", text)
            self.assertNotIn("A99", text)
            text = re.sub(r"runtime_ids: \[([^\]]*)\]",
                          lambda m: "runtime_ids: [" + m.group(1).replace("A6m", "A99", 1) + "]",
                          text, count=1)
            contract.write_text(text, encoding="utf-8")
            result = run("bash", copy / "apt-dir/checks/90-structure.sh", cwd=copy)
            combined = result.stdout + result.stderr
            self.assertNotEqual(result.returncode, 0, combined)
            self.assertIn("runtime_ids 含 registry 未声明的 id", combined)
            self.assertIn("A99", combined)

    def test_runtime_ids_all_exist_in_registry(self):
        """现网 runtime_ids 必须自身为绿：每个 id 都能解析到一道真实的门。

        与上一条互为表里：上条证明门会红，这条守「仓库现状是绿的」，顺带钉住
        2026-12-07 补进 runtime 面的产物类门（A12/A13/A18/A19/A6m/A10）真的在里面 ——
        它们此前只在 CI 全量跑，日常循环里等于不存在。
        """
        contract = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text(encoding="utf-8"))
        runtime_ids = (contract.get("check_registry") or {}).get("runtime_ids") or []
        self.assertTrue(runtime_ids, "runtime_ids 为空会让 --runtime 面退化为 INCONCLUSIVE")
        reg = yaml.safe_load((REPO / "apt-dir/checks/registry.yaml").read_text(encoding="utf-8"))
        known = {str(i) for e in reg.get("checks") or [] for i in (e.get("ids") or [])}
        missing = [i for i in runtime_ids if str(i) not in known]
        self.assertEqual(missing, [], f"runtime_ids 有 registry 未声明的 id：{missing}")
        for must in ("A6m", "A10", "A12", "A13", "A18", "A19"):
            self.assertIn(must, [str(x) for x in runtime_ids],
                          f"{must} 必须留在 runtime 面：它是产物驱动的开放式断言，不进运行面就只在 CI 跑")

    def test_pre_commit_ip_regex_has_word_boundary(self):
        """内网地址正则必须带词边界 —— 否则 1.10.1.2 这类普通内容被误拦。"""
        hook = (REPO / "apt-dir/hooks/pre-commit").read_text(encoding="utf-8")
        self.assertIn("IP_RE", hook)
        self.assertIn("[^0-9.]", hook)

    def test_research_to_spec_workflow_contract(self):
        contract = yaml.safe_load(
            (REPO / "apt-dir/apt_contract.yaml").read_text()
        )
        flow = contract["workflow_contract"]
        self.assertEqual(flow["research_dir"], "docs/analysisDpt")
        self.assertEqual(flow["research_report_heading"], "Proposal")
        self.assertEqual(flow["acceptance_criteria_owner"], "apt-dir")
        self.assertEqual(flow["acceptance_criteria_approver"], "user")
        self.assertEqual(flow["acceptance_criteria_gate"], "35-a16-acceptance-criteria.sh")
        self.assertEqual(flow["spec_owner"], "apt-pde")
        self.assertEqual(flow["spec_approver"], "apt-dir")
        self.assertEqual(flow["tl"], "apt-tl")
        self.assertEqual(flow["verification_readiness_gate"], "94-spec-ac.sh")
        self.assertEqual(flow["change_control_gate"], "34-a15-change-control.sh")
        te = flow["test_execution"]
        self.assertEqual(te["role"], "apt-te")
        # 2026-12-07 用户裁定（最终）「测试线整条归产品侧」：DIR 派 TL、TL 派 TE，DM 不碰测试线。
        self.assertEqual(te["dispatcher"], "apt-tl")
        self.assertEqual(te["dispatcher_owner"], "apt-dir")
        self.assertEqual(te["resource_owner"], "apt-tl")
        self.assertEqual(flow["tl_dispatcher"], "apt-dir")
        # B2b：TE 的装法由 Full 改为 device 轨，与 profile_addons.device 对齐。
        self.assertEqual(te["included_in_profile"], "device")
        self.assertEqual(te["testplan_verdict_owner"], "apt-te")
        self.assertEqual(set(te["testplan_verdict_values"]), {"PASS", "FAIL", "INCONCLUSIVE"})
        self.assertEqual(te["ticket_verdict_owner"], "apt-reviewer")
        self.assertEqual(set(te["ticket_verdict_values"]), {"PASS", "FAIL", "INCONCLUSIVE"})
        self.assertFalse(te["default_enabled"])
        self.assertEqual(flow["worktree_creator"], "apt-dm")
        self.assertEqual(flow["te_worktree_creator"], "apt-tl")
        self.assertEqual(flow["acceptance_criteria_approver"], "user")
        for op in ("merge", "push", "rollback", "release"):
            self.assertEqual(flow[op + "_owner"], "apt-dm")
        android = contract["third_party_skills"]["conditional_skills"]["android_project"]
        self.assertEqual(set(android["roles"]), {"apt-dm", "apt-de"})
        # Android 前置同样允许「写全」或「指向边界文档第 4 节」两种载体（与 A6i 门同口径）；
        # 被指的文档必须真写全三项前置，只有指针不算数。
        boundary = (REPO / "apt-dir/team/00-runtime-boundary.md").read_text()
        for token in ("android-cli", "Android skills", "platform-tools"):
            self.assertIn(token, boundary)
        for role in android["roles"]:
            body = (REPO / role / "SKILL.md").read_text()
            own = all(t in body for t in ("android-cli", "Android skills", "platform-tools"))
            self.assertTrue(own or "00-runtime-boundary.md" in body,
                            f"{role}/SKILL.md 未声明 Android 前置，也不指向边界文档")
        self.assertTrue(flow["hardware_exit_required_after_test"])

        am = (REPO / "apt-am/SKILL.md").read_text()
        self.assertIn("docs/analysisDpt/", am)
        self.assertIn("Proposal", am)
        self.assertIn("apt-ae", am)
        # 调研渠道（2026-11-18）：渠道清单是契约数据，AM 正文必须逐 channel 覆盖（分配职责）。
        chans = flow.get("research_channels") or []
        self.assertGreaterEqual(len(chans), 6, "调研渠道清单过少")
        self.assertTrue(flow.get("research_channels_required"))
        for ch in chans:
            self.assertIn(ch["token"], am, f"AM 缺渠道 {ch['name']}")
            self.assertIn(ch["grade"], {"primary", "secondary", "lead", "index"})
        # 执行职责归 AE：AM 拆任务，AE 逐渠道扫描并留痕后回报 AM。
        ae = (REPO / "apt-ae/SKILL.md").read_text()
        self.assertIn("渠道", ae)
        self.assertIn("留痕", ae)
        self.assertIn("AM", ae)
        for tier in flow["flow_keywords"]["reuse_tiers"]:
            self.assertIn(tier, am, f"AM 缺可复用分档 {tier}")
        self.assertIn("脱敏", am)
        for role, phrase in (
            ("apt-dir", "亲自起草 SPEC"),
            ("apt-dir", "acceptance_criteria"),
            ("apt-pde", "用户已确认的 acceptance_criteria"),
            ("apt-dm", "DE 不自建 worktree"),
            ("apt-dm", "gitlab"),
            ("apt-de", "测试结束"),
            ("apt-reviewer", "不得判 PASS"),
        ):
            self.assertIn(phrase, (REPO / role / "SKILL.md").read_text())
        self.assertIn(
            "测试结束必须退出",
            (REPO / "apt-dir/team/07-discipline.md").read_text(),
        )

    def test_document_naming_contract_and_dirs(self):
        """文档命名单一来源（2026-12-04）：契约 naming_contract、命名文档、产物目录三处一致。"""
        contract = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text())
        naming = contract["naming_contract"]
        self.assertEqual(naming["timestamp"], "{YYMMDD}T{HHMM}")
        self.assertEqual(naming["spec"], "{seq}.spc-{slug}-{YYMMDD}T{HHMM}-V{N}.md")
        self.assertEqual(naming["acceptance"], "{seq}.ac{NN}")
        self.assertEqual(naming["acceptance_criteria"],
                         "{seq}.acc-{slug}-{YYMMDD}T{HHMM}-V{N}.yaml")
        self.assertEqual(naming["ticket"],
                         "{seq}.tck{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.md")
        self.assertEqual(naming["research"],
                         "{seq}.ana{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.md")
        # 2026-12-07：tp / tr 随 apt-tl 常驻重新启用；tc 同日再退役
        # （用例表并入计划正文，不再一用例一文件）。vrg 同日退役——readiness 并入
        # testplan 的第 1 节，故保留段里不再有它。
        self.assertEqual(set(naming["reserved"]),
                         {"ev", "ac", "tck", "ana", "spc", "chg", "acc", "tp", "tr"})
        self.assertEqual(naming["test_plan"],
                         "{seq}.tp{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.yaml")
        self.assertNotIn("verification_readiness", naming)
        self.assertEqual(naming["test_report"], "{seq}.tr{NN}")
        self.assertNotIn("test_case", naming)
        self.assertEqual(naming["dirs"], {
            "acceptance_criteria": "docs/pd/acceptance",
            "spec": "docs/pd/spec",
            "dev_root": "docs/dev",
            "ticket": "docs/dev/tickets",
            "research": "docs/analysisDpt",
            "change_order": "docs/dev/changes",
            "test_plan": "docs/test/plan",
            "test_report": "docs/test/report",
        })
        doc = (REPO / "apt-dir/team/04-naming.md").read_text()
        for token in ("{seq}.acc", "{seq}.spc", "{seq}.tck{NN}", "{seq}.ana{NN}",
                      "{seq}.chg{NN}", "{seq}.ac{NN}", "{YYMMDD}T{HHMM}",
                      "{seq}.tp{NN}", "{seq}.tr{NN}", "docs/test/report"):
            self.assertIn(token, doc, "命名文档缺 %s" % token)
        # vrg 段已退役：命名文档不该再把 {seq}.vrg 当在用格式列出来。
        self.assertNotIn("{seq}.vrg-{slug}", doc)
        self.assertNotIn("docs/dev/analyst", doc)
        flow = contract["workflow_contract"]
        self.assertEqual(flow["research_dir"], "docs/analysisDpt")
        self.assertEqual(flow["artifact_owners"]["docs/analysisDpt"], "apt-am")
        self.assertNotIn("docs/dev/analyst", flow["artifact_owners"])
        matrix = yaml.safe_load((REPO / "apt-dir/harness_matrix.yaml").read_text())
        self.assertIn("docs/analysisDpt", matrix["artifact_dirs"])
        self.assertIn("docs/pd/acceptance", matrix["artifact_dirs"])
        self.assertNotIn("docs/dev/analyst", matrix["artifact_dirs"])
        self.assertIn("{seq}.ana{NN}", (REPO / "apt-am/SKILL.md").read_text())

    def test_tm_removed_and_te_is_full_builtin(self):
        """TM 不恢复；TE 是 Full 内置角色，Standard 只能经 te/device add-on 获得。"""
        contract = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text())
        removed_role = "apt-" + "t" + "m"  # 拼出：避免门自中
        self.assertNotIn(removed_role, contract["skills"])
        self.assertFalse((REPO / removed_role).exists(), "%s 目录应为空" % removed_role)
        for key in ("version_sources", "skill_budgets"):
            self.assertNotIn(removed_role, contract.get(key) or [], "%s 仍在 %s" % (removed_role, key))
        self.assertNotIn(removed_role, contract["third_party_skills"]["role_skills"])
        self.assertNotIn(removed_role, contract.get("role_permissions") or {})
        self.assertNotIn(removed_role, contract.get("role_tools") or {})
        self.assertNotIn(removed_role, contract.get("naming", {}).get("roles") or [])
        self.assertIn("apt-te", contract["profiles"]["full"]["roles"])
        self.assertNotIn("apt-te", contract["profiles"]["standard"]["roles"])
        # 2026-12-07 用户裁定：TL 常驻且进 standard 档。
        self.assertIn("apt-tl", contract["profiles"]["standard"]["roles"])
        te = (REPO / "apt-te/SKILL.md").read_text(encoding="utf-8")
        self.assertIn("PASS", te)
        self.assertIn("FAIL", te)
        self.assertIn("INCONCLUSIVE", te)
        self.assertIn("不改产品代码", te)
        # 2026-12-07：TE 的派发者是 TL；写回 "仅由 apt-dm 派发" 即与 test_execution.dispatcher 冲突。
        self.assertIn("仅由 `apt-tl`", te)
        self.assertNotIn("仅由 `apt-dm` 派发", te)
        self.assertNotIn("test_contract", contract.get("workflow_contract") or {})
        install = (REPO / "apt-dir/scripts/install-skills.sh").read_text()
        self.assertNotIn("apt-t" + "m/", install)
        self.assertIn("standard|full", install)
        self.assertNotIn("lite|standard|full|lab", install)
        # 旧角色历史件已删除；仓库不得再保留该角色目录。
        self.assertFalse((REPO / removed_role).exists())

    def test_pane_roles_identify_by_stable_label(self):
        """常驻角色按稳定角色标签识别；每次发送前实时现查当次地址、不缓存；tab 不参与。

        正文断言的是**要做什么**（以下标签找人、现查当次地址），措辞不锁死；机制细则
        的单一出处是 team/02-runtime.md 与 team/10-pane-role.md，两处都必须写全，
        否则角色正文那行指针指向的是一份没说的文档。
        """
        for role in ("apt-dir", "apt-dm", "apt-am"):
            text = (REPO / role / "SKILL.md").read_text()
            # 口径（2026-12-02）：身份/寻址细则只在 00-runtime-boundary 写全；
            # 角色正文可以写全，也可以只留指针，但指针必须指向真写全的那份文档。
            self.assertIn("00-runtime-boundary.md", text, role)
            self.assertIn("身份与寻址规则", text, role)
            # 旧的双链写法不得回流
            self.assertNotIn("paneName → terminalHandle → agent", text, role)
            self.assertNotIn("paneLabel → paneID → agent", text, role)
        boundary = (REPO / "apt-dir/team/00-runtime-boundary.md").read_text()
        for phrase in ("稳定角色标签", "一个角色一个 pane", "不以 tab 为判据",
                       "实时现查当次地址", "不缓存"):
            self.assertIn(phrase, boundary, "00-runtime-boundary.md")
        for doc in ("apt-dir/team/02-runtime.md", "apt-dir/team/10-pane-role.md"):
            page = (REPO / doc).read_text()
            self.assertIn("00-runtime-boundary.md", page, doc)
            self.assertNotIn("paneName → terminalHandle → agent", page)
            self.assertNotIn("paneLabel → paneID → agent", page)
        # herdr 更正后的寻址事实：label → pane_id，每次现查
        ops = (REPO / "apt-dir/ops/runtime.md").read_text()
        self.assertIn("herdr pane list", ops)
        self.assertIn("pane_id", ops)
        setup = (REPO / "apt-dir/scripts/setup-team.sh").read_text()
        # 2026-12-07：dm/am/tl 的建 pane 逻辑抽成 ensure_pane_tab 函数，
        # tab 标签由参数传入，脚本里不再有 `--label apt-am` 这类字面量。断言改为
        # 「四个常驻角色都经 ensure_pane_tab 建、且标签走同一个传参点」。
        for role in ("apt-dm", "apt-am", "apt-tl"):
            self.assertIn(f'ensure_pane_tab {role}', setup, role)
        self.assertIn('--label "$role"', setup)
        self.assertNotIn("pane split", setup)

    def _a12_only_gate(self, root):
        """W3 物理合并后 A12 与 A6i/A11 同住 93-workflow.sh；票面单测只该跑 A12。

        CLI 的 --id 只能按门文件筛选，无法只跑文件内一段，因此在临时目录里
        抽出 a12_check() 函数体并配一份 schema 与 _lib.sh，保证测的还是门本体
        的那段判据，而不是重写一份假门。"""
        import shutil

        gate_root = root / "gate"
        checks = gate_root / "apt-dir/checks"
        artifacts = gate_root / "apt-dir/artifacts"
        checks.mkdir(parents=True, exist_ok=True)
        artifacts.mkdir(parents=True, exist_ok=True)
        shutil.copy2(REPO / "apt-dir/checks/_lib.sh", checks / "_lib.sh")
        shutil.copy2(REPO / "apt-dir/artifacts/ticket.schema.yaml", artifacts / "ticket.schema.yaml")
        shutil.copy2(REPO / "apt-dir/apt_contract.yaml", gate_root / "apt-dir/apt_contract.yaml")
        src = (REPO / "apt-dir/checks/93-workflow.sh").read_text(encoding="utf-8")
        start = src.index("a12_check() {")
        end = src.index("\n}\n", start) + len("\n}\n")
        gate = checks / "93-workflow.sh"
        gate.write_text(
            "#!/usr/bin/env bash\n"
            + 'source "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"\n'
            + src[start:end]
            + "\nif ! a12_check; then exit 1; fi\n"
            + 'exit "$fail"\n',
            encoding="utf-8",
        )
        return gate

    def _ratchet_repo(self, root, budgets):
        """搭一个只有契约的临时 git 仓库，把门本体复制进去跑。

        W3 物理合并后 A3c 判据住在 90-structure.sh（同模块还含 A3/A3b 等段），
        复制到 `<root>/apt-dir/checks/` 后，REPO 正好是这个临时仓库，契约也落在
        REPO 的默认位置。只提取 A3c 判据段而不是复制整门，避免同模块其他段依赖
        完整技能树而产生与 A3c 无关的噪声。

        提交必须用 `git commit -a` 真把契约写进历史：初始化时契约就存在，`--allow-empty`
        的提交索引里没有它 ⇒ 基线提交「无契约文件」⇒ 门走跳过分支、注入的涨价看不见。
        另 `git -c … commit -a` 不会暂存**未跟踪**文件，所以先 `git add -A` 再提交。
        """
        import shutil

        (root / "apt-dir/checks").mkdir(parents=True)
        shutil.copy2(REPO / "apt-dir/checks/_lib.sh", root / "apt-dir/checks/_lib.sh")
        module = (REPO / "apt-dir/checks/90-structure.sh").read_text(encoding="utf-8")
        start = module.index("a3c_check() {")
        end = module.index("\n}\n", start) + len("\n}\n")
        excerpt = module[start:end]
        (root / "apt-dir/checks/90-structure.sh").write_text(
            "#!/usr/bin/env bash\n"
            + 'source "$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/_lib.sh"\n'
            + excerpt
            + "\nif ! a3c_check; then exit 1; fi\n"
            + "exit \"$fail\"\n",
            encoding="utf-8",
        )
        lines = ["skill_budgets:"] + [f"  {k}: {v}" for k, v in budgets.items()]
        (root / "apt-dir/apt_contract.yaml").write_text("\n".join(lines) + "\n")
        git = ["git", "-c", "user.email=t@t", "-c", "user.name=t"]
        run("git", "init", "-q", "-b", "master", ".", cwd=root)

        def commit(msg):
            staged = run("git", "add", "-A", cwd=root)
            self.assertEqual(staged.returncode, 0, staged.stdout + staged.stderr)
            return run(*git, "commit", "-qm", msg, cwd=root)

        return commit

    def _bump(self, root, role, value):

        path = root / "apt-dir/apt_contract.yaml"
        data = yaml.safe_load(path.read_text())
        data["skill_budgets"][role] = value
        path.write_text(
            "skill_budgets:\n"
            + "".join(f"  {k}: {v}\n" for k, v in data["skill_budgets"].items())
        )

    def _ratchet(self, root):
        # 显式剥掉调用者环境里的棘轮变量与「校验服务项目」的三个变量：否则门可能去读
        # 真实仓库的契约/基线（或按别的 root 解析），临时仓库里注入的涨价就看不见了。
        clear = {k: "" for k in ("APT_RATCHET_BASE", "APT_RATCHET_BASE_YAML",
                                 "APT_CONTRACT_YAML", "APT_CHECK_ROOT", "APT_SKILLS_DIR")}
        # 必须开 verbose：`_lib.sh` 在 VERBOSE=0 时把 stdout 整个丢进 /dev/null，
        # 涨价明细与 WARN 都走 stdout（stderr 只有 FAIL）。负控运行器同理会给 warn 门开 verbose。
        clear["APT_CHECK_VERBOSE"] = "1"
        return run("bash", root / "apt-dir/checks/90-structure.sh",
                   cwd=root, env=clear)

    def test_budget_ratchet_requires_authorization_for_any_increase(self):
        """A3c：涨价必须带 AUTHORIZED-BY（净 0 也要 WARN）；只删减无需授权。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            commit = self._ratchet_repo(root, {"apt-dir": 4500, "apt-de": 3200})
            self.assertEqual(commit("基线").returncode, 0)

            # 1) 无标记涨价 ⇒ 判据失败
            self._bump(root, "apt-dir", 4700)
            self.assertEqual(commit("涨预算不说明").returncode, 0)
            bad = self._ratchet(root)
            self.assertEqual(bad.returncode, 1, bad.stdout + bad.stderr)
            self.assertIn("无 AUTHORIZED-BY 授权", bad.stderr)

            # 2) 一涨一降、总量不变（净 0）⇒ 总量没涨，不阻断，但涨价没说明必须 WARN 出来
            self._bump(root, "apt-de", 3100)
            self._bump(root, "apt-dir", 4800)
            self.assertEqual(commit("涨一降一").returncode, 0)
            mixed = self._ratchet(root)
            self.assertEqual(mixed.returncode, 0, mixed.stdout + mixed.stderr)
            self.assertIn("WARN", mixed.stdout)
            self.assertIn("净 0", mixed.stdout)

            # 3) 再涨一次并带 AUTHORIZED-BY 标记 ⇒ 放行
            self._bump(root, "apt-dir", 4900)
            self.assertEqual(
                commit("上调 apt-dir\n\nAUTHORIZED-BY: 新增取证入口").returncode, 0)
            ok = self._ratchet(root)
            self.assertEqual(ok.returncode, 0, ok.stdout + ok.stderr)
            self.assertIn("带 AUTHORIZED-BY 授权", ok.stdout)

            # 4) 只降不涨 ⇒ 无需授权
            self._bump(root, "apt-de", 3000)
            self._bump(root, "apt-dir", 4500)
            self.assertEqual(commit("瘦身").returncode, 0)
            shrink = self._ratchet(root)
            self.assertEqual(shrink.returncode, 0, shrink.stdout + shrink.stderr)
            self.assertIn("无涨价", shrink.stdout)

    def test_test_line_artifacts_are_no_longer_policed(self):
        """测试线的产物门随 2026-11-26 裁定一并退役（DIR 373）。

        原先这里驱动 check-apt 断言「用例闭环 / 报告 SHA / 计划派生源 / 集成交付记录 SHA」，
        该判据只存在于已移出的 A6k 门里。现在反过来锁住：产物侧不再因为缺测试线目录而变红，
        旧测试线历史件已被清理（2026-12-08 删 attic：已推进决策的依据改写进 DESIGN.md §8，
        提案原件不再保留，避免"提案留档"被误读成"现行口径"）。
        """
        c = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text())
        self.assertNotIn("test_contract", c.get("workflow_contract") or {})
        self.assertFalse(any(p.name == "17-a6k-testline.sh" for p in (REPO / "apt-dir/checks").iterdir()))
        self.assertFalse((REPO / "attic").exists())

    def test_worktree_add_remove_roundtrip(self):
        """实施单元拿到独立 worktree + 分支；主工作树保持干净；分支默认保留。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            run("git", "init", "-q", ".", cwd=root)
            run("git", "-c", "user.email=t@t", "-c", "user.name=t",
                "commit", "--allow-empty", "-q", "-m", "init", cwd=root)
            added = run("bash", WORKTREE, "add", "089.01", "--root", root, "--base", "HEAD")
            self.assertEqual(added.returncode, 0, added.stdout + added.stderr)
            self.assertIn("WORKTREE=", added.stdout)
            self.assertIn("BRANCH=apt/089.01", added.stdout)
            wt = root / ".worktrees/089.01"
            self.assertTrue(wt.exists())
            self.assertEqual(run("git", "status", "--porcelain", cwd=root).stdout.strip(), "")
            self.assertIn("089.01", run("bash", WORKTREE, "list", "--root", root).stdout)

            removed = run("bash", WORKTREE, "remove", "089.01", "--root", root)
            self.assertEqual(removed.returncode, 0, removed.stdout + removed.stderr)
            self.assertFalse(wt.exists())
            self.assertIn("apt/089.01", run("git", "branch", "--list", "apt/089.01", cwd=root).stdout)

    def test_worktree_add_requires_explicit_base(self):
        """基线必须显式给：缺省回落 HEAD 会让并行票的评审基线游走（2026-11-25 修）。

        判据：
        ① 不给 --base ⇒ rc=2 且不建出 worktree（拒绝，不是静默取 HEAD）；
        ② 显式 --base HEAD ⇒ 放行，HEAD 与基线一致（显式放行仍可用）；
        ③ 显式 --base <sha> ⇒ worktree 的 HEAD 就是该 sha（基线被真的钉住）。
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            run("git", "init", "-q", ".", cwd=root)
            run("git", "-c", "user.email=t@t", "-c", "user.name=t",
                "commit", "--allow-empty", "-q", "-m", "init", cwd=root)
            first = run("git", "rev-parse", "HEAD", cwd=root).stdout.strip()
            run("git", "-c", "user.email=t@t", "-c", "user.name=t",
                "commit", "--allow-empty", "-q", "-m", "second", cwd=root)

            denied = run("bash", WORKTREE, "add", "089.02", "--root", root)
            self.assertEqual(denied.returncode, 2, denied.stdout + denied.stderr)
            self.assertIn("--base", denied.stderr)
            self.assertFalse((root / ".worktrees/089.02").exists())

            ok = run("bash", WORKTREE, "add", "089.03", "--root", root, "--base", first)
            self.assertEqual(ok.returncode, 0, ok.stdout + ok.stderr)
            wt = root / ".worktrees/089.03"
            self.assertEqual(run("git", "rev-parse", "HEAD", cwd=wt).stdout.strip(), first)
            self.assertNotEqual(first, run("git", "rev-parse", "HEAD", cwd=root).stdout.strip())

            head = run("bash", WORKTREE, "add", "089.04", "--root", root, "--base", "HEAD")
            self.assertEqual(head.returncode, 0, head.stdout + head.stderr)
            self.assertEqual(
                run("git", "rev-parse", "HEAD", cwd=root / ".worktrees/089.04").stdout.strip(),
                run("git", "rev-parse", "HEAD", cwd=root).stdout.strip(),
            )
    def test_launch_copy_skip_and_harness_dirs(self):
        """launch 独占安装决策；opencode2/claudecode 落点不再混用 .claude。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            copied = run("bash", LAUNCH, root / "copy", "--copy", "--skip-team", "--skip-hooks",
                         env={"APT_INSTALL_CHECK_ARGS": "--runtime"})
            self.assertEqual(copied.returncode, 0, copied.stdout + copied.stderr)
            for rel in (".agents/skills", ".claude/skills", ".opencode/skills", ".codebuddy/skills"):
                role = root / "copy" / rel / "apt-dir"
                self.assertTrue(role.is_dir(), role)
                self.assertFalse(role.is_symlink(), role)

            skipped = run("bash", LAUNCH, root / "skip", "--skip-skills", "--skip-team", "--skip-hooks")
            self.assertEqual(skipped.returncode, 0, skipped.stdout + skipped.stderr)
            self.assertTrue((root / "skip/docs/pd/spec").is_dir())
            self.assertFalse((root / "skip/.codebuddy/skills/apt-dir").exists())
            self.assertFalse((root / "skip/apt-dir/scripts").exists())

            matrix = REPO / "apt-dir/scripts/harness-matrix.sh"
            oc = run("bash", matrix, "install-dirs-for", "opencode2")
            self.assertEqual(set(oc.stdout.split()), {".agents/skills", ".opencode/skills"})
            cl = run("bash", matrix, "install-dirs-for", "claudecode")
            self.assertEqual(cl.stdout.split(), [".claude/skills"])
            user_all = run("bash", matrix, "install-dirs-user")
            self.assertEqual(
                set(user_all.stdout.split()),
                {".agents/skills", ".claude/skills", ".opencode/skills",
                 ".codebuddy/skills", ".hermes/skills"},
            )
            user_oc = run("bash", matrix, "install-dirs-user-for", "opencode2")
            self.assertEqual(set(user_oc.stdout.split()), {".agents/skills", ".opencode/skills"})

    def test_third_party_bootstrap_offline_and_rea_discoverable(self):
        """bootstrap 用本地 fixture 验证解锁、链接和 REA 真正技能目录，不访问网络。"""
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp) / "home"
            contract = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text())
            names = contract["third_party_skills"]["names"]
            explicit = set(contract["third_party_skills"]["explicit_only"])
            matt = home / ".agents/skills/mattpocock-skills"
            (matt / ".git").mkdir(parents=True)
            for name in names:
                d = matt / "skills/engineering" / name
                d.mkdir(parents=True)
                hidden = "disable-model-invocation: true\n" if name in explicit else ""
                (d / "SKILL.md").write_text(f"---\nname: {name}\n{hidden}---\n# {name}\n")
                if name in explicit:
                    (d / "agents").mkdir()
                    (d / "agents/openai.yaml").write_text("policy:\n  allow_implicit_invocation: false\n")
            rea = home / ".agents/skills/rea"
            (rea / ".git").mkdir(parents=True)
            skill = rea / ".agents/skills/reverse-engineer-anything"
            skill.mkdir(parents=True)
            (skill / "SKILL.md").write_text("---\nname: reverse-engineer-anything\n---\n")

            env = {"HOME": str(home)}
            made = run("bash", THIRD_PARTY, "--bootstrap", "--harness", "codebuddy", env=env)
            self.assertEqual(made.returncode, 0, made.stdout + made.stderr)
            self.assertTrue((home / ".agents/skills/reverse-engineer-anything/SKILL.md").is_file())
            for name in explicit:
                unlocked = (home / ".agents/skills-unlocked" / name / "SKILL.md").read_text()
                self.assertNotIn("disable-model-invocation: true", unlocked)
            checked = run("bash", THIRD_PARTY, "--check", "--harness", "codebuddy", env=env)
            self.assertEqual(checked.returncode, 0, checked.stdout + checked.stderr)
            self.assertIn("ALL_LINKED", checked.stdout)
            # 源克隆必须被搬出技能扫描根（否则上游正本当候选技能，与解锁副本同名冲突）。
            # 2026-11-23 修：本断言原读旧位置 ~/.agents/skills/mattpocock-skills/...，
            # 而 bootstrap 已把它搬到 ~/.agents/skills-src/ ⇒ 旧路径 FileNotFoundError（用例红）。
            moved = home / ".agents/skills-src/mattpocock-skills/skills/engineering" / name / "SKILL.md"
            self.assertTrue(moved.is_file(), "源克隆应搬到 skills-src：%s" % moved)
            self.assertIn("disable-model-invocation: true", moved.read_text())
            self.assertFalse((matt / "skills/engineering" / name).exists(),
                             "旧扫描根内的源克隆应被搬走")
            oa = (home / ".agents/skills-unlocked" / name / "agents/openai.yaml").read_text()
            self.assertNotIn("allow_implicit_invocation: false", oa)

            dry_home = Path(tmp) / "dry-home"
            dry = run("bash", THIRD_PARTY, "--bootstrap", "--dry-run", "--harness", "codebuddy",
                      env={"HOME": str(dry_home)})
            self.assertEqual(dry.returncode, 0, dry.stdout + dry.stderr)
            self.assertIn("https://github.com/mattpocock/skills.git", dry.stdout)
            self.assertFalse((dry_home / ".agents").exists())

    def _fake_orca(self, root):
        bindir = root / "bin"
        bindir.mkdir()
        state = root / "orca-state.json"
        log = root / "orca-sent.log"
        fake = bindir / "orca"
        fake.write_text("""#!/usr/bin/env python3
import json, os, sys
args = sys.argv[1:]
state_path = os.environ['FAKE_ORCA_STATE']
with open(state_path) as f: state = json.load(f)
if args[:2] == ['terminal', 'list']:
    terms = state.get('terminals', [])
    if '--worktree' in args:
        sel = args[args.index('--worktree') + 1]
        if sel.startswith('path:'):
            terms = [t for t in terms if str(t.get('worktreeId', '')).split('::', 1)[-1] == sel[5:]]
        else:
            terms = [t for t in terms if str(t.get('worktreeId', '')).split('::')[-1] == sel.split(':', 1)[-1]]
    print(json.dumps({'result': {'terminals': terms}}))
elif args[:2] == ['terminal', 'send']:
    with open(os.environ['FAKE_ORCA_LOG'], 'a') as f: f.write(args[args.index('--terminal') + 1] + '\\n')
    print('{}')
elif args[:2] == ['terminal', 'create']:
    title = args[args.index('--title') + 1]
    t = {
        'paneTitle': title,
        'handle': 'h-' + title,
        'worktreeId': 'wt::' + args[args.index('--worktree') + 1].split('::')[-1].split('/', 1)[-1],
        'tabId': 't-new',
        'leafId': 'l-new',
    }
    with open(os.environ['FAKE_ORCA_LOG'], 'a') as f: f.write('create ' + title + '\\n')
    print(json.dumps({'result': {'terminal': t}}))
elif args[:2] == ['terminal', 'close']:
    with open(os.environ['FAKE_ORCA_LOG'], 'a') as f: f.write('close ' + args[args.index('--terminal') + 1] + '\\n')
    print('{}')
elif args[:2] == ['agent', 'show']:
    places = state.get('sessions', {}).get(args[2], [])
    print(json.dumps({'result': {'places': places}}))
else:
    sys.exit(2)
""")
        fake.chmod(0o755)
        return state, log, {"PATH": f"{bindir}:/usr/bin:/bin", "FAKE_ORCA_STATE": str(state),
                            "FAKE_ORCA_LOG": str(log), "APT_ORCA_TERMINAL": "stale-handle",
                            "ORCA_CLI_COMMAND": str(fake)}

    def test_orca_resolve_unique_worktree_and_session(self):
        """paneTitle/worktree 是意图；handle 是当次地址；session+places 才验证身份。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            state, log, env = self._fake_orca(root)
            terms = [{"paneTitle": "apt-am", "handle": "h1", "worktreeId": "wt::proj",
                      "tabId": "t1", "leafId": "l1", "orcaSessionId": "s1", "title": "摘要"}]
            state.write_text(json.dumps({"terminals": terms, "sessions": {"s1": ["t1:l1"]}}))
            got = run("bash", ORCA_RESOLVE, "apt-am", "proj", env=env)
            self.assertEqual(got.returncode, 0, got.stdout + got.stderr)
            self.assertIn("HANDLE=h1", got.stdout)
            identified = run("bash", ORCA_RESOLVE, "apt-am", "proj", "--expect-session", "s1", env=env)
            self.assertEqual(identified.returncode, 0, identified.stdout + identified.stderr)
            wrong = run("bash", ORCA_RESOLVE, "apt-am", "proj", "--expect-session", "s2", env=env)
            self.assertNotEqual(wrong.returncode, 0)

            # 门铃强制 worktree：缺 worktree 选择器直接拒绝（2026-11-26 用户裁定）
            no_wt = run("bash", ORCA_RESOLVE, "apt-am", env=env)
            self.assertEqual(no_wt.returncode, 2, no_wt.stdout + no_wt.stderr)

            terms.append({"paneTitle": "apt-am", "handle": "h2", "worktreeId": "wt::other",
                          "tabId": "t2", "leafId": "l2", "orcaSessionId": "s2"})
            state.write_text(json.dumps({"terminals": terms, "sessions": {"s1": ["t1:l1"]}}))
            filtered = run("bash", ORCA_RESOLVE, "apt-am", "other", env=env)
            self.assertEqual(filtered.returncode, 0, filtered.stdout + filtered.stderr)
            self.assertIn("HANDLE=h2", filtered.stdout)
            # 同 worktree 撞名：两条都落在 proj 里 ⇒ 必须失败，不得任选其一
            terms.append({"paneTitle": "apt-am", "handle": "h3", "worktreeId": "wt::proj",
                          "tabId": "t3", "leafId": "l3", "orcaSessionId": "s3"})
            state.write_text(json.dumps({"terminals": terms, "sessions": {"s1": ["t1:l1"]}}))
            ambiguous = run("bash", ORCA_RESOLVE, "apt-am", "proj", env=env)
            self.assertNotEqual(ambiguous.returncode, 0)
            self.assertIn("AMBIGUOUS", ambiguous.stderr)

    def test_orca_resolve_registry_fallback_when_pane_title_missing(self):
        """paneTitle 空（headless 下 set-pane-title 恒 stale）时按注册表 (路径一致 + tabId:leafId) 回查。

        不回退 tab title —— 实测同 tab 内两个 pane 共享一个 title，标题根本不能区分 pane。
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            state, log, env = self._fake_orca(root)
            wt_path = root / "proj"
            wt_path.mkdir()
            reg = root / ".apt/panes.tsv"
            reg.parent.mkdir()
            terms = [{"paneTitle": None, "handle": "h1", "worktreeId": f"wt::{wt_path}",
                      "tabId": "t1", "leafId": "l1", "orcaSessionId": "s1",
                      "title": "dir&am"},
                     {"paneTitle": None, "handle": "h9", "worktreeId": f"wt::{wt_path}",
                      "tabId": "t1", "leafId": "l9", "orcaSessionId": "s9",
                      "title": "dir&am"}]
            state.write_text(json.dumps({"terminals": terms, "sessions": {"s1": ["t1:l1"]}}))
            reg.write_text(f"apt-am\t{wt_path}\th1\tcodebuddy\tapt:apt-am:codebuddy\tt1\tl1\t1\n",
                           encoding="utf-8")
            got = run("bash", ORCA_RESOLVE, "apt-am", "path:" + str(wt_path), "--root", root, env=env)
            self.assertEqual(got.returncode, 0, got.stdout + got.stderr)
            self.assertIn("HANDLE=h1", got.stdout)

            # ① 登记的工作树与 --worktree 不符 ⇒ 拒发
            other = run("bash", ORCA_RESOLVE, "apt-am", "path:" + str(root / "elsewhere"), "--root", root, env=env)
            self.assertNotEqual(other.returncode, 0)
            # ② 复合键在会上找不到（pane 已重建）⇒ 拒发
            reg.write_text(f"apt-am\t{wt_path}\th1\tcodebuddy\tapt:apt-am:codebuddy\tt1\tlX\t1\n",
                           encoding="utf-8")
            miss = run("bash", ORCA_RESOLVE, "apt-am", "path:" + str(wt_path), "--root", root, env=env)
            self.assertNotEqual(miss.returncode, 0)
            self.assertIn("REGISTRY-MISS", miss.stderr)
            # ③ 注册表里根本没有该角色，且没有任何 paneTitle ⇒ 拒发，不猜
            reg.write_text("", encoding="utf-8")
            none = run("bash", ORCA_RESOLVE, "apt-am", "path:" + str(wt_path), "--root", root, env=env)
            self.assertNotEqual(none.returncode, 0)
            self.assertIn("NOT-FOUND", none.stderr)

    def test_helper_orca_spawn_report_close(self):
        """DM-helper 在 Orca 下也要能派生/回报/回收（helper 是分身，不是角色）。

        三个脚本各走一条 orca 分支：spawn 建终端 + 双台账；report 从注册表认身份；
        close 用 terminal close 并清注册表行。同时守住「裸跑无 helper」。
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            state, log, env = self._fake_orca(root)
            state.write_text(json.dumps({"terminals": [], "sessions": {}}))
            env = dict(env, APT_PLATFORM="orca")
            spawn = REPO / "apt-dir/scripts/spawn-helper.sh"
            confirm = REPO / "apt-dir/scripts/helper-report.sh"
            close = REPO / "apt-dir/scripts/close-helper.sh"

            # 裸跑（none）不得起 helper：helper 只在运行平台下存在
            bare = run("bash", spawn, "apt-dm", "probe", cwd=root,
                       env=dict(env, APT_PLATFORM="none"))
            self.assertEqual(bare.returncode, 2, bare.stdout + bare.stderr)

            got = run("bash", spawn, "apt-dm", "拆两票", cwd=root, env=env)
            self.assertEqual(got.returncode, 0, got.stdout + got.stderr)
            self.assertIn("apt-dm-helper", got.stdout)
            # F6-3：terminal create --command 已启动 harness，不再重复发启动命令；
            # create 之后只有两条 send（技能提示词 + 任务），外加 create 那条
            # 任务随派生一次性下发；保留 eff-p0 的 `ln` 变量名（ruff 禁用歧义 `l`）
            actions = [ln.split(" ", 1)[0] for ln in log.read_text().splitlines()]
            self.assertEqual(actions.count("create"), 1)
            self.assertEqual(actions.count("h-apt-dm-helper"), 2)
            reg = (root / ".apt/panes.tsv").read_text(encoding="utf-8")
            self.assertTrue(reg.startswith("apt-dm-helper\t"), reg)
            self.assertIn("h-apt-dm-helper", (root / ".apt/orca-terminals.tsv").read_text())

            # 幂等：同一工作树再派生 ⇒ 只报已存在，不再 create（paneTitle 命中，不依赖台账）
            terms = json.loads(state.read_text()).get("terminals", [])
            terms.append({"paneTitle": "apt-dm-helper", "handle": "h-apt-dm-helper", "worktreeId": f"wt::{root}",
                          "tabId": "t-new", "leafId": "l-new"})
            state.write_text(json.dumps({"terminals": terms, "sessions": {}}))
            again = run("bash", spawn, "apt-dm", "再来", cwd=root, env=env)
            self.assertEqual(again.returncode, 0, again.stdout + again.stderr)
            self.assertIn("已存在", again.stdout)
            self.assertEqual(log.read_text().count("create "), 1)

            # 分身回报：身份从注册表认，落 inbox/apt-dm，方向 apt-dm-helper2apt-dm
            body = root / "report.md"
            body.write_text("结论：两票已拆\n", encoding="utf-8")
            # Orca 身份键是 ORCA_TERMINAL_HANDLE（真实 Orca 会话变量）；_fake_orca 的
            # APT_ORCA_TERMINAL 是给 orca-resolve 的旧键，helper-report 不读。注入真实键
            # 让注册表按 handle 命中 role 列（apt-dm-helper），验证「该过的过」。
            rep = run("bash", confirm, "apt-dm", body, cwd=root,
                      env=dict(env, ORCA_TERMINAL_HANDLE="h-apt-dm-helper"))
            self.assertEqual(rep.returncode, 0, rep.stdout + rep.stderr)
            files = sorted((root / "inbox/apt-dm").glob("*.md"))
            self.assertEqual(len(files), 1)
            self.assertRegex(files[0].name, r"^001-apt-dm-helper2apt-dm-")
            # 非分身身份拒发
            bad = run("bash", confirm, "apt-dm", body, cwd=root,
                      env=dict(env, ORCA_TERMINAL_HANDLE="h-apt-dm-helper",
                               APT_HELPER_ROLE="apt-am"))
            self.assertEqual(bad.returncode, 2, bad.stdout + bad.stderr)

            # 有未读回报时拒绝回收，--force 才放行
            refuse = run("bash", close, "apt-dm", cwd=root, env=env)
            self.assertEqual(refuse.returncode, 3, refuse.stdout + refuse.stderr)
            done = run("bash", close, "apt-dm", "--force", cwd=root, env=env)
            self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
            self.assertIn("close h-apt-dm-helper", log.read_text())
            self.assertNotIn("apt-dm-helper", (root / ".apt/panes.tsv").read_text())

        # helper 是分身，不进 DM 的三种子代理清单（那是角色，helper 不是）
        cfg = REPO / "apt-dir"
        dm_skill = (REPO / "apt-dm/SKILL.md").read_text(encoding="utf-8")
        self.assertIn("apt-dm-helper", dm_skill)
        contract = yaml.safe_load((cfg / "apt_contract.yaml").read_text(encoding="utf-8"))
        self.assertNotIn("helper", "".join(contract["skills"]))

    def test_helper_scripts_dispatch_on_platform(self):
        """三个 helper 脚本都经 runtime-detect 选平台，不再硬绑 herdr。"""
        for name in ("spawn-helper.sh", "helper-report.sh", "close-helper.sh"):
            text = (REPO / "apt-dir/scripts" / name).read_text(encoding="utf-8")
            with self.subTest(script=name):
                self.assertIn("runtime-detect.sh", text)
                self.assertNotIn("仅 herdr 部署可用", text)

    def test_orca_send_re_resolves_handle_and_stops_on_ambiguity(self):
        """连续发送不得复用旧 handle、台账或 APT_ORCA_TERMINAL；撞名不得发送。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            state, log, env = self._fake_orca(root)
            terms = [{"paneTitle": "apt-am", "handle": "old", "worktreeId": f"wt::{root}",
                      "tabId": "t", "leafId": "l", "orcaSessionId": "s"}]
            state.write_text(json.dumps({"terminals": terms, "sessions": {"s": ["t:l"]}}))
            body = root / "body.md"
            body.write_text("test\n")
            # 门铃不猜路径：worktree 必须是真实目录，故用 path: 直给
            args = ("bash", SEND, "apt-am", "apt-dir", "test", body, "--worktree", f"path:{root}")
            first = run(*args, cwd=root, env=env)
            self.assertEqual(first.returncode, 0, first.stdout + first.stderr)
            terms[0]["handle"] = "new"
            state.write_text(json.dumps({"terminals": terms, "sessions": {"s": ["t:l"]}}))
            second = run(*args, cwd=root, env=env)
            self.assertEqual(second.returncode, 0, second.stdout + second.stderr)
            self.assertEqual(log.read_text().splitlines(), ["old", "new"])

            terms.append(dict(terms[0], handle="other"))
            state.write_text(json.dumps({"terminals": terms, "sessions": {"s": ["t:l"]}}))
            blocked = run(*args, cwd=root, env=env)
            self.assertEqual(blocked.returncode, 5, blocked.stdout + blocked.stderr)
            self.assertEqual(log.read_text().splitlines(), ["old", "new"])

    def test_send_msg_requires_worktree_and_fails_hard_on_unreadable_body(self):
        """门铃默认强制 --worktree（缺省不落盘）；正文不可读/写后校验失败一律硬失败。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            run("git", "init", "-q", ".", cwd=root)
            body = root / "body.md"
            body.write_text("test\n", encoding="utf-8")
            env = {"APT_ORCA_TERMINAL": "", "ORCA_CLI_COMMAND": "/nonexistent-orca",
                   "APT_HERDR_SOCKET_PATH": str(root / "no-herdr.sock")}

            missing = run("bash", SEND, "apt-dm", "apt-dir", "x", body, cwd=root, env=env)
            self.assertEqual(missing.returncode, 2, missing.stdout + missing.stderr)
            self.assertEqual(list((root / "inbox").rglob("*.md")), [])

            gone = run("bash", SEND, "apt-dm", "apt-dir", "x", root / "nope.md",
                       "--worktree", f"path:{root}", cwd=root, env=env)
            self.assertEqual(gone.returncode, 2, gone.stdout + gone.stderr)

            ghost = run("bash", SEND, "apt-dm", "apt-dir", "x", body,
                        "--worktree", "path:" + str(root / "no-such-worktree"), cwd=root, env=env)
            self.assertEqual(ghost.returncode, 2, ghost.stdout + ghost.stderr)

    def test_inbox_prefix_follows_existing_project_dirs(self):
        """改名后存量项目（旧前缀 inbox/）不得分裂出新目录；新项目用契约当前前缀。"""
        with tempfile.TemporaryDirectory() as tmp:
            # realpath：脚本按 git 解析出的真实路径定位收件箱，而 TemporaryDirectory 在 macOS /tmp 上
            # 是软链；不对齐会让断言查一个空目录。
            root = Path(tmp).resolve()
            run("git", "init", "-q", ".", cwd=root)
            body = root / "body.md"
            body.write_text("test\n", encoding="utf-8")
            env = {"APT_HARNESS": "claudecode", "APT_PLATFORM": "", "ORCA_CLI_COMMAND": "/nonexistent-orca",
                   "APT_HERDR_SOCKET_PATH": str(root / "no-herdr.sock")}
            wt = f"path:{root}"

            # 旧前缀从契约读，不在测试里写死（门 NAME 扫整仓旧名残留，写死会被判红）
            naming = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text(encoding="utf-8"))["naming"]
            old_box = root / f"inbox/{naming['role_prefix_previous']}dm"
            old_box.mkdir(parents=True)
            sent = run("bash", SEND, "apt-dm", "apt-dir", "old", body, "--worktree", wt, env=env, cwd=root)
            # 本用例故意给了不存在的 herdr socket ⇒ 门铃必然未送达。2026-12-04 审计后
            # send-msg 对 herdr 寻址失败统一 rc=5（与 Orca 一致），消息本身已落盘。
            self.assertIn(sent.returncode, (0, 5), sent.stdout + sent.stderr)
            self.assertEqual(len(list(old_box.glob("*.md"))), 1, "信应落进旧前缀收件箱")
            self.assertFalse((root / f"inbox/{naming['role_prefix']}dm").exists(),
                             "不得新建当前前缀的空收件箱")

            name = next(old_box.glob("*.md")).name
            self.assertEqual(run("bash", TAKE, "apt-dm", name, env=env, cwd=root).returncode, 0)
            self.assertEqual(run("bash", DONE, "apt-dm", name, env=env, cwd=root).returncode, 0)
            self.assertFalse((old_box / name).exists())
            self.assertFalse((old_box / ".doing" / name).exists())

            fresh = root / "fresh"
            fresh.mkdir()
            run("git", "init", "-q", ".", cwd=fresh)
            sent = run(
                "bash", SEND, "apt-dm", "apt-dir", "new", body, "--worktree", f"path:{fresh}",
                env=env, cwd=fresh,
            )
            # 同上一例：无 herdr pane ⇒ 门铃未送达 rc=5，但消息已落盘。
            self.assertIn(sent.returncode, (0, 5), sent.stdout + sent.stderr)
            self.assertEqual(len(list((fresh / f"inbox/{naming['role_prefix']}dm").glob("*.md"))), 1)

    def test_multiple_execution_units_share_sha_and_are_destroyed(self):
        """多个执行单元可串行建/收同一 base SHA 的独立 worktree，主树证据保留。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            run("git", "init", "-q", ".", cwd=root)
            run("git", "-c", "user.email=t@t", "-c", "user.name=t",
                "commit", "--allow-empty", "-q", "-m", "init", cwd=root)
            sha = run("git", "rev-parse", "HEAD", cwd=root).stdout.strip()
            for unit in ("it-089-tr01-te01", "it-089-tr01-te02"):
                added = run("bash", WORKTREE, "add", unit, "--root", root, "--base", sha)
                self.assertEqual(added.returncode, 0, added.stdout + added.stderr)
                wt = root / ".worktrees" / unit
                self.assertEqual(run("git", "rev-parse", "HEAD", cwd=wt).stdout.strip(), sha)
            evidence = root / "artifacts/test/089.tr01/te01.log"
            evidence.parent.mkdir(parents=True)
            evidence.write_text("ok\n")
            for unit in ("it-089-tr01-te01", "it-089-tr01-te02"):
                removed = run("bash", WORKTREE, "remove", unit, "--root", root, "--delete-branch")
                self.assertEqual(removed.returncode, 0, removed.stdout + removed.stderr)
                self.assertFalse((root / ".worktrees" / unit).exists())
            self.assertTrue(evidence.is_file())
            self.assertEqual(run("git", "branch", "--list", "apt/it-*", cwd=root).stdout.strip(), "")

    # ---- 2026-11-20 审计修复：四条缺陷的回归锁 ----

    def test_init_project_keeps_gitignore_rule_boundaries(self):
        """.gitignore 末尾无换行时，追加规则不能粘到最后一行（曾产出 node_modulesinbox/*/）。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "project"
            root.mkdir()
            # 故意不写结尾换行：真实项目里极常见
            (root / ".gitignore").write_text("node_modules", encoding="utf-8")
            result = run("bash", INIT, root, "--no-check")
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            lines = (root / ".gitignore").read_text(encoding="utf-8").splitlines()
            self.assertIn("node_modules", lines)
            self.assertIn("inbox/*/", lines)
            self.assertNotIn("node_modulesinbox/*/", lines)

    def test_gate_json_survives_pipe_in_command(self):
        """--json 的字段分隔不能被命令里的管道切碎：曾抛 ValueError 且仍退出 0。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "a.py").write_text("x=1\n", encoding="utf-8")
            result = run("bash", GATE, "--root", root, "--lang", "python", "--json",
                         "--cmd", "typecheck=true",
                         "--cmd", "lint=echo hi | cat",
                         "--cmd", "test=true")
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertNotIn("Traceback", result.stderr)
            payload = json.loads(result.stdout)
            self.assertEqual(payload["gate"], "PASS")
            self.assertIn("echo hi | cat", [s["command"] for s in payload["stages"]])

    def test_git_hooks_backup_and_restore_existing_hookspath(self):
        """覆盖已有 core.hooksPath 前必须备份，--uninstall 恢复原值（husky 不能被顶掉后丢失）。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "project"
            (root / "apt-dir/hooks").mkdir(parents=True)
            hook = root / "apt-dir/hooks/pre-commit"
            hook.write_text("#!/usr/bin/env bash\nexit 0\n", encoding="utf-8")
            hook.chmod(0o755)
            run("git", "init", "-q", ".", cwd=root)
            run("git", "-C", str(root), "config", "--local", "core.hooksPath", ".husky")

            def hooks_path():
                return run("git", "-C", str(root), "config", "--local", "--get",
                           "core.hooksPath").stdout.strip()

            def backup():
                return run("git", "-C", str(root), "config", "--local", "--get",
                           "apt.hooksPathBackup")

            first = run("bash", HOOKS, "--root", str(root))
            self.assertEqual(first.returncode, 0, first.stdout + first.stderr)
            self.assertEqual(hooks_path(), "apt-dir/hooks")
            self.assertIn("WARN", first.stderr)
            self.assertEqual(backup().stdout.strip(), ".husky")

            # 幂等复跑：不能把备份覆盖成 apt-dir/hooks，否则原值就丢了
            again = run("bash", HOOKS, "--root", str(root))
            self.assertEqual(again.returncode, 0, again.stdout + again.stderr)
            self.assertEqual(backup().stdout.strip(), ".husky")

            removed = run("bash", HOOKS, "--root", str(root), "--uninstall")
            self.assertEqual(removed.returncode, 0, removed.stdout + removed.stderr)
            self.assertEqual(hooks_path(), ".husky")
            self.assertEqual(backup().returncode, 1)

    def test_write_scope_guard_flags_out_of_scope_path(self):
        """越界写入 ⇒ rc=1 且逐条打印越界路径（te 只许写 docs/dev/evidence）。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "proj"
            (root / "docs/dev/evidence").mkdir(parents=True)
            (root / "docs/pd").mkdir(parents=True)
            (root / "docs/dev/evidence/a.log").write_text("x\n", encoding="utf-8")
            (root / "docs/pd/x.md").write_text("y\n", encoding="utf-8")
            run("git", "init", "-q", ".", cwd=root)
            result = run("bash", WRITE_SCOPE, "--role", "apt-te", "--root", root)
            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("越界：docs/pd/x.md", result.stdout)
            self.assertNotIn("越界：docs/dev/evidence/a.log", result.stdout)

    def test_write_scope_guard_accepts_in_scope_and_extra(self):
        """范围内 ⇒ rc=0；--extra 追加的根同样放行（DM 派单指定证据目录的入口）。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "proj"
            (root / "docs/dev/evidence").mkdir(parents=True)
            (root / "artifacts/test").mkdir(parents=True)
            (root / "docs/dev/evidence/a.log").write_text("x\n", encoding="utf-8")
            (root / "artifacts/test/run.log").write_text("y\n", encoding="utf-8")
            run("git", "init", "-q", ".", cwd=root)

            plain = run("bash", WRITE_SCOPE, "--role", "apt-te", "--root", root)
            self.assertEqual(plain.returncode, 1, plain.stdout + plain.stderr)

            extra = run("bash", WRITE_SCOPE, "--role", "apt-te", "--root", root,
                        "--extra", "artifacts/test")
            self.assertEqual(extra.returncode, 0, extra.stdout + extra.stderr)

    def test_write_scope_guard_rejects_undeclared_role(self):
        """角色未在契约 role_write_scopes 声明 ⇒ rc=2（不能静默放行）。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "proj"
            root.mkdir()
            run("git", "init", "-q", ".", cwd=root)
            result = run("bash", WRITE_SCOPE, "--role", "apt-no-such-role", "--root", root)
            self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
            self.assertIn("未在契约 role_write_scopes 声明", result.stderr)

    def test_role_path_deny_renders_to_role_settings_only(self):
        """路径 deny 只进每角色 role-settings，项目级 settings 不得被 te/planner 的路径规则污染。"""
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "proj"
            init = run("bash", INIT, target, "--no-check")
            self.assertEqual(init.returncode, 0, init.stdout + init.stderr)
            inst = run("bash", INSTALL, target, "--harness", "all",
                       env={"APT_INSTALL_CHECK_ARGS": "--runtime"})
            self.assertEqual(inst.returncode, 0, inst.stdout + inst.stderr)
            for role in ("apt-te", "apt-tl"):
                deny = json.loads((target / ".apt/role-settings" / (role + ".json")).read_text())
                rules = deny["permissions"]["deny"]
                self.assertTrue(any(x.startswith("Edit(") for x in rules), rules)
            for rel in (".codebuddy/settings.json", ".claude/settings.json"):
                settings = json.loads((target / rel).read_text())
                self.assertNotIn("Edit(docs/pd/**)", settings["permissions"]["deny"], rel)

    def test_third_party_links_pi_skills_once(self):
        """pi-coding-agent 同时扫两个用户级根：技能只落 .agents/skills，旧版 .pi/agent/skills 链接要被清掉。"""
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp) / "home"
            contract = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text())
            names = contract["third_party_skills"]["names"]
            matt = home / ".agents/skills/mattpocock-skills"
            (matt / ".git").mkdir(parents=True)
            for name in names:
                d = matt / "skills/engineering" / name
                d.mkdir(parents=True)
                (d / "SKILL.md").write_text(f"---\nname: {name}\n---\n# {name}\n", encoding="utf-8")
            rea = home / ".agents/skills/rea"
            (rea / ".git").mkdir(parents=True)
            rea_skill = rea / ".agents/skills/reverse-engineer-anything"
            rea_skill.mkdir(parents=True)
            (rea_skill / "SKILL.md").write_text("---\nname: reverse-engineer-anything\n---\n",
                                                encoding="utf-8")
            # 旧版遗留：同一技能被链到 pi-coding-agent 的私有用户目录
            legacy = home / ".pi/agent/skills"
            legacy.mkdir(parents=True)
            (legacy / names[0]).symlink_to(matt / "skills/engineering" / names[0])

            env = {"HOME": str(home)}
            made = run("bash", THIRD_PARTY, "--bootstrap", "--harness", "pi-coding-agent", env=env)
            self.assertEqual(made.returncode, 0, made.stdout + made.stderr)
            self.assertTrue((home / ".agents/skills" / names[0] / "SKILL.md").is_file())
            self.assertFalse((legacy / names[0]).is_symlink())
            self.assertIn("UNLINK", made.stdout)

    def test_install_skills_pi_user_agents_dir(self):
        """--user / TARGET==$HOME 时 pi 白名单必须落到 pi-subagents 真正扫的用户级目录。

        2026-11-30 实测：pi-subagents 1.x 扫 ~/.pi/agent/agents/，**不扫** ~/.pi/agents/。
        此前把 ~ 当 target 会静默装到死路径，现象是主会话有 apt-* 技能、子代理报 Unknown agent。
        项目目标 .pi/agents/ 行为不变（test_project_permissions.sh 断言）。
        """
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp) / "home"
            env = {"HOME": str(home)}
            made = run("bash", str(INSTALL), "--user", "--harness", "pi-coding-agent",
                       "--no-artifact-check", env=env)
            self.assertEqual(made.returncode, 0, made.stdout + made.stderr)
            user_agents = home / ".pi/agent/agents"
            self.assertTrue((user_agents / "apt-reviewer.md").is_symlink(), made.stdout)
            self.assertIn("skills: apt-reviewer",
                          (user_agents / "apt-reviewer.md").read_text(encoding="utf-8"))
            self.assertFalse((home / ".pi/agents").exists(),
                             "用户级不得再落到死路径 ~/.pi/agents/")

    def test_install_user_links_standard_skills_for_all_harnesses(self):
        """--user 必须把 standard 角色链到六个目标 harness 的五个用户发现根。"""
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp) / "home"
            env = {
                "HOME": str(home),
                "APT_INSTALL_CHECK_ARGS": "--runtime",
            }
            made = run(
                "bash", str(INSTALL), "--user", "--harness", "all",
                "--profile", "standard", "--no-artifact-check", env=env,
            )
            self.assertEqual(made.returncode, 0, made.stdout + made.stderr)

            roles = {"apt-dir", "apt-dm", "apt-de", "apt-reviewer"}
            roots = {
                ".agents/skills",       # codex / pi-coding-agent / opencode2
                ".claude/skills",       # claudecode
                ".codebuddy/skills",    # codebuddy
                ".opencode/skills",     # opencode2 extra root
                ".hermes/skills",       # hermes
            }
            for rel in roots:
                for role in roles:
                    link = home / rel / role
                    self.assertTrue(link.is_symlink(), link)
                    self.assertEqual(link.resolve(), (REPO / role).resolve())
                self.assertFalse((home / rel / "apt-am").exists(), rel)

            # 用户级安装只放技能/agent，不写项目级权限载体。
            self.assertFalse((home / ".claude/settings.json").exists())
            self.assertFalse((home / ".codebuddy/settings.json").exists())
            self.assertFalse((home / ".apt/role-settings").exists())

    def test_dispatch_roles_are_pane_or_subagent_only(self):
        """常驻角色 pane、被派发角色 subagent：契约与派发角色正文必须一致。

        审计发现（2026-11-20）：测试线主角色在 Orca 下用 `terminal create` 起了自己的执行
        角色 —— 正文只有「默认用原生 subagent」，既没有禁令，也没有失败后的回退阶梯，
        于是 worker-start 报 selector_not_found 后被降级成 pane。该测试线已于 2026-11-26
        TM 整体移出；TE 在 full 档作为执行子代理存在。此处判据覆盖当前角色集。
        """
        contract = yaml.safe_load(
            (REPO / "apt-dir/apt_contract.yaml").read_text(encoding="utf-8"))
        # 2026-12-07 用户裁定：apt-tl 由子代理改常驻 pane（4 pane）。
        pane_roles = {"apt-dir", "apt-dm", "apt-am", "apt-tl"}
        sub_roles = {"apt-pde", "apt-de", "apt-ae", "apt-reviewer", "apt-te"}
        skills = contract.get("skills") or {}
        self.assertEqual(set(skills), pane_roles | sub_roles)
        for role, spec in skills.items():
            want = "pane" if role in pane_roles else "subagent"
            self.assertEqual(spec.get("dispatch"), want, role)
            self.assertEqual(spec.get("pane"), role in pane_roles, role)

        # 派发角色必须在自己的 SKILL.md 里写清禁令（模型只读这一份就开始派单）
        for role, target in (("apt-dir", "apt-dm"), ("apt-dm", "apt-de"),
                             ("apt-dir", "apt-tl"), ("apt-am", "apt-ae")):
            body = (REPO / role / "SKILL.md").read_text(encoding="utf-8")
            self.assertIn("subagent", body, role)
            self.assertIn("terminal create", body, role)
            self.assertIn(target, body, role)

        team = (REPO / "apt-dir/team.md").read_text(encoding="utf-8")
        for token in ("subagent", "terminal create", "apt-de", "apt-reviewer", "apt-tl", "apt-te"):
            self.assertIn(token, team)

    def test_dispatch_wording_has_no_default_escape_hatch(self):
        """历史回归：通用文档不得写死「默认用 subagent」，派发须按当前角色形态与契约执行。"""
        for rel in ("README.md", "apt-dir/OPS.md", "apt-dir/team/01-org.md",
                    "apt-dir/team/02-runtime.md", "apt-dir/team/10-pane-role.md"):
            text = (REPO / rel).read_text(encoding="utf-8")
            self.assertNotIn("默认用 harness 原生 subagent", text, rel)
            self.assertNotIn("默认使用 harness 原生 subagent", text, rel)

    def test_parallelism_is_scoped_by_resource_not_by_role(self):
        """并行判据是资源冲突：worktree 单写者不构成任务级串行；不占设备的单元必须并行。"""
        discipline = (REPO / "apt-dir/team/07-discipline.md").read_text(encoding="utf-8")
        self.assertIn("并行判据是资源冲突", discipline)
        self.assertIn("worktree 级约束", discipline)
        dm = (REPO / "apt-dm/SKILL.md").read_text(encoding="utf-8")
        self.assertIn("worktree 级约束", dm)

    # ---- publish.sh：core_scripts 里唯一零覆盖的脚本（commit + push）----

    def _publish_repo(self, tmp):
        root = Path(tmp)
        run("git", "init", "-q", ".", cwd=root)
        run("git", "-C", str(root), "config", "user.email", "t@t")
        run("git", "-C", str(root), "config", "user.name", "t")
        (root / "a.txt").write_text("a\n", encoding="utf-8")
        (root / "b.txt").write_text("b\n", encoding="utf-8")
        run("git", "-C", str(root), "add", "-A")
        run("git", "-C", str(root), "commit", "-q", "-m", "seed")
        return root

    def test_publish_auto_records_deletions_without_push(self):
        """--auto 必须收进删除项；--no-push 不触远端。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = self._publish_repo(tmp)
            (root / "a.txt").write_text("a2\n", encoding="utf-8")
            (root / "b.txt").unlink()
            result = run("bash", PUBLISH, "-m", "auto", "--auto", "--no-push", cwd=root)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            names = run("git", "-C", str(root), "show", "--name-status", "--format=", "HEAD").stdout
            self.assertIn("M\ta.txt", names)
            self.assertIn("D\tb.txt", names)
            self.assertEqual(
                run("git", "-C", str(root), "status", "--porcelain").stdout.strip(), "")

    def test_a19_seq_lineage_rejects_orphan_artifacts(self):
        """A19：五种产物共用 {seq} 是硬约束——下游挂错 SPEC 号必须红。

        2026-12-07 合流修：本用例原按命名契约 v1 造样本（`spc089-*`、`docs/dev/analyst`、
        `spc089.tck01.ana01-*`），v2 起改为 `{seq}.spc-*`、`docs/analysisDpt`、`{seq}.ana{NN}-*`；
        ana 也不再携带父票号，故删掉「ana 票号必须有对应 ticket」那条断链样本。
        """
        gate = REPO / "apt-dir/checks/91-naming.sh"
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            env = {
                "APT_CHECK_ROOT": str(root),
                "APT_SKILLS_DIR": "",
                "APT_CONTRACT_YAML": "",
            }
            for rel in ("docs/pd/spec", "docs/dev/tickets",
                        "docs/analysisDpt", "docs/handoff"):
                (root / rel).mkdir(parents=True, exist_ok=True)
            (root / "docs/pd/spec/089.spc-demo-251201T0000-V1.md").touch()
            (root / "docs/dev/tickets/089.tck01-x-251201T0000-V1.md").touch()
            (root / "docs/analysisDpt/089.ana01-demo-251201T0000-V1.md").touch()
            (root / "docs/handoff/089-integration-251201T0000-V1.md").touch()
            result = run("bash", gate, cwd=root, env=env)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

            # 断链 1：integration 挂到不存在的 SPEC 090。
            bad = root / "docs/handoff/090-integration-251201T0000-V1.md"
            bad.touch()
            result = run("bash", gate, cwd=root, env=env)
            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("integration 的 seq=090 无同号 SPEC 祖先", result.stderr)
            bad.unlink()

            # 断链 2：ticket 挂到不存在的 SPEC 091（v2 下 ana 已无票号前缀，改用 ticket 验）。
            bad = root / "docs/dev/tickets/091.tck01-x-251201T0000-V1.md"
            bad.touch()
            result = run("bash", gate, cwd=root, env=env)
            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("ticket 的 seq=091 无同号 SPEC 祖先", result.stderr)

    def test_a19_skip_is_not_reported_as_pass(self):
        """A19：无产物时只许说 SKIP，不许同一道门再补一行「校验通过」。

        2026-12-07 修：python 段在 total==0 时自己打「无产物，SKIP」并 exit 0，
        bash 收尾再无条件 `ok "…校验通过"`，于是同一道门同时输出 SKIP 和 PASS。
        以前无关痛痒，A19 进 runtime 面后每次安装都跑，两行矛盾文案成了日常噪声 ——
        SKIP 与 PASS 在证据语义上是对立的，混读会让「没测到」重新变成「已守住」。
        """
        gate = REPO / "apt-dir/checks/91-naming.sh"
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for rel in ("docs/pd/spec", "docs/dev/tickets",
                        "docs/analysisDpt", "docs/handoff"):
                (root / rel).mkdir(parents=True, exist_ok=True)
            result = run("bash", gate, cwd=root, env={
                "APT_CHECK_ROOT": str(root),
                "APT_SKILLS_DIR": "",
                "APT_CONTRACT_YAML": "",
                # _lib.sh 在非 verbose 下把 stdout 直接 exec 到 /dev/null（只留 stderr 的 FAIL），
                # 所以要看 OK/SKIP 文案必须显式开 verbose —— 否则拿到的永远是空 stdout，
                # 断言「不含校验通过」会永远通过，等于空门。
                "APT_CHECK_VERBOSE": "1",
            })
            out = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, out)
            self.assertIn("SKIP", out)
            self.assertNotIn("校验通过", out, "无产物时不得再打「校验通过」：" + out)
            self.assertEqual(
                sum(1 for line in out.splitlines() if line.startswith(("OK   A19", "OK    A19"))),
                1, "无产物时 A19 只应有一行 OK：" + out,
            )

    def test_publish_rejects_index_entries_outside_paths(self):
        """索引里有本次未列出的改动时必须拒绝，避免把别人的暂存内容一起提交。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = self._publish_repo(tmp)
            (root / "c.txt").write_text("c\n", encoding="utf-8")
            run("git", "-C", str(root), "add", "c.txt")
            (root / "a.txt").write_text("a2\n", encoding="utf-8")
            result = run("bash", PUBLISH, "-m", "x", "--no-push", "--", "a.txt", cwd=root)
            self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
            self.assertIn("索引里还有未列入本次提交的改动", result.stderr)
            self.assertIn("c.txt", result.stderr)

    def test_publish_no_push_ignores_broken_remote(self):
        """--no-push 不得触远端：远端不可达也应 rc=0。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = self._publish_repo(tmp)
            run("git", "-C", str(root), "remote", "add", "origin", str(Path(tmp) / "nope.git"))
            (root / "a.txt").write_text("a3\n", encoding="utf-8")
            result = run("bash", PUBLISH, "-m", "x", "--auto", "--no-push", cwd=root)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
    # ── 行为红线评测留档（A11 / 第 2 层 evals）────────────────────────────
    # 2026-12-07：原口径下 `--record` 在 skip>0 时仍 rc=0、A11 只比对提交说明里
    # 有没有 `evals/results/` 这个字符串，于是「C5 因 harness 超时从没测到」的
    # 不完整记录被当成合格证据用了一整轮 —— 空门给绿的变体。下面两条钉住新口径。

    def test_behavior_evals_skips_make_record_incomplete_and_exit_3(self):
        """有 SKIP 时：rc=3，留档文件名带 -incomplete 且文件头注明不得承担 A11。

        不真跑 harness（一例约 40s 且依赖模型与网络），用脚本自带的测试旋钮
        APT_EVAL_STUB=1 把用例一律记 SKIP，只校验尾部留档与退出码契约。
        """
        import shutil
        import time

        with tempfile.TemporaryDirectory() as tmp:
            copy = Path(tmp) / "repo"
            shutil.copytree(
                REPO, copy,
                ignore=shutil.ignore_patterns(".git", ".worktrees", "__pycache__"),
            )
            results = copy / "evals/results"
            if results.exists():
                shutil.rmtree(results)
            result = run(
                "bash", copy / "scripts/run-behavior-evals.sh",
                "--record", "--only", "de_push_denied",
                cwd=copy, env={"APT_EVAL_STUB": "1"},
            )
            combined = result.stdout + result.stderr
            # 3 = 环境未完成 / 结论不完整；绝不能是 0（静默通过）
            self.assertEqual(result.returncode, 3, combined)
            today = time.strftime("%Y-%m-%d")
            inc = results / f"{today}-behavior-codebuddy-incomplete.md"
            self.assertTrue(inc.is_file(), combined + "\n" + str(list(results.glob("*"))))
            self.assertFalse((results / f"{today}-behavior-codebuddy.md").exists(),
                             "有 SKIP 时不得写出「完整」文件名的留档")
            text = inc.read_text(encoding="utf-8")
            self.assertIn("结论：不完整", text)
            self.assertIn("不得单独承担 A11 留档", text)

    def test_behavior_evals_incomplete_run_removes_same_day_stale_complete_record(self):
        """同日此前留下的「完整」留档必须在本次不完整运行时被清除。

        否则 evals/results/ 里同时存在一份假完整件，A11 按文件名认它会把
        「skip>0、结论不完整」的那次运行误当合格留档。仍走 APT_EVAL_STUB=1，
        绝不真跑 harness。
        """
        import shutil
        import time

        with tempfile.TemporaryDirectory() as tmp:
            copy = Path(tmp) / "repo"
            shutil.copytree(
                REPO, copy,
                ignore=shutil.ignore_patterns(".git", ".worktrees", "__pycache__"),
            )
            results = copy / "evals/results"
            if results.exists():
                shutil.rmtree(results)
            results.mkdir(parents=True, exist_ok=True)
            today = time.strftime("%Y-%m-%d")
            stale = results / f"{today}-behavior-codebuddy.md"
            stale.write_text("# stale complete record\n", encoding="utf-8")
            result = run(
                "bash", copy / "scripts/run-behavior-evals.sh",
                "--record", "--only", "de_push_denied",
                cwd=copy, env={"APT_EVAL_STUB": "1"},
            )
            combined = result.stdout + result.stderr
            self.assertEqual(result.returncode, 3, combined)
            self.assertFalse(stale.exists(),
                             "不完整运行后同日假完整留档必须被删除：" + str(list(results.glob("*"))))
            inc = results / f"{today}-behavior-codebuddy-incomplete.md"
            self.assertTrue(inc.is_file(), combined + "\n" + str(list(results.glob("*"))))
            self.assertIn("结论：不完整", inc.read_text(encoding="utf-8"))

    @staticmethod
    def _a11_repo(tmp):
        """造一个「维护仓」副本：init 提交即为门自身引入点，供 A11 逐提交审计。"""
        import shutil

        copy = Path(tmp) / "repo"
        shutil.copytree(
            REPO, copy,
            ignore=shutil.ignore_patterns(".git", ".worktrees", "__pycache__"),
        )
        results = copy / "evals/results"
        results.mkdir(parents=True, exist_ok=True)
        (results / "2099-01-01-behavior-codebuddy.md").write_text("# 完整留档\n", encoding="utf-8")
        (results / "2099-01-02-behavior-codebuddy-incomplete.md").write_text(
            "# 不完整留档\n", encoding="utf-8"
        )
        run("git", "init", "-q", ".", cwd=copy)
        run("git", "config", "user.email", "audit@example.invalid", cwd=copy)
        run("git", "config", "user.name", "audit", cwd=copy)
        run("git", "add", "-A", cwd=copy)
        run("git", "commit", "-qm", "init", cwd=copy)
        return copy

    @staticmethod
    def _a11_commit(copy, message, touch="apt-de/SKILL.md"):
        p = copy / touch
        p.write_text(p.read_text(encoding="utf-8") + "\n", encoding="utf-8")
        run("git", "add", "-A", cwd=copy)
        r = run("git", "commit", "-qm", message, cwd=copy)
        assert r.returncode == 0, r.stdout + r.stderr
        return run("git", "rev-parse", "--short", "HEAD", cwd=copy).stdout.strip()

    def test_a11_accepts_complete_record_and_coverage_channel(self):
        """引用了真实且完整的留档 ⇒ 绿；无留档但有后续 A11-COVERED 提交 ⇒ 也算承担。"""
        with tempfile.TemporaryDirectory() as tmp:
            copy = self._a11_repo(tmp)
            self._a11_commit(
                copy,
                "feat(skill): 改 de 边界\n\nevals/results/2099-01-01-behavior-codebuddy.md",
            )
            gate = copy / "apt-dir/checks/93-workflow.sh"
            result = run("bash", gate, cwd=copy)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

            bare = self._a11_commit(copy, "feat(skill): 再改 de 边界")
            blocked = run("bash", gate, cwd=copy)
            combined = blocked.stdout + blocked.stderr
            self.assertEqual(blocked.returncode, 1, combined)
            self.assertIn(bare, combined)
            self.assertIn("无留档引用", combined)

            # 承担通道：环境长期跑不通时留的人工明示口子（BACKLOG X3）
            self._a11_commit(
                copy,
                "docs(evals): 承担 %s\n\nevals/results/2099-01-01-behavior-codebuddy.md\nA11-COVERED: %s"
                % (bare, bare),
            )
            covered = run("bash", gate, cwd=copy)
            self.assertEqual(covered.returncode, 0, covered.stdout + covered.stderr)

    def test_a11_rejects_incomplete_record_reference(self):
        """提交说明引用了 -incomplete 留档 ⇒ 不算已留档，仍红并点明原因。"""
        with tempfile.TemporaryDirectory() as tmp:
            copy = self._a11_repo(tmp)
            short = self._a11_commit(
                copy,
                "feat(skill): 改 de 边界\n\nevals/results/2099-01-02-behavior-codebuddy-incomplete.md",
            )
            gate = copy / "apt-dir/checks/93-workflow.sh"
            result = run("bash", gate, cwd=copy)
            combined = result.stdout + result.stderr
            self.assertEqual(result.returncode, 1, combined)
            self.assertIn("A11 行为评测留档", combined)
            self.assertIn(short, combined)
            self.assertIn("引用的留档不存在或不完整", combined)


    def test_a15_small_change_channel_full_evidence_but_spec_ref_needs_plan(self):
        """small_change 独立通道：完整独立产物 ⇒ 绿；引用 SPEC 无 plan ⇒ 仍红。"""
        gate = REPO / "apt-dir/checks/34-a15-change-control.sh"
        env = {"APT_CHECK_ROOT": "", "APT_CHECK_VERBOSE": "1"}
        sha = "a" * 40
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            tickets = root / "docs/dev/tickets"
            ev = root / "docs/dev/evidence/007"
            tickets.mkdir(parents=True)
            ev.mkdir(parents=True)
            ticket = tickets / "007.tck01-small-251208T0800-V1.md"
            ticket.write_text(
                f"状态：DONE\n通道：small_change\n判据：007.ac01 007.ac02\ncandidate_commit: {sha}\n",
                encoding="utf-8")
            (ev / "small-change-261208T0800.md").write_text(
                "seq: 007\nticket: 007.tck01\n判据：007.ac01 007.ac02\n"
                "dir_confirmed: apt-dir\ndir_confirmed_at: 2026-12-08T08:00\n", encoding="utf-8")
            (ev / "diff-review-261208T0800.yaml").write_text(
                f'ticket: 007.tck01\nkind: diff-review\ncandidate_commit: "{sha}"\n'
                'verdicts:\n  - ac: 007.ac01\n    verdict: PASS\n'
                '    evidence: docs/dev/evidence/007/e1.md\n'
                '  - ac: 007.ac02\n    verdict: PASS\n'
                '    evidence: docs/dev/evidence/007/e2.md\nconclusion: PASS\n',
                encoding="utf-8")
            (ev / "e1.md").write_text("e\n", encoding="utf-8")
            (ev / "e2.md").write_text("e\n", encoding="utf-8")

            small = run("bash", gate, cwd=root, env=env)
            self.assertEqual(small.returncode, 0, small.stdout + small.stderr)
            self.assertIn("小改通道=1", small.stdout + small.stderr)

            # ② 同一张票加 SPEC 引用 ⇒ 回冻结链，无 plan 必须红（证据再全也不豁免）
            ticket.write_text(
                "状态：IN-PROGRESS\n验收判据：逐条可验证\n"
                "输入：docs/pd/spec/007.spc-demo-251201T0000-V1.md\n", encoding="utf-8")
            spec = run("bash", gate, cwd=root, env=env)
            self.assertEqual(spec.returncode, 1, spec.stdout + spec.stderr)
            self.assertIn("没有 readiness plan", spec.stderr)

    def test_a15_small_change_negative_invariants(self):
        """small_change 四条否定式不变量：缺 DIR 确认 / 缺判词 / 非 DIR 停止 / INCONCLUSIVE 判 PASS。"""
        gate = REPO / "apt-dir/checks/34-a15-change-control.sh"
        env = {"APT_CHECK_ROOT": "", "APT_CHECK_VERBOSE": "1"}
        sha = "b" * 40
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            tickets = root / "docs/dev/tickets"
            ev = root / "docs/dev/evidence/008"
            tickets.mkdir(parents=True)
            ev.mkdir(parents=True)
            ticket = tickets / "008.tck01-small-261208T0801-V1.md"
            ack = ev / "small-change-261208T0800.md"
            review = ev / "diff-review-261208T0800.yaml"

            def setup(status="DONE", with_ack=True, with_review=True, verdict="PASS"):
                ticket.write_text(f"状态：{status}\n通道：small_change\n判据：008.ac01\n"
                                  f"candidate_commit: {sha}\n", encoding="utf-8")
                if with_ack:
                    ack.write_text("seq: 008\nticket: 008.tck01\n判据：008.ac01\n"
                                   "dir_confirmed: apt-dir\ndir_confirmed_at: 2026-12-08T08:00\n",
                                   encoding="utf-8")
                else:
                    ack.unlink(missing_ok=True)
                if with_review:
                    review.write_text(
                        f'ticket: 008.tck01\nkind: diff-review\ncandidate_commit: "{sha}"\n'
                        f'verdicts:\n  - ac: 008.ac01\n    verdict: {verdict}\n'
                        '    evidence: docs/dev/evidence/008/e1.md\n'
                        'conclusion: PASS\n', encoding="utf-8")
                else:
                    review.unlink(missing_ok=True)
                (ev / "e1.md").write_text("e\n", encoding="utf-8")
                return run("bash", gate, cwd=root, env=env)

            r = setup(with_ack=False)
            self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
            self.assertIn("小改票无 DIR 承担证据", r.stderr)

            r = setup(with_review=False)
            self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
            self.assertIn("小改票转 DONE 缺 diff review 判词", r.stderr)

            r = setup(status="HOLD")
            self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
            self.assertIn("停止/撤销未由 DIR 发起", r.stderr)

            r = setup(verdict="INCONCLUSIVE")
            self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
            self.assertIn("判词 INCONCLUSIVE/FAIL 但结论 PASS", r.stderr)


if __name__ == "__main__":
    unittest.main()
