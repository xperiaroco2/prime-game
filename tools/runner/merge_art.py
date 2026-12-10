"""`merge <pr> --repo art --base main [--dry-run]` (#1775, docs/AGENT_WORKFLOW.md §10): the director merges a PR of
the art repository (xperiaroco2/prime-game-art) into its `main`, on the engineer's word, through GitHub when a
deterministic gate passes, the way `merge <pr> --base main` merges a game PR (merge.py).

Everything is read from GitHub (`gh pr ...` with `--repo`, `gh api repos/<art>/...`): no art checkout, no fetch of art
objects into the game repository. The gate collects every refusal (a dry run prints them all):
- not open into `main`; a draft; not authored by the engineer's account, or gh not running as it (merge.py's rule);
- CI, as the art repo stands when the gate runs: every check reported on the head passes (or is skipped), each
  status check its branch protection or rulesets require passed, and none reported is a refusal when the repo has an
  active workflow or a required check; with neither (the art repo on 2026-12-04: no workflow, `main` unprotected, no
  ruleset) the verdict says so, and the art repo's own `verify` stays the lane's claim in the PR;
- GitHub's `mergeable` CONFLICTING, or not MERGEABLE for a head behind `main`;
- the head behind `main` (GitHub's compare): refused when a path it changes since its fork is one `main` changed since
  then (named) or the comparison is too large to read, the same rule as the game's gate (#632);
- the permission and safety files (`.claude/settings*.json`, `.claude/githooks/`, `tools/githooks/`, the art repo's
  hooks): the engineer merges these;
- a file list GitHub cut short (fewer than its `changedFiles`, or its 3000-file cap); an answer of the wrong shape
  (files, compare) fails rather than reading as "nothing changed";
- an item under "Needs the engineer" without "Answered: <GitHub link>" (merge.open_needs, the game's rule);
- the likeness gate (#1799): no passing likeness verdict for its head commit among its comments (the art repo's
  `likeness record --comment pr:<n>` posts it, `<!-- likeness-verdict {...} -->` version 1; the newest for the head
  counts), and no line `Likeness: not a player-facing piece (<why>)` with a real reason in its body (art
  `docs/likeness.md`); that line on a PR that carries a verdict is refused, and an accepted one is a gate note.
PRs stacked on it are notes that never refuse: GitHub retargets them to `main` when the merge deletes the head branch.

Then `main` is read again (moved: refused), `gh pr merge <n> --repo <art> --merge --match-head-commit <oid>` runs as the
runner's subprocess (a merge commit, as art#414 was; a typed `gh pr merge` stays denied), and one `wave:` line names the
merge commit. The log is tools/out/logs/merge-art-<pr>-output.log (merge.merge_command).
"""

from __future__ import annotations

import json
import re
import time
from dataclasses import replace
from typing import Any

from . import merge
from .common import Failure, bad, ok, say, warn

ART_REPO = "xperiaroco2/prime-game-art"
API = f"repos/{ART_REPO}"
BASE = "main"
# GitHub's compare lists at most 300 files: a full list may be cut, so the overlap check cannot trust it.
COMPARE_FILES_CAP = 300
# A PR's file list (`pulls/<n>/files`) stops at 3000 files without saying so.
PR_FILES_CAP = 3000
SAFETY_PREFIXES = (".claude/githooks/", "tools/githooks/")
NO_CHECKS_RE = re.compile(r"(?i)no checks reported")
# The art repo's likeness verdict block (its tools/runner/commands/_likeness.py writes it) and the exemption line.
LIKENESS_RE = re.compile(r"<!--\s*likeness-verdict\s+(\{.*?\})\s*-->", re.S)
LIKENESS_EXEMPT_RE = re.compile(r"(?im)^\s*Likeness:\s*not a player-facing piece\s*\((?P<why>[^)]*)\)")
LIKENESS_VERSION = 1  # the block's "v" this gate reads; another version counts as no verdict


def gh_json(*args: str) -> Any:
    """merge.gh_json, looked up at call time (tests replace merge.gh)."""
    return merge.gh_json(*args)


def pr_view(number: int) -> tuple[merge.PullRequest, dict[str, Any]]:
    data = gh_json("pr", "view", str(number), "--repo", ART_REPO, "--json",
                   f"{merge.PR_FIELDS},{merge.GATE_FIELDS},changedFiles,comments")  # fmt: skip
    return replace(merge.PullRequest.of(data), repo="art"), data


def main_branch() -> dict[str, Any]:
    """GitHub's `main` of the art repo: its tip and its protection."""
    return dict(gh_json("api", f"{API}/branches/{BASE}"))


def main_tip(branch: dict[str, Any] | None = None) -> str:
    sha = str(((branch if branch is not None else main_branch()).get("commit") or {}).get("sha") or "")
    if not merge.SHA_RE.match(sha):
        raise Failure(f"could not read {ART_REPO}'s {BASE} (got {sha or 'nothing'})")
    return sha


def checks(number: int) -> tuple[list[dict[str, Any]], str]:
    """The PR's checks on its head and, when gh could not read them, why ("" for none reported)."""
    res = merge.gh("pr", "checks", str(number), "--repo", ART_REPO, "--json", "name,state,bucket")
    try:
        found = json.loads(res.out)
    except ValueError:
        text = res.out.strip()
        return [], "" if NO_CHECKS_RE.search(text) else (text[-300:] or "gh pr checks gave no answer")
    return (found, "") if isinstance(found, list) else ([], res.out.strip()[-300:])


def required_ci(branch: dict[str, Any]) -> tuple[list[str], list[str]]:
    """(the art repo's active workflows, the status checks its main (`branch`, GitHub's answer) requires by branch
    protection or rulesets)."""
    workflows = gh_json("api", f"{API}/actions/workflows").get("workflows") or []
    active = sorted(str(w.get("name") or w.get("path")) for w in workflows if w.get("state") == "active")
    required: list[str] = []
    if branch.get("protected"):
        status = ((branch.get("protection") or {}).get("required_status_checks") or {})
        required += [str(c) for c in status.get("contexts") or []]
        required += [str(c.get("context")) for c in status.get("checks") or [] if c.get("context")]
    rules = gh_json("api", f"{API}/rules/branches/{BASE}")
    for rule in rules if isinstance(rules, list) else []:
        if rule.get("type") == "required_status_checks":
            params = rule.get("parameters") or {}
            required += [str(c.get("context")) for c in params.get("required_status_checks") or [] if c.get("context")]
    return active, sorted(set(required))


def ci_gate(number: int, branch: dict[str, Any]) -> tuple[list[str], str]:
    """(refusals, the gate's words for CI) as the art repo stands now."""
    found, answer = checks(number)
    if answer:
        return [f"could not read its checks: {answer}"], ""
    active, required = required_ci(branch)
    failing = [f"{c.get('name')}: {c.get('state')}" for c in found if c.get("bucket") not in ("pass", "skipping")]
    # A skipped required check counts as passed, as GitHub's branch protection counts it.
    passed = {str(c.get("name")) for c in found if c.get("bucket") in ("pass", "skipping")}
    missing = [name for name in required if name not in passed]
    reasons = []
    if failing:
        reasons.append(f"CI is not green on its head: {'; '.join(failing)}")
    if missing:
        reasons.append(f"required check{'s' if len(missing) > 1 else ''} not passed on its head: {', '.join(missing)}")
    if not found and active and not missing:
        reasons.append(f"CI is not green on its head: no checks reported, but the art repo runs {', '.join(active)}")
    if found:
        return reasons, "CI green"
    return reasons, "no CI to wait for: the art repo has no workflow and no required check"


def mergeable_state(number: int, known: str) -> str:
    """GitHub's `mergeable`, asked again while GitHub still computes it (merge.mergeable_state's way)."""
    state = known
    for attempt in range(merge.MERGEABLE_TRIES):
        if state in ("MERGEABLE", "CONFLICTING"):
            break
        if attempt:
            time.sleep(merge.MERGEABLE_WAIT)
        try:
            state = str(gh_json("pr", "view", str(number), "--repo", ART_REPO, "--json", "mergeable").get("mergeable")
                        or "")  # fmt: skip
        except Failure:
            state = ""
    return state


def pr_paths(number: int) -> tuple[list[str], int]:
    """(every path the PR changes since its fork, a rename's both paths; how many files GitHub listed), all pages. An
    answer that is not a list of pages of files fails: a short list would pass the checks that read it."""
    pages = gh_json("api", f"{API}/pulls/{number}/files?per_page=100", "--paginate", "--slurp")
    if not isinstance(pages, list) or not all(isinstance(page, list) for page in pages):
        raise Failure(f"could not read art#{number}'s files: GitHub's answer is not a list of pages")
    files = [f for page in pages for f in page if isinstance(f, dict)]
    paths = [str(f[k]) for f in files for k in ("filename", "previous_filename") if f.get(k)]
    return list(dict.fromkeys(paths)), len({str(f.get("filename")) for f in files})


def compare(base: str, head: str) -> dict[str, Any]:
    """GitHub's compare of base...head; an answer without `behind_by` or a `files` list fails (it would read as up to
    date, or as nothing changed)."""
    data = gh_json("api", f"{API}/compare/{base}...{head}")
    if not (isinstance(data, dict) and isinstance(data.get("behind_by"), int) and isinstance(data.get("files"), list)):
        raise Failure(
            f"could not compare {base[:10]}...{head[:10]} in the art repo: GitHub's answer lacks behind_by or files"
        )
    return data


def place_gate(pr: merge.PullRequest, tip: str, mergeable: str, paths: list[str]) -> tuple[list[str], str]:
    """(refusals, the gate's words) for the head's place against main's tip: up to date, or behind with no overlap
    and MERGEABLE (#632's rule)."""
    behind = int(compare(tip, pr.oid)["behind_by"])
    if not behind:
        return [], "an up-to-date head"
    since = compare(pr.oid, tip)["files"]
    head = (
        f"behind {BASE} ({BASE} {tip[:10]} is not in its head, so what CI or verify tested is not the tree that "
        "would land)"
    )
    if len(since) >= COMPARE_FILES_CAP:
        why = f"{BASE} changed {COMPARE_FILES_CAP} or more files since its fork, too many to compare"
    else:
        moved = {str(f.get(k)) for f in since for k in ("filename", "previous_filename") if f.get(k)}
        both = sorted(set(paths) & moved)
        if both:
            why = f"{BASE} changed {len(both)} of its files since its fork: {', '.join(both)}"
        elif (state := mergeable_state(pr.number, mergeable)) != "MERGEABLE":
            why = f"GitHub does not report it MERGEABLE ({state or 'no answer'})"
        else:
            return [], f"a head behind by {behind} commit{'' if behind == 1 else 's'}, no overlap"
    return [f"{head} and {why}: rebase it and let its checks run again"], ""


def stacked_notes(pr: merge.PullRequest) -> list[str]:
    try:
        data = gh_json("pr", "list", "--repo", ART_REPO, "--state", "open", "--limit", "200", "--json",
                       merge.PR_FIELDS)  # fmt: skip
    except Failure as exc:
        return [f"could not list the art repo's open PRs: {exc}"]
    return [
        f"art#{d['number']} is stacked on it: GitHub retargets it to {BASE} when this merge deletes {pr.head}"
        for d in sorted(data, key=lambda d: int(d["number"]))
        if d.get("baseRefName") == pr.head and int(d["number"]) != pr.number
    ]


def likeness_exemption(body: str) -> str:
    """The reason in the body's `Likeness: not a player-facing piece (<why>)` line; "" when there is none, it is blank
    or it is still the placeholder."""
    for m in LIKENESS_EXEMPT_RE.finditer(body):
        why = m.group("why").strip()
        if why and why != "<why>":
            return why
    return ""


def likeness_verdicts(view: dict[str, Any]) -> list[dict[str, Any]]:
    """The verdict blocks among the PR's comments, oldest first by the comment's time; an unreadable block or one of
    another version is skipped."""
    comments = sorted(view.get("comments") or [], key=lambda c: str((c or {}).get("createdAt") or ""))
    verdicts = []
    for c in comments:
        for m in LIKENESS_RE.finditer(str((c or {}).get("body") or "")):
            try:
                data = json.loads(m.group(1))
            except ValueError:
                continue
            if isinstance(data, dict) and data.get("v") == LIKENESS_VERSION:
                verdicts.append(data)
    return verdicts


def likeness_gate(pr: merge.PullRequest, view: dict[str, Any]) -> tuple[list[str], list[str]]:
    """The likeness gate (#1799) as (refusals, notes): a passing verdict for the PR's head among its comments, the
    newest for the head deciding, or the body's exemption with its reason. A PR that has a verdict went through the
    critics, so it is a player-facing piece and cannot be exempted; an exemption shows as a note."""
    verdicts = likeness_verdicts(view)
    why = likeness_exemption(str(view.get("body") or ""))
    if why:
        if verdicts:
            return [
                f"its body says it is not a player-facing piece ({why}), but its comments carry a likeness verdict: "
                "a piece that went through the critics merges on a pass for its head"
            ], []
        return [], [f"likeness: not a player-facing piece ({why})"]
    mine = [v for v in verdicts if v.get("head") == pr.oid]
    if not mine:
        other = ""
        if verdicts:
            other = (f" (the newest verdict is for {str(verdicts[-1].get('head'))[:10]}; a verdict's head is the full "
                     "40-character head commit)")  # fmt: skip
        return [
            f"no likeness verdict for its head {pr.oid[:10]}{other}: run the art repo's likeness gate on its head's "
            f"build (`likeness render`, then `likeness record --comment pr:{pr.number}`), or say in its body "
            "`Likeness: not a player-facing piece (<why>)` with the reason"
        ], []
    last = mine[-1]
    if last.get("status") != "pass":
        return [
            f"its likeness verdict for {pr.oid[:10]} is {last.get('status')} ({last.get('score')}/10, pass at "
            f"{last.get('threshold')}): fix the build or change the route; nothing reaches the engineer without a pass"
        ], []
    return [], []


def gate(pr: merge.PullRequest, view: dict[str, Any]) -> tuple[list[str], list[str], str, str]:
    """(refusals, notes, main's tip, the gate's words) for a merge of an open art PR into main."""
    reasons = merge._who_refusals(pr, view)
    branch = main_branch()
    tip = main_tip(branch)
    ci_reasons, ci_words = ci_gate(pr.number, branch)
    reasons += ci_reasons
    mergeable = str(view.get("mergeable") or "")
    if mergeable == "CONFLICTING":
        reasons.append(f"GitHub says it is not mergeable (a conflict with {BASE}): rebase it")
    paths, listed = pr_paths(pr.number)
    changed = int(view.get("changedFiles") or 0)
    if listed < changed or listed >= PR_FILES_CAP:
        reasons.append(f"GitHub listed {listed} of its {changed} changed files (it lists at most {PR_FILES_CAP}): the "
                       "gate cannot check them all; split the PR")  # fmt: skip
    place_reasons, place_words = place_gate(pr, tip, mergeable, paths)
    reasons += place_reasons
    safety = [p for p in paths if p.startswith(SAFETY_PREFIXES) or merge.SAFETY_RE.match(p)]
    if safety:
        reasons.append(f"permission and safety files ({merge._files_cell(safety, 3)}): the engineer merges these")
    reasons += [f"\"Needs the engineer\": {p}" for p in merge.open_needs(str(view.get("body") or ""))]
    likeness_reasons, likeness_notes = likeness_gate(pr, view)
    reasons += likeness_reasons
    words = f"{ci_words} on {place_words}" if ci_words.startswith("CI") else f"{ci_words}; {place_words}"
    return reasons, stacked_notes(pr) + likeness_notes, tip, words


def merged_commit(pr: merge.PullRequest) -> tuple[str, bool]:
    """GitHub's merge commit of the PR and whether GitHub shows it merged, asked a few times."""
    for attempt in range(merge.CONFIRM_TRIES):
        try:
            data = gh_json("pr", "view", str(pr.number), "--repo", ART_REPO, "--json", "state,mergeCommit")
            if data.get("state") == "MERGED":
                return str((data.get("mergeCommit") or {}).get("oid") or ""), True
        except Failure:
            pass
        if attempt + 1 < merge.CONFIRM_TRIES:
            time.sleep(merge.CONFIRM_WAIT)
    return "", False


def merge_on_github(pr: merge.PullRequest) -> tuple[str, bool]:
    res = merge.gh("pr", "merge", str(pr.number), "--repo", ART_REPO, "--merge", "--match-head-commit", pr.oid)
    if res.rc != 0 or res.timed_out:
        try:
            state = str(gh_json("pr", "view", str(pr.number), "--repo", ART_REPO, "--json", "state").get("state") or "")
        except Failure:
            state = ""
        if state != "MERGED":
            raise Failure(
                f"GitHub refused the merge of {pr.label}: {res.out.strip()[-400:]}. Nothing was merged"
                + ("." if state == "OPEN" else f" unless GitHub shows it later: check gh pr view {pr.number} --repo "
                   f"{ART_REPO}.")
            )  # fmt: skip
        warn(f"gh pr merge exited {res.rc}, but GitHub shows {pr.label} merged")
    return merged_commit(pr)


def merge_pr(number: int, dry_run: bool) -> int:
    pr, view = pr_view(number)
    if pr.state == "MERGED":
        say(f"wave: {pr.label} ({pr.head}) was already merged into {pr.base} of the art repo; nothing to do")
        return 0
    if pr.state != "OPEN":
        raise Failure(f"{pr.label} is {pr.state.lower()}, not open. Nothing was changed.")
    reasons, notes, tip, words = gate(pr, view)
    for note in notes:
        warn(f"gate: note: {note}")
    if reasons:
        for reason in reasons:
            bad(f"gate: refused: {reason}")
        say(f"gate: {pr.label} into the art repo's {BASE}: refused ({len(reasons)} reason"
            f"{'s' if len(reasons) > 1 else ''}); nothing was merged")  # fmt: skip
        return 1
    if dry_run:
        say(f"gate: {pr.label} would merge into the art repo's {BASE} ({words}; no exception, nothing open)")
        return 0
    now = main_tip()
    if now != tip:
        raise Failure(
            f"the art repo's {BASE} moved since the gate read it ({tip[:10]} -> {now[:10]}): {pr.label} may be behind "
            "it now. Nothing was merged; run merge again (the gate checks what landed)."
        )
    ok(f"{pr.label}: the gate passed; merging through GitHub at {pr.oid[:10]}")
    sha, confirmed = merge_on_github(pr)
    if not confirmed:
        warn(f"GitHub does not show {pr.label} merged yet: check gh pr view {number} --repo {ART_REPO} --json state")
    say(
        f"wave: merged {pr.label} ({pr.head}) into the art repo's {BASE} as {sha[:12] or '?'} through GitHub; gate: "
        f"{words}; no exception, nothing open"
        + (f"; {len(notes)} gate note{'s' if len(notes) > 1 else ''} above" if notes else "")
        + ("" if confirmed else "; GitHub did not show it merged yet")
    )
    return 0
