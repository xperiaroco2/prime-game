"""Command-line entry of the task runner."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from . import common, pins
from .common import Failure, bad
from .gaming import EXIT as GAMING_EXIT
from .gaming import GamingMode


class _Formatter(argparse.HelpFormatter):
    """Refills each paragraph of a description or epilog on its own; a paragraph with an indented line (a list of
    exit codes) is kept as written."""

    def _fill_text(self, text: str, width: int, indent: str) -> str:
        paragraphs = text.split("\n\n")
        return "\n\n".join(
            "\n".join(indent + line for line in para.splitlines())
            if any(line.startswith(" ") for line in para.splitlines())
            else super(_Formatter, self)._fill_text(para, width, indent)
            for para in paragraphs
        )


class _Parser(argparse.ArgumentParser):
    """Every command's parser: its description and epilog keep their paragraphs (`<command> --help`)."""

    def __init__(self, *args: object, **kwargs: object) -> None:
        kwargs.setdefault("formatter_class", _Formatter)
        super().__init__(*args, **kwargs)  # type: ignore[arg-type]


# Root AGENTS.md lists the command names only; each command's --help is where an agent reads what it does, so its
# description keeps everything the old commands table said (tools/runner/tests/test_cli_help.py checks it).
def build_parser() -> argparse.ArgumentParser:
    parser = _Parser(
        prog="run",
        description="prime-game task runner. Windows: tools\\run.cmd <command>; Git Bash and CI: tools/run.sh "
        "<command>. Each command's --help says what it does and its options; special exit codes where a command "
        "has them.",
        epilog="Godot, Python and gdtoolkit run only through the runner. Logs: tools/out/logs/; reports: "
        "tools/out/gdunit/.",
    )
    sub = parser.add_subparsers(dest="command", required=True, metavar="command")

    p = sub.add_parser(
        "doctor",
        help="check the environment and print fixes",
        description="Check the environment and print a fix for each problem. Run it first in every session. On "
        "Windows the full run also adds the worktrees' root CLAUDE.md and rules to the claudeMdExcludes of the main "
        "checkout's .claude/settings.local.json (#385, #406); --quick only reads them.",
    )
    p.add_argument("--quick", action="store_true", help="only what verify needs (Python, Godot, gdtoolkit, addons)")

    p = sub.add_parser(
        "lint",
        help="gdformat --check + gdlint; AGENTS.md budgets and rule/agent frontmatter",
        description="gdformat --check and gdlint on the named .gd files or folders. With none: all project GDScript, "
        "plus the AGENTS.md budgets (project line and byte limits; each SKILL.md body's too), the frontmatter "
        "of rules, skills and agents, and the relative links in skills.",
    )
    p.add_argument("--fix", action="store_true", help="reformat instead of checking (then strips CR)")
    p.add_argument(
        "--changed",
        action="store_true",
        help="gdformat and gdlint only on the .gd files changed against origin/<base> (committed since the merge "
        "base, uncommitted or untracked), the repo-wide checks whole; every file when the base is unknown, the lint "
        "configuration or gdtoolkit pin changed, or on CI (an agent's local run, #859)",
    )
    p.add_argument(
        "--verbose",
        action="store_true",
        help="print the whole output (default: a summary, or on failure a capped excerpt; the full output is in "
        "tools/out/logs/lint-output.log)",
    )
    p.add_argument("files", nargs="*", help="repo-relative .gd files or folders (default: all project GDScript)")

    p = sub.add_parser(
        "check",
        help="import, warnings policy, UID lint, parse and load check",
        description="Headless import, the warnings policy, UID lint, then parse and load of every script and scene "
        "(or of the named res:// paths), and an unknown property key in a content/ .tres, which Godot ignores on load "
        "(#1238). It also fails on an LFS asset without a docs/credits/ entry (see credits). "
        "In CI (no LFS content) the LFS pointer files stay out of the import and the project check, in one summary "
        "line (#515).",
    )
    p.add_argument("files", nargs="*", help="res:// paths to check (default: the whole project)")
    p.add_argument(
        "--lfs-content",
        action="store_true",
        help="only fail on any Git LFS pointer file (a checkout without LFS content), with no Godot: a build's check "
        "before its export",
    )
    p.add_argument(
        "--verbose",
        action="store_true",
        help="print the whole output (default: a summary, or on failure a capped excerpt; the full output is in "
        "tools/out/logs/check-output.log)",
    )

    p = sub.add_parser(
        "test",
        help="GdUnit4 tests, headless",
        description="GdUnit4 tests, headless. With no paths, every suite under res://tests in K processes at once "
        "(--shards), the frame-bound suites at fixed fps in shards of their own, as in verify; with paths, one "
        "process in real time (--fixed-fps or --real-time chooses the clock). A run is judged by the exit code and "
        "results.xml (reports: tools/out/gdunit/), never by the console; orphan nodes fail it. --repeat N: N runs in "
        "a row with a per-suite comparison (a flaky hunt), each run in --shards processes, all real-time; "
        "PRIME_TEST_HALF=1 or 2 makes it one half of the suites, as verify --part test-1 or test-2 (the nightly flaky "
        "job, a job per half).",
    )
    p.add_argument("paths", nargs="*", help="test files or directories (default: res://tests)")
    p.add_argument(
        "--repeat", type=int, metavar="N", help="N runs in a row with a per-suite comparison (the nightly flaky job)"
    )
    p.add_argument(
        "--shards",
        type=int,
        metavar="K",
        help="K GdUnit4 processes at once (1: one at a time; with --repeat, per run). Default: with no paths, "
        "PRIME_TEST_SHARDS or from the CPU count; with paths, 1",
    )
    clock = p.add_mutually_exclusive_group()
    clock.add_argument(
        "--fixed-fps",
        dest="fixed_fps",
        action="store_const",
        const=True,
        help="suites on a simulated clock (the engine's --fixed-fps 60): every named one. With no paths this is the "
        "default (verify's and CI's, #341): gdunit.FIXED_FPS_SUITES in shards of their own, the rest real-time",
    )
    clock.add_argument(
        "--real-time",
        dest="fixed_fps",
        action="store_const",
        const=False,
        help="every suite in real time (the default for named paths and --repeat, so the nightly flaky job): the #222 "
        "class, several physics steps in one frame under load, shows only so",
    )

    p = sub.add_parser(
        "verify",
        help="doctor, lint and check (definition of done; the tests run on CI); --full: everything CI runs",
        description="With no flag (#605): doctor, then lint and check at once, then the clean-tree check; no verify "
        "slot and no test: every test runs on GitHub CI, whose job runs verify --full. --full: everything CI runs, "
        "in the same order: doctor, then a Python lane, a Godot lane and a lane of the runner tests that start Godot "
        "at once (each step's output whole in tools/out/logs/verify-output.log when it ends); on a PC a --full run first takes one of 2 machine-wide "
        "slots, waiting at most 600 s (in a quiet window of slots --quiet, the one slot). The definition-of-done "
        "gate, either way: every step runs and a red one fails it. Every agent runs it in the background into a log and polls it with wait "
        "(docs/AGENT_WORKFLOW.md §11.16).",
    )
    p.add_argument(
        "--full",
        action="store_true",
        help="the whole suite CI runs (every test, in a verify slot); without it only doctor, lint and check",
    )
    p.add_argument(
        "--changed",
        action="store_true",
        help="its lint step is lint --changed: only the changed .gd files, the repo-wide checks whole (the agents' "
        "fast run and publish's in an agent's shell, #859); not with --full, which like CI lints every file",
    )
    p.add_argument(
        "--fail-fast",
        action="store_true",
        help="stop every lane at the first red step: the steps not ended yet are 'not run' in the summary and the "
        "record, the run is red (an agent's inner loop; publish, merge and CI run every step)",
    )
    p.add_argument(
        "--part",
        metavar="NAME",
        help="only one part of the --full run (implies --full; #857): doctor, then that part's steps of "
        "verify.PARTS (test-1, test-2, network-1, network-2, runner; test-1 and test-2 run a half of `test`'s suites "
        "each, #980; network-1 the ENet and loopback network runs, network-2 the WebRTC ones, #1013); CI runs each "
        "part in a job of its own, and its check `verify` is green only when every part was; `network` runs both "
        "network parts as one (verify.GROUPS), every network run in one local run",
    )
    p.add_argument(
        "--verbose",
        action="store_true",
        help="print every step's whole output as it ends (always on CI; default: each red step's failure lines, "
        "at most about 4 KB, and the summary; the whole output is in tools/out/logs/verify-output.log)",
    )
    p = sub.add_parser(
        "selftest",
        help="unit tests of the runner itself",
        description="The runner's own tests (tools/runner/tests), part of verify.",
    )
    p.add_argument(
        "--group",
        choices=("all", "python", "godot"),
        default="all",
        help="python: only the tests that start no Godot (CI's minimum-Python job, #349); godot: only those that do; "
        "all (default): both, then the count check",
    )
    p = sub.add_parser(
        "ctx",
        help="the calling agent's own context now, from its transcript; HANDOFF NOW at or past --at (issue-task's "
        "checkpoint); 2: no transcript found",
        description="Print the calling agent's own context now: the tokens of its last API call, read from its "
        "Claude Code transcript (the newest one of the last 6 hours whose task prompt names this checkout's folder), "
        "then HANDOFF NOW at or past --at, and past --hard that the 'only the final verify left' exception is off. "
        "issue-task's checkpoint (#559, #597) tells the implementer to run it every ~15 tool calls and after each "
        "verify. Exit 0; 2 with a 'ctx: no transcript' line: none found (count tool calls instead).",
    )
    p.add_argument("--at", type=int, default=150000, metavar="N", help="hand over at or past N tokens (150000)")
    p.add_argument(
        "--hard", type=int, default=200000, metavar="N", help="past N, hand over even when only the final verify is "
        "left (200000)"
    )
    p.add_argument("--transcript", metavar="PATH", help="read this transcript instead of finding the caller's")
    p = sub.add_parser(
        "wait",
        help="wait at most S s for a background job's last line exit=<n>: its summary and exit code; "
        "else 124 (still running); 2: no log",
        description="Wait at most S s (default 180) for a background job's last line exit=<n> (the job run as "
        "`<command> > <log> 2>&1; echo \"exit=$?\" >> <log>`), then print its summary and return n. Else 124 with a "
        "'still running' line: call wait again, never start the job again. 2 with a 'wait: ' line: no log, or one "
        "it cannot read. --verified: 0 when the newest verify passed at HEAD with a clean tree under 2 hours ago "
        "(publish reuses it).",
    )
    p.add_argument(
        "log", nargs="?", help="the job's log: its output, then the line exit=<n> (docs/AGENT_WORKFLOW.md §11)"
    )
    p.add_argument(
        "--verified",
        action="store_true",
        help="no log: 0 when the newest verify passed at HEAD with a clean tree under 2 hours ago (publish reuses "
        "it instead of verifying again)",
    )
    p.add_argument("--max", type=int, default=180, metavar="S", help="seconds to wait, 1 to 180 (default 180)")
    p.add_argument(
        "--verbose",
        action="store_true",
        help="print the job's whole summary (default: at most about 1.5 KB when it passed, 4 KB when it failed, "
        "with the failing lines)",
    )
    p = sub.add_parser(
        "bots",
        help="bot scenarios through the network layers and the information-leak test",
        description="Bot scenarios (content/scenarios/, tests/fixtures/scenarios/) through the host and client "
        "sessions, and the information-leak test. --instances N (N > 1): one scenario over ENet, a process per bot (over WebRTC "
        "with --transport webrtc). --chaos: the chaos bots, a hostile and a malformed peer against the host (no "
        "--seed: a random one, printed; --enet or --transport webrtc: over the network).",
    )
    p.add_argument(
        "scenarios",
        nargs="*",
        help="scenario file names in content/scenarios/ or tests/fixtures/scenarios/ (default: every one)",
    )
    p.add_argument(
        "--instances", type=int, default=1, help="over the network, one process per bot: one scenario of N bots"
    )
    p.add_argument(
        "--transport",
        choices=("enet", "webrtc"),
        help="the network of --instances or --chaos: enet (the default of --instances) or webrtc (M6-6)",
    )
    p.add_argument(
        "--seconds",
        type=int,
        help="hard timeout of the run (default 300 in one process, 180 over the network; --chaos: 150 per seed, "
        "120 per seed over the network)",
    )
    p.add_argument("--chaos", action="store_true", help="the chaos bots: a hostile and a malformed peer against the host")
    p.add_argument("--seed", type=int, help="--chaos: the first seed (default: random, printed)")
    p.add_argument("--runs", type=int, default=1, help="--chaos: seeds to run, from --seed up (default 1)")
    p.add_argument("--long", action="store_true", help="--chaos: the match in which the hostile also dies")
    p.add_argument("--enet", action="store_true", help="--chaos: over ENet on 127.0.0.1 (the invariants only)")

    from .mutants import HELP as MUTANTS_HELP, TEST_SECONDS

    p = sub.add_parser(
        "mutants",
        help="plant each fault of a spec in a scratch worktree of HEAD and run its tests there",
        description="Plant each fault of the spec in a scratch worktree of HEAD and run its tests there.\n"
        "Exit 2: tell the human (exit codes below).",
        epilog=MUTANTS_HELP,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    p.add_argument("spec", help="the JSON spec of the mutants (format below)")
    p.add_argument(
        "--seconds",
        type=int,
        default=TEST_SECONDS,
        help=f"hard timeout of each test run; a longer one is an error (default {TEST_SECONDS})",
    )

    p = sub.add_parser(
        "playcheck",
        help="scripted game windows off-screen (and bots) with screenshots at named steps; never on CI",
        description="The game in off-screen windows (bots for the rest of the players) running a scenario's scripted "
        "steps, with PNGs at its named steps. Desktop only: CI and verify never run it; an agent may.",
    )
    p.add_argument("scenarios", nargs="*", help="scenario names in tools/playcheck/scenarios/ (default: every one)")
    p.add_argument("--seconds", type=int, help="hard timeout of each scenario's run (default: its `run` header, else 300); overrides `run`")

    p = sub.add_parser(
        "perf",
        help="the host's cost with 10 bots: tick time, snapshot sizes, bytes per peer (not verify)",
        description="The host's cost in a match of bots (10 by default): tick time, snapshot sizes and bytes per "
        "peer, compared with the baseline or the last run. Not part of verify.",
    )
    p.add_argument("--bots", type=int, default=10, help="bots in the match, 2 to 10 (default 10)")
    p.add_argument("--seconds", type=int, default=60, help="the round's length, 20 to 600 (default 60)")
    p.add_argument("--enet", action="store_true", help="real sockets on 127.0.0.1 and the real clock (default loopback)")
    p.add_argument("--baseline", help="report to compare with (default tools/out/perf/baseline.json, else the last)")

    p = sub.add_parser(
        "load",
        help="bounded busy loops to test under load, in a verify slot (waits like verify; none free in time: exit 1)",
        description="Busy loops (2 per logical CPU, 600 s by default) in a verify slot, to test something under load. "
        "It takes the slot like verify (the same wait); no slot free in time: exit 1. Start it in the background, "
        "take your steps after its 'load: running' line, and let the load end (or wait for it with wait <log>).",
    )
    p.add_argument("--loops", type=int, help="busy processes, 1 to 256 (default 2 per logical CPU)")
    p.add_argument("--seconds", type=float, default=600.0, help="how long they run, up to 1140 (default 600)")

    p = sub.add_parser(
        "unattended",
        help="the guard's 'nobody is watching' sign: asks become denials until its end time (--until | --hours | "
        "--off | --status)",
        description="A manager's sign, set before a night and cleared when the engineer is back (docs/AGENT_WORKFLOW.md "
        "§8.2.11, #750). While it is in force for this session (CLAUDE_CODE_SESSION_ID) and its workflow agents, the "
        "guard answers deny, with the reason it would have asked with and the line 'unattended: put this command in "
        "the For-you block for the engineer', where it would ask: a permission card holds every notification of the "
        "session until a human clicks it (#731). Nothing that asks today is allowed, deny rules are unchanged, and "
        "without the sign nothing changes. --until HH:MM (the next such local time) or an ISO time, or --hours N, "
        "at most 16 h ahead; --off clears this session's sign (--all: every sign); --status lists the signs. The sign "
        "is a file per session in tools/out/unattended/ of the main checkout and fails closed: another session's, "
        "an unreadable, malformed or expired one counts for nothing, so a human's own session never counts.",
    )
    what = p.add_mutually_exclusive_group(required=True)
    what.add_argument("--until", metavar="TIME", help="HH:MM (the next such local time) or an ISO 8601 time")
    what.add_argument("--hours", type=float, metavar="N", help="from now for N hours (more than 0, at most 16)")
    what.add_argument("--off", action="store_true", help="clear this session's sign")
    what.add_argument("--status", action="store_true", help="list the signs and whether they are in force")
    p.add_argument("--all", action="store_true", help="with --off: clear every session's sign")

    p = sub.add_parser(
        "gaming",
        help="gaming mode: while the engineer plays on this PC, every window run refuses with exit 3 (--on | --off | "
        "--status)",
        description="Gaming mode (#1505): the engineer's switch for when he plays on this PC. --on writes a "
        "machine-local file outside every checkout (%LOCALAPPDATA%\\prime-game\\gaming-mode.json; every worktree "
        "reads it); while it is there, shot, playcheck, run without --headless, and host and join with windows refuse "
        "with exit code 3 and the line 'gaming mode: window runs wait; `gaming --off` when the PC is free', before they "
        "start anything. Headless commands (verify, check, test, lint, bots, perf, run --headless) run as before. "
        "--off removes the file; --status says whether it is on. Even with it off, an off-screen window run never "
        "keeps the foreground (docs/AGENT_WORKFLOW.md §11.4).",
    )
    what = p.add_mutually_exclusive_group(required=True)
    what.add_argument("--on", action="store_true", help="hold every window run on this PC (exit 3) until --off")
    what.add_argument("--off", action="store_true", help="let window runs go ahead again")
    what.add_argument("--status", action="store_true", help="say whether gaming mode is on, and its file")

    p = sub.add_parser(
        "slots",
        help="who holds and waits for the verify slots (--status); one slot for a while (--quiet <hours> | off)",
        description="The machine-wide verify slots, shared by every checkout of this PC (docs/AGENT_WORKFLOW.md §11). "
        "--status prints the quiet window, the holders (worktree, branch, pid, since), STALE if the machine slept "
        "since it took its slot, the runs waiting for a slot, "
        "the runs going on without one, and the last hour's verify runs that ran without a slot (over the limit), "
        "from the slots folder and the verify history; its last line says whether a run waits or runs over the "
        "limit (a manager launches nothing while one does). --quiet <hours> (more than 0, at most 24) starts a quiet window for the engineer's "
        "own use of the PC: until its end time every new verify and load run takes one slot, and its slot line names "
        "the window; a run already in a slot finishes there, and a run already waiting joins the window. --quiet off ends it. An expired, unreadable or "
        "malformed quiet file is ignored with a warning, and a run still waits at most 600 s.",
    )
    what = p.add_mutually_exclusive_group(required=True)
    what.add_argument(
        "--status", action="store_true", help="print the holders, the waiters and the runs without a slot"
    )
    what.add_argument(
        "--quiet", metavar="HOURS|off", help="one slot for HOURS (more than 0, at most 24) from now; off ends it"
    )

    p = sub.add_parser(
        "board",
        help="the GitHub project board",
        description="The GitHub project board. board move <issue> in-progress (or in-review) puts an open issue on "
        "the board in that column.",
    )
    board_sub = p.add_subparsers(dest="board_command", required=True, metavar="board_command")
    p = board_sub.add_parser(
        "move",
        help="put an issue on the board in a column (agents use only these two)",
        description="Put an open issue on the project board in that column (agents use only these two).",
    )
    p.add_argument("issue", type=int, help="issue number")
    p.add_argument("column", choices=["in-progress", "in-review"])

    p = sub.add_parser(
        "publish",
        help="fetch, rebase the task branch on its base, verify (unless an identical tree was just verified green), "
        "push with a lease",
        description="Fetch, rebase the task branch on its PR's base (else start --base, else main), run verify, "
        "push the branch with a lease. The only way a rebased branch goes up. The verify is skipped, and publish says "
        "so, when an identical tree was just verified green: the newest verify passed at the same head, tree and "
        "runner, with a clean tree then and now, under 2 hours ago (wait --verified tells in advance). A branch that "
        "changes art or a suite of the nightly lfs job also runs those suites on the real LFS content, and the merge "
        "gate asks for the result (#1809).",
    )
    p.add_argument("--base", help="branch to rebase on (default: the open PR's base, else start --base, else main)")
    p.add_argument(
        "--art-tests",
        action="store_true",
        help="only the art tests of a commit origin already has, and their result on it: no rebase, verify or push "
        "(a release branch's head, or one merge-train pushed; #1809)",
    )
    p.add_argument(
        "--verbose",
        action="store_true",
        help="print its verify's whole output (default: verify's red steps' failure lines and its summary; the whole "
        "output is in tools/out/logs/verify-output.log)",
    )

    # Merge safety (#181): checks across open PRs, and a manager's merge into a release branch or, gated, main (#300).
    p = sub.add_parser(
        "merge-check",
        help="open PRs onto their base and pairwise: textual conflicts, symbol overlaps",
        description="Open PRs onto their base and pairwise: textual conflicts and symbol overlaps; exit 1 on either. "
        "--trial: the PRs merged in order onto the base in a scratch worktree, then verify.",
    )
    p.add_argument("prs", nargs="*", type=int, help="PR numbers (default: every open PR, grouped by base)")
    p.add_argument(
        "--base",
        help="only the PRs into this base (and their pairs across bases where both change shared files); with "
        "--trial, the base to merge onto",
    )
    p.add_argument(
        "--trial", action="store_true", help="merge the PRs in order onto the base in a scratch worktree, then verify"
    )
    p.add_argument(
        "--verbose",
        action="store_true",
        help="print every row and progress line (default: the rows that flag something, a count of the clean ones "
        "and the verdict; the whole output is in tools/out/logs/merge-check-<PRs>-output.log)",
    )
    p = sub.add_parser(
        "merge",
        help="merge a PR into release/<x> or main through GitHub when its gate passes (CI green on an up-to-date head), "
        "or main into release/<x> (--sync-main, push by hash); no local verify",
        description="The director's merge, on the engineer's word (docs/AGENT_WORKFLOW.md §10). --base release/<x>: the PR merged "
        "through GitHub when CI is green on a head that contains the branch; with --sync-main, origin/main merged "
        "into it and pushed by hash. --base main: the PR merged through GitHub when its gate passes. No local verify: "
        "CI tests the merged tree (it runs on pushes to release/**). --repo art --base main: a PR of the art repo "
        "merged through GitHub with a merge commit when its gate passes (its checks as its workflows and branch "
        "protection require, an up-to-date head or no overlap, no safety file, nothing open under 'Needs the "
        "engineer'); its log is tools/out/logs/merge-art-<pr>-output.log.",
    )
    p.add_argument("pr", nargs="?", type=int, help="the PR to merge")
    p.add_argument("--base", required=True, help="release/<x>, or main (a PR through the gate, #300)")
    p.add_argument("--sync-main", action="store_true", help="merge origin/main into the base instead of a PR")
    p.add_argument(
        "--repo",
        choices=("game", "art"),
        default="game",
        help="art: a PR of xperiaroco2/prime-game-art into its main (--base main) through its gate, read from GitHub "
        "(default game: this repository)",
    )
    p.add_argument("--dry-run", action="store_true", help="print the gate's verdict and merge nothing")
    p.add_argument(
        "--verbose",
        action="store_true",
        help="print the progress lines too (default: the gate's notes, refusals and verdict, the wave: line, then the "
        "log's path: tools/out/logs/merge-<pr>-output.log, an art PR's merge-art-<pr>-output.log, all of the output)",
    )
    p = sub.add_parser(
        "merge-train",
        help="merge PRs into main one by one: publish each in its worktree (a red verify retried once), wait for its "
        "CI, then merge's gate; a PR that fails is skipped with the reason (a background job: poll it with wait)",
        description="A manager's merge of PRs into main one by one, in the order given: publish in each one's "
        "worktree (a red verify retried once), its CI, then merge's gate; a PR that fails is skipped with the reason "
        "and the train goes on. A background job: run it into a log and poll it with wait.",
    )
    p.add_argument("prs", nargs="+", type=int, help="the PRs to merge, in this order")
    p.add_argument("--base", required=True, help="main (the only base it merges into)")
    p.add_argument("--dry-run", action="store_true", help="print the plan and each gate's verdict now; merge nothing")
    p.add_argument(
        "--recent",
        type=int,
        default=10,
        metavar="M",
        help="a worktree whose last commit is younger than M minutes counts as held by a live run (0: off; default 10)",
    )

    p = sub.add_parser(
        "start",
        help="put the checkout on the task branch of an issue; assign it; board In progress",
        description="Put the task branch <area>/<n>-<slug> of issue n, from main or --base P (the branch of a "
        "parent's open PR), in the checkout (the engineer: in its worktree .claude/worktrees/<n>); assign the issue "
        "and move it to In progress on the board (skill start-task).",
    )
    p.add_argument("issue", type=int, help="issue number")
    p.add_argument("--area", help="branch prefix when the issue has no single area label")
    p.add_argument(
        "--base", help="branch from origin/<base>, a parent with an open PR (default main); publish and the PR use it"
    )
    dirty = p.add_mutually_exclusive_group()
    dirty.add_argument("--include", action="store_true", help="carry uncommitted changes onto the task branch")
    dirty.add_argument("--stash", action="store_true", help="stash uncommitted changes first (never discarded)")
    where = p.add_mutually_exclusive_group()
    where.add_argument("--worktree", action="store_true", help="use .claude/worktrees/<n>: the engineer's default")
    where.add_argument("--here", action="store_true", help="work in this checkout, not a worktree (the exception for the engineer)")
    p.add_argument("--dry-run", action="store_true", help="say what would happen; only a git fetch runs")

    p = sub.add_parser(
        "worktree-done",
        help="remove .claude/worktrees/<n> after its branch was merged",
        description="Remove a task's worktree .claude/worktrees/<n> after its branch was merged (with --pushed, a "
        "pushed spike's).",
    )
    p.add_argument("issue", type=int, help="issue number")
    p.add_argument(
        "--pushed", action="store_true", help="also when the branch is not merged but origin has all its commits"
    )

    p = sub.add_parser(
        "normalize",
        help="re-save .tscn/.tres files in headless editor context",
        description="Re-save .tscn/.tres files as the editor would (headless editor context).",
    )
    p.add_argument("files", nargs="+", help="repo-relative or res:// paths")

    p = sub.add_parser(
        "colliders",
        help="move the art GLBs' hint colliders into text scenes and shapes under levels/kit/ (outside LFS)",
        description="Write each GLB's hint colliders (-colonly, -convcolonly, -col, -convcol) under assets/environment/ "
        "as text: a wrapper scene levels/kit/<pack>/<stem>.tscn (the GLB as the look, a StaticBody3D per collider) and "
        "a .tres shape per body; skip the importer's own bodies in the GLB's .import; point every scene under levels/ "
        "at the wrapper. Needs LFS content (a pointer file is skipped). check runs --check.",
    )
    p.add_argument(
        "--check", action="store_true", help="write nothing: fail on a stale or missing file or a direct GLB instance"
    )

    p = sub.add_parser(
        "shot",
        help="render a scene off-screen in a real window and save a PNG",
        description="An off-screen PNG of a scene: render it in a real window kept off every screen and save it.",
    )
    p.add_argument("scene", help="the .tscn to render (repo-relative or res://)")
    p.add_argument("--out", help="PNG path (default: tools/out/shots/<scene>.png)")
    p.add_argument("--size", default="1280x720", help="window size WxH (default 1280x720)")
    p.add_argument("--frames", type=int, default=10, help="frames to wait before the capture (default 10)")

    p = sub.add_parser(
        "run",
        help="run a scene or script with the pinned Godot; arguments after -- reach the game",
        usage="run <scene.tscn | script.gd> [options] [-- <user args>]",
        description="Run a scene or script with the pinned Godot; arguments after -- reach the game. It fails on a "
        "non-zero exit, a timeout or an ERROR: line. An agent's own checks use --headless.",
    )
    p.add_argument("target", help="a .tscn or a .gd that extends SceneTree (repo-relative or res://)")
    view = p.add_mutually_exclusive_group()
    view.add_argument("--headless", action="store_true", help="no window (GODOT_BIN); CI and agent checks")
    view.add_argument(
        "--offscreen",
        action="store_true",
        help="a real window kept off-screen as shot's (a scene runs under tools/offscreen/offscreen_scene.gd)",
    )
    p.add_argument("--seconds", type=int, default=60, help="hard timeout; kills the process tree (default 60)")
    p.add_argument("--instances", type=int, default=1, help="copies at once, each with its own log (default 1)")
    p.add_argument("--audio", choices=["dummy", "default"], default="dummy", help="audio driver (default dummy)")

    host_join = (
        "--headless: M3's session, printing the roster, the phase and the counters. Where CLAUDECODE is set (an "
        "agent's shell) that is the default: an agent's runs stay headless and never pass --windows. An agent's check: "
        "host --local --seconds S."
    )
    p = sub.add_parser(
        "host",
        help="host the game over ENet (--code: WebRTC with a room code) in a window (--headless: M3's session); "
        "Ctrl+C stops",
        description="Host the game over ENet in a window; --clients N more windows join it (tiled on one PC). --code: "
        "over WebRTC, a room with a code, the host serving its signalling on TCP of the port. "
        f"Ctrl+C or --seconds stops it cleanly. {host_join}",
    )
    p.add_argument("--port", type=int, help="UDP port (default: the game's placeholder port)")
    p.add_argument("--clients", type=int, default=0, help="also start N clients joined on 127.0.0.1 (windows tiled)")
    p.add_argument("--local", action="store_true", help="listen on 127.0.0.1 only (this PC's clients; no firewall)")
    p.add_argument(
        "--code",
        action="store_true",
        help="host a room with a code over WebRTC, the host serving its signalling on TCP of the port",
    )
    p.add_argument("--seconds", type=int, help="stop cleanly after N seconds (default: until Ctrl+C)")
    _view_options(p)

    p = sub.add_parser(
        "join",
        help="join a host over ENet, or a room's code over WebRTC, in a window (--headless: M3's session); "
        "Ctrl+C stops",
        description="Join a host over ENet in a window, or a room's code over WebRTC (--signal: the signalling "
        f"service). Ctrl+C or --seconds stops it cleanly. {host_join}",
    )
    p.add_argument("address", help="the host's address[:port] or a room's code, such as 192.168.0.195 or K7M2QX")
    p.add_argument("--signal", help="with a code: the signalling service, such as ws://192.168.0.195:24600")
    p.add_argument("--port", type=int, help="UDP port (default: the game's placeholder port)")
    p.add_argument("--seconds", type=int, help="stop cleanly after N seconds (default: until Ctrl+C)")
    _view_options(p)

    p = sub.add_parser(
        "section",
        help="a doc's outline (§, title, lines, tokens) or exactly the sections named; a .py, .gd or .js file's "
        "symbols or one symbol; --refs: § references",
        description="Print a doc's outline (§, title, line range, token estimate) or exactly the sections named, "
        "each up to the next heading of the same or a higher level. A doc is a path, ARCHITECTURE, AGENT_WORKFLOW "
        "or part of an ADR's file name. Read a long doc by section instead of whole. A code file (.py, .gd or .js) "
        "gives its top-level symbols (classes, functions, constants and variables; a class's methods one level "
        "down; any other statement over 5 lines as a block) with line ranges, and `section <file> <symbol>` prints "
        "one symbol whole, by name or Class.method (#468): read a big code file by its outline, then the symbol. A "
        "relative path is looked up under the current folder first. lint fails a duplicate § and a § reference "
        "that does not resolve; --refs runs that check and lists each reference with no doc in scope.",
    )
    p.add_argument(
        "doc", nargs="?", help="a path (a doc, or a .py, .gd or .js file), ARCHITECTURE, AGENT_WORKFLOW, or part of an "
        "ADR's file name"
    )
    p.add_argument(
        "sections",
        nargs="*",
        metavar="<section or symbol>",
        help="§ numbers (4.5 or §4.5) or, for unnumbered headings, title words; for a code file, a <symbol>: its "
        "name or Class.method",
    )
    p.add_argument("--refs", action="store_true", help="lint's § check, listing each reference with no doc in scope")

    sub.add_parser(
        "signal",
        help="the signalling Worker's tests under Node (tools/signal/, a verify step)",
        description="Run the signalling Worker's tests (tools/signal/test/) with node --test under the pinned Node. "
        "A step of verify's Python lane.",
    )

    sub.add_parser(
        "credits",
        help="write CREDITS.md from docs/credits/ (check verifies it and LFS coverage)",
        description="Write CREDITS.md from docs/credits/. check fails when it is stale or an LFS asset has no entry.",
    )

    p = sub.add_parser(
        "export",
        help="the Windows release and debug zips of a commit, the release check and the content-hash proof",
        description="Export the Windows release and debug zips of a commit into tools/out/export/, check the release "
        "zip and prove the content hash in an export. Linux only (CI on a pushed v* tag, a cloud session).",
    )
    p.add_argument("--version", help="the name in the zips (default: git describe of the commit; CI: the tag)")
    p.add_argument("--rev", default="HEAD", help="the commit to export, from a clean tree (default HEAD)")

    p = sub.add_parser(
        "sfx-check",
        help="check sound files (WAV, OGG headers) against tools/sfx/categories.json; --page: a listening page",
        description="Check sound files with the Python standard library only (#524). A folder gives its .wav and "
        ".ogg files, at all depths. Each WAV must be PCM 16-bit, mono, at an allowed sample rate, with peak "
        "headroom (no clipping), its RMS loudness and duration within its category's bounds, little leading "
        "silence and no DC offset. The bounds are data: tools/sfx/categories.json, provisional until the "
        "engineer's listening verdicts on the #525 set (assets/audio/sfx-verdicts.json) tune them. A "
        "file's category: --category, else the first category one of whose globs matches its file name, else "
        "its nearest folder named after a category or a glob's word, plural too (steps/ is footstep, backup/ "
        "is none). The standard library cannot decode Vorbis: an OGG gets its identification header (mono or "
        "stereo, #525; its rate) and its length checked and is reported as header-checked only. Writes a JSON "
        "report to tools/out/sfx/<set>.json and exits 1 on a failure, naming the file and the rule (format, "
        "pcm16, mono, sample-rate, category, duration, peak, rms, leading-silence, dc-offset). --page also "
        "writes tools/out/sfx/<set>.html: one self-contained page (the sounds inside it; no server, no external "
        "script or font) with an <audio> per file grouped by category, its numbers, approve or reject and a "
        "note; Export verdicts downloads them as JSON, to save next to the set as sfx-verdicts.json.",
    )
    p.add_argument("paths", nargs="+", metavar="<file or folder>", help="sound files, or folders of them")
    p.add_argument("--page", action="store_true", help="also write the listening page")
    p.add_argument("--category", help="check every file as this category of the table")
    p.add_argument("--out", type=Path, help="the folder for the report and the page (default: tools/out/sfx/)")

    p = sub.add_parser(
        "ui-sync",
        help="pin the UI pack of prime-game-ui at a tag into client/ui/theme/pack/; no tag: verify it offline",
        description="Pin the UI track's pack (xperiaroco2/prime-game-ui, dist/pack/ at a tag ui-<semver>, #288): its "
        "JSON and SVG files land byte for byte in client/ui/theme/pack/ under a .gdignore, and "
        "client/ui/theme/pack.lock.json records the repo, tag, commit and each file's sha256. Every asset of the "
        "pack's assets list (icons, card art) also lands in assets/ui/toy_pack/, which Godot imports, each SVG at "
        "the pack's svg_scale (#520); another binary is listed under deferred. The pack is checked (format, a known "
        "schema, version = the tag, assets' sha256) before anything is written. With no tag, or --check, it "
        "verifies the pinned copy offline; a tag already pinned and intact is not fetched again unless --force. "
        "Then regenerate the theme: run tools/theme/build_theme.gd --headless.",
    )
    p.add_argument("tag", nargs="?", help="the tag to pin, ui-<major>.<minor>.<patch> (none: verify the pinned copy)")
    p.add_argument("--check", action="store_true", help="verify the pinned copy offline (with a tag: and its tag)")
    p.add_argument("--force", action="store_true", help="fetch the tag even when it is already pinned and intact")
    p.add_argument("--source", help="a clone or URL to fetch from instead of GitHub (e.g. the clone beside the main checkout)")

    p = sub.add_parser(
        "agents-check",
        help="Claude Code audit: assert the served model family for subagents and workflows",
        description="Audit Claude Code transcripts to assert that each subagent and workflow agent ran on the model family it asked for. Codex sessions are outside this audit.",
    )
    scope = p.add_mutually_exclusive_group()
    scope.add_argument("--session", help="session id (default: this Claude Code session, else all)")
    scope.add_argument("--all", action="store_true", help="every session of this checkout")

    p = sub.add_parser(
        "metrics",
        help="Claude Code transcripts: time, tokens and API list $ of the task workflows",
        description="Time, tokens and API list $ per task workflow, from this checkout's Claude Code transcripts, with a table "
        "of the subagents' cache re-writes after an idle gap of 5 min or more per run and per agent (by what preceded "
        "the gap: wait, verify/publish/mutants, a shell sleep, other shell, Monitor, Read or another tool, an API "
        "wait; #558), the average and peak context per API call per agent role and the heavy agents (#584), and the "
        "median and p95 of a tool call's time from its start to its output per class of call (#568). A quick-task "
        "run is a kind of its own (#1012: its rows, medians and quality row apart from the issue-task runs'). "
        "CI waits (#1019): per run kind and CI role (publisher, quick agent, fixer, rebase and fix agent) the API "
        "calls that only poll CI (gh pr checks, gh run watch, gh run view without --log), wait on a job (wait) or "
        "sleep, or end a turn right after one; their list $ by input, cache write, cache read and output, share of "
        "the role's $ and % of the week; and a poll agent's estimate: each such call at the same model's prices with "
        "a 16k context (the same input, output and cache write up to 16k, the first call of each wait writing all "
        "16k, the rest a cache read) plus one launch call per wait at the agent's own $, the saving in % of the week "
        "and per 7 days at the window's rate against the 1% bar, and a free poll agent's (the launches alone). "
        "--track: each track's share of the week against its --budget, and without --compact its re-write table. "
        "--run: a run's "
        "spend so far, a line of its re-writes when it has one and a line of each agent's context per API call.",
    )
    p.add_argument(
        "--session",
        nargs="+",
        action="extend",
        default=[],
        metavar="ID[=LABEL]",
        help="only these sessions (an id or its prefix; =LABEL names its rows, default the first 8 characters)",
    )
    p.add_argument("--since", help="ISO 8601 time: only runs that started at or after it (a wave's start)")
    p.add_argument("--until", help="ISO 8601 time: only runs whose last line is before it (default now)")
    p.add_argument(
        "--ci", type=int, default=0, metavar="N", help="also CI from gh: the jobs and steps of the last N green runs"
    )
    p.add_argument("--out", help="folder for metrics.md and metrics.json (default tools/out/metrics)")
    p.add_argument(
        "--compact",
        action="store_true",
        help="print only the summary of at most eleven lines (wave comments); its first line ends with the context "
        "per API call per role and the heavy agents, its total line ends with the re-write table's count and $, and "
        "its %% of the week line with the CI waits and a poll agent's saving (#1019)",
    )
    p.add_argument("--no-gh", action="store_true", help="skip GitHub: the quality scorecard's CI, PR signals unknown")
    p.add_argument(
        "--verbose",
        action="store_true",
        help="--compact: print each summary line whole (default: cut at 400 characters; metrics.md has them whole)",
    )
    p.add_argument(
        "--adr-reads",
        action="store_true",
        help="also a table of the ADR reads by file: whole-file, section and small reads, tokens, list $, the top 10 "
        "by $ and the agent types that read each (#793); and one of docs/ARCHITECTURE.md's reads by agent type, with "
        "the repeats of lines the same agent had read already (#834)",
    )
    p.add_argument(
        "--track",
        nargs="+",
        action="extend",
        default=[],
        metavar="NAME",
        help="each track's %% of the week since --since (the reset), over the main checkout's, -ui's, -art's and "
        "-design's sessions (those three by their transcript folders' names, in any folder; the last line names "
        "the checkouts read, or one not on this machine); a session's track: --session ID=TRACK, else its kickoff's "
        "'Track: <name>' line, else its checkout's (-ui: ui, -art: art, -design: design), else untracked; "
        "'all' names every track found",
    )
    p.add_argument(
        "--budget",
        nargs="+",
        action="extend",
        type=float,
        default=[],
        metavar="PCT",
        help="with --track: each named track's budget in %% of the week, in their order, and its plan to date "
        "(budget x days since --since / 7)",
    )
    p.add_argument(
        "--run",
        nargs="+",
        action="extend",
        default=[],
        metavar="ID",
        help="alone: each workflow run named (wf_45e2297a-4a6, or its start) so far, in flight or finished: its agents, "
        "who works now, its %% of the week and its list $ by phase, over the track checkouts found on this machine "
        "(the check after a large workflow launch's first phase)",
    )

    p = sub.add_parser(
        "wave",
        help="a Claude Code manager's runs and handover args from its transcript and the journals (a wave comment's body; "
        "posts nothing)",
        description="A Claude Code manager's finished and running runs and handover args, from its transcript and the journals: "
        "--since T writes the whole wave comment's body (runs, PRs, merge-check, cost, housekeeping, handover args; "
        "--base B: whose merges, open PRs and merge-check; it posts nothing; its last line is the handover verdict, "
        "'handover due: <why>' or 'handover not due', after an Instructions line when there is one: merged instruction changes and their diff, the "
        "main checkout behind origin/main, or a failed read, #930); --args N prints issue N's latest launch args as JSON; "
        "--stalled flags the other sessions on this machine with a run finished or a notification queued over "
        "--minutes ago and no turn after it (#731; exit 3 when one is flagged); --in-flight lists the other sessions "
        "on this machine with a workflow run, background agent or background command of their own still running "
        "(#1355; exit 0 either way).",
    )
    what = p.add_mutually_exclusive_group(required=True)
    what.add_argument("--since", help="ISO 8601 time: write the wave comment's body, with the runs finished since it")
    what.add_argument("--args", type=int, metavar="N", help="print the args of issue N's latest launch as JSON")
    what.add_argument(
        "--stalled",
        action="store_true",
        help="flag the other sessions that took no turn since a run of theirs finished or a notification queued "
        "(a pending permission card holds every notification, #731); read-only, exit 3 when one is flagged",
    )
    what.add_argument(
        "--in-flight",
        action="store_true",
        help="list the other sessions with a workflow run, background agent or background command of their own still "
        "running, across the four checkouts, with their Desktop id, title, cwd and transcript id (#1355); read-only, "
        "exit 0 either way",
    )
    p.add_argument("--minutes", type=float, metavar="M", help="--stalled: how old, in minutes (default 30)")
    p.add_argument("--session", help="the manager session's id or its prefix (default: this Claude Code session)")
    p.add_argument("--workflow", metavar="NAME", help="--args: only launches of this workflow (issue-task, pr-rebase)")
    p.add_argument(
        "--out", help="the body's file (default tools/out/wave/wave-<session8>.md); with --args, also the JSON's"
    )
    p.add_argument("--base", metavar="B", help="--since: whose merges, open PRs and merge-check to report (default main)")
    p.add_argument("--plan", type=int, metavar="N", help="--since: the plan issue, named in the header")
    p.add_argument("--title", metavar="T", help="--since: the body's title (default 'Wave report since <T>')")
    p.add_argument("--notes", metavar="FILE", help="--since: the manager's own text, placed under the title")
    p.add_argument("--stage-since", metavar="T", help="--since: add the stage's total API list $ and %% of the week")
    p.add_argument(
        "--no-merge-check", dest="merge_check", action="store_false", help="--since: skip merge-check (no git fetch)"
    )

    p = sub.add_parser(
        "inbox",
        help="the GitHub half of the director's digest across the game, UI, art and design repos (read-only)",
        description="The GitHub half of the director's digest (#485, #1364), across the game, UI, art and design repos in "
        "one call: "
        "open PRs' unanswered 'Needs the engineer' items, the gate's exceptions (merges only the engineer makes) and "
        "each thread's latest 'For you:' block by the engineer's account since --since. Posts and writes nothing; "
        "exit 1 when a source could not be read (the rest is still printed).",
    )
    p.add_argument(
        "--since", help="ISO 8601 time: comments updated at or after it (default 72 hours ago); PRs: all open ones"
    )
    p.add_argument(
        "--repo", nargs="+", action="extend", default=[], metavar="OWNER/NAME", help="only these repos (default all four)"
    )

    p = sub.add_parser(
        "ui-copy",
        help="import the UI track's copy deck (the en and uk strings) at a ui-<semver> tag, with its lock",
        description="Copy copy/strings.csv of xperiaroco2/prime-game-ui at a release tag into client/i18n/strings.csv, "
        "byte for byte, and write client/i18n/strings.lock.json (repo, tag, commit, sha256). Godot's import turns it "
        "into the translations project.godot lists; commit both files. Reads GitHub through gh, or a local checkout "
        "with --from (#208).",
    )
    p.add_argument("tag", help="the UI release tag, for example ui-0.4.0")
    p.add_argument("--from", dest="source", type=Path, help="a local checkout of prime-game-ui (its tags fetched)")

    p = sub.add_parser(
        "pins", help="print pinned tool versions as JSON", description="Print the pinned tool versions as JSON."
    )
    p.add_argument("--get", choices=sorted(pins.ALL), help="print one value only")

    p = sub.add_parser(
        "permissions",
        help="replay local Claude Code transcripts through the permission rules and the guard",
        description="Replay this machine's Claude Code transcripts through the permission rules and the guard, compared with "
        "--before.",
    )
    p.add_argument("--before", default="origin/main", help="the revision to compare with (default origin/main)")
    p.add_argument("--projects", default="", help="transcript folders glob under ~/.claude/projects")
    p.add_argument("--since", default="", help="only calls from this day on (YYYY-MM-DD)")
    p.add_argument(
        "--mode", choices=["bypass", "acceptEdits", "default"], default="bypass", help="the permission mode to model"
    )
    p.add_argument("--list", action="store_true", help="list each cause that stops a call, with examples")
    p.add_argument("--observed", action="store_true", help="the prompts, denials and blocks the transcripts record")

    p = sub.add_parser("hook", help="Claude Code hooks (run by .claude/hooks/run-hook.sh, input on stdin)")
    p.add_argument("name", choices=["guard", "gd-edit"])
    return parser


def _view_options(p: argparse.ArgumentParser) -> None:
    """`host` and `join`: windows by default, headless in an agent's shell (CLAUDECODE set; the M4 ADR's E20)."""
    view = p.add_mutually_exclusive_group()
    view.add_argument("--headless", action="store_true", help="M3's headless session, no window; agents' checks")
    view.add_argument("--windows", action="store_true", help="windows where CLAUDECODE is set; agents never pass it")


def split_user_args(argv: list[str]) -> tuple[list[str], list[str]]:
    """`run … -- <args>`: everything after the first -- goes to the game untouched, never to argparse."""
    if argv[:1] == ["run"] and "--" in argv:
        cut = argv.index("--")
        return argv[:cut], argv[cut + 1 :]
    return argv, []


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        reconfigure = getattr(stream, "reconfigure", None)
        if reconfigure:
            reconfigure(encoding="utf-8", errors="replace")
    argv, user_args = split_user_args(sys.argv[1:] if argv is None else argv)
    args = build_parser().parse_args(argv)
    try:
        if args.command == "doctor":
            from . import doctor

            return doctor.main(quick=args.quick)
        if args.command == "lint":
            from . import lint

            return lint.main(fix=args.fix, files=args.files or None, verbose=args.verbose, changed=args.changed)
        if args.command == "check":
            from . import check

            if args.lfs_content and args.files:
                raise Failure("--lfs-content checks every LFS file; drop the paths")
            return check.main(files=args.files or None, lfs_content=args.lfs_content, verbose=args.verbose)
        if args.command == "test":
            from . import gdunit

            fixed = {"fixed_fps": args.fixed_fps} if args.fixed_fps is not None else {}
            shards = {"shards": args.shards} if args.shards is not None else {}
            if args.repeat is not None:
                return gdunit.repeat(args.repeat, paths=args.paths or None, **shards, **fixed)
            return gdunit.main(paths=args.paths or None, **shards, **fixed)
        if args.command == "verify":
            from . import verify

            if args.changed and args.full:
                raise Failure("verify --full lints every file, as CI does: drop --changed (or --full)")
            changed = {"changed": True} if args.changed else {}  # a plain call stays as it was
            verbose = args.verbose or common.IS_CI
            return verify.main(full=args.full, fail_fast=args.fail_fast, verbose=verbose, part=args.part, **changed)
        if args.command == "selftest":
            from . import verify

            return verify.selftest(args.group)
        if args.command == "ctx":
            from . import ctx

            return ctx.main(at=args.at, hard=args.hard, transcript=args.transcript)
        if args.command == "wait":
            from . import wait

            if args.verified == (args.log is not None):
                print("wait: give a log, or --verified alone", flush=True)
                return wait.MISSING  # never 1, which reads like a red job
            return wait.verified() if args.verified else wait.main(args.log, max_seconds=args.max, verbose=args.verbose)
        if args.command == "bots":
            from . import bots

            if args.chaos:
                if args.scenarios or args.instances != 1:
                    raise Failure("--chaos plays its own match: no scenario names and no --instances")
                return bots.chaos(
                    args.seed,
                    args.runs,
                    long=args.long,
                    enet=args.enet,
                    seconds=args.seconds,
                    transport=args.transport,
                )
            if args.seed is not None or args.runs != 1 or args.long or args.enet:
                raise Failure("--seed, --runs, --long and --enet need --chaos")
            return bots.main(
                args.scenarios, instances=args.instances, seconds=args.seconds, transport=args.transport or "enet"
            )
        if args.command == "mutants":
            from . import mutants

            return mutants.main(args.spec, seconds=args.seconds)
        if args.command == "playcheck":
            from . import playcheck

            return playcheck.main(args.scenarios, seconds=args.seconds)
        if args.command == "perf":
            from . import perf

            return perf.main(bots=args.bots, seconds=args.seconds, enet=args.enet, baseline=args.baseline)
        if args.command == "load":
            from . import load

            return load.main(args.loops, args.seconds)
        if args.command == "gaming":
            from . import gaming

            return gaming.main(on=args.on, off=args.off, status=args.status)
        if args.command == "unattended":
            from . import unattended

            if args.all and not args.off:
                raise Failure("--all goes with --off")
            return unattended.main(args.until, args.hours, args.off, args.all, args.status)
        if args.command == "slots":
            from . import slots

            if args.status:
                return slots.status()
            return slots.quiet_command(args.quiet, me=slots.this_checkout())
        if args.command == "board":
            from . import board

            return board.move(args.issue, args.column)
        if args.command == "publish":
            from . import publish

            if args.art_tests:
                return publish.art_tests(base=args.base)
            return publish.main(base=args.base, verbose=args.verbose)
        if args.command == "merge-check":
            from . import merge

            return merge.check_command(args.prs, base=args.base, trial=args.trial, verbose=args.verbose)
        if args.command == "merge":
            from . import merge

            return merge.merge_command(
                args.pr,
                base=args.base,
                sync_main=args.sync_main,
                dry_run=args.dry_run,
                verbose=args.verbose,
                repo=args.repo,
            )
        if args.command == "merge-train":
            from . import train

            return train.main(args.prs, base=args.base, dry_run=args.dry_run, recent_minutes=args.recent)
        if args.command == "start":
            from . import start

            return start.main(
                args.issue,
                area=args.area,
                stash=args.stash,
                include=args.include,
                worktree=args.worktree,
                here=args.here,
                dry_run=args.dry_run,
                base=args.base,
            )
        if args.command == "worktree-done":
            from . import start

            return start.worktree_done(args.issue, pushed=args.pushed)
        if args.command == "normalize":
            from . import normalize

            return normalize.main(args.files)
        if args.command == "colliders":
            from . import colliders

            return colliders.main(check_only=args.check)
        if args.command == "shot":
            from . import shot

            return shot.main(args.scene, out=args.out, size=args.size, frames=args.frames)
        if args.command == "run":
            from . import launch

            return launch.main(
                args.target,
                headless=args.headless,
                offscreen=args.offscreen,
                seconds=args.seconds,
                instances=args.instances,
                audio=args.audio,
                user_args=user_args,
            )
        if args.command == "host":
            from . import hostjoin

            return hostjoin.host(
                port=args.port,
                clients=args.clients,
                local=args.local,
                seconds=args.seconds,
                headless=args.headless,
                windows=args.windows,
                code=args.code,
            )
        if args.command == "join":
            from . import hostjoin

            return hostjoin.join(
                args.address,
                port=args.port,
                seconds=args.seconds,
                headless=args.headless,
                windows=args.windows,
                signal=args.signal,
            )
        if args.command == "section":
            from . import refs, section

            if args.refs == bool(args.doc):
                print("section: give a doc (and sections), or --refs alone", flush=True)
                return 2
            return refs.main() if args.refs else section.main(args.doc, args.sections)
        if args.command == "signal":
            from . import signalling

            return signalling.main()
        if args.command == "credits":
            from . import credits

            return credits.main()
        if args.command == "export":
            from . import export

            return export.main(version=args.version, rev=args.rev)
        if args.command == "sfx-check":
            from . import sfx

            return sfx.main(args.paths, page=args.page, category=args.category, out=args.out)
        if args.command == "ui-sync":
            from . import ui_sync

            return ui_sync.main(args.tag, source=args.source, check=args.check, force=args.force)
        if args.command == "agents-check":
            from . import agents_check

            return agents_check.main(session=args.session, all_sessions=args.all)
        if args.command == "metrics":
            from . import metrics, transcript_cache

            with transcript_cache.enabled(transcript_cache.shared_store()):
                return metrics.main(
                    args.session, since=args.since, until=args.until, ci=args.ci, out=args.out,
                    compact=args.compact, no_gh=args.no_gh, track=args.track, budget=args.budget, run_ids=args.run,
                    verbose=args.verbose, adr_reads=args.adr_reads,
                )
        if args.command == "wave":
            from . import transcript_cache, wave

            if args.stalled:
                from . import wave_stall

                given = [flag for flag, value in (("--session", args.session), ("--workflow", args.workflow),
                         ("--out", args.out), ("--base", args.base), ("--plan", args.plan), ("--title", args.title),
                         ("--notes", args.notes), ("--stage-since", args.stage_since)) if value is not None]  # fmt: skip
                if given or not args.merge_check:
                    raise Failure(f"wave: {', '.join(given) or '--no-merge-check'} does not go with --stalled")
                with transcript_cache.enabled(transcript_cache.shared_store()):
                    return wave_stall.main(
                        minutes=wave_stall.STALL_MINUTES if args.minutes is None else args.minutes
                    )
            if args.in_flight:
                from . import wave_flight

                given = [flag for flag, value in (("--session", args.session), ("--workflow", args.workflow),
                         ("--out", args.out), ("--base", args.base), ("--plan", args.plan), ("--title", args.title),
                         ("--notes", args.notes), ("--stage-since", args.stage_since), ("--minutes", args.minutes))
                         if value is not None]  # fmt: skip
                if given or not args.merge_check:
                    raise Failure(f"wave: {', '.join(given) or '--no-merge-check'} does not go with --in-flight")
                with transcript_cache.enabled(transcript_cache.shared_store()):
                    return wave_flight.main()
            if args.minutes is not None:
                raise Failure("wave: --minutes goes with --stalled")
            with transcript_cache.enabled(transcript_cache.shared_store()):
                return wave.main(
                    session=args.session, since=args.since, args_issue=args.args, out=args.out,
                    workflow=args.workflow, base=args.base, plan=args.plan, title=args.title, notes=args.notes,
                    stage_since=args.stage_since, merge_check=args.merge_check,
                )  # fmt: skip
        if args.command == "inbox":
            from . import inbox

            return inbox.main(since=args.since, repos=args.repo)
        if args.command == "ui-copy":
            from . import ui_copy

            return ui_copy.main(args.tag, source=args.source)
        if args.command == "pins":
            print(pins.ALL[args.get] if args.get else json.dumps(pins.ALL, indent=2))
            return 0
        if args.command == "permissions":
            from . import permissions

            extra = ["--list"] * args.list + ["--observed"] * args.observed
            forwarded = ["--before", args.before, "--projects", args.projects, "--since", args.since]
            return permissions.main(forwarded + ["--mode", args.mode] + extra)
        if args.command == "hook":
            from . import hooks

            return hooks.main(args.name)
    except GamingMode as exc:
        bad(str(exc))
        return GAMING_EXIT
    except Failure as exc:
        bad(str(exc))
        return 1
    except KeyboardInterrupt:
        return 130
    return 2
