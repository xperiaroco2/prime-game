"""The art tests before a merge (#1809): a branch that changes art of the nightly `lfs` job runs that job's suites here.

PR CI checks out without LFS content (the LFS ADR), so the suites that need it print "skip" and pass there, and only the
nightly `lfs` job runs them for real. An art package once left such a test stale: it merged on green CI and the job was
red for a month. So when a branch changes a file under the job's LFS_INCLUDE, or one of its LFS_SUITES:

- `publish` refuses while any file of LFS_INCLUDE is an LFS pointer or a listed suite is missing (before its verify),
  runs LFS_SUITES on the real content after it (in real time, as the job does, but in at most SHARDS processes) and
  pushes nothing on red. Once pushed, it records the result as the commit status CONTEXT on that head.
- the merge gate (merge.py, into `main` or a release branch) refuses such a head without that status: a success, the
  newest of its context, by the engineer's account. It is no CI: merge.checks leaves it out, or a PR whose CI has not
  reported yet would look green by it alone.

The lists have one source, the job's `env` in nightly.yml, read as text (the runner has no YAML parser) from the
commits. The head's and the fork's lists count together, for what needs a run and for the suites that run, so a branch
cannot take its own file or suite off the list; a change of the lists needs a run too. Lists that cannot be read are a
Failure, never an empty list. A branch that changes none of this runs nothing and asks GitHub nothing.

`publish --art-tests` does only this part, for a pushed commit publish cannot push itself: a release branch's head, or
a head merge-train pushed. It changes nothing but the commit status.
"""

from __future__ import annotations

import json
import re
from collections.abc import Callable, Iterable
from dataclasses import dataclass
from pathlib import Path

from . import common, gdunit, lfs
from .common import Failure, Result, ok

WORKFLOW = ".github/workflows/nightly.yml"
JOB = "lfs"
# The commit status on a pushed head.
CONTEXT = "lfs-suites"
# The nine suites took 74 s in three processes on the engineer's PC (#1809).
SHARDS = 3
GLOB_CHARS = re.compile(r"[*?\[\]!\\{}]")

class RedSuites(Failure):
    """The suites ran and failed, or crashed (not: they timed out or did not start)."""


Runner = Callable[..., Result]  # git(*args) or gh(*args), in the caller's checkout


@dataclass(frozen=True)
class Lists:
    include: tuple[str, ...]  # LFS_INCLUDE: a file, or a folder as `<folder>/**`
    suites: tuple[str, ...]  # LFS_SUITES

    def touched(self, paths: Iterable[str]) -> list[str]:
        """The paths that are under LFS_INCLUDE (a file with its `.import`, which says what the suite loads; a folder,
        with or without `/**`, as git lfs reads it) or are one of LFS_SUITES."""
        roots = [entry.removesuffix("/**") for entry in self.include]
        files = {*roots, *(f"{root}.import" for root in roots), *self.suites}
        folders = tuple(f"{root}/" for root in roots)
        return [path for path in paths if path in files or path.startswith(folders)]


def read_lists(text: str) -> Lists:
    """LFS_INCLUDE and LFS_SUITES of the `lfs` job in nightly.yml's text."""
    job = re.search(rf"(?m)^  {JOB}:[ \t]*\n((?:(?:   .*|[ \t]*|[ \t]*#.*)(?:\n|\Z))*)", text.replace("\r\n", "\n"))
    found = []
    for name in ("LFS_INCLUDE", "LFS_SUITES"):
        values = re.findall(rf"(?m)^      {name}:[ \t]*(.*?)[ \t]*$", job.group(1)) if job else []
        # One plain value on the key's own line: a quoted, block or empty one is not what this reads.
        if len(values) != 1 or not re.match(r"[\w.]", values[0]) or " #" in values[0]:
            raise Failure(f"cannot read {name} of the job `{JOB}` in {WORKFLOW} (one plain line in the job's env)")
        found.append(values[0])
    include, suites = tuple(p.strip() for p in found[0].split(",")), tuple(found[1].split())
    odd = [p for p in include if not p or p.endswith("/") or GLOB_CHARS.search(p.removesuffix("/**"))]
    if odd:
        raise Failure(f"LFS_INCLUDE in {WORKFLOW} has {odd[0]!r}: only a file or a folder as `<folder>/**` is read here")
    return Lists(include, suites)


def lists_at(git: Runner, commit: str) -> Lists:
    res = git("show", f"{commit}:{WORKFLOW}")
    if res.rc != 0 or res.timed_out:
        raise Failure(f"cannot read {WORKFLOW} at {commit[:10]}: which art tests the change needs is unknown")
    return read_lists(res.out)


def touched_at(git: Runner, fork: str, head: str, paths: list[str]) -> list[str]:
    """Those of `paths` (what head changes since fork) that need the suites, by the head's lists or the fork's; the
    workflow itself when the lists differ."""
    now = lists_at(git, head)
    needed = set(now.touched(paths))
    if WORKFLOW in paths:
        before = fork_lists(git, fork)
        if before != now:
            needed |= {WORKFLOW, *(before.touched(paths) if before else [])}
    return [path for path in paths if path in needed]


def fork_lists(git: Runner, fork: str) -> Lists | None:
    """The fork's lists; None when it has no workflow or none that reads (the branch brings the lists)."""
    try:
        return lists_at(git, fork)
    except Failure:
        return None


def needed(git: Runner, fork: str, head: str) -> list[str]:
    """The files head changes since fork that need the suites (empty: nothing to run)."""
    res = git("-c", "core.quotePath=false", "diff", "--name-only", "--no-renames", fork, head, "--")
    if res.rc != 0 or res.timed_out:
        raise Failure(f"git diff {fork[:10]} {head[:10]} failed: {res.out.strip()[-300:]}")
    return touched_at(git, fork, head, [line for line in res.out.splitlines() if line])


def _tracked(git: Runner, entry: str) -> list[str]:
    """The files of one LFS_INCLUDE entry that git tracks in the checkout."""
    res = git("-c", "core.quotePath=false", "ls-files", "--", f":(literal){entry.removesuffix('/**')}")
    return [line for line in res.out.splitlines() if line] if res.rc == 0 else []


def require_content(git: Runner, root: Path, fork: str) -> Lists:
    """HEAD's lists, with the fork's suites that HEAD still has, once every file they name is in the checkout with its
    real content (a suite without it prints "skip" and passes) and nothing untracked lies among them (it could make a
    suite pass that fails on the commit)."""
    lists = lists_at(git, "HEAD")
    before = fork_lists(git, fork)
    if before:  # what the branch took off the lists and still has
        suites = [s for s in before.suites if s not in lists.suites and (root / s).is_file()]
        include = [e for e in before.include if e not in lists.include and _tracked(git, e)]
        lists = Lists((*lists.include, *include), (*lists.suites, *suites))
    missing = [suite for suite in lists.suites if not (root / suite).is_file()]
    if missing:
        raise Failure(f"LFS_SUITES in {WORKFLOW} names {', '.join(missing)}, which is not in this checkout")
    pointers: list[str] = []
    for entry in lists.include:
        files = _tracked(git, entry)
        if not files:
            raise Failure(f"LFS_INCLUDE in {WORKFLOW} names {entry}, but the checkout tracks no such file")
        pointers += [name for name in files if not (root / name).is_file() or lfs.is_pointer(root / name)]
    names = [entry.removesuffix("/**") for entry in lists.include]
    roots = [f":(literal){name}{end}" for name in names for end in ("", ".import")]
    stray = git("-c", "core.quotePath=false", "ls-files", "--others", "--exclude-standard", "--", *roots, "tests")
    if stray.rc != 0:
        raise Failure(f"git could not list the untracked files: {stray.out.strip()[-300:]}")
    if stray.out.strip():
        raise Failure(
            f"untracked files among the art or the tests, which the commit lacks: commit or remove them first: "
            f"{', '.join(stray.out.split(chr(10))[:3])}"
        )
    if pointers:
        shown = ", ".join(pointers[:3]) + (f" and {len(pointers) - 3} more" if len(pointers) > 3 else "")
        raise Failure(
            f"the art tests need the real LFS content, but {shown} is a pointer file here: get it with "
            f'`git lfs pull --include="{",".join(lists.include)}"`, then run this again'
        )
    return lists


def run_suites(lists: Lists) -> None:
    """The suites on this checkout's content; RedSuites when any is red, another Failure when they gave no verdict."""
    if gdunit.main(paths=list(lists.suites), shards=min(SHARDS, gdunit.default_shards())) != 0:
        last = gdunit.take_last_run() or {}
        shards = last.get("shards")
        processes = [p for p in shards if isinstance(p, dict)] if isinstance(shards, list) else []
        unborn = (None, *common.NOT_STARTED_CODES)
        stopped = [bool(p.get("timed_out")) or p.get("rc") in unborn for p in processes if p.get("rc") != 0]
        if stopped and all(stopped) and not last.get("failed_tests"):
            raise Failure(f"the art tests ({WORKFLOW}, job `{JOB}`) gave no verdict: a process timed out or did not start")
        raise RedSuites(f"the art tests ({WORKFLOW}, job `{JOB}`) are red on the real LFS content")
    ok(f"the {len(lists.suites)} art suites passed on the real LFS content")


def record(gh: Runner, commit: str, lists: Lists, green: bool = True) -> None:
    """The result as a commit status on the pushed commit, where the merge gate reads the newest."""
    state = "success" if green else "failure"
    said = "passed" if green else "ran and are red"
    res = gh(
        "api", f"repos/{{owner}}/{{repo}}/statuses/{commit}", "-f", f"state={state}", "-f", f"context={CONTEXT}",
        "-f", f"description={len(lists.suites)} art suites {said} on the real LFS content (publish)",
    )  # fmt: skip
    try:
        taken = res.rc == 0 and json.loads(res.out).get("state") == state
    except (ValueError, AttributeError):
        taken = False
    if not taken:
        raise Failure(
            f"the commit is on GitHub, but it did not take the art tests' result ({CONTEXT}) for {commit[:10]}, and "
            f"the merge gate asks for it: run publish (or publish --art-tests) again. {res.out.strip()[-300:]}"
        )
    ok(f"recorded {CONTEXT} on {commit[:10]}: {state}")


def missing_result(gh: Runner, commit: str, login: str) -> str:
    """Why the commit has no green result by `login`, or "" when it has one."""
    res = gh("api", f"repos/{{owner}}/{{repo}}/commits/{commit}/statuses?per_page=100")
    try:
        found = json.loads(res.out) if res.rc == 0 and not res.timed_out else None
    except ValueError:
        found = None
    if not isinstance(found, list):
        return f"could not read the statuses of {commit[:10]} ({res.out.strip()[-200:]})"
    newest = next((s for s in found if s.get("context") == CONTEXT), None)  # GitHub lists the newest first
    if newest is None:
        return f"{commit[:10]} has no result of them ({CONTEXT})"
    by = str((newest.get("creator") or {}).get("login") or "?")
    if by != login:
        return f"the result ({CONTEXT}) of {commit[:10]} is by {by}, not {login}"
    if newest.get("state") != "success":
        return f"the result ({CONTEXT}) of {commit[:10]} is {newest.get('state')}"
    return ""
