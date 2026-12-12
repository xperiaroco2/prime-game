"""`test` in shards (#182): K GdUnit4 processes at once, balanced by the last per-suite times, each with a user:// of
its own; every shard judged as a one-process run is, the merged results checked against a one-process scan."""

import contextlib
import io
import json
import os
import re
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Any
from unittest import mock

from runner import cli, common, gdunit, verify

SUITE = "extends GdUnitTestSuite\n\n\nfunc test_one() -> void:\n\tpass\n\n\nfunc test_two() -> void:\n\tpass\n"
# The fixture project's scripts: path -> source. Four suites (one through a class_name base, one through a quoted
# path), two scripts that are no suites, one suite in a folder with a .gdignore and one in the scratch folder.
SCRIPTS = {
    "tests/unit/a_test.gd": SUITE,
    "tests/unit/b_test.gd": "class_name BTest extends GdUnitTestSuite\n\n\nfunc test_b() -> void:\n\tpass\n",
    "tests/harness/net_suite.gd": "class_name NetSuite\nextends GdUnitTestSuite\n",
    "tests/harness/helper.gd": "class_name Helper\nextends RefCounted\n\n\nfunc test_not_a_test() -> void:\n\tpass\n",
    "tests/integration/c_test.gd": "extends NetSuite\n\n\nfunc test_c() -> void:\n\tpass\n",
    "tests/integration/d_test.gd": 'extends "../harness/net_suite.gd"\n\n\nfunc test_d() -> void:\n\tpass\n',
    "tests/integration/outside.gd": 'extends "../../../outside.gd"\n\n\nfunc test_never() -> void:\n\tpass\n',
    "tests/ignored/e_test.gd": SUITE,
    "tests/scratch/probe_test.gd": SUITE,
}
SUITES = {
    "res://tests/harness/net_suite.gd": [],
    "res://tests/integration/c_test.gd": ["test_c"],
    "res://tests/integration/d_test.gd": ["test_d"],
    "res://tests/unit/a_test.gd": ["test_one", "test_two"],
    "res://tests/unit/b_test.gd": ["test_b"],
}
FAILURE = '<failure message="FAILED: res://tests/unit/a_test.gd:5" type="FAILURE">Expecting: 1 but was 2</failure>'


def results_xml(suites: list[str], fail: str = "", seconds: dict[str, float] | None = None) -> str:
    """A GdUnit4-shaped results.xml of the given suites (res:// paths), with `fail`'s first test failing."""
    body = []
    for res in suites:
        path = res.removeprefix("res://")
        package, name = path.rsplit("/", 1)
        name = name.removesuffix(".gd")
        cases = "".join(
            f'<testcase name="{t}" classname="{name}" time="0.01">{FAILURE if (res, i) == (fail, 0) else ""}</testcase>'
            for i, t in enumerate(SUITES[res])
        )
        time = (seconds or {}).get(res, 1.0)
        body.append(f'<testsuite id="0" name="{name}" package="{package}" tests="{len(SUITES[res])}" time="{time}">'
                    f"{cases}</testsuite>")  # fmt: skip
    failures = 1 if fail in suites else 0
    total = sum(len(SUITES[s]) for s in suites)
    return (f'<?xml version="1.0" encoding="UTF-8" ?><testsuites id="2026-10-02" name="report_1" tests="{total}" '
            f'failures="{failures}" skipped="0" flaky="0" time="0.000">{"".join(body)}</testsuites>')  # fmt: skip


class Fixture(unittest.TestCase):
    """A throwaway project with gdunit's paths pointed into it and Godot replaced by a stub that writes each run's
    results.xml for the suites it was given, and a file under the user:// root its environment names."""

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = root = Path(tmp.name)
        for rel, text in SCRIPTS.items():
            (root / rel).parent.mkdir(parents=True, exist_ok=True)
            (root / rel).write_text(text, encoding="utf-8")
        (root / "tests" / "ignored" / ".gdignore").write_text("", encoding="utf-8")
        out = root / "tools" / "out"
        self.calls: list[dict[str, Any]] = []
        self.behaviour: dict[int, dict[str, Any]] = {}
        self.seconds: dict[str, float] = {}
        self.takes: dict[int, float] = {}  # a shard's wall seconds: past its timeout, the watchdog kills it
        self.siblings = ""
        patches = [
            mock.patch.object(gdunit, "ROOT", root),
            mock.patch.object(gdunit, "REPORT_DIR", out / "gdunit"),
            mock.patch.object(gdunit, "SHARD_USER", out / "gdunit-user"),
            mock.patch.object(gdunit, "LOGS", out / "logs"),
            mock.patch.object(gdunit, "TIMES", out / "logs" / "gdunit-times.json"),
            mock.patch.object(gdunit, "ensure_out", side_effect=lambda: (out / "logs").mkdir(parents=True, exist_ok=True)),
            mock.patch.object(gdunit, "require_godot", return_value="godot"),
            mock.patch.object(gdunit, "app_data_var", return_value="APPDATA"),
            mock.patch.object(gdunit, "godot", self.fake_godot),
            mock.patch.object(gdunit, "git", side_effect=lambda *a, **k: common.Result(0, self.siblings, False, 0.0)),
            mock.patch.dict(os.environ, {gdunit.SHARDS_VAR: ""}),
            mock.patch.object(gdunit, "IS_CI", False),  # CI runs these tests too: a test opts in to CI's floor
            # No listed suite here, so a run without paths is real-time throughout (FixedFpsTest lists two).
            mock.patch.object(gdunit, "FIXED_FPS_SUITES", ()),
        ]
        for patch in patches:
            patch.start()
            self.addCleanup(patch.stop)
        self.addCleanup(gdunit.take_last_run)  # no run's record outlives its test (a worker runs many tests)

    def fake_godot(self, args: list[str], *, timeout: float, log: str, echo: bool = False,
                   env: dict[str, str] | None = None, on_start: Any = None) -> common.Result:  # fmt: skip
        selected = [args[i + 1] for i, arg in enumerate(args) if arg == "-a"]
        index = int(log.removeprefix("test-shard")) if log.startswith("test-shard") else 0
        how = self.behaviour.get(index, {})
        self.calls.append({"log": log, "selected": selected, "env": env, "args": args, "timeout": timeout})
        if env and not how.get("shared_user_dir"):
            (Path(next(iter(env.values()))) / "Godot" / "app_userdata").mkdir(parents=True)
        files: list[str] = []
        for item in selected:
            path = self.root / item.removeprefix("res://")
            files += [gdunit._res(p) for p in gdunit._walk(path)] if path.is_dir() else [item]
        # GdUnit4 reports no suite that has no test case (a base class).
        suites = [f for f in files if SUITES.get(f) and f not in how.get("drop", ())]
        report = self.root / args[args.index("-rd") + 1].removeprefix("res://") / "report_1"
        takes = self.takes.get(index, 2.0)
        if takes > timeout:  # the watchdog kills the process, which writes no results.xml
            return common.Result(-9, "", True, timeout)
        if not how.get("crash"):  # a crashed process writes no results.xml
            report.mkdir(parents=True)
            text = results_xml(suites, how.get("fail", ""), self.seconds)
            (report / "results.xml").write_text(text, encoding="utf-8")
        return common.Result(how.get("rc", 0), how.get("out", ""), how.get("timed_out", False), takes)

    def run_test(self, **kwargs: Any) -> tuple[int, str]:
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            rc = gdunit.main(run_import=False, **kwargs)
        return rc, out.getvalue()


class ShardRunTest(Fixture):
    def test_three_shards_run_every_script_once_each_with_its_own_user_dir(self) -> None:
        rc, text = self.run_test(shards=3)
        self.assertEqual(rc, 0, text)
        calls = sorted(self.calls, key=lambda call: call["log"])  # the shards start at once, in any order
        self.assertEqual([c["log"] for c in calls], ["test-shard1", "test-shard2", "test-shard3"])
        selected = [item for call in calls for item in call["selected"]]
        expected = gdunit.script_files(gdunit.selectors(None, self.root / "tests"))
        self.assertEqual(sorted(selected), sorted(expected))
        self.assertEqual(len(selected), len(set(selected)))
        self.assertNotIn("res://tests/scratch/probe_test.gd", selected)
        self.assertNotIn("res://tests/ignored/e_test.gd", selected)
        users = [call["env"]["APPDATA"] for call in calls]
        self.assertEqual(len(set(users)), 3)
        reports = [call["args"][call["args"].index("-rd") + 1] for call in calls]
        self.assertEqual(reports, [f"res://tools/out/gdunit/shard-{i}" for i in (1, 2, 3)])
        merged = ET.parse(self.root / "tools" / "out" / "gdunit" / "results.xml").getroot()
        self.assertEqual(merged.get("tests"), "5")
        self.assertEqual([s.get("id") for s in merged.iter("testsuite")], ["0", "1", "2", "3"])
        self.assertIn("4 suites and 5 test cases ran in 3 processes; a one-process scan finds 4 suites with 5", text)
        self.assertIn("5 tests passed in 3 processes", text)
        log = (self.root / "tools" / "out" / "logs" / "test.log").read_text(encoding="utf-8")
        self.assertEqual(log.count("===== shard "), 3)
        times = json.loads((self.root / "tools" / "out" / "logs" / "gdunit-times.json").read_text(encoding="utf-8"))
        self.assertEqual(sorted(times["suites"]), sorted(k for k, v in SUITES.items() if v))

    def test_a_failure_in_one_shard_fails_the_run(self) -> None:
        self.behaviour[1] = {"rc": 100, "fail": "res://tests/unit/a_test.gd"}
        self.seconds = {"res://tests/unit/a_test.gd": 9.0}  # the slowest suite goes to shard 1
        (self.root / "tools" / "out" / "logs").mkdir(parents=True)
        times = {"suites": {**dict.fromkeys(SUITES, 1.0), **self.seconds}}
        (self.root / "tools" / "out" / "logs" / "gdunit-times.json").write_text(json.dumps(times), encoding="utf-8")
        rc, text = self.run_test(shards=2)
        self.assertEqual(rc, 1)
        self.assertIn("FAIL  shard 1: exit 100: tests failed", text)
        self.assertIn("a_test::test_one: FAILED", text)
        self.assertIn("test: FAILED", text)

    def test_orphans_in_one_shard_fail_the_run_and_name_the_test(self) -> None:
        log = "Run Test Suite: res://tests/unit/b_test.gd\n  res://tests/unit/b_test.gd > test_b PASSED\n"
        self.behaviour[2] = {"rc": 101, "out": log + "WARNING: Detected 2 possible orphan nodes.\n"}
        rc, text = self.run_test(shards=2)
        self.assertEqual(rc, 1)
        self.assertIn("shard 2: exit 101: orphan nodes detected", text)
        self.assertIn("shard 2: res://tests/unit/b_test.gd > test_b: 2 orphan node(s)", text)

    def test_a_suite_that_never_ran_fails_the_run(self) -> None:
        self.behaviour[1] = self.behaviour[2] = {"drop": ["res://tests/integration/c_test.gd"]}
        rc, text = self.run_test(shards=2)
        self.assertEqual(rc, 1)
        self.assertIn("would run but that never ran (1): res://tests/integration/c_test.gd", text)

    def test_a_shard_without_its_own_user_dir_fails_the_run(self) -> None:
        self.behaviour[2] = {"shared_user_dir": True}
        rc, text = self.run_test(shards=2)
        self.assertEqual(rc, 1)
        self.assertIn("shard 2: Godot put nothing under tools/out/gdunit-user/shard-2", text)

    def test_the_last_times_balance_the_shards(self) -> None:
        heavy = "res://tests/integration/c_test.gd"
        (self.root / "tools" / "out" / "logs").mkdir(parents=True)
        times = {"suites": {**dict.fromkeys(SUITES, 1.0), heavy: 30.0}}
        (self.root / "tools" / "out" / "logs" / "gdunit-times.json").write_text(json.dumps(times), encoding="utf-8")
        rc, text = self.run_test(shards=2)
        self.assertEqual(rc, 0, text)
        calls = sorted(self.calls, key=lambda call: call["log"])
        suites = [[s for s in call["selected"] if SUITES.get(s)] for call in calls]
        self.assertEqual(suites[0], [heavy])
        self.assertIn("balanced by tools/out/logs/gdunit-times.json", text)

    def test_a_long_shard_gets_a_longer_timeout_up_to_the_cap(self) -> None:
        # #970: CI's real-time shard took about 530 s of a flat 600 s, so a slow runner killed it with no hang.
        self.assertEqual([gdunit.shard_timeout(s) for s in (0.0, 400.0, 530.0, 2000.0)],
                         [gdunit.TIMEOUT, gdunit.TIMEOUT, 795.0, gdunit.SHARD_TIMEOUT_CAP])  # fmt: skip
        heavy = "res://tests/integration/c_test.gd"
        (self.root / "tools" / "out" / "logs").mkdir(parents=True)
        times = {"suites": {**dict.fromkeys(SUITES, 1.0), heavy: 530.0}}
        (self.root / "tools" / "out" / "logs" / "gdunit-times.json").write_text(json.dumps(times), encoding="utf-8")
        rc, text = self.run_test(shards=2)
        self.assertEqual(rc, 0, text)
        calls = sorted(self.calls, key=lambda call: call["log"])
        self.assertEqual([call["timeout"] for call in calls], [795.0, gdunit.TIMEOUT])
        self.assertIn("shard 1: 1 suites, about 530s by those times, timeout 795s", text)
        # The green run recorded its own times: the next run plans by the heavy suite's 530 s again.
        (self.root / "tools" / "out" / "logs" / "gdunit-times.json").write_text(json.dumps(times), encoding="utf-8")
        self.behaviour[1] = {"rc": -1, "crash": True, "timed_out": True}
        rc, text = self.run_test(shards=2)
        self.assertEqual(rc, 1, text)
        self.assertIn("shard 1: timed out after 795s", text)

    def run_heavy(self, seconds: float, takes: float = 2.0) -> tuple[int, str]:
        """A run in 2 shards whose heavy suite (alone in shard 1) records `seconds`, its shard taking `takes`."""
        self.seconds, self.takes = {"res://tests/integration/c_test.gd": seconds}, {1: takes}
        self.calls.clear()
        return self.run_test(shards=2)

    def test_a_fast_run_does_not_cut_the_watchdog_below_a_recent_slow_run(self) -> None:
        # #1804: main's slow run took 1024 s on shard 1 under a 1140 s watchdog; its next run was fast (677 s), so
        # the watchdog fell to 1015 s and killed a PR's shard 1 that did the slow run's work on a slow runner.
        self.assertEqual(self.run_heavy(1024.0)[0], 0)
        self.assertEqual(self.run_heavy(677.0)[0], 0)
        rc, text = self.run_heavy(677.0, takes=1024.0)
        self.assertEqual(rc, 0, text)
        self.assertEqual(sorted(call["timeout"] for call in self.calls), [gdunit.TIMEOUT, gdunit.SHARD_TIMEOUT_CAP])
        self.assertIn("shard 1: 1 suites, about 677s by those times (1024s by each suite's slowest recent time), "
                      f"timeout {gdunit.SHARD_TIMEOUT_CAP}s", text)  # fmt: skip

    def test_a_hang_is_still_cut_after_a_slow_run(self) -> None:
        self.assertEqual(self.run_heavy(1024.0)[0], 0)
        rc, text = self.run_heavy(677.0, takes=5000.0)
        self.assertEqual(rc, 1, text)
        self.assertIn(f"shard 1: timed out after {gdunit.SHARD_TIMEOUT_CAP}s", text)

    def test_on_ci_a_file_without_history_still_gives_a_slow_runner_the_cap(self) -> None:
        # #1805's own first CI run: the cached file came from before the history, holding the fast run's 677 s only,
        # so the watchdog was 1015 s and killed an honest shard again. On CI the cap is the floor from the first run.
        (self.root / "tools" / "out" / "logs").mkdir(parents=True)
        times = {"suites": {**dict.fromkeys(SUITES, 1.0), "res://tests/integration/c_test.gd": 677.0}}
        (self.root / "tools" / "out" / "logs" / "gdunit-times.json").write_text(json.dumps(times), encoding="utf-8")
        with mock.patch.object(gdunit, "IS_CI", True):
            rc, text = self.run_heavy(677.0, takes=1024.0)
            self.assertEqual(rc, 0, text)
            self.assertEqual({call["timeout"] for call in self.calls}, {gdunit.SHARD_TIMEOUT_CAP})
            rc, text = self.run_heavy(677.0, takes=5000.0)
            self.assertEqual(rc, 1, text)
            self.assertIn(f"shard 1: timed out after {gdunit.SHARD_TIMEOUT_CAP}s", text)

    def test_a_slow_run_ages_out_after_the_recent_runs(self) -> None:
        self.assertEqual(self.run_heavy(1024.0)[0], 0)
        for _ in range(gdunit.RECENT_RUNS):
            self.assertEqual(self.run_heavy(500.0)[0], 0)
        times = json.loads(gdunit.TIMES.read_text(encoding="utf-8"))
        self.assertEqual(times["suites_recent"]["res://tests/integration/c_test.gd"], [500.0] * gdunit.RECENT_RUNS)
        rc, text = self.run_heavy(500.0)
        self.assertEqual(rc, 0, text)
        self.assertIn("shard 1: 1 suites, about 500s by those times, timeout 750s", text)
        # Under the cap the 1.5x margin holds: a shard that hangs past it is cut there.
        rc, text = self.run_heavy(500.0, takes=800.0)
        self.assertEqual(rc, 1, text)
        self.assertIn("shard 1: timed out after 750s", text)

    def test_a_real_time_run_plans_a_suite_known_only_at_fixed_fps_by_the_speed_up(self) -> None:
        c, d = "res://tests/integration/c_test.gd", "res://tests/integration/d_test.gd"
        (self.root / "tools" / "out" / "logs").mkdir(parents=True)
        # CI's times: c and d ran at fixed fps only. At the real-time mean (1.5 s) both would join shard 2; at
        # 0.3 s x 10 they are the two heaviest and take a shard each (#817).
        times = {"suites": {"res://tests/unit/a_test.gd": 2.0, "res://tests/unit/b_test.gd": 1.0},
                 "fixed_fps": {c: 0.3, d: 0.3}}  # fmt: skip
        (self.root / "tools" / "out" / "logs" / "gdunit-times.json").write_text(json.dumps(times), encoding="utf-8")
        rc, text = self.run_test(shards=2, fixed_fps=False)
        self.assertEqual(rc, 0, text)
        calls = sorted(self.calls, key=lambda call: call["log"])
        suites = [[s for s in call["selected"] if SUITES.get(s)] for call in calls]
        self.assertEqual([c in shard for shard in suites], [True, False])
        self.assertEqual([d in shard for shard in suites], [False, True])
        self.assertIn(f"2 real-time by their --fixed-fps seconds x {gdunit.FIXED_FPS_SPEEDUP:g}", text)

    def test_a_fresh_worktree_takes_the_newest_times_of_another_checkout(self) -> None:
        other = self.root / "elsewhere"
        (other / "tools" / "out" / "logs").mkdir(parents=True)
        (other / "tools" / "out" / "logs" / "gdunit-times.json").write_text(
            json.dumps({"suites": {"res://tests/unit/a_test.gd": 4.0}}), encoding="utf-8"
        )
        self.siblings = f"worktree {self.root.as_posix()}\nHEAD 1\n\nworktree {other.as_posix()}\nHEAD 2\n"
        times, source = gdunit.read_times()
        self.assertEqual(times, {"res://tests/unit/a_test.gd": 4.0})
        self.assertIn("(this checkout has no times yet)", source)
        self.siblings = ""
        self.assertEqual(gdunit.read_times(), ({}, "no times yet: every suite counts the same"))

    def test_a_newer_times_file_of_one_suite_does_not_hide_an_older_of_many(self) -> None:
        old_suites = {f"res://tests/unit/s{i}_test.gd": float(i + 1) for i in range(400)}
        old = self.root / "older"
        new = self.root / "newer"
        for folder, suites, mtime in ((old, old_suites, 1_000_000), (new, {"res://tests/unit/s0_test.gd": 9.0}, 2_000_000)):
            (folder / "tools" / "out" / "logs").mkdir(parents=True)
            path = folder / "tools" / "out" / "logs" / "gdunit-times.json"
            path.write_text(json.dumps({"suites": suites}), encoding="utf-8")
            os.utime(path, (mtime, mtime))
        self.siblings = (
            f"worktree {self.root.as_posix()}\nHEAD 1\n\nworktree {new.as_posix()}\nHEAD 2\n\n"
            f"worktree {old.as_posix()}\nHEAD 3\n"
        )
        times, source = gdunit.read_times()
        self.assertEqual(len(times), 400)
        self.assertEqual(times["res://tests/unit/s0_test.gd"], 9.0)  # the newest time of a suite both files have
        self.assertEqual(times["res://tests/unit/s399_test.gd"], 400.0)
        self.assertIn("merged by suite", source)


class HistoryRecordTest(Fixture):
    """What a run leaves for verify's history record (#273): each process's exit and seconds, the failing tests."""

    def last_run(self, **kwargs: Any) -> tuple[int, str, dict[str, Any]]:
        rc, text = self.run_test(**kwargs)
        record = gdunit.take_last_run()
        assert record is not None, text
        self.assertIsNone(gdunit.take_last_run(), "taken once")
        return rc, text, record

    def test_a_green_run_records_each_shard_and_no_tests(self) -> None:
        rc, _text, record = self.last_run(shards=2)
        self.assertEqual(rc, 0)
        shards = [{"shard": 1, "rc": 0, "seconds": 2.0}, {"shard": 2, "rc": 0, "seconds": 2.0}]
        self.assertEqual(record, {"shards": shards})

    def test_a_red_shard_records_its_failing_tests_with_the_first_line_of_the_failure(self) -> None:
        self.behaviour[2] = {"rc": 100, "fail": "res://tests/unit/a_test.gd"}
        self.seconds = {"res://tests/unit/a_test.gd": 9.0}
        (self.root / "tools" / "out" / "logs").mkdir(parents=True)
        times = {"suites": {**dict.fromkeys(SUITES, 1.0), "res://tests/integration/c_test.gd": 20.0}}
        (self.root / "tools" / "out" / "logs" / "gdunit-times.json").write_text(json.dumps(times), encoding="utf-8")
        rc, _text, record = self.last_run(shards=2)
        self.assertEqual(rc, 1)
        self.assertEqual([(s["shard"], s["rc"]) for s in record["shards"]], [(1, 0), (2, 100)])
        self.assertEqual(record["failed_tests"], [{"test": "a_test::test_one", "message": "Expecting: 1 but was 2"}])

    def test_a_crashed_shard_records_its_exit_code_without_results(self) -> None:
        self.behaviour[2] = {"rc": 3221225477, "crash": True}
        rc, text, record = self.last_run(shards=2)
        self.assertEqual(rc, 1)
        self.assertIn("shard 2: GdUnit4 crashed or exited unexpectedly (exit 3221225477)", text)
        self.assertEqual(record["shards"][1], {"shard": 2, "rc": 3221225477, "seconds": 2.0, "results": False})
        self.assertEqual(record["shards"][0], {"shard": 1, "rc": 0, "seconds": 2.0})
        self.assertNotIn("failed_tests", record)

    def test_a_timed_out_shard_says_so(self) -> None:
        self.behaviour[1] = {"rc": -1, "crash": True, "timed_out": True}
        rc, _text, record = self.last_run(shards=2)
        self.assertEqual(rc, 1)
        self.assertEqual(record["shards"][0], {"shard": 1, "rc": -1, "seconds": 2.0, "timed_out": True,
                                               "results": False})  # fmt: skip

    def test_orphans_are_recorded_as_such_with_the_suite_and_test_names(self) -> None:
        log = "Run Test Suite: res://tests/unit/b_test.gd\n  res://tests/unit/b_test.gd > test_b PASSED\n"
        self.behaviour[2] = {"rc": 101, "out": log + "WARNING: Detected 2 possible orphan nodes.\n"}
        rc, _text, record = self.last_run(shards=2)
        self.assertEqual(rc, 1)
        self.assertEqual(record["failed_tests"], [{"test": "b_test::test_b", "orphans": 2}])
        self.assertEqual(record["shards"][1]["rc"], 101)

    def test_a_one_process_run_records_its_process_as_shard_1(self) -> None:
        self.behaviour[0] = {"rc": 100, "fail": "res://tests/unit/a_test.gd"}
        rc, _text, record = self.last_run(paths=["tests/unit"])
        self.assertEqual(rc, 1)
        self.assertEqual(record["shards"], [{"shard": 1, "rc": 100, "seconds": 2.0}])
        self.assertEqual([t["test"] for t in record["failed_tests"]], ["a_test::test_one"])

    def test_the_record_is_capped(self) -> None:
        many = [{"test": f"s::test_{i}", "message": "x"} for i in range(gdunit.RECORD_CAP + 5)]
        gdunit._remember([], many)
        record = gdunit.take_last_run()
        assert record is not None
        self.assertEqual(len(record["failed_tests"]), gdunit.RECORD_CAP)
        self.assertEqual(record["failed_tests_more"], 5)
        clipped = gdunit.clip("Expecting:\n" + "x" * 1000)
        self.assertEqual(len(clipped), gdunit.MESSAGE_CAP)
        self.assertTrue(clipped.startswith("Expecting: xxx") and clipped.endswith("..."))

    def test_a_failure_without_a_body_keeps_its_message(self) -> None:
        path = self.root / "r.xml"
        path.write_text('<testsuites><testsuite name="s"><testcase name="t" classname="s">'
                        '<error message="ERROR: res://tests/s.gd:3" type="ABORT"/></testcase></testsuite></testsuites>',
                        encoding="utf-8")  # fmt: skip
        self.assertEqual(gdunit.failed_cases(path), [{"test": "s::t", "message": "ERROR: res://tests/s.gd:3"}])
        self.assertEqual(gdunit.failed_cases(self.root / "missing.xml"), [])

    def test_a_failure_over_several_lines_is_one_line_without_its_stack(self) -> None:
        # As GdUnit4 6.2.1 writes it (the #273 probe's results.xml).
        path = self.root / "r.xml"
        path.write_text(
            '<testsuites><testsuite name="p_test"><testcase name="test_x" classname="p_test">'
            '<failure message="FAILED: res://tests/scratch/p_test.gd:9" type="FAILURE"><![CDATA[\n'
            "Expecting:\n 3\n but was\n 2\n\tat 'test_x' in res://tests/scratch/p_test.gd:9\n]]></failure>"
            "</testcase></testsuite></testsuites>",
            encoding="utf-8",
        )
        self.assertEqual(gdunit.failed_cases(path), [{"test": "p_test::test_x", "message": "Expecting: 3 but was 2"}])

    def test_a_test_with_several_failed_asserts_takes_one_entry_with_its_first(self) -> None:
        path = self.root / "r.xml"
        path.write_text('<testsuites><testsuite name="s">'
                        '<testcase name="t" classname="s"><failure message="a">first</failure>'
                        '<failure message="b">second</failure><error message="c">third</error></testcase>'
                        '<testcase name="u" classname="s"><failure message="d">other</failure></testcase>'
                        "</testsuite></testsuites>", encoding="utf-8")  # fmt: skip
        self.assertEqual(gdunit.failed_cases(path), [{"test": "s::t", "message": "first"},
                                                     {"test": "s::u", "message": "other"}])  # fmt: skip


class OneProcessTest(Fixture):
    def test_named_paths_run_in_one_process_as_before(self) -> None:
        rc, text = self.run_test(paths=["tests/unit", "res://tests/integration/c_test.gd"])
        self.assertEqual(rc, 0, text)
        self.assertEqual(len(self.calls), 1)
        call = self.calls[0]
        self.assertEqual(call["log"], "test")
        self.assertIsNone(call["env"])
        self.assertEqual(
            call["args"],
            ["--headless", "-s", "res://addons/gdUnit4/bin/GdUnitCmdTool.gd", "--ignoreHeadlessMode", "-c",
             "-a", "res://tests/unit", "-a", "res://tests/integration/c_test.gd",
             "-rd", "res://tools/out/gdunit", "-rc", "1"],
        )  # fmt: skip
        self.assertIn("4 tests passed (report: tools/out/gdunit/report_1/results.xml)", text)

    def test_one_shard_is_the_one_process_run_of_every_folder(self) -> None:
        rc, _ = self.run_test(shards=1)
        self.assertEqual(rc, 0)
        self.assertEqual([c["log"] for c in self.calls], ["test"])
        folders = ["res://tests/harness", "res://tests/ignored", "res://tests/integration", "res://tests/unit"]
        self.assertEqual([a for a in self.calls[0]["args"] if a.startswith("res://tests")], folders)

    def test_named_paths_stay_one_process_with_the_environment_variable_set(self) -> None:
        # mutants (#200) calls gdunit.main(paths, run_import=False) and reads report_*/results.xml
        with mock.patch.dict(os.environ, {gdunit.SHARDS_VAR: "4"}):
            rc, text = self.run_test(paths=["tests/unit"])
        self.assertEqual(rc, 0, text)
        self.assertEqual([c["log"] for c in self.calls], ["test"])
        self.assertIsNone(self.calls[0]["env"])
        self.assertIn("report: tools/out/gdunit/report_1/results.xml", text)

    def test_the_environment_variable_sets_the_count_for_a_run_without_paths(self) -> None:
        with mock.patch.dict(os.environ, {gdunit.SHARDS_VAR: "1"}):
            self.run_test()
        self.assertEqual([c["log"] for c in self.calls], ["test"])


class CountTest(unittest.TestCase):
    def test_half_the_logical_cpus_at_most_the_cap(self) -> None:
        cap = gdunit.SHARD_CAP
        self.assertEqual([gdunit.default_shards(n) for n in (1, 2, 4, 6)], [1, 1, 2, min(3, cap)])
        self.assertEqual(gdunit.default_shards(64), cap)

    def test_the_count_and_why(self) -> None:
        with (
            mock.patch.object(gdunit, "app_data_var", return_value="APPDATA"),
            mock.patch.dict(os.environ, {gdunit.SHARDS_VAR: ""}),
        ):
            self.assertEqual(gdunit.shard_count(None, 4), (4, "--shards 4"))
            self.assertEqual(gdunit.shard_count(["tests/unit"], None), (1, "named paths"))
            self.assertEqual(gdunit.shard_count(["tests/unit"], 2), (2, "--shards 2"))
            with mock.patch.dict(os.environ, {gdunit.SHARDS_VAR: "4"}):
                self.assertEqual(gdunit.shard_count(["tests/unit"], None), (1, "named paths"))
            with mock.patch.object(gdunit, "default_shards", return_value=3):
                self.assertEqual(gdunit.shard_count(None, None)[0], 3)
            with mock.patch.dict(os.environ, {gdunit.SHARDS_VAR: "2"}):
                self.assertEqual(gdunit.shard_count(None, None), (2, f"{gdunit.SHARDS_VAR}=2"))
            for wrong in ("0", "two"):
                with self.subTest(wrong=wrong), mock.patch.dict(os.environ, {gdunit.SHARDS_VAR: wrong}):
                    with self.assertRaises(common.Failure):
                        gdunit.shard_count(None, None)
            with self.assertRaises(common.Failure):
                gdunit.shard_count(None, 0)

    def test_no_shards_without_a_per_process_user_dir(self) -> None:
        with mock.patch.object(gdunit, "app_data_var", return_value=None), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(gdunit.shard_count(None, 3), (1, "no per-process user://"))


class PlanTest(Fixture):
    def test_the_scan_finds_the_suites_a_one_process_run_finds(self) -> None:
        files = gdunit.script_files(gdunit.selectors(None, self.root / "tests"))
        self.assertNotIn("res://tests/ignored/e_test.gd", files)
        self.assertEqual(gdunit.static_suites(files), SUITES)
        twice = gdunit.script_files(["res://tests/unit", "res://tests/unit/a_test.gd", "res://tests/none"])
        self.assertEqual(twice, ["res://tests/unit/a_test.gd", "res://tests/unit/b_test.gd"])

    def test_longest_first_to_the_least_loaded_shard(self) -> None:
        costs = {"a": 10.0, "b": 6.0, "c": 5.0, "d": 4.0, "e": 0.0, "f": 0.0}
        plan = gdunit.plan_shards(costs, 2)
        self.assertEqual(plan, [["a", "d"], ["b", "c", "e", "f"]])
        self.assertEqual(gdunit.plan_shards(costs, 4), [["a"], ["b"], ["c"], ["d", "e", "f"]])

    def test_a_suite_without_a_time_counts_as_the_mean(self) -> None:
        suites = {"x": ["test_a"], "y": ["test_b"], "z": []}
        costs = gdunit.estimates(["x", "y", "z", "helper"], suites, {"x": 4.0, "z": 2.0})
        self.assertEqual(costs, {"x": 4.0, "y": 3.0, "z": 2.0, "helper": 0.0})
        self.assertEqual(gdunit.estimates(["x"], suites, {}), {"x": 1.0})

    def test_times_merge_and_forget_deleted_suites(self) -> None:
        report = self.root / "results.xml"
        report.write_text(results_xml(["res://tests/unit/a_test.gd"], seconds={"res://tests/unit/a_test.gd": 7.5}),
                          encoding="utf-8")  # fmt: skip
        gdunit.TIMES.parent.mkdir(parents=True)
        old = {
            "res://tests/unit/a_test.gd": 1.0,
            "res://tests/unit/b_test.gd": 2.0,
            "res://tests/unit/gone_test.gd": 3.0,
        }
        gdunit.TIMES.write_text(json.dumps({"suites": old}), encoding="utf-8")
        gdunit.record_times([report])
        self.assertEqual(
            json.loads(gdunit.TIMES.read_text(encoding="utf-8"))["suites"],
            {"res://tests/unit/a_test.gd": 7.5, "res://tests/unit/b_test.gd": 2.0},
        )

    def test_the_recent_times_start_from_the_last_time_and_forget_deleted_suites(self) -> None:
        # A file from before #1804 holds the last times only: each becomes its suite's first recent time.
        a, b, gone = "res://tests/unit/a_test.gd", "res://tests/unit/b_test.gd", "res://tests/unit/gone_test.gd"
        report = self.root / "results.xml"
        report.write_text(results_xml([a], seconds={a: 7.5}), encoding="utf-8")
        gdunit.TIMES.parent.mkdir(parents=True)
        gdunit.TIMES.write_text(json.dumps({"suites": {a: 9.0, b: 2.0, gone: 3.0}}), encoding="utf-8")
        gdunit.record_times([report])
        self.assertEqual(json.loads(gdunit.TIMES.read_text(encoding="utf-8"))["suites_recent"], {a: [9.0, 7.5]})
        self.assertEqual(gdunit.slowest_times(), {a: 9.0, b: 2.0})
        # A history grows by the run's time, and a deleted suite's history goes; a value that is no list is dropped.
        recent = {a: [5.0], gone: [3.0, 4.0], b: "12"}
        gdunit.TIMES.write_text(json.dumps({"suites": {a: 5.0}, "suites_recent": recent}), encoding="utf-8")
        gdunit.record_times([report])
        self.assertEqual(json.loads(gdunit.TIMES.read_text(encoding="utf-8"))["suites_recent"], {a: [5.0, 7.5]})


class FixedFpsTest(Fixture):
    """`test --fixed-fps` (#280): the listed suites at fixed fps in shards of their own, by default in a run without
    paths (#341: verify and CI), in a second process with one process at a time; named paths and `--real-time`
    real-time throughout."""

    C, D = "res://tests/integration/c_test.gd", "res://tests/integration/d_test.gd"
    A, B = "res://tests/unit/a_test.gd", "res://tests/unit/b_test.gd"

    def setUp(self) -> None:
        super().setUp()
        patch = mock.patch.object(gdunit, "FIXED_FPS_SUITES", (self.C, self.D))
        patch.start()
        self.addCleanup(patch.stop)

    def fixed_calls(self) -> list[dict[str, Any]]:
        return [call for call in self.calls if "--fixed-fps" in call["args"]]

    def times(self) -> dict[str, Any]:
        return json.loads((self.root / "tools" / "out" / "logs" / "gdunit-times.json").read_text(encoding="utf-8"))

    def test_real_time_and_named_paths_by_default_get_no_engine_args(self) -> None:
        # `--real-time`, and named paths without the flag (a probe copy of a listed suite in tests/scratch/ for the
        # #222 recipe of .claude/rules/tests.md), run every suite real-time.
        rc, text = self.run_test(shards=3, fixed_fps=False)
        self.assertEqual(rc, 0, text)
        self.assertIn("test --real-time", text)
        self.assertEqual(self.run_test(paths=["tests/integration"])[0], 0)
        self.assertEqual(self.run_test(paths=["tests/integration", "tests/unit"], shards=2)[0], 0)
        self.assertEqual(len(self.calls), 6)
        self.assertEqual(self.fixed_calls(), [])
        self.assertNotIn("fixed_fps", self.times())

    def test_by_default_a_run_without_paths_takes_the_listed_suites_at_fixed_fps(self) -> None:
        # #341, the engineer's option (b) on PR #323: what verify and CI run.
        rc, text = self.run_test(shards=3)
        self.assertEqual(rc, 0, text)
        fixed = self.fixed_calls()
        self.assertEqual(len(fixed), 1)
        self.assertEqual([s for s in fixed[0]["selected"] if SUITES.get(s)], [self.C, self.D])
        self.assertEqual(len(self.calls), 3)
        self.assertIn("by those times at --fixed-fps 60", text)
        self.assertEqual(sorted(self.times()["fixed_fps"]), [self.C, self.D])

    def in_turn(self, text: str) -> None:
        """Two processes one after another, the real-time one first, both on the default user://; the listed suites
        at fixed fps in the second."""
        self.assertEqual(len(self.calls), 2, text)
        first, second = self.calls
        self.assertNotIn("--fixed-fps", first["args"])
        self.assertEqual([s for s in first["selected"] if SUITES.get(s)], [self.A, self.B])
        self.assertEqual(self.fixed_calls(), [second])
        self.assertEqual([call["log"] for call in self.calls], ["test-shard1", "test-shard2"])
        self.assertEqual([s for s in second["selected"] if SUITES.get(s)], [self.C, self.D])
        self.assertEqual([call["env"] for call in self.calls], [None, None])
        self.assertIn("so 2 GdUnit4 processes one after another, the real-time suites first", text)
        self.assertIn("4 suites and 5 test cases ran in 2 processes", text)
        self.assertEqual(sorted(self.times()["fixed_fps"]), [self.C, self.D])

    def test_by_default_one_process_at_a_time_runs_the_listed_suites_at_fixed_fps_after_the_rest(self) -> None:
        # A machine with one shard (2 or 3 CPUs, PRIME_TEST_SHARDS=1, no per-process user://) runs the clock CI does:
        # `verify` there fails where CI would. The two never overlap, so neither needs a user:// of its own.
        rc, text = self.run_test(shards=1)
        self.assertEqual(rc, 0, text)
        self.assertIn("test: one process at a time (--shards 1)", text)
        self.in_turn(text)
        self.calls.clear()
        with mock.patch.object(gdunit, "app_data_var", return_value=None):
            rc, text = self.run_test(shards=3)
        self.assertEqual(rc, 0, text)
        self.assertIn("test: one process at a time (no per-process user://)", text)
        self.in_turn(text)

    def test_one_process_at_a_time_stops_on_neither_shards_failure(self) -> None:
        # The fixed-fps process runs after a red real-time one, and its own failure fails the run.
        self.behaviour[1] = {"rc": 100, "fail": "res://tests/unit/a_test.gd"}
        self.behaviour[2] = {"rc": 100, "fail": self.C}
        rc, text = self.run_test(shards=1)
        self.assertEqual(rc, 1)
        self.assertEqual(len(self.calls), 2)
        self.assertIn("a_test::test_one: FAILED", text)
        self.assertIn("FAIL  shard 1: exit 100: tests failed", text)
        self.assertIn("FAIL  shard 2: exit 100: tests failed", text)

    def test_one_process_at_a_time_without_a_listed_suite_is_one_process(self) -> None:
        with mock.patch.object(gdunit, "FIXED_FPS_SUITES", ()):
            rc, text = self.run_test(shards=1)
        self.assertEqual(rc, 0, text)
        self.assertEqual([call["log"] for call in self.calls], ["test"])
        self.assertEqual(self.fixed_calls(), [])

    def test_a_stale_list_is_named_by_the_list_not_by_a_flag_nobody_gave(self) -> None:
        gone = "res://tests/integration/gone_test.gd"
        with mock.patch.object(gdunit, "FIXED_FPS_SUITES", (self.C, self.D, gone)):
            rc, text = self.run_test(shards=3)
        self.assertEqual(rc, 0, text)
        self.assertIn(f"gdunit.FIXED_FPS_SUITES: listed suites the scan did not find (1): {gone}; update the list", text)
        self.assertNotIn("--fixed-fps:", text)

    def test_verifys_test_step_runs_the_listed_suites_at_fixed_fps(self) -> None:
        # The pin of #341: verify's step (and so CI's, which runs verify) is `test` with no paths, in CI's 2 shards.
        with mock.patch.object(gdunit, "default_shards", return_value=2), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(verify.steps()["test"](), 0)
        self.assertEqual(len(self.calls), 2)
        fixed = self.fixed_calls()
        self.assertEqual(len(fixed), 1)
        self.assertEqual([s for s in fixed[0]["selected"] if SUITES.get(s)], [self.C, self.D])
        args = fixed[0]["args"]
        self.assertEqual(args[args.index("--fixed-fps") : args.index("-s")], ["--fixed-fps", "60"])

    def test_the_listed_suites_run_in_a_shard_of_their_own_at_fixed_fps(self) -> None:
        rc, text = self.run_test(shards=3, fixed_fps=True)
        self.assertEqual(rc, 0, text)
        self.assertEqual(len(self.calls), 3)
        fixed = self.fixed_calls()
        self.assertEqual(len(fixed), 1)
        self.assertEqual([s for s in fixed[0]["selected"] if SUITES.get(s)], [self.C, self.D])
        args = fixed[0]["args"]
        self.assertEqual(args[args.index("--fixed-fps") + 1], gdunit.FIXED_FPS)
        self.assertLess(args.index("--fixed-fps"), args.index("-s"))
        others = [s for call in self.calls if call not in fixed for s in call["selected"] if SUITES.get(s)]
        self.assertEqual(sorted(others), [self.A, self.B])
        self.assertIn("4 suites and 5 test cases ran in 3 processes", text)
        self.assertIn("by those times at --fixed-fps 60", text)
        times = self.times()
        self.assertEqual(sorted(times["fixed_fps"]), [self.C, self.D])
        self.assertEqual(sorted(times["suites"]), [self.A, self.B])

    def test_named_paths_with_the_flag_run_at_fixed_fps_in_one_process(self) -> None:
        rc, text = self.run_test(paths=["tests/unit"], fixed_fps=True)
        self.assertEqual(rc, 0, text)
        self.assertEqual(
            [call["args"] for call in self.calls],
            [["--headless", "--fixed-fps", "60", "-s", "res://addons/gdUnit4/bin/GdUnitCmdTool.gd",
              "--ignoreHeadlessMode", "-c", "-a", "res://tests/unit", "-rd", "res://tools/out/gdunit", "-rc", "1"]],
        )  # fmt: skip
        self.assertEqual(sorted(self.times()), ["fixed_fps", "fixed_fps_recent"])

    def test_named_paths_with_the_flag_run_at_fixed_fps_in_every_shard(self) -> None:
        # Named paths in shards: every suite runs at fixed fps, the listed ones and the rest alike.
        rc, text = self.run_test(paths=["tests/integration", "tests/unit"], shards=2, fixed_fps=True)
        self.assertEqual(rc, 0, text)
        self.assertEqual(len(self.calls), 2)
        for call in self.calls:
            args = call["args"]
            self.assertIn("--fixed-fps", args)
            self.assertLess(args.index("--fixed-fps"), args.index("-s"))
        ran = sorted(s for call in self.calls for s in call["selected"] if SUITES.get(s))
        self.assertEqual(ran, [self.C, self.D, self.A, self.B])
        self.assertEqual(sorted(self.times()), ["fixed_fps", "fixed_fps_recent"])

    def test_a_fixed_fps_shards_watchdog_reads_the_fixed_fps_history(self) -> None:
        # #1804: the listed suites' slow real-time history (900 s each) must not set the watchdog of the shard that
        # runs them at fixed fps (a few seconds), nor a fast fixed-fps history that of a real-time shard.
        (self.root / "tools" / "out" / "logs").mkdir(parents=True)
        times = {"suites": {self.A: 1.0, self.B: 1.0}, "suites_recent": {self.C: [900.0], self.D: [900.0]},
                 "fixed_fps": {self.C: 2.0, self.D: 3.0}, "fixed_fps_recent": {self.C: [2.0], self.D: [3.0]}}  # fmt: skip
        (self.root / "tools" / "out" / "logs" / "gdunit-times.json").write_text(json.dumps(times), encoding="utf-8")
        rc, text = self.run_test(shards=3, fixed_fps=True)
        self.assertEqual(rc, 0, text)
        self.assertTrue(self.fixed_calls())
        self.assertEqual({call["timeout"] for call in self.fixed_calls()}, {gdunit.TIMEOUT})

    def test_the_flag_without_paths_and_one_process_at_a_time_runs_the_two_in_turn(self) -> None:
        # Before #341 this refused (a fixed-fps shard of its own needed a second process at once): now it runs the
        # listed suites in a second process after the rest, as the default does.
        rc, text = self.run_test(shards=1, fixed_fps=True)
        self.assertEqual(rc, 0, text)
        self.assertIn("test --fixed-fps (60)", text)
        self.in_turn(text)

    def test_fixed_fps_times_are_kept_apart(self) -> None:
        (self.root / "tools" / "out" / "logs").mkdir(parents=True)
        old = {self.A: 30.0, self.B: 30.0, self.C: 50.0, self.D: 50.0}
        (self.root / "tools" / "out" / "logs" / "gdunit-times.json").write_text(
            json.dumps({"suites": old}), encoding="utf-8"
        )
        # No time at fixed fps yet: 50 s real-time over the speed-up puts both fixed suites in one shard of three
        # (at 50 s each they would take two).
        self.seconds = {self.A: 30.0, self.B: 30.0, self.C: 2.0, self.D: 3.0}
        rc, text = self.run_test(shards=3, fixed_fps=True)
        self.assertEqual(rc, 0, text)
        self.assertEqual(len(self.fixed_calls()), 1)
        self.assertIn(f"by their real-time seconds / {gdunit.FIXED_FPS_SPEEDUP:g}", text)
        times = self.times()
        self.assertEqual((times["suites"], times["fixed_fps"]), (old, {self.C: 2.0, self.D: 3.0}))
        self.assertEqual(self.run_test(shards=3, fixed_fps=False)[0], 0)  # a real-time run keeps the fixed-fps map
        self.assertEqual(self.times()["fixed_fps"], {self.C: 2.0, self.D: 3.0})
        self.assertEqual(self.times()["suites"][self.C], 2.0)
        rc, text = self.run_test(shards=3, fixed_fps=True)
        self.assertEqual(rc, 0, text)
        self.assertIn("at --fixed-fps 60 by tools/out/logs/gdunit-times.json", text)


class HalvesTest(Fixture):
    """`test`'s halves (#980): CI's parts test-1 and test-2 (verify's steps of the same names) run one half each of
    a run without paths, sharded and clocked as it is; between them every script once."""

    A, B = "res://tests/unit/a_test.gd", "res://tests/unit/b_test.gd"
    C, D = "res://tests/integration/c_test.gd", "res://tests/integration/d_test.gd"

    def setUp(self) -> None:
        super().setUp()
        patch = mock.patch.object(gdunit, "HALF_ONE", ("res://tests/integration/",))
        patch.start()
        self.addCleanup(patch.stop)

    def selected(self) -> list[str]:
        return [item for call in self.calls for item in call["selected"]]

    def suites_of(self, items: list[str]) -> list[str]:
        return sorted(item for item in items if SUITES.get(item))

    def step_run(self, name: str) -> list[str]:
        """What verify's step ran, in CI's 2 shards: every script given to GdUnit4."""
        self.calls.clear()
        with mock.patch.object(gdunit, "default_shards", return_value=2), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(verify.steps()[name](), 0)
        return self.selected()

    def test_the_two_halves_are_the_run_without_paths_every_script_in_one(self) -> None:
        tests = self.root / "tests"
        one, two = gdunit.half_scripts(1, tests), gdunit.half_scripts(2, tests)
        self.assertEqual(one, ["res://tests/integration/c_test.gd", "res://tests/integration/d_test.gd",
                               "res://tests/integration/outside.gd"])  # fmt: skip
        self.assertEqual(sorted(one + two), sorted(gdunit.script_files(gdunit.selectors(None, tests))))
        self.assertTrue(set(one).isdisjoint(two))

    def test_verifys_halves_run_between_them_what_its_test_step_runs_each_script_once(self) -> None:
        # The acceptance test of #980: the union of CI's two test parts is the one `test` step, with no overlap.
        whole = self.step_run("test")
        one, two = self.step_run("test-1"), self.step_run("test-2")
        self.assertEqual(sorted(one + two), sorted(whole))
        self.assertEqual(len(one + two), len(set(one + two)), "no script in both halves, nor twice in one")
        self.assertEqual(self.suites_of(one), [self.C, self.D])
        self.assertEqual(self.suites_of(two), [self.A, self.B])

    def test_a_half_runs_in_shards_judged_against_its_own_scan(self) -> None:
        rc, text = self.run_test(shards=2, half=2)
        self.assertEqual(rc, 0, text)
        self.assertEqual(sorted(call["log"] for call in self.calls), ["test-shard1", "test-shard2"])
        self.assertIn("test: half 2 of 2 of a run without paths (gdunit.half_of, #980): 4 scripts", text)
        self.assertIn("2 suites and 3 test cases ran in 2 processes; a one-process scan finds 2 suites with 3", text)
        times = json.loads((self.root / "tools" / "out" / "logs" / "gdunit-times.json").read_text(encoding="utf-8"))
        self.assertEqual(sorted(times["suites"]), [self.A, self.B])

    def test_a_half_in_one_process_runs_only_its_scripts(self) -> None:
        rc, text = self.run_test(shards=1, half=1)
        self.assertEqual(rc, 0, text)
        self.assertEqual([call["log"] for call in self.calls], ["test"])
        self.assertEqual(self.selected(), gdunit.half_scripts(1, self.root / "tests"))
        self.assertEqual(self.calls[0]["args"][-4:], ["-rd", "res://tools/out/gdunit", "-rc", "1"])

    def test_the_listed_suites_are_in_the_first_half_and_the_second_has_no_fixed_fps_shard(self) -> None:
        with mock.patch.object(gdunit, "HALF_ONE", ()), mock.patch.object(gdunit, "FIXED_FPS_SUITES", (self.C, self.D)):
            self.assertEqual([gdunit.half_of(res) for res in (self.A, self.C, self.D)], [2, 1, 1])
            rc, text = self.run_test(shards=2, half=2)
            self.assertEqual(rc, 0, text)
            self.assertNotIn("update the list", text, "a listed suite of the other half is not stale")
            self.assertFalse([call for call in self.calls if "--fixed-fps" in call["args"]])
            self.calls.clear()
            rc, text = self.run_test(shards=2, half=1)
            self.assertEqual(rc, 0, text)
        self.assertEqual(len(self.calls), 2)
        self.assertTrue(all("--fixed-fps" in call["args"] for call in self.calls))
        self.assertEqual(self.suites_of(self.selected()), [self.C, self.D])

    def test_a_half_takes_no_paths_and_there_are_two(self) -> None:
        with self.assertRaises(gdunit.Failure):
            self.run_test(paths=["tests/unit"], half=1)
        with self.assertRaises(gdunit.Failure) as caught:
            self.run_test(half=3)
        self.assertIn("no half 3 of `test` (the halves: 1, 2)", str(caught.exception))
        self.assertEqual(self.calls, [])


class RepoHalvesTest(unittest.TestCase):
    """This repo's halves (#980): CI's two test parts run every suite of a run without paths once between them."""

    def test_the_halves_split_this_repos_tests_with_every_suite_in_one(self) -> None:
        tests = gdunit.ROOT / "tests"
        whole = gdunit.script_files(gdunit.selectors(None, tests))
        one, two = (gdunit.half_scripts(half, tests) for half in gdunit.HALF_IDS)
        self.assertEqual(sorted(one + two), sorted(whole))
        self.assertTrue(set(one).isdisjoint(two))
        suites = [{res for res, found in gdunit.static_suites(half).items() if found} for half in (one, two)]
        self.assertEqual(suites[0] | suites[1], {res for res, found in gdunit.static_suites(whole).items() if found})
        for found in suites:  # each half has suites enough for CI's two shards
            self.assertGreaterEqual(len(found), 2)
        self.assertLessEqual(set(gdunit.FIXED_FPS_SUITES), suites[0], "the fixed-fps shard is the first half's")
        for folder in gdunit.HALF_ONE:  # a stale folder would move its share to the second half unseen
            self.assertTrue(folder.endswith("/"), folder)
            self.assertTrue(any(res.startswith(folder) for res in suites[0] - set(gdunit.FIXED_FPS_SUITES)), folder)


class SplitTest(unittest.TestCase):
    """split_shards (pure), and the list itself against the real project (no ROOT patch)."""

    def test_split_balances_the_two_groups(self) -> None:
        costs = {"f1": 30.0, "f2": 10.0, "r1": 50.0, "r2": 40.0, "r3": 30.0, "h": 0.0}
        self.assertEqual(
            gdunit.split_shards(costs, {"f1", "f2"}, 4),
            [(["f1", "f2"], True), (["r1"], False), (["r2"], False), (["h", "r3"], False)],
        )
        # A tie between one and two fixed shards (20 s either way) takes one.
        ties = {"f1": 10.0, "f2": 10.0, "r1": 10.0, "r2": 10.0}
        self.assertEqual(gdunit.split_shards(ties, {"f1", "f2"}, 3),
                         [(["f1", "f2"], True), (["r1"], False), (["r2"], False)])  # fmt: skip

    def test_every_shard_gets_a_suite_that_costs_something(self) -> None:
        costs = {"f1": 1.0, "f2": 1.0, "f3": 1.0, "r1": 100.0, "h": 0.0}
        plan = gdunit.split_shards(costs, {"f1", "f2", "f3"}, 4)
        self.assertEqual(plan, [(["f1"], True), (["f2"], True), (["f3"], True), (["h", "r1"], False)])

    def test_one_group_alone_is_plan_shards(self) -> None:
        costs = {"a": 10.0, "b": 6.0, "c": 5.0, "h": 0.0}
        plan = gdunit.plan_shards(costs, 2)
        self.assertEqual(gdunit.split_shards(costs, set(), 2), [(shard, False) for shard in plan])
        self.assertEqual(gdunit.split_shards(costs, {"a", "b", "c"}, 2), [(shard, True) for shard in plan])

    def test_the_listed_suites_exist_and_are_suites_in_this_repo(self) -> None:
        # The stale-list guard: a renamed or moved suite fails here, not quietly in a --fixed-fps run.
        found = gdunit.static_suites(list(gdunit.FIXED_FPS_SUITES))
        self.assertEqual(sorted(found), sorted(gdunit.FIXED_FPS_SUITES))
        self.assertTrue(all(found.values()), found)
        # 60 frames a second is one physics step a frame only at 60 physics ticks per second (the default).
        project = (gdunit.ROOT / "project.godot").read_text(encoding="utf-8")
        ticks = re.search(r"^common/physics_ticks_per_second=(\d+)", project, re.M)
        self.assertTrue(ticks is None or ticks.group(1) == gdunit.FIXED_FPS,
                        "--fixed-fps 60 must stay one physics step per frame (#280)")  # fmt: skip
        self.assertEqual(gdunit.FIXED_FPS, "60")


class MergeTest(unittest.TestCase):
    def test_merge_sums_the_totals_and_coverage_counts_against_the_scan(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            one, two = Path(tmp) / "1.xml", Path(tmp) / "2.xml"
            one.write_text(results_xml(["res://tests/unit/b_test.gd", "res://tests/unit/a_test.gd"],
                                       fail="res://tests/unit/a_test.gd"), encoding="utf-8")  # fmt: skip
            two.write_text(results_xml(["res://tests/integration/c_test.gd", "res://tests/unit/b_test.gd"]),
                           encoding="utf-8")  # fmt: skip
            merged = gdunit.merge_junit([one, two])
        self.assertEqual({k: merged.get(k) for k in ("tests", "failures", "name")},
                         {"tests": "5", "failures": "1", "name": "merged"})  # fmt: skip
        keys = [gdunit.suite_key(s) for s in merged.iter("testsuite")]
        self.assertEqual(keys, ["res://tests/integration/c_test.gd", "res://tests/unit/a_test.gd",
                                "res://tests/unit/b_test.gd", "res://tests/unit/b_test.gd"])  # fmt: skip
        expected = {k: v for k, v in SUITES.items() if k != "res://tests/harness/net_suite.gd"}
        expected["res://tests/unit/a_test.gd"] = ["test_one", "test_two", "test_three"]
        problems, warnings, line = gdunit.coverage(expected, merged, 2)
        self.assertEqual(
            problems,
            [
                "suites that a one-process run would run but that never ran (1): res://tests/integration/d_test.gd",
                "suites that ran in more than one shard (1): res://tests/unit/b_test.gd",
                "suites that ran without some of their test functions (1): res://tests/unit/a_test.gd (test_three)",
            ],
        )
        self.assertEqual(warnings, [])
        self.assertEqual(line, "3 suites and 5 test cases ran in 2 processes; "
                               "a one-process scan finds 4 suites with 6 test functions")  # fmt: skip
        _, warnings, _ = gdunit.coverage({}, merged, 2)
        self.assertIn("suites that ran (once each) but the runner's scan did not expect (3)", warnings[0])


class CliTest(unittest.TestCase):
    def test_shards_reach_main_and_repeat(self) -> None:
        with mock.patch.object(gdunit, "main", return_value=0) as main, mock.patch.object(gdunit, "repeat", return_value=0) as rep:
            self.assertEqual(cli.main(["test", "--shards", "1"]), 0)
            self.assertEqual(cli.main(["test", "--repeat", "2", "--shards", "2"]), 0)  # #817: sharded runs
        main.assert_called_once_with(paths=None, shards=1)
        rep.assert_called_once_with(2, paths=None, shards=2)

    def test_the_clock_flags_reach_main_only_when_given(self) -> None:
        with mock.patch.object(gdunit, "main", return_value=0) as main:
            self.assertEqual(cli.main(["test", "--fixed-fps", "--shards", "4"]), 0)
            self.assertEqual(cli.main(["test", "tests/unit", "--fixed-fps"]), 0)
            self.assertEqual(cli.main(["test", "--real-time"]), 0)
            self.assertEqual(cli.main(["test"]), 0)
        self.assertEqual(
            main.call_args_list,
            [mock.call(paths=None, shards=4, fixed_fps=True), mock.call(paths=["tests/unit"], fixed_fps=True),
             mock.call(paths=None, fixed_fps=False), mock.call(paths=None)],
        )  # fmt: skip

    def test_fixed_fps_and_real_time_exclude_each_other(self) -> None:
        with contextlib.redirect_stderr(io.StringIO()) as err, self.assertRaises(SystemExit):
            cli.build_parser().parse_args(["test", "--fixed-fps", "--real-time"])
        self.assertIn("not allowed with argument", err.getvalue())


if __name__ == "__main__":
    unittest.main()
