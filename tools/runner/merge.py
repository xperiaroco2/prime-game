"""`merge-check` and `merge`: merge safety for open PRs (docs/AGENT_WORKFLOW.md §10).

`merge-check [--base B] [<pr>...]` checks the open PRs (default: every one, grouped by base) before a merge, with no
Godot: each PR onto its base tip, and each pair of PRs into the same base.
- Textual: `git merge-tree --write-tree` of the two commits; a conflict names its files.
- Semantic: the symbols one side removes, renames or changes, matched against what the other side's added lines use.
  GDScript (`class_name`, `class`, `func`, `const`, `var` and `signal` members, enums and their values) and the
  runner's Python (`def`, `class`, module and class attributes): a member removed (not declared again in the same
  file and class), or a `func` / `signal` / `def` whose parameters changed (names, types, which have defaults, the
  return type, `static`). Wire rows (a `net/messages/*schema*.gd`): a row whose lines changed, with the field names
  added or removed, and rows added or removed. A `.tres` field renamed in a section that stays. A file deleted or
  renamed, by its path. Test fixtures are GDScript and count the same way. The M4 failures it is built from: #153
  renamed `PlayerRules.ghost_speed_factor`, which #154 read; #156 added the flag `invulnerable` to the `Snapshot`
  row, whose test avatar #154 built by hand.
  Uses are the identifiers in the other side's added lines of code and data (`.gd`, `.py`, `.tres`, `.tscn`,
  `.godot`, `.cfg`, `.gdshader`; comments stripped) and their string literals without spaces (`&"Snapshot"`,
  `"downed"`, `mock.patch.object(m, "name")`). A wire row or field matches only a string literal (fields travel as
  dictionary keys, and `position` is everywhere as an identifier); a name starting with `_` matches only in its own
  file; a line that declares the name is no use. A symbol match is a lead, not a proof: `--trial` settles it.
  A `func` / `def` that only appended parameters with defaults (every old call still binds: `gdunit.main` gaining
  `shards=None` in #210, which #200 called) is a note, not an overlap; a parameter removed, renamed, retyped or
  reordered, or a new one without a default, stays an overlap (#207), and so does one a .py use patches by name
  (`mock.patch.object(gdunit, "main", ...)`: a stand-in with the old arguments breaks once callers pass the new one).
- The "onto base" check compares the PR with what its base gained since the PR's fork (another PR merged meanwhile).
- Across bases (#207): each checked PR with every open PR that finally lands in another base (`main`,
  `release/m<k>`; a PR stacked on one of its own track lands in that one's), compared only when both change a
  shared file (`tools/`, `.claude/`, `.github/`, `docs/AGENT_WORKFLOW.md`: every track may change them, and a
  milestone takes `main` in at its next wave boundary), the same one or different ones (#231: a signature changed in
  `tools/runner/x.py` that the other PR calls from `tools/runner/y.py`): the textual conflicts in the files both
  change (the bases differ elsewhere), and the same symbol check over the whole of each PR, each measured from its
  fork with its own base. The other cross-base pairs (at most one side changes a shared file) are named as not
  compared. `--base B` checks B's PRs within B and against every other base.
It prints one Markdown table per base and one across bases (paste them into a wave comment or a PR), each overlap
with the symbol and file:line on both sides, and the notes; exit 1 on any conflict or overlap, or a PR it could not
check (its base is gone from origin).

`merge-check --trial <pr>... [--base B]`: the base (default: the first PR's) plus the PRs merged in order with
`--no-ff` in a scratch detached worktree under `tools/out/merge/`, then that tree's own `verify`; it reports and
removes the worktree. For what no symbol match sees (behaviour, test expectations).

`merge <pr> --base main [--dry-run]` (#300, docs/AGENT_WORKFLOW.md §10):
the director merges a PR into `main`, on the engineer's word, through GitHub when a deterministic gate passes. The gate collects
every refusal (a dry run prints them all): not open into `main`; a draft; not authored by the engineer's account, or
gh not running as it; CI not green on its head; GitHub's `mergeable`
CONFLICTING; `origin/<head>` not at the PR's head; `origin/main` not in the head (behind: CI did not test the tree that
lands) unless no path it changes since its fork is one `main` changed since then and GitHub reports it MERGEABLE (#632:
it merges and CI runs on `main` after the merge; else the overlapping paths are named); the exceptions in the paths
it changes since its fork (the content area, or an ADR added, changed or deleted, without an "Approved by the
engineer: <GitHub link>" line (#563); `.claude/settings*.json`, `.claude/githooks/` and
the guard, always); a milestone's closing PR (head `release/*`) without that line, the engineer's go; and an item under
"Needs the engineer" without "Answered: <GitHub link>" (an unreadable section refuses too); and a changed file of the
nightly `lfs` job (its art or its suites) without a green result of that job's suites on the head (#1809,
lfs_suites.py: publish runs them on the real LFS content; the same into a release branch). Markers in HTML comments
do not count. No local verify: the head contains `main`, so the merged tree is the one CI tested on an up-to-date
head, or (behind with no overlap) CI tests it on `main` after the merge; `release/m<k>` takes the same check below
(#622).
merge-check's rows that involve the PR (pairs within `main` and across bases) and PRs stacked on it are
printed as notes that never refuse: a partner is behind `main` after the merge and its own re-publish tests the pair.
Then `origin/main` is read again (`git ls-remote`; moved: refused), `gh pr merge <n> --merge --match-head-commit
<oid>` runs as the runner's subprocess (a typed `gh pr merge` stays denied), and one `wave:` line names the merge
commit. A real merge refuses a task checkout; `--dry-run` merges nothing and runs anywhere.

`merge <pr> --base release/<x>`: a merge of a PR into a release branch
(the stage branches of the retired process; no local verify since #622, as #605's answer: tests run on
CI only). It refuses any other base and a task checkout (a `.claude/worktrees/<n>` worktree or a task branch, here or
in the current folder); fetches only when a human already merged the PR; requires a ready, open PR into that base with
green CI (`gh pr checks`) whose head origin has and which contains `origin/<base>` (the check of the gate into `main`:
CI tested the tree that lands), or is behind it with no overlap and MERGEABLE, as above (#632); an overlap is refused
with its paths: rebase it with publish and wait for its CI.
`origin/<base>` is read again before the merge (moved: refused). Then `gh pr merge <n> --merge --match-head-commit
<oid>` merges through GitHub, GitHub's merge commit is fetched and one line for the wave comment is printed. CI runs on
the push to `release/**` (ci.yml), so the merged tree is tested there. `merge --sync-main --base release/<x>` takes
`origin/main` into the release branch with `--no-ff` in a scratch detached worktree at `origin/<base>` and pushes the
merge commit by its hash (`git push origin <sha>:refs/heads/<base>`, a fast-forward the pre-push hook allows); no
verify, CI tests the push (the wave-boundary sync of the engineer's N2 answer; a conflict pushes nothing and leaves
nothing to undo). The fresh reviews' gate (no open blocker or major) stays the manager's call, for both bases.
`--dry-run` stops before the merge.

Both commands are quiet by default (#572, common.quiet; `--verbose` prints it all): the whole output goes to
tools/out/logs/merge-check-<PRs>-output.log or merge-<pr>-output.log (one per run: managers merge at once).
merge-check prints the tables' flagged rows, a count of the clean ones and the verdict (clean_rows_counted); merge
drops its `ok` progress lines; the verdict, the `wave:` line and the exit code are the same. `wave` calls `check` itself and gets every line, as before.

Within one run (`merge`, `merge-check`, `merge-train`: `one_run`, #724) the runner asks git a question once: merge-base,
ancestry, a diff, a textual merge and a Change are functions of full commit hashes and are kept for the run; a ref
(`refs/remotes/origin/main`) is kept until the run fetches, pushes or publishes (`CACHE.moved`), and `ls-remote`
(the late-move check) is never kept. A 2-PR `merge-train --dry-run` asked git 72 times before and 32 now.

The git commands run inside the runner's process, so neither the permission rules nor the guard see them: a session
types only `tools\\run.cmd merge ...`, which `PowerShell(tools\\run.cmd *)` allows and the guard passes from the main
checkout and from any worktree (test_merge.py). Typed by hand, `git worktree remove` of the scratch worktree would ask
(the guard treats everything inside the project as another checkout for git).
"""

from __future__ import annotations

import itertools
import json
import re
import shutil
import subprocess
import sys
import tempfile
import time
from collections.abc import Callable, Iterator
from contextlib import contextmanager
from dataclasses import dataclass, field, replace
from functools import wraps
from pathlib import Path
from typing import Any, TypeVar, cast

from . import lfs_suites
from .common import (
    OUT,
    ROOT,
    Failure,
    Result,
    bad,
    ensure_out,
    must,
    ok,
    quiet,
    remove_own_user_dir,
    run,
    say,
    warn,
    without_ok,
    worktree_user_dir,
)

REMOTE = "origin"
# The checkout the commands work in, and where scratch worktrees go (tests point both at temporary folders).
REPO = ROOT
SCRATCH = OUT / "merge"
TIMEOUT = 300
VERIFY_TIMEOUT = 3600
# Deleting a worktree's ignored .godot/ import cache can take minutes on Windows (start.py).
REMOVE_TIMEOUT = 600
# After the push, how long to wait for GitHub to show the PR merged.
CONFIRM_TRIES, CONFIRM_WAIT = 12, 5.0
# GitHub computes `mergeable` lazily after its base moves (UNKNOWN meanwhile): how long a behind PR's gate waits for it.
MERGEABLE_TRIES, MERGEABLE_WAIT = 4, 3.0
TASK_BRANCH_RE = re.compile(r"^[a-z][a-z0-9]*/[0-9]+-[a-z0-9][a-z0-9._-]*$")
TASK_WORKTREE_RE = re.compile(r"[\\/]\.claude[\\/]worktrees[\\/][0-9]+$")
PR_FIELDS = "number,title,state,baseRefName,headRefName,headRefOid,isDraft,headRepositoryOwner"
# Files whose added lines count as uses, and whose declarations the semantic check reads.
USE_SUFFIXES = (".gd", ".py", ".tres", ".tscn", ".godot", ".cfg", ".gdshader")
# A deleted or renamed file counts as a removed path, unless nothing refers to it by path.
PATHLESS_SUFFIXES = (".md", ".uid", ".import")

# The gate of a merge into main (#300). The engineer's GitHub account: the `*` line of .github/CODEOWNERS
# (test_merge.py compares it).
ENGINEER_LOGIN = "xperiaroco2"
GATE_FIELDS = "body,mergeable,author"
# The content area, the engineer's since #518 (the designer is optional): its changes merge on the engineer's approval
# line, like an ADR's (#563, option (b)).
CONTENT_PREFIXES = (
    "content/", "levels/", "docs/design/", ".claude/skills/new-mechanic/", ".claude/skills/new-level-piece/",
)  # fmt: skip
CONTENT_FILES = ("docs/GDD.md",)
SAFETY_PREFIXES = (".claude/githooks/",)
SAFETY_RE = re.compile(r"^\.claude/settings[^/]*\.json$")
SAFETY_FILES = ("tools/runner/guard.py",)
ADR_PREFIX = "docs/decisions/"
COMMENT_RE = re.compile(r"<!--.*?-->", re.S)
# A line of its own (a list marker or bold around the label is fine), with a link to the engineer's words on GitHub.
APPROVAL_RE = re.compile(r"(?im)^[^\w\n]*Approved by the engineer\W*https://github\.com/\S+")
ANSWERED_RE = re.compile(r"(?i)\bAnswered\W*https://github\.com/\S+")
# "Needs the engineer" as a heading, a bold label or a plain line. A heading section ends at the next heading of its
# level or higher; a bold or plain one at the next heading or bold label. Inside, a sub-heading or a bold label is a
# sub-label: it groups the items below it, or is a question of its own when no item follows. A label that starts with
# a number ("### 1. ...", "**1. ...**") never ends a section. An indented bold line inside an item ("   **Recommended
# (b).**") is part of that item: it neither starts a sub-label nor ends a section (#417). A plain line that is the
# wrapped text of a list item is no label (#1808, _is_wrapped_prose).
NEEDS_LABEL_RE = re.compile(r"^(?:#{1,6}[ \t]*)?(?:\*\*|__)?Needs the engineer\b(.*)$")
# The end of a wrapped sentence, and nothing else: closing punctuation, or a word that points at the section.
PROSE_NEEDS_RE = re.compile(r"^Needs the engineer(?: (?:below|above|section))*(?:[.,;)]+| (?:below|above|section))$")
HEADING_RE = re.compile(r"^(#{1,6})\s")
BOLD_LINE_RE = re.compile(r"^(?:\*\*|__)[^*_\n]+(?:\*\*|__)\s*:?\s*$")
NUMBERED_LABEL_RE = re.compile(r"^(?:#{1,6}\s+(?:\*\*|__)?|\*\*|__)\s*\d+[.)]?\s")
ITEM_RE = re.compile(r"^(?:\d+[.)]|[-*+])\s+(.*)$")
NONE_RE = re.compile(r"(?i)^\W*(?:none|nothing|n/a)\b")


# --- GitHub and git ---------------------------------------------------------------------------------------------------


@dataclass
class PullRequest:
    number: int
    title: str
    base: str
    head: str
    oid: str
    owner: str = ""
    draft: bool = False
    state: str = "OPEN"
    repo: str = ""  # "art": a PR of the art repository (merge_art.py), "" the game's

    @classmethod
    def of(cls, data: dict[str, Any]) -> PullRequest:
        owner = data.get("headRepositoryOwner") or {}
        return cls(
            int(data["number"]), str(data.get("title", "")), str(data["baseRefName"]), str(data["headRefName"]),
            str(data["headRefOid"]), str(owner.get("login", "")), bool(data.get("isDraft")),
            str(data.get("state", "OPEN")),
        )  # fmt: skip

    @property
    def label(self) -> str:
        return f"{self.repo}#{self.number}"


def gh(*args: str) -> Result:
    """One gh call in the checkout (tests replace it)."""
    exe = shutil.which("gh")
    if not exe:
        raise Failure("GitHub CLI (gh) not found: winget install --id GitHub.cli")
    return run([exe, *args], timeout=120, cwd=REPO)


def gh_json(*args: str) -> Any:
    res = gh(*args)
    try:
        return json.loads(res.out)
    except ValueError:
        raise Failure(f"gh {' '.join(args[:3])} failed: {res.out.strip()[-400:]}") from None


def open_prs() -> list[PullRequest]:
    data = gh_json("pr", "list", "--state", "open", "--limit", "200", "--json", PR_FIELDS)
    return sorted((PullRequest.of(d) for d in data), key=lambda p: p.number)


def pr_view(number: int) -> PullRequest:
    return PullRequest.of(gh_json("pr", "view", str(number), "--json", PR_FIELDS))


def checks(number: int) -> tuple[list[dict[str, Any]], str]:
    """The PR's checks on its head (`name`, `state`, `bucket`: pass, fail, pending, skipping or cancel) and, when gh
    gave no list, its answer. Read from the JSON, never the exit code: `gh pr checks` exits non-zero both while a check
    is pending and when one failed or none is reported."""
    res = gh("pr", "checks", str(number), "--json", "name,state,bucket")
    try:
        found = json.loads(res.out)
    except ValueError:
        return [], res.out.strip()[-300:] or "gh pr checks gave no answer"
    if not isinstance(found, list):
        return [], res.out.strip()[-300:]
    # publish's art-test result is no CI: posted right after the push, it would look like a green CI before CI reports.
    return [c for c in found if c.get("name") != lfs_suites.CONTEXT], ""


def ci_problems(number: int) -> list[str]:
    """What keeps the PR's CI from being green: failing or pending checks, or none reported. Empty: green."""
    found, answer = checks(number)
    if answer:
        return [answer]
    if not found:
        return ["no checks reported"]
    return [f"{c.get('name')}: {c.get('state')}" for c in found if c.get("bucket") not in ("pass", "skipping")]


def _git(*args: str, cwd: Path | None = None, timeout: float = TIMEOUT, env: dict[str, str] | None = None) -> Result:
    return run(["git", *args], timeout=timeout, cwd=cwd or REPO, env=env)


def _out(*args: str, cwd: Path | None = None) -> str:
    """stdout of a git command that must succeed (stderr apart: warnings never reach the parsed text)."""
    res = subprocess.run(
        ["git", *args], cwd=cwd or REPO, capture_output=True, timeout=TIMEOUT, stdin=subprocess.DEVNULL
    )
    if res.returncode != 0:
        err = res.stderr.decode("utf-8", "replace").strip()
        raise Failure(f"git {' '.join(args[:3])} failed: {err[-600:]}")
    return res.stdout.decode("utf-8", "replace").replace("\r\n", "\n")


# --- one run's git answers (#724) -------------------------------------------------------------------------------------

SHA_RE = re.compile(r"[0-9a-f]{40}(?:[0-9a-f]{24})?\Z")
F = TypeVar("F", bound=Callable[..., Any])


class RunCache:
    """The git answers of one command run (merge, merge-check, merge-train), so the same question is not asked twice:
    merge-train's 2-PR dry run asked 72 git questions, most of them repeats. Only inside `one_run`; outside it (a test
    calling a helper, a second command) every call goes to git, as before.

    `facts` are functions of full commit hashes alone (merge-base, ancestry, a diff, a textual merge, whether a commit
    exists): a hash fixes its whole history, so they hold for the run and a fetch cannot change them. `refs` are
    answers about a name (`refs/remotes/origin/main`): `moved` forgets them, and it is called wherever the run itself
    fetches, pushes or merges (fetch, ensure_head, _push, merge-train after a publish or a merge in a worktree). A
    name not found, or a hash not found yet, is never kept as a fact."""

    def __init__(self) -> None:
        self.depth = 0
        self.facts: dict[tuple[Any, ...], Any] = {}
        self.refs: dict[str, str] = {}

    def moved(self) -> None:
        self.refs.clear()


CACHE = RunCache()


@contextmanager
def one_run() -> Iterator[None]:
    """The scope of one run's cache; nested scopes (merge-train calling merge) share the outer one."""
    CACHE.depth += 1
    try:
        yield
    finally:
        CACHE.depth -= 1
        if not CACHE.depth:
            CACHE.facts.clear()
            CACHE.refs.clear()


def in_one_run(fn: F) -> F:
    @wraps(fn)
    def wrapper(*args: Any, **kwargs: Any) -> Any:
        with one_run():
            return fn(*args, **kwargs)

    return cast(F, wrapper)


def _fact(kind: str, shas: tuple[str, ...], compute: Callable[[], Any]) -> Any:
    """compute() once per run for these full commit hashes (anything else is computed every time)."""
    if not CACHE.depth or not all(SHA_RE.match(s) for s in shas):
        return compute()
    key = (kind, *shas)
    if key not in CACHE.facts:
        CACHE.facts[key] = compute()
    return CACHE.facts[key]


def _resolve(ref: str) -> str:
    res = subprocess.run(
        ["git", "rev-parse", "--verify", "--quiet", f"{ref}^{{commit}}"], cwd=REPO, capture_output=True,
        timeout=TIMEOUT, stdin=subprocess.DEVNULL,
    )  # fmt: skip
    return res.stdout.decode().strip() if res.returncode == 0 else ""


def _sha(ref: str) -> str:
    """The commit a ref or hash names, or "" (a hash not found is asked again: a fetch may bring it)."""
    if not CACHE.depth:
        return _resolve(ref)
    if SHA_RE.match(ref):
        key = ("commit", ref)
        if key not in CACHE.facts:
            found = _resolve(ref)
            if not found:
                return ""
            CACHE.facts[key] = found
        return str(CACHE.facts[key])
    if ref not in CACHE.refs:
        CACHE.refs[ref] = _resolve(ref)
    return CACHE.refs[ref]


def _is_ancestor(commit: str, of: str) -> bool:
    """Whether commit is in of's history. Only git's answers yes (0) and no (1) are kept for the run; a hang or an
    error (128: a commit not here yet) is a no for this call and is asked again."""
    key = ("ancestor", commit, of)
    kept = CACHE.depth and SHA_RE.match(commit) and SHA_RE.match(of)
    if kept and key in CACHE.facts:
        return bool(CACHE.facts[key])
    res = _git("merge-base", "--is-ancestor", commit, of)
    answer = res.rc == 0 and not res.timed_out
    if kept and not res.timed_out and res.rc in (0, 1):
        CACHE.facts[key] = answer
    return answer


def _merge_base(a: str, b: str) -> str:
    return str(_fact("merge-base", (a, b), lambda: _out("merge-base", a, b).strip()))


def _count_since(fork: str, tip: str) -> int:
    """Commits in tip that fork does not have."""
    return int(_fact("count", (fork, tip), lambda: int(_out("rev-list", "--count", f"{fork}..{tip}").strip() or 0)))


def fetch() -> None:
    CACHE.moved()  # whatever the fetch does, and even when it fails
    must(_git("fetch", REMOTE), f"git fetch {REMOTE}")
    CACHE.moved()
    ok(f"fetched {REMOTE}")


def ensure_head(pr: PullRequest) -> None:
    """The PR's head commit is here: from the branch on origin, else from GitHub's pull/<n>/head."""
    if _sha(pr.oid):
        return
    _git("fetch", REMOTE, f"refs/pull/{pr.number}/head")
    CACHE.moved()
    if not _sha(pr.oid):
        raise Failure(f"{pr.label}'s head {pr.oid[:10]} is not on {REMOTE}; run merge-check again in a minute")


def merge_message(pr: PullRequest) -> str:
    """GitHub's own merge commit message."""
    who = f"{pr.owner}/{pr.head}" if pr.owner else pr.head
    return f"Merge pull request #{pr.number} from {who}\n\n{pr.title}".rstrip()


# --- textual check ----------------------------------------------------------------------------------------------------


def textual(ours: str, theirs: str) -> list[str]:
    """The files `git merge-tree --write-tree` finds in conflict between two commits; empty when they merge."""
    return list(_fact("textual", (ours, theirs), lambda: _textual(ours, theirs)))


def _textual(ours: str, theirs: str) -> list[str]:
    res = subprocess.run(
        ["git", "merge-tree", "--write-tree", "--name-only", "--no-messages", ours, theirs], cwd=REPO,
        capture_output=True, timeout=TIMEOUT, stdin=subprocess.DEVNULL,
    )  # fmt: skip
    lines = res.stdout.decode("utf-8", "replace").splitlines()
    if res.returncode == 0:
        return []
    if res.returncode == 1:
        return sorted({line for line in lines[1:] if line.strip()})
    raise Failure(f"git merge-tree {ours[:10]} {theirs[:10]} failed: {res.stderr.decode('utf-8', 'replace')[-400:]}")


# --- reading code: one lexer for GDScript and Python ------------------------------------------------------------------


@dataclass
class Lexed:
    """Per line (index 0 is line 1): the code with comments removed and string literals blanked to `""`; the string
    literals that end on it as (prefix, text), the prefix `&` for a StringName; whether it continues an earlier line
    (inside brackets or a triple-quoted string, or after a backslash). Bracket pairs as (open line, close line)."""

    code: list[str] = field(default_factory=list)
    strings: list[list[tuple[str, str]]] = field(default_factory=list)
    cont: list[bool] = field(default_factory=list)
    groups: list[tuple[int, int]] = field(default_factory=list)


def lex(text: str) -> Lexed:
    out = Lexed()
    quote, prefix, content = "", "", []  # an open string literal (only a triple-quoted one spans lines)
    stack: list[int] = []
    backslash = False
    for number, row in enumerate(text.replace("\r\n", "\n").split("\n"), 1):
        code: list[str] = []
        found: list[tuple[str, str]] = []
        out.cont.append(bool(quote) or bool(stack) or backslash)
        i = 0
        while i < len(row):
            ch = row[i]
            if quote:
                if ch == "\\":
                    content.append(row[i : i + 2])
                    i += 2
                    continue
                if row.startswith(quote, i):
                    if len(quote) == 1:
                        found.append((prefix, "".join(content)))
                    code.append('""')
                    i += len(quote)
                    quote = ""
                    continue
                content.append(ch)
            elif ch == "#":
                break
            elif ch in "\"'":
                quote = row[i : i + 3] if row[i : i + 3] in ('"""', "'''") else ch
                prefix, content = (row[i - 1] if i and row[i - 1] in "&^" else ""), []
                i += len(quote)
                continue
            else:
                if ch in "([{":
                    stack.append(number)
                elif ch in ")]}" and stack:
                    out.groups.append((stack.pop(), number))
                code.append(ch)
            i += 1
        if len(quote) == 1:
            quote = ""  # an unterminated one-line string ends with its line
        line = "".join(code)
        backslash = line.rstrip().endswith("\\")
        out.code.append(line)
        out.strings.append(found)
    return out


def _indent(row: str) -> int:
    width = 0
    for ch in row:
        if ch == "\t":
            width += 4
        elif ch == " ":
            width += 1
        else:
            break
    return width


def _statement_end(lexed: Lexed, index: int) -> int:
    end = index
    while end + 1 < len(lexed.cont) and lexed.cont[end + 1]:
        end += 1
    return end


def _split_top(text: str, sep: str = ",") -> list[str]:
    """text split at sep outside brackets (string literals are already blanked)."""
    parts, depth, start = [], 0, 0
    for i, ch in enumerate(text):
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        elif ch == sep and depth == 0:
            parts.append(text[start:i])
            start = i + 1
    parts.append(text[start:])
    return [p.strip() for p in parts if p.strip()]


def _signature(header: str, name: str) -> str:
    """What a caller depends on: each parameter's name, type and whether it has a default (not the default's value),
    the return type and `static`."""
    at = header.find("(", header.find(name) + len(name))
    if at < 0:
        return "()"
    depth, end = 0, len(header)
    for i in range(at, len(header)):
        depth += {"(": 1, ")": -1}.get(header[i], 0)
        if depth == 0:
            end = i
            break
    params = []
    for param in _split_top(header[at + 1 : end]):
        head = re.split(r":?=", param, maxsplit=1)[0]
        pname, _, ptype = head.partition(":")
        params.append(pname.strip() + ":" + re.sub(r"\s+", "", ptype) + ("=" if "=" in param else ""))
    returns = re.match(r"\s*->\s*([^:]+)", header[end + 1 :])
    static = "static " if re.match(r"^\s*static\b", header) else ""
    return f"{static}({', '.join(params)})" + ("->" + re.sub(r"\s+", "", returns.group(1)) if returns else "")


SIGNATURE_RE = re.compile(r"^(static )?\((.*)\)(->.*)?$")


def appends_defaults(old: str, new: str) -> bool:
    """Whether the `_signature` new keeps old's parameters (names, types, defaults), `static` and return type, and
    only appends parameters with a default (or Python's `*args`, `**kwargs`, a bare `*`): every call that bound
    before still binds. A parameter removed, renamed, retyped or reordered, or a new one without a default, is not."""
    before, after = SIGNATURE_RE.match(old), SIGNATURE_RE.match(new)
    if not before or not after or before.group(1, 3) != after.group(1, 3):
        return False
    old_params = before.group(2).split(", ") if before.group(2) else []
    new_params = after.group(2).split(", ") if after.group(2) else []
    added = new_params[len(old_params) :]
    return (
        bool(added)
        and new_params[: len(old_params)] == old_params
        and all(p.endswith("=") or p.startswith("*") for p in added)
    )


@dataclass(frozen=True)
class Decl:
    name: str
    kind: str
    scope: str  # the inner class (dotted) or enum it belongs to; "" for the script or module
    line: int
    end: int
    signature: str = ""


GD_ANNOTATIONS = re.compile(r"^(?:@[\w.]+(?:\((?:[^()]|\([^()]*\))*\))?\s*)+")
GD_KINDS = (
    ("class_name", re.compile(r"^class_name\s+([A-Za-z_]\w*)")),
    ("signal", re.compile(r"^signal\s+([A-Za-z_]\w*)")),
    ("func", re.compile(r"^(?:static\s+)?func\s+([A-Za-z_]\w*)")),
    ("const", re.compile(r"^const\s+([A-Za-z_]\w*)")),
    ("var", re.compile(r"^(?:static\s+)?var\s+([A-Za-z_]\w*)")),
    ("class", re.compile(r"^class\s+([A-Za-z_]\w*)")),
    ("enum", re.compile(r"^enum(?:\s+([A-Za-z_]\w*))?\s*\{")),
)
PY_KINDS = (
    ("def", re.compile(r"^(?:async\s+)?def\s+([A-Za-z_]\w*)")),
    ("class", re.compile(r"^class\s+([A-Za-z_]\w*)")),
    ("var", re.compile(r"^([A-Za-z_]\w*)\s*(?::[^=]*)?=(?!=)")),
    ("var", re.compile(r"^([A-Za-z_]\w*)\s*:\s*[^=\s][^=]*$")),
)


def declarations(text: str, python: bool = False) -> list[Decl]:
    """The members a script or module declares (not the locals of a function body), with their lines."""
    lexed = lex(text)
    rows = text.replace("\r\n", "\n").split("\n")
    found: list[Decl] = []
    blocks: list[tuple[int, str, str]] = []  # (indent, "class" or "body", name)
    for index, code in enumerate(lexed.code):
        if lexed.cont[index] or not code.strip():
            continue
        indent = _indent(rows[index])
        while blocks and indent <= blocks[-1][0]:
            blocks.pop()
        body = any(kind == "body" for _, kind, _ in blocks)
        end = _statement_end(lexed, index)
        header = " ".join(lexed.code[index : end + 1]).strip()
        stripped = header if python else GD_ANNOTATIONS.sub("", header)
        kind, name = "", ""
        for each, pattern in PY_KINDS if python else GD_KINDS:
            match = pattern.match(stripped)
            if match:
                kind, name = each, match.group(1) or ""
                break
        scope = ".".join(n for _, k, n in blocks if k == "class")
        if kind and not body and not (kind == "class_name" and blocks):
            if kind == "enum":
                found += _enum(lexed, index, end, name, scope)
            else:
                signature = _signature(stripped, name) if kind in ("func", "signal", "def") else ""
                if python and kind == "var" and name.isupper():
                    kind = "const"
                found.append(Decl(name, kind, scope, index + 1, end + 1, signature))
        opens = header.endswith(":")
        if python:
            if kind in ("def", "class"):
                blocks.append((indent, "body" if kind == "def" or body else "class", name))
        elif opens:
            blocks.append((indent, "class" if kind == "class" and not body else "body", name))
    return found


def _enum(lexed: Lexed, index: int, end: int, name: str, scope: str) -> list[Decl]:
    found = [Decl(name, "enum", scope, index + 1, end + 1)] if name else []
    inner = scope + ("." if scope and name else "") + name
    text = " ".join(lexed.code[index : end + 1])
    body = text[text.find("{") + 1 : text.rfind("}")]
    for item in _split_top(body):
        value = re.match(r"([A-Za-z_]\w*)", item)
        if not value:
            continue
        line = next(
            (n for n in range(index, end + 1) if re.search(rf"\b{value.group(1)}\b", lexed.code[n].split("{")[-1])),
            index,
        )
        found.append(Decl(value.group(1), "enum value", inner, line + 1, line + 1))
    return found


# --- wire rows --------------------------------------------------------------------------------------------------------

ROW_NAME = re.compile(r"^[A-Z]\w*$")
FIELD_NAME = re.compile(r"^[a-z_][a-z0-9_]*$")


class WireRows:
    """Which rows of a wire schema each line belongs to: the row names (`&"Snapshot"`) on the line itself, else those
    in the smallest bracket pair around it that holds any, else, for a line of a `var` statement, the rows of the
    lines below that use the variable (the Snapshot's avatar record is `var avatar`, which `var avatars` takes, which
    the row `&"Snapshot"` takes), else those of its function."""

    def __init__(self, text: str) -> None:
        self.lexed = lex(text)
        self.names = [{s for p, s in found if p == "&" and ROW_NAME.match(s)} for found in self.lexed.strings]
        rows = text.replace("\r\n", "\n").split("\n")
        self.funcs: list[tuple[int, int]] = []
        start = 0
        for index, code in enumerate(self.lexed.code):
            top = code.strip() and not self.lexed.cont[index] and _indent(rows[index]) == 0
            if top and start:
                self.funcs.append((start, index))
                start = 0
            if top and re.match(r"^(?:static\s+)?func\b", code):
                start = index + 1
        if start:
            self.funcs.append((start, len(rows)))

    def _in(self, first: int, last: int) -> set[str]:
        return set().union(*self.names[first - 1 : last]) if last >= first else set()

    def rows_of(self, line: int, depth: int = 0) -> set[str]:
        if self.names[line - 1]:
            return set(self.names[line - 1])
        for first, last in sorted((g for g in self.lexed.groups if g[0] <= line <= g[1]), key=lambda g: g[1] - g[0]):
            names = self._in(first, last)
            if names:
                return names
        func = next(((first, last) for first, last in self.funcs if first <= line <= last), None)
        if func is None:
            return set()
        start = line
        while start > 1 and self.lexed.cont[start - 1]:
            start -= 1
        variable = re.match(r"^\s*var\s+([A-Za-z_]\w*)", self.lexed.code[start - 1])
        if variable and depth < 4:
            end = _statement_end(self.lexed, start - 1) + 1
            used = re.compile(rf"\b{variable.group(1)}\b")
            names = set().union(
                *(self.rows_of(n, depth + 1) for n in range(end + 1, func[1] + 1) if used.search(self.lexed.code[n - 1]))
            )
            if names:
                return names
        return self._in(*func)

    def fields(self, line: int) -> set[str]:
        return {s for p, s in self.lexed.strings[line - 1] if p == "" and FIELD_NAME.match(s)}

    def code(self, line: int) -> bool:
        return bool(self.lexed.code[line - 1].strip())


# --- one side of a check: a PR, or what its base gained since the PR's fork --------------------------------------------


@dataclass(frozen=True)
class Symbol:
    name: str
    kind: str  # func, var, const, signal, class_name, class, enum, enum value, def, wire row, wire field, ...
    change: str  # removed, changed, added, or the fields a wire row changed
    path: str
    line: int
    own: str = ""  # a private name (`_x`) matches only in this path (its path after the change)
    # A module-level Python name: its module's stem and paths. Another .py file uses it only as `<module>.<name>`
    # (or `<module>, "<name>"` in a patch) or after `from ...<module> import <name>`; a .gd file never does.
    module: str = ""
    home: tuple[str, ...] = ()
    # A `func` / `def` that only gained parameters with defaults after its old ones: every old call still binds, so a
    # use of it is a note, not an overlap (#207: `gdunit.main` gained `shards=None` in #210; #200 called it).
    compatible: bool = False

    def describe(self) -> str:
        return f"`{self.name}` ({self.kind}, {self.change}{'; old calls still bind' if self.compatible else ''})"


@dataclass(frozen=True)
class Use:
    path: str
    line: int


@dataclass
class Change:
    label: str
    symbols: list[Symbol] = field(default_factory=list)
    idents: dict[str, list[Use]] = field(default_factory=dict)  # identifiers in added lines
    literals: dict[str, list[Use]] = field(default_factory=dict)  # string literals without spaces in added lines
    texts: list[tuple[Use, str]] = field(default_factory=list)  # added code lines, for removed paths
    py_idents: dict[Use, frozenset[str]] = field(default_factory=dict)  # identifiers of each added .py line
    py_imports: dict[str, set[tuple[str, str]]] = field(default_factory=dict)  # .py path -> (module stem, name)

    def add_use(self, table: dict[str, list[Use]], name: str, use: Use) -> None:
        table.setdefault(name, []).append(use)


@dataclass
class FileDiff:
    old: str | None = None
    new: str | None = None
    removed: list[int] = field(default_factory=list)
    added: list[int] = field(default_factory=list)
    hunks: list[tuple[list[int], list[int]]] = field(default_factory=list)


HUNK_RE = re.compile(r"^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@")


def parse_diff(text: str) -> list[FileDiff]:
    """`git diff -U0 -M` output as files with their removed (old) and added (new) line numbers."""
    files: list[FileDiff] = []
    cur: FileDiff | None = None
    old_no = new_no = 0
    for line in text.split("\n"):
        if line.startswith("diff --git "):
            cur = FileDiff()
            files.append(cur)
            rest = line[len("diff --git ") :]
            half = (len(rest) - 5) // 2
            if rest.startswith("a/") and rest[half + 2 : half + 5] == " b/" and rest[2 : half + 2] == rest[half + 5 :]:
                cur.old = cur.new = rest[2 : half + 2]
        elif cur is None:
            continue
        elif not cur.hunks:
            if line.startswith("--- "):
                cur.old = None if line == "--- /dev/null" else line[6:]
            elif line.startswith("+++ "):
                cur.new = None if line == "+++ /dev/null" else line[6:]
            elif line.startswith("rename from "):
                cur.old = line[len("rename from ") :]
            elif line.startswith("rename to "):
                cur.new = line[len("rename to ") :]
            elif line.startswith("deleted file mode"):
                cur.new = None
            elif line.startswith("new file mode"):
                cur.old = None
            elif match := HUNK_RE.match(line):
                old_no, new_no = int(match.group(1)), int(match.group(2))
                cur.hunks.append(([], []))
        elif match := HUNK_RE.match(line):
            old_no, new_no = int(match.group(1)), int(match.group(2))
            cur.hunks.append(([], []))
        elif line.startswith("-"):
            cur.removed.append(old_no)
            cur.hunks[-1][0].append(old_no)
            old_no += 1
        elif line.startswith("+"):
            cur.added.append(new_no)
            cur.hunks[-1][1].append(new_no)
            new_no += 1
    return files


def read_blobs(specs: list[str]) -> dict[str, str]:
    """`<rev>:<path>` -> text, through one `git cat-file --batch`; a missing one is left out."""
    if not specs:
        return {}
    res = subprocess.run(
        ["git", "cat-file", "--batch"], cwd=REPO, input="\n".join(specs).encode() + b"\n", capture_output=True,
        timeout=TIMEOUT,
    )  # fmt: skip
    data, at, found = res.stdout, 0, {}
    for spec in specs:
        newline = data.find(b"\n", at)
        if newline < 0:
            break
        header = data[at:newline].decode("utf-8", "replace").split()
        at = newline + 1
        if len(header) == 3 and header[1] == "blob":
            size = int(header[2])
            found[spec] = data[at : at + size].decode("utf-8", "replace")
            at += size + 1
        elif len(header) == 3:
            at += int(header[2]) + 1
    return found


def build_change(label: str, before: str, after: str) -> Change:
    """The symbols that `before..after` removes, renames or changes, and what its added lines use (built once per run
    for the same two commits; the label is the caller's, and nothing downstream changes a Change)."""
    if before == after:
        return Change(label)
    return replace(_fact("change", (before, after), lambda: _build_change(before, after)), label=label)


def _build_change(before: str, after: str) -> Change:
    change = Change("")
    files = parse_diff(
        _out(
            "-c", "core.quotePath=false", "diff", "-U0", "-M", "--no-color", "--no-ext-diff", "--no-textconv",
            "--src-prefix=a/", "--dst-prefix=b/", before, after, "--",
        )  # fmt: skip
    )
    wanted = [f"{before}:{f.old}" for f in files if f.old and f.old.endswith(USE_SUFFIXES)]
    wanted += [f"{after}:{f.new}" for f in files if f.new and f.new.endswith(USE_SUFFIXES)]
    blobs = read_blobs(wanted)
    old_text = {f.old: blobs.get(f"{before}:{f.old}", "") for f in files if f.old}
    new_text = {f.new: blobs.get(f"{after}:{f.new}", "") for f in files if f.new}
    new_decls = {
        f.new: declarations(new_text[f.new], python=f.new.endswith(".py"))
        for f in files
        if f.new and f.new.endswith((".gd", ".py"))
    }
    classes = {d.name for decls in new_decls.values() for d in decls if d.kind == "class_name"}
    for f in files:
        if f.old and f.old != f.new and not f.old.endswith(PATHLESS_SUFFIXES):
            change.symbols.append(Symbol(f.old, "file", "removed" if f.new is None else f"renamed to {f.new}", f.old, 0))
        if f.old and f.old.endswith((".gd", ".py")):
            change.symbols += _code_symbols(f, old_text[f.old], new_decls.get(f.new or "", []), classes)
        if f.old and f.new and "net/messages/" in f.new and "schema" in f.new.rsplit("/", 1)[-1]:
            change.symbols += _wire_symbols(f, old_text[f.old], new_text[f.new])
        if f.old and f.new and f.new.endswith(".tres"):
            change.symbols += _resource_symbols(f, old_text[f.old], new_text[f.new])
        if f.new and f.new.endswith(USE_SUFFIXES) and f.added:
            _uses(change, f.new, new_text[f.new], f.added, new_decls.get(f.new, []))
    # A field renamed in its class and in a .tres is one symbol: the class's member.
    members = {s.name for s in change.symbols if s.kind in ("var", "const")}
    change.symbols = [s for s in change.symbols if not (s.kind == "resource field" and s.name in members)]
    return change


def _code_symbols(f: FileDiff, old: str, new_decls: list[Decl], classes: set[str]) -> list[Symbol]:
    python = (f.old or "").endswith(".py")
    removed = set(f.removed)
    by_key = {(d.scope, d.name): d for d in new_decls}
    found: list[Symbol] = []
    home = tuple(p for p in dict.fromkeys([f.old, f.new]) if p)
    module = (f.old or "").rsplit("/", 1)[-1].removesuffix(".py")
    for d in declarations(old, python=python):
        if not removed.intersection(range(d.line, d.end + 1)) or d.name.startswith("__"):
            continue
        # A private name, or a member of a private class (`_Quiet.write`), matches only in its own file.
        private = d.name.startswith("_") or any(part.startswith("_") for part in d.scope.split("."))
        own = (f.new or f.old or "") if private else ""
        count = len(found)
        if f.new is None:
            # A deleted file: what others name it by (a class, a class_name); its path is a symbol of its own.
            if d.kind in ("class_name", "class") and not d.scope and d.name not in classes:
                found.append(Symbol(d.name, d.kind, "removed", f.old or "", d.line, own))
            if python and len(found) > count:
                found[-1] = replace(found[-1], module=module, home=home)
            continue
        now = by_key.get((d.scope, d.name))
        if d.kind == "class_name":
            if d.name not in classes:
                found.append(Symbol(d.name, d.kind, "removed", f.old or "", d.line, own))
        elif now is None:
            found.append(Symbol(d.name, d.kind, "removed", f.old or "", d.line, own))
        elif d.signature != now.signature and d.kind in ("func", "signal", "def"):
            compatible = d.kind != "signal" and appends_defaults(d.signature, now.signature)
            what = f"changed {d.signature} -> {now.signature}"
            found.append(Symbol(d.name, d.kind, what, f.new, now.line, own, compatible=compatible))
        if python and not d.scope and len(found) > count:
            found[-1] = replace(found[-1], module=module, home=home)
    return found


def _wire_symbols(f: FileDiff, old: str, new: str) -> list[Symbol]:
    before, after = WireRows(old), WireRows(new)
    found: list[Symbol] = []
    for gone_lines, new_lines in f.hunks:
        gone = [n for n in gone_lines if before.code(n)]
        came = [n for n in new_lines if after.code(n)]
        named_gone = set().union(*(before.names[n - 1] for n in gone)) if gone else set()
        named_came = set().union(*(after.names[n - 1] for n in came)) if came else set()
        line = came[0] if came else (gone[0] if gone else 0)
        for row in sorted(named_came - named_gone):
            found.append(Symbol(row, "wire row", "added", f.new or "", line))
        for row in sorted(named_gone - named_came):
            found.append(Symbol(row, "wire row", "removed", f.new or "", line))
        gone = [n for n in gone if not before.names[n - 1] & (named_gone - named_came)]
        came = [n for n in came if not after.names[n - 1] & (named_came - named_gone)]
        if not gone and not came:
            continue
        old_fields = set().union(*(before.fields(n) for n in gone)) if gone else set()
        new_fields = set().union(*(after.fields(n) for n in came)) if came else set()
        rows = set().union(*(before.rows_of(n) for n in gone), *(after.rows_of(n) for n in came))
        rows -= named_came ^ named_gone
        moved = sorted(f"+{x}" for x in new_fields - old_fields) + sorted(f"-{x}" for x in old_fields - new_fields)
        for row in sorted(rows):
            what = f"changed: fields {' '.join(moved)}" if moved else "changed"
            found.append(Symbol(row, "wire row", what, f.new or "", line))
        for name in sorted(new_fields ^ old_fields):
            found.append(Symbol(name, "wire field", "added" if name in new_fields else "removed", f.new or "", line))
    return found


TRES_SECTION = re.compile(r"^\[(?:sub_resource\b.*\bid=\"([^\"]+)\"|(resource))")
TRES_KEY = re.compile(r"^([A-Za-z_][\w/]*)\s*=")


def _tres_keys(text: str) -> tuple[dict[int, tuple[str, str]], set[tuple[str, str]], set[str]]:
    """line -> (section, key), every (section, key), and the sections of a .tres."""
    at, keys, every, sections = "", {}, set(), set()
    for number, row in enumerate(text.replace("\r\n", "\n").split("\n"), 1):
        if row.startswith("["):
            match = TRES_SECTION.match(row)
            at = (match.group(1) or match.group(2)) if match else ""
            if at:
                sections.add(at)
        elif at and (key := TRES_KEY.match(row)):
            keys[number] = (at, key.group(1))
            every.add((at, key.group(1)))
    return keys, every, sections


def _resource_symbols(f: FileDiff, old: str, new: str) -> list[Symbol]:
    """A field renamed in a resource section that stays: a key gone while another key came into that section. A key
    gone alone is not one: Godot leaves out a field set back to its default."""
    old_keys, _, _ = _tres_keys(old)
    new_keys, new_every, new_sections = _tres_keys(new)
    old_every = set(old_keys.values())
    found = []
    for gone_lines, came_lines in f.hunks:
        came = {new_keys[n] for n in came_lines if n in new_keys} - old_every
        for n in gone_lines:
            section, key = old_keys.get(n, ("", ""))
            if section in new_sections and (section, key) not in new_every and any(s == section for s, _ in came):
                found.append(Symbol(key, "resource field", "removed", f.old or "", n))
    return found


PY_FROM_IMPORT = re.compile(r"^[ \t]*from[ \t]+([.\w]+)[ \t]+import[ \t]+(\([^)]*\)|[^\n]*)", re.M)


def _python_use(symbol: Symbol, use: Use, b: Change) -> bool:
    """Whether a use of a module-level Python name can mean that module's name (see Symbol.module)."""
    if use.path in symbol.home:
        return True
    if not use.path.endswith(".py"):
        return False
    return symbol.module in b.py_idents.get(use, ()) or (symbol.module, symbol.name) in b.py_imports.get(use.path, ())


def _uses(change: Change, path: str, text: str, added: list[int], decls: list[Decl]) -> None:
    lexed = lex(text)
    declared = {(d.line, d.name) for d in decls}
    python = path.endswith(".py")
    if python:
        imports = change.py_imports.setdefault(path, set())
        for match in PY_FROM_IMPORT.finditer("\n".join(lexed.code)):
            stem = match.group(1).rsplit(".", 1)[-1]
            imports.update((stem, name) for name in re.findall(r"[A-Za-z_]\w*", match.group(2)) if name != "as")
    for number in added:
        if number > len(lexed.code):
            continue
        code = lexed.code[number - 1]
        use = Use(path, number)
        idents = set(re.findall(r"[A-Za-z_]\w*", code))
        if python:
            change.py_idents[use] = frozenset(idents)
        for name in idents:
            if (number, name) not in declared:
                change.add_use(change.idents, name, use)
        for _, literal in lexed.strings[number - 1]:
            if literal and not any(c.isspace() for c in literal):
                for name in {literal, *re.findall(r"[A-Za-z_]\w*", literal)}:
                    change.add_use(change.literals, name, use)
        change.texts.append((use, code + " " + " ".join(s for _, s in lexed.strings[number - 1])))


@dataclass
class Overlap:
    symbol: Symbol
    owner: str  # the side that removed or changed it
    user: str  # the side whose added lines use it
    uses: list[Use]
    # The .py uses that name the symbol in a string (`mock.patch.object(gdunit, "main", ...)`): a stand-in that
    # asserts the exact arguments or takes the old ones breaks once the owner's callers pass the new parameter.
    named: list[Use] = field(default_factory=list)

    @property
    def note(self) -> bool:
        """A compatible signature change (Symbol.compatible) that no use patches by name: reported, but no overlap."""
        return self.symbol.compatible and not self.named


def overlaps(a: Change, b: Change) -> list[Overlap]:
    """a's symbols that b's added lines use."""
    found = []
    for symbol in a.symbols:
        if symbol.kind == "file":
            uses = [use for use, text in b.texts if symbol.path in text]
        elif symbol.kind.startswith("wire"):
            uses = list(b.literals.get(symbol.name, []))
        else:
            uses = b.idents.get(symbol.name, []) + b.literals.get(symbol.name, [])
        if symbol.own:
            uses = [u for u in uses if u.path == symbol.own]
        if symbol.module:
            uses = [u for u in uses if _python_use(symbol, u, b)]
        uses = sorted(set(uses), key=lambda u: (u.path, u.line))
        if uses:
            strings = set(b.literals.get(symbol.name, [])) if symbol.compatible else set()
            named = [u for u in uses if u in strings and u.path.endswith(".py")]
            found.append(Overlap(symbol, a.label, b.label, uses, named))
    return found


def both_ways(a: Change, b: Change) -> list[Overlap]:
    return overlaps(a, b) + overlaps(b, a)


def describe(overlap: Overlap, limit: int = 3) -> str:
    s = overlap.symbol
    where = f"{s.path}:{s.line}" if s.line else s.path
    shown = ", ".join(f"{u.path}:{u.line}" for u in overlap.uses[:limit])
    more = f" (+{len(overlap.uses) - limit} more)" if len(overlap.uses) > limit else ""
    patched = ""
    if overlap.named:
        patched = f"; patched by name at {', '.join(f'{u.path}:{u.line}' for u in overlap.named[:limit])}"
    return f"{s.describe()} by {overlap.owner} at {where}; used by {overlap.user} at {shown}{more}{patched}"


# --- merge-check ------------------------------------------------------------------------------------------------------


def _names(found: list[Overlap]) -> str:
    names = sorted({f"`{o.symbol.name}`" for o in found})
    return ", ".join(names[:6]) + (" ..." if len(names) > 6 else "")


@dataclass
class Row:
    check: str
    conflicts: list[str]
    overlaps: list[Overlap]
    notes: list[Overlap] = field(default_factory=list)
    # A pair across bases: its "shared files" cell (the shared files both change, else each side's).
    shared: str = ""

    @classmethod
    def of(cls, check: str, conflicts: list[str], found: list[Overlap], shared: str = "") -> Row:
        """A row from both_ways' result: compatible signature changes go to notes, the rest are overlaps."""
        overlaps = [o for o in found if not o.note]
        return cls(check, conflicts, overlaps, [o for o in found if o.note], shared)

    def cells(self) -> tuple[str, str]:
        text = f"conflict: {', '.join(self.conflicts[:6])}" + (" ..." if len(self.conflicts) > 6 else "")
        sem = f"overlap: {_names(self.overlaps)}" if self.overlaps else "clean"
        if self.notes:
            sem += f"; note: {_names(self.notes)}"
        return (text if self.conflicts else "clean"), sem


class Sides:
    """Each PR measured from its fork with its own base (`origin/<base>`), each computed once: the fork, the paths it
    changes (both names of a rename) and its Change. The per-base check and the check across bases share them."""

    def __init__(self) -> None:
        self.forks: dict[int, str] = {}
        self.paths: dict[int, set[str]] = {}
        self.changes: dict[int, Change] = {}

    def fork(self, pr: PullRequest) -> str:
        if pr.number not in self.forks:
            tip = _sha(f"refs/remotes/{REMOTE}/{pr.base}")
            if not tip:
                raise Failure(f"{REMOTE}/{pr.base} not found after the fetch")
            self.forks[pr.number] = _merge_base(tip, pr.oid)
        return self.forks[pr.number]

    def touched(self, pr: PullRequest) -> set[str]:
        if pr.number not in self.paths:
            fork = self.fork(pr)
            out = _fact("names", (fork, pr.oid), lambda: _out(
                "-c", "core.quotePath=false", "diff", "--name-only", "--no-renames", fork, pr.oid, "--"))  # fmt: skip
            self.paths[pr.number] = {line for line in out.split("\n") if line}
        return self.paths[pr.number]

    def change(self, pr: PullRequest) -> Change:
        if pr.number not in self.changes:
            self.changes[pr.number] = build_change(pr.label, self.fork(pr), pr.oid)
        return self.changes[pr.number]


def check_group(base: str, prs: list[PullRequest], sides: Sides | None = None) -> list[Row]:
    """Each PR onto the tip of origin/<base>, then each pair, textually and semantically."""
    sides = sides or Sides()
    tip = _sha(f"refs/remotes/{REMOTE}/{base}")
    if not tip:
        raise Failure(f"{REMOTE}/{base} not found after the fetch")
    since: dict[str, Change] = {}
    rows = []
    for pr in prs:
        fork = sides.fork(pr)
        if fork not in since:
            since[fork] = build_change(base, fork, tip)
        behind = ""
        if fork != tip:
            behind = f" ({_count_since(fork, tip)} commits since its fork)"
        semantic = both_ways(sides.change(pr), since[fork])
        rows.append(Row.of(f"{pr.label} onto {base}{behind}", textual(tip, pr.oid), semantic))
    for a, b in itertools.combinations(prs, 2):
        semantic = both_ways(sides.change(a), sides.change(b))
        rows.append(Row.of(f"{a.label} + {b.label}", textual(a.oid, b.oid), semantic))
    return rows


# --- across bases (#207) ----------------------------------------------------------------------------------------------

# The files every line of work may change (shared tooling and docs): a milestone takes `main` in at its next
# wave boundary (`merge --sync-main`), so a PR into `main` and one into `release/m<k>` that both change shared files
# (the same one, or one that uses what the other changes: #231) meet there although merge-check never paired them
# within one base.
SHARED_DIRS = ("tools/", ".claude/", ".github/")
SHARED_FILES = ("docs/AGENT_WORKFLOW.md",)


def shared(paths: set[str]) -> list[str]:
    return sorted(p for p in paths if p.startswith(SHARED_DIRS) or p in SHARED_FILES)


def long_lived(branch: str) -> bool:
    return branch == "main" or branch.startswith("release/")


def stacked_on(pr: PullRequest, by_head: dict[str, PullRequest]) -> list[str]:
    """The bases a PR is stacked through: its base, then the base of the open PR whose head that is, and so on."""
    seen, chain = {pr.number}, [pr.base]
    while chain[-1] in by_head and by_head[chain[-1]].number not in seen:
        seen.add(by_head[chain[-1]].number)
        chain.append(by_head[chain[-1]].base)
    return chain


def root_base(pr: PullRequest, by_head: dict[str, PullRequest]) -> str:
    """The base a PR finally lands in: through the open PRs it is stacked on (a base that is another open PR's head)
    to the first long-lived branch (`main`, `release/m<k>`). A stage's own PR (`release/m<k>` into `main`, open while
    the human reviews it) is no stack: a fix-up PR into `release/m<k>` still lands in `release/m<k>`."""
    chain = stacked_on(pr, by_head)
    return next((base for base in chain if long_lived(base)), chain[-1])


def cross_pairs(prs: list[PullRequest], everyone: list[PullRequest]) -> list[tuple[PullRequest, PullRequest]]:
    """Each checked PR with every open PR that finally lands in another base, each pair once, by PR number. A PR
    stacked on another one (a task PR on its parent, a fix-up into `release/m<k>` on the stage's PR) is no partner of
    it: the one contains the other's base."""
    by_head = {p.head: p for p in everyone}
    roots = {p.number: root_base(p, by_head) for p in [*everyone, *prs]}
    chains = {p.number: set(stacked_on(p, by_head)) for p in [*everyone, *prs]}
    pairs: dict[tuple[int, int], tuple[PullRequest, PullRequest]] = {}
    for a in prs:
        for b in everyone:
            if a.head in chains[b.number] or b.head in chains[a.number]:
                continue
            if roots[a.number] != roots[b.number]:
                first, second = sorted((a, b), key=lambda p: p.number)
                pairs[(first.number, second.number)] = (first, second)
    return [pairs[key] for key in sorted(pairs)]


def lands_in(pr: PullRequest, by_head: dict[str, PullRequest]) -> str:
    """`release/m1`, or `release/m1 via core/302-task` for a PR stacked on another one."""
    root = root_base(pr, by_head)
    return root if pr.base == root else f"{root} via {pr.base}"


def _files_cell(files: list[str], limit: int) -> str:
    return ", ".join(files[:limit]) + (f" (+{len(files) - limit} more)" if len(files) > limit else "")


def check_cross(
    pairs: list[tuple[PullRequest, PullRequest]], sides: Sides, by_head: dict[str, PullRequest]
) -> tuple[list[Row], list[str]]:
    """The pairs where both PRs change a shared file, the same one or different ones (#231: a signature changed in
    `tools/runner/x.py` that the other PR calls from `tools/runner/y.py`): textually (only the conflicts in files both
    change: the two bases differ elsewhere) and with the same symbol check as within a base, over the whole of each
    PR; and the labels of the pairs where at most one side changes a shared file."""
    rows, apart = [], []
    for a, b in pairs:
        label = f"{a.label} ({lands_in(a, by_head)}) + {b.label} ({lands_in(b, by_head)})"
        mine, theirs = shared(sides.touched(a)), shared(sides.touched(b))
        if not mine or not theirs:
            apart.append(label)
            continue
        common = sides.touched(a) & sides.touched(b)
        both = shared(common)
        if both:
            cell = _files_cell(both, 4)
        else:
            cell = f"{a.label}: {_files_cell(mine, 2)}; {b.label}: {_files_cell(theirs, 2)}"
        conflicts = [path for path in textual(a.oid, b.oid) if path in common] if common else []
        rows.append(Row.of(label, conflicts, both_ways(sides.change(a), sides.change(b)), cell))
    return rows, apart


def _details(rows: list[Row]) -> None:
    for row in rows:
        if row.overlaps or row.notes:
            say()
            say(f"{row.check}:")
            for each in row.overlaps:
                say(f"- {describe(each)}")
            for each in row.notes:
                say(f"- note: {describe(each)}")


def report(base: str, prs: list[PullRequest], rows: list[Row]) -> None:
    tip = _sha(f"refs/remotes/{REMOTE}/{base}")
    say()
    say(f"### {base} ({REMOTE}/{base} at {tip[:10]}): {', '.join(p.label for p in prs)}")
    say()
    say("| check | textual | semantic |")
    say("|---|---|---|")
    for row in rows:
        textual_cell, semantic_cell = row.cells()
        say(f"| {row.check} | {textual_cell} | {semantic_cell} |")
    _details(rows)


def report_cross(bases: list[str], rows: list[Row], apart: list[str]) -> None:
    say()
    say(f"### across bases ({', '.join(bases)}): pairs that both change files under "
        f"{', '.join(SHARED_DIRS)} or {', '.join(SHARED_FILES)} (textual: the files both change)")  # fmt: skip
    if rows:
        say()
        say("| check | shared files | textual | semantic |")
        say("|---|---|---|---|")
        for row in rows:
            textual_cell, semantic_cell = row.cells()
            say(f"| {row.check} | {row.shared} | {textual_cell} | {semantic_cell} |")
    if apart:
        say()
        say(f"no shared file on both sides, not compared: {'; '.join(apart)}")
    _details(rows)


@in_one_run
def check(numbers: list[int], base: str | None = None, trial: bool = False) -> int:
    say("merge-check" + (" --trial" if trial else ""))
    if trial:
        return run_trial(numbers, base)
    fetch()
    found = everyone = open_prs()
    if numbers:
        known = {pr.number: pr for pr in found}
        missing = [n for n in numbers if n not in known]
        if missing:
            raise Failure(f"not open PRs: {', '.join(f'#{n}' for n in missing)}")
        found = [known[n] for n in numbers]
        elsewhere = [f"{pr.label} targets {pr.base}" for pr in found if base and pr.base != base]
        if elsewhere:
            raise Failure(f"{', '.join(elsewhere)}, not {base}: leave out --base or name only PRs into {base}")
    if base:
        found = [pr for pr in found if pr.base == base]
    if not found:
        ok("no open PRs to check" + (f" into {base}" if base else ""))
        return 0
    groups: dict[str, list[PullRequest]] = {}
    for pr in found:
        ensure_head(pr)
        groups.setdefault(pr.base, []).append(pr)
    ok(f"{len(found)} open PRs: " + ", ".join(f"{b} ({len(p)})" for b, p in groups.items()))
    sides = Sides()
    conflicts = overlapping = total = 0
    unchecked: list[str] = []
    for name, prs in groups.items():
        if not _sha(f"refs/remotes/{REMOTE}/{name}"):
            unchecked += [p.label for p in prs]
            warn(f"{REMOTE}/{name} is gone (a merged parent?): {', '.join(p.label for p in prs)} not checked; "
                 f"retarget them (gh pr edit <pr> --base <its base>) and run merge-check again")  # fmt: skip
            continue
        rows = check_group(name, prs, sides)
        report(name, prs, rows)
        total += len(rows)
        conflicts += sum(1 for r in rows if r.conflicts)
        overlapping += sum(1 for r in rows if r.overlaps)
    # Across bases: the checked PRs whose base is on origin, with every open PR into another base that is.
    present = {name for name in {pr.base for pr in everyone} if _sha(f"refs/remotes/{REMOTE}/{name}")}
    pairs = cross_pairs([pr for pr in found if pr.base in present], [pr for pr in everyone if pr.base in present])
    crossed = False
    if pairs:
        checked = {pr.number for pr in found}
        for pr in {p.number: p for pair in pairs for p in pair if p.number not in checked}.values():
            ensure_head(pr)
        by_head = {pr.head: pr for pr in everyone}
        rows, apart = check_cross(pairs, sides, by_head)
        report_cross(sorted({root_base(pr, by_head) for pair in pairs for pr in pair}), rows, apart)
        total += len(rows)
        conflicts += sum(1 for r in rows if r.conflicts)
        overlapping += sum(1 for r in rows if r.overlaps)
        crossed = any(r.conflicts or r.overlaps for r in rows)
    say()
    verdict = f"{conflicts} textual conflicts and {overlapping} overlaps in {total} checks"
    if unchecked:
        verdict += f"; not checked: {', '.join(unchecked)}"
    if conflicts or overlapping or unchecked:
        say(f"merge-check: {verdict}. Order the merges so the side that removes or changes a symbol goes first and "
            "the other is rebased on it, or run merge-check --trial <pr>... to see whether verify stays green.")
        if crossed:
            say("Across bases: name the pair on both tracks' plan issues; the PR into main merges first (merge <pr> "
                "--base main through its gate, or a human for the gate's exceptions: meanwhile hold the milestone's "
                "PR and merge the rest of the wave), the milestone takes main in (merge --sync-main) and its PR is "
                "rebased on that before it merges.")  # fmt: skip
        return 1
    say(f"merge-check: clean ({verdict})")
    return 0


# --- scratch worktrees, verify, trial ---------------------------------------------------------------------------------


def clean_rows_counted(lines: list[str]) -> list[str]:
    """merge-check's quiet lines (#572): in each table the rows whose textual and semantic cells are both `clean` are
    counted on a line after it, not listed; a table with no other row is that one line; the `ok` progress lines go."""
    out: list[str] = []
    i = 0
    while i < len(lines):
        if not lines[i].startswith("|"):
            if not lines[i].startswith("  ok    "):
                out.append(lines[i])
            i += 1
            continue
        j = i
        while j < len(lines) and lines[j].startswith("|"):
            j += 1
        head, rows = lines[i : i + 2], lines[i + 2 : j]
        flagged = [row for row in rows if [cell.strip() for cell in row.strip("|").split("|")[-2:]] != ["clean"] * 2]
        clean = len(rows) - len(flagged)
        if flagged:
            out += head + flagged
            if clean:
                out.append(f"{clean} more clean (--verbose lists them)")
        else:
            out.append(f"{clean} check{'s' if clean != 1 else ''}, all clean (--verbose lists them)")
        i = j
    return out


def check_command(numbers: list[int], base: str | None = None, trial: bool = False, verbose: bool = False) -> int:
    """`merge-check`: check, quiet unless verbose (#572); the verdict and the line after it (across bases) always."""
    which = "-".join(str(n) for n in sorted(numbers)) or "all"  # runs that overlap each get their own log
    log_name = "merge-check-" + (which if len(which) <= 40 else "many")
    return quiet(
        "merge-check", lambda: check(numbers, base, trial), verbose, brief=clean_rows_counted, keep_end=2, log_name=log_name
    )


def _remove(path: Path) -> None:
    res = _git("worktree", "remove", "--force", str(path), timeout=REMOVE_TIMEOUT)
    if res.rc != 0 or res.timed_out:
        shutil.rmtree(path, ignore_errors=True)
        _git("worktree", "prune")
    if path.exists():
        warn(f"could not remove the scratch worktree {path} (a program still has it open): delete it, then "
             "git worktree prune")  # fmt: skip
    else:
        ok(f"removed the scratch worktree {path.name}")


@contextmanager
def scratch_worktree(commit: str, label: str) -> Iterator[Path]:
    """A detached worktree at commit under tools/out/merge/ (gitignored; tools/out/.gdignore keeps the editor of this
    checkout from importing it), removed afterwards whatever happened in it, with the user:// folder its Godot runs
    made in the app-data folder (a new one each time: the name hashes the tree's path, #233). A tree that stays (a
    program still has it open) keeps its folder too, as in mutants: finished by hand, it would make a new one."""
    if SCRATCH.parent == OUT:
        ensure_out()
    SCRATCH.mkdir(parents=True, exist_ok=True)
    path = Path(tempfile.mkdtemp(prefix=f"{label}-", dir=SCRATCH))
    res = _git("worktree", "add", "--detach", str(path), commit, timeout=REMOVE_TIMEOUT)
    if res.rc != 0 or res.timed_out:
        shutil.rmtree(path, ignore_errors=True)
        raise Failure(f"git worktree add failed: {res.out.strip()[-600:]}")
    ok(f"scratch worktree {path.relative_to(SCRATCH.parent).as_posix()} at {commit[:10]}")
    try:
        yield path
    finally:
        user = worktree_user_dir(path)  # read while the tree's .git file and project.godot are there
        _remove(path)
        if user is not None and not path.exists() and remove_own_user_dir(user):
            ok(f"removed its user:// folder {user.name}")


def verify_in(path: Path, log: str) -> Result:
    """The merged tree's own plain `verify`: the fast verify (lint and check); the tests run on CI."""
    say(f"verify on the merged tree (log: tools/out/logs/{log}.log)")
    return run(
        [sys.executable, str(path / "tools" / "run.py"), "verify"], cwd=path, timeout=VERIFY_TIMEOUT, log=log, echo=True
    )


def keep_reports(path: Path, log: str) -> str:
    """Copies the merged tree's logs and GdUnit reports out of the scratch worktree before it is removed, so a red
    verify can be read afterwards; the kept folder, relative to the checkout."""
    kept = SCRATCH.parent / "merge-logs" / log
    shutil.rmtree(kept, ignore_errors=True)
    for name in ("logs", "gdunit"):
        source = path / "tools" / "out" / name
        if source.is_dir():
            shutil.copytree(source, kept / name, dirs_exist_ok=True, ignore_dangling_symlinks=True)
    where = (kept.relative_to(ROOT) if kept.is_relative_to(ROOT) else kept).as_posix()
    say(f"kept the merged tree's logs and reports in {where}")
    return where


def _merge_into(path: Path, commit: str, message: str, what: str) -> str:
    """merge --no-ff in the scratch worktree; the merge commit's hash, or a Failure naming the conflicts."""
    res = _git("merge", "--no-ff", "-m", message, commit, cwd=path)
    if res.rc != 0 or res.timed_out:
        conflicts = _git("diff", "--name-only", "--diff-filter=U", cwd=path).out.split()
        raise Failure(
            f"{what} does not merge cleanly: "
            + (", ".join(conflicts) if conflicts else res.out.strip()[-400:])
            + ". Nothing was pushed."
        )
    sha = _out("rev-parse", "HEAD", cwd=path).strip()
    ok(f"merged {what} -> {sha[:10]}")
    return sha


def run_trial(numbers: list[int], base: str | None) -> int:
    if not numbers:
        raise Failure("--trial needs the PRs to merge, in order: merge-check --trial 153 154")
    prs = [pr_view(n) for n in numbers]
    closed = [pr.label for pr in prs if pr.state != "OPEN"]
    if closed:
        raise Failure(f"not open: {', '.join(closed)}")
    base = base or prs[0].base
    fetch()
    for pr in prs:
        ensure_head(pr)
        if pr.base != base:
            warn(f"{pr.label} targets {pr.base}, not {base}; merged onto {base} anyway")
    tip = _sha(f"refs/remotes/{REMOTE}/{base}")
    if not tip:
        raise Failure(f"{REMOTE}/{base} not found after the fetch")
    order = " + ".join(pr.label for pr in prs)
    started = time.monotonic()
    try:
        with scratch_worktree(tip, "trial") as path:
            for pr in prs:
                _merge_into(path, pr.oid, merge_message(pr), pr.label)
            result = verify_in(path, "merge-trial")
            if result.rc != 0 or result.timed_out:
                keep_reports(path, "merge-trial")
    except Failure as exc:
        bad(str(exc))
        say(f"trial: {base} + {order}: does not merge")
        return 1
    seconds = time.monotonic() - started
    passed = result.rc == 0 and not result.timed_out
    say(f"trial: {base} + {order}: verify {'passed' if passed else 'FAILED'} in {seconds:.0f} s")
    return 0 if passed else 1


# --- merge into a release branch --------------------------------------------------------------------------------------


def _cwd() -> Path:
    return Path.cwd()


def refuse_task_checkout() -> None:
    """merge runs from the main checkout or the release worktree, never from a task's checkout."""
    for where in dict.fromkeys([Path(REPO), _cwd()]):
        res = subprocess.run(
            ["git", "rev-parse", "--show-toplevel"], cwd=where, capture_output=True, timeout=60, stdin=subprocess.DEVNULL
        )
        if res.returncode != 0:
            continue
        top = res.stdout.decode().strip()
        branch = subprocess.run(
            ["git", "symbolic-ref", "--quiet", "--short", "HEAD"], cwd=top, capture_output=True, timeout=60,
            stdin=subprocess.DEVNULL,
        ).stdout.decode().strip()  # fmt: skip
        if TASK_WORKTREE_RE.search(top) or TASK_BRANCH_RE.match(branch):
            raise Failure(
                f"{top} is a task's checkout ({branch or 'its worktree'}): run merge from the main checkout or your "
                "release worktree. Nothing was changed."
            )


def refuse_base(base: str, sync_main: bool = False) -> None:
    release = base.startswith("release/") and base != "release/"
    if sync_main and not release:
        raise Failure(f"--sync-main goes only into a release branch (release/<x>), not {base}. Nothing was changed.")
    if not release and base != "main":
        raise Failure(
            f"merge goes only into a release branch (release/<x>) or, through its gate, into main; not {base} "
            "(docs/AGENT_WORKFLOW.md §10). Nothing was changed."
        )


def _push(sha: str, base: str) -> None:
    res = _git("push", REMOTE, f"{sha}:refs/heads/{base}")
    CACHE.moved()  # a push moves the remote-tracking ref, accepted or not
    for line in res.lines:
        if line.strip():
            say(f"        {line.rstrip()}")
    if res.rc != 0 or res.timed_out:
        raise Failure(
            f"the push of {sha[:10]} to {base} was rejected, usually because {REMOTE}/{base} moved since the fetch "
            "(another merge): nothing changed there; run merge again."
        )
    ok(f"pushed {sha[:10]} to {REMOTE}/{base}")


def _confirm(number: int) -> bool:
    """Whether GitHub shows the PR merged after the push. A failed `gh pr view` (a network blip, a rate limit) counts
    as "not yet": the push already happened, so merge must not exit 1, which means nothing was pushed."""
    for attempt in range(CONFIRM_TRIES):
        try:
            if pr_view(number).state == "MERGED":
                return True
        except Failure:
            pass
        if attempt + 1 < CONFIRM_TRIES:
            time.sleep(CONFIRM_WAIT)
    return False


@in_one_run
def merge(number: int | None, base: str, sync_main: bool = False, dry_run: bool = False, repo: str = "game") -> int:
    say(f"merge {'--sync-main' if sync_main else f'#{number}'}" + (f" --repo {repo}" if repo != "game" else "")
        + f" --base {base}" + (" --dry-run" if dry_run else ""))  # fmt: skip
    if (number is None) == (not sync_main):
        raise Failure("name one PR (merge 154 --base release/m5) or --sync-main, not both or neither")
    if repo == "art":
        if sync_main or base != "main":
            raise Failure("--repo art merges one PR into the art repo's main only (merge 415 --repo art --base main). "
                          "Nothing was changed.")  # fmt: skip
        if not dry_run:
            refuse_task_checkout()
        assert number is not None
        from . import merge_art

        return merge_art.merge_pr(number, dry_run)
    if repo != "game":
        raise Failure(f"--repo is game or art, not {repo}. Nothing was changed.")
    refuse_base(base, sync_main)
    if not dry_run:
        refuse_task_checkout()  # a dry run changes nothing but the remote-tracking refs
    if sync_main:
        return _sync_main(base, dry_run)
    assert number is not None
    if base == "main":
        return _merge_main(number, dry_run)
    pr = pr_view(number)
    if pr.state == "MERGED":
        fetch()
        say(f"wave: #{number} ({pr.head}) was already merged into {pr.base}; fetched only")
        return 0
    if pr.state != "OPEN":
        raise Failure(f"#{number} is {pr.state.lower()}, not open. Nothing was changed.")
    if pr.base != base:
        raise Failure(f"#{number} targets {pr.base}, not {base}. Nothing was changed.")
    if pr.draft:
        raise Failure(f"#{number} is a draft. Nothing was changed.")
    problems = ci_problems(number)
    if problems:
        raise Failure(f"#{number}'s CI is not green: {'; '.join(problems)}. Nothing was changed.")
    ok(f"#{number}: open into {base}, CI green")
    fetch()
    if _sha(f"refs/remotes/{REMOTE}/{pr.head}") != pr.oid:
        raise Failure(f"{REMOTE}/{pr.head} is not at the PR's head {pr.oid[:10]} (it moved): run merge again")
    tip = _sha(f"refs/remotes/{REMOTE}/{base}")
    if not tip:
        raise Failure(f"{REMOTE}/{base} not found after the fetch")
    if _is_ancestor(pr.oid, tip):
        raise Failure(f"{REMOTE}/{base} already has #{number}'s head {pr.oid[:10]}; check gh pr view {number}")
    gate = "CI green on an up-to-date head"
    if not _is_ancestor(tip, pr.oid):
        why = behind_reason(pr, base, tip, mergeable_state(pr))
        if why:
            raise Failure(f"#{number} is {why}. Nothing was changed.")
        gate = f"CI green, {behind_note(pr, base, tip)}"
    art = art_tests_refusal(pr, tip)
    if art:
        raise Failure(f"#{number}: {art}. Nothing was changed.")
    if dry_run:
        say(f"gate: #{number} would merge into {base} through GitHub ({gate}, no local verify)")
        return 0
    moved = base_moved(base, tip)
    if moved:
        raise Failure(f"{moved}: #{number} is behind it now. Nothing was merged; run merge again.")
    ok(f"#{number}: the gate passed; merging through GitHub at {pr.oid[:10]}")
    sha, confirmed = _merge_on_github(pr)
    if not confirmed:
        warn(f"GitHub does not show #{number} merged yet: check gh pr view {number} --json state")
    say(
        f"wave: merged #{number} ({pr.head}) into {base} as {sha[:12] or '?'} through GitHub; gate: {gate}, no local "
        "verify (CI tests the push)"
        + ("" if confirmed else "; GitHub did not show it merged yet")
    )
    return 0


def merge_command(
    number: int | None,
    base: str,
    sync_main: bool = False,
    dry_run: bool = False,
    verbose: bool = False,
    repo: str = "game",
) -> int:
    """`merge`: merge, quiet unless verbose (#572): without its `ok` progress lines; the `wave:` line always, then the
    path of the log (merge-<pr>-output.log, an art PR's merge-art-<pr>-output.log: managers merging at once each keep
    their own)."""
    log_name = f"merge-{'art-' if repo == 'art' else ''}{number}" if number is not None else "merge-sync"
    return quiet(
        "merge",
        lambda: merge(number, base, sync_main, dry_run, repo),
        verbose,
        brief=without_ok,
        keep_end=1,
        log_name=log_name,
    )


def _sync_main(base: str, dry_run: bool = False) -> int:
    fetch()
    tip, main = _sha(f"refs/remotes/{REMOTE}/{base}"), _sha(f"refs/remotes/{REMOTE}/main")
    if not tip or not main:
        raise Failure(f"{REMOTE}/{base} or {REMOTE}/main not found after the fetch")
    if _is_ancestor(main, tip):
        say(f"wave: {base} already has main at {main[:12]}; nothing to merge")
        return 0
    if dry_run:
        say(f"gate: main ({main[:10]}) would merge into {base}: merge --no-ff in a scratch worktree, then the push")
        return 0
    message = f"Merge branch 'main' into {base}"
    with scratch_worktree(tip, "merge-sync-main") as path:
        sha = _merge_into(path, main, message, f"main ({main[:10]})")
        _push(sha, base)
    say(f"wave: merged main ({main[:12]}) into {base} as {sha[:12]}; no local verify (CI tests the push)")
    return 0


# --- merge into main through GitHub (#300) ----------------------------------------------------------------------------


def gh_user() -> str:
    """The account gh runs as."""
    return str(gh_json("api", "user").get("login", ""))


def strip_comments(body: str) -> str:
    """The PR body without its HTML comments (the template's hints are no answers nor approvals)."""
    return COMMENT_RE.sub("", body or "").replace("\r\n", "\n")


def changed_paths(fork: str, head: str) -> list[tuple[str, str]]:
    """(status letter, path) of each file the head changes since its fork; a rename is a delete and an add."""
    out = _fact("name-status", (fork, head), lambda: _out(
        "-c", "core.quotePath=false", "diff", "--name-status", "--no-renames", fork, head, "--"))  # fmt: skip
    found = []
    for line in out.split("\n"):
        status, _, path = line.partition("\t")
        if path:
            found.append((status[:1], path))
    return found


def exception_reasons(paths: list[tuple[str, str]], body: str, head: str) -> list[str]:
    """The gate's exceptions (the engineer's answer 1 on #300, its content area by #563) in the paths a PR changes,
    given its body (comments stripped). The engineer's approval line clears the content area and ADRs; a milestone's
    closing PR (head `release/*`) needs that line as the engineer's go, which clears its provisional content and
    decisions too; nothing clears the permission and safety files."""
    text = strip_comments(body)
    approved = bool(APPROVAL_RE.search(text))
    closing = head.startswith("release/")
    content = [p for _, p in paths if p.startswith(CONTENT_PREFIXES) or p in CONTENT_FILES]
    safety = [p for _, p in paths if p.startswith(SAFETY_PREFIXES) or SAFETY_RE.match(p) or p in SAFETY_FILES]
    adrs = [(s, p) for s, p in paths if p.startswith(ADR_PREFIX)]
    reasons = []
    if closing and not approved:
        reasons.append(
            f"a milestone's closing PR ({head}) merges after the engineer's go: an \"Approved by the engineer: "
            "<GitHub link>\" line in the body"
        )
    if content and not approved:
        reasons.append(
            f"the content area ({_files_cell(content, 3)}) without an \"Approved by the engineer: <GitHub link>\" "
            "line in the body"
        )
    if safety:
        reasons.append(f"permission and safety files ({_files_cell(safety, 3)}): the engineer merges these")
    if adrs and not approved:
        kinds = {"A": "new", "D": "deleted"}
        listed = ", ".join(f"{p} ({kinds.get(s, 'changed')})" for s, p in adrs[:3]) + (" ..." if len(adrs) > 3 else "")
        reasons.append(f"ADRs {listed} without an \"Approved by the engineer: <GitHub link>\" line in the body")
    return reasons


def open_needs(body: str) -> list[str]:
    """What keeps the "Needs the engineer" sections of a PR body (comments stripped) from being answered: each
    top-level numbered or bulleted item, or sub-label question (a sub-heading or bold label with no item under it),
    whose block has no "Answered: <GitHub link>"; a section with text but no items; a bold or plain section that ends
    at once on a bold label, and the phrase with no section to read (fail closed). "None", "nothing" or an empty
    section pass."""
    lines = strip_comments(body).split("\n")
    problems: list[str] = []
    found = False
    i = 0
    while i < len(lines):
        label = None if _is_wrapped_prose(lines, i) else NEEDS_LABEL_RE.match(lines[i].strip())
        i += 1
        if not label:
            continue
        found = True
        heading = HEADING_RE.match(lines[i - 1].strip())
        level = len(heading.group(1)) if heading else 0
        section = [label.group(1).strip(" \t*_:")]
        # Whether the last block is a top-level item, as _unanswered splits them (the label's rest may be one).
        in_item = bool(ITEM_RE.match(section[0]))
        while i < len(lines) and not _ends_needs(lines[i], level, in_item):
            if ITEM_RE.match(lines[i]):
                in_item = True
            elif _is_label(lines[i], in_item):
                in_item = False
            section.append(lines[i])
            i += 1
        if i < len(lines) and not level and not "".join(section).strip() and BOLD_LINE_RE.match(lines[i].strip()):
            problems.append(
                f"the \"Needs the engineer\" section ends at once on \"{lines[i].strip()}\": cannot read it; write "
                "its items as a numbered list, or \"None\""
            )
            continue
        problems += _unanswered(section)
    if not found and "Needs the engineer" in strip_comments(body):
        problems.append(
            "\"Needs the engineer\" is mentioned but no section starts with it (a heading, a bold label or a line of "
            "its own): cannot read it"
        )
    return problems


def _is_wrapped_prose(lines: list[str], i: int) -> bool:
    """Whether line i, "Needs the engineer" with nothing marking it as a label, is the wrapped text of a list item
    (#1808). It must read as the end of a sentence that began above it: PROSE_NEEDS_RE (no heading, no bold, not the
    bare phrase, no words of a request), a line above that is no title and does not end a sentence, and that line in a
    list item whose marker is less indented, with no blank line between. And what follows must be something else, not
    the section's content (_starts_afresh). Anything less clear stays a label, so the section fails closed; a false
    refusal costs a reworded line."""
    if not i or not _indent(lines[i]) or not PROSE_NEEDS_RE.match(lines[i].strip()):
        return False
    item_text = ITEM_RE.match(lines[i - 1].strip())
    above = item_text.group(1).strip() if item_text else lines[i - 1].strip()
    if _is_label(above, False) or above.rstrip(" \t*_`)\"'").endswith((".", "!", "?", ":")):
        return False
    for text in reversed(lines[:i]):
        if ITEM_RE.match(text.strip()):
            return _indent(text) < _indent(lines[i]) and _starts_afresh(lines[i + 1 :], lines[:i])
        if not text.strip() or not _indent(text):
            return False
    return False


def _starts_afresh(after: list[str], above: list[str]) -> bool:
    """Whether the lines after a list item's last line (`above`: the lines up to it) clearly leave it: the body's end;
    right below, the next item of its list or of one around it; or, there or after a blank line, an unindented heading
    or bold label. What it opens (a heading alone, else all up to and with the next unindented heading) must hold no
    question mark, no numbered label (NUMBERED_LABEL_RE), no list that starts at 1 and no marker those lists lack."""
    k = next((n for n, text in enumerate(after) if text.strip()), -1)
    if k < 0:
        return True
    lists = _open_lists(above)
    for text in after[k:]:
        line = text.strip()
        if "?" in line or NUMBERED_LABEL_RE.match(line) or re.match(r"1[.)]\s", line):
            return False
        if ITEM_RE.match(line) and _marker(line) not in lists.values():
            return False
        if HEADING_RE.match(text):
            break
    first = after[k]
    if ITEM_RE.match(first.strip()):
        return k == 0 and lists.get(_indent(first)) == _marker(first)
    return not _indent(first) and _is_label(first, False)


def _open_lists(above: list[str]) -> dict[int, str]:
    """The marker of the last item of `above` and of each item around it, by indentation."""
    lists: dict[int, str] = {}
    for text in reversed(above):
        if ITEM_RE.match(text.strip()):
            if not lists or _indent(text) < min(lists):
                lists[_indent(text)] = _marker(text)
        elif text.strip() and not _indent(text):
            break
    return lists


def _marker(item: str) -> str:
    """The kind of a list item's marker: its bullet, or what follows its number."""
    return item.strip().lstrip("0123456789")[0]


def _ends_needs(line: str, level: int, in_item: bool) -> bool:
    """Whether a line ends a "Needs the engineer" section that started as a heading of `level` (0: a bold or plain
    label, which a sub-label ends: a heading, or a bold line unless it is indented inside an item, `in_item`)."""
    if NUMBERED_LABEL_RE.match(line.strip()):
        return False
    heading = HEADING_RE.match(line.strip())
    if level:
        return bool(heading) and len(heading.group(1)) <= level
    return _is_label(line, in_item)


def _is_label(line: str, in_item: bool) -> bool:
    """Whether a section line is a sub-label: a heading or a bold-only line, but an indented bold line inside a
    top-level item (its "**Recommended (b).**") is part of that item (#417)."""
    if HEADING_RE.match(line.strip()):
        return True
    return bool(BOLD_LINE_RE.match(line.strip())) and not (in_item and line[:1].isspace())


def _unanswered(section: list[str]) -> list[str]:
    """The problems of one section's lines (the label's own rest first): blocks start at a top-level item or a
    sub-label; a sub-label followed by an item only groups, otherwise it is a question unless it is empty and
    unnumbered or says "None"."""
    blocks: list[tuple[str, list[str]]] = []  # ("intro" | "item" | "label", lines)
    for line in section:
        if ITEM_RE.match(line):  # top level: no indentation
            blocks.append(("item", [line]))
        elif _is_label(line, bool(blocks) and blocks[-1][0] == "item"):
            blocks.append(("label", [line]))
        elif blocks:
            blocks[-1][1].append(line)
        elif line.strip():
            blocks.append(("intro", [line]))
    questions: list[list[str]] = []
    for k, (kind, block) in enumerate(blocks):
        if kind == "item":
            questions.append(block)
        elif kind == "label":
            text = " ".join(line.strip() for line in block[1:] if line.strip())
            grouping = k + 1 < len(blocks) and blocks[k + 1][0] == "item"
            if not grouping and (text or NUMBERED_LABEL_RE.match(block[0].strip())) and not NONE_RE.match(text):
                questions.append(block)
    if not questions:
        text = " ".join(line.strip() for kind, block in blocks if kind == "intro" for line in block if line.strip())
        if text and not NONE_RE.match(text) and not any(kind == "label" for kind, _ in blocks):
            return [
                "a \"Needs the engineer\" section with text but no numbered or \"-\" items: write each item on its own "
                "line, or \"None\""
            ]
        return []
    problems = []
    for number, block in enumerate(questions, 1):
        if not ANSWERED_RE.search("\n".join(block)):
            first = block[0].strip()
            match = ITEM_RE.match(first)
            words = (match.group(1) if match else first.lstrip("#")).replace("*", "").replace("__", "").split()
            if words and re.fullmatch(r"\d+[.)]?", words[0]) and not match:
                words = words[1:]
            problems.append(f"item {number} (\"{' '.join(words[:8])}\") has no \"Answered: <GitHub link>\"")
    return problems


def gate_notes(pr: PullRequest) -> list[str]:
    """merge-check's rows that involve the PR, and PRs stacked on it, as notes that never refuse: with an up-to-date
    head the merged tree is the one CI tested, and a flagged partner is behind main afterwards, so the gate refuses it
    until its re-publish (and CI) tests the pair. Across bases the milestone takes main in next (§7.1)."""
    notes: list[str] = []
    everyone = open_prs()
    for other in everyone:
        if other.base == pr.head and other.number != pr.number:
            notes.append(
                f"{other.label} is stacked on it: GitHub retargets it to main when this merge deletes {pr.head}; a "
                f"running workflow started with --base {pr.head} is relaunched with base main once it ends"
            )
    present = [p for p in everyone if p.number != pr.number and _sha(f"refs/remotes/{REMOTE}/{p.base}")] + [pr]
    try:
        sides = Sides()
        by_head = {p.head: p for p in present}
        for other in present:
            if other.number == pr.number or other.base != "main":
                continue
            ensure_head(other)
            row = Row.of(f"{pr.label} + {other.label}", textual(pr.oid, other.oid),
                         both_ways(sides.change(pr), sides.change(other)))  # fmt: skip
            if row.conflicts or row.overlaps:
                notes.append(
                    f"merge-check: {row.check}: {'; '.join(c for c in row.cells() if c != 'clean')}: after this "
                    f"merge {other.label} is behind main and needs a rebase with its conflict resolved (a plain publish would stay red)"
                )
        for a, b in cross_pairs([pr], present):
            other = b if a.number == pr.number else a
            ensure_head(other)
            rows, _ = check_cross([(a, b)], sides, by_head)
            for row in rows:
                if row.conflicts or row.overlaps:
                    notes.append(
                        f"merge-check across bases: {row.check}: {'; '.join(c for c in row.cells() if c != 'clean')}:"
                        f" after this merge, merge --sync-main --base {root_base(other, by_head)}, then rebase "
                        f"{other.label} before it merges"
                    )
    except Failure as exc:
        notes.append(f"merge-check could not compare it with the open PRs: {exc}")
    return notes


def main_gate(pr: PullRequest) -> tuple[list[str], list[str], str]:
    """(refusals, notes, origin/main's tip at the fetch) for a merge of an open PR into main. Every refusal is
    collected, so a dry run shows the whole verdict."""
    view = gh_json("pr", "view", str(pr.number), "--json", GATE_FIELDS)
    reasons = _who_refusals(pr, view)
    problems = ci_problems(pr.number)
    if problems:
        reasons.append(f"CI is not green on its head: {'; '.join(problems)}")
    if view.get("mergeable") == "CONFLICTING":
        reasons.append("GitHub says it is not mergeable (a conflict with main): rebase it with publish")
    fetch()
    ensure_head(pr)
    if _sha(f"refs/remotes/{REMOTE}/{pr.head}") != pr.oid:
        reasons.append(f"{REMOTE}/{pr.head} is not at the PR's head {pr.oid[:10]} (it moved): run merge again")
    tip = _sha(f"refs/remotes/{REMOTE}/main")
    if not tip:
        raise Failure(f"{REMOTE}/main not found after the fetch")
    if not _is_ancestor(tip, pr.oid):
        why = behind_reason(pr, "main", tip, mergeable_state(pr, str(view.get("mergeable") or "")))
        if why:
            reasons.append(why)
    reasons += _content_refusals(pr, view, tip)
    art = art_tests_refusal(pr, tip)
    if art:
        reasons.append(art)
    return reasons, gate_notes(pr), tip


def art_tests_refusal(pr: PullRequest, tip: str) -> str:
    """"" unless the head changes, since its fork from the base at tip, a file of the nightly `lfs` job (its art or one
    of its suites) and has no green result of that job's suites on the real LFS content (#1809, lfs_suites), or is
    behind a base that changed such files too: no CI runs the two together, so the pair would first meet at night. Not
    among standing_refusals: a publish gives the result."""
    fork = _merge_base(tip, pr.oid)

    def touched(head: str) -> list[str]:
        paths = [path for _, path in changed_paths(fork, head)]
        return cast(
            "list[str]", _fact("lfs-touched", (fork, head), lambda: lfs_suites.touched_at(_git, fork, head, paths))
        )

    try:
        mine = touched(pr.oid)
        if fork != tip:  # the base's lists since then: art that a new suite there covers
            late = lfs_suites.lists_at(_git, tip).touched(p for _, p in changed_paths(fork, pr.oid))
            mine = mine + [path for path in late if path not in mine]  # a copy: touched() keeps its list for the run
        if not mine:
            return ""
        theirs = touched(tip) if fork != tip else []
        if fork != tip:  # and the base's art that only the head's own new lists cover
            own = lfs_suites.lists_at(_git, pr.oid).touched(p for _, p in changed_paths(fork, tip))
            theirs = theirs + [path for path in own if path not in theirs]
        why = "" if theirs else lfs_suites.missing_result(gh, pr.oid, ENGINEER_LOGIN)
    except Failure as exc:
        return f"the art tests: {exc}"
    covered = f"it changes {_files_cell(mine, 3)}, which the art tests of {lfs_suites.WORKFLOW} cover, but "
    task = bool(TASK_BRANCH_RE.match(pr.head))
    alone = f"publish --art-tests --base {pr.base} in a clean checkout of its head"  # publish pushes task branches only
    if theirs:
        fix = "rebase it with publish" if task else f"merge --sync-main --base {pr.head}, then {alone}"
        return f"{covered}{pr.base} changed {_files_cell(theirs, 3)} since its fork: {fix}"
    if not why:
        return ""
    fix = "publish in its worktree (it runs them on the real LFS content and records the result)" if task else alone
    return f"{covered}{why}: run {fix}"


def behind_reason(pr: PullRequest, base: str, tip: str, mergeable: str) -> str:
    """"" when a head without the base's tip may merge anyway (#632, the gate into main and into a release branch, and
    merge-train's way): no path it changes since its fork is one the base changed since then, and GitHub reports it
    MERGEABLE; CI green on its head is the caller's own check, and CI runs on the base after the merge. Else why it is
    refused (#622): CI tested the head's own tree, not the tree that would land, which differs where it counts."""
    fork = _merge_base(tip, pr.oid)
    both = sorted({p for _, p in changed_paths(fork, pr.oid)} & {p for _, p in changed_paths(fork, tip)})
    if both:
        why = f"{base} changed {len(both)} of its files since its fork: {', '.join(both)}"
    elif mergeable != "MERGEABLE":
        why = f"GitHub does not report it MERGEABLE ({mergeable or 'no answer'})"
    else:
        return ""
    return (
        f"behind {base} ({REMOTE}/{base} {tip[:10]} is not in its head, so CI did not test the tree that would land)"
        f" and {why}: rebase it with publish (a semantic conflict: resolve it in the rebase) and wait for its CI"
    )


def behind_note(pr: PullRequest, base: str, tip: str) -> str:
    """The gate's words for a behind head that passed behind_reason, for the wave line."""
    n = _count_since(pr.oid, tip)
    return f"behind by {n} commit{'' if n == 1 else 's'}, no overlap: merged; CI runs on {base}"


def mergeable_state(pr: PullRequest, known: str = "") -> str:
    """GitHub's `mergeable` for the PR (MERGEABLE, CONFLICTING or UNKNOWN), asked again while GitHub still computes it
    (UNKNOWN or no answer) at most MERGEABLE_TRIES times."""
    state = known
    for attempt in range(MERGEABLE_TRIES):
        if state in ("MERGEABLE", "CONFLICTING"):
            break
        if attempt:
            time.sleep(MERGEABLE_WAIT)
        try:
            state = str(gh_json("pr", "view", str(pr.number), "--json", "mergeable").get("mergeable") or "")
        except Failure:
            state = ""
    return state


def base_moved(base: str, tip: str) -> str:
    """"" while origin's base is still at tip (the fetch the gate read), else what moved it, read again right before
    the merge: another merge landed after the gate, so the checked head is behind."""
    now = _out("ls-remote", REMOTE, f"refs/heads/{base}").split()
    if now and now[0] == tip:
        return ""
    return f"{REMOTE}/{base} moved since the fetch ({tip[:10]} -> {now[0][:10] if now else '?'})"


def standing_refusals(pr: PullRequest) -> list[str]:
    """The gate's refusals that neither a publish nor CI changes (the base, a draft, whose PR and session, the
    exceptions, "Needs the engineer"): merge-train reads them before it spends a verify on a PR the gate would refuse
    anyway (#387). The same checks as main_gate, which adds CI, GitHub's mergeable state and the head's place."""
    view = gh_json("pr", "view", str(pr.number), "--json", GATE_FIELDS)
    reasons = _who_refusals(pr, view)
    fetch()
    ensure_head(pr)
    tip = _sha(f"refs/remotes/{REMOTE}/main")
    if not tip:
        raise Failure(f"{REMOTE}/main not found after the fetch")
    return reasons + _content_refusals(pr, view, tip)


def _who_refusals(pr: PullRequest, view: dict[str, Any]) -> list[str]:
    n = pr.label
    reasons = []
    if pr.base != "main":
        reasons.append(f"{n} targets {pr.base}, not main")
    if pr.draft:
        reasons.append(f"{n} is a draft")
    author = str((view.get("author") or {}).get("login", ""))
    if author != ENGINEER_LOGIN:
        reasons.append(f"{n} is not authored by the engineer's account {ENGINEER_LOGIN} (author: {author or '?'}): "
                       "the designer's PRs go to the engineer")  # fmt: skip
    user = gh_user()
    if user != ENGINEER_LOGIN:
        reasons.append(f"gh runs as {user or '?'}, not the engineer's account {ENGINEER_LOGIN}: only the engineer's "
                       "sessions merge into main")  # fmt: skip
    return reasons


def _content_refusals(pr: PullRequest, view: dict[str, Any], tip: str) -> list[str]:
    """The exceptions in the paths the head changes since its fork from main at tip, and open "Needs the engineer"."""
    body = str(view.get("body") or "")
    fork = _merge_base(tip, pr.oid)
    reasons = exception_reasons(changed_paths(fork, pr.oid), body, pr.head)
    return reasons + [f"\"Needs the engineer\": {p}" for p in open_needs(body)]


def _merge_on_github(pr: PullRequest) -> tuple[str, bool]:
    """GitHub's merge commit of the PR (pinned to the head the gate checked) and whether GitHub shows it merged."""
    res = gh("pr", "merge", str(pr.number), "--merge", "--match-head-commit", pr.oid)
    if res.rc != 0 or res.timed_out:
        try:
            state = pr_view(pr.number).state
        except Failure:
            state = ""
        if state != "MERGED":
            raise Failure(
                f"GitHub refused the merge of {pr.label}: {res.out.strip()[-400:]}. Nothing was merged"
                + ("." if state == "OPEN" else f" unless GitHub shows it later: check gh pr view {pr.number}.")
            )
        warn(f"gh pr merge exited {res.rc}, but GitHub shows {pr.label} merged")
    confirmed = _confirm(pr.number)
    sha = ""
    try:
        merged = gh_json("pr", "view", str(pr.number), "--json", "mergeCommit").get("mergeCommit") or {}
        sha = str(merged.get("oid") or "")
    except Failure:
        pass
    fetch()
    return sha, confirmed


def _merge_main(number: int, dry_run: bool) -> int:
    pr = pr_view(number)
    if pr.state == "MERGED":
        fetch()
        say(f"wave: #{number} ({pr.head}) was already merged into {pr.base}; fetched only")
        return 0
    if pr.state != "OPEN":
        raise Failure(f"#{number} is {pr.state.lower()}, not open. Nothing was changed.")
    reasons, notes, tip = main_gate(pr)
    for note in notes:
        warn(f"gate: note: {note}")
    if reasons:
        for reason in reasons:
            bad(f"gate: refused: {reason}")
        say(f"gate: #{number} into main: refused ({len(reasons)} reason{'s' if len(reasons) > 1 else ''}); "
            "nothing was merged")  # fmt: skip
        return 1
    # The gate passed, so a head behind main passed behind_reason (#632).
    gate = "CI green on an up-to-date head"
    if not _is_ancestor(tip, pr.oid):
        gate = f"CI green, {behind_note(pr, 'main', tip)}"
    if dry_run:
        say(f"gate: #{number} would merge into main ({gate}, no exception, nothing open)")
        return 0
    moved = base_moved("main", tip)
    if moved:
        raise Failure(
            f"{moved}: #{number} is behind it now. Nothing was merged; run merge again (the gate checks what landed)."
        )
    ok(f"#{number}: the gate passed; merging through GitHub at {pr.oid[:10]}")
    sha, confirmed = _merge_on_github(pr)
    if not confirmed:
        warn(f"GitHub does not show #{number} merged yet: check gh pr view {number} --json state")
    say(
        f"wave: merged #{number} ({pr.head}) into main as {sha[:12] or '?'} through GitHub; gate: {gate}, no "
        "exception, nothing open"
        + (f"; {len(notes)} gate note{'s' if len(notes) > 1 else ''} above" if notes else "")
        + ("" if confirmed else "; GitHub did not show it merged yet")
    )
    return 0
