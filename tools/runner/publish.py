"""`publish`: rebase the current task branch on its base, verify it, and push it with --force-with-lease.

It verifies unless an identical tree was just verified green (#471): when, after the rebase, this checkout's newest
verify record passed at the same head, tree and runner, with a clean tree then and now, under wait.REUSE_MAX_AGE ago
(wait.reuse_refusal), publish says so and pushes on that record. A rebase that moved the branch changes the head, so
it verifies as always. CI still runs the full verify before any merge.

The only way the agent updates a pushed branch after a rebase (docs/decisions/2026-09-28-force-with-lease-on-task-
branches.md). The pre-push hook lets this one non-fast-forward push through because the runner marks it with
PRIME_GAME_PUBLISH=force-with-lease; a force push typed by hand has no marker and is blocked.

In an agent's shell (AGENT_ENV set, as for hostjoin's windows) its verify is `verify --changed` (#859): the lint
step lints the changed GDScript only; a human's publish lints every file, and CI's `verify --full` always does.

A design-only change (#1123, design_only.check: every changed path on .github/design-only-paths.txt) verifies with
doctor and lint only, no Godot check, as verify's fast run does for it.

A branch that changes art of the nightly `lfs` job, or one of its suites, runs those suites on this checkout's real LFS
content after the verify; pointer files or a red suite push nothing. The result goes on the pushed head as a commit
status, which the merge gate asks for (#1809, lfs_suites.py). Any other branch runs nothing more.

Its verify is quiet unless `--verbose` (#572): its red steps' failure lines and its summary; the whole output in
tools/out/logs/verify-output.log. Publish's own lines are few and print as before.
"""

from __future__ import annotations

import json
import os
import re
import shutil

from . import lfs_suites, verify, wait
from .common import AGENT_ENV, ROOT, Failure, Result, bad, must, ok, run, say, warn

REMOTE = "origin"
# The checkout publish works on (tests point it at a temp repo).
REPO = ROOT
TASK_BRANCH_RE = re.compile(r"^[a-z][a-z0-9]*/[0-9]+-[a-z0-9][a-z0-9._-]*$")
MARKER = {"PRIME_GAME_PUBLISH": "force-with-lease"}
TIMEOUT = 300


def _git(*args: str, env: dict[str, str] | None = None) -> Result:
    return run(["git", *args], timeout=TIMEOUT, env=env, cwd=REPO)


def gh_exe() -> str:
    exe = shutil.which("gh")
    if not exe:
        raise Failure("GitHub CLI (gh) not found: winget install --id GitHub.cli")
    return exe


def gh(*args: str) -> Result:
    """One gh call in the checkout (tests replace it)."""
    return run([gh_exe(), *args], timeout=60, cwd=REPO)


def art_tests(base: str | None = None) -> int:
    """`publish --art-tests`: only the art tests (lfs_suites) of what HEAD changes since its fork from the base, and
    their result on that commit, which origin must have. For a head publish does not push: a release branch's, or one
    merge-train pushed. No rebase, no verify, no push."""
    say("publish --art-tests")
    dirty = _git("status", "--porcelain", "--untracked-files=no").out.strip()
    if dirty:
        raise Failure(f"uncommitted changes; the result would not be the commit's:\n{dirty}")
    must(_git("fetch", "--prune", REMOTE), f"git fetch {REMOTE}")
    head = must(_git("rev-parse", "HEAD"), "reading HEAD")
    if not _git("for-each-ref", "--points-at", head, f"refs/remotes/{REMOTE}").out.strip():
        raise Failure(
            f"HEAD {head[:10]} is no branch's head on {REMOTE}: publish a task branch, or check out a pushed head"
        )
    fork = must(_git("merge-base", "HEAD", f"{REMOTE}/{base or 'main'}"), "finding the fork point")
    if not lfs_suites.needed(_git, fork, head):
        say(f"publish --art-tests: {head[:10]} changes nothing the art tests cover")
        return 0
    gh_exe()  # it records the result after the run
    art = lfs_suites.require_content(_git, REPO, fork)
    run_art(art, head, on_github=True)
    lfs_suites.record(gh, head, art)
    say("publish --art-tests: done")
    return 0


def run_art(art: lfs_suites.Lists, head: str, on_github: bool) -> None:
    """The art suites on this checkout, for the commit head; a Failure unless they are green and it is still there. Red
    on a commit GitHub has is recorded, over an earlier green of the same commit."""
    try:
        lfs_suites.run_suites(art)
    except lfs_suites.RedSuites as red:
        if on_github:
            try:
                refuse_moved(head)
                lfs_suites.record(gh, head, art, green=False)
            except Failure as exc:
                raise Failure(f"{red}; and an earlier green result of that commit may still stand: {exc}") from None
        raise
    refuse_moved(head)


def refuse_moved(head: str) -> None:
    """The art tests ran on what the checkout held: a Failure unless that is still the commit their result goes on."""
    now = _git("rev-parse", "HEAD").out.strip()
    dirty = _git("status", "--porcelain", "--untracked-files=no").out.strip()
    if now != head or dirty:
        raise Failure(f"the checkout changed while the art tests ran, so their result is not {head[:10]}'s: {dirty or now}")


def pr_base(branch: str) -> str | None:
    """The base branch of the open pull request for branch (a stacked PR's parent), or None."""
    exe = shutil.which("gh")
    if not exe:
        return None
    res = run([exe, "pr", "view", branch, "--json", "baseRefName,state"], timeout=60)
    if res.rc != 0:
        return None
    try:
        data = json.loads(res.out)
    except ValueError:
        return None
    return data.get("baseRefName") if data.get("state") == "OPEN" else None


def base_key(branch: str) -> str:
    """The git config key where `start --base` records a stacked task's parent."""
    return f"branch.{branch}.primeBase"


def tip_key(branch: str) -> str:
    """The parent commit this branch's own commits sit on: `rebase --onto` replays exactly those, without the reflog
    `--fork-point` needs (worktrees share the remote refs, and any prune deletes a gone parent's ref and reflog)."""
    return f"branch.{branch}.primeBaseTip"


def recorded_base(branch: str) -> str | None:
    return _git("config", "--get", base_key(branch)).out.strip() or None


def _sha(ref: str) -> str:
    return _git("rev-parse", "--verify", "--quiet", f"{ref}^{{commit}}").out.strip()


def _in(commit: str, ref: str) -> bool:
    return bool(commit) and _git("merge-base", "--is-ancestor", commit, ref).rc == 0


def was_local(branch: str, oid: str) -> bool:
    """oid is in the branch's history or was once its tip (reflog): the remote holds nothing the branch never had.
    A rebase or an amend keeps the old tips in the reflog, so publishing over them loses nothing."""
    if _git("merge-base", "--is-ancestor", oid, "HEAD").rc == 0:
        return True
    reflog = _git("reflog", "show", "--format=%H", f"refs/heads/{branch}").out.split()
    return oid in reflog


def reuse_refusal() -> str:
    """Why this checkout's newest verify record does not stand for a verify now, or "" when publish may push on it
    (wait.reuse_refusal on the record in verify.HISTORY and this checkout's head, tree, runner and status)."""

    def rev(spec: str) -> str | None:
        res = _git("rev-parse", spec)
        return res.out.strip() if res.rc == 0 and res.out.strip() else None

    dirty = bool(_git("status", "--porcelain", "--untracked-files=all").out.strip())
    facts = {"head": rev("HEAD"), "tree": None if dirty else rev("HEAD^{tree}"), "runner": rev("HEAD:tools/runner")}
    return wait.reuse_refusal(wait.newest_record(verify.HISTORY), facts, dirty, wait.utc_now())


def main(base: str | None = None, verbose: bool = False) -> int:
    say("publish")
    branch = _git("symbolic-ref", "--quiet", "--short", "HEAD").out.strip()
    if not TASK_BRANCH_RE.match(branch):
        raise Failure(
            f"the current branch '{branch or '(detached HEAD)'}' is not a task branch <area>/<n>-<slug>; "
            "publish pushes only the current task branch"
        )
    dirty = _git("status", "--porcelain", "--untracked-files=no").out.strip()
    if dirty:
        raise Failure(f"uncommitted changes; commit them first:\n{dirty}")

    asked = base
    parent = recorded_base(branch)
    tip = _git("config", "--get", tip_key(branch)).out.strip() if parent else ""
    if not _in(tip, "HEAD"):
        tip = ""  # the branch was rewritten by hand: --fork-point below, as for an unrecorded branch
    # Read before the prune below deletes it: the parent's tip as this checkout last saw it.
    stale = _sha(f"refs/remotes/{REMOTE}/{parent}") if parent else ""
    # --prune drops remote-tracking refs of deleted branches, so the lease below never expects a branch that is gone.
    must(_git("fetch", "--prune", REMOTE), f"git fetch {REMOTE}")
    # An open PR's base wins over the recorded parent: GitHub retargets it to main once the parent is merged.
    base = base or pr_base(branch)
    source, unstack = "", False
    if parent:
        live = _sha(f"refs/remotes/{REMOTE}/{parent}")
        # Only a task branch is a parent that is done once main has it. A long-lived base (release/m<k>, any name
        # outside <area>/<n>-<slug>) is in main right after it was created or fast-forwarded, and stays the base while
        # origin has it (#113).
        merged = bool(TASK_BRANCH_RE.match(parent)) and _in(live, f"{REMOTE}/main")
        # Without a usable recorded tip, a parent tip already in this branch still marks where its own commits begin.
        tip = tip or next((c for c in (live, stale) if _in(c, "HEAD")), "")
        if not base and live and not merged:
            base, source = parent, " (recorded by start --base)"
        elif (base or "main") == "main":
            # The parent is done: merged (its branch deleted or not) or, with --base main, the human says so.
            latest = live or stale or tip
            if not asked and not _in(latest, f"{REMOTE}/main"):
                raise Failure(
                    f"publish cannot confirm that the parent {parent} (recorded by start --base) was merged: its last "
                    f"known tip {latest[:10] or '(unknown)'} is not in {REMOTE}/main. Rebasing on main now could carry "
                    "its commits into this PR. Nothing was changed. Ask the human to check the parent's PR; if it was "
                    "merged, run publish --base main (it replays only this branch's own commits onto main)."
                )
            if tip and not _in(latest, f"{REMOTE}/main"):
                dropped = _git("log", "--oneline", f"{REMOTE}/main..{tip}").out.strip()
                warn(
                    f"--base main leaves out these commits of the parent {parent}, which {REMOTE}/main lacks (to keep "
                    f"them instead: git config --unset {base_key(branch)}, and the same for {tip_key(branch)}):\n"
                    + dropped
                )
            base, unstack = "main", True
        elif base == parent and merged:
            warn(f"the parent {parent} is merged but its branch remains: gh pr edit {branch} --base main")
    base = base or "main"
    upstream = f"{REMOTE}/{base}"
    must(_git("rev-parse", "--verify", "--quiet", f"refs/remotes/{upstream}"), f"finding {upstream}")
    ok(f"fetched {REMOTE}; base {upstream}{source}")
    onto = bool(tip) and (unstack or base == parent)
    fork = _git("merge-base", "HEAD", upstream).out.strip() if onto else ""
    if fork and fork != tip and _in(tip, fork):
        # The branch was rebased by hand on a newer upstream after the tip was recorded: the commits between the two
        # are upstream's own, and replaying them from the stale tip would stop on a conflict (#113).
        tip = fork

    before = must(_git("rev-parse", "HEAD"), "reading HEAD")
    remote_oid = _git("rev-parse", "--verify", "--quiet", f"refs/remotes/{REMOTE}/{branch}").out.strip()
    if remote_oid and not was_local(branch, remote_oid):
        raise Failure(
            f"{REMOTE}/{branch} has commits this branch never had (a suggestion committed on GitHub, \"Update "
            "branch\", or a push from the other machine). The lease push would delete them, so publish stopped "
            f"before changing anything. Ask the human; usually: git merge {REMOTE}/{branch}, then publish again."
        )

    # After a stacked parent was rebased or amended, replay only this branch's own commits onto it: the ones after the
    # recorded parent commit (--onto), else after the fork point that the upstream's reflog shows (--fork-point).
    # HEAD already holds the upstream's tip (a branch that took main or the base in by a merge, #694): there is
    # nothing to replay, and a rebase would drop its merges and replay the merged-in commits as the branch's own.
    # Not when --onto must leave out a parent's commits that the upstream lacks (the tip is not in the upstream).
    if not (_in(upstream, "HEAD") and (not onto or _in(tip, upstream))):
        res = _git("rebase", "--onto", upstream, tip) if onto else _git("rebase", "--fork-point", upstream)
        if res.rc != 0 or res.timed_out:
            _git("rebase", "--abort")
            raise Failure(
                f"the rebase on {upstream} stopped, usually on a conflict. Publish aborted it: {branch} is unchanged "
                f"at {before[:10]}. Ask the human how to resolve it.\n{res.out.strip()[-600:]}"
            )
    after = must(_git("rev-parse", "HEAD"), "reading HEAD")
    ok(f"rebased on {upstream}" + (" (already up to date)" if after == before else f": {before[:10]} -> {after[:10]}"))
    if unstack:
        _git("config", "--unset", tip_key(branch))
        must(_git("config", "--unset", base_key(branch)), "forgetting the recorded parent")
        ok(f"the parent {parent} is merged: the base is main from now on")
    elif parent and base == parent:
        must(_git("config", tip_key(branch), _sha(upstream)), "recording the parent's tip")

    # The art tests (#1809), by what this branch changes since its fork; the content is checked before a long verify.
    fork = must(_git("merge-base", "HEAD", upstream), "finding the fork point")
    touched = lfs_suites.needed(_git, fork, after)
    art = None
    if touched:
        gh_exe()  # it records the result after the push
        try:
            art = lfs_suites.require_content(_git, REPO, fork)
        except Failure as exc:
            raise Failure(f"{exc}. Nothing was pushed.") from None

    say()
    why = reuse_refusal()
    if not why:
        record = wait.newest_record(verify.HISTORY)
        age = wait.record_age(record, wait.utc_now())
        ok(
            f"verify skipped: an identical tree was just verified green: the newest verify ({record.get('start')}, "
            f"{wait.minutes(age) if age is not None else '?'} ago) passed at head {after[:10]} on tree "
            f"{str(record.get('tree'))[:10]} and runner {str(record.get('runner'))[:10]} with a clean tree (#471); "
            "CI still runs the full verify before any merge"
        )
    else:
        say(f"publish: verify runs: {why}")
        say()
        if verify.main(verbose=verbose, changed=bool(os.environ.get(AGENT_ENV))) != 0:
            raise Failure("verify is red after the rebase; nothing was pushed")
    say()
    if art:
        more = f" and {len(touched) - 1} more" if len(touched) > 1 else ""
        say(f"publish: the art tests of {lfs_suites.WORKFLOW} run: this branch changes {touched[0]}{more}")
        try:
            run_art(art, after, on_github=after == remote_oid)
        except Failure as exc:
            raise Failure(f"{exc}; nothing was pushed") from None
        say()

    # An empty expected value means the branch must not exist on the remote yet.
    lease = f"--force-with-lease=refs/heads/{branch}:{remote_oid}"
    res = _git("push", lease, "-u", REMOTE, f"{branch}:{branch}", env=MARKER)
    for line in res.lines:
        if line.strip():
            say(f"        {line.rstrip()}")
    if res.rc != 0 or res.timed_out:
        bad(f"push of {branch} failed")
        raise Failure(
            "the push was rejected. 'stale info' means the remote branch moved since the fetch: "
            "run publish again, and ask the human if it repeats."
        )
    ok(f"pushed {branch} at {after[:10]}" + (f" (was {remote_oid[:10]} on {REMOTE})" if remote_oid else " (new)"))
    if art:
        lfs_suites.record(gh, after, art)
    say("publish: done")
    return 0
