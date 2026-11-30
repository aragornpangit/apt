"""gitlab-issue.sh 的自证套件：标签**收敛**（不是并集）+ URL 取不到即失败 + 幂等。

为什么要这些用例（2026-11-30，票 d2）：真仓三次收口（#150/#151/#152）读回都是
`closed ['apt:done','apt:open']`，全靠手工 `glab issue update <iid> --unlabel apt:open`
补；`create` 又把页脚写成 `gitlab_issue_url: (未取到)`（glab 1.130.0 的 `issue view`
不输出 `URL:` 行，旧 `sed` 永不命中）——「占位成功」最坏，收尾人看到三行齐全就以为完整。

全部用例走 `GLAB_BIN` 桩，**不联网**：桩是唯一的外部依赖（`glab` 的标签状态机 +
调用台账），所以无网 / 无 glab 的机器也能跑。
"""

import difflib
import hashlib
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SCRIPT = REPO / "apt-dir/scripts/gitlab-issue.sh"

PROJECT = "g/p"
ISSUE_URL = "http://gitlab.local/g/p/-/issues/5"

# 桩 glab：argv → 状态机 + 调用台账（一行一次调用，空格拼接）。
# 状态文件里 web_url_mode = "normal|empty" 控制「真实 GitLab 返不返 web_url」。
STUB = r'''#!/usr/bin/env python3
import json, os, sys

state_path = os.environ["STUB_STATE"]
log_path = os.environ["STUB_LOG"]
args = sys.argv[1:]
with open(log_path, "a", encoding="utf-8") as fh:
    fh.write(" ".join(args) + "\n")

st = json.load(open(state_path, encoding="utf-8"))
issues = st["issues"]


def save():
    json.dump(st, open(state_path, "w", encoding="utf-8"))


def opt(name, default=""):
    return args[args.index(name) + 1] if name in args else default


def web_url(iid, repo):
    if st.get("web_url_mode") == "empty":
        return ""
    return "http://gitlab.local/%s/-/issues/%s" % (repo or PROJECT_PLACEHOLDER, iid)


def dump(iid):
    iss = issues[str(iid)]
    print(json.dumps({
        "iid": int(iid), "title": iss["title"], "state": iss["state"],
        "labels": iss["labels"], "web_url": iss["web_url"],
    }))


if args[:2] == ["auth", "status"]:
    print("Logged in to gitlab.local as tester")
    sys.exit(0)
if not args:
    sys.exit(2)

if args[0] == "api":
    # projects/<url-encoded path>/issues/<iid>
    parts = args[1].split("/")
    if len(parts) == 4 and parts[0] == "projects" and parts[2] == "issues":
        iid = parts[3]
        if iid not in issues:
            sys.stderr.write("404 Not Found\n")
            sys.exit(1)
        dump(iid)
        sys.exit(0)
    sys.stderr.write("unsupported api path: %s\n" % args[1])
    sys.exit(1)

if args[0] == "issue":
    sub = args[1] if len(args) > 1 else ""
    if sub == "create":
        title = opt("--title")
        iid = max(int(k) for k in issues) + 1 if issues else 1
        issues[str(iid)] = {
            "title": title, "state": "opened",
            "labels": [x for x in opt("--label").split(",") if x],
            "web_url": web_url(iid, opt("--repo")),
        }
        save()
        print(issues[str(iid)]["web_url"] or "(created)")
        sys.exit(0)
    if sub == "list":
        search = opt("--search")
        rows = [{"iid": int(k), "title": v["title"]}
                for k, v in issues.items() if v["title"] == search]
        print(json.dumps(rows))
        sys.exit(0)
    iid = args[2] if len(args) > 2 else ""
    if sub == "view":
        if "--output" in args and opt("--output") == "json":
            dump(iid)
            sys.exit(0)
        # glab 1.130.0 的人类可读形态：**没有** URL: 行（缺陷 ② 的根因）
        iss = issues[iid]
        print("title:\t%s" % iss["title"])
        print("state:\t%s" % iss["state"])
        print("labels:\t%s" % ", ".join(iss["labels"]))
        sys.exit(0)
    if sub == "update":
        iss = issues[iid]
        for name in ("--label",):
            for lab in [x for x in opt(name).split(",") if x]:
                if lab not in iss["labels"]:
                    iss["labels"].append(lab)
        for lab in [x for x in opt("--unlabel").split(",") if x]:
            iss["labels"] = [x for x in iss["labels"] if x != lab]
        save()
        print("updated")
        sys.exit(0)
    if sub == "close":
        iss = issues[iid]
        if iss["state"] == "closed":
            sys.stderr.write("issue already closed\n")
            sys.exit(1)
        iss["state"] = "closed"
        save()
        print("closed")
        sys.exit(0)

sys.stderr.write("stub glab: unsupported: %s\n" % " ".join(args))
sys.exit(2)
'''

TICKET_BODY = """# 测试票：gitlab-issue.sh 自证

## 1 事实

单测用的最小票面。

## 2 解决方案

走 GLAB_BIN 桩，不联网。

## 5 ADR

桩即全部外部依赖。

## 3 验收判据

集合相等即可。
"""


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


class GitlabIssueTests(unittest.TestCase):
    """标签收敛 / URL 失败语义 / 幂等。每条用例一个临时项目根 + 一个桩 glab。"""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="apt-gitlab-issue-"))
        self.addCleanup(lambda: subprocess.run(["rm", "-rf", str(self.tmp)]))
        self.root = self.tmp / "proj"
        self.root.mkdir()
        self.stub = self.tmp / "stub-glab"
        self.stub.write_text(STUB.replace("PROJECT_PLACEHOLDER", PROJECT), encoding="utf-8")
        self.stub.chmod(0o755)
        self.state = self.tmp / "state.json"
        self.log = self.tmp / "calls.log"
        self.log.write_text("", encoding="utf-8")
        self.ticket = self.tmp / "ticket.md"

    # ---- 夹具 ----
    def seed_issue(self, iid=5, labels=(), state="opened", web_url_mode="normal",
                   title="测试票：gitlab-issue.sh 自证"):
        self.state.write_text(json.dumps({
            "web_url_mode": web_url_mode,
            "issues": {str(iid): {"title": title, "state": state,
                                  "labels": list(labels),
                                  "web_url": "" if web_url_mode == "empty"
                                  else "http://gitlab.local/%s/-/issues/%d" % (PROJECT, iid)}},
        }), encoding="utf-8")

    def read_state(self, iid=5):
        return json.loads(self.state.read_text(encoding="utf-8"))["issues"][str(iid)]

    def write_ticket(self, issue=None, url=None):
        fm = ["---", "ticket: d2-test", "title: 测试票：gitlab-issue.sh 自证",
              "gitlab_project: %s" % PROJECT, "---", "", TICKET_BODY]
        text = "\n".join(fm)
        if issue is not None:
            text += ("\n<!-- gen:gitlab-issue（由 gitlab-issue.sh 写入，勿手改） -->\n"
                     "gitlab_project: %s\ngitlab_issue: %s\ngitlab_issue_url: %s\n"
                     "<!-- /gen:gitlab-issue -->\n" % (PROJECT, issue, url or ""))
        self.ticket.write_text(text, encoding="utf-8")

    def run_script(self, *args):
        env = os.environ.copy()
        env["GLAB_BIN"] = str(self.stub)
        env["STUB_STATE"] = str(self.state)
        env["STUB_LOG"] = str(self.log)
        env.setdefault("APT_PYTHON", sys.executable)
        return subprocess.run(["bash", str(SCRIPT), *map(str, args)],
                              env=env, text=True, capture_output=True, timeout=120)

    def calls(self):
        text = self.log.read_text(encoding="utf-8")
        return [ln for ln in text.splitlines() if ln.strip()]

    def mutations(self, since=0):
        """变更类调用（--label/--unlabel/create/close）—— 幂等判据就数这几条。"""
        out = []
        for line in self.calls()[since:]:
            if line.startswith("issue create") or line.startswith("issue close") \
                    or "--label" in line or "--unlabel" in line:
                out.append(line)
        return out

    def run_state(self, to="done"):
        result = self.run_script("state", "--ticket", self.ticket, "--to", to,
                                 "--root", self.root)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result

    # ---- N1 残留标签：--to done 必须把 apt:open 摘掉 ----
    def test_n1_state_done_removes_stale_open_label(self):
        self.seed_issue(labels=["apt:open"])
        self.write_ticket(issue=5, url=ISSUE_URL)
        result = self.run_state("done")

        joined = "\n".join(self.calls())
        self.assertIn("--label apt:done", joined, "必须发出加 apt:done")
        self.assertIn("--unlabel apt:open", joined, "必须发出摘 apt:open（只加不摘是缺陷 ①）")

        issue = self.read_state(5)
        self.assertEqual(issue["labels"], ["apt:done"], "读回集合必须只有目标状态标签")
        self.assertNotIn("apt:open", issue["labels"])
        self.assertEqual(issue["state"], "closed")
        self.assertIn("ADDED=1 REMOVED=1", result.stdout)
        self.assertIn("STATE=done", result.stdout)
        self.assertIn("LABELS=apt:done", result.stdout)

    # ---- N2 URL 空：create 必须 rc=4 且票面字节不变（不得写 (未取到)） ----
    def test_n2_create_fails_loudly_when_web_url_missing(self):
        self.seed_issue(labels=[], web_url_mode="empty")
        self.write_ticket()          # 无页脚：走 create 分支
        before = sha256(self.ticket)

        result = self.run_script("create", "--ticket", self.ticket, "--root", self.root)

        self.assertEqual(result.returncode, 4, result.stdout + result.stderr)
        self.assertEqual(sha256(self.ticket), before, "取不到 URL 时票面必须一个字节都不动")
        self.assertNotIn("(未取到)", self.ticket.read_text(encoding="utf-8"))
        self.assertNotIn("gen:gitlab-issue", self.ticket.read_text(encoding="utf-8"))
        self.assertIn("ISSUE=", result.stdout, "stdout 仍要打 ISSUE=<iid> 让调用方能修")
        self.assertIn("URL", result.stderr)

    # ---- N3 幂等：第二次连一条变更调用都不发 ----
    def test_n3_state_is_idempotent_second_run_zero_mutations(self):
        self.seed_issue(labels=["apt:open"])
        self.write_ticket(issue=5, url=ISSUE_URL)
        self.run_state("done")
        labels_after_first = self.read_state(5)["labels"]
        digest_after_first = sha256(self.ticket)
        n_after_first = len(self.calls())

        second = self.run_state("done")

        self.assertEqual(self.mutations(since=n_after_first), [],
                         "已是目标态时不得再发 --label/--unlabel/close")
        self.assertEqual(self.read_state(5)["labels"], labels_after_first)
        self.assertEqual(sha256(self.ticket), digest_after_first, "幂等：票面字节不变")
        self.assertIn("ADDED=0 REMOVED=0", second.stdout)
        self.assertIn("LABELS=apt:done", second.stdout)

    # ---- N4 非 apt 标签保全 ----
    def test_n4_non_state_labels_are_preserved(self):
        self.seed_issue(labels=["bug", "apt:open"])
        self.write_ticket(issue=5, url=ISSUE_URL)
        self.run_state("done")
        self.assertEqual(sorted(self.read_state(5)["labels"]), ["apt:done", "bug"])

    # ---- P1 正例：--to review 后集合恰为目标 ----
    def test_p1_state_review_converges_exactly(self):
        self.seed_issue(labels=["apt:open", "priority::high"])
        self.write_ticket(issue=5, url=ISSUE_URL)
        result = self.run_state("review")
        self.assertEqual(sorted(self.read_state(5)["labels"]),
                         ["apt:review", "priority::high"])
        self.assertEqual(self.read_state(5)["state"], "opened", "review 不关 issue")
        self.assertIn("LABELS=priority::high,apt:review", result.stdout)

    # ---- N5 幂等（起点就是目标态）：已 closed + apt:done，--to done 零变更、rc=0 ----
    def test_n5_state_done_when_already_done_and_closed(self):
        # 起点即目标态：既不缺 apt:done，也没有残留状态族标签，且已 closed。
        # 桩的 `issue close` 对已关闭 issue 返回非零 ⇒ 若多发一条 close，rc 会变 4。
        self.seed_issue(labels=["apt:done"], state="closed")
        self.write_ticket(issue=5, url=ISSUE_URL)
        before = sha256(self.ticket)

        result = self.run_state("done")          # 内含 rc=0 断言

        self.assertEqual(self.mutations(), [],
                         "已 done 且已关闭时一条 --label/--unlabel/close 都不许发")
        self.assertNotIn("issue close", "\n".join(self.calls()))
        self.assertEqual(self.read_state(5)["labels"], ["apt:done"])
        self.assertEqual(self.read_state(5)["state"], "closed")
        self.assertIn("ADDED=0 REMOVED=0", result.stdout)
        self.assertIn("STATE=done", result.stdout)
        self.assertIn("LABELS=apt:done", result.stdout)
        self.assertEqual(sha256(self.ticket), before, "幂等：票面字节不变")

    # ---- N6 非法目标：rc=2（用法错，不是 glab 失败）、零副作用、票面字节不变 ----
    def test_n6_illegal_to_label_fails_without_side_effects(self):
        self.seed_issue(labels=["apt:open"], state="opened")
        self.write_ticket(issue=5, url=ISSUE_URL)
        before = sha256(self.ticket)
        ticket_before = self.ticket.read_text(encoding="utf-8")

        result = self.run_script("state", "--ticket", self.ticket, "--to", "apt:foo",
                                 "--root", self.root)

        # 非法 --to 是**用法错**（exit 2），不能伪装成 glab 调用失败（4）——
        # 两种故障得能分开，头注释的退出码契约不动。
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertEqual(self.mutations(), [], "非法目标不得发任何变更调用")
        # 只允许联网前的 `auth status` 探活；不许读 issue、不许写
        self.assertEqual([c for c in self.calls() if c != "auth status"], [],
                         "非法目标不该再去读/写 issue")
        self.assertEqual(self.read_state(5)["labels"], ["apt:open"], "issue 标签不得被动")
        self.assertEqual(self.read_state(5)["state"], "opened")
        self.assertEqual(sha256(self.ticket), before,
                         "票面字节不变（sha256 %s）" % before)
        self.assertEqual(self.ticket.read_text(encoding="utf-8"), ticket_before)
        self.assertIn("--to", result.stderr)
        # 允许的取值要全部列给调用方，才能当场改对
        for allowed in ("review", "merged", "done", "open"):
            self.assertIn(allowed, result.stderr)

    # ---- 页脚门：刷新只改 `gitlab_issue_url:` 一行，其它字节不动 ----
    def test_footer_refresh_changes_only_url_line(self):
        self.seed_issue(labels=["apt:open"], state="opened")
        self.write_ticket(issue=5, url="(未取到)")     # 历史残票的占位形态（#155/#156）
        before = self.ticket.read_text(encoding="utf-8")

        result = self.run_state("merged")
        self.assertIn("STATE=merged", result.stdout, "必须是 merged 这一趟改的页脚")

        after = self.ticket.read_text(encoding="utf-8")
        diff = list(difflib.unified_diff(before.splitlines(), after.splitlines(),
                                         fromfile="before", tofile="after",
                                         lineterm="", n=0))
        removed = [ln[1:] for ln in diff if ln.startswith("-") and not ln.startswith("---")]
        added = [ln[1:] for ln in diff if ln.startswith("+") and not ln.startswith("+++")]
        self.assertEqual(removed, ["gitlab_issue_url: (未取到)"],
                         "页脚刷新只许动 URL 那一行的旧值；实际 diff：\n" + "\n".join(diff))
        self.assertEqual(added, ["gitlab_issue_url: %s" % ISSUE_URL],
                         "页脚刷新只许动 URL 那一行的新值；实际 diff：\n" + "\n".join(diff))
        self.assertNotIn("(未取到)", after)
        self.assertIn("gitlab_issue: 5", after, "其它页脚键一个字都不许动")
        self.assertIn("gitlab_project: %s" % PROJECT, after)
        # 块前（frontmatter + 正文）逐行一致，块后无新增内容
        marker = "<!-- gen:gitlab-issue（由 gitlab-issue.sh 写入，勿手改） -->"
        before_lines, after_lines = before.splitlines(), after.splitlines()
        head = before_lines.index(marker)
        self.assertEqual(after_lines[:head], before_lines[:head],
                         "页脚之前（frontmatter + 正文）必须逐字节一致")
        self.assertEqual(after_lines[head:],
                         [marker, "gitlab_project: %s" % PROJECT, "gitlab_issue: 5",
                          "gitlab_issue_url: %s" % ISSUE_URL, "<!-- /gen:gitlab-issue -->"],
                         "页脚块整块只有 URL 行的值变了")

    # ---- 判据 4：--dry-run 仍不联网、不发变更、不写页脚 ----
    def test_dry_run_does_not_touch_network_or_footer(self):
        self.seed_issue(labels=["apt:open"])
        # 页脚 URL 特意留空：真跑会把实测 web_url 填进去（字节会变）⇒ dry-run 不写就看得出来
        self.write_ticket(issue=5, url="")
        before = sha256(self.ticket)
        self.log.write_text("", encoding="utf-8")

        result = self.run_script("state", "--ticket", self.ticket, "--to", "done",
                                 "--root", self.root, "--dry-run")

        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("+ glab", result.stdout)
        self.assertEqual(self.calls(), [], "--dry-run 不得调用 glab（含 auth status）")
        self.assertEqual(sha256(self.ticket), before, "--dry-run 不写票面页脚")


if __name__ == "__main__":
    unittest.main()
