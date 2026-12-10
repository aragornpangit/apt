"""A14/A15 验证就绪与 AC 冻结门自证。

2026-12-07 用户裁定：readiness 并入 testplan —— 一份 YAML 两节
（第 1 节 `readiness:` 逐 AC 判定面，A14 主校验；第 2 节 `plan:` 用例表，开发线全 DONE 后补写、升 V2）。
`docs/dev/verification/{seq}.vrg-*` 因此退役，本文件按两节形状自证。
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
A15 = REPO / "apt-dir/checks/34-a15-change-control.sh"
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
            "docs/pd/acceptance",
            "docs/pd/spec",
            "docs/test/plan",
            "docs/dev/changes",
            "docs/dev/tickets",
            "docs/dev/evidence",
        ):
            (self.root / rel).mkdir(parents=True, exist_ok=True)
        self.acc = self.root / f"docs/pd/acceptance/016.acc-demo-{TIMESTAMP}-V1.yaml"
        self.acc.write_text(
            yaml.safe_dump(
                {
                    "seq": "016",
                    "status": "CONFIRMED",
                    "version": "V1",
                    "confirmed_by": "user",
                    "confirmed_at": "2026-12-05T17:00:00+08:00",
                    "source": "user request",
                    "items": [
                        {
                            "id": "016.ac01",
                            "scenario": "S01",
                            "user_outcome": "ac01 outcome",
                            "steps": ["do ac01"],
                            "pass_condition": "ac01 pass",
                            "fail_condition": "ac01 fail",
                            "evidence_expectation": "ac01 evidence",
                            "scope": "IN_SCOPE",
                        },
                        {
                            "id": "016.ac02",
                            "scenario": "S02",
                            "user_outcome": "ac02 outcome",
                            "steps": ["do ac02"],
                            "pass_condition": "ac02 pass",
                            "fail_condition": "ac02 fail",
                            "evidence_expectation": "ac02 evidence",
                            "scope": "IN_SCOPE",
                        },
                    ],
                },
                sort_keys=False,
            ),
            encoding="utf-8",
        )
        self.spec = self.root / f"docs/pd/spec/016.spc-demo-{TIMESTAMP}-V1.md"
        self.write_spec_verification()
        self.plan_path = self.root / f"docs/test/plan/016.tp01-demo-{TIMESTAMP}-V1.yaml"

    def tearDown(self):
        self.tmp.cleanup()

    def write_spec_verification(self, acs=("016.ac01", "016.ac02"), track="software"):
        """B2a：A14 软件轨验证面唯一来源是 SPEC 的 ## 验证面 yaml 块。"""
        rows = []
        for i, ac in enumerate(acs, 1):
            rows.append(
                '    - spec_ac: "%s"\n'
                '      scenario: S%02d\n'
                '      spec_acs: ["%s"]\n'
                '      user_result: %s result\n'
                '      surface: host\n'
                '      command: run %s\n'
                '      evidence: docs/dev/evidence/016/%s/\n'
                '      owner: apt-de\n'
                '      state: READY' % (ac, i, ac, ac, ac, ac)
            )
        surfaces = "\n".join(rows)
        body = (
            "# SPEC\n\n## 需求\n\n目标：demo\n\n用户场景：demo\n\n范围外：none\n\n开放问题：none\n\n"
            "## 验证面\n\n```yaml\nverification:\n"
            "  track: %s\n"
            "  acceptance_criteria: %s\n"
            '  acceptance_criteria_sha256: "%s"\n'
            "  created_by: apt-pde\n  approved_by: apt-dir\n"
            "  surfaces:\n%s\n"
            "  delivery_chain:\n    - type: walking-skeleton\n      tickets: [\"016.tck01\"]\n      exit_criteria: skeleton\n"
            '  ac_freeze:\n    state: FROZEN\n    acceptance_criteria_sha256: "%s"\n'
            '    spec_sha256: "%s"\n    first_de_ticket: "016.tck01"\n'
            "  wip_policy:\n    new_scope: next_batch\n    verification_debt_only: true\n"
            "```\n\n## 方案\n\ndemo\n\n## 判据\n\n%s\n"
        ) % (track, self.acc.relative_to(self.root), sha(self.acc), surfaces,
             sha(self.acc), "0" * 64, "\n".join(acs))
        self.spec.write_text(body, encoding="utf-8")

    def readiness(self):
        digest = sha(self.spec)
        return {
            "acceptance_criteria": str(self.acc.relative_to(self.root)),
            "acceptance_criteria_sha256": sha(self.acc),
            "spec": str(self.spec.relative_to(self.root)),
            "spec_sha256": digest,
            "created_by": "apt-testleader",
            "approved_by": "apt-dir",
            "surfaces": [
                {
                    "spec_ac": "016.ac01",
                    "scenario": "S01",
                    "spec_acs": ["016.ac01"],
                    "user_result": "user-visible ac01",
                    "surface": "device",
                    "command": "run ac01",
                    "evidence": "docs/dev/evidence/016.ev02-ac01/",
                    "owner": "apt-te",
                    "state": "READY",
                },
                {
                    "spec_ac": "016.ac02",
                    "scenario": "S02",
                    "spec_acs": ["016.ac02"],
                    "user_result": "user-visible ac02",
                    "surface": "host",
                    "command": "run ac02",
                    "evidence": "docs/dev/evidence/016.ev03-ac02/",
                    "owner": "apt-te",
                    "state": "READY",
                },
            ],
            "delivery_chain": [
                {
                    "type": "walking-skeleton",
                    "tickets": ["016.tck01"],
                    "exit_criteria": "end-to-end skeleton",
                },
                {
                    "type": "failure-injection",
                    "tickets": ["016.tck02"],
                    "exit_criteria": "failure arms",
                },
            ],
            "ac_freeze": {
                "state": "FROZEN",
                "acceptance_criteria_sha256": sha(self.acc),
                "spec_sha256": digest,
                "first_de_ticket": "016.tck01",
            },
            "wip_policy": {
                "new_scope": "next_batch",
                "verification_debt_only": True,
            },
        }

    def plan(self, readiness=None, plan=None, **overrides):
        """两节形状：顶层 seq/status/version/track + readiness 节 + plan 节 + device 段。"""
        doc = {
            "seq": "016",
            "status": "READY",
            "version": "V1",
            "track": "software",
            "readiness": readiness if readiness is not None else self.readiness(),
            "plan": plan if plan is not None else {"cases": []},
            "device_matrix": [
                {
                    "id": "phone-a",
                    "model": "demo",
                    "os": "android-16",
                    "role": "primary",
                    "capability_evidence": "docs/dev/evidence/016.ev01-capability/",
                }
            ],
            "experiment_protocol": {
                "same_window": True,
                "same_apk": True,
                "same_scene": True,
                "order": "ABBA",
                "thermal": "required",
                "frequency": "required",
                "parser_version": "analyze-v1",
                "exclusion_rules": ["invalid-keyguard", "foreign-session"],
                "raw_evidence_commit_required": True,
            },
        }
        doc.update(overrides)
        return doc

    def write_plan(self, doc=None):
        self.plan_path.write_text(yaml.safe_dump(doc or self.plan(), sort_keys=False), encoding="utf-8")

    def write_ticket(self, ticket="016.tck01", status="IN-PROGRESS"):
        # 这些用例测的是 A15 冻结链（AC 冻结 / change-order / WIP）。A15 按「票面是否引用
        # SPEC/acceptance_criteria」路由：不引用即走 small_change 通道（必留 DIR 证据），
        # 永远到不了冻结链分支。真实工单本来就引用上游 SPEC，夹具必须写上，否则测的是错误路径。
        (self.root / f"docs/dev/tickets/{ticket}-demo-{TIMESTAMP}-V1.md").write_text(
            f"状态：{status}\n输入：{self.spec.relative_to(self.root)}\n判据：016.ac01\n",
            encoding="utf-8",
        )

    def write_change(self, base_spec_sha=None):
        change = {
            "seq": "016",
            "status": "APPROVED",
            "reason": "clarify ac02",
            "base_acceptance_criteria_sha256": sha(self.acc),
            "new_acceptance_criteria_sha256": sha(self.acc),
            "base_spec_sha256": base_spec_sha or sha(self.spec),
            "new_spec_sha256": sha(self.spec),
            "affected_tickets": ["016.tck01"],
            "rerun_scope": ["016.ac02"],
            "baseline_changes": "none",
            "approved_by": "apt-dir",
        }
        change_path = self.root / f"docs/dev/changes/016.chg01-demo-{TIMESTAMP}-V1.yaml"
        change_path.write_text(yaml.safe_dump(change, sort_keys=False), encoding="utf-8")

    def test_a14_skip_without_plan(self):
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("SKIP", result.stdout + result.stderr)

    def test_a14_ready_plan_passes(self):
        self.write_plan()
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("OK A14", result.stdout + result.stderr)

    def test_a14_software_track_does_not_require_device_artifacts(self):
        doc = self.plan(track="software")
        doc.pop("device_matrix")
        doc.pop("experiment_protocol")
        for row in doc["readiness"]["surfaces"]:
            row["surface"] = "software"
            row["owner"] = "apt-de"
        self.write_plan(doc)
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("OK A14", result.stdout + result.stderr)

    def test_a14_software_track_still_requires_per_ac_command(self):
        doc = self.plan(track="software")
        doc.pop("device_matrix")
        doc.pop("experiment_protocol")
        for row in doc["readiness"]["surfaces"]:
            row["surface"] = "software"
            row["owner"] = "apt-de"
        doc["readiness"]["surfaces"][0]["command"] = ""
        self.write_plan(doc)
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("surfaces[1] 缺：command", result.stderr)

    def test_a14_unknown_track_fails(self):
        doc = self.plan(track="manual")
        self.write_plan(doc)
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("track 必须是 software|device", result.stderr)

    def test_a14_blocked_plan_fails_even_when_complete(self):
        doc = self.plan()
        doc["status"] = "BLOCKED"
        self.write_plan(doc)
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("未就绪计划不得进入实现线", result.stderr)

    def test_a14_missing_ac_surface_fails(self):
        doc = self.plan()
        doc["readiness"]["surfaces"] = doc["readiness"]["surfaces"][:1]
        self.write_plan(doc)
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("漏 SPEC AC 判定面：016.ac02", result.stderr)

    def test_a14_missing_surface_and_bad_protocol_fail(self):
        self.write_spec_verification(track="device")
        doc = self.plan(track="device", device_matrix=[
            {"id": "p", "model": "m", "os": "o", "role": "primary", "capability_evidence": "e"}],
            experiment_protocol={"same_window": True, "same_apk": True, "same_scene": True,
                                 "order": "serial", "thermal": "required", "frequency": "required",
                                 "parser_version": "v1", "exclusion_rules": ["x"],
                                 "raw_evidence_commit_required": True})
        doc["readiness"]["surfaces"][0]["state"] = "MISSING"
        doc["experiment_protocol"]["order"] = "serial"
        self.write_plan(doc)
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("016.ac01 判定面仍缺失", result.stderr)
        self.assertIn("experiment_protocol.order 必须是 ABBA", result.stderr)

    def test_a14_filename_seq_mismatch_fails(self):
        self.write_plan()
        bad_path = self.plan_path.with_name(f"017.tp01-demo-{TIMESTAMP}-V1.yaml")
        self.plan_path.rename(bad_path)
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("文件名 seq 与内容 seq", result.stderr)

    def test_a14_spec_extra_ac_cannot_piggyback_on_confirmed_prd_ac(self):
        # B2a：SPEC verification 的判定面也带上未确认的 ac03，A14 新门报集合不一致。
        self.write_spec_verification(acs=("016.ac01", "016.ac02", "016.ac03"))
        doc = self.plan()
        doc["readiness"]["surfaces"].append(
            {
                "spec_ac": "016.ac01",
                "scenario": "unconfirmed",
                "spec_acs": ["016.ac03"],
                "user_result": "unconfirmed ac03",
                "surface": "device",
                "command": "run ac03",
                "evidence": "docs/dev/evidence/016.ev04-ac03/",
                "owner": "apt-te",
                "state": "READY",
            }
        )
        self.write_plan(doc)
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("016.ac03", result.stderr)

    def test_a14_cross_mapped_ac_surfaces_fail(self):
        doc = self.plan()
        doc["readiness"]["surfaces"][0]["spec_acs"] = ["016.ac02"]
        doc["readiness"]["surfaces"][1]["spec_acs"] = ["016.ac01"]
        self.write_plan(doc)
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("spec_ac 未映射到对应 spec_ac", result.stderr)

    def test_a14_duplicate_plan_seq_fails(self):
        self.write_plan()
        duplicate = self.plan_path.with_name(f"016.tp02-demo-{TIMESTAMP}-V1.yaml")
        duplicate.write_text(self.plan_path.read_text(encoding="utf-8"), encoding="utf-8")
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("同一 seq 有多份 testplan", result.stderr)

    def test_a14_out_of_scope_requires_evidence(self):
        doc = self.plan()
        doc["readiness"]["surfaces"][0]["state"] = "OUT-OF-SCOPE"
        self.write_plan(doc)
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("OUT-OF-SCOPE 缺：out_of_scope_evidence", result.stderr)

    # ---- 第 2 节 plan.cases（2026-12-07 新增）----
    def test_a14_readiness_section_is_optional(self):
        """B2a：软件轨验证面唯一来源是 SPEC；testplan 的 readiness 节可缺省。"""
        doc = self.plan()
        doc.pop("readiness")
        self.write_plan(doc)
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("OK A14", result.stdout + result.stderr)

    def test_a14_missing_plan_section_fails(self):
        doc = self.plan()
        doc.pop("plan")
        self.write_plan(doc)
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("缺 plan 节", result.stderr)

    def test_a14_version_must_match_filename(self):
        doc = self.plan(version="V2")
        self.write_plan(doc)  # 文件名仍是 -V1.yaml
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("文件名版本与内容 version", result.stderr)

    def test_a14_case_missing_keys_fail(self):
        doc = self.plan(
            plan={"cases": [{"id": "TC-01", "seam": "ac01->ui"}]},
            version="V2",
        )
        # 文件名要跟 version 一起升，否则先被版本一致性拦下
        self.plan_path = self.plan_path.with_name(f"016.tp01-demo-{TIMESTAMP}-V2.yaml")
        self.write_plan(doc)
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("plan.cases[1] 缺", result.stderr)
        for key in ("precondition", "steps", "expected", "evidence", "criterion"):
            self.assertIn(key, result.stderr)

    def test_a14_complete_cases_pass(self):
        case = {
            "id": "TC-01",
            "seam": "ac01->ui",
            "precondition": "已装包",
            "steps": ["拍照", "看结果"],
            "expected": "五件组齐",
            "evidence": "docs/dev/evidence/016.ev02-ac01/",
            "criterion": "016.ac01",
        }
        doc = self.plan(plan={"cases": [case]}, version="V2")
        self.plan_path = self.plan_path.with_name(f"016.tp01-demo-{TIMESTAMP}-V2.yaml")
        self.write_plan(doc)
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("OK A14", result.stdout + result.stderr)

    def test_a14_cases_require_version_bump(self):
        case = {
            "id": "TC-01",
            "seam": "ac01->ui",
            "precondition": "已装包",
            "steps": ["拍照"],
            "expected": "五件组齐",
            "evidence": "docs/dev/evidence/016.ev02-ac01/",
            "criterion": "016.ac01",
        }
        self.write_plan(self.plan(plan={"cases": [case]}))  # V1 就填了用例
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("补用例必须升版到 V2", result.stderr)

    def test_a14_cases_cannot_erase_readiness(self):
        """补用例那一步只能加第 2 节——把判定面清空必须判红（防回退）。"""
        rd = self.readiness()
        rd["surfaces"] = []
        rd["delivery_chain"] = []
        rd["ac_freeze"] = {}
        case = {
            "id": "TC-01",
            "seam": "ac01->ui",
            "precondition": "已装包",
            "steps": ["拍照"],
            "expected": "五件组齐",
            "evidence": "docs/dev/evidence/016.ev02-ac01/",
            "criterion": "016.ac01",
        }
        doc = self.plan(readiness=rd, plan={"cases": [case]}, version="V2")
        self.plan_path = self.plan_path.with_name(f"016.tp01-demo-{TIMESTAMP}-V2.yaml")
        self.write_plan(doc)
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("补用例不得抹掉已批准判定面", result.stderr)

    def test_a15_started_ticket_without_plan_fails(self):
        self.write_ticket()
        result = run_gate(A15, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("没有 readiness plan", result.stderr)

    def test_a15_plan_filename_seq_mismatch_fails(self):
        self.write_plan()
        self.plan_path.rename(self.plan_path.with_name(f"017.tp01-demo-{TIMESTAMP}-V1.yaml"))
        self.write_ticket()
        result = run_gate(A15, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("文件名 seq 与内容 seq", result.stderr)

    def test_a15_started_ticket_requires_frozen_plan(self):
        doc = self.plan()
        doc["readiness"]["ac_freeze"]["state"] = "ARMED"
        self.write_plan(doc)
        self.write_ticket()
        result = run_gate(A15, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("已开工但 ac_freeze 仍是 ARMED", result.stderr)

    def test_a15_planned_frozen_ticket_passes(self):
        self.write_plan()
        self.write_ticket()
        result = run_gate(A15, self.root)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("OK A15", result.stdout + result.stderr)

    def test_a15_unplanned_scope_ticket_fails(self):
        self.write_plan()
        self.write_ticket("016.tck03")
        result = run_gate(A15, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("本轮新范围必须进入下一批", result.stderr)

    def test_a15_spec_change_requires_approved_change_order(self):
        self.write_plan()
        self.write_ticket()
        self.spec.write_text("# SPEC changed\n\n016.ac01\n016.ac02\n", encoding="utf-8")
        result = run_gate(A15, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("没有 APPROVED change-order", result.stderr)

        # 用旧 sha 作为 base，当前 sha 作为 new，模拟真实变更单。
        old_plan = yaml.safe_load(self.plan_path.read_text(encoding="utf-8"))
        self.write_change(base_spec_sha=old_plan["readiness"]["spec_sha256"])
        result = run_gate(A15, self.root)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("OK A15", result.stdout + result.stderr)

    def test_a15_change_order_with_wrong_base_fails(self):
        self.write_plan()
        self.write_ticket()
        self.spec.write_text("# SPEC changed\n\n016.ac01\n016.ac02\n", encoding="utf-8")
        self.write_change(base_spec_sha="0" * 64)
        result = run_gate(A15, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("没有 APPROVED change-order", result.stderr)

    def test_a15_spec_change_requires_approved_change_order(self):
        self.write_plan()
        self.write_ticket()
        self.spec.write_text("# SPEC changed\n\n016.ac01\n016.ac02\n", encoding="utf-8")
        result = run_gate(A15, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("SPEC 在冻结后变化", result.stderr)

        # 用旧 sha 作为 base、当前 sha 作为 new，模拟真实变更单。
        old_plan = yaml.safe_load(self.plan_path.read_text(encoding="utf-8"))
        self.write_change(base_spec_sha=old_plan["readiness"]["spec_sha256"])
        result = run_gate(A15, self.root)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("OK A15", result.stdout + result.stderr)


    # ---- B2a D1–D3（planner 裁决新增）----
    def test_a14_device_track_without_testplan_fails(self):
        """D1：device 轨 SPEC 无 testplan ⇒ 红。"""
        self.write_acc_with_scope()
        self.write_spec_verification(acs=("016.ac01",), track="device")
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("device 轨缺 testplan", result.stderr)

    def test_a14_spec_verification_requires_track(self):
        """D2：SPEC verification.track 必填。"""
        self.write_acc_with_scope()
        self.write_spec_verification()
        body = self.spec.read_text(encoding="utf-8").replace("  track: software\n", "")
        self.spec.write_text(body, encoding="utf-8")
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("verification.track 必填", result.stderr)

    def test_a14_track_mismatch_between_spec_and_testplan_fails(self):
        """D2：SPEC device / testplan software ⇒ 红。"""
        self.write_acc_with_scope()
        self.write_spec_verification(acs=("016.ac01",), track="device")
        self.write_plan(self.plan(track="software"))
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 1)
        self.assertIn("track 与 SPEC verification.track 不一致", result.stderr)

    def test_a14_out_of_scope_ac_needs_no_surface(self):
        """D3：OUT_OF_SCOPE 的 CONFIRMED AC 不给判定面也应绿。"""
        self.write_acc_with_scope()
        self.write_spec_verification(acs=("016.ac01",))  # ac02 是 OUT_OF_SCOPE，不写判定面
        result = run_gate(A14, self.root)
        self.assertEqual(result.returncode, 0, result.stderr)

    def write_acc_with_scope(self):
        """造 016.ac01 IN_SCOPE + 016.ac02 OUT_OF_SCOPE 的 CONFIRMED 确认件。"""
        doc = {
            "seq": "016", "status": "CONFIRMED", "version": "V1",
            "confirmed_by": "user", "confirmed_at": "2026-12-10T00:00:00+08:00",
            "source": "user",
            "items": [
                {"id": "016.ac01", "scenario": "S01", "user_outcome": "a", "steps": ["a"],
                 "pass_condition": "a", "fail_condition": "b", "evidence_expectation": "e",
                 "scope": "IN_SCOPE"},
                {"id": "016.ac02", "scenario": "S02", "user_outcome": "a", "steps": ["a"],
                 "pass_condition": "a", "fail_condition": "b", "evidence_expectation": "e",
                 "scope": "OUT_OF_SCOPE", "out_of_scope_reason": "本期不做"},
            ],
        }
        self.acc.write_text(yaml.safe_dump(doc, sort_keys=False), encoding="utf-8")

if __name__ == "__main__":
    unittest.main()
