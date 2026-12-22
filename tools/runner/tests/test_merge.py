"""merge-check and merge (#181): the symbol reader, the semantic check on the M4 failures rebuilt as small git
repositories, the trial, the merge's refusals and pushes, and the commands a manager types through the guard."""

import collections
import json
import os
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from runner import cli, common, guard, lfs_suites, merge, permissions
from runner.common import ROOT, Failure, Result, force_rmtree

MAIN = re.sub(r"[\\/]\.claude[\\/]worktrees[\\/][^\\/]+$", "", str(ROOT)).replace("\\", "/")
RULES = permissions.Rules.load(ROOT / ".claude" / "settings.json")

# --- the M4 failures, rebuilt -----------------------------------------------------------------------------------------

PLAYER_RULES = """class_name PlayerRules
extends Resource
## How players move.

@export var walk_speed_mps := 4.0
@export var ghost_speed_factor := 0.5


func speed(downed: bool) -> float:
\tvar factor := ghost_speed_factor if downed else 1.0
\treturn walk_speed_mps * factor
"""
BASE_MODE = """[gd_resource type="Resource" script_class="PlayerRules" load_steps=2 format=3]

[ext_resource type="Script" path="res://core/content/player_rules.gd" id="1"]

[resource]
script = ExtResource("1")
walk_speed_mps = 4.0
ghost_speed_factor = 0.4
"""
CONTROLLER = """class_name PlayerController
extends CharacterBody3D

var rules: PlayerRules


func _speed() -> float:
\treturn rules.walk_speed_mps
"""
WIRE_SCHEMA = """class_name WireSchema
extends RefCounted

const VERSION := 3


static func _events() -> Array[WireRow]:
\treturn [
\t\t_down(58, &"Disconnecting", 33, [_id("reason")]),
\t\t_down(59, &"KnockedDown", 16, [_peer("peer"), _vec3("position")]),
\t]


static func _state_and_voice() -> Array[WireRow]:
\tvar avatar := (
\t\tWireField
\t\t. record(
\t\t\t"",
\t\t\t[
\t\t\t\t_vec3("position"),
\t\t\t\tWireField.bits(PackedStringArray(["downed"])),
\t\t\t\tWireField.maybe("held_item", WireField.Type.ITEM),
\t\t\t]
\t\t)
\t)
\tvar avatars := WireField.map("avatars", _peer(""), avatar, 15, false)
\tvar snapshot := _row(
\t\t96,
\t\t&"Snapshot",
\t\t1024,
\t\t[_of("tick", _tick()), avatars]
\t)
\tvar voice_up := _row(112, &"VoiceUp", 502, [_u16("seq")])
\treturn [snapshot, voice_up]
"""
SNAPSHOT_TEST = """extends GdUnitTestSuite


func _snapshot(tick: int, at: Vector3) -> void:
\tvar avatar := {
\t\t"position": at,
\t\t"downed": false,
\t\t"held_item": -1,
\t}
\t_harness.send_message(WireMessage.new(&"Snapshot", {"tick": tick, "avatars": {1: avatar}}))
"""
RUNNER_VERIFY = '''"""The runner's verify, cut down."""


def write(text: str) -> None:
    print(text)


def main() -> int:
    write("verify")
    return 0


class _Quiet:
    def write(self, _text: str) -> None:
        pass

    def flush(self) -> None:
        pass
'''


# #210 gave `gdunit.main` the parameter `shards` with a default; #200 (mutants) still called it the old way.
GDUNIT = '''"""`test`, cut down."""


def main(paths: list[str] | None = None, run_import: bool = True) -> int:
    """`test`."""
    return 0 if run_import else len(paths or [])
'''
GDUNIT_210 = GDUNIT.replace("run_import: bool = True)", "run_import: bool = True, shards: int | None = None)")
MUTANTS_200 = {
    "tools/runner/mutants.py": "from . import gdunit\n\n\ndef step(paths: list[str]) -> int:\n"
    "    return gdunit.main(paths=paths, run_import=False)\n",
    "tools/runner/tests/test_mutants.py": "import inspect\nimport unittest\n\nfrom runner import gdunit\n\n\n"
    "class StepTest(unittest.TestCase):\n    def test_step(self) -> None:\n"
    '        self.assertIn("run_import", inspect.signature(gdunit.main).parameters)\n',
}


def _git(where: Path, *args: str) -> str:
    res = subprocess.run(
        ["git", *args], cwd=where, capture_output=True, text=True, encoding="utf-8", timeout=120,
        env={**os.environ, "GIT_TERMINAL_PROMPT": "0"},
    )  # fmt: skip
    if res.returncode != 0:
        raise AssertionError(f"git {' '.join(args)} failed: {res.stderr}")
    return res.stdout.strip()


# The nightly `lfs` job's lists, which the gate reads (#1809).
NIGHTLY = (
    "jobs:\n  lfs:\n    env:\n      LFS_INCLUDE: assets/hands/**,assets/mug/mug.glb\n"
    "      LFS_SUITES: tests/hands_test.gd\n"
)


class Repo:
    """A bare remote and a clone of it whose main holds `files` and, pushed, release/m1: the way the runner sees
    origin. Built once per test class and copied for each test (each git call costs about 60 ms on Windows)."""

    templates: dict[type, tuple[Path, str]] = {}

    def __init__(self, test: unittest.TestCase, files: dict[str, str | None]) -> None:
        template, self.base = self._template(type(test), files)
        self.tmp = Path(tempfile.mkdtemp(prefix="merge-"))
        test.addCleanup(force_rmtree, str(self.tmp))
        shutil.copytree(template, self.tmp, dirs_exist_ok=True)
        self.work = self.tmp / "work"
        config = self.work / ".git" / "config"
        text = config.read_text(encoding="utf-8").replace(template.as_posix(), self.tmp.as_posix())
        config.write_text(text, encoding="utf-8", newline="\n")

    @classmethod
    def _template(cls, owner: type, files: dict[str, str | None]) -> tuple[Path, str]:
        if owner not in cls.templates:
            tmp = Path(tempfile.mkdtemp(prefix="merge-template-"))
            owner.addClassCleanup(force_rmtree, str(tmp))  # type: ignore[attr-defined]
            owner.addClassCleanup(cls.templates.pop, owner)  # type: ignore[attr-defined]
            _git(tmp, "init", "-q", "--bare", "-b", "main", "remote.git")
            _git(tmp, "clone", "-q", (tmp / "remote.git").as_posix(), "work")
            work = tmp / "work"
            for key, value in (
                ("user.name", "t"), ("user.email", "t@example.com"), ("commit.gpgsign", "false"),
                ("core.autocrlf", "false"),
            ):  # fmt: skip
                _git(work, "config", key, value)
            base = Repo.commit_in(work, files, "base")
            _git(work, "branch", "release/m1")
            _git(work, "push", "-q", "origin", "main", "release/m1")
            cls.templates[owner] = (tmp, base)
        return cls.templates[owner]

    @staticmethod
    def commit_in(work: Path, files: dict[str, str | None], message: str) -> str:
        for name, text in files.items():
            path = work / name
            if text is None:
                path.unlink()
                continue
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding="utf-8", newline="\n")
        _git(work, "add", "-A")
        _git(work, "commit", "-q", "-m", message)
        return _git(work, "rev-parse", "HEAD")

    def commit(self, files: dict[str, str | None], message: str) -> str:
        return self.commit_in(self.work, files, message)

    def install_hook(self) -> None:
        """The committed pre-push hook, which blocks pushes to main and every non-fast-forward (about 1.5 s a push)."""
        hooks = self.tmp / "hooks"
        hooks.mkdir()
        shutil.copy(ROOT / ".claude" / "githooks" / "pre-push", hooks / "pre-push")
        (hooks / "pre-push").chmod(0o755)
        _git(self.work, "config", "core.hooksPath", hooks.as_posix())

    def branch(self, name: str, start: str = "main") -> None:
        _git(self.work, "switch", "-q", "-c", name, start)

    def push(self, *refs: str) -> None:
        """What happens on GitHub (a human's merge, main moving): past the pre-push hook, which guards the runner."""
        _git(self.work, "push", "-q", "--no-verify", "origin", *refs)

    def remote(self, ref: str) -> str:
        return _git(self.tmp / "remote.git", "rev-parse", ref)


class GitCounter:
    """The git processes started inside the block, by subcommand (#724). A gh stand-in (FakeGitHub runs git to answer)
    is not counted: pass it as `gh` and its calls are paused."""

    def __init__(self, gh: object | None = None) -> None:
        self.counts: collections.Counter[str] = collections.Counter()
        self.paused = 0
        self.gh = gh

    @property
    def total(self) -> int:
        return sum(self.counts.values())

    def __enter__(self) -> "GitCounter":
        counter, real = self, subprocess.Popen

        class Counting(real):  # type: ignore[valid-type, misc]
            def __init__(self, args, *rest, **named):  # type: ignore[no-untyped-def]
                if not counter.paused and isinstance(args, list) and Path(str(args[0])).stem == "git":
                    words = [a for a in args[1:] if not a.startswith("-") and "=" not in a]
                    counter.counts[words[0] if words else "?"] += 1
                super().__init__(args, *rest, **named)

        def paused_gh(*args: str) -> Result:
            self.paused += 1
            try:
                return self.gh(*args)  # type: ignore[operator]
            finally:
                self.paused -= 1

        self.patches = [mock.patch.object(subprocess, "Popen", Counting)]
        if self.gh is not None:
            self.patches.append(mock.patch.object(merge, "gh", paused_gh))
        for patch in self.patches:
            patch.start()
        return self

    def __exit__(self, *exc: object) -> None:
        for patch in reversed(self.patches):
            patch.stop()


def _change(label: str, before: str, after: str) -> merge.Change:
    return merge.build_change(label, before, after)


class DeclarationsTest(unittest.TestCase):
    def test_gdscript_members_not_locals(self) -> None:
        text = (
            "class_name Box\nextends Node\nsignal opened(by: int)\nconst SIZE := 3\n@export_range(0, 1) var fill := 0.5\n"
            "var health: int = 5:\n\tset(value):\n\t\thealth = value\nenum Kind { SMALL, LARGE = 2 }\n"
            "enum {\n\tLOOSE,\n}\n\n\nstatic func make(\n\tsize: int,\n\tlabel := \"x\",\n) -> Box:\n"
            "\tvar local := size\n\treturn null\n\n\nclass Inner:\n\tvar depth := 1\n\n\tfunc _init() -> void:\n"
            "\t\tvar inside := 2\n"
        )
        found = {(d.scope, d.name, d.kind) for d in merge.declarations(text)}
        self.assertEqual(
            found,
            {
                ("", "Box", "class_name"), ("", "opened", "signal"), ("", "SIZE", "const"), ("", "fill", "var"),
                ("", "health", "var"), ("", "Kind", "enum"), ("Kind", "SMALL", "enum value"),
                ("Kind", "LARGE", "enum value"), ("", "LOOSE", "enum value"), ("", "make", "func"),
                ("", "Inner", "class"), ("Inner", "depth", "var"), ("Inner", "_init", "func"),
            },
        )  # fmt: skip
        make = next(d for d in merge.declarations(text) if d.name == "make")
        self.assertEqual((make.line, make.end), (15, 18))
        self.assertEqual(make.signature, "static (size:int, label:=)->Box")

    def test_a_default_value_is_no_signature_change_but_a_new_parameter_is(self) -> None:
        def sig(text: str) -> str:
            return merge.declarations(text)[0].signature

        self.assertEqual(sig("func f(a: int = 1) -> void:\n\tpass\n"), sig("func f(a: int = 2) -> void:\n\tpass\n"))
        self.assertNotEqual(sig("func f(a: int) -> void:\n\tpass\n"), sig("func f(a: int, b: int) -> void:\n\tpass\n"))

    def test_only_parameters_with_defaults_appended_keep_old_calls_binding(self) -> None:
        def gd(params: str, tail: str = " -> int") -> str:
            return merge.declarations(f"func f({params}){tail}:\n\treturn 0\n")[0].signature

        def py(params: str) -> str:
            return merge.declarations(f"def f({params}) -> int:\n    return 0\n", python=True)[0].signature

        old = gd("a: int, b := 1")
        for name, new, binds in (
            ("one appended with a default", gd("a: int, b := 1, c: String = \"\""), True),
            ("two appended with defaults", gd("a: int, b := 1, c := 2, d := 3"), True),
            ("appended without a default", gd("a: int, b := 1, c: int"), False),
            ("one removed", gd("a: int"), False),
            ("one renamed", gd("a: int, bb := 1"), False),
            ("reordered", gd("b := 1, a: int"), False),
            ("retyped", gd("a: float, b := 1"), False),
            ("a default dropped", gd("a: int, b: int"), False),
            ("inserted before an old one, with a default", gd("a: int, c := 0, b := 1"), False),
            ("the return type changed", gd("a: int, b := 1, c := 2", " -> float"), False),
            ("static", "static " + gd("a: int, b := 1, c := 2"), False),
        ):
            with self.subTest(name):
                self.assertEqual(merge.appends_defaults(old, new), binds, (old, new))
        self.assertFalse(merge.appends_defaults(old, old))  # no change is no compatible change
        self.assertTrue(merge.appends_defaults(py("self, x"), py("self, x, *args, y=0, **kwargs")))
        self.assertFalse(merge.appends_defaults(py("self, x"), py("self, x, *, y")))  # a required keyword
        self.assertTrue(merge.appends_defaults(gd(""), gd("a := 0")))

    def test_python_members_not_locals(self) -> None:
        text = (
            '"""Doc with def fake(): inside."""\nimport os\nTIMEOUT = 5\nREPO: object = None\n\n\n'
            "@dataclass\nclass Row:\n    check: str\n    count: int = 0\n\n    def cells(self) -> str:\n"
            "        inner = 1\n        return ''\n\n\ndef main(argv: list[str] | None = None) -> int:\n"
            "    def helper():\n        pass\n    value = 2\n    return 0\n"
        )
        found = {(d.scope, d.name, d.kind) for d in merge.declarations(text, python=True)}
        self.assertEqual(
            found,
            {
                ("", "TIMEOUT", "const"), ("", "REPO", "const"), ("", "Row", "class"), ("Row", "check", "var"),
                ("Row", "count", "var"), ("Row", "cells", "def"), ("", "main", "def"),
            },
        )  # fmt: skip

    def test_wire_rows_follow_the_variable_to_its_row(self) -> None:
        rows = merge.WireRows(WIRE_SCHEMA)
        lines = WIRE_SCHEMA.split("\n")
        downed = next(i for i, line in enumerate(lines, 1) if '"downed"' in line)
        knocked = next(i for i, line in enumerate(lines, 1) if "KnockedDown" in line)
        self.assertEqual(rows.rows_of(downed), {"Snapshot"})
        self.assertEqual(rows.rows_of(knocked), {"KnockedDown"})
        self.assertEqual(rows.rows_of(4), set())  # VERSION: no row

    def test_diff_parser_reads_renames_deletes_and_line_numbers(self) -> None:
        text = (
            "diff --git a/x.gd b/y.gd\nsimilarity index 90%\nrename from x.gd\nrename to y.gd\n--- a/x.gd\n+++ b/y.gd\n"
            "@@ -3 +3,2 @@\n--- not a header\n+one\n+two\ndiff --git a/gone.tres b/gone.tres\ndeleted file mode 100644\n"
            "--- a/gone.tres\n+++ /dev/null\n@@ -1,2 +0,0 @@\n-a\n-b\n"
        )
        first, second = merge.parse_diff(text)
        self.assertEqual((first.old, first.new, first.removed, first.added), ("x.gd", "y.gd", [3], [3, 4]))
        self.assertEqual((second.old, second.new, second.removed), ("gone.tres", None, [1, 2]))


class SemanticTest(unittest.TestCase):
    """build_change and both_ways on real commits: what one side removes or changes, used by the other's added lines."""

    def setUp(self) -> None:
        self.repo = Repo(
            self,
            {
                "core/content/player_rules.gd": PLAYER_RULES, "content/modes/base_mode.tres": BASE_MODE,
                "client/player/player_controller.gd": CONTROLLER, "net/messages/wire_schema.gd": WIRE_SCHEMA,
                "core/match/notes.gd": "extends RefCounted\n\nvar _cache := {}\n\n\nfunc note() -> void:\n"
                "\tvar tally := 0\n\tprint(tally)\n",
                "tools/runner/verify.py": RUNNER_VERIFY, "tools/runner/gdunit.py": GDUNIT,
            },
        )  # fmt: skip
        self.base = self.repo.base
        patch = mock.patch.object(merge, "REPO", self.repo.work)
        patch.start()
        self.addCleanup(patch.stop)

    def side(self, name: str, files: dict[str, str | None]) -> merge.Change:
        self.repo.branch("side/" + name.lstrip("#"), self.base)
        head = self.repo.commit(files, name)
        return _change(name, self.base, head)

    def test_153_renamed_a_field_that_154_read(self) -> None:
        renamed = PLAYER_RULES.replace("ghost_speed_factor := 0.5", "crawl_speed_mps := 1.2").replace(
            "ghost_speed_factor if", "0.0 if"
        )
        a = self.side("#153", {"core/content/player_rules.gd": renamed, "content/modes/base_mode.tres":
                               BASE_MODE.replace("ghost_speed_factor = 0.4", "crawl_speed_mps = 1.0")})  # fmt: skip
        reads = CONTROLLER + "\n\nfunc _crawl() -> float:\n\treturn rules.walk_speed_mps * rules.ghost_speed_factor\n"
        b = self.side("#154", {"client/player/player_controller.gd": reads})
        found = merge.both_ways(a, b)
        self.assertEqual({(o.symbol.name, o.symbol.kind) for o in found}, {("ghost_speed_factor", "var")})
        (one,) = found
        self.assertEqual((one.owner, one.user), ("#153", "#154"))
        self.assertEqual((one.symbol.path, one.symbol.line), ("core/content/player_rules.gd", 6))
        self.assertEqual(one.uses, [merge.Use("client/player/player_controller.gd", 12)])
        text = merge.describe(one)
        self.assertIn("core/content/player_rules.gd:6", text)
        self.assertIn("client/player/player_controller.gd:12", text)
        # The .tres rename of the same field is no second symbol.
        self.assertEqual([s.kind for s in a.symbols if s.name == "ghost_speed_factor"], ["var"])

    def test_156_added_a_snapshot_flag_that_a_154_test_lacked(self) -> None:
        flagged = WIRE_SCHEMA.replace('["downed"]', '["downed", "invulnerable"]').replace("VERSION := 3", "VERSION := 4")
        a = self.side("#156", {"net/messages/wire_schema.gd": flagged})
        b = self.side("#154", {"tests/unit/client/net/client_session_snapshots_test.gd": SNAPSHOT_TEST})
        rows = {s.name: s.change for s in a.symbols if s.kind == "wire row"}
        self.assertEqual(rows, {"Snapshot": "changed: fields +invulnerable"})  # not VoiceUp, not the VERSION line
        found = merge.both_ways(a, b)
        self.assertEqual([o.symbol.name for o in found], ["Snapshot"])
        self.assertEqual(found[0].uses, [merge.Use("tests/unit/client/net/client_session_snapshots_test.gd", 10)])

    def test_a_pair_with_no_shared_symbols_is_clean(self) -> None:
        a = self.side("#1", {"core/match/notes.gd": "extends RefCounted\n\nvar _cache := {}\n\n\nfunc note() -> void:"
                             "\n\tpass\n\n\nfunc tally(votes: Array) -> int:\n\treturn votes.size()\n"})  # fmt: skip
        b = self.side("#2", {"client/player/player_controller.gd": CONTROLLER + "\n\nfunc _jump() -> void:\n\tpass\n"})
        self.assertEqual(merge.both_ways(a, b), [])
        self.assertEqual(merge.textual(_git(self.repo.work, "rev-parse", "side/1"), _git(self.repo.work, "rev-parse", "side/2")), [])

    def test_private_names_match_only_in_their_file_and_locals_never(self) -> None:
        a = self.side("#1", {"core/match/notes.gd": "extends RefCounted\n\n\nfunc note() -> void:\n\tvar local := 1\n"})
        self.assertEqual({s.name for s in a.symbols}, {"_cache"})
        elsewhere = self.side("#2", {"client/x.gd": "extends Node\n\nvar _cache := []\n\n\nfunc f() -> void:\n"
                                     "\t_cache.append(tally)\n"})  # fmt: skip
        self.assertEqual(merge.both_ways(a, elsewhere), [])  # #1 removed the local `tally`: no member
        same = self.side("#3", {"core/match/notes.gd": "extends RefCounted\n\nvar _cache := {}\n\n\nfunc note() -> void:"
                                "\n\tpass\n\n\nfunc clear() -> void:\n\t_cache.clear()\n"})  # fmt: skip
        self.assertEqual([o.symbol.name for o in merge.both_ways(a, same)], ["_cache"])

    def test_a_tres_field_back_to_its_default_is_no_symbol_and_a_deleted_file_is_one(self) -> None:
        a = self.side("#1", {"content/modes/base_mode.tres": BASE_MODE.replace("ghost_speed_factor = 0.4\n", ""),
                             "client/player/player_controller.gd": None})  # fmt: skip
        self.assertEqual(
            {(s.name, s.kind) for s in a.symbols},
            {("client/player/player_controller.gd", "file"), ("PlayerController", "class_name")},
        )
        b = self.side("#2", {"levels/x.tscn": '[ext_resource type="Script" path="res://client/player/player_controller.gd"'
                             ' id="1"]\n'})  # fmt: skip
        self.assertEqual([o.symbol.kind for o in merge.both_ways(a, b)], ["file"])

    def test_a_module_level_python_name_matches_only_through_its_module(self) -> None:
        # #198 against #192 on 2026-10-02: `main` and `write` of verify.py were flagged at `metrics.main(`, a
        # parameter called `main`, `f.write(` and a regex string. Only a use through the module counts, and a member
        # of a private class (`_Quiet.write`) matches only in its own file.
        lanes = RUNNER_VERIFY.replace("def main() -> int:", 'def main(lane: str = "") -> int:')
        lanes = lanes.replace("def write(text: str) -> None:\n    print(text)\n\n\n", "")
        a = self.side("#198", {"tools/runner/verify.py": lanes.replace("    def write(self, _text: str) -> None:\n"
                                                                       "        pass\n\n", "")})  # fmt: skip
        self.assertEqual(
            {(s.name, s.module, s.own) for s in a.symbols},
            {("main", "verify", ""), ("write", "verify", ""), ("write", "", "tools/runner/verify.py")},
        )
        noise = self.side("#192", {
            "tools/runner/metrics.py": "import re\nfrom . import metrics\n\nSELF = re.compile(r\"run\\s+selftest\")\n\n\n"
            "def history_paths(main: str) -> list[str]:\n    with open(main) as f:\n        f.write(main)\n"
            "    return [metrics.main()]\n",
            "core/match/notes.gd": "extends RefCounted\n\n\nfunc main() -> void:\n\twrite(1)\n",
        })  # fmt: skip
        self.assertEqual(merge.both_ways(a, noise), [])
        real = self.side("#193", {
            "tools/runner/cli.py": "from . import verify\n\n\ndef run() -> int:\n    return verify.main()\n",
            "tools/runner/tests/test_x.py": "from unittest import mock\n\nfrom runner.verify import (\n    write,\n)\n"
            "from runner import verify\n\n\ndef test() -> None:\n    write(\"x\")\n"
            "    mock.patch.object(verify, \"write\")\n",
            "tools/runner/verify.py": RUNNER_VERIFY + "\n\ndef again() -> int:\n    return main()\n",
        })  # fmt: skip
        found = {o.symbol.name: [(u.path, u.line) for u in o.uses] for o in merge.both_ways(a, real)}
        self.assertEqual(found, {
            "main": [("tools/runner/cli.py", 5), ("tools/runner/verify.py", 22)],
            "write": [("tools/runner/tests/test_x.py", 4), ("tools/runner/tests/test_x.py", 10),
                      ("tools/runner/tests/test_x.py", 11)],
        })  # fmt: skip

    def test_210_appended_a_default_parameter_that_200_did_not_pass_a_note(self) -> None:
        # #207: merge-check flagged `gdunit.main` gaining `shards=None` (#210) against #200's calls that still bind.
        a = self.side("#210", {"tools/runner/gdunit.py": GDUNIT_210})
        b = self.side("#200", MUTANTS_200)
        found = merge.both_ways(a, b)
        self.assertEqual([(o.symbol.name, o.owner, o.note) for o in found], [("main", "#210", True)])
        self.assertEqual([(u.path, u.line) for u in found[0].uses],
                         [("tools/runner/mutants.py", 5), ("tools/runner/tests/test_mutants.py", 9)])  # fmt: skip
        row = merge.Row.of("#200 + #210", [], found)
        self.assertEqual((row.overlaps, row.cells()), ([], ("clean", "clean; note: `main`")))
        self.assertIn("old calls still bind", merge.describe(found[0]))
        # A new parameter without a default breaks those calls: an overlap again.
        required = self.side("#211", {"tools/runner/gdunit.py": GDUNIT.replace("run_import: bool = True)",
                                                                             "run_import: bool = True, shards: int)")})  # fmt: skip
        row = merge.Row.of("#200 + #211", [], merge.both_ways(required, b))
        self.assertEqual(([o.symbol.name for o in row.overlaps], row.notes), (["main"], []))
        self.assertEqual(row.cells()[1], "overlap: `main`")

    def test_an_appended_default_stays_an_overlap_where_the_other_side_patches_the_function(self) -> None:
        # A stand-in for gdunit.main with the old arguments (test_verify.py's side_effect fakes, an exact
        # assert_called_once_with) breaks once #210's own callers pass `shards`: only a direct call still binds.
        a = self.side("#210", {"tools/runner/gdunit.py": GDUNIT_210})
        patching = self.side("#212", {
            "tools/runner/tests/test_x.py": "from unittest import mock\n\nfrom runner import gdunit\n\n\n"
            "def test() -> None:\n    with mock.patch.object(gdunit, \"main\", side_effect=lambda paths, run_import: 0):\n"
            "        pass\n",
        })  # fmt: skip
        found = merge.both_ways(a, patching)
        self.assertEqual([(o.symbol.name, o.note) for o in found], [("main", False)])
        self.assertEqual([(u.path, u.line) for u in found[0].named], [("tools/runner/tests/test_x.py", 7)])
        row = merge.Row.of("#210 + #212", [], found)
        self.assertEqual((row.cells()[1], row.notes), ("overlap: `main`", []))
        self.assertTrue(merge.describe(found[0]).endswith("; patched by name at tools/runner/tests/test_x.py:7"))

    def test_a_textual_conflict_names_the_file(self) -> None:
        self.side("#1", {"core/match/notes.gd": "extends Node\n"})
        self.side("#2", {"core/match/notes.gd": "extends Object\n"})
        one, two = (_git(self.repo.work, "rev-parse", b) for b in ("side/1", "side/2"))
        self.assertEqual(merge.textual(one, two), ["core/match/notes.gd"])


def _gh_result(data: object, rc: int = 0) -> Result:
    return Result(rc, data if isinstance(data, str) else json.dumps(data), False, 0.0)


class FakeGitHub:
    """`gh pr list|view|checks|merge` and `gh api user` from a table of PRs; a PR shows MERGED once its base has its
    head. `pr merge` checks its exact arguments and makes GitHub's merge commit on the PR's base on the remote."""

    def __init__(self, repo: Repo) -> None:
        self.repo, self.prs, self.checks = repo, {}, {}
        self.statuses: dict[str, object] = {}  # commit -> GitHub's list of its statuses, newest first
        self.user = merge.ENGINEER_LOGIN
        self.merges: list[tuple[str, ...]] = []
        self.merge_rc = 0  # 1: GitHub refuses the merge and changes nothing

    def add(self, number: int, head: str, base: str, **extra: object) -> None:
        oid = _git(self.repo.work, "rev-parse", head)
        self.prs[number] = {
            "number": number, "title": f"feat: task {number}", "state": "OPEN", "baseRefName": base,
            "headRefName": head, "headRefOid": oid, "isDraft": False, "headRepositoryOwner": {"login": "owner"},
            "author": {"login": merge.ENGINEER_LOGIN}, "body": "## Needs the engineer\nNone.\n",
            "mergeable": "MERGEABLE", "latestReviews": [], "mergeCommit": None, **extra,
        }  # fmt: skip
        self.checks[number] = [{"name": "verify", "state": "SUCCESS", "bucket": "pass"}]

    def merge(self, args: tuple[str, ...]) -> Result:
        self.merges.append(args)
        number = int(args[2])
        data = self.prs[number]
        if args != ("pr", "merge", str(number), "--merge", "--match-head-commit", data["headRefOid"]):
            raise AssertionError(f"unexpected gh {args}")
        if self.merge_rc:
            return _gh_result("GraphQL: Pull Request is not mergeable", self.merge_rc)
        remote = self.repo.tmp / "remote.git"
        base = f"refs/heads/{data['baseRefName']}"
        main = _git(remote, "rev-parse", base)
        tree = _git(remote, "merge-tree", "--write-tree", main, data["headRefOid"]).split()[0]
        message = merge.merge_message(merge.PullRequest.of(data))
        commit = _git(
            remote, "-c", "user.name=GitHub", "-c", "user.email=noreply@github.com", "commit-tree", tree, "-p", main,
            "-p", data["headRefOid"], "-m", message,
        )  # fmt: skip
        _git(remote, "update-ref", base, commit, main)
        data["mergeCommit"] = {"oid": commit}
        return _gh_result("")

    def view(self, number: int) -> dict:
        data = dict(self.prs[number])
        if data["state"] == "OPEN":
            base = f"refs/heads/{data['baseRefName']}"
            on_base = subprocess.run(
                ["git", "merge-base", "--is-ancestor", data["headRefOid"], base], cwd=self.repo.tmp / "remote.git",
                capture_output=True,
            ).returncode == 0  # fmt: skip
            data["state"] = "MERGED" if on_base else "OPEN"
        return data

    def __call__(self, *args: str) -> Result:
        if args[:2] == ("pr", "list"):
            return _gh_result([v for v in map(self.view, self.prs) if v["state"] == "OPEN"])
        if args[:2] == ("pr", "view"):
            return _gh_result(self.view(int(args[2])))
        if args[:2] == ("pr", "checks"):
            checks = self.checks[int(args[2])]
            return _gh_result(checks, 0 if checks else 1) if checks else _gh_result("no checks reported", 1)
        if args[:2] == ("pr", "merge"):
            return self.merge(args)
        if args == ("api", "user"):
            return _gh_result({"login": self.user})
        if args[0] == "api" and args[1].startswith("repos/{owner}/{repo}/commits/"):
            return _gh_result(self.statuses.get(args[1].split("/")[4], []))
        raise AssertionError(f"unexpected gh {args}")


class MergeCase(unittest.TestCase):
    """A local remote whose main holds FILES, with gh and verify stubbed (no tests of its own)."""

    FILES = {
        "core/content/player_rules.gd": PLAYER_RULES, "client/player/player_controller.gd": CONTROLLER,
        "tools/runner/gdunit.py": GDUNIT, lfs_suites.WORKFLOW: NIGHTLY,
    }  # fmt: skip

    def setUp(self) -> None:
        self.repo = Repo(self, self.FILES)
        self.gh = FakeGitHub(self.repo)
        self.verified: list[set[str]] = []
        self.user_dirs: list[Path] = []
        self.verify_rc = 0
        self.printed: list[str] = []
        for patch in (
            mock.patch.object(merge, "REPO", self.repo.work),
            mock.patch.object(merge, "SCRATCH", self.repo.tmp / "out" / "merge"),
            mock.patch.object(merge, "gh", self.gh),
            mock.patch.object(merge, "verify_in", self.fake_verify),
            mock.patch.object(merge, "_cwd", lambda: self.repo.work),
            mock.patch.object(merge, "CONFIRM_WAIT", 0.0),
            mock.patch.object(merge, "say", lambda text="": self.printed.append(text)),
            mock.patch.object(merge, "ok", lambda text: self.printed.append(text)),
            mock.patch.object(merge, "bad", lambda text, fix="": self.printed.append(text)),
            mock.patch.object(merge, "warn", lambda text: self.printed.append(text)),
            # The scratch worktrees' user:// folders go to a temporary app-data folder, never the real one (#233).
            mock.patch.dict(os.environ, {common.app_data_var() or "PRIME_NO_APP_DATA": str(self.repo.tmp / "data")}),
        ):
            patch.start()
            self.addCleanup(patch.stop)

    def fake_verify(self, path: Path, log: str) -> Result:
        files = {p.relative_to(path).as_posix() for p in path.rglob("*") if p.is_file() and ".git" not in p.parts}
        self.verified.append(files)
        user = common.worktree_user_dir(path)  # what the merged tree's Godot runs make
        if user is not None:
            (user / "logs").mkdir(parents=True)
            (user / "logs" / "godot.log").write_text("session: stopped\n", encoding="utf-8")
            self.user_dirs.append(user)
        for report in (f"tools/out/logs/{log}.log", "tools/out/gdunit/results.xml"):
            (path / report).parent.mkdir(parents=True, exist_ok=True)
            (path / report).write_text(f"{log}: {self.verify_rc}\n", encoding="utf-8", newline="\n")
        return Result(self.verify_rc, "verify summary", False, 0.0)

    def kept(self, log: str) -> dict[str, str]:
        """The merged tree's reports kept after a red verify, by path."""
        root = self.repo.tmp / "out" / "merge-logs" / log
        return {p.relative_to(root).as_posix(): p.read_text(encoding="utf-8") for p in root.rglob("*") if p.is_file()}

    def task(self, number: int, files: dict[str, str | None], base: str = "release/m1") -> str:
        branch = f"core/{number}-task"
        self.repo.branch(branch, f"origin/{base}" if base != "main" else "main")
        head = self.repo.commit(files, f"task {number}")
        # As a push would leave it, without one (a fetch keeps a tracking ref the remote lacks).
        _git(self.repo.work, "update-ref", f"refs/remotes/origin/{branch}", head)
        self.gh.add(number, branch, base)
        _git(self.repo.work, "switch", "-q", "main")
        return branch

    def scratch_left(self) -> list[Path]:
        return list((self.repo.tmp / "out" / "merge").glob("*"))

    def user_dirs_left(self) -> list[Path]:
        """The scratch worktrees' user:// folders still in the (temporary) app-data folder."""
        return [user for user in self.user_dirs if user.exists()]


class CommandTest(MergeCase):
    """merge-check, --trial and merge into a release branch against a local remote, with gh and verify stubbed."""

    # merge-check

    def test_merge_check_prints_the_table_and_fails_on_an_overlap_or_a_conflict(self) -> None:
        renamed = PLAYER_RULES.replace("ghost_speed_factor", "crawl_speed_mps")
        self.task(153, {"core/content/player_rules.gd": renamed})
        self.task(154, {"client/player/player_controller.gd": CONTROLLER + "\nfunc f() -> float:\n"
                        "\treturn rules.ghost_speed_factor\n"})  # fmt: skip
        self.task(155, {"core/other.gd": "extends Node\n"})
        self.task(156, {"core/other.gd": "extends Object\n"})
        self.assertEqual(merge.check([]), 1)
        text = "\n".join(self.printed)
        self.assertIn("| check | textual | semantic |", text)
        self.assertIn("| #153 + #154 | clean | overlap: `ghost_speed_factor` |", text)
        self.assertIn("| #153 + #155 | clean | clean |", text)
        self.assertIn("| #154 onto release/m1 | clean | clean |", text)
        self.assertIn("| #155 + #156 | conflict: core/other.gd | clean |", text)
        self.assertIn("`ghost_speed_factor` (var, removed) by #153 at core/content/player_rules.gd:6", text)
        self.assertIn("merge-check: 1 textual conflicts and 1 overlaps in 10 checks.", text)
        self.printed.clear()
        self.assertEqual(merge.check([153, 155], base="release/m1"), 0)
        self.assertIn("merge-check: clean (0 textual conflicts and 0 overlaps in 3 checks)", self.printed)
        # A named PR into another base is an error, not a silent "no open PRs to check".
        self.task(157, {"core/c.gd": "extends Node\n"}, base="main")
        with self.assertRaises(Failure) as caught:
            merge.check([153, 157], base="release/m1")
        self.assertIn("#157 targets main, not release/m1", str(caught.exception))

    def test_merge_check_onto_a_base_that_took_the_other_side_already(self) -> None:
        renamed = PLAYER_RULES.replace("ghost_speed_factor", "crawl_speed_mps")
        branch = self.task(153, {"core/content/player_rules.gd": renamed})
        self.task(154, {"client/player/player_controller.gd": CONTROLLER + "\nfunc f() -> float:\n"
                        "\treturn rules.ghost_speed_factor\n"})  # fmt: skip
        self.repo.push(f"origin/{branch}:refs/heads/release/m1")  # #153 merged (a fast-forward)
        self.assertEqual(merge.check([154]), 1)
        self.assertIn("| #154 onto release/m1 (1 commits since its fork) | clean | overlap: `ghost_speed_factor` |",
                      "\n".join(self.printed))  # fmt: skip
        # A child PR whose parent branch is gone is named and skipped (not clean), not a crash of the whole check.
        self.gh.add(160, "core/154-task", "core/153-gone")
        self.printed.clear()
        self.assertEqual(merge.check([160]), 1)
        self.assertTrue(any("origin/core/153-gone is gone" in line for line in self.printed))
        self.assertTrue(self.printed[-1].startswith("merge-check: 0 textual conflicts and 0 overlaps in 0 checks; "
                                                    "not checked: #160."))  # fmt: skip

    def test_a_compatible_signature_change_is_a_note_and_no_overlap(self) -> None:
        self.task(200, MUTANTS_200, base="main")
        self.task(210, {"tools/runner/gdunit.py": GDUNIT_210}, base="main")
        self.assertEqual(merge.check([], base="main"), 0)
        text = "\n".join(self.printed)
        self.assertIn("| #200 + #210 | clean | clean; note: `main` |", text)
        self.assertIn("- note: `main` (def, changed (paths:list[str]|None=, run_import:bool=)->int -> "
                      "(paths:list[str]|None=, run_import:bool=, shards:int|None=)->int; old calls still bind) by #210 "
                      "at tools/runner/gdunit.py:4; used by #200 at tools/runner/mutants.py:5", text)  # fmt: skip
        self.assertIn("merge-check: clean (0 textual conflicts and 0 overlaps in 3 checks)", text)

    def test_merge_check_pairs_prs_across_bases_that_change_the_same_shared_files(self) -> None:
        # #301 into main renames a parameter of gdunit.main, which #302 into release/m1 calls in the same file; #302
        # and #304 (main) both create docs/AGENT_WORKFLOW.md; #303 changes only core/; #305 is stacked on #302.
        renamed = GDUNIT.replace("run_import: bool", "import_first: bool")
        self.task(301, {"tools/runner/gdunit.py": renamed}, base="main")
        calls = GDUNIT + "\n\ndef again(paths: list[str]) -> int:\n    return main(paths, run_import=False)\n"
        self.task(302, {"tools/runner/gdunit.py": calls, "docs/AGENT_WORKFLOW.md": "# Workflow\n\nm1\n"})
        self.task(303, {"core/other.gd": "extends Node\n"})
        self.task(304, {"docs/AGENT_WORKFLOW.md": "# Workflow\n\nmain\n"}, base="main")
        self.task(305, {"tools/x.py": "X = 1\n"}, base="core/302-task")
        self.assertEqual(merge.check([]), 1)
        text = "\n".join(self.printed)
        self.assertIn("### across bases (main, release/m1): pairs that both change files under tools/, .claude/, "
                      ".github/ or docs/AGENT_WORKFLOW.md", text)  # fmt: skip
        self.assertIn("| check | shared files | textual | semantic |", text)
        self.assertIn("| #301 (main) + #302 (release/m1) | tools/runner/gdunit.py | clean | overlap: `main` |", text)
        self.assertIn("| #302 (release/m1) + #304 (main) | docs/AGENT_WORKFLOW.md | conflict: docs/AGENT_WORKFLOW.md "
                      "| clean |", text)  # fmt: skip
        # Different shared files on each side are compared too (#231).
        self.assertIn("| #301 (main) + #305 (release/m1 via core/302-task) | #301: tools/runner/gdunit.py; #305: "
                      "tools/x.py | clean | clean |", text)  # fmt: skip
        self.assertIn("| #304 (main) + #305 (release/m1 via core/302-task) | #304: docs/AGENT_WORKFLOW.md; #305: "
                      "tools/x.py | clean | clean |", text)  # fmt: skip
        self.assertIn("no shared file on both sides, not compared: #301 (main) + #303 (release/m1); #303 (release/m1) "
                      "+ #304 (main)", text)  # fmt: skip
        self.assertNotIn("#302 (release/m1) + #305", text)  # stacked on #302: the same track, within its own base
        self.assertIn("`main` (def, changed (paths:list[str]|None=, run_import:bool=)->int -> (paths:list[str]|None=, "
                      "import_first:bool=)->int) by #301 at tools/runner/gdunit.py:4; used by #302 at "
                      "tools/runner/gdunit.py:10", text)  # fmt: skip
        # The per-base tables stay as they were: 3 checks into main, 3 into release/m1, 1 onto core/302-task.
        self.assertIn("| #301 + #304 | clean | clean |", text)
        self.assertIn("| #302 + #303 | clean | clean |", text)
        self.assertIn("merge-check: 1 textual conflicts and 1 overlaps in 11 checks.", text)
        self.assertIn("Across bases: name the pair on both tracks' plan issues", text)
        # One base checked: its PRs with every open PR into another base.
        self.printed.clear()
        self.assertEqual(merge.check([], base="main"), 1)
        self.assertIn("merge-check: 1 textual conflicts and 1 overlaps in 7 checks.", "\n".join(self.printed))
        # A PR with no shared file: its base's checks, and every cross-base pair named as not compared.
        self.printed.clear()
        self.assertEqual(merge.check([303]), 0)
        text = "\n".join(self.printed)
        self.assertIn("no shared file on both sides, not compared: #301 (main) + #303 (release/m1); #303 (release/m1) "
                      "+ #304 (main)", text)  # fmt: skip
        self.assertNotIn("| check | shared files |", text)
        self.assertIn("merge-check: clean (0 textual conflicts and 0 overlaps in 1 checks)", text)

    def test_merge_check_pairs_prs_across_bases_that_change_different_shared_files(self) -> None:
        # #231: the #210/#200 shape across bases. #311 into main renames a parameter of gdunit.main in
        # tools/runner/gdunit.py; #312 into release/m1 calls it from tools/runner/mutants.py, a file #311 never changes.
        # #313 into main changes a shared file but uses nothing of #312's; #314 into release/m1 changes only core/.
        self.task(311, {"tools/runner/gdunit.py": GDUNIT.replace("run_import: bool", "import_first: bool")}, "main")
        self.task(312, MUTANTS_200)
        self.task(313, {"docs/AGENT_WORKFLOW.md": "# Workflow\n\nmain\n"}, base="main")
        self.task(314, {"core/other.gd": "extends Node\n"})
        self.assertEqual(merge.check([]), 1)
        text = "\n".join(self.printed)
        self.assertIn("### across bases (main, release/m1): pairs that both change files under tools/, .claude/, "
                      ".github/ or docs/AGENT_WORKFLOW.md (textual: the files both change)", text)  # fmt: skip
        self.assertIn("| #311 (main) + #312 (release/m1) | #311: tools/runner/gdunit.py; #312: "
                      "tools/runner/mutants.py, tools/runner/tests/test_mutants.py | clean | overlap: `main` |",
                      text)  # fmt: skip
        self.assertIn("`main` (def, changed (paths:list[str]|None=, run_import:bool=)->int -> (paths:list[str]|None=, "
                      "import_first:bool=)->int) by #311 at tools/runner/gdunit.py:4; used by #312 at "
                      "tools/runner/mutants.py:5, tools/runner/tests/test_mutants.py:9", text)  # fmt: skip
        self.assertIn("| #312 (release/m1) + #313 (main) | #312: tools/runner/mutants.py, "
                      "tools/runner/tests/test_mutants.py; #313: docs/AGENT_WORKFLOW.md | clean | clean |",
                      text)  # fmt: skip
        # Only one side changes a shared file: not compared.
        self.assertIn("no shared file on both sides, not compared: #311 (main) + #314 (release/m1); #313 (main) + "
                      "#314 (release/m1)", text)  # fmt: skip
        self.assertIn("merge-check: 0 textual conflicts and 1 overlaps in 8 checks.", text)
        # The rename made compatible (a parameter appended with a default): a note across bases, no overlap.
        self.printed.clear()
        self.gh.prs.pop(311)
        self.task(315, {"tools/runner/gdunit.py": GDUNIT_210}, base="main")
        self.assertEqual(merge.check([312]), 0)
        text = "\n".join(self.printed)
        self.assertIn("| #312 (release/m1) + #315 (main) | #312: tools/runner/mutants.py, "
                      "tools/runner/tests/test_mutants.py; #315: tools/runner/gdunit.py | clean | clean; "
                      "note: `main` |", text)  # fmt: skip

    def test_a_stage_pr_under_review_does_not_hide_its_fix_ups_from_the_check_across_bases(self) -> None:
        # The stage's PR #400 (release/m1 into main) is open while the human reviews it. #401, a fix-up into
        # release/m1, still lands in release/m1 and is paired with #402 into main; it is no partner of #400 itself.
        self.repo.branch("stage", "origin/release/m1")
        stage = self.repo.commit({"core/stage.gd": "extends Node\n"}, "stage work")
        self.repo.push("stage:refs/heads/release/m1")
        _git(self.repo.work, "switch", "-q", "main")
        _git(self.repo.work, "fetch", "-q", "origin")
        self.gh.add(400, "release/m1", "main", headRefOid=stage)
        calls = GDUNIT + "\n\ndef again(paths: list[str]) -> int:\n    return main(paths, run_import=False)\n"
        self.task(401, {"tools/runner/gdunit.py": calls})
        self.task(402, {"tools/runner/gdunit.py": GDUNIT.replace("run_import: bool", "import_first: bool")}, "main")
        self.assertEqual(merge.check([]), 1)
        text = "\n".join(self.printed)
        self.assertIn("### across bases (main, release/m1)", text)
        self.assertIn("| #401 (release/m1) + #402 (main) | tools/runner/gdunit.py | clean | overlap: `main` |", text)
        self.assertNotIn("#400 (main) + #401", text)
        self.assertNotIn("#401 (release/m1) + #400", text)
        self.assertIn("| #400 + #402 | clean | clean |", text)  # both land in main: the per-base table

    def test_trial_merges_in_order_verifies_and_removes_the_worktree(self) -> None:
        self.task(1, {"core/a.gd": "extends Node\n"})
        self.task(2, {"core/b.gd": "extends Node\n"})
        data = common.app_data_dir()
        godot = "godot" if common.IS_LINUX else "Godot"
        default = data / godot / "app_userdata" / "PrimeGame" if data else None  # the main checkout's: it stays
        if default is not None:
            default.mkdir(parents=True)
        self.assertEqual(merge.check([1, 2], trial=True), 0)
        self.assertTrue({"core/a.gd", "core/b.gd"} <= self.verified[0])
        self.assertEqual(self.scratch_left(), [])
        if common.app_data_var() is not None:
            self.assertEqual(len(self.user_dirs), 1)
        self.assertEqual(self.user_dirs_left(), [])  # its user:// folder went with the scratch worktree (#233)
        self.assertTrue(default is None or default.is_dir())
        self.assertEqual(_git(self.repo.work, "worktree", "list").count("\n"), 0)  # only the checkout itself
        self.assertEqual(self.kept("merge-trial"), {})  # a green verify keeps nothing
        self.verify_rc = 1
        self.assertEqual(merge.check([1, 2], trial=True), 1)
        self.assertEqual(self.scratch_left(), [])
        reports = {"logs/merge-trial.log": "merge-trial: 1\n", "gdunit/results.xml": "merge-trial: 1\n"}
        self.assertEqual(self.kept("merge-trial"), reports)
        self.assertEqual(self.user_dirs_left(), [])  # also after a red verify

    def test_a_scratch_worktree_that_stays_keeps_its_user_dir(self) -> None:
        # As mutants does: the folder goes only with the tree, so a tree finished by hand makes no second one.
        self.task(1, {"core/a.gd": "extends Node\n"})
        with mock.patch.object(merge, "_remove", lambda path: None):  # a program still has the tree open
            self.assertEqual(merge.check([1], trial=True), 0)
        left = self.scratch_left()
        self.assertEqual(len(left), 1)
        self.assertEqual(self.user_dirs_left(), self.user_dirs)
        merge._remove(left[0])
        self.assertEqual(self.scratch_left(), [])

    def test_trial_stops_at_a_conflict_and_removes_the_worktree(self) -> None:
        self.task(1, {"core/a.gd": "extends Node\n"})
        self.task(2, {"core/a.gd": "extends Object\n"})
        self.assertEqual(merge.check([1, 2], trial=True), 1)
        self.assertEqual(self.verified, [])
        self.assertEqual(self.scratch_left(), [])
        self.assertTrue(any("does not merge cleanly: core/a.gd" in line for line in self.printed))

    # merge

    def pr_into_release(self, number: int, files: dict[str, str | None]) -> str:
        """An open PR into release/m1 whose head is on origin (GitHub's merge needs its commits there)."""
        branch = self.task(number, files)
        self.repo.push(branch)
        return branch

    def release_moves_on_github(self, files: dict[str, str | None] | None = None) -> str:
        """Another PR merged on GitHub: a commit on the remote's release/m1 that this checkout has not fetched; with
        files, one that changes them."""
        if files:
            _git(self.repo.work, "fetch", "-q", "origin")
            _git(self.repo.work, "switch", "-q", "-C", "other", "origin/release/m1")
            commit = self.repo.commit(files, "another merge")
            self.repo.push("other:release/m1")
            _git(self.repo.work, "switch", "-q", "main")
            return commit
        remote = self.repo.tmp / "remote.git"
        tip = _git(remote, "rev-parse", "refs/heads/release/m1")
        tree = _git(remote, "rev-parse", f"{tip}^{{tree}}")
        commit = _git(remote, "-c", "user.name=t", "-c", "user.email=t@example.com", "commit-tree", tree, "-p", tip,
                      "-m", "another merge")  # fmt: skip
        _git(remote, "update-ref", "refs/heads/release/m1", commit, tip)
        return commit

    def test_a_release_merge_goes_through_github_with_no_local_verify(self) -> None:
        branch = self.pr_into_release(7, {"core/a.gd": "extends Node\n"})
        tip = self.repo.remote("release/m1")
        self.assertEqual(merge.merge(7, base="release/m1"), 0)
        oid = self.gh.prs[7]["headRefOid"]
        self.assertEqual(self.gh.merges, [("pr", "merge", "7", "--merge", "--match-head-commit", oid)])
        merged = self.repo.remote("release/m1")
        remote = self.repo.tmp / "remote.git"
        self.assertEqual(_git(remote, "log", "-1", "--format=%P", merged).split(), [tip, oid])
        self.assertEqual(_git(remote, "log", "-1", "--format=%B", merged),
                         f"Merge pull request #7 from owner/{branch}\n\nfeat: task 7")  # fmt: skip
        self.assertEqual((self.verified, self.scratch_left(), self.user_dirs), ([], [], []))  # CI tests the push
        self.assertEqual(_git(self.repo.work, "rev-parse", "origin/release/m1"), merged)  # fetched afterwards
        self.assertTrue(self.printed[-1].startswith(f"wave: merged #7 ({branch}) into release/m1 as {merged[:12]}"
                                                    " through GitHub; gate: CI green on an up-to-date head"),
                        self.printed[-1])  # fmt: skip

    def test_a_gh_that_fails_after_the_merge_still_exits_0_with_the_wave_line(self) -> None:
        self.pr_into_release(7, {"core/a.gd": "extends Node\n"})
        tip = self.repo.remote("release/m1")
        real = self.gh.__call__

        def flaky(*args: str) -> Result:
            if args[:2] == ("pr", "view") and self.repo.remote("release/m1") != tip:
                return _gh_result("error connecting to api.github.com", 1)
            return real(*args)

        with mock.patch.object(merge, "gh", flaky):
            self.assertEqual(merge.merge(7, base="release/m1"), 0)
        self.assertNotEqual(self.repo.remote("release/m1"), tip)
        self.assertTrue(any("does not show #7 merged yet" in line for line in self.printed))
        self.assertTrue(self.printed[-1].startswith("wave: merged #7"))

    def test_a_head_behind_the_release_branch_is_refused_with_the_reason(self) -> None:
        # CI tested the head's own tree; with release/m1 moved on, the tree that would land was never tested.
        # Here release/m1 changed the PR's own file (#632: else it merges, below).
        self.pr_into_release(7, {"core/a.gd": "extends Node\n"})
        moved = self.release_moves_on_github({"core/a.gd": "extends Object\n"})
        for dry_run in (True, False):
            with self.subTest(dry_run=dry_run), self.assertRaises(Failure) as caught:
                merge.merge(7, base="release/m1", dry_run=dry_run)
            self.assertIn(f"#7 is behind release/m1 (origin/release/m1 {moved[:10]} is not in its head, so CI did "
                          "not test the tree that would land) and release/m1 changed 1 of its files since its fork: "
                          "core/a.gd: rebase it with publish", str(caught.exception))  # fmt: skip
            self.assertIn("Nothing was changed", str(caught.exception))
        self.assertEqual((self.repo.remote("release/m1"), self.gh.merges, self.verified), (moved, [], []))

    def test_a_head_behind_the_release_branch_with_no_overlap_merges(self) -> None:
        branch = self.pr_into_release(7, {"core/a.gd": "extends Node\n"})
        self.release_moves_on_github({"core/z.gd": "extends Node\n"})
        self.assertEqual(merge.merge(7, base="release/m1", dry_run=True), 0)
        gate = "gate: CI green, behind by 1 commit, no overlap: merged; CI runs on release/m1, no local verify"
        self.assertIn(f"gate: #7 would merge into release/m1 through GitHub ({gate[6:]})", self.printed[-1])
        self.gh.prs[7]["mergeable"] = "CONFLICTING"
        with self.assertRaises(Failure) as caught:
            merge.merge(7, base="release/m1")
        self.assertIn("GitHub does not report it MERGEABLE (CONFLICTING)", str(caught.exception))
        self.gh.prs[7]["mergeable"] = "MERGEABLE"
        self.assertEqual(merge.merge(7, base="release/m1"), 0)
        self.assertIn(f"wave: merged #7 ({branch}) into release/m1 as ", self.printed[-1])
        self.assertIn(f"through GitHub; {gate} (CI tests the push)", self.printed[-1])
        self.assertEqual((len(self.gh.merges), self.verified), (1, []))

    def test_a_release_merge_needs_the_lfs_suites_result_too(self) -> None:
        branch = self.task(67, {"assets/hands/a.glb": "new\n"})
        self.repo.push(branch)
        with self.assertRaises(Failure) as caught:
            merge.merge(67, base="release/m1", dry_run=True)
        self.assertIn("it changes assets/hands/a.glb", str(caught.exception))
        self.gh.statuses[self.gh.prs[67]["headRefOid"]] = [
            {"state": "success", "context": lfs_suites.CONTEXT, "creator": {"login": merge.ENGINEER_LOGIN}}
        ]
        self.assertEqual(merge.merge(67, base="release/m1", dry_run=True), 0)

    def test_a_head_that_contains_the_release_tip_is_not_behind(self) -> None:
        # The tip moved first and the task was cut from it: up to date.
        moved = self.release_moves_on_github()
        _git(self.repo.work, "fetch", "-q", "origin")
        branch = self.pr_into_release(7, {"core/a.gd": "extends Node\n"})
        self.assertTrue(merge._is_ancestor(moved, self.gh.prs[7]["headRefOid"]))
        self.assertEqual(merge.merge(7, base="release/m1", dry_run=True), 0)
        self.assertIn("gate: #7 would merge into release/m1 through GitHub", self.printed[-1])
        self.assertEqual(merge.merge(7, base="release/m1"), 0)
        self.assertIn(f"({branch}) into release/m1", self.printed[-1])

    def test_a_release_moving_after_the_gate_refuses_the_merge(self) -> None:
        self.pr_into_release(7, {"core/a.gd": "extends Node\n"})
        real, moved = merge.fetch, []

        def fetch_then_release_moves() -> None:
            real()
            if not moved:  # the gate's fetch saw the tip; GitHub merges another PR right after it
                moved.append(self.release_moves_on_github())

        with mock.patch.object(merge, "fetch", fetch_then_release_moves), self.assertRaises(Failure) as caught:
            merge.merge(7, base="release/m1")
        self.assertIn("origin/release/m1 moved since the fetch", str(caught.exception))
        self.assertIn("Nothing was merged", str(caught.exception))
        self.assertEqual((self.repo.remote("release/m1"), self.gh.merges), (moved[0], []))

    def test_a_refused_github_merge_into_a_release_branch_changes_nothing(self) -> None:
        self.pr_into_release(7, {"core/a.gd": "extends Node\n"})
        tip = self.repo.remote("release/m1")
        self.gh.merge_rc = 1
        with self.assertRaises(Failure) as caught:
            merge.merge(7, base="release/m1")
        self.assertIn("GitHub refused the merge of #7", str(caught.exception))
        self.assertEqual((self.repo.remote("release/m1"), self.verified), (tip, []))

    def test_an_already_merged_pr_is_only_fetched(self) -> None:
        branch = self.task(7, {"core/a.gd": "extends Node\n"})
        self.repo.push(f"origin/{branch}:refs/heads/release/m1")
        tip = self.repo.remote("release/m1")
        self.assertEqual(merge.merge(7, base="release/m1"), 0)
        self.assertEqual((self.repo.remote("release/m1"), self.verified), (tip, []))
        self.assertIn("already merged", self.printed[-1])

    def test_refusals_change_nothing(self) -> None:
        self.task(7, {"core/a.gd": "extends Node\n"})
        # A PR into main goes through its gate since #300: MainGateTest covers its refusals and its merge.
        tip, main = self.repo.remote("release/m1"), self.repo.remote("main")
        cases = {
            "main, synced": (
                lambda: merge.merge(None, base="main", sync_main=True), "--sync-main goes only into a release branch"
            ),
            "a branch that is not release/": (lambda: merge.merge(7, base="core/7-task"), "only into a release branch"),
            "neither a PR nor --sync-main": (lambda: merge.merge(None, base="release/m1"), "name one PR"),
            "both": (lambda: merge.merge(7, base="release/m1", sync_main=True), "name one PR"),
        }
        for name, (call, expected) in cases.items():
            with self.subTest(name), self.assertRaises(Failure) as caught:
                call()
            self.assertIn(expected, str(caught.exception))
        self.assertEqual(self.repo.remote("main"), main)
        for name, change, expected in (
            ("closed", {"state": "CLOSED"}, "is closed"),
            ("another base", {"baseRefName": "release/m2"}, "targets release/m2"),
            ("draft", {"isDraft": True}, "is a draft"),
        ):
            with self.subTest(name):
                saved = dict(self.gh.prs[7])
                self.gh.prs[7].update(change)
                with self.assertRaises(Failure) as caught:
                    merge.merge(7, base="release/m1")
                self.assertIn(expected, str(caught.exception))
                self.gh.prs[7] = saved
        for name, checks in (
            ("pending", [{"name": "verify", "state": "PENDING", "bucket": "pending"}]),
            ("failing", [{"name": "verify", "state": "FAILURE", "bucket": "fail"}]),
            ("none", []),
        ):
            with self.subTest(name):
                self.gh.checks[7] = checks
                with self.assertRaises(Failure) as caught:
                    merge.merge(7, base="release/m1")
                self.assertIn("CI is not green", str(caught.exception))
        self.assertEqual((self.repo.remote("release/m1"), self.verified), (tip, []))

    def test_refuses_a_moved_head_and_a_base_that_has_it(self) -> None:
        branch = self.task(7, {"core/a.gd": "extends Node\n"})
        tip = self.repo.remote("release/m1")
        _git(self.repo.work, "switch", "-q", branch)
        self.repo.commit({"core/a.gd": "extends Object\n"}, "pushed after GitHub's view")
        self.repo.push(branch)  # the head on origin moves; gh still reports the old headRefOid
        _git(self.repo.work, "switch", "-q", "main")
        with self.assertRaises(Failure) as caught:
            merge.merge(7, base="release/m1")
        self.assertIn("it moved", str(caught.exception))
        self.assertEqual((self.repo.remote("release/m1"), self.verified), (tip, []))
        # GitHub still shows #7 open although the base already holds its head (a merge by hand GitHub has not seen).
        self.gh.prs[7]["headRefOid"] = self.repo.remote(branch)
        self.repo.push(f"{self.gh.prs[7]['headRefOid']}:refs/heads/release/m1")
        tip = self.repo.remote("release/m1")
        with mock.patch.object(self.gh, "view", lambda n: dict(self.gh.prs[n])), self.assertRaises(Failure) as caught:
            merge.merge(7, base="release/m1")
        self.assertIn("already has #7's head", str(caught.exception))
        self.assertEqual((self.repo.remote("release/m1"), self.verified), (tip, []))
        self.assertEqual(self.scratch_left(), [])

    def test_refuses_a_task_checkout_here_or_as_the_current_folder(self) -> None:
        self.task(7, {"core/a.gd": "extends Node\n"})
        _git(self.repo.work, "switch", "-q", "core/7-task")
        with self.assertRaises(Failure) as caught:
            merge.merge(7, base="release/m1")
        self.assertIn("task's checkout", str(caught.exception))
        _git(self.repo.work, "switch", "-q", "main")
        worktree = self.repo.tmp / "main-copy" / ".claude" / "worktrees" / "42"
        _git(self.repo.work, "worktree", "add", "-q", "--detach", str(worktree), "main")
        with mock.patch.object(merge, "_cwd", lambda: worktree), self.assertRaises(Failure) as caught:
            merge.merge(7, base="release/m1")
        self.assertIn("task's checkout", str(caught.exception))
        self.assertEqual(self.verified, [])

    def test_sync_main_merges_main_into_the_release_branch(self) -> None:
        self.repo.install_hook()  # the push by hash goes through the real pre-push hook (a fast-forward it allows)
        self.assertEqual(merge.merge(None, base="release/m1", sync_main=True), 0)
        self.assertIn("already has main", self.printed[-1])
        main = self.repo.commit({"tools/x.py": "X = 1\n"}, "main moves")
        self.repo.push("main")
        tip = self.repo.remote("release/m1")
        self.assertEqual(merge.merge(None, base="release/m1", sync_main=True), 0)
        merged = self.repo.remote("release/m1")
        self.assertEqual(_git(self.repo.tmp / "remote.git", "log", "-1", "--format=%P", merged).split(), [tip, main])
        self.assertEqual(_git(self.repo.tmp / "remote.git", "log", "-1", "--format=%s", merged),
                         "Merge branch 'main' into release/m1")  # fmt: skip
        self.assertEqual((self.verified, self.scratch_left(), self.user_dirs), ([], [], []))  # no local verify (#622)
        self.assertTrue(self.printed[-1].startswith(f"wave: merged main ({main[:12]}) into release/m1 as {merged[:12]}"))
        self.assertIn("no local verify", self.printed[-1])
        self.assertIn("tools/x.py", _git(self.repo.work, "ls-tree", "-r", "--name-only", merged))

    def test_a_sync_main_conflict_pushes_nothing(self) -> None:
        self.repo.install_hook()
        _git(self.repo.work, "switch", "-q", "release/m1")
        self.repo.commit({"core/a.gd": "extends Node\nvar a = 1\n"}, "release edits a")
        self.repo.push("release/m1")
        tip = self.repo.remote("release/m1")
        _git(self.repo.work, "switch", "-q", "main")
        self.repo.commit({"core/a.gd": "extends Node\nvar a = 2\n"}, "main edits a")
        self.repo.push("main")
        with self.assertRaises(Failure) as caught:
            merge.merge(None, base="release/m1", sync_main=True)
        self.assertIn("does not merge cleanly", str(caught.exception))
        self.assertEqual((self.repo.remote("release/m1"), self.verified, self.scratch_left()), (tip, [], []))

    def test_a_release_dry_run_merges_nothing_even_from_a_task_checkout(self) -> None:
        self.task(7, {"core/a.gd": "extends Node\n"})
        self.repo.commit({"tools/x.py": "X = 1\n"}, "main moves")
        self.repo.push("main")
        tip = self.repo.remote("release/m1")
        worktree = self.repo.tmp / "main-copy" / ".claude" / "worktrees" / "42"
        _git(self.repo.work, "worktree", "add", "-q", "--detach", str(worktree), "main")
        with mock.patch.object(merge, "_cwd", lambda: worktree):
            self.assertEqual(merge.merge(7, base="release/m1", dry_run=True), 0)
            self.assertIn("gate: #7 would merge into release/m1", self.printed[-1])
            self.assertEqual(merge.merge(None, base="release/m1", sync_main=True, dry_run=True), 0)
            self.assertIn("would merge into release/m1", self.printed[-1])
        self.assertEqual((self.repo.remote("release/m1"), self.verified, self.scratch_left()), (tip, [], []))


LINK ="https://github.com/o/r/issues/170#issuecomment-1"
APPROVED = f"Approved by the engineer: {LINK}\n"
# The relay phrase and the designer's review of before #563: neither clears the content area any more.
RELAYED = "## Cross-area\nagreed with the designer, relayed by the engineer; @SwiftySinister\n"
DESIGNER_REVIEW = [{"author": {"login": "SwiftySinister"}, "state": "APPROVED"}]


class MainGateTest(MergeCase):
    """merge <pr> --base main (#300): the gate's refusals, each with its reason, and the merge through GitHub."""

    FILES = {
        **MergeCase.FILES, "docs/decisions/2026-01-01-old.md": "# Old\n", "tools/runner/guard.py": "X = 1\n",
        "docs/GDD.md": "# GDD\n",
    }  # fmt: skip

    def pr(self, number: int, files: dict[str, str | None], body: str | None = None, **extra: object) -> str:
        """An open PR into main whose head is on origin (GitHub's merge needs its commits there)."""
        branch = self.task(number, files, base="main")
        self.repo.push(branch)
        if body is not None:
            self.gh.prs[number]["body"] = body
        self.gh.prs[number].update(extra)
        return branch

    def verdict(self, number: int, dry_run: bool = True) -> tuple[int, str]:
        self.printed.clear()
        rc = merge.merge(number, base="main", dry_run=dry_run)
        return rc, "\n".join(self.printed)

    def main_moves_on_github(self) -> str:
        """Another PR merged on GitHub: a commit on the remote's main that this checkout has not fetched."""
        remote = self.repo.tmp / "remote.git"
        main = _git(remote, "rev-parse", "refs/heads/main")
        tree = _git(remote, "rev-parse", f"{main}^{{tree}}")
        commit = _git(remote, "-c", "user.name=t", "-c", "user.email=t@example.com", "commit-tree", tree, "-p", main,
                      "-m", "another merge")  # fmt: skip
        _git(remote, "update-ref", "refs/heads/main", commit, main)
        return commit

    def assert_refused(self, number: int, expected: str, dry_run: bool = True) -> str:
        main = self.repo.remote("main")
        rc, text = self.verdict(number, dry_run)
        self.assertEqual(rc, 1, text)
        self.assertIn(f"gate: refused: {expected}", text)
        self.assertEqual((self.repo.remote("main"), self.gh.merges), (main, []))
        return text

    def test_a_clean_pr_merges_through_github(self) -> None:
        branch = self.pr(30, {"core/a.gd": "extends Node\n"})
        main = self.repo.remote("main")
        self.assertEqual(merge.merge(30, base="main"), 0)
        oid = self.gh.prs[30]["headRefOid"]
        self.assertEqual(self.gh.merges, [("pr", "merge", "30", "--merge", "--match-head-commit", oid)])
        merged = self.repo.remote("main")
        remote = self.repo.tmp / "remote.git"
        self.assertEqual(_git(remote, "log", "-1", "--format=%P", merged).split(), [main, oid])
        self.assertEqual(_git(remote, "log", "-1", "--format=%B", merged),
                         f"Merge pull request #30 from owner/{branch}\n\nfeat: task 30")  # fmt: skip
        self.assertEqual(self.verified, [])  # no local verify: CI tested this tree (the head contains main)
        self.assertEqual(self.scratch_left(), [])
        self.assertEqual(_git(self.repo.work, "rev-parse", "origin/main"), merged)  # fetched afterwards
        self.assertTrue(self.printed[-1].startswith(
            f"wave: merged #30 ({branch}) into main as {merged[:12]} through GitHub; gate: CI green on an up-to-date "
            "head"), self.printed[-1])  # fmt: skip
        self.assertEqual(self.verdict(30, dry_run=False)[0], 0)
        self.assertIn("already merged into main; fetched only", self.printed[-1])
        self.assertEqual(len(self.gh.merges), 1)

    def test_refusals_on_github_facts(self) -> None:
        self.pr(30, {"core/a.gd": "extends Node\n"})
        saved, checks = dict(self.gh.prs[30]), list(self.gh.checks[30])
        cases = [
            ("another base", {"baseRefName": "release/m1"}, None, "#30 targets release/m1, not main"),
            ("draft", {"isDraft": True}, None, "#30 is a draft"),
            ("the designer's PR", {"author": {"login": "SwiftySinister"}}, None,
             "#30 is not authored by the engineer's account xperiaroco2 (author: SwiftySinister)"),
            ("the designer's session", {}, "SwiftySinister", "gh runs as SwiftySinister, not the engineer's account"),
            ("the designer's PR in the designer's session", {"author": {"login": "SwiftySinister"}}, "SwiftySinister",
             "#30 is not authored by the engineer's account"),
            ("a conflict", {"mergeable": "CONFLICTING"}, None, "GitHub says it is not mergeable"),
        ]  # fmt: skip
        for name, change, user, expected in cases:
            with self.subTest(name):
                self.gh.prs[30] = {**saved, **change}
                self.gh.user = user or merge.ENGINEER_LOGIN
                self.assert_refused(30, expected, dry_run=False)
        self.gh.prs[30], self.gh.user = saved, merge.ENGINEER_LOGIN
        for name, failing in (
            ("pending", [{"name": "verify", "state": "PENDING", "bucket": "pending"}]),
            ("failing", [{"name": "verify", "state": "FAILURE", "bucket": "fail"}]),
            ("none", []),
        ):
            with self.subTest(name):
                self.gh.checks[30] = failing
                self.assert_refused(30, "CI is not green on its head", dry_run=False)
        self.gh.checks[30] = checks
        self.gh.prs[30]["state"] = "CLOSED"
        with self.assertRaises(Failure) as caught:
            merge.merge(30, base="main")
        self.assertIn("#30 is closed, not open", str(caught.exception))
        self.assertEqual(self.gh.merges, [])

    def main_changes_on_github(self, files: dict[str, str | None]) -> str:
        """Another PR that changed files merged on GitHub: main moves on the remote."""
        _git(self.repo.work, "fetch", "-q", "origin")
        _git(self.repo.work, "switch", "-q", "-C", "other", "origin/main")
        commit = self.repo.commit(files, "another merge")
        self.repo.push("other:main")
        _git(self.repo.work, "switch", "-q", "main")
        return commit

    def test_refuses_a_head_behind_main_and_a_moved_head(self) -> None:
        branch = self.pr(31, {"core/a.gd": "extends Node\n"})
        # Another PR that changed #31's file merged after #31 was published: its CI tested another tree.
        self.main_changes_on_github({"core/a.gd": "extends Object\n"})
        self.assert_refused(31, "behind main (origin/main ", dry_run=False)
        self.gh.prs.pop(31)
        _git(self.repo.work, "fetch", "-q", "origin")
        _git(self.repo.work, "switch", "-q", "main")
        _git(self.repo.work, "merge", "-q", "--ff-only", "origin/main")
        branch = self.pr(32, {"core/b.gd": "extends Node\n"})
        _git(self.repo.work, "switch", "-q", branch)
        self.repo.commit({"core/b.gd": "extends Object\n"}, "pushed after GitHub's view")
        self.repo.push(branch)  # GitHub still reports the old head
        _git(self.repo.work, "switch", "-q", "main")
        self.assert_refused(32, "origin/core/32-task is not at the PR's head", dry_run=False)

    def test_a_head_behind_main_with_no_overlap_merges_and_ci_runs_on_main(self) -> None:
        # #632: main's new commits change no file of the PR's, GitHub reports it mergeable and its CI is green.
        branch = self.pr(33, {"core/a.gd": "extends Node\n"})
        self.main_changes_on_github({"core/z.gd": "extends Node\n"})
        self.main_changes_on_github({"core/y.gd": "extends Node\n"})
        rc, text = self.verdict(33)
        self.assertEqual(rc, 0, text)
        gate = "gate: CI green, behind by 2 commits, no overlap: merged; CI runs on main, no exception, nothing open"
        self.assertIn(f"gate: #33 would merge into main ({gate[6:]})", text)
        self.assertEqual(self.gh.merges, [])
        self.assertEqual(merge.merge(33, base="main"), 0)
        self.assertEqual(len(self.gh.merges), 1)
        self.assertTrue(self.printed[-1].startswith(f"wave: merged #33 ({branch}) into main as "), self.printed[-1])
        self.assertIn(f"through GitHub; {gate}", self.printed[-1])
        self.assertEqual(self.verified, [])

    def test_a_head_behind_main_with_an_overlap_is_refused_with_the_paths(self) -> None:
        self.pr(34, {"core/a.gd": "extends Node\n", "core/b.gd": "extends Node\n", "core/c.gd": "extends Node\n"})
        self.main_changes_on_github({"core/c.gd": "extends Object\n", "core/a.gd": "extends Object\n",
                                     "core/z.gd": "extends Node\n"})  # fmt: skip
        self.assert_refused(34, "behind main (origin/main ")
        text = self.assert_refused(34, "", dry_run=False)
        self.assertIn("is not in its head, so CI did not test the tree that would land) and main changed 2 of its "
                      "files since its fork: core/a.gd, core/c.gd: rebase it with publish", text)  # fmt: skip

    def test_a_head_behind_main_that_github_does_not_call_mergeable_is_refused(self) -> None:
        self.pr(35, {"core/a.gd": "extends Node\n"})
        self.main_changes_on_github({"core/z.gd": "extends Node\n"})
        with mock.patch.object(merge, "MERGEABLE_WAIT", 0.0):
            for state in ("UNKNOWN", "CONFLICTING"):
                with self.subTest(state):
                    self.gh.prs[35]["mergeable"] = state
                    self.assert_refused(35, "behind main (origin/main ", dry_run=False)
                    self.assertIn(f"GitHub does not report it MERGEABLE ({state})", "\n".join(self.printed))

    def test_a_head_behind_main_with_no_overlap_but_red_ci_is_refused(self) -> None:
        self.pr(36, {"core/a.gd": "extends Node\n"})
        self.main_changes_on_github({"core/z.gd": "extends Node\n"})
        self.gh.checks[36] = [{"name": "verify", "state": "FAILURE", "bucket": "fail"}]
        text = self.assert_refused(36, "CI is not green on its head: verify: FAILURE", dry_run=False)
        self.assertNotIn("behind main", text)  # the rule passed; CI alone refuses it

    def test_main_moving_after_the_gate_refuses_the_merge(self) -> None:
        self.pr(30, {"core/a.gd": "extends Node\n"})
        real, moved = merge.fetch, []

        def fetch_then_main_moves() -> None:
            real()
            if not moved:  # the gate's fetch saw main; GitHub merges another PR right after it
                moved.append(self.main_moves_on_github())

        with mock.patch.object(merge, "fetch", fetch_then_main_moves), self.assertRaises(Failure) as caught:
            merge.merge(30, base="main")
        self.assertIn("origin/main moved since the fetch", str(caught.exception))
        self.assertIn("Nothing was merged", str(caught.exception))
        self.assertEqual((self.repo.remote("main"), self.gh.merges), (moved[0], []))

    def test_a_refused_github_merge_changes_nothing_and_a_late_success_counts(self) -> None:
        self.pr(30, {"core/a.gd": "extends Node\n"})
        main = self.repo.remote("main")
        self.gh.merge_rc = 1
        with self.assertRaises(Failure) as caught:
            merge.merge(30, base="main")
        self.assertIn("GitHub refused the merge of #30: GraphQL: Pull Request is not mergeable. Nothing was merged.",
                      str(caught.exception))  # fmt: skip
        self.assertEqual(self.repo.remote("main"), main)
        # gh exits 1 although GitHub merged it (a timeout after the merge): GitHub's state counts.
        self.gh.merge_rc = 0
        real = self.gh.merge

        def merged_then_timed_out(args: tuple[str, ...]) -> Result:
            real(args)
            return _gh_result("timeout", 1)

        with mock.patch.object(self.gh, "merge", merged_then_timed_out):
            self.assertEqual(merge.merge(30, base="main"), 0)
        self.assertTrue(any("gh pr merge exited 1, but GitHub shows #30 merged" in line for line in self.printed))
        self.assertTrue(self.printed[-1].startswith("wave: merged #30"), self.printed[-1])
        self.assertNotEqual(self.repo.remote("main"), main)

    def test_the_content_area_needs_the_engineers_approval_line(self) -> None:
        # #563 (b): the engineer owns the content area (#518), so his line clears it, as it clears an ADR; the
        # designer's review and the old relay phrase no longer do. Each path and form: GateTextTest.test_exceptions.
        self.pr(40, {"content/x.tres": "x = 1\n"})
        text = self.assert_refused(
            40, "the content area (content/x.tres) without an \"Approved by the engineer: <GitHub link>\" line"
        )
        self.assertIn("refused (1 reason)", text)
        self.gh.prs[40]["body"] = RELAYED
        self.gh.prs[40]["latestReviews"] = DESIGNER_REVIEW
        self.assert_refused(40, "the content area (content/x.tres) without")
        self.gh.prs[40]["body"] = APPROVED
        self.gh.prs[40]["latestReviews"] = []
        self.assertEqual(self.verdict(40)[0], 0, self.printed)

    def test_permission_and_safety_files_are_always_refused(self) -> None:
        # Each safety path: GateTextTest.test_exceptions.
        self.pr(50, {"tools/runner/guard.py": "Y = 2\n"}, body=RELAYED + APPROVED)
        self.assert_refused(50, "permission and safety files (tools/runner/guard.py): the engineer merges these")
        self.gh.prs.pop(50)
        self.pr(59, {"tools/runner/tests/test_guard.py": "Y = 2\n"})
        self.assertEqual(self.verdict(59)[0], 0)

    def test_adrs_need_the_engineers_approval_line(self) -> None:
        # Deleted and new ADRs and the forms of the line: GateTextTest.test_exceptions.
        old = "docs/decisions/2026-01-01-old.md"
        self.pr(60, {old: "# Old, amended\n", "docs/AGENT_WORKFLOW.md": "# Workflow\n"})
        text = self.assert_refused(60, f"ADRs {old} (changed) without an \"Approved by the engineer: <GitHub link>\"")
        self.assertIn("refused (1 reason)", text)  # docs/AGENT_WORKFLOW.md needs nothing
        self.gh.prs[60]["body"] = APPROVED
        self.assertEqual(self.verdict(60)[0], 0, self.printed)

    def test_needs_the_engineer_items_must_be_answered(self) -> None:
        body = (
            "## Needs the engineer\n1. **Night-time wakes.** As built.\n   - A) Allow them.\n   - B) No timer.\n\n"
            f"   Recommendation: A. Answered: {LINK}\n2. The scope of the rule. Keep it.\n\n## Merge order\nNone.\n"
        )
        self.pr(70, {"core/a.gd": "extends Node\n"}, body=body)
        self.assert_refused(70, "\"Needs the engineer\": item 2 (\"The scope of the rule. Keep it.\") has no")
        self.gh.prs[70]["body"] = body.replace("Keep it.", f"Keep it. Answered: {LINK}")
        self.assertEqual(self.verdict(70)[0], 0)

    def lfs_status(self, state: str = "success", login: str = merge.ENGINEER_LOGIN) -> dict[str, object]:
        return {"state": state, "context": lfs_suites.CONTEXT, "creator": {"login": login}}

    def test_a_change_of_the_nightly_lfs_files_needs_the_suites_result_on_its_head(self) -> None:
        # #1809: art that broke its own test merged on green CI, which has no LFS content.
        for number, path in ((61, "assets/hands/a.glb"), (62, "assets/mug/mug.glb"), (63, "tests/hands_test.gd")):
            with self.subTest(path):
                self.pr(number, {path: "new\n"})
                head = self.gh.prs[number]["headRefOid"]
                text = self.assert_refused(number, f"it changes {path}")
                self.assertIn("no result", text)
                self.gh.statuses[head] = [self.lfs_status("failure"), self.lfs_status()]
                self.assert_refused(number, f"it changes {path}")
                self.gh.statuses[head] = [self.lfs_status(login="someone")]
                self.assert_refused(number, f"it changes {path}", dry_run=False)
                # A result on another commit is none for this head.
                self.gh.statuses = {"b" * 40: [self.lfs_status()]}
                self.assert_refused(number, f"it changes {path}")
                self.gh.statuses[head] = [self.lfs_status()]
                self.assertEqual(self.verdict(number)[0], 0, self.printed)

    def test_a_change_outside_the_nightly_lfs_files_asks_github_nothing_more(self) -> None:
        self.pr(64, {"assets/other/a.glb": "new\n"})
        with mock.patch.object(lfs_suites, "missing_result", side_effect=AssertionError("asked")):
            self.assertEqual(self.verdict(64)[0], 0, self.printed)

    def test_art_behind_a_main_that_changed_such_files_is_rebased_first(self) -> None:
        # Each is green alone; CI never runs the new art against the new test, so nobody would before the night.
        self.pr(68, {"assets/hands/a.glb": "new\n"})
        self.gh.statuses[self.gh.prs[68]["headRefOid"]] = [self.lfs_status()]
        self.repo.commit({"core/b.gd": "extends Node\n"}, "other")
        self.repo.push("main")
        self.assertEqual(self.verdict(68)[0], 0, self.printed)
        self.repo.commit({"tests/hands_test.gd": "new\n"}, "the suite")
        self.repo.push("main")
        text = self.assert_refused(68, "it changes assets/hands/a.glb")
        self.assertIn("main changed tests/hands_test.gd since its fork: rebase it with publish", text)

    def test_art_that_main_put_on_the_list_since_the_fork_is_rebased_first(self) -> None:
        # How each new art suite arrives: the PR's file was on no list when it was published.
        self.pr(70, {"assets/lamp/lamp.glb": "new\n"})
        self.assertEqual(self.verdict(70)[0], 0, self.printed)
        lists = NIGHTLY.replace("assets/mug/mug.glb", "assets/mug/mug.glb,assets/lamp/**")
        self.repo.commit({lfs_suites.WORKFLOW: lists}, "a new art suite")
        self.repo.push("main")
        text = self.assert_refused(70, "it changes assets/lamp/lamp.glb")
        self.assertIn(f"main changed {lfs_suites.WORKFLOW} since its fork: rebase it with publish", text)

    def test_main_s_art_that_only_the_pr_s_new_list_covers_is_rebased_on_first(self) -> None:
        # The other way round: the PR brings the suite, green on the old lamp; main changed the lamp meanwhile.
        lists = NIGHTLY.replace("assets/mug/mug.glb", "assets/mug/mug.glb,assets/lamp/**")
        self.pr(71, {lfs_suites.WORKFLOW: lists})
        self.gh.statuses[self.gh.prs[71]["headRefOid"]] = [self.lfs_status()]
        self.assertEqual(self.verdict(71)[0], 0, self.printed)
        self.repo.commit({"assets/lamp/lamp.glb": "new\n"}, "the lamp")
        self.repo.push("main")
        text = self.assert_refused(71, f"it changes {lfs_suites.WORKFLOW}")
        self.assertIn("main changed assets/lamp/lamp.glb since its fork: rebase it with publish", text)

    def test_a_closing_release_pr_with_art_names_the_command_that_gives_its_result(self) -> None:
        self.repo.branch("release/m9", "main")
        self.repo.commit({"assets/hands/a.glb": "new\n"}, "art")
        self.repo.push("release/m9")
        self.gh.add(69, "release/m9", "main", body=f"Approved by the engineer: {LINK}\n")
        _git(self.repo.work, "switch", "-q", "main")
        text = self.assert_refused(69, "it changes assets/hands/a.glb")
        self.assertIn("run publish --art-tests --base main", text)
        self.gh.statuses[self.gh.prs[69]["headRefOid"]] = [self.lfs_status()]
        self.assertEqual(self.verdict(69)[0], 0, self.printed)
        self.repo.commit({"tests/hands_test.gd": "new\n"}, "the suite")
        self.repo.push("main")
        text = self.assert_refused(69, "it changes assets/hands/a.glb")
        self.assertIn("merge --sync-main --base release/m9, then publish --art-tests --base main", text)

    def test_a_head_whose_lfs_lists_cannot_be_read_is_refused(self) -> None:
        self.pr(65, {lfs_suites.WORKFLOW: "jobs: {}\n"})
        self.assert_refused(65, "the art tests: cannot read LFS_INCLUDE")

    def test_the_suites_result_is_no_ci(self) -> None:
        # Posted right after the push, before CI reports: alone it must not read as a green CI.
        self.pr(66, {"core/a.gd": "extends Node\n"})
        self.gh.checks[66] = [{"name": lfs_suites.CONTEXT, "state": "SUCCESS", "bucket": "pass"}]
        self.assert_refused(66, "CI is not green on its head: no checks reported")

    def test_a_closing_release_pr_needs_the_go(self) -> None:
        # The milestone's closing PR: release/m1 into main, with provisional content and a new ADR in its diff.
        self.repo.branch("stage", "origin/release/m1")
        stage = self.repo.commit({"content/x.tres": "x = 1\n", "docs/decisions/2026-10-04-m1.md": "# M1\n"}, "stage")
        self.repo.push("stage:refs/heads/release/m1")
        _git(self.repo.work, "switch", "-q", "main")
        _git(self.repo.work, "fetch", "-q", "origin")
        self.gh.add(80, "release/m1", "main", headRefOid=stage)
        text = self.assert_refused(80, "a milestone's closing PR (release/m1) merges after the engineer's go")
        self.assertIn("the content area (content/x.tres)", text)
        self.assertIn("ADRs docs/decisions/2026-10-04-m1.md (new)", text)
        self.assertIn("refused (3 reasons)", text)
        self.gh.prs[80]["body"] = APPROVED + "## Needs the engineer\nNone.\n"
        self.assertEqual(self.verdict(80, dry_run=False)[0], 0, self.printed)
        self.assertEqual(_git(self.repo.tmp / "remote.git", "log", "-1", "--format=%P", "main").split()[1], stage)

    def test_dry_run_lists_every_refusal_and_merges_nothing(self) -> None:
        self.pr(90, {"tools/runner/guard.py": "Y = 2\n"}, isDraft=True)
        self.gh.checks[90] = [{"name": "verify", "state": "FAILURE", "bucket": "fail"}]
        text = self.assert_refused(90, "#90 is a draft")
        for expected in ("CI is not green on its head: verify: FAILURE", "permission and safety files",
                         "gate: #90 into main: refused (3 reasons); nothing was merged"):  # fmt: skip
            self.assertIn(expected, text)
        self.gh.prs.pop(90)
        self.pr(91, {"core/a.gd": "extends Node\n"}, mergeable="UNKNOWN")  # just pushed: GitHub has not computed it
        main = self.repo.remote("main")
        self.assertEqual(self.verdict(91), (0, "\n".join(self.printed)))
        self.assertIn("gate: #91 would merge into main", self.printed[-1])
        self.assertEqual((self.repo.remote("main"), self.gh.merges), (main, []))
        # From a task's checkout: a dry run works, a merge is refused (workflow agents never merge).
        worktree = self.repo.tmp / "main-copy" / ".claude" / "worktrees" / "42"
        _git(self.repo.work, "worktree", "add", "-q", "--detach", str(worktree), "main")
        with mock.patch.object(merge, "_cwd", lambda: worktree):
            self.assertEqual(self.verdict(91)[0], 0)
            with self.assertRaises(Failure) as caught:
                merge.merge(91, base="main")
        self.assertIn("task's checkout", str(caught.exception))
        self.assertEqual(self.gh.merges, [])

    def test_merge_check_flags_and_stacked_prs_are_notes_not_refusals(self) -> None:
        # #153 renames a field #154 reads and a parameter that #161 (into release/m1) passes; #155 is stacked on it.
        renamed = PLAYER_RULES.replace("ghost_speed_factor", "crawl_speed_mps")
        gdunit = GDUNIT.replace("run_import: bool", "import_first: bool")
        branch = self.pr(153, {"core/content/player_rules.gd": renamed, "tools/runner/gdunit.py": gdunit})
        self.pr(154, {"client/player/player_controller.gd": CONTROLLER + "\nfunc f() -> float:\n"
                      "\treturn rules.ghost_speed_factor\n"})  # fmt: skip
        self.task(155, {"core/c.gd": "extends Node\n"}, base=branch)
        calls = GDUNIT + "\n\ndef again(paths: list[str]) -> int:\n    return main(paths, run_import=False)\n"
        self.task(161, {"tools/runner/gdunit.py": calls})
        rc, text = self.verdict(153)
        self.assertEqual(rc, 0, text)
        self.assertIn("gate: note: #155 is stacked on it: GitHub retargets it to main", text)
        self.assertIn("gate: note: merge-check: #153 + #154: overlap: `ghost_speed_factor`: after this merge #154 is "
                      "behind main and needs a rebase", text)  # fmt: skip
        self.assertIn("gate: note: merge-check across bases: #153 (main) + #161 (release/m1): overlap: `main`: after "
                      "this merge, merge --sync-main --base release/m1, then rebase #161 before it merges", text)
        self.assertIn("gate: #153 would merge into main", text)


class GateTextTest(unittest.TestCase):
    """The gate's reading of a PR body and its paths (#300), without git."""

    def test_needs_the_engineer_in_every_form(self) -> None:
        unanswered = "1. Night-time wakes.\n   - A) Allow them.\n   - B) No timer.\n\n   Recommendation: A.\n"
        answered = unanswered.replace("Recommendation: A.", f"Recommendation: A. Answered: {LINK}")
        for label in ("## Needs the engineer", "**Needs the engineer**", "**Needs the engineer:**",
                      "Needs the engineer:", "### Needs the engineer (1)"):  # fmt: skip
            with self.subTest(label):
                body = f"## Summary\nText.\n\n{label}\n{unanswered}\n## Merge order\nIndependent.\n"
                self.assertEqual(merge.open_needs(body), ["item 1 (\"Night-time wakes.\") has no \"Answered: <GitHub "
                                                          "link>\""])  # fmt: skip
                self.assertEqual(merge.open_needs(body.replace(unanswered, answered)), [])
        # "- " items count like numbered ones; nested option bullets are part of their item.
        self.assertEqual(len(merge.open_needs(f"## Needs the engineer\n- One.\n  - (a) x\n- Two. Answered: {LINK}\n")), 1)
        for empty in ("## Needs the engineer\nNone.\n", "## Needs the engineer\n\n## Merge order\nx\n",
                      "**Needs the engineer:** nothing\n", "Needs the engineer: none, nothing blocking.\n",
                      "## Summary\nNo section and no mention.\n",
                      "<!-- ## Needs the engineer\n1. a template hint -->\n"):  # fmt: skip
            with self.subTest(empty):
                self.assertEqual(merge.open_needs(empty), [])
        # Fail closed: text the gate cannot read as items, a mention without a section, a link off GitHub.
        self.assertIn("text but no numbered", merge.open_needs("## Needs the engineer\nPlease confirm the scope.\n")[0])
        self.assertIn("no section starts with it", merge.open_needs("Listed under Needs the engineer.\n")[0])
        self.assertEqual(len(merge.open_needs("## Needs the engineer\n1. x Answered: https://example.com/1\n")), 1)

    # The reviews list of PR #1803's body before it was reworded (#1808): a wrapped line is only the phrase.
    WRAPPED = (
        "**Reviews** (fresh context):\n- `code-reviewer`:\n  - Medium 1 (a drain): fixed in 2e7262aee.\n"
        "  - Medium 2 (the dock): fixed in f3a355109. It plays the old bell as a placeholder, listed under\n"
        "    Needs the engineer.\n  - Low 1 (a false chord): fixed.\n- `netcode-security-reviewer`: no leak.\n"
        "- `agents-check` passed.\n\n## Docs updated\nYes.\n\n"
    )

    def test_a_wrapped_line_of_a_list_item_is_prose_not_the_section(self) -> None:
        # #1808: the gate read the bullets after it, up to the next heading, as four unanswered items.
        real = "## Needs the engineer\n1. **The takes.** a or b?\n"
        self.assertEqual(merge.open_needs(self.WRAPPED + "## Needs the engineer\nNone.\n"), [])
        self.assertEqual(merge.open_needs(self.WRAPPED + real + f"\n   Answered: {LINK}\n"), [])
        # The real section still refuses, below it and above it, with a heading, a bold label or a plain line.
        unanswered = ["item 1 (\"The takes. a or b?\") has no \"Answered: <GitHub link>\""]
        for label in ("## Needs the engineer", "**Needs the engineer**", "Needs the engineer:", "Needs the engineer"):
            with self.subTest(label):
                section = real.replace("## Needs the engineer", label)
                self.assertEqual(merge.open_needs(self.WRAPPED + section), unanswered)
                self.assertEqual(merge.open_needs(section + "\n## Verification\n" + self.WRAPPED), unanswered)
        # Only the phrase in prose and no section: refused as before.
        self.assertIn("no section starts with it", merge.open_needs(self.WRAPPED)[0])
        # Deeper wraps, a numbered item and a phrase with more words after it.
        for prose in ("1. Fixed; it is\n   listed under\n   Needs the engineer.\n2. Two.\n",
                      "- Fixed, see\n  Needs the engineer below.\n- Two.\n",
                      "- Fixed, see\n\tNeeds the engineer.\n- Two.\n",
                      "- Fixed, see\n  Needs the engineer.\n## Docs\nx\n",
                      "- Fixed, see\n  Needs the engineer.\n## Docs\nx\n### 1. Why?\n",  # below the heading
                      "1. Fixed:\n   - a, see\n     Needs the engineer.\n2. Two.\n",  # back to the list around it
                      "- Fixed, see\n  Needs the engineer.\n\n**Merge order**\nx\n",
                      "- Fixed, see\n  Needs the engineer.\n- Two.\n\n## Notes\nWhy so?\n"):  # fmt: skip
            with self.subTest(prose):
                self.assertEqual(merge.open_needs(prose + "\n## Needs the engineer\nNone.\n"), [])

    def test_an_indented_section_that_is_not_clearly_prose_still_fails_closed(self) -> None:
        none = "\n## Needs the engineer\nNone.\n"
        for section in ("  Needs the engineer\n1. A or b?\n",  # indented, but no list item before it
                        "- Done.\n\n  Needs the engineer\n- A or b?\n",  # a paragraph of its own
                        "Text.\n  Needs the engineer\n- A or b?\n",
                        "- Done.\nNeeds the engineer\n- A or b?\n",  # not indented
                        "- Done.\n  Needs the engineer:\n- A or b?\n",  # a colon: a label
                        "- Done.\n  Needs the engineer: a or b?\n",
                        "- Done.\n  Needs the engineer - a or b?\n",
                        "- Done.\n  **Needs the engineer**\n- A or b?\n",
                        "- Done.\n  ## Needs the engineer\n- A or b?\n",
                        "- Done.\n  Needs the engineer.\n  1. A or b?\n",  # items of its own under it
                        "- Done.\n  Needs the engineer.\n\n    - A or b?\n",
                        "- Done.\n  - Part.\n  Needs the engineer\n- A or b?\n",
                        # The line above ends its sentence, or the line is the bare phrase.
                        "- Done.\n  Needs the engineer\n- A or b?\n",
                        "- Done.\n  Needs the engineer.\n- A or b?\n",
                        "- Done\n  Needs the engineer\n- A or b?\n",
                        "- Status, see\n    Needs the engineer.\n  - A or b?\n",  # an item nested in the same item
                        "- Status, see\n  Needs the engineer (audio): a or b?\n",
                        "- Status, see\n  Needs the engineer. Red or blue?\n",
                        "- Lamp colour\n  Needs the engineer to pick red or blue.\n",  # words of a request
                        "- Audio takes\n  Needs the engineer (1 open item)\n- A or b?\n",
                        "- **Audio.**\n  Needs the engineer.\n- A or b?\n",
                        # What follows may be the section's content, or the line above is a title.
                        "- Lamp colour\n  Needs the engineer.\n\n  Red or blue?\n",
                        "- Lamp colour\n  Needs the engineer.\n\n1. Red or blue.\n",
                        "- Lamp colour\n  Needs the engineer.\n\nPick red or blue.\n",
                        "- Lamp colour\n  Needs the engineer.\n  Pick red or blue.\n",
                        "- Lamp colour\n  Needs the engineer.\n- Red or blue?\n",
                        "- Lamp colour\n  Needs the engineer.\n- Red\n  or blue?\n",
                        "- Lamp colour\n  Needs the engineer.\n1. Red or blue.\n",  # a new list, as the gate asks for
                        "- Lamp colour\n  Needs the engineer.\n\n**Options**\n- Red or blue?\n",
                        "- Lamp colour\n  Needs the engineer.\n\n**Questions**\n1. Pick red or blue.\n2. Pick a mug.\n",
                        "- Lamp colour\n  Needs the engineer.\n**Questions**\n1. Pick red or blue.\n",
                        "- Lamp colour\n  Needs the engineer.\n\n**Questions**\n**1. Red or blue**\nx\n",
                        "- Lamp colour\n  Needs the engineer.\n- Red lamp.\n\n- Or blue?\n",
                        "- Lamp colour\n  Needs the engineer.\n\n**Options**\n- Red\n  **Recommended**\n  or blue?\n",
                        "- Lamp colour\n  Needs the engineer.\n\n**Options**\n- Red\n\n**Which one**\nRed or blue?\n",
                        "- Lamp colour\n  Needs the engineer.\n- Red lamp.\n\n### 1. Red or blue\n",
                        "- Lamp colour\n  Needs the engineer.\n* Pick red or blue.\n",
                        "- Lamp colour\n  Needs the engineer.\n- Red lamp\n  ### Which one\n  or blue?\n",
                        "- Lamp colour\n  Needs the engineer.\n- Red lamp:\n  ```\n  # shot\n  ```\n- Or blue?\n",
                        "- Lamp colour\n  Needs the engineer.\n\n**Options**\n- Red\n  ### Other\n  or blue?\n",
                        "- Lamp colour\n  Needs the engineer.\n- Options\n  ### Pick\n1. Red or blue\n",
                        "- Lamp colour\n  Needs the engineer.\n- Options below.\n\n### Red or blue?\nPick one.\n",
                        "- Lamp colour\n  Needs the engineer.\n\n**Options**\n- red\n### Red or blue?\n",
                        "- Lamp colour\n  Needs the engineer.\n- Two.\n* Pick red or blue.\n",
                        "- Lamp colour\n  Needs the engineer.\n- Two.\n\n2. Pick red or blue.\n",
                        "- Lamp colour\n  Needs the engineer.\n\n**Questions**\n2. Pick red or blue.\n",
                        "- Status\n  - Lamp colour, see\n    Needs the engineer.\n* Pick red or blue.\n",
                        "- Status\n  - Lamp colour, see\n    Needs the engineer.\n+ Pick red or blue.\n",
                        "- Status\n  - Lamp colour, see\n    Needs the engineer.\n2. Pick red or blue.\n",
                        "- Lamp colour\n  Needs the engineer.\n2. Pick red or blue.\n",
                        "- Lamp colour\n  Needs the engineer.\n\n**1. Red or blue**\n",
                        "- Lamp colour\n  Needs the engineer.\n### 1. Red or blue\n",
                        "- **Lamp colour**\n  Needs the engineer.\n- Red or blue.\n",
                        "- Status\n  ### Open points\n  Needs the engineer.\n- Pick a or b.\n",
                        "- Status, see\n  Needs the engineer.\n  Red or blue lamp?\n",
                        "- Status, see\n  Needs the engineer.\n  **1. Pick a or b**\n",
                        "- Status, see\n  Needs the engineer.\n\n  **1. Pick a or b**\n"):  # fmt: skip
            with self.subTest(section):
                self.assertTrue(merge.open_needs(section + none), section)

    def test_needs_the_engineer_with_sub_labels(self) -> None:
        # Questions written as sub-headings or bold labels are items: they do not end the section (#300's review).
        for body in ("## Needs the engineer\n### 1. ADR approval\nPlease check.\n### 2. Pair\nA or B?\n",
                     "**Needs the engineer**\n**1. ADR approval**\nPlease check.\n**2. Pair**\nA or B?\n",
                     "## Needs the engineer\n**ADR approval**\nPlease check.\n**Pair**\nA or B?\n## Merge order\nx\n",
                     "## Needs the engineer\n## 1. ADR approval\nPlease check.\n## 2. Pair\nA or B?\n"):  # fmt: skip
            with self.subTest(body):
                problems = merge.open_needs(body)
                self.assertEqual(len(problems), 2, problems)
                self.assertIn("item 1 (\"ADR approval\") has no", problems[0])
                answered = body.replace("Please check.", f"Please check. Answered: {LINK}")
                self.assertEqual(len(merge.open_needs(answered.replace("A or B?", f"A. Answered: {LINK}"))), 0)
        # A sub-heading that groups items (a closing PR's "From #153") is no question of its own; its items are.
        grouped = f"## Needs the engineer\n### From #153\nContext.\n1. One. Answered: {LINK}\n2. Two.\n### From #154\n"
        problems = merge.open_needs(grouped + f"- Three. Answered: {LINK}\n")
        self.assertEqual(problems, ["item 2 (\"Two.\") has no \"Answered: <GitHub link>\""])
        self.assertEqual(merge.open_needs(grouped.replace("2. Two.", f"2. Two. Answered: {LINK}") + "None.\n"), [])
        # Fail closed: a bold or plain label section that ends at once on another bold label cannot be read.
        for body in ("**Needs the engineer**\n**ADR approval**\nPlease check.\n",
                     "Needs the engineer:\n\n**ADR approval**\nPlease check.\n"):  # fmt: skip
            with self.subTest(body):
                self.assertIn("cannot read", merge.open_needs(body)[0])
        self.assertEqual(merge.open_needs("**Needs the engineer:** none\n**Merge order**\nx\n"), [])

    def test_an_indented_bold_line_stays_in_its_item(self) -> None:
        # #417: PR #403's items ended with an indented "**Recommended (b).**" line, then their "Answered:" line.
        item = "3. **N3, the PC:**\n   - (a) the slots only;\n   - (b) a cap.\n\n   **Recommended (b).**\n"
        answer = f"   Answered: {LINK}\n"
        refused = ["item 1 (\"N3, the PC:\") has no \"Answered: <GitHub link>\""]
        for label in ("## Needs the engineer", "**Needs the engineer**", "Needs the engineer:"):
            with self.subTest(label):
                body = f"## Summary\nText.\n\n{label}\n{{}}\n## Verification\nx\n"
                self.assertEqual(merge.open_needs(body.format(item + answer)), [])
                self.assertEqual(merge.open_needs(body.format(item)), refused)
                # An unindented bold line is still a sub-label (or ends a bold section): its answer is not the item's.
                unindented = item.replace("   **Recommended", "**Recommended") + answer.lstrip()
                self.assertEqual(merge.open_needs(body.format(unindented)), refused)
                # The items after an indented bold line are read too: an unanswered one refuses.
                second = "4. **N4, lean agent types:**\n   - (a) opt-in.\n"
                answered_first = item.replace("**N3, the PC:**", f"**N3, the PC:** Answered: {LINK}")
                problems = merge.open_needs(body.format(answered_first + second))
                self.assertEqual(problems, ["item 2 (\"N4, lean agent types:\") has no \"Answered: <GitHub link>\""])
        # The first item may sit on the label's own line: its indented bold line stays in it too.
        for label in ("**Needs the engineer:**", "Needs the engineer:"):
            with self.subTest(label + " 1."):
                body = f"{label} 1. N3\n   **Recommended (b).**\n   Answered: {LINK}\n\n## Verification\nx\n"
                self.assertEqual(merge.open_needs(body), [])
                self.assertEqual(
                    merge.open_needs(body.replace(f"   Answered: {LINK}\n", "")),
                    ["item 1 (\"N3\") has no \"Answered: <GitHub link>\""],
                )

    def test_exceptions(self) -> None:
        def reasons(path: str, body: str = "", status: str = "M") -> list[str]:
            return merge.exception_reasons([(status, path)], body, "core/1-x")

        line = "without an \"Approved by the engineer: <GitHub link>\" line in the body"
        for path in ("content/x.tres", "levels/a.tscn", "docs/GDD.md", "docs/design/a.md",
                     ".claude/skills/new-mechanic/SKILL.md", ".claude/skills/new-level-piece/SKILL.md"):  # fmt: skip
            with self.subTest(path):
                self.assertEqual(reasons(path), [f"the content area ({path}) {line}"])
                # The engineer's line clears it in the forms that clear an ADR (#563 (b)).
                for body in (APPROVED, f"- **Approved by the engineer:** {LINK}\n", f"Text.\n  {APPROVED}"):
                    self.assertEqual(reasons(path, body), [], body)
                # Inside an HTML comment, without a GitHub link or inside a sentence, it does not count.
                for body in (f"<!-- {APPROVED} -->", "Approved by the engineer: https://example.com/x\n",
                             f"Not yet: Approved by the engineer: {LINK}\n"):  # fmt: skip
                    self.assertEqual(len(reasons(path, body)), 1, body)
                # The old relay phrase, as a line of its own or bold, clears nothing any more.
                for body in (RELAYED, RELAYED.upper(), "- **Agreed with the designer, relayed by the engineer**\n"):
                    self.assertEqual(len(reasons(path, body)), 1, body)
        for path in (".claude/settings.json", ".claude/settings.local.json", ".claude/githooks/pre-push",
                     "tools/runner/guard.py"):  # fmt: skip
            with self.subTest(path):
                self.assertIn(f"permission and safety files ({path})", reasons(path, RELAYED + APPROVED)[0])
        for path in ("tools/runner/tests/test_guard.py", ".claude/skills/finish-task/SKILL.md", "docs/designs.md"):
            self.assertEqual(reasons(path), [])
        old = "docs/decisions/2026-01-01-old.md"
        for status, kind in (("M", "changed"), ("D", "deleted"), ("A", "new")):
            with self.subTest(kind):
                self.assertIn(f"ADRs {old} ({kind}) without", reasons(old, status=status)[0])
                for body in (f"<!-- {APPROVED} -->", "Approved by the engineer: https://example.com/x\n",
                             f"Not yet: Approved by the engineer: {LINK}\n"):  # fmt: skip
                    self.assertEqual(len(reasons(old, body, status)), 1, body)
                for body in (APPROVED, f"- **Approved by the engineer:** {LINK}\n", f"Text.\n  {APPROVED}"):
                    self.assertEqual(reasons(old, body, status), [], body)
        adr = [("A", "docs/decisions/x.md")]
        self.assertEqual(merge.exception_reasons([("M", "core/a.gd")], "", "core/1-x"), [])
        self.assertEqual(len(merge.exception_reasons(adr, "", "core/1-x")), 1)
        self.assertEqual(merge.exception_reasons(adr, APPROVED, "core/1-x"), [])
        # The go of a closing PR clears its content-area paths and ADRs, never the safety files.
        paths = [("M", "content/x.tres"), *adr, ("M", ".claude/settings.json")]
        reasons = merge.exception_reasons(paths, APPROVED, "release/m5")
        self.assertEqual(len(reasons), 1)
        self.assertIn("permission and safety files (.claude/settings.json)", reasons[0])
        self.assertEqual(len(merge.exception_reasons(paths, "", "release/m5")), 4)
        # One line clears a task PR's content and ADR paths together.
        both = [("M", "content/x.tres"), ("M", "docs/decisions/x.md")]
        self.assertEqual(len(merge.exception_reasons(both, "", "c/1-x")), 2)
        self.assertEqual(merge.exception_reasons(both, APPROVED, "c/1-x"), [])

    def test_the_owners_match_codeowners(self) -> None:
        # Since #518 the engineer owns the content area through the `*` line: no line of its own names another owner,
        # so the engineer's approval line is the one that clears it (#563).
        owners = (ROOT / ".github" / "CODEOWNERS").read_text(encoding="utf-8")
        self.assertRegex(owners, rf"(?m)^\*\s+@{merge.ENGINEER_LOGIN}\s*$")
        for path in (*merge.CONTENT_PREFIXES, *merge.CONTENT_FILES):
            self.assertNotRegex(owners, rf"(?m)^/{re.escape(path.rstrip('/'))}/?\s", path)


class TypedCommandsTest(unittest.TestCase):
    """What a manager types runs without a prompt: the merge's own git commands run inside the runner's process,
    which the permission rules and the guard never see."""

    TYPED = [
        ("PowerShell", r"tools\run.cmd merge-check"),
        ("PowerShell", r"tools\run.cmd merge-check --trial 192 193"),
        ("PowerShell", r"tools\run.cmd merge 154 --base release/m4"),
        ("PowerShell", r"tools\run.cmd merge --sync-main --base release/m5"),
        ("Bash", "tools/run.sh merge-check --base main"),
        ("Bash", "tools/run.sh merge 154 --base release/m4"),
        # The `cd` targets are this checkout, wherever it lives (CI: /home/runner/...): a `cd` out of the working
        # directory is not read-only in acceptEdits.
        ("Bash", f"cd {MAIN}/.claude/worktrees/release-m5 && tools/run.sh merge --sync-main --base release/m5"),
        ("PowerShell", r"tools\run.cmd merge 154 --base main"),
        ("PowerShell", f"cd {MAIN.replace('/', chr(92))}; tools\\run.cmd merge 154 --base main"),
        ("PowerShell", r"tools\run.cmd merge 154 --base main --dry-run"),
        ("Bash", "tools/run.sh merge 154 --base main --dry-run"),
        ("PowerShell", r"tools\run.cmd merge 415 --repo art --base main --dry-run"),
        ("PowerShell", r"tools\run.cmd merge 415 --repo art --base main"),
        ("Bash", "tools/run.sh merge 415 --repo art --base main"),
    ]

    def test_from_the_main_checkout_and_from_a_worktree(self) -> None:
        for cwd in (MAIN, f"{MAIN}/.claude/worktrees/release-m5", f"{MAIN}/.claude/worktrees/181"):
            for tool, command in self.TYPED:
                # Outside bypass: a human's own acceptEdits session (both humans' default mode), rules alone, and
                # default mode (none of these redirects a file).
                for mode in (permissions.ACCEPT_EDITS, permissions.DEFAULT):
                    with self.subTest(cwd=cwd, command=command, mode=mode):
                        verdict = permissions.verdict(
                            RULES, guard, tool, command, cwd, MAIN, guard.NoRepo(), mode=mode, attended=True
                        )
                        self.assertEqual(verdict[0], permissions.PASS, verdict)

    def test_a_typed_gh_pr_merge_stays_denied(self) -> None:
        # Only the runner's own subprocess merges through GitHub, after the gate (#300).
        for tool in ("PowerShell", "Bash"):
            for command in (
                "gh pr merge 154 --merge --match-head-commit abc",
                "gh pr merge 154 --admin",
                "gh pr merge 415 --repo xperiaroco2/prime-game-art --merge",
            ):
                for mode in permissions.MODES:  # a deny rule holds in every mode
                    with self.subTest(tool=tool, command=command, mode=mode):
                        verdict = permissions.verdict(
                            RULES, guard, tool, command, MAIN, MAIN, guard.NoRepo(), mode=mode, attended=True
                        )
                        self.assertEqual(verdict[0], permissions.DENIED, verdict)

    def test_the_parser(self) -> None:
        parser = cli.build_parser()
        args = parser.parse_args(["merge", "154", "--base", "release/m4"])
        self.assertEqual((args.pr, args.base, args.sync_main, args.dry_run), (154, "release/m4", False, False))
        args = parser.parse_args(["merge", "154", "--base", "main", "--dry-run"])
        self.assertEqual((args.pr, args.base, args.dry_run), (154, "main", True))
        args = parser.parse_args(["merge-check", "--trial", "1", "2"])
        self.assertEqual((args.prs, args.trial, args.base), ([1, 2], True, None))
        with mock.patch("sys.stderr"), self.assertRaises(SystemExit):
            parser.parse_args(["merge", "154"])  # --base is required


class RunCacheTest(MergeCase):
    """One run's git answers (#724): asked once inside merge.one_run, forgotten at a fetch, a push or the run's end."""

    MAIN_REF = f"refs/remotes/{merge.REMOTE}/main"

    def main_moves_unseen(self) -> str:
        """A commit on the remote's main that this checkout has not fetched (GitHub merged another PR)."""
        remote = self.repo.tmp / "remote.git"
        tip = _git(remote, "rev-parse", "refs/heads/main")
        tree = _git(remote, "rev-parse", f"{tip}^{{tree}}")
        commit = _git(remote, "-c", "user.name=t", "-c", "user.email=t@example.com", "commit-tree", tree, "-p", tip,
                      "-m", "another merge")  # fmt: skip
        _git(remote, "update-ref", "refs/heads/main", commit, tip)
        return commit

    def test_outside_a_run_every_question_goes_to_git(self) -> None:
        head = self.repo.remote("main")
        with GitCounter() as git:
            for _ in range(3):
                self.assertEqual(merge._sha(self.MAIN_REF), head)
                self.assertTrue(merge._is_ancestor(head, head))
        self.assertEqual((git.counts["rev-parse"], git.counts["merge-base"]), (3, 3))

    def test_inside_a_run_a_question_is_asked_once(self) -> None:
        self.task(7, {"core/a.gd": "extends Node\n"}, base="main")
        head = _git(self.repo.work, "rev-parse", "refs/remotes/origin/core/7-task")
        base = self.repo.remote("main")
        with GitCounter() as git, merge.one_run():
            for _ in range(3):
                self.assertEqual(merge._sha(self.MAIN_REF), base)
                self.assertEqual(merge._sha(head), head)
                self.assertEqual(merge._merge_base(base, head), base)
                self.assertTrue(merge._is_ancestor(base, head))
                self.assertFalse(merge._is_ancestor(head, base))
                self.assertEqual(merge.changed_paths(base, head), [("A", "core/a.gd")])
                self.assertEqual(merge.textual(base, head), [])
                self.assertEqual(merge._count_since(base, head), 1)
        self.assertEqual(
            dict(git.counts),
            {"rev-parse": 2, "merge-base": 3, "diff": 1, "merge-tree": 1, "rev-list": 1},  # 2 is-ancestor, 1 base
        )

    def test_a_fetch_inside_a_run_forgets_the_refs(self) -> None:
        old = self.repo.remote("main")
        with merge.one_run():
            self.assertEqual(merge._sha(self.MAIN_REF), old)
            new = self.main_moves_unseen()
            self.assertEqual(merge._sha(self.MAIN_REF), old)  # not fetched yet: the run's own answer
            merge.fetch()
            self.assertEqual(merge._sha(self.MAIN_REF), new)

    def test_a_hash_not_found_is_asked_again_after_a_fetch(self) -> None:
        new = self.main_moves_unseen()
        with merge.one_run():
            self.assertEqual(merge._sha(new), "")  # not here yet; never kept as an answer
            merge.fetch()
            self.assertEqual(merge._sha(new), new)

    def test_an_ancestry_git_could_not_answer_is_asked_again(self) -> None:
        old = self.repo.remote("main")
        new = self.main_moves_unseen()
        with merge.one_run():
            self.assertFalse(merge._is_ancestor(old, new))  # git exits 128: the commit is not here yet
            merge.fetch()
            self.assertTrue(merge._is_ancestor(old, new))  # the no was not kept
        hang = Result(-1, "", True, 1.0)
        with merge.one_run():
            with mock.patch.object(merge, "_git", return_value=hang):
                self.assertFalse(merge._is_ancestor(old, old))
            self.assertTrue(merge._is_ancestor(old, old))  # a hang was not kept either

    def test_a_push_inside_a_run_forgets_the_refs(self) -> None:
        ref = f"refs/remotes/{merge.REMOTE}/release/m1"
        old = self.repo.remote("release/m1")
        self.repo.branch("work-on-release", "origin/release/m1")
        new = self.repo.commit({"core/x.gd": "extends Node\n"}, "release moves")
        with merge.one_run():
            self.assertEqual(merge._sha(ref), old)
            merge._push(new, "release/m1")
            self.assertEqual(merge._sha(ref), new)

    def test_the_cache_is_gone_when_the_run_ends_and_nested_runs_share_it(self) -> None:
        head = self.repo.remote("main")
        with merge.one_run():
            with merge.one_run():
                merge._sha(self.MAIN_REF)
                merge._sha(head)
            self.assertEqual((len(merge.CACHE.refs), len(merge.CACHE.facts)), (1, 1))  # the inner end kept them
        self.assertEqual((merge.CACHE.depth, merge.CACHE.refs, merge.CACHE.facts), (0, {}, {}))

    def test_a_run_that_fails_leaves_no_cache_behind(self) -> None:
        with self.assertRaises(Failure):
            merge.merge(None, base="main", dry_run=True)  # neither a PR nor --sync-main: refused inside the run
        self.assertEqual((merge.CACHE.depth, merge.CACHE.refs, merge.CACHE.facts), (0, {}, {}))


if __name__ == "__main__":
    unittest.main()
