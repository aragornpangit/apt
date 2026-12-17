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
    for key in ("APT_CHECK_ROOT", "APT_SKILLS_DIR", "APT_RATCHET_BASE",
                "APT_RATCHET_BASE_YAML", "APT_CONTRACT_YAML"):
        merged.pop(key, None)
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


# 全量 check-apt 在本仓约 26s；以下用例对「未被改写的 REPO」重复跑同一条门，
# 缓存避免重复耗时。前提是这些用例都不改写受跟踪文件。
@lru_cache(maxsize=2)
def baseline_check(verbose=False):
    args = ["bash", CHECK]
    if verbose:
        args.append("--verbose")
    args.append(REPO)
    # 无 git 基线的临时检出不能依赖宿主 env 偶然补基线；显式指向仓内当前契约，
    # A3c 才有一段真判据可跑（同时保证不继承外部的 APT_CHECK_ROOT/APT_SKILLS_DIR）。
    env = {
        "APT_RATCHET_BASE_YAML": str(REPO / "apt-dir/apt_contract.yaml"),
        "APT_SKILLS_DIR": str(REPO),
        "APT_CHECK_ROOT": str(REPO),
    }
    return run(*args, env=env)


BASELINE_ENV_KEYS = (
    "APT_CHECK_ROOT", "APT_SKILLS_DIR", "APT_RATCHET_BASE",
    "APT_RATCHET_BASE_YAML", "APT_CONTRACT_YAML", "APT_CHECK_VERBOSE",
)


def isolated_run(*args, cwd=REPO, env=None):
    """跑门/脚本时不继承宿主的根、技能目录、基线等变量；调用方只给必要的值。"""
    clean = {key: "" for key in BASELINE_ENV_KEYS}
    if env:
        clean.update(env)
    return run(*args, cwd=cwd, env=clean)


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

        判别门要选「只在全量面」的那道（A7 文档链接门）。
        A3/A3b/A3c/A6d/A7 虽不在 runtime_ids，但 90-structure.sh 同时登记了 runtime id，
        文件级筛选会把整道门跑起来；不能拿门内的小节名当全量专属判别。
        A9 在专属脚本 25-ci-yaml.sh，runtime 面不入选该脚本，verbose 看不到其门头。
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
            # A9 是真正的全量专属门：其脚本 25-ci-yaml.sh 不在 runtime 面。
            self.assertIn("== A9)", default.stdout)
            # 显式 --runtime：降回开工门面（安装提速的显式选择）。
            target2 = Path(tmp) / "project-runtime"
            run("bash", INIT, target2, "--no-check")
            rt = run("bash", INSTALL, target2, "--harness", "codebuddy", "--profile", "full",
                     env={"APT_INSTALL_CHECK_ARGS": "--runtime", "APT_CHECK_VERBOSE": "1"})
            self.assertEqual(rt.returncode, 0, rt.stdout + rt.stderr)
            # 90-structure.sh 全文件运行时 A6d/A7 门头与正文都会泄漏；A9 的脚本
            # 25-ci-yaml.sh 不含 runtime id，runtime 面根本不加载，方可作判别。
            self.assertNotIn("== A9)", rt.stdout)
            self.assertNotIn("OK   .gitlab-ci.yml 可解析", rt.stdout)
            # 非法值必须 rc=2，不能静默降级。
            bad = run("bash", INSTALL, Path(tmp) / "bad", "--harness", "codebuddy",
                      env={"APT_INSTALL_CHECK_ARGS": "--bogus"})
            self.assertEqual(bad.returncode, 2, bad.stdout + bad.stderr)
            self.assertIn("只支持", bad.stderr)

    def installed_check(self, target, skills, *args):
        return run(
            "bash",
            target / "apt-dir/scripts/check-apt.sh",
            *args,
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
        """默认运行面只跑 runtime_ids 命中的门，ALL_PASS 必须保留。"""
        result = run(
            "bash", CHECK, "--runtime", "--verbose", REPO,
            env={
                # A3c 的 git 基线在无 .git 的仓外副本里不可得；显式文件基线
                # （与 baseline_check() 同口径）只恢复可比基线，不改门的语义。
                "APT_RATCHET_BASE_YAML": str(REPO / "apt-dir/apt_contract.yaml"),
                "APT_SKILLS_DIR": str(REPO),
            },
        )
        self.assert_pass(result)
        self.assertIn("== A1)", result.stdout)
        self.assertIn("== A6i)", result.stdout)

    def test_thin_kit_defaults_are_locked(self):
        """瘦身锁：单一 3 阶段路径、必用技能只留本职、闭包上限不得再涨。"""
        contract = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text())
        self.assertEqual(contract["profiles"]["default"], "lean")
        # 2026-12-16 lean 默认档：6 角色（无 PDE/AE/TE）；standard 只留核心 4 角色。
        self.assertEqual(
            contract["profiles"]["lean"]["roles"],
            ["apt-dir", "apt-dm", "apt-am", "apt-de", "apt-tm", "apt-spec-reviewer"],
        )
        self.assertEqual(
            contract["profiles"]["standard"]["roles"],
            ["apt-dir", "apt-dm", "apt-de", "apt-spec-reviewer"],
        )
        self.assertEqual(contract["profile_addons"].get("device"), ["apt-tm", "apt-te"])
        rs = contract["third_party_skills"]["role_skills"]
        self.assertEqual(rs["apt-dir"], ["grilling", "to-spec"])
        self.assertEqual(rs["apt-dm"], ["to-tickets", "implement-spec"])
        # 2026-12-15：implement 会调用 code-review，pi 白名单必须显式授予，不能只靠可读路径。
        self.assertEqual(rs["apt-de"], ["implement", "tdd", "code-review"])
        self.assertEqual(rs["apt-am"], [])
        self.assertEqual(rs["apt-tm"], [], "TM 不得把 handoff 当必用技能")
        self.assertEqual(contract["closure_budgets"]["pane_max"], 200)
        self.assertEqual(contract["closure_budgets"]["subagent_max"], 200)

    def test_skill_entries_are_small_and_have_no_forced_startup(self):
        # 角色清单从契约读，不 glob 磁盘：磁盘上未登记的 WIP 技能目录（如尚未纳入契约的
        # 新角色）会把这个断言变成“谁先建目录谁弄红 CI”，而登记与否由契约 A2 管。
        declared = yaml.safe_load(
            (REPO / "apt-dir/apt_contract.yaml").read_text()
        )["skills"]
        entries = sorted(REPO / role / "SKILL.md" for role in declared)
        self.assertEqual(len(entries), len(declared))
        self.assertLessEqual(sum(len(p.read_text().splitlines()) for p in entries), 300)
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

    def test_third_party_explicit_only_and_role_skills_are_well_formed(self):
        # 2026-12-14 回归锁（CI #399/#403 job 1868 根因）：`914f7f7` 把 `implement-spec` 加进
        # `names` + `role_skills[apt-dm]`，却漏了 `explicit_only` —— 而
        # scripts/install-third-party-skills.sh 的 resolve_src() **只对 explicit_only 生成解锁副本**，
        # 于是 `~/.agents/skills-unlocked` 永不建它、4 个 harness 落点恒 MISS、thirdparty job 恒红，
        # matrix 套件 `apt-dm × pi-coding-agent/codebuddy` 两例 FAIL。
        # 这里只锁结构不锁清单：两道清单必须都是 `names` 的子集，且 role_skills（必用，缺了
        # 做不了本职）也必须落在 `names` 里。**上游带隐藏标记的技能未进 explicit_only 仍无人拦**
        # （上游正本不在仓内，无法机检），只能靠 tests/test_matrix_herdr_thirdparty.sh 的落点断言兜底。
        contract = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text())
        tp = contract["third_party_skills"]
        names = set(tp["names"])
        explicit = set(tp["explicit_only"])
        self.assertLessEqual(explicit, names, "explicit_only 含 names 未列的技能")
        role_skills = {s for lst in (tp.get("role_skills") or {}).values() for s in (lst or [])}
        self.assertLessEqual(role_skills, names,
                             "role_skills 里的必用技能未进 names（永不落点）")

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
        self.assertIn("code-review", actual)

    def test_canonical_docs_follow_contract_surfaces(self):
        """公开入口与正典必须跟随契约，不保留已退役的 add-on/旧命名口径。"""
        contract = yaml.safe_load(
            (REPO / "apt-dir/apt_contract.yaml").read_text(encoding="utf-8")
        )
        standard = " ".join(role.removeprefix("apt-")
                             for role in contract["profiles"]["standard"]["roles"])
        addons = set(contract["profile_addons"])

        readme = (REPO / "README.md").read_text(encoding="utf-8")
        quickstart = (REPO / "QUICKSTART.md").read_text(encoding="utf-8")
        design = (REPO / "DESIGN.md").read_text(encoding="utf-8")
        self.assertIn("standard：" + "/".join(standard.split()), readme)
        # 2026-12-16：device add-on 归位（TM+TE），公开入口必须写明；旧 te/tm 独立键仍不得出现。
        self.assertIn("--with device", quickstart)
        addon_line = next(
            line for line in quickstart.splitlines()
            if line.startswith("`--with` 可组合：")
        )
        # 只取第一个句号前的组合声明，句末的「无 tm/te 独立键」说明不算。
        addon_names = addon_line.split("。", 1)[0]
        self.assertEqual(
            set(re.findall(r"`([^`]+)`", addon_names)) - {"--with"},
            addons,
        )
        self.assertIn("device", addons)

        naming = (REPO / "apt-dir/team/04-naming.md").read_text(encoding="utf-8")
        self.assertEqual(naming.count("| SPEC |"), 1)
        self.assertNotIn("{seq}.ac{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.md", naming)
        self.assertNotIn("SPEC 名使用 `{seq}.ac{NN}`", naming)
        self.assertNotIn("ana 继承父 ticket", naming)
        self.assertNotIn("SPEC 与 SPEC", naming)

        dirs = (REPO / "apt-dir/team/05-dirs.md").read_text(encoding="utf-8")
        self.assertNotIn("产品需求（DIR 写入）", dirs)
        self.assertIn("技术规格（PDE 写入）", dirs)
        workflow = (REPO / "apt-dir/team/06-workflow.md").read_text(encoding="utf-8")
        self.assertNotIn("实验协议", workflow)
        discipline = (REPO / "apt-dir/team/07-discipline.md").read_text(encoding="utf-8")
        self.assertNotIn("DIR 已批的 readiness", discipline)
        self.assertNotIn("SPEC 级终审 → merge", discipline)
        quick_delivery = next(
            line for line in quickstart.splitlines()
            if line.startswith("3. **评审与交付**")
        )
        self.assertIn("条件", quick_delivery)

    def test_codex_third_party_subagent_status_records_current_probe(self):
        """2026-12-15 实测：unv-ty + deepseek-v4.1-flash-1017 可完成 subagent 闭环。"""
        backlog = (REPO / "apt-dir/harness/BACKLOG.md").read_text(encoding="utf-8")
        codex = (REPO / "apt-dir/harness/codex.md").read_text(encoding="utf-8")
        for body in (backlog, codex):
            self.assertIn("2026-12-15", body)
            self.assertIn("unv-ty", body)
            self.assertIn("deepseek-v4.1-flash-1017", body)
            self.assertIn("subagent", body)
        self.assertIn("可以完成原生 `spawn_agent` 闭环", codex)
        self.assertIn("**DONE（2026-12-15）**", backlog)
        self.assertNotIn("第三方网关 = `spawn_agent` 结构性不可用", codex)

    def test_changelog_keeps_current_history_small(self):
        """当前 CHANGELOG 只保留近期版本，旧版本进入归档。"""
        changelog = REPO / "apt-dir/CHANGELOG.md"
        archive = REPO / "docs/history/CHANGELOG-archive.md"
        self.assertLessEqual(len(changelog.read_text(encoding="utf-8").splitlines()), 80)
        self.assertTrue(archive.is_file())
        self.assertIn("CHANGELOG-archive.md", changelog.read_text(encoding="utf-8"))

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
        """standard 装 5 角色（2026-12-07 起含常驻 TM）；full 装完整角色集，含 TE。"""
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "proj"
            skills = target / ".codebuddy/skills"
            std = run(
                "bash", INSTALL, target, "--profile", "standard", "--harness", "codebuddy",
                "--with", "pde",
                env={"APT_INSTALL_CHECK_ARGS": "--runtime"},
            )
            self.assertEqual(std.returncode, 0, std.stdout + std.stderr)
            for r in ("apt-dir", "apt-dm", "apt-de", "apt-spec-reviewer", "apt-pde"):
                self.assertTrue((skills / r / "SKILL.md").is_file(), r)
            for r in ("apt-am", "apt-ae", "apt-tm", "apt-te", "reverse-engineer-anything"):
                self.assertFalse((skills / r).exists(), r)
            self.assertEqual((target / "apt-dir/.apt-profile").read_text().strip(), "standard")
            self.assertEqual((target / "apt-dir/.apt-addons").read_text().strip(), "pde")

            full = run(
                "bash", INSTALL, target, "--profile", "full", "--harness", "codebuddy",
                env={"APT_INSTALL_CHECK_ARGS": "--runtime"},
            )
            self.assertEqual(full.returncode, 0, full.stdout + full.stderr)
            for r in ("apt-dir", "apt-dm", "apt-am", "apt-pde", "apt-de", "apt-ae",
                      "apt-spec-reviewer", "apt-tm", "apt-te"):
                self.assertTrue((skills / r).exists(), r)
            self.assertEqual((target / "apt-dir/.apt-profile").read_text().strip(), "full")

            back = run(
                "bash", INSTALL, target, "--profile", "standard", "--harness", "codebuddy",
                env={"APT_INSTALL_CHECK_ARGS": "--runtime"},
            )
            # 回退 standard 本体后 apt-pde 被清掉；按 07R 返工口径，未装 PDE 时
            # A6i PDE 侧断言按档跳过，安装应绿，不能拿旧无条件断言当红例。
            self.assertEqual(back.returncode, 0, back.stdout + back.stderr)
            # apt-tm 自 2026-12-07 起属 standard 本体，回退档位时不得被清掉。
            for r in ("apt-am", "apt-ae", "apt-pde", "apt-tm", "apt-te"):
                self.assertFalse((skills / r).exists(), r)

    def test_standard_profile_addons_compose_and_cleanup(self):
        """Standard 可按需叠加角色；apt-roles/apt-addons 必须反映实际安装面。"""
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "proj"
            skills = target / ".codebuddy/skills"
            # 04 后 A6i 对研发链即使 research add-on 也会读取 apt-pde；
            # 本测试只验落盘角色与 apt-addons，单列检查落点，不让无关门遮蔽角色断言。
            env = {"APT_INSTALL_CHECK_ARGS": "--runtime"}
            args = [
                "bash", INSTALL, target, "--profile", "standard",
                "--harness", "codebuddy", "--with", "pde,research",
            ]
            added = run(*args, env=env)
            self.assertEqual(added.returncode, 0, added.stdout + added.stderr)
            for role in ("apt-dir", "apt-dm", "apt-de", "apt-am", "apt-ae"):
                self.assertTrue((skills / role).exists(), role)
            self.assertTrue((skills / "apt-pde").exists())
            for role in ("apt-tm", "apt-te"):
                self.assertFalse((skills / role).exists(), role)
            self.assertEqual(
                (target / "apt-dir/.apt-addons").read_text().replace(",", " ").split(),
                ["pde", "research"],
            )
            self.assertEqual(
                (target / "apt-dir/.apt-roles").read_text().split(),
                ["apt-dir", "apt-dm", "apt-de", "apt-spec-reviewer",
                 "apt-pde", "apt-am", "apt-ae"],
            )

            # 回退到 standard 本体仍缺 apt-pde；A6i PDE 侧按档跳过，安装应绿。
            # 这里只验角色/清单回退的落盘事实，不把红门当假绿。
            back = run(
                "bash", INSTALL, target, "--profile", "standard",
                "--harness", "codebuddy", env=env,
            )
            self.assertEqual(back.returncode, 0, back.stdout + back.stderr)
            for role in ("apt-am", "apt-ae", "apt-pde", "apt-tm", "apt-te"):
                self.assertFalse((skills / role).exists(), role)
            self.assertEqual(
                (target / "apt-dir/.apt-addons").read_text().replace(",", " ").split(),
                [],
            )
            self.assertEqual(
                (target / "apt-dir/.apt-roles").read_text().split(),
                ["apt-dir", "apt-dm", "apt-de", "apt-spec-reviewer"],
            )

    def test_profile_addon_errors_are_explicit(self):
        """退役档位与未知 add-on 必须早失败，不能静默装成错误的角色面。"""
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "proj"
            for retired in ("lab",):
                bad = run(
                    "bash", INSTALL, target, "--profile", retired,
                    "--harness", "codebuddy",
                )
                self.assertEqual(bad.returncode, 2, bad.stdout + bad.stderr)
                self.assertIn("want lite|lean|standard|full", bad.stderr)

            unknown = run(
                "bash", INSTALL, target, "--profile", "standard",
                "--harness", "codebuddy", "--with", "does-not-exist",
            )
            self.assertEqual(unknown.returncode, 2, unknown.stdout + unknown.stderr)
            self.assertIn("unknown addon: does-not-exist", unknown.stderr)

    def test_lean_profile_defaults_and_rejects_reintroduced_roles(self):
        """默认 lean 档装 6 角色（无 PDE/AE/TE），并拒绝会回潮这三个角色的 --with。"""
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "proj"
            skills = target / ".codebuddy/skills"
            env = {"APT_INSTALL_CHECK_ARGS": "--runtime"}
            raw = run("bash", INSTALL, target, "--harness", "codebuddy", env=env)
            self.assertEqual(raw.returncode, 0, raw.stdout + raw.stderr)
            expected = ["apt-dir", "apt-dm", "apt-am", "apt-de", "apt-tm",
                        "apt-spec-reviewer"]
            self.assertEqual(
                (target / "apt-dir/.apt-profile").read_text().strip(), "lean")
            self.assertEqual(
                (target / "apt-dir/.apt-roles").read_text().split(), expected)
            for role in expected:
                self.assertTrue((skills / role / "SKILL.md").is_file(), role)
            for role in ("apt-pde", "apt-ae", "apt-te"):
                self.assertFalse((skills / role).exists(), role)
            for addon in ("pde", "ae", "research", "device"):
                bad = run("bash", INSTALL, target, "--harness", "codebuddy",
                          "--profile", "lean", "--with", addon, env=env)
                self.assertEqual(bad.returncode, 2, addon + ": " + bad.stdout + bad.stderr)
                self.assertIn("lean addon not allowed", bad.stderr, addon)
            # 显式 --profile lean 与默认一致；--profile standard 仍可组合 pde。
            explicit = run("bash", INSTALL, target, "--harness", "codebuddy",
                           "--profile", "lean", "--with", "am", env=env)
            self.assertEqual(explicit.returncode, 0, explicit.stdout + explicit.stderr)
            self.assertEqual(
                (target / "apt-dir/.apt-roles").read_text().split(), expected)

    def test_profiles_are_declared(self):
        contract = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text())
        self.assertEqual(contract["profiles"]["default"], "lean")
        self.assertEqual(set(contract["profiles"]), {"default", "lite", "lean", "standard", "full"})
        self.assertEqual(
            contract["profiles"]["full"]["roles"],
            ["apt-dir", "apt-dm", "apt-am", "apt-pde", "apt-de", "apt-ae",
             "apt-tm", "apt-te", "apt-spec-reviewer"],
        )
        self.assertIn("evidence", contract["profiles"]["full"]["artifacts"])
        self.assertEqual(contract["skills"]["apt-te"]["subagent_of"], "apt-tm")
        self.assertEqual(contract["skills"]["apt-te"]["dispatch"], "subagent")
        # 2026-12-16 瘦身：lean 默认 6 角色（删 PDE/AE/TE）；standard 核心 4 角色。
        self.assertEqual(contract["profiles"]["lean"]["roles"],
                         ["apt-dir", "apt-dm", "apt-am", "apt-de", "apt-tm",
                          "apt-spec-reviewer"])
        self.assertEqual(contract["profiles"]["standard"]["roles"],
                         ["apt-dir", "apt-dm", "apt-de", "apt-spec-reviewer"])
        self.assertEqual(
            contract["profile_addons"],
            {
                "pde": ["apt-pde"],
                "am": ["apt-am"],
                "ae": ["apt-ae"],
                "research": ["apt-am", "apt-ae"],
                "device": ["apt-tm", "apt-te"],
            },
        )
        for retired in ("tl", "testleader", "te", "tm"):
            self.assertNotIn(retired, contract["profile_addons"])
        self.assertNotIn("testleader", contract["profile_addons"])
        for profile in ("lean", "standard", "full"):
            self.assertEqual(contract["profiles"][profile]["issue_tracking"], "optional")
            self.assertEqual(contract["profiles"][profile]["handoff"], "on_demand")
        self.assertEqual(contract["lite_skill"]["name"], "apt-lite")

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
            "验证：apt-dir/checks/31-a11-artifact-schema.sh\n"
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
                "bash", REPO / "apt-dir/checks/31-a11-artifact-schema.sh",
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
                "bash", REPO / "apt-dir/checks/31-a11-artifact-schema.sh",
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
            "验证：apt-dir/checks/31-a11-artifact-schema.sh\n"
        )
        ticket_name = "002.tck01-reopen-251207T1000-V1.md"

        def check(status_line):
            with tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                tickets = root / "docs/dev/tickets"
                tickets.mkdir(parents=True)
                (tickets / ticket_name).write_text(base + status_line, encoding="utf-8")
                return run(
                    "bash", REPO / "apt-dir/checks/31-a11-artifact-schema.sh",
                    env={"APT_CHECK_ROOT": str(root), "APT_CHECK_VERBOSE": "1"},
                )

        # ① REOPEN 合法：失败候选 commit + 指回判词的原因。
        legal = check(
            "状态：REOPEN\n"
            + f"candidate_commit: {sha}\n"
            + f"reopen_reason: apt-spec-reviewer 判 FAIL，判词见 review_commit {sha}\n"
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
        self.assertNotIn("批 SPEC", contract["hermes_index"]["apt-dir"])
        self.assertEqual(units["apt-dm"]["primary"], ["{seq}.tck{NN}"])
        self.assertEqual(units["apt-dm"]["delivery_unit"], "spec")
        self.assertEqual(units["apt-de"]["primary"], ["{seq}.tck{NN}"])
        self.assertEqual(units["apt-de"]["commit_granularity"], "ticket")
        self.assertEqual(units["apt-spec-reviewer"]["primary"], ["{seq}.tck{NN}"])
        self.assertEqual(units["apt-spec-reviewer"]["session_scope"], "spec_tickets")
        self.assertEqual(units["apt-spec-reviewer"]["container_unit"], "{seq}.spc-*")
        self.assertEqual(units["apt-spec-reviewer"]["verdict_unit"], "{seq}.tck{NN}")
        self.assertEqual(
            set(units["apt-spec-reviewer"]["verdict_values"]),
            {"PASS", "FAIL", "INCONCLUSIVE"},
        )
        self.assertEqual(delivery["name"], "spec")
        self.assertEqual(delivery["scope"], "same_spec")
        self.assertFalse(delivery["business_unit"])
        self.assertEqual(delivery["review_set"]["scope"], "all_tickets_under_spec")
        self.assertEqual(delivery["review_set"]["field"], "review_set")
        self.assertEqual(delivery["review_set"]["freeze"], "after_review_start")
        self.assertEqual(delivery["author_self_check"]["actor"], "apt-de")
        self.assertFalse(delivery["author_self_check"]["writes_verdict"])
        self.assertEqual(delivery["independent_review"]["role"], "apt-spec-reviewer")
        self.assertEqual(delivery["independent_review"]["dispatcher"], "apt-dm")
        self.assertEqual(delivery["independent_review"]["session"], "fresh_initial_reuse_for_rework")
        self.assertEqual(delivery["independent_review"]["rework_context"], "same_session_reuse")
        self.assertEqual(delivery["independent_review"]["verdict"], "per_ticket")
        self.assertEqual(
            set(delivery["independent_review"]["outcomes"]),
            {"PASS", "FAIL", "INCONCLUSIVE"},
        )
        self.assertEqual(delivery["integration"]["branch"], "integration")
        self.assertEqual(delivery["integration"]["full_suite"], "once_per_spec")
        rb = delivery["independent_review"]["rework_breaker"]
        self.assertEqual(rb["max_rounds"], 2)
        self.assertEqual(set(rb["counted_outcomes"]), {"FAIL", "INCONCLUSIVE"})
        self.assertEqual(rb["on_exceed"], "escalate_to_dir")
        self.assertEqual(rb["ticket_state"], "BLOCKED")
        es = delivery["integration"]["early_smoke"]
        self.assertIs(es["allowed"], True)
        self.assertEqual(es["scope"], "per_spec")
        self.assertEqual(es["owner"], "apt-dm")
        self.assertEqual(es["command_source"], "spec.smoke")
        self.assertIs(es["replaces_post_merge_gate"], False)
        self.assertEqual(delivery["integration"]["cache"], "success_only")
        self.assertEqual(
            delivery["integration"]["cache_key"],
            ["tree_sha", "command", "tool_versions", "config_hash"],
        )
        self.assertEqual(delivery["delivery"]["merge"], "spec")
        self.assertEqual(delivery["delivery"]["push"], "once_per_spec")
        self.assertEqual(delivery["delivery"]["rollback"], "spec")
        # 07R(P0)：交付记录件已取消——旧字段/模板回潮必须红。
        self.assertNotIn("record", delivery["delivery"])
        self.assertNotIn("record_id_format", delivery["delivery"])
        self.assertNotIn("integration_record", contract["naming_contract"])
        self.assertFalse(any(
            "integration" in str(v) for v in contract["naming_contract"].values()))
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
            REPO / "apt-spec-reviewer/SKILL.md",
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
            # 06R 口径允许「同 SPEC」（07b-dispatch）与「同一 SPEC」两种等义写法。
            self.assertRegex(path.read_text(encoding="utf-8"), r"同(?:一)? SPEC", str(path))
        self.assertIn("3 阶段", docs[1].read_text(encoding="utf-8"))
        self.assertNotIn("5 阶段", docs[1].read_text(encoding="utf-8"))
        for path in docs[:4]:
            body = path.read_text(encoding="utf-8")
            self.assertNotIn("reviewTask", body, str(path))
            # 四份正典都必须声明独立评审角色 apt-spec-reviewer 与重派前的环境核对。
            self.assertIn("apt-spec-reviewer", body, str(path))
            self.assertIn("环境", body, str(path))

    def test_deprecated_tck_bundle_names_absent_from_live_tree(self):
        """旧交付单元名只允许留在负向检查、测试与历史归档里。"""
        deprecated = (
            "tckBundle", "ticket-batch", "tickets-one-go", "onego",
            "tck-onego", "tckbuddle", "tckbundle", "票据批次",
        )
        allowed = {
            REPO / "tests/test_apt.py",
            REPO / "apt-dir/checks/16-a6i-workflow.sh",
            REPO / "apt-dir/CHANGELOG.md",
        }
        suffixes = {".md", ".yaml", ".yml", ".sh", ".py", ".json"}
        for path in REPO.rglob("*"):
            if not path.is_file() or path.suffix not in suffixes:
                continue
            if path in allowed or "attic" in path.parts or "history" in path.parts \
                    or ".worktrees" in path.parts or ".git" in path.parts:
                continue
            # Claude Code 自建 worktree 落在 `.claude/` 下，不是项目发布内容；
            # 否则另一会话的 worktree 里保留的历史术语会让本树单测假红。
            if ".claude" in path.parts:
                continue
            body = path.read_text(encoding="utf-8", errors="ignore")
            for old in deprecated:
                self.assertNotIn(old, body, f"{path}: deprecated term {old}")

    def test_lite_profile_installs_only_single_agent_surface(self):
        """Lite 是单 agent 快速档：只装 apt-lite + assert-guard + 规范基线。"""
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "lite-project"
            raw = run("bash", INSTALL, target, "--profile", "lite", "--harness", "codebuddy")
            self.assertEqual(raw.returncode, 0, raw.stdout + raw.stderr)
            skills = target / ".codebuddy/skills"
            self.assertTrue((skills / "apt-lite/SKILL.md").is_file())
            self.assertFalse((skills / "apt-dm").exists())
            self.assertFalse((target / "apt-dir/checks").exists())
            self.assertFalse((target / "apt-dir/bin").exists())
            self.assertTrue((target / "apt-dir/scripts/assert-guard.sh").is_file())
            self.assertTrue((target / "apt-dir/requirements.txt").is_file())
            self.assertTrue((target / "apt-dir/references/python.md").is_file())
            text = (skills / "apt-lite/SKILL.md").read_text(encoding="utf-8")
            self.assertIn("assert-guard.sh", text)

    def test_lite_profile_rejects_with_addons(self):
        """Lite 没有角色组合：--with 必须被拒（exit 2），不静默忽略。"""
        with tempfile.TemporaryDirectory() as tmp:
            raw = run("bash", INSTALL, Path(tmp) / "p", "--profile", "lite", "--with", "pde")
            self.assertEqual(raw.returncode, 2, raw.stdout + raw.stderr)

    def test_lite_profile_is_declared_in_contract(self):
        """Lite 是档位而不是角色：技能面单列，安装命令必须可执行。"""
        contract = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text())
        self.assertEqual(contract["profiles"]["lite"]["roles"], [])
        self.assertEqual(contract["profiles"]["lite"]["skills"], ["apt-lite"])
        self.assertEqual(contract["lite_skill"]["name"], "apt-lite")
        self.assertEqual(contract["lite_skill"]["budget"], 2200)
        self.assertIn("<project-root>", contract["lite_skill"]["install"])
        # 预算不进 skill_budgets：apt-lite 不是角色，否则 A3c 会把它当角色涨价。
        self.assertNotIn("apt-lite", contract["skill_budgets"])
        self.assertIn("apt-lite/SKILL.md", contract["version_sources"])
        self.assertNotIn("apt-lite", contract.get("skills") or {})

    def test_public_cli_advertises_lite_install(self):
        """公开 help 与实际安装器必须接受同一档位集合。"""
        result = run("bash", REPO / "apt-dir/bin/apt", "help", "install")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("--profile lite|lean|standard|full", result.stdout)

    def test_rea_fully_decoupled_from_apt_ae(self):
        """2026-12-14 用户裁定：apt-ae 彻底解耦 REA。

        锁五个面：① 契约无 mcp_channels / vendored REA 残留；② 仓内无 vendored 目录；
        ③ 角色 SKILL.md 无 rea / reverse-engineer 引用；④ pi 子代理白名单无 reverse-engineer-anything；
        ⑤ full 安装不铺 REA 目录。任一回流即红。
        """
        contract = yaml.safe_load(
            (REPO / "apt-dir/apt_contract.yaml").read_text(encoding="utf-8")
        )
        tp = contract.get("third_party_skills") or {}
        self.assertEqual(tp.get("vendored") or [], [], "契约 vendored 应为空（REA 已移除）")
        self.assertEqual(contract.get("mcp_channels") or {}, {}, "mcp_channels 应为空")
        self.assertNotIn("mcp_channels_optional", contract, "可选 MCP 通道块不应残留")
        self.assertNotIn("rea_source_url", tp, "契约 rea_source_url 应删除")
        self.assertEqual(
            tp.get("role_skills", {}).get("apt-ae"), ["research"],
            "apt-ae 必用技能应只剩 research",
        )
        self.assertNotIn(
            "reverse-engineer-anything",
            (contract.get("pi_coding_agent_extra_skills") or {}).get("apt-ae", []),
        )
        # 磁盘面：仓根不得有 vendored 目录。
        self.assertFalse((REPO / "reverse-engineer-anything").exists(), "REA vendored 目录回流")
        # 角色正文与子代理模板不得再引用 REA。
        for rel in ("apt-ae/SKILL.md", "apt-am/SKILL.md",
                    "apt-dir/harness/pi-coding-agent-agents/apt-ae.md",
                    "apt-dir/harness/claudecode-agents/apt-ae.md",
                    "apt-dir/harness/codebuddy-agents/apt-ae.md"):
            text = (REPO / rel).read_text(encoding="utf-8").lower()
            self.assertNotIn("reverse-engineer-anything", text, rel)
            self.assertNotIn("`rea`", text, rel)
            if rel.endswith("pi-coding-agent-agents/apt-ae.md"):
                self.assertNotIn("mcp:rea", text, rel)
        # 安装面：full 档不铺 REA 目录。
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "no-rea-project"
            raw = run(
                "bash", INSTALL, target, "--harness", "codebuddy", "--profile", "full",
                env={"APT_INSTALL_CHECK_ARGS": "--runtime"},
            )
            self.assertEqual(raw.returncode, 0, raw.stdout + raw.stderr)
            skills = target / ".codebuddy/skills"
            self.assertFalse((skills / "reverse-engineer-anything").exists())
            self.assertTrue((skills / "apt-ae" / "SKILL.md").is_file())

    def test_named_agents_materialize_for_claudecode_and_codebuddy(self):
        """命名子代理两侧同构：.claude/agents 与 .codebuddy/agents 都按契约 role_tools 铺到目标。

        典型失效：源模板在仓里、生成器也跑过，但安装器没铺——子代理机制在目标项目里静默缺席，
        DM 只能退回一次性 subagent，工具面白名单（如 DE 白名单只给必需工具）形同虚设。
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
            # 断链断言在 90-structure.sh 的 A7；只选 A7 避免跑与该断言无关的其余门（测试提速）。
            result = self.installed_check(target, skills, "--id", "A7")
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
        """04 后 TM 是标准常驻 pane（收件箱合法）；TE 仍无收件箱，必须 rc=2。

        原断言「TM 地址已移除」是 04 前的旧拓扑：当前 send-msg.sh 明确允许 DIR↔TM，
        单测必须跟契约事实同向。改锁真正仍需拒绝的「TE 无收件箱」：有人若把 TE 加回
        comms 边或恢复旧 address，本用例立刻红；DIR↔TM 的正向边由相邻用例覆盖。
        """
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            body = root / "body.md"
            body.write_text("test\n", encoding="utf-8")
            te = "apt-te"
            for to, frm in ((te, "apt-dir"), ("apt-dir", te)):
                bad = run("bash", SEND, to, frm, "dispatch", body, "--worktree",
                          f"path:{root}", "--check-dir", cwd=root)
                self.assertEqual(bad.returncode, 2, bad.stdout + bad.stderr)
                self.assertIn("bad role: apt-te", bad.stdout + bad.stderr)

    def test_message_direction_dir_tm_and_dm_tm_are_linked(self):
        """DIR ↔ TM 双向（2026-12-07：测试线归产品侧）；DM ↔ TM 双向（2026-12-14 放开
        direct_dm_tm_allowed，测试结论可直达 DM）；AM 仍不直连 TM。派发边不变。"""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            body = root / "body.md"
            body.write_text("test\n", encoding="utf-8")
            for to, frm in (("apt-dir", "apt-tm"), ("apt-tm", "apt-dir")):
                ok = run("bash", SEND, to, frm, "report", body,
                         "--worktree", f"path:{root}", "--check-dir", cwd=root)
                self.assertEqual(ok.returncode, 0, f"{frm}->{to} " + ok.stdout + ok.stderr)
                self.assertEqual(ok.stdout.strip(), "OK")
            for to, frm in (("apt-dm", "apt-tm"), ("apt-tm", "apt-dm")):
                ok = run("bash", SEND, to, frm, "report", body,
                         "--worktree", f"path:{root}", "--check-dir", cwd=root)
                self.assertEqual(ok.returncode, 0, f"{frm}->{to} " + ok.stdout + ok.stderr)
                self.assertEqual(ok.stdout.strip(), "OK")
            for to, frm in (("apt-am", "apt-tm"), ("apt-tm", "apt-am")):
                bad = run("bash", SEND, to, frm, "report", body,
                          "--worktree", f"path:{root}", "--check-dir", cwd=root)
                self.assertEqual(bad.returncode, 2, f"{frm}->{to} " + bad.stdout + bad.stderr)
            # 2026-12-16 direct_message_edges 推广：DE↔TM、DE↔apt-spec-reviewer 只读/结论直连。
            for to, frm in (("apt-tm", "apt-de"), ("apt-de", "apt-tm"),
                            ("apt-spec-reviewer", "apt-de"), ("apt-de", "apt-spec-reviewer")):
                ok = run("bash", SEND, to, frm, "report", body,
                         "--worktree", f"path:{root}", "--check-dir", cwd=root)
                self.assertEqual(ok.returncode, 0, f"{frm}->{to} " + ok.stdout + ok.stderr)
                self.assertEqual(ok.stdout.strip(), "OK")
            # 派发边与写权不变：其余跨线仍拒。
            for to, frm in (("apt-dm", "apt-de"), ("apt-spec-reviewer", "apt-dm"),
                            ("apt-tm", "apt-spec-reviewer"), ("apt-dir", "apt-de"),
                            ("apt-de", "apt-am"), ("apt-de", "apt-de")):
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

    def test_review_has_local_style_baselines(self):
        """规范基线必须离线可读、带来源与许可证；评审不再联网检索规范。"""
        refs = REPO / "apt-de/references"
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
        de = (REPO / "apt-de/SKILL.md").read_text(encoding="utf-8")
        self.assertIn("check-apt.sh", de)
        self.assertIn("references/", de)
        self.assertNotIn("联网核对编码规范", de)

    # ---- 06R 删除旧 review-gate.sh 三段式门专属用例（迁移说明）----
    # 工单 06 已删 apt-dir/scripts/review-gate.sh，独立评审判据改由 A21
    # （checks/40-a21-review-verdict.sh）与 A22（scripts/review-verify.sh）承载。
    # 原 test_review_gate_blocks_lint_failure / _override_runs_without_installed_default_tool /
    # _reuses_only_exact_successful_test_results / _test_cache_rejects_inside_root_and_skips_overrides：
    #  lint/typecheck/test 三段执行、--cmd 覆盖、TEST_CACHE 命中/失效/失败不缓存都是被删脚本的
    #  私有实现，没有现存对等判据，整段删除；「无证据/非 PASS 不得判 PASS」的不变量由下方
    #  test_a21_review_verdict_rejects_inconclusive_pass_conclusion 继续机检（见其迁移注释）。

    def test_init_project_creates_research_and_product_dirs(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "project"
            # 本用例断言 init 的目录骨架，技能安装是无关副作用；
            # --skip-skills 连嵌套安装一并跳过，避免 A6i 与目录断言互相污染。
            result = run("bash", INIT, root, "--skip-skills")
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            for rel in ("docs/analysisDpt", "docs/pd/spec",
                        "docs/dev/tickets",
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

            # 这里只需要 init 建立产物目录；标准档安装尾部 A6i 与目录断言无关。
            init = run("bash", INIT, root, "--skip-skills")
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
            # launch 固定装默认 lean 档；A6i 按档跳过未装的 PDE/AE/TE 侧断言，
            # 安装应绿，hooks 安装器必须照常接 --root。
            result = run("bash", LAUNCH, root, "--skip-team",
                         env={"APT_INSTALL_CHECK_ARGS": "--runtime"})
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("[launch] 目标项目", result.stdout)
            self.assertIn("已启用 apt hooks", result.stdout)
            self.assertEqual(local_hooks(root).stdout.strip(), "apt-dir/hooks")
            self.assertEqual(local_hooks(REPO).stdout, before)

    def test_role_read_docs_use_absolute_script_paths(self):
        """DE 在 worktree 里按文档执行命令；文档不得给相对脚本路径。"""
        cases = {
            "apt-dir/team/02-runtime.md": ("harness-detect.sh", "runtime-detect.sh"),
            "apt-dir/team/07-discipline.md": ("check-apt.sh",),
            "apt-de/references/CHECKLIST.md": ("check-apt.sh",),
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

    # 06R 迁移说明：test_gate_reports_inconclusive_when_nothing_actually_ran 的
    #  rc=4/INCONCLUSIVE 不变量已在 apt check 的 exit_codes 契约门覆盖（0/1/2/3/4/5），
    #  旧 GATE 三段 SKIP 行为随 review-gate.sh 删除；test_gate_strict_turns_skip_into_failure
    #  的 --strict/--no-strict 与 --json 字段同样是已删脚本私有行为，整段删除。
    # GATE 探测与执行同解释器也是被删脚本的私有行为，整段删除（rc=2 假绿不得留）。

    # 06R 迁移说明：以下四个 shebang/基线用例（test_gate_detects_shebang_entry_without_extension、
    # test_gate_still_fails_shebang_entry_on_real_defect、
    # test_gate_ignores_non_executable_and_extless_shebang_cases、
    # test_gate_finds_baseline_in_copy_install_from_worktree_root）测的是已删 review-gate.sh 的
    # 语言探测与 lint 基线定位，没有现存对等判据；独立评审留证要求迁移到 A21/A22（见下方
    # test_a21_review_verdict_rejects_inconclusive_pass_conclusion 与 A22 判词校验），整段删除。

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

    # 06R 迁移说明：test_review_gate_worktree_without_paths_skips_test_stage 测的
    #  --paths/SKIP test 保护是被删 review-gate.sh 的私有实现；worktree 绝对路径解析仍由
    #  test_apt_paths_resolves_scripts_dir_inside_worktree 覆盖，本用例整段删除。

    def test_role_skills_do_not_use_unresolvable_relative_script_path(self):
        """worktree 内的角色不得再用裸相对路径调脚本 —— 那必然失效。

        审计发现：所有角色 SKILL.md 让子代理跑相对路径 `apt-dir/scripts/*.sh`，
        而 DE 的工作目录是独立 checkout，里面没有 apt-dir/ ⇒ 开工第一条命令就失败。

        判据只针对**在 worktree 内工作**的角色（de）：它们的 CWD 不含 apt-dir/。
        apt-dm / apt-dir 等在项目根工作的角色，相对路径可用，不在此断言范围内。
        """
        worktree_roles = ("apt-de",)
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
        code-review」照样 PASS；且 `research` 会被 `already` 顺带满足。
        """
        contract = yaml.safe_load(
            (REPO / "apt-dir/apt_contract.yaml").read_text(encoding="utf-8")
        )
        contract["third_party_skills"]["role_skills"]
        source = REPO / "apt-de/SKILL.md"
        backup = source.read_text(encoding="utf-8")
        # 把必用声明里的首个 tdd token 换成一个未声明技能（保留正文别处提及）。
        # 不锁技能列表顺序：契约新增必用技能时，样本仍只验证 A6f 读取「必用」声明子句。
        lines = backup.splitlines(keepends=True)
        for idx, line in enumerate(lines):
            if line.startswith("- 必用") and "`tdd`" in line:
                lines[idx] = line.replace("`tdd`", "`grilling`", 1)
                break
        stripped = "".join(lines)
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
            result = run("bash", CHECK, "--id", "A6f", REPO, env={"APT_SKILLS_DIR": str(skills)})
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
        a6i_path = REPO / "apt-dir/checks/16-a6i-workflow.sh"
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
        self.assertIn("tests/run_suite.py --fast", text)
        self.assertIn("tests/run_suite.py --slow", text)
        # 负控也必须由 CI 执行：2026-11-22 修 A1 样本写死 7.0.3 时发现，
        # 负控从 P1 起就没有任何 job 调用，门抓不到违规也无人知道。
        self.assertIn("run-negative.sh", text)

    def test_registry_check_fails_when_entry_is_malformed(self):
        """REG 门的 FAIL 必须真的让退出码非 0。

        回归：21-registry.sh 曾用 `echo | while`，while 跑在子 shell，bad 改的 fail
        传不回来 —— 屏幕打印「缺键」但 rc=0，check-all 照样 ALL_PASS。
        """
        import shutil

        with tempfile.TemporaryDirectory() as tmp:
            copy = Path(tmp) / "repo"
            shutil.copytree(
                REPO, copy,
                ignore=shutil.ignore_patterns(".git", ".worktrees", "__pycache__", ".mypy_cache", ".pytest_cache", ".ruff_cache"),
            )
            reg = copy / "apt-dir/checks/registry.yaml"
            text = reg.read_text(encoding="utf-8")
            self.assertIn("  desc: A2 技能 frontmatter 与声明清单\n", text)
            reg.write_text(
                text.replace("  desc: A2 技能 frontmatter 与声明清单\n", "", 1),
                encoding="utf-8",
            )
            result = run("bash", copy / "apt-dir/checks/21-registry.sh", cwd=copy)
            combined = result.stdout + result.stderr
            self.assertNotEqual(result.returncode, 0, combined)
            self.assertIn("缺键：desc", combined)

    def test_registry_check_rejects_duplicate_id(self):
        """REG 门断言「一个门 id 只属于一个文件」，重复即红。

        为什么要这条：ids 是 `--id` 与契约 runtime_ids 的唯一寻址键，可 21-registry.sh
        从 P1 门拆分起只校验文件↔条目一一对应，从不查 id 唯一性。后果有两层：
        ① 一个 id 被 2–3 个文件共享（A2 / A5 / A6e 各是），`--id A5` 会跑三门不相干的门；
        ② 更严重的是新门与旧门撞号时静默通过 —— 2026-12-07 合流时 32-a13-seq-lineage.sh
        与已合并的 32-a13-disposition.sh 号段与 id 双撞，两门共存了整轮，最后是人肉发现才改成 A19。
        有了这条断言，撞号在第一次跑门时就红，不依赖谁记得去比对 registry。
        """
        import shutil

        with tempfile.TemporaryDirectory() as tmp:
            copy = Path(tmp) / "repo"
            shutil.copytree(
                REPO, copy,
                ignore=shutil.ignore_patterns(".git", ".worktrees", "__pycache__", ".mypy_cache", ".pytest_cache", ".ruff_cache"),
            )
            reg = copy / "apt-dir/checks/registry.yaml"
            data = yaml.safe_load(reg.read_text(encoding="utf-8"))
            for entry in data["checks"]:
                if entry["file"] == "07-a5-harness.sh":
                    self.assertEqual(entry["ids"], ["A5"])  # 归纳后应为单元素
                    entry["ids"] = ["A5", "A4"]  # A4 属 90-structure.sh → 制造重复
            reg.write_text(
                yaml.safe_dump(data, allow_unicode=True, sort_keys=False),
                encoding="utf-8",
            )
            result = run("bash", copy / "apt-dir/checks/21-registry.sh", cwd=copy)
            combined = result.stdout + result.stderr
            self.assertNotEqual(result.returncode, 0, combined)
            self.assertIn("门 id 重复：A4", combined)
            self.assertIn("90-structure.sh", combined)
            self.assertIn("07-a5-harness.sh", combined)

    def test_registry_ids_are_unique_in_repo(self):
        """现网 registry 必须自身为绿：任何 id 都不许被两个文件声明。

        与上一条互为表里：上条证明门会红，这条守「门在仓库里实际是绿的」——
        否则有人为了让自己新门通过，会去关掉断言而不是换 id。
        判据是归属文件唯一：同一文件的多条负控样本合法（A21/A22 等），
        与 21-registry.sh:53-59 一样按文件集合去重。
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
                ignore=shutil.ignore_patterns(".git", ".worktrees", "__pycache__", ".mypy_cache", ".pytest_cache", ".ruff_cache"),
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
        self.assertNotIn("acceptance_criteria_owner", flow)
        self.assertEqual(flow["spec_owner"], "apt-pde")
        self.assertEqual(flow["standard_spec_owner"], "apt-dir")
        sw = flow["software_track_ac_signoff"]
        self.assertIs(sw["requires_tm_report"], False)
        self.assertEqual(set(sw["evidence"]), {
            "spec_reviewer_verdict_complete", "post_merge_gate_pass"})
        edges = flow["direct_message_edges"]
        self.assertEqual(edges["model"], "read_only_or_conclusion")
        self.assertIs(edges["dispatch_edges_unchanged"], True)
        pairs = {(e["from"], e["to"]) for e in edges["edges"]}
        self.assertTrue({("apt-dm", "apt-tm"), ("apt-de", "apt-tm"),
                         ("apt-de", "apt-spec-reviewer")} <= pairs)
        self.assertIn("to-spec", contract["third_party_skills"]["role_skills"]["apt-dir"])
        self.assertEqual(flow["tm"], "apt-tm")
        self.assertEqual(flow["verification_readiness_gate"], "33-a14-verification-readiness.sh")
        te = flow["test_execution"]
        self.assertEqual(te["role"], "apt-te")
        # 2026-12-07 用户裁定（最终）「测试线整条归产品侧」：DIR 派 TM、TM 派 TE，DM 不碰测试线。
        self.assertEqual(te["dispatcher"], "apt-tm")
        self.assertEqual(te["dispatcher_owner"], "apt-dir")
        self.assertEqual(te["resource_owner"], "apt-tm")
        self.assertEqual(flow["tl_dispatcher"], "apt-dir")
        self.assertEqual(te["testplan_verdict_owner"], "apt-te")
        self.assertEqual(set(te["testplan_verdict_values"]), {"PASS", "FAIL", "INCONCLUSIVE"})
        self.assertEqual(te["ticket_verdict_owner"], "apt-spec-reviewer")
        self.assertEqual(set(te["ticket_verdict_values"]), {"PASS", "FAIL", "INCONCLUSIVE"})
        self.assertTrue(te["default_enabled"])
        self.assertEqual(flow["worktree_creator"], "apt-dm")
        self.assertEqual(flow["te_worktree_creator"], "apt-tm")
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
            ("apt-dir", "DIR 不再审批"),
            ("apt-pde", "## 验收判据"),
            ("apt-dm", "DE 不自建 worktree"),
            ("apt-dm", "gitlab"),
            ("apt-de", "测试结束"),
            ("apt-de", "不得判 PASS"),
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
        self.assertEqual(naming["ticket"],
                         "{seq}.tck{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.md")
        self.assertEqual(naming["research"],
                         "{seq}.ana{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.md")
        # 2026-12-07：tp / tr 随 apt-tm 常驻重新启用；tc 同日再退役
        # （用例表并入计划正文，不再一用例一文件）。vrg 同日退役——readiness 并入
        # testplan 的第 1 节，故保留段里不再有它。
        self.assertEqual(set(naming["reserved"]),
                         {"ev", "tck", "ana", "spc", "tp", "tr"})
        self.assertEqual(naming["test_plan"],
                         "{seq}.tp{NN}-{slug}-{YYMMDD}T{HHMM}-V{N}.yaml")
        self.assertNotIn("verification_readiness", naming)
        self.assertEqual(naming["test_report"], "{seq}.tr{NN}")
        self.assertNotIn("test_case", naming)
        self.assertEqual(naming["dirs"], {
            "spec": "docs/pd/spec",
            "dev_root": "docs/dev",
            "ticket": "docs/dev/tickets",
            "research": "docs/analysisDpt",
            "test_plan": "docs/test/plan",
            "test_report": "docs/test/report",
        })
        doc = (REPO / "apt-dir/team/04-naming.md").read_text()
        for token in ("{seq}.spc", "{seq}.tck{NN}", "{seq}.ana{NN}",
                      "{YYMMDD}T{HHMM}",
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
        self.assertNotIn("docs/dev/analyst", matrix["artifact_dirs"])
        self.assertIn("{seq}.ana{NN}", (REPO / "apt-am/SKILL.md").read_text())

    def test_tm_and_te_are_standard_builtin_roles(self):
        """04 口径：TM/TE 均为标准内置角色，TE 是 TM 的子代理，不再是附加件。"""
        contract = yaml.safe_load((REPO / "apt-dir/apt_contract.yaml").read_text())
        for role in ("apt-tm", "apt-te"):
            self.assertIn(role, contract["skills"], "%s 是 04 后的内置角色" % role)
            self.assertTrue((REPO / role / "SKILL.md").is_file(), "%s 内置技能应落盘" % role)
            self.assertIn(role, contract["profiles"]["full"]["roles"])
        # 04 前把 TM 当旧角色逐字段删除的断言方向已失效：契约把 TM/TE 全登记为内置。
        self.assertEqual(contract["third_party_skills"]["role_skills"].get("apt-tm"), [])
        self.assertIn("apt-tm", contract.get("role_permissions") or {})
        self.assertNotIn("apt-tm", contract.get("role_tools") or {}, "TM 是常驻 pane，不申请执行工具")
        self.assertNotIn("apt-tm", contract.get("naming", {}).get("roles") or [], "TM 不是命名角色")
        self.assertIn("apt-tm", contract["skill_budgets"])
        self.assertIn("apt-tm", contract["profiles"]["full"]["roles"])
        # 2026-12-16 瘦身：TM/TE 归 device add-on，不再是 standard 本体。
        self.assertEqual(
            contract["profile_addons"].get("device"),
            ["apt-tm", "apt-te"],
        )
        self.assertNotIn("apt-tm", contract["profiles"]["standard"]["roles"])
        self.assertNotIn("apt-te", contract["profiles"]["standard"]["roles"])
        te = (REPO / "apt-te/SKILL.md").read_text(encoding="utf-8")
        self.assertIn("PASS", te)
        self.assertIn("FAIL", te)
        self.assertIn("INCONCLUSIVE", te)
        self.assertIn("不改产品代码", te)
        self.assertNotIn("device add-on", te)
        self.assertNotIn("Full/device", te)
        self.assertNotIn("Standard/Full", te)
        # 2026-12-07：TE 的派发者是 TM；写回 "仅由 apt-dm 派发" 即与 test_execution.dispatcher 冲突。
        self.assertIn("仅由 `apt-tm`", te)
        self.assertNotIn("仅由 `apt-dm` 派发", te)
        self.assertNotIn("test_contract", contract.get("workflow_contract") or {})
        self.assertEqual(contract["skills"]["apt-te"]["subagent_of"], "apt-tm")
        for rel in (
            "apt-dir/harness/pi-coding-agent-agents/apt-te.md",
            "apt-dir/harness/claudecode-agents/apt-te.md",
            "apt-dir/harness/codebuddy-agents/apt-te.md",
        ):
            template = (REPO / rel).read_text(encoding="utf-8")
            self.assertNotIn("device add-on", template, rel)
            self.assertNotIn("Full 内置", template, rel)
            self.assertNotIn("Standard 与 Full", template, rel)
        tm = (REPO / "apt-tm/SKILL.md").read_text(encoding="utf-8")
        handoff = (REPO / "apt-dir/team/03-comms.md").read_text(encoding="utf-8")
        optional = (REPO / "apt-dir/ops/optional-skills.md").read_text(encoding="utf-8")
        self.assertNotIn("必用 `handoff`", tm)
        self.assertIn("用户", handoff)
        self.assertIn("同一角色", handoff)
        self.assertIn("无必用", optional)
        self.assertEqual(contract["skills"]["apt-tm"]["kind"], "pane")
        self.assertEqual(contract["skills"]["apt-te"]["dispatch"], "subagent")
        install = (REPO / "apt-dir/scripts/install-skills.sh").read_text()
        self.assertNotIn("apt-te/", install)
        self.assertNotIn("lite|standard|full|lab", install)
        self.assertTrue((REPO / "apt-tm").is_dir())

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
        # 2026-12-07：dm/am/tm 的建 pane 逻辑抽成 ensure_pane_tab 函数，
        # tab 标签由参数传入，脚本里不再有 `--label apt-am` 这类字面量。断言改为
        # 「四个常驻角色都经 ensure_pane_tab 建、且标签走同一个传参点」。
        for role in ("apt-dm", "apt-am", "apt-tm"):
            self.assertIn(f'ensure_pane_tab {role}', setup, role)
        self.assertIn('--label "$role"', setup)
        self.assertNotIn("pane split", setup)

    def _ratchet_repo(self, root, budgets):
        """搭一个只有契约的临时 git 仓库，把门本体复制进去跑。

        门从 `_lib.sh` 推出 REPO = 门所在目录的上两级，所以复制到 `<root>/apt-dir/checks/`
        后，REPO 正好是这个临时仓库，契约也落在 REPO 的默认位置。

        提交必须用 `git commit -a` 真把契约写进历史：初始化时契约就存在，`--allow-empty`
        的提交索引里没有它 ⇒ 基线提交「无契约文件」⇒ 门走跳过分支、注入的涨价看不见。
        另 `git -c … commit -a` 不会暂存**未跟踪**文件，所以先 `git add -A` 再提交。
        """
        import shutil

        # 90-structure.sh 现在按文件级 id 登记，runtime 面也会把整道 90 门跑完：
        # A3c 之外还会读 checks/registry.yaml 与各契约字段。复制真实仓库骨架，
        # 只覆盖 skill_budgets，避免用半截契约造无关 FAIL 掩盖 A3c 断言。
        # root 已是 TemporaryDirectory 实际存在的目录，copytree 必须允许并入而不是重建。
        shutil.copytree(
            REPO, root,
            ignore=shutil.ignore_patterns(".git", ".worktrees", "__pycache__", ".mypy_cache", ".pytest_cache", ".ruff_cache", "tests", "results"),
            dirs_exist_ok=True,
        )
        # A3c 用例先构造能通过 A3b 的 fixture，再覆盖预算值验证棘轮。删当前文本里三处安全的同义冗余（消息 PASS 与
        # 自审文件判词重复、职责 2 的「不改判据凑绿」与总述重复、工具映射句尾的
        # 「项目配置优先」），按契约当前预算校验 fixture；既不改生产 SKILL.md、
        # 也不写死已过期的静态上限。
        # 2026-12-14：原先第一条删的是「开头地点状语重复 worktree」，该冗余已在生产
        # SKILL.md 修掉（改为「在派发的 worktree 内按 DM 的 SPEC 判据实施」），故换一条。
        fixture_de = root / "apt-de/SKILL.md"
        fixture_text = fixture_de.read_text(encoding="utf-8")
        for redundant in (
            "消息/commit message 的 PASS 不算证据。",
            "DE 不改判据凑绿。",
            "项目配置优先。",
            "并直读 `SKILL.md`。",
        ):
            self.assertIn(redundant, fixture_text)
            fixture_text = fixture_text.replace(redundant, "", 1)
        fixture_de.write_text(fixture_text, encoding="utf-8")
        contract_data = yaml.safe_load(
            (REPO / "apt-dir/apt_contract.yaml").read_text(encoding="utf-8")
        )
        de_budget = contract_data["skill_budgets"]["apt-de"]
        self.assertLessEqual(len(fixture_de.read_bytes()), de_budget)

        contract_path = root / "apt-dir/apt_contract.yaml"
        contract = yaml.safe_load(contract_path.read_text(encoding="utf-8"))
        contract["skill_budgets"] = dict(budgets)
        contract_path.write_text(yaml.safe_dump(contract, sort_keys=False), encoding="utf-8")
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
        path.write_text(yaml.safe_dump(data, sort_keys=False), encoding="utf-8")

    def _ratchet(self, root, env=None):
        # 注意：不能给临时仓塞文件基线——本例本就靠 git HEAD~1 做基线，
        # 用 APT_RATCHET_BASE_YAML 指到别处会让涨价负控失效（读不到注入的契约）。
        # 必须开 verbose：`_lib.sh` 在 VERBOSE=0 时把 stdout 整个丢进 /dev/null。
        clean = {"APT_CHECK_VERBOSE": "1"}
        if env:
            clean.update(env)
        return isolated_run("bash", root / "apt-dir/checks/90-structure.sh",
                            cwd=root, env=clean)

    def test_budget_ratchet_requires_authorization_for_any_increase(self):
        """A3c：涨价必须带 AUTHORIZED-BY（净 0 也要 WARN）；只删减无需授权。

        同时锁住分派：无 git 基线 rc=4 / 有基线 rc=0 / 未授权涨价 rc=1 /
        顶层 check 汇总 4，四档不得互相吞码。
        """
        import shutil

        # 无基线 → INCONCLUSIVE(4)，不得吞成 FAIL(1)；有 git 基线 → 0；
        # 未授权涨价 → 1；顶层 check 汇总 4。四档在同门、两份隔离副本上逐档实证。

        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            shutil.copytree(
                REPO, base,
                ignore=shutil.ignore_patterns(".git", ".worktrees", "__pycache__", ".mypy_cache", ".pytest_cache", ".ruff_cache", "tests", "results"),
                dirs_exist_ok=True,
            )
            # 顶层汇总另取干净副本：门按「门文件所在仓」取 git 基线，顶层与
            # 有 git 历史的反向证明副本必须隔离，不能让 9999 涨价混进基线。
            root = base / "git-baseline"
            external = base / "no-git-baseline"
            shutil.copytree(base, root, ignore=shutil.ignore_patterns("git-baseline", "no-git-baseline"))
            shutil.copytree(base, external, ignore=shutil.ignore_patterns("git-baseline", "no-git-baseline"))
            self.assertFalse((root / ".git").exists())
            self.assertFalse((external / ".git").exists())
            gate = root / "apt-dir/checks/90-structure.sh"
            env = {"APT_CHECK_VERBOSE": "1"}
            direct = isolated_run("bash", gate, cwd=root, env=env)
            combined = direct.stdout + direct.stderr
            self.assertEqual(direct.returncode, 4, combined)
            self.assertIn("INCONCLUSIVE 预算棘轮：无可用 git 基线", combined)
            # 反向证明 1：同一门有 git 基线时 rc=0（两段提交 ⇒ HEAD~1 可作基线）。
            git = ["git", "-c", "user.email=t@t", "-c", "user.name=t"]
            run("git", "init", "-q", "-b", "master", ".", cwd=root)
            staged = run("git", "add", "-A", cwd=root)
            self.assertEqual(staged.returncode, 0, staged.stdout + staged.stderr)
            committed = run(*git, "commit", "-qm", "baseline", cwd=root)
            self.assertEqual(committed.returncode, 0,
                             committed.stdout + committed.stderr)
            # 第二段提交只改无关文件，构造一个真实的 HEAD~1 供棘轮比较。
            marker = root / "docs/a3c-fixture.txt"
            marker.write_text("second commit\n", encoding="utf-8")
            staged = run("git", "add", "-A", cwd=root)
            self.assertEqual(staged.returncode, 0, staged.stdout + staged.stderr)
            committed = run(*git, "commit", "-qm", "baseline-2", cwd=root)
            self.assertEqual(committed.returncode, 0,
                             committed.stdout + committed.stderr)
            first = isolated_run("bash", gate, cwd=root, env=env)
            self.assertEqual(first.returncode, 0, first.stdout + first.stderr)
            self.assertIn("无变化", first.stdout)
            # 反向证明 2：基线之后未授权涨价 rc=1，退出码与 INCONCLUSIVE(4) 不同。
            self._bump(root, "apt-dir", 9999)
            bumped = isolated_run("bash", gate, cwd=root, env=env)
            self.assertEqual(bumped.returncode, 1, bumped.stdout + bumped.stderr)
            self.assertIn("无 AUTHORIZED-BY 授权", bumped.stderr)
            # 顶层汇总：上面 rc=1 已证明涨价分支，这里只检验 rc=4 的
            # 汇总通道；用干净的隔离副本与干净 env（不注入套件的
            # APT_PYTHON/BILI_BIN），verbose 使结论行进 stdout。
            clean_env = os.environ.copy()
            for key in BASELINE_ENV_KEYS:
                clean_env.pop(key, None)
            top = subprocess.run(
                ["bash", str(external / "apt-dir/scripts/check-apt.sh"), "--verbose"],
                cwd=external, env=clean_env, text=True, capture_output=True, timeout=120,
            )
            self.assertEqual(top.returncode, 4, top.stdout + top.stderr)
            self.assertEqual(top.stdout.strip().splitlines()[-1], "INCONCLUSIVE")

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

        原先这里驱动 check-apt 断言「用例闭环 / 报告 SHA / 计划派生源 / 计划判定面 SHA」，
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
            # launch 固定装 standard 档；返工后 A6i 对未装的 apt-pde 按档跳过，
            # 安装应绿，本例断言主体仍是四套 harness 的 copy 落点。
            self.assertEqual(copied.returncode, 0, copied.stdout + copied.stderr)
            self.assertIn("[launch] 目标项目", copied.stdout)
            self.assertIn("ALL_PASS", copied.stdout)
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

    def test_third_party_bootstrap_offline_and_unlocked(self):
        """bootstrap 用本地 fixture 验证解锁副本生成，不访问网络（REA 已解耦）。"""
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
            env = {"HOME": str(home)}
            made = run("bash", THIRD_PARTY, "--bootstrap", "--harness", "codebuddy", env=env)
            self.assertEqual(made.returncode, 0, made.stdout + made.stderr)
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
            # 固定被测 harness：否则在 Codex 会话里 harness-detect 会选中 first_prompt=true，
            # 只发一条合并 prompt，与本用例要验证的非 first_prompt 两条投递路径不符。
            env = dict(env, APT_PLATFORM="orca", APT_HARNESS="codebuddy")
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
            # 本例只断言 .gitignore 追加边界；技能安装是无关副作用，
            # --skip-skills 跳过嵌套安装，避免 A6i 污染追加规则断言。
            result = run("bash", INIT, root, "--skip-skills")
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            lines = (root / ".gitignore").read_text(encoding="utf-8").splitlines()
            self.assertIn("node_modules", lines)
            self.assertIn("inbox/*/", lines)
            self.assertNotIn("node_modulesinbox/*/", lines)

    # 06R 迁移说明：test_gate_json_survives_pipe_in_command 测的是被删 review-gate.sh
    #  的 --json 输出分隔符；A21/A22 判词用 YAML 文件留证、分别由
    #  test_a21_review_verdict_rejects_inconclusive_pass_conclusion 与 review-verify.sh 校验，
    #  不再有此输出契约，整段删除。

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
            # 只验角色级 deny 落点：init 不装技能；install 补 pde 让当前 A6i 可绿。
            init = run("bash", INIT, target, "--no-check", "--skip-skills")
            self.assertEqual(init.returncode, 0, init.stdout + init.stderr)
            inst = run("bash", INSTALL, target, "--harness", "all", "--profile", "standard",
                       "--with", "pde", env={"APT_INSTALL_CHECK_ARGS": "--runtime"})
            self.assertEqual(inst.returncode, 0, inst.stdout + inst.stderr)
            for role in ("apt-te", "apt-tm"):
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
            # 本例只验 pi 用户级链接落点；标准档无 apt-pde，安装后的 A6i 全量面
            # 会因「验收判据内嵌 SPEC」与本用例无关而失败，因此走 runtime 面检查。
            env = {"HOME": str(home), "APT_INSTALL_CHECK_ARGS": "--runtime"}
            made = run("bash", str(INSTALL), "--user", "--harness", "pi-coding-agent",
                       "--profile", "standard", "--no-artifact-check", "--with", "pde",
                       env=env)
            self.assertEqual(made.returncode, 0, made.stdout + made.stderr)
            user_agents = home / ".pi/agent/agents"
            self.assertTrue((user_agents / "apt-de.md").is_symlink(), made.stdout)
            self.assertIn("skills: apt-de",
                          (user_agents / "apt-de.md").read_text(encoding="utf-8"))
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
                "--profile", "standard", "--with", "pde", "--no-artifact-check", env=env,
            )
            self.assertEqual(made.returncode, 0, made.stdout + made.stderr)

            roles = {"apt-dir", "apt-dm", "apt-de"}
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
        # 2026-12-07 用户裁定：apt-tm 由子代理改常驻 pane（4 pane）。
        pane_roles = {"apt-dir", "apt-dm", "apt-am", "apt-tm"}
        sub_roles = {"apt-pde", "apt-de", "apt-ae", "apt-te", "apt-spec-reviewer"}
        skills = contract.get("skills") or {}
        self.assertEqual(set(skills), pane_roles | sub_roles)
        for role, spec in skills.items():
            want = "pane" if role in pane_roles else "subagent"
            self.assertEqual(spec.get("dispatch"), want, role)
            self.assertEqual(spec.get("pane"), role in pane_roles, role)

        # 派发角色必须在自己的 SKILL.md 里写清禁令（模型只读这一份就开始派单）
        for role, target in (("apt-dir", "apt-dm"), ("apt-dm", "apt-de"),
                             ("apt-dm", "apt-spec-reviewer"),
                             ("apt-dir", "apt-tm"), ("apt-am", "apt-ae")):
            body = (REPO / role / "SKILL.md").read_text(encoding="utf-8")
            self.assertIn("subagent", body, role)
            self.assertIn("terminal create", body, role)
            self.assertIn(target, body, role)

        team = (REPO / "apt-dir/team.md").read_text(encoding="utf-8")
        for token in ("subagent", "terminal create", "apt-de", "apt-spec-reviewer", "apt-tm", "apt-te"):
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
        """A19：产物共用 {seq} 是硬约束——下游挂错 SPEC 号必须红。

        2026-12-07 合流修：本用例原按命名契约 v1 造样本（`spc089-*`、`docs/dev/analyst`、
        `spc089.tck01.ana01-*`），v2 起改为 `{seq}.spc-*`、`docs/analysisDpt`、`{seq}.ana{NN}-*`；
        ana 也不再携带父票号，故删掉「ana 票号必须有对应 ticket」那条断链样本。
        2026-12-13 07R(P0)：集成交付记录取消，正向树不带该文件；旧文件回潮即红。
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
            result = run("bash", gate, cwd=root, env=env)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

            # 回潮 1：旧集成交付记录出现即红（即使有同号 SPEC 089 也不放行）。
            bad = root / "docs/handoff/089-integration-251201T0000-V1.md"
            bad.touch()
            result = run("bash", gate, cwd=root, env=env)
            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("集成交付记录产物已取消，禁止存在旧文件", result.stderr)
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
                ignore=shutil.ignore_patterns(".git", ".worktrees", "__pycache__", ".mypy_cache", ".pytest_cache", ".ruff_cache"),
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
                ignore=shutil.ignore_patterns(".git", ".worktrees", "__pycache__", ".mypy_cache", ".pytest_cache", ".ruff_cache"),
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
            ignore=shutil.ignore_patterns(".git", ".worktrees", "__pycache__", ".mypy_cache", ".pytest_cache", ".ruff_cache"),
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
            gate = copy / "apt-dir/checks/30-a-behavior-evals.sh"
            result = isolated_run("bash", gate, cwd=copy)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

            bare = self._a11_commit(copy, "feat(skill): 再改 de 边界")
            blocked = isolated_run("bash", gate, cwd=copy)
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
            covered = isolated_run("bash", gate, cwd=copy)
            self.assertEqual(covered.returncode, 0, covered.stdout + covered.stderr)

    def test_a11_rejects_incomplete_record_reference(self):
        """提交说明引用了 -incomplete 留档 ⇒ 不算已留档，仍红并点明原因。"""
        with tempfile.TemporaryDirectory() as tmp:
            copy = self._a11_repo(tmp)
            short = self._a11_commit(
                copy,
                "feat(skill): 改 de 边界\n\nevals/results/2099-01-02-behavior-codebuddy-incomplete.md",
            )
            gate = copy / "apt-dir/checks/30-a-behavior-evals.sh"
            result = isolated_run("bash", gate, cwd=copy)
            combined = result.stdout + result.stderr
            self.assertEqual(result.returncode, 1, combined)
            self.assertIn("A11 行为评测留档", combined)
            self.assertIn(short, combined)
            self.assertIn("引用的留档不存在或不完整", combined)


    def test_a21_review_verdict_rejects_inconclusive_pass_conclusion(self):
        """A15 删门后，「判词 INCONCLUSIVE/FAIL 却写 conclusion PASS」的否定式不变量
        迁移到现存的 A21（40-a21-review-verdict.sh）：负控样本保留同一 token 与断言强度。

        工单 04 删除的是 `small_change` 独立通道、DIR 小改承担文件与 A15 门本身，
        这三项连带断言失去对象；但「逐 AC 判词不可与总结论矛盾」在 A21 继续机检。
        """
        gate = REPO / "apt-dir/checks/40-a21-review-verdict.sh"
        sha = "b" * 40
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            env = {"APT_CHECK_ROOT": str(root), "APT_CHECK_VERBOSE": "1"}
            tickets = root / "docs/dev/tickets"
            reviews = root / "docs/dev/reviews"
            tickets.mkdir(parents=True)
            reviews.mkdir(parents=True)
            ticket = tickets / "008.tck01-demo-261208T0801-V1.md"
            review = reviews / "008.tck01.review-261208T0801-V1.yaml"

            def setup(status="REVIEW", verdict="INCONCLUSIVE", conclusion="PASS"):
                ticket.write_text(
                    f"状态：{status}\ncandidate_commit: {sha}\n判据：008.ac01\n",
                    encoding="utf-8")
                review.write_text(
                    f'ticket: "008.tck01"\ncandidate_commit: "{sha}"\n'
                    'reviewer_context:\n  kind: fresh\n  dispatcher: apt-dm\n  parent_session: "s1"\n'
                    'rubric_ref:\n  - "apt-de/references/CHECKLIST.md"\n'
                    'finding_trace:\n  - finding: f1\n    action: a1\n    status: OPEN\n'
                    f'verdicts:\n  - ac: "008.ac01"\n    verdict: {verdict}\n'
                    '    evidence: e1.md\n'
                    'gate_readings:\n  - cmd: "check-apt.sh"\n    rc: 0\n'
                    f'conclusion: {conclusion}\n',
                    encoding="utf-8")
                return run("bash", gate, cwd=root, env=env)

            r = setup(verdict="INCONCLUSIVE")
            self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
            self.assertIn("判词 INCONCLUSIVE/FAIL 但结论 PASS", r.stderr)

            r = setup(verdict="FAIL")
            self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
            self.assertIn("判词 INCONCLUSIVE/FAIL 但结论 PASS", r.stderr)

            r = setup(conclusion="INCONCLUSIVE")
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            self.assertIn("A21 apt-spec-reviewer 独立评审证据：校验通过", r.stdout)

            r = setup(verdict="PASS", status="REVIEW")
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

            r = setup(verdict="INCONCLUSIVE", status="DONE")
            self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
            self.assertIn("转 DONE 前判词未全 PASS", r.stderr + r.stdout)

            r = setup(verdict="INCONCLUSIVE", status="DONE", conclusion="INCONCLUSIVE")
            self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
            self.assertIn("转 DONE 前判词未全 PASS", r.stderr + r.stdout)


if __name__ == "__main__":
    unittest.main()
