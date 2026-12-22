"""lfs_suites (#1809): which changes need the nightly `lfs` job's suites, the run on the real LFS content before a push,
and its result on the pushed head. publish's and the merge gate's use of it: test_publish.py, test_merge.py."""

import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from runner import lfs_suites
from runner.common import ROOT, Failure, Result, force_rmtree

try:
    import yaml
except ImportError:  # pragma: no cover - only without gdtoolkit's dependencies
    yaml = None

NIGHTLY = """\
jobs:
  perf:
    env:
      LFS_INCLUDE: not/this/job.glb
  # The suites that need LFS content.
  lfs:
    runs-on: ubuntu-24.04
    env:
      REF: x
      LFS_INCLUDE: assets/hands/**,assets/mug/mug.glb
      LFS_SUITES: tests/hands_test.gd tests/mug_test.gd
    steps:
      - run: echo "$LFS_INCLUDE"
  windows:
    env:
      LFS_SUITES: tests/other_test.gd
"""
POINTER = "version https://git-lfs.github.com/spec/v1\noid sha256:" + "a" * 64 + "\nsize 12345\n"


def _result(out: object, rc: int = 0) -> Result:
    return Result(rc, out if isinstance(out, str) else json.dumps(out), False, 0.0)


def status(state: str = "success", context: str = lfs_suites.CONTEXT, login: str = "eng") -> dict:
    return {"state": state, "context": context, "creator": {"login": login}, "description": "d"}


class ListsTest(unittest.TestCase):
    def test_reads_the_lfs_jobs_lists_and_no_other_jobs(self) -> None:
        found = lfs_suites.read_lists(NIGHTLY)
        self.assertEqual(found.include, ("assets/hands/**", "assets/mug/mug.glb"))
        self.assertEqual(found.suites, ("tests/hands_test.gd", "tests/mug_test.gd"))

    def test_lists_it_cannot_read_are_a_failure_never_an_empty_list(self) -> None:
        include = "      LFS_INCLUDE: assets/hands/**,assets/mug/mug.glb\n"
        for name, text in {
            "no file": "",
            "no job": NIGHTLY.replace("  lfs:\n", "  art:\n"),
            "no include": NIGHTLY.replace(include, ""),
            "an empty include": NIGHTLY.replace(include, "      LFS_INCLUDE:\n"),
            "twice": NIGHTLY.replace(include, include * 2),
            "a block": NIGHTLY.replace(include, "      LFS_INCLUDE: >-\n        assets/hands/**\n"),
            "a folder with a slash": NIGHTLY.replace("assets/hands/**", "assets/hands/"),
            "a glob it does not know": NIGHTLY.replace("assets/hands/**", "assets/*/hand?.glb"),
        }.items():
            with self.subTest(name), self.assertRaises(Failure) as caught:
                lfs_suites.read_lists(text)
            self.assertIn(lfs_suites.WORKFLOW, str(caught.exception))

    @unittest.skipIf(yaml is None, "PyYAML is missing (it comes with gdtoolkit)")
    def test_the_real_workflow_reads_as_github_reads_it(self) -> None:
        text = (ROOT / lfs_suites.WORKFLOW).read_text(encoding="utf-8")
        env = yaml.safe_load(text)["jobs"]["lfs"]["env"]
        found = lfs_suites.read_lists(text)
        self.assertEqual(list(found.include), env["LFS_INCLUDE"].split(","))
        self.assertEqual(list(found.suites), env["LFS_SUITES"].split())

    def test_which_changed_paths_need_the_suites(self) -> None:
        lists = lfs_suites.read_lists(NIGHTLY)
        needed = ["assets/hands/a/b.glb", "assets/mug/mug.glb", "assets/mug/mug.glb.import", "tests/mug_test.gd"]
        free = ["assets/hands2/a.glb", "assets/mug/other.glb", "tests/mug_test.gd.uid", "core/a.gd"]
        self.assertEqual(lists.touched(needed + free), needed)
        # git lfs takes a folder without `/**` too.
        bare = lfs_suites.read_lists(NIGHTLY.replace("assets/hands/**", "assets/hands"))
        self.assertEqual(bare.touched(needed + free), needed)


class RealGitTest(unittest.TestCase):
    """The checks over a throwaway repository."""

    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="lfs-suites-"))
        self.addCleanup(force_rmtree, str(self.tmp))
        self.sh("init", "-q", "-b", "main")
        for key, value in (("user.name", "t"), ("user.email", "t@example.com"), ("commit.gpgsign", "false")):
            self.sh("config", key, value)
        self.base = self.commit({
            lfs_suites.WORKFLOW: NIGHTLY, "assets/hands/a.glb": "glTF one", "assets/mug/mug.glb": "glTF mug",
            "assets/hands/a.glb.import": "[remap]\n", "tests/hands_test.gd": "h\n", "tests/mug_test.gd": "m\n",
            "core/a.gd": "a\n",
        })  # fmt: skip

    def sh(self, *args: str) -> str:
        res = subprocess.run(["git", *args], cwd=self.tmp, capture_output=True, text=True, encoding="utf-8",
                             env={**os.environ, "GIT_TERMINAL_PROMPT": "0"}, check=True)  # fmt: skip
        return res.stdout.strip()

    def git(self, *args: str) -> Result:
        res = subprocess.run(["git", *args], cwd=self.tmp, capture_output=True, text=True, encoding="utf-8")
        return _result(res.stdout + res.stderr, res.returncode)

    def commit(self, files: dict[str, str | None]) -> str:
        for name, text in files.items():
            path = self.tmp / name
            if text is None:
                path.unlink()
                continue
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8", newline="\n")
        self.sh("add", "-A")
        self.sh("commit", "-q", "-m", "c")
        return self.sh("rev-parse", "HEAD")

    def need(self, head: str) -> list[str]:
        return lfs_suites.needed(self.git, self.base, head)

    def test_a_change_outside_the_lists_needs_nothing(self) -> None:
        self.assertEqual(self.need(self.commit({"core/a.gd": "b\n"})), [])

    def test_a_changed_added_or_deleted_file_of_the_lists_needs_the_suites(self) -> None:
        for path, text in (("assets/hands/a.glb", "glTF two"), ("assets/hands/new.png", "png"),
                           ("assets/mug/mug.glb", None), ("tests/hands_test.gd", "h2\n")):  # fmt: skip
            with self.subTest(path):
                self.sh("reset", "-q", "--hard", self.base)
                self.assertEqual(self.need(self.commit({path: text})), [path])

    def test_a_branch_that_takes_the_file_off_the_list_still_needs_them(self) -> None:
        shorter = NIGHTLY.replace(",assets/mug/mug.glb", "")
        head = self.commit({lfs_suites.WORKFLOW: shorter, "assets/mug/mug.glb": "glTF new"})
        self.assertEqual(sorted(self.need(head)), [lfs_suites.WORKFLOW, "assets/mug/mug.glb"])

    def test_a_change_of_the_lists_needs_a_run_and_another_change_of_the_workflow_none(self) -> None:
        text = NIGHTLY.replace("tests/hands_test.gd tests/mug_test.gd", "tests/hands_test.gd")
        self.assertEqual(self.need(self.commit({lfs_suites.WORKFLOW: text})), [lfs_suites.WORKFLOW])
        self.sh("reset", "-q", "--hard", self.base)
        self.assertEqual(self.need(self.commit({lfs_suites.WORKFLOW: "# A note.\n" + NIGHTLY})), [])

    def content(self) -> lfs_suites.Lists:
        return lfs_suites.require_content(self.git, self.tmp, self.base)

    def test_a_suite_taken_off_the_list_still_runs_while_it_exists(self) -> None:
        text = NIGHTLY.replace("tests/hands_test.gd tests/mug_test.gd", "tests/hands_test.gd")
        self.commit({lfs_suites.WORKFLOW: text})
        self.assertEqual(self.content().suites, ("tests/hands_test.gd", "tests/mug_test.gd"))
        self.commit({"tests/mug_test.gd": None})
        self.assertEqual(self.content().suites, ("tests/hands_test.gd",))

    def test_art_taken_off_the_list_with_its_suite_still_needs_its_content(self) -> None:
        # The suite still runs, and on a pointer it would print "skip" and pass.
        text = NIGHTLY.replace(",assets/mug/mug.glb", "").replace(" tests/mug_test.gd", "")
        self.commit({lfs_suites.WORKFLOW: text, "assets/mug/mug.glb": POINTER})
        with self.assertRaises(Failure) as caught:
            self.content()
        self.assertIn("assets/mug/mug.glb", str(caught.exception))
        self.commit({"assets/mug/mug.glb": None, "tests/mug_test.gd": None})
        self.assertEqual(self.content(), lfs_suites.read_lists(text))

    def test_untracked_files_among_the_art_or_the_tests_are_refused(self) -> None:
        for path in ("assets/hands/new.png", "assets/mug/mug.glb.import", "tests/helper.gd"):
            with self.subTest(path):
                (self.tmp / path).write_text("x", encoding="utf-8")
                with self.assertRaises(Failure) as caught:
                    self.content()
                self.assertIn(path, str(caught.exception))
                (self.tmp / path).unlink()
        (self.tmp / "notes.txt").write_text("x", encoding="utf-8")
        self.assertEqual(len(self.content().suites), 2)

    def test_a_head_without_the_lists_is_a_failure(self) -> None:
        with self.assertRaises(Failure):
            self.need(self.commit({lfs_suites.WORKFLOW: None}))

    def test_a_pointer_file_is_refused_with_the_command_that_gets_the_content(self) -> None:
        self.assertEqual(self.content().suites[0], "tests/hands_test.gd")
        # Any file the suites load, not only the changed one; the unchanged mug is the pointer here.
        self.commit({"assets/mug/mug.glb": POINTER})
        with self.assertRaises(Failure) as caught:
            self.content()
        self.assertIn("assets/mug/mug.glb", str(caught.exception))
        self.assertIn('git lfs pull --include="assets/hands/**,assets/mug/mug.glb"', str(caught.exception))

    def test_a_listed_pattern_with_no_file_or_a_missing_suite_is_refused(self) -> None:
        for path in ("assets/mug/mug.glb", "tests/mug_test.gd"):
            with self.subTest(path):
                self.sh("reset", "-q", "--hard", self.base)
                self.commit({path: None})
                with self.assertRaises(Failure) as caught:
                    self.content()
                self.assertIn(path, str(caught.exception))


class RunAndResultTest(unittest.TestCase):
    LISTS = lfs_suites.read_lists(NIGHTLY)

    def test_runs_every_suite_in_real_time_and_a_red_run_is_a_failure(self) -> None:
        with mock.patch.object(lfs_suites.gdunit, "main", return_value=0) as test, mock.patch.object(lfs_suites, "ok"):
            lfs_suites.run_suites(self.LISTS)
        self.assertEqual(test.call_args.kwargs["paths"], list(self.LISTS.suites))
        self.assertLessEqual(test.call_args.kwargs["shards"], 3)
        self.assertNotIn("fixed_fps", test.call_args.kwargs)
        with (
            mock.patch.object(lfs_suites.gdunit, "main", return_value=1),
            mock.patch.object(lfs_suites.gdunit, "LAST_RUN", None),
            self.assertRaises(Failure) as caught,
        ):
            lfs_suites.run_suites(self.LISTS)
        self.assertIn("are red on the real LFS content", str(caught.exception))

    def test_a_run_that_was_stopped_or_did_not_start_is_no_red_result(self) -> None:
        green, red = {"shard": 1, "rc": 0}, {"shard": 2, "rc": 100}
        late, unborn = {"shard": 3, "rc": 1, "timed_out": True}, {"shard": 3, "rc": None, "error": "no Godot"}
        crash = {"shard": 2, "rc": 3221225477, "results": False}
        failed = {"failed_tests": [{"test": "a::b", "message": "x"}]}
        for record, is_red in (
            ({"shards": [green, late]}, False),
            ({"shards": [unborn, late]}, False),
            ({"shards": [green, {"shard": 2, "rc": 0xC0000142, "results": False}]}, False),  # Windows refused the start
            ({"shards": [green, red]}, True),
            ({"shards": [red, late]}, True),
            ({"shards": [green, crash]}, True),
            ({"shards": [green, late], **failed}, True),
            ({"shards": [green]}, True),  # refused by something else than a process, such as no tests found
            (None, True),
        ):
            with (
                self.subTest(record),
                mock.patch.object(lfs_suites.gdunit, "main", return_value=1),
                mock.patch.object(lfs_suites.gdunit, "take_last_run", return_value=record),
                self.assertRaises(Failure) as caught,
            ):
                lfs_suites.run_suites(self.LISTS)
            self.assertEqual(isinstance(caught.exception, lfs_suites.RedSuites), is_red, record)

    def test_records_a_success_on_the_commit(self) -> None:
        calls: list[tuple[str, ...]] = []
        lfs_suites.record(lambda *a: calls.append(a) or _result({"state": "success"}), "a" * 40, self.LISTS)
        self.assertEqual(calls[0][:2], ("api", "repos/{owner}/{repo}/statuses/" + "a" * 40))
        self.assertIn("state=success", calls[0])
        self.assertIn(f"context={lfs_suites.CONTEXT}", calls[0])
        self.assertLessEqual(max(len(a) for a in calls[0] if a.startswith("description=")), 140)
        for answer in (_result("HTTP 403", 1), _result({"message": "Not Found"})):
            with self.assertRaises(Failure):
                lfs_suites.record(lambda *a, answer=answer: answer, "a" * 40, self.LISTS)

    def test_only_the_newest_green_result_by_the_engineers_account_counts(self) -> None:
        def why(answer: object, rc: int = 0) -> str:
            return lfs_suites.missing_result(lambda *a: _result(answer, rc), "a" * 40, "eng")

        self.assertEqual(why([status(context="other", state="failure"), status()]), "")
        self.assertIn("no result", why([]))
        self.assertIn("no result", why([status(context="other")]))
        self.assertIn("failure", why([status("failure"), status()]))
        self.assertIn("someone", why([status(login="someone")]))
        self.assertIn("could not read", why("HTTP 502", 1))
        self.assertIn("could not read", why({"message": "Not Found"}))
        self.assertIn("could not read", why([status()], 1))


if __name__ == "__main__":
    unittest.main()
