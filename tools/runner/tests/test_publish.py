"""publish: which branch it rebases on, what it refuses before touching git history, and when it reuses a green verify
of the same tree instead of verifying again (#471)."""

import json
import os
import shutil
import subprocess
import tempfile
import unittest
from datetime import UTC, datetime
from pathlib import Path
from unittest import mock

from runner import lfs_suites, publish, wait
from runner.common import ROOT, Failure, Result, force_rmtree


# The nightly `lfs` job's lists (#1809): a branch that changes none of these files runs none of its suites.
NIGHTLY = "jobs:\n  lfs:\n    env:\n      LFS_INCLUDE: assets/hands/**\n      LFS_SUITES: tests/h_test.gd\n"


# An hour after the passed records below start (10:00): inside wait.REUSE_MAX_AGE.
NOW = datetime(2026, 10, 6, 11, 0, tzinfo=UTC)


def _result(rc: int, out: str) -> Result:
    return Result(rc, out, False, 0.0)


class PrBaseTest(unittest.TestCase):
    def base_for(self, res: Result) -> str | None:
        with mock.patch.object(publish.shutil, "which", return_value="gh"):
            with mock.patch.object(publish, "run", return_value=res):
                return publish.pr_base("tooling/6-skills")

    def test_open_pr_gives_its_base(self) -> None:
        # A stacked PR: rebase on the parent branch, not on main.
        stacked = _result(0, '{"baseRefName": "tooling/4-hooks", "state": "OPEN"}')
        self.assertEqual(self.base_for(stacked), "tooling/4-hooks")

    def test_merged_or_missing_pr_gives_none(self) -> None:
        self.assertIsNone(self.base_for(_result(0, '{"baseRefName": "main", "state": "MERGED"}')))
        self.assertIsNone(self.base_for(_result(1, "no pull requests found for branch")))
        self.assertIsNone(self.base_for(_result(0, "not json")))


class RefusalTest(unittest.TestCase):
    def setUp(self) -> None:
        quiet = mock.patch.object(publish, "say")
        quiet.start()
        self.addCleanup(quiet.stop)

    def test_only_task_branches(self) -> None:
        for branch in ("main", "feature-x", "tooling/hooks", ""):
            with self.subTest(branch=branch), mock.patch.object(publish, "_git", return_value=_result(0, branch)):
                with self.assertRaises(Failure) as caught:
                    publish.main()
                self.assertIn("is not a task branch", str(caught.exception))

    def test_uncommitted_changes_stop_it(self) -> None:
        answers = iter([_result(0, "tooling/4-hooks"), _result(0, " M tools/run.py")])
        with mock.patch.object(publish, "_git", side_effect=lambda *a, **k: next(answers)):
            with self.assertRaises(Failure) as caught:
                publish.main()
        self.assertIn("uncommitted changes", str(caught.exception))

    def test_task_branch_pattern(self) -> None:
        for branch in ("tooling/4-hooks", "core/42-vote-tally", "docs/7-wrapup", "tooling/5-land-on-main"):
            self.assertRegex(branch, publish.TASK_BRANCH_RE)
        for branch in ("main", "tooling/hooks", "Tooling/4-x", "tooling/4-", "a/b/4-x"):
            self.assertNotRegex(branch, publish.TASK_BRANCH_RE)


class RealGitTest(unittest.TestCase):
    """publish against a local bare remote, with the committed pre-push hook; verify and gh are stubbed."""

    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="publish-"))
        self.addCleanup(force_rmtree, str(self.tmp))
        hooks = self.tmp / "hooks"
        hooks.mkdir()
        shutil.copy(ROOT / ".claude" / "githooks" / "pre-push", hooks / "pre-push")
        (hooks / "pre-push").chmod(0o755)
        self.git(self.tmp, "init", "-q", "--bare", "-b", "main", "remote.git")
        self.work, self.other = self.clone("work"), None
        self.write(self.work, "f.txt", "one\n")
        (self.work / "tools" / "runner").mkdir(parents=True)
        self.write(self.work, "tools/runner/r.py", "")  # its tree hash is the runner's version in a verify record
        for name, text in ((lfs_suites.WORKFLOW, NIGHTLY), ("assets/hands/a.glb", "glTF"), ("tests/h_test.gd", "h\n")):
            (self.work / name).parent.mkdir(parents=True, exist_ok=True)
            self.write(self.work, name, text)
        self.git(self.work, "add", "f.txt", "tools", ".github", "assets", "tests")
        self.git(self.work, "commit", "-q", "-m", "c1")
        self.git(self.work, "push", "-q", "origin", "main")
        self.git(self.work, "config", "core.hooksPath", str(hooks))
        self.other = self.clone("other")  # the other machine, or GitHub's web editor
        self.history = self.tmp / "verify-history.jsonl"
        self.verify = mock.patch.object(publish.verify, "main", return_value=0).start()
        self.addCleanup(mock.patch.stopall)
        self.ok = mock.patch.object(publish, "ok").start()
        self.suites = mock.patch.object(lfs_suites.gdunit, "main", return_value=0).start()
        self.posted: list[tuple[str, ...]] = []
        self.post_rc = 0
        for patch in (
            mock.patch.object(publish, "REPO", self.work),
            mock.patch.object(lfs_suites.gdunit, "LAST_RUN", None),  # no earlier test run's record
            mock.patch.object(publish, "say"),
            mock.patch.object(publish, "bad"),
            mock.patch.object(publish, "pr_base", return_value=None),
            mock.patch.object(publish.verify, "HISTORY", self.history),  # never this checkout's own history
            mock.patch.object(wait, "utc_now", return_value=NOW),
            mock.patch.object(publish, "gh", self.fake_gh),
            mock.patch.object(publish.shutil, "which", return_value="gh"),
        ):
            patch.start()
            self.addCleanup(patch.stop)

    def fake_gh(self, *args: str) -> Result:
        self.posted.append(args)
        return _result(self.post_rc, json.dumps({"state": next(a for a in args if a.startswith("state="))[6:]}))

    def on_remote(self, branch: str) -> bool:
        return bool(self.git(self.tmp / "remote.git", "branch", "--list", branch))

    def art_branch(self, text: str = "glTF new") -> None:
        self.git(self.work, "switch", "-q", "-c", "tooling/1-x")
        self.commit(self.work, "assets/hands/a.glb", text, "art")

    def test_art_the_nightly_lfs_job_pulls_runs_its_suites_and_records_the_head(self) -> None:
        # #1809: PR CI has no LFS content, so a stale art test merged and turned the nightly job red for a month.
        self.art_branch()
        self.assertEqual(publish.main(), 0)
        self.assertEqual(self.suites.call_args.kwargs["paths"], ["tests/h_test.gd"])
        head = self.git(self.work, "rev-parse", "HEAD")
        self.assertEqual(self.remote("tooling/1-x"), head)
        self.assertEqual([args[1] for args in self.posted], ["repos/{owner}/{repo}/statuses/" + head])

    def test_a_red_art_suite_pushes_nothing(self) -> None:
        self.art_branch()
        self.suites.return_value = 1
        with self.assertRaises(Failure) as caught:
            publish.main()
        self.assertIn("nothing was pushed", str(caught.exception))
        self.assertFalse(self.on_remote("tooling/1-x"))
        self.assertEqual(self.posted, [])

    def test_art_with_pointers_only_is_refused_before_the_verify(self) -> None:
        self.art_branch("version https://git-lfs.github.com/spec/v1\noid sha256:" + "a" * 64 + "\nsize 9\n")
        with self.assertRaises(Failure) as caught:
            publish.main()
        self.assertIn("git lfs pull", str(caught.exception))
        self.verify.assert_not_called()
        self.suites.assert_not_called()
        self.assertFalse(self.on_remote("tooling/1-x"))

    def test_art_without_gh_is_refused_before_the_verify(self) -> None:
        # gh records the result after the push: missing, it would leave a pushed head without one.
        self.art_branch()
        with mock.patch.object(publish.shutil, "which", return_value=None), self.assertRaises(Failure) as caught:
            publish.main()
        self.assertIn("GitHub CLI (gh) not found", str(caught.exception))
        self.verify.assert_not_called()
        self.assertFalse(self.on_remote("tooling/1-x"))

    def test_a_branch_without_such_a_file_runs_and_asks_nothing(self) -> None:
        self.git(self.work, "switch", "-q", "-c", "tooling/1-x")
        self.commit(self.work, "g.txt", "mine\n", "mine")
        self.assertEqual(publish.main(), 0)
        self.suites.assert_not_called()
        self.assertEqual(self.posted, [])

    def test_art_tests_alone_run_on_a_pushed_head_and_push_nothing(self) -> None:
        # A release branch's head, or one merge-train pushed: publish itself cannot give those a result.
        self.git(self.work, "switch", "-q", "-c", "release/m9")
        self.commit(self.work, "assets/hands/a.glb", "glTF new", "art")
        with self.assertRaises(Failure) as caught:
            publish.art_tests()
        self.assertIn("is no branch's head on origin", str(caught.exception))
        self.git(self.work, "push", "-q", "origin", "release/m9")
        self.assertEqual(publish.art_tests(), 0)
        head = self.git(self.work, "rev-parse", "HEAD")
        self.assertEqual([args[1] for args in self.posted], ["repos/{owner}/{repo}/statuses/" + head])
        self.verify.assert_not_called()
        self.suites.return_value = 1
        with self.assertRaises(Failure) as caught:
            publish.art_tests()
        self.assertIn("are red", str(caught.exception))
        self.assertEqual([args[3] for args in self.posted], ["state=success", "state=failure"])  # the newest counts
        self.write(self.work, "f.txt", "dirty\n")
        with self.assertRaises(Failure) as caught:
            publish.art_tests()
        self.assertIn("uncommitted changes", str(caught.exception))
        self.assertEqual(len(self.posted), 2)

    def test_a_red_run_of_a_head_already_pushed_green_takes_its_green_back(self) -> None:
        self.art_branch()
        self.assertEqual(publish.main(), 0)
        self.suites.return_value = 1
        with self.assertRaises(Failure):
            publish.main()  # nothing new to push: the head is the one with the green result
        self.assertEqual([args[3] for args in self.posted], ["state=success", "state=failure"])
        # GitHub refuses it: the message names both.
        self.post_rc = 1
        with self.assertRaises(Failure) as caught:
            publish.art_tests()
        self.assertIn("are red on the real LFS content; and an earlier green", str(caught.exception))
        # A run that gave no verdict is no red result.
        posted = len(self.posted)
        self.suites.side_effect = Failure("tests timed out")
        with self.assertRaises(Failure) as caught:
            publish.art_tests()
        self.assertIn("timed out", str(caught.exception))
        self.assertEqual(len(self.posted), posted)

    def test_a_checkout_that_changed_while_the_art_tests_ran_gives_no_result(self) -> None:
        self.art_branch()
        self.suites.side_effect = lambda **_: self.write(self.work, "f.txt", "edited meanwhile\n") or 0
        with self.assertRaises(Failure) as caught:
            publish.main()
        self.assertIn("changed while the art tests ran", str(caught.exception))
        self.assertIn("nothing was pushed", str(caught.exception))
        self.assertFalse(self.on_remote("tooling/1-x"))
        self.git(self.work, "checkout", "-q", "f.txt")
        self.git(self.work, "push", "-q", "origin", "tooling/1-x")
        with self.assertRaises(Failure):
            publish.art_tests()
        self.assertEqual(self.posted, [])
        # Red there: not recorded either, and the message still says that they were red.
        self.git(self.work, "checkout", "-q", "f.txt")
        self.suites.side_effect = lambda **_: self.write(self.work, "f.txt", "edited meanwhile\n") or 1
        with self.assertRaises(Failure) as caught:
            publish.art_tests()
        self.assertIn("are red on the real LFS content; and an earlier green", str(caught.exception))
        self.assertIn("changed while the art tests ran", str(caught.exception))
        self.assertEqual(self.posted, [])

    def test_art_tests_alone_have_nothing_to_run_without_such_a_change(self) -> None:
        self.assertEqual(publish.art_tests(), 0)  # main's own head
        self.suites.assert_not_called()

    def test_main_s_own_art_is_not_the_branchs_change(self) -> None:
        self.git(self.work, "switch", "-q", "-c", "tooling/1-x")
        self.commit(self.work, "g.txt", "mine\n", "mine")
        self.commit(self.other, "assets/hands/a.glb", "glTF theirs", "main's art")
        self.git(self.other, "push", "-q", "origin", "main")
        self.assertEqual(publish.main(), 0)
        self.suites.assert_not_called()

    def test_a_result_github_did_not_take_is_a_failure_after_the_push(self) -> None:
        self.art_branch()
        self.post_rc = 1
        with self.assertRaises(Failure) as caught:
            publish.main()
        self.assertIn("run publish (or publish --art-tests) again", str(caught.exception))
        self.assertTrue(self.on_remote("tooling/1-x"))

    def clone(self, name: str) -> Path:
        self.git(self.tmp, "clone", "-q", str(self.tmp / "remote.git"), name)
        where = self.tmp / name
        for key, value in (("user.name", "t"), ("user.email", "t@example.com"), ("commit.gpgsign", "false")):
            self.git(where, "config", key, value)
        return where

    @staticmethod
    def git(where: Path, *args: str) -> str:
        res = subprocess.run(
            ["git", *args], cwd=where, capture_output=True, text=True, encoding="utf-8", timeout=120,
            env={**os.environ, "GIT_TERMINAL_PROMPT": "0"},
        )  # fmt: skip
        if res.returncode != 0:
            raise AssertionError(f"git {' '.join(args)} failed: {res.stderr}")
        return res.stdout.strip()

    @staticmethod
    def write(where: Path, name: str, text: str) -> None:
        (where / name).write_text(text, encoding="utf-8", newline="\n")

    def commit(self, where: Path, name: str, text: str, message: str) -> None:
        self.write(where, name, text)
        self.git(where, "add", name)
        self.git(where, "commit", "-q", "-m", message)

    def remote(self, ref: str) -> str:
        return self.git(self.tmp / "remote.git", "rev-parse", ref)

    def record(self, **fields: object) -> None:
        """Append a verify record of the work checkout as it is now (verify.git_facts' keys), passed at 10:00."""
        facts = {f: self.git(self.work, "rev-parse", spec) for f, spec in
                 (("head", "HEAD"), ("tree", "HEAD^{tree}"), ("runner", "HEAD:tools/runner"))}  # fmt: skip
        record = {"start": "2026-10-06T10:00:00Z", "branch": "tooling/1-x", **facts, "status": "passed", **fields}
        with self.history.open("a", encoding="utf-8", newline="\n") as out:
            out.write(json.dumps(record) + "\n")

    def skipped(self) -> bool:
        return any("verify skipped" in str(call.args[0]) for call in self.ok.call_args_list)

    def test_an_identical_tree_verified_green_is_not_verified_again(self) -> None:
        self.git(self.work, "switch", "-q", "-c", "tooling/1-x")
        self.commit(self.work, "g.txt", "mine\n", "mine")
        self.record()
        self.assertEqual(publish.main(), 0)  # the rebase is a no-op: the record stands for this tree
        self.verify.assert_not_called()
        self.assertTrue(self.skipped(), self.ok.call_args_list)
        self.assertEqual(self.remote("tooling/1-x"), self.git(self.work, "rev-parse", "HEAD"))

    def test_a_rebase_that_moves_the_tree_still_verifies(self) -> None:
        self.git(self.work, "switch", "-q", "-c", "tooling/1-x")
        self.commit(self.work, "g.txt", "mine\n", "mine")
        before = self.git(self.work, "rev-parse", "HEAD")
        self.record()
        self.commit(self.other, "h.txt", "theirs\n", "main moves")
        self.git(self.other, "push", "-q", "origin", "main")
        self.assertEqual(publish.main(), 0)
        self.assertNotEqual(self.git(self.work, "rev-parse", "HEAD"), before)
        self.verify.assert_called_once()
        self.assertFalse(self.skipped())

    def test_its_verify_is_quiet_unless_publish_is_verbose(self) -> None:
        # #572: publish --verbose passes it on; by default its verify prints its red steps' lines and its summary.
        self.git(self.work, "switch", "-q", "-c", "tooling/1-x")
        self.commit(self.work, "g.txt", "mine\n", "mine")
        self.assertEqual(publish.main(), 0)
        self.commit(self.work, "g.txt", "more\n", "more")
        self.assertEqual(publish.main(verbose=True), 0)
        self.assertEqual([c.kwargs["verbose"] for c in self.verify.call_args_list], [False, True])

    def test_its_verify_lints_the_changed_files_only_in_an_agents_shell(self) -> None:
        # #859: in a Claude Code shell (CLAUDECODE set) publish runs `verify --changed`; in a human's terminal the
        # plain verify, which lints every file.
        self.git(self.work, "switch", "-q", "-c", "tooling/1-x")
        self.commit(self.work, "g.txt", "mine\n", "mine")
        with mock.patch.dict(os.environ, {publish.AGENT_ENV: "1"}):
            self.assertEqual(publish.main(), 0)
        self.commit(self.work, "g.txt", "more\n", "more")
        with mock.patch.dict(os.environ):
            os.environ.pop(publish.AGENT_ENV, None)
            self.assertEqual(publish.main(), 0)
        self.assertEqual([c.kwargs["changed"] for c in self.verify.call_args_list], [True, False])

    def test_each_unmet_condition_verifies(self) -> None:
        self.git(self.work, "switch", "-q", "-c", "tooling/1-x")
        self.commit(self.work, "g.txt", "mine\n", "mine")
        cases: dict[str, list[dict[str, object]]] = {
            "no record": [],
            "red": [{"status": "FAILED"}],
            "the newest is red": [{}, {"status": "FAILED"}],
            "another head": [{"head": "b" * 40}],
            "another tree": [{"tree": "c" * 40}],
            "a dirty run": [{"tree": None}],
            "another runner": [{"runner": "d" * 40}],
            "two hours old": [{"start": "2026-10-06T09:00:00Z"}],
            "dirty now": [{}],
        }
        for name, records in cases.items():
            with self.subTest(case=name):
                self.history.unlink(missing_ok=True)
                self.verify.reset_mock()
                self.ok.reset_mock()
                for fields in records:
                    self.record(**fields)
                if name == "dirty now":  # an untracked file: publish's own refusal looks at tracked files only
                    self.write(self.work, "new.txt", "stray\n")
                self.assertEqual(publish.main(), 0)
                self.verify.assert_called_once()
                self.assertFalse(self.skipped())
                (self.work / "new.txt").unlink(missing_ok=True)

    def test_a_red_verify_pushes_nothing(self) -> None:
        self.git(self.work, "switch", "-q", "-c", "tooling/1-x")
        self.commit(self.work, "g.txt", "mine\n", "mine")
        self.record(status="FAILED")
        self.verify.return_value = 1
        with self.assertRaises(Failure) as caught:
            publish.main()
        self.assertIn("verify is red after the rebase; nothing was pushed", str(caught.exception))
        self.assertEqual(self.git(self.tmp / "remote.git", "branch", "--list", "tooling/1-x"), "")

    def test_rebases_on_moved_main_and_pushes_with_the_lease(self) -> None:
        self.git(self.work, "switch", "-q", "-c", "tooling/1-x")
        self.commit(self.work, "g.txt", "mine\n", "mine")
        self.assertEqual(publish.main(), 0)  # a new branch
        self.commit(self.other, "h.txt", "theirs\n", "main moves")
        self.git(self.other, "push", "-q", "origin", "main")
        self.assertEqual(publish.main(), 0)  # rebased: a non-fast-forward push, allowed by the hook
        head = self.git(self.work, "rev-parse", "HEAD")
        self.assertEqual(self.remote("tooling/1-x"), head)
        self.assertEqual(self.git(self.work, "rev-parse", "HEAD~1"), self.remote("main"))
        # An amend rewrites the pushed tip, which the reflog still knows: not a lost remote commit.
        self.git(self.work, "commit", "-q", "--amend", "-m", "mine, amended")
        self.assertEqual(publish.main(), 0)
        self.assertEqual(self.remote("tooling/1-x"), self.git(self.work, "rev-parse", "HEAD"))

    def test_refuses_when_the_remote_branch_has_commits_it_never_had(self) -> None:
        self.git(self.work, "switch", "-q", "-c", "tooling/1-x")
        self.commit(self.work, "g.txt", "mine\n", "mine")
        self.assertEqual(publish.main(), 0)
        self.git(self.other, "fetch", "-q")
        self.git(self.other, "switch", "-q", "tooling/1-x")
        self.commit(self.other, "g.txt", "mine\nsuggested\n", "a suggestion committed on GitHub")
        self.git(self.other, "push", "-q", "origin", "tooling/1-x")
        suggestion = self.remote("tooling/1-x")
        head = self.git(self.work, "rev-parse", "HEAD")
        with self.assertRaises(Failure) as caught:
            publish.main()
        self.assertIn("has commits this branch never had", str(caught.exception))
        self.assertEqual(self.remote("tooling/1-x"), suggestion)
        self.assertEqual(self.git(self.work, "rev-parse", "HEAD"), head)

    def test_a_conflict_aborts_and_leaves_the_branch_alone(self) -> None:
        self.git(self.work, "switch", "-q", "-c", "tooling/1-x")
        self.commit(self.work, "f.txt", "mine\n", "mine")
        self.commit(self.other, "f.txt", "theirs\n", "main changes the same line")
        self.git(self.other, "push", "-q", "origin", "main")
        head = self.git(self.work, "rev-parse", "HEAD")
        with self.assertRaises(Failure) as caught:
            publish.main()
        self.assertIn("rebase on origin/main stopped", str(caught.exception))
        self.assertEqual(self.git(self.work, "rev-parse", "HEAD"), head)
        self.assertEqual(self.git(self.work, "status", "--porcelain"), "")
        self.assertFalse((self.work / ".git" / "rebase-merge").exists())

    def test_stacked_child_replays_only_its_own_commits(self) -> None:
        self.git(self.work, "switch", "-q", "-c", "tooling/1-parent")
        self.commit(self.work, "p.txt", "parent\n", "parent")
        self.assertEqual(publish.main(), 0)
        self.git(self.work, "switch", "-q", "-c", "tooling/2-child")
        self.commit(self.work, "c.txt", "child\n", "child")
        self.assertEqual(publish.main(base="tooling/1-parent"), 0)
        # The parent's commit changes after review. A plain rebase of the child would replay the old parent commit
        # onto the new one and stop on a conflict in p.txt; --fork-point replays only the child's commit.
        self.git(self.work, "switch", "-q", "tooling/1-parent")
        self.write(self.work, "p.txt", "parent, after review\n")
        self.git(self.work, "commit", "-q", "--amend", "-a", "-m", "parent, reviewed")
        self.assertEqual(publish.main(), 0)
        self.git(self.work, "switch", "-q", "tooling/2-child")
        self.assertEqual(publish.main(base="tooling/1-parent"), 0)
        own = self.git(self.work, "rev-list", "--count", "origin/tooling/1-parent..HEAD")
        self.assertEqual(own, "1")
        self.assertEqual(self.remote("tooling/2-child"), self.git(self.work, "rev-parse", "HEAD"))

    def test_a_branch_that_holds_main_by_a_merge_is_not_replayed(self) -> None:
        # #694: a task branch on a release branch took main in by a merge. The base tip is in HEAD, so there is
        # nothing to replay; a rebase would drop the merge and replay main's commits as the branch's own.
        self.git(self.work, "switch", "-q", "-c", "release/m1")
        self.git(self.work, "push", "-q", "origin", "release/m1")
        self.git(self.work, "switch", "-q", "-c", "tooling/1-x")
        self.git(self.work, "config", "branch.tooling/1-x.primeBase", "release/m1")
        self.git(self.work, "config", "branch.tooling/1-x.primeBaseTip", self.git(self.work, "rev-parse", "HEAD"))
        self.commit(self.work, "g.txt", "mine\n", "mine")
        self.commit(self.other, "h.txt", "theirs\n", "main moves")
        self.git(self.other, "push", "-q", "origin", "main")
        self.git(self.work, "fetch", "-q", "origin")
        self.git(self.work, "merge", "-q", "--no-ff", "-m", "take main", "origin/main")
        before = self.git(self.work, "rev-parse", "HEAD")
        self.assertEqual(publish.main(base="release/m1"), 0)
        self.assertEqual(self.git(self.work, "rev-parse", "HEAD"), before)
        self.assertEqual(self.remote("tooling/1-x"), before)


if __name__ == "__main__":
    unittest.main()
