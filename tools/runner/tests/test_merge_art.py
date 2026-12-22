"""merge <pr> --repo art --base main (#1775): the art repo's gate, read from a stubbed GitHub (merge_art.py reads
nothing else), each refusal with its reason, and the merge commit through GitHub."""

import json
import unittest
from unittest import mock

from runner import cli, merge, merge_art
from runner.common import Failure, Result

ART = merge_art.ART_REPO
API = merge_art.API
TIP = "a" * 40
HEAD = "b" * 40
MERGED = "c" * 40
BEHIND = (
    "behind main (main aaaaaaaaaa is not in its head, so what CI or verify tested is not the tree that would land)"
)


def likeness(status: str = "pass", head: str = HEAD, at: str = "2026-12-10T10:00:00Z") -> dict:
    """A comment carrying the art repo's likeness verdict block (its _likeness.comment writes it, #1799)."""
    block = json.dumps({"v": 1, "piece": "suit", "status": status, "score": 9 if status == "pass" else 5,
                        "threshold": 8, "head": head, "build_sha256": "e" * 64, "sheet_sha256": "f" * 64})
    return {"body": f"## Likeness gate: {status.upper()}\n\n<!-- likeness-verdict {block} -->\n", "createdAt": at}


def failed(score: object = 7.0, at: str = "2026-12-22T13:00:00Z", critics: str = "a 7 (decoy 2); b 8 (decoy 1)",
           **block: object) -> dict:  # fmt: skip
    """A failed verdict's comment, whole, as the art repo's _likeness.comment writes it and gh lists it (#1815)."""
    data = {"v": 1, "piece": "alien-head", "status": "fail", "score": score, "threshold": 8, "head": HEAD,
            "build_sha256": "e" * 64, "sheet_sha256": "f" * 64, **block}  # fmt: skip
    return {
        "body": f"## Likeness gate: FAIL (7/10, pass at 8)\n\n- Piece: `alien-head`\n- Critics: {critics}\n\n"
                f"<!-- likeness-verdict {json.dumps(data)} -->\n",
        "createdAt": at, "author": {"login": merge.ENGINEER_LOGIN}, "url": comment_url(1), "isMinimized": False,
        "includesCreatedEdit": False,
    }  # fmt: skip


def comment_url(comment: int, number: int = 415) -> str:
    return f"https://github.com/{ART}/pull/{number}#issuecomment-{comment}"


def exception(line: str = f"Likeness exception: 7 of 10 at {HEAD}", **extra: object) -> dict:
    """The comment that records the engineer's exception to a likeness score (#1815)."""
    return {"body": f"The engineer, relayed by the director (2026-12-22): \"Yes, merge it too\".\r\n\r\n{line}\r\n",
            "createdAt": "2026-12-22T14:00:00Z", "author": {"login": merge.ENGINEER_LOGIN}, "url": comment_url(2),
            "isMinimized": False, "includesCreatedEdit": False, **extra}  # fmt: skip


EXCEPTION_LINE = f"Likeness exception by the engineer: {comment_url(2)}"


def _gh_result(data: object, rc: int = 0) -> Result:
    return Result(rc, data if isinstance(data, str) else json.dumps(data), False, 0.0)


class FakeArtGitHub:
    """The art repo's `gh pr view|list|checks|merge --repo` and `gh api repos/<art>/...` from tables; every call must
    name the art repo (a call without `--repo` would read the game repo's PR of that number)."""

    def __init__(self) -> None:
        self.user = merge.ENGINEER_LOGIN
        self.prs: dict[int, dict] = {}
        self.checks: dict[int, object] = {}
        self.files: dict[int, list[dict]] = {}
        self.tip = TIP
        self.tips: list[str] = []  # main's tip on the next reads, then self.tip
        self.behind_by = 0
        self.main_files: list[dict] = []
        self.workflows: list[dict] = []
        self.protection: dict | None = None
        self.rules: list[dict] = []
        self.merges: list[tuple[str, ...]] = []
        self.merge_rc = 0
        self.mergeable_answers: list[str] = []  # GitHub's answers to a later `--json mergeable`
        self.compare_answer: object = None  # replaces GitHub's compare answers when set
        self.since_answer: object = None
        self.files_answer: object = None  # replaces the PR's pages of files when set
        self.changed_files: int | None = None  # GitHub's `changedFiles` (default: the files listed)
        self.merged_anyway = False  # `pr merge` exits 1 but GitHub merged it

    def add(self, number: int, base: str = "main", head: str = "fix/a", **extra: object) -> None:
        self.prs[number] = {
            "number": number, "title": f"fix: art {number}", "state": "OPEN", "baseRefName": base,
            "headRefName": head, "headRefOid": HEAD, "isDraft": False, "headRepositoryOwner": {"login": "owner"},
            "author": {"login": merge.ENGINEER_LOGIN}, "body": "## Needs the engineer\nNone.\n",
            "mergeable": "MERGEABLE", "mergeCommit": None, "comments": [likeness()], **extra,
        }  # fmt: skip
        self.checks[number] = "no checks reported on the 'fix/a' branch"
        self.files[number] = [{"filename": "assets/a.glb", "status": "modified"}]

    def main_sha(self) -> str:
        return self.tips.pop(0) if self.tips else self.tip

    def api(self, path: str, *rest: str) -> Result:
        if path == "user":
            return _gh_result({"login": self.user})
        self.assert_art(path.startswith(f"{API}/"), path)
        what = path[len(API) + 1:]
        if what == "branches/main":
            data = {"name": "main", "commit": {"sha": self.main_sha()}, "protected": self.protection is not None}
            if self.protection is not None:
                data["protection"] = self.protection
            return _gh_result(data)
        if what == "rules/branches/main":
            return _gh_result(self.rules)
        if what == "actions/workflows":
            return _gh_result({"total_count": len(self.workflows), "workflows": self.workflows})
        if what.startswith("pulls/") and what.endswith("/files?per_page=100"):
            self.assert_art(rest == ("--paginate", "--slurp"), rest)
            if self.files_answer is not None:
                return _gh_result(self.files_answer)
            files = self.files[int(what.split("/")[1])]
            return _gh_result([files[:100], files[100:]] if len(files) > 100 else [files])
        if what.startswith("compare/"):
            base, head = what[len("compare/"):].split("...")
            if (base, head) == (TIP, HEAD):  # the head against main (its files: the gate reads the PR's own)
                return _gh_result(self.compare_answer or {
                    "status": "diverged" if self.behind_by else "ahead", "behind_by": self.behind_by, "ahead_by": 1,
                    "files": [],
                })  # fmt: skip
            if (base, head) == (HEAD, TIP):  # what main changed since the fork
                return _gh_result(self.since_answer or {"behind_by": 1, "files": self.main_files})
        raise AssertionError(f"unexpected gh api {path} {rest}")

    def assert_art(self, condition: bool, what: object) -> None:
        if not condition:
            raise AssertionError(f"not the art repo: {what}")

    def __call__(self, *args: str) -> Result:
        if args[0] == "api":
            return self.api(*args[1:])
        self.assert_art("--repo" in args and args[args.index("--repo") + 1] == ART, args)
        number = int(args[2]) if args[1] != "list" else 0
        if args[:2] == ("pr", "view"):
            # Only the fields asked for, as GitHub answers: a field the gate reads but never asks for is missing.
            fields = args[args.index("--json") + 1].split(",")
            data = {k: v for k, v in self.prs[number].items() if k in fields}
            if args[-1] == "mergeable" and self.mergeable_answers:
                data["mergeable"] = self.mergeable_answers.pop(0)
            if "changedFiles" in fields:
                data["changedFiles"] = len(self.files[number]) if self.changed_files is None else self.changed_files
            return _gh_result(data)
        if args[:2] == ("pr", "list"):
            return _gh_result([v for v in self.prs.values() if v["state"] == "OPEN"])
        if args[:2] == ("pr", "checks"):
            found = self.checks[number]
            return _gh_result(found, 1 if isinstance(found, str) else 0)
        if args[:2] == ("pr", "merge"):
            self.merges.append(args)
            data = self.prs[number]
            expected = ("pr", "merge", str(number), "--repo", ART, "--merge", "--match-head-commit", data["headRefOid"])
            self.assert_art(args == expected, args)
            if self.merge_rc and not self.merged_anyway:
                return _gh_result("GraphQL: Pull Request is not mergeable", self.merge_rc)
            if self.merge_rc:
                data.update(state="MERGED", mergeCommit={"oid": MERGED})
                return _gh_result("HTTP 502: Bad Gateway", self.merge_rc)
            data.update(state="MERGED", mergeCommit={"oid": MERGED})
            return _gh_result("")
        raise AssertionError(f"unexpected gh {args}")


class ArtGateTest(unittest.TestCase):
    def setUp(self) -> None:
        self.gh = FakeArtGitHub()
        self.gh.add(415, head="feat/body-b-m8")
        self.printed: list[str] = []
        for patch in (
            mock.patch.object(merge, "gh", self.gh),
            mock.patch.object(merge, "CONFIRM_WAIT", 0.0),
            mock.patch.object(merge, "MERGEABLE_WAIT", 0.0),
            mock.patch.object(merge, "refuse_task_checkout", lambda: None),
            *(mock.patch.object(m, name, lambda text="", fix="": self.printed.append(text))
              for m in (merge, merge_art) for name in ("say", "ok", "bad", "warn")),
        ):  # fmt: skip
            patch.start()
            self.addCleanup(patch.stop)

    def verdict(self, number: int = 415, dry_run: bool = True) -> tuple[int, str]:
        self.printed.clear()
        rc = merge.merge(number, base="main", dry_run=dry_run, repo="art")
        return rc, "\n".join(self.printed)

    def assert_refused(self, expected: str, number: int = 415, dry_run: bool = False) -> str:
        rc, text = self.verdict(number, dry_run)
        self.assertEqual(rc, 1, text)
        self.assertIn(f"gate: refused: {expected}", text)
        self.assertIn(f"gate: art#{number} into the art repo's main: refused", text)
        self.assertEqual(self.gh.merges, [])
        return text

    def test_a_clean_pr_merges_with_a_merge_commit_through_github(self) -> None:
        rc, text = self.verdict(dry_run=True)
        self.assertEqual(rc, 0, text)
        self.assertIn(
            "gate: art#415 would merge into the art repo's main (no CI to wait for: the art repo has no workflow and "
            "no required check; an up-to-date head; no exception, nothing open)", text)  # fmt: skip
        self.assertEqual(self.gh.merges, [])
        rc, text = self.verdict(dry_run=False)
        self.assertEqual(rc, 0, text)
        # A merge commit pinned to the head the gate checked, as art#414 was merged.
        self.assertEqual(self.gh.merges, [("pr", "merge", "415", "--repo", ART, "--merge", "--match-head-commit", HEAD)])
        self.assertTrue(self.printed[-1].startswith(
            f"wave: merged art#415 (feat/body-b-m8) into the art repo's main as {MERGED[:12]} through GitHub; gate: no "
            "CI to wait for"), self.printed[-1])  # fmt: skip
        self.assertEqual(self.verdict(dry_run=False)[0], 0)
        self.assertIn("art#415 (feat/body-b-m8) was already merged into main of the art repo", self.printed[-1])
        self.assertEqual(len(self.gh.merges), 1)

    def test_refusals_on_github_facts(self) -> None:
        saved = dict(self.gh.prs[415])
        cases = [
            ("stacked", {"baseRefName": "fix/sprint-knee-418"}, None, "art#415 targets fix/sprint-knee-418, not main"),
            ("draft", {"isDraft": True}, None, "art#415 is a draft"),
            ("the designer's PR", {"author": {"login": "SwiftySinister"}}, None,
             "art#415 is not authored by the engineer's account xperiaroco2 (author: SwiftySinister)"),
            ("the designer's session", {}, "SwiftySinister", "gh runs as SwiftySinister, not the engineer's account"),
            ("a conflict", {"mergeable": "CONFLICTING"}, None, "GitHub says it is not mergeable"),
            ("an open question", {"body": "## Needs the engineer\n1. The fins: keep them?\n"}, None,
             "\"Needs the engineer\": item 1 (\"The fins: keep them?\") has no \"Answered: <GitHub link>\""),
        ]  # fmt: skip
        for name, change, user, expected in cases:
            with self.subTest(name):
                self.gh.prs[415] = {**saved, **change}
                self.gh.user = user or merge.ENGINEER_LOGIN
                self.assert_refused(expected)
        self.gh.prs[415], self.gh.user = saved, merge.ENGINEER_LOGIN
        answered = "## Needs the engineer\n1. The fins? Answered: https://github.com/xperiaroco2/prime-game-art/pull/415\n"
        self.gh.prs[415]["body"] = answered
        self.assertEqual(self.verdict()[0], 0)
        self.gh.prs[415]["state"] = "CLOSED"
        with self.assertRaises(Failure) as caught:
            merge.merge(415, base="main", repo="art")
        self.assertIn("art#415 is closed, not open", str(caught.exception))
        self.assertEqual(self.gh.merges, [])

    def test_the_likeness_gate(self) -> None:
        # #1799: a passing likeness verdict for the head among the PR's comments, or the body's exemption.
        prefix = f"no likeness verdict for its head {HEAD[:10]}"
        self.gh.prs[415]["comments"] = []
        self.assert_refused(prefix)
        self.gh.prs[415]["comments"] = [likeness(head="d" * 40)]  # a pass for an older head
        self.assert_refused(prefix)
        self.gh.prs[415]["comments"] = [{"body": "<!-- likeness-verdict {not json} -->", "createdAt": "x"}]
        self.assert_refused(prefix)
        self.gh.prs[415]["comments"] = [likeness("fail")]
        self.assert_refused(f"its likeness verdict for {HEAD[:10]} is fail (5/10, pass at 8)")
        # The newest verdict for the head decides, by its time, not by its place in GitHub's answer.
        late_fail = likeness("fail", at="2026-12-10T12:00:00Z")
        self.gh.prs[415]["comments"] = [late_fail, likeness("pass", at="2026-12-10T11:00:00Z")]
        self.assert_refused(f"its likeness verdict for {HEAD[:10]} is fail")
        self.gh.prs[415]["comments"] = [late_fail, likeness("pass", at="2026-12-10T13:00:00Z")]
        self.assertEqual(self.verdict()[0], 0)
        # A pass for the head stays the newest for the head when a later verdict is for another head.
        self.gh.prs[415]["comments"] = [likeness("pass"), likeness("fail", head="d" * 40, at="2026-12-10T14:00:00Z")]
        self.assertEqual(self.verdict()[0], 0)
        # Two blocks in one comment: the later one decides.
        two = likeness("pass")["body"] + likeness("no-verdict")["body"]
        self.gh.prs[415]["comments"] = [{"body": two, "createdAt": "2026-12-10T10:00:00Z"}]
        self.assert_refused(f"its likeness verdict for {HEAD[:10]} is no-verdict")
        # Another version of the block is not read; the refusal names the head the newest verdict is for.
        newer = likeness("pass")
        newer["body"] = newer["body"].replace('"v": 1', '"v": 2')
        self.gh.prs[415]["comments"] = [newer]
        self.assert_refused(prefix)
        self.gh.prs[415]["comments"] = [likeness(head=HEAD[:7])]
        self.assert_refused(f"{prefix} (the newest verdict is for {HEAD[:7]}; a verdict's head is the full")
        # Not a player-facing piece: the body says so on a line of its own, with a real reason in brackets.
        self.gh.prs[415]["comments"] = []
        for body in ("Likeness: not a player-facing piece\n", "Likeness: not a player-facing piece (<why>)\n",
                     "Likeness: not a player-facing piece ( )\n", "see: Likeness: not a player-facing piece (docs)\n"):
            with self.subTest(body):
                self.gh.prs[415]["body"] = body
                self.assert_refused(prefix)
        self.gh.prs[415]["body"] = "Closes #9\n\nLikeness: not a player-facing piece (docs only)\n"
        rc, text = self.verdict()
        self.assertEqual(rc, 0, text)
        self.assertIn("gate: note: likeness: not a player-facing piece (docs only)", text)
        # A piece that has a verdict cannot be exempted.
        self.gh.prs[415]["comments"] = [likeness("fail")]
        self.assert_refused("its body says it is not a player-facing piece (docs only), but its comments carry a "
                            "likeness verdict")

    def take(self, *comments: dict, body: str = EXCEPTION_LINE) -> None:
        self.gh.prs[415].update(body=f"Closes #9\r\n\r\n{body}\r\n", comments=list(comments))

    def assert_no_exception(self, why: str) -> None:
        text = self.assert_refused(f"its likeness verdict for {HEAD[:10]} is fail (7/10, pass at 8), and the "
                                   f"exception does not count: {why}")  # fmt: skip
        self.assertNotIn("gate: note: likeness", text)

    def test_the_engineers_likeness_exception(self) -> None:
        # #1815: his written exception for exactly this head and score, in the dry run and in the merge.
        words = f"the engineer's likeness exception, 7/10 (pass at 8): {comment_url(2)}"
        self.take(failed(), exception())
        rc, text = self.verdict()
        self.assertEqual(rc, 0, text)
        self.assertIn(f"gate: note: {words}", text)
        self.assertIn(f"an up-to-date head; {words}, nothing open)", text)
        self.assertNotIn("no exception", text)
        # Another refusal still refuses, with the accepted exception shown.
        self.gh.prs[415]["isDraft"] = True
        self.assertIn(f"gate: note: {words}", self.assert_refused("art#415 is a draft"))
        self.gh.prs[415]["isDraft"] = False
        rc, text = self.verdict(dry_run=False)
        self.assertEqual(rc, 0, text)
        self.assertEqual(len(self.gh.merges), 1)
        self.assertIn(words, self.printed[-1])
        self.assertNotIn("no exception", text)

    def test_a_half_score_and_an_older_verdict(self) -> None:
        self.take(failed(score=5.0, critics="a 5 (decoy 2); b 5 (decoy 1)", at="2026-12-22T12:00:00Z"),
                  failed(score=7.5, critics="a 7.5 (decoy 4); b 8 (decoy 1)"),
                  exception(f"Likeness exception: 7.5 of 10 at {HEAD}"))  # fmt: skip
        rc, text = self.verdict()
        self.assertEqual(rc, 0, text)
        self.assertIn("exception, 7.5/10 (pass at 8)", text)

    def test_a_long_score_and_a_huge_one(self) -> None:
        # The art repo writes the critics' scores with 6 digits and the block's score whole.
        self.take(failed(score=7.1234567, critics="a 7.12346 (decoy 2); b 8 (decoy 1)"),
                  exception(f"Likeness exception: 7.12346 of 10 at {HEAD}"))  # fmt: skip
        self.assertEqual(self.verdict()[0], 0)
        self.take(failed(score=10**400), exception())
        self.assertIn("the verdict has no readable score", self.assert_refused("its likeness verdict for"))
        self.take(failed(), exception(), body=f"{EXCEPTION_LINE.partition('/pull/')[0]}/pull/{'9' * 5000}#issuecomment-2")
        self.assert_no_exception("its line in the PR's body is not")

    def test_no_exception_line_refuses_as_before(self) -> None:
        for body in ("", f"Approved by the engineer: {comment_url(2)}", f"<!-- {EXCEPTION_LINE} -->",
                     f"<!-- a hint left open\n{EXCEPTION_LINE}"):  # fmt: skip
            with self.subTest(body):
                self.take(failed(), exception(), body=body)
                text = self.assert_refused(f"its likeness verdict for {HEAD[:10]} is fail (7/10, pass at 8): fix the "
                                           "build or change the route")  # fmt: skip
                self.assertIn("`Approved by the engineer:` does not count here", text)
        # What cannot be excused is not offered: only a real `fail` is the engineer's to take.
        self.take(failed(status="no-verdict"), body="")
        text = self.assert_refused(f"its likeness verdict for {HEAD[:10]} is no-verdict (7/10, pass at 8): run the")
        self.assertNotIn("in writing", text)

    def test_the_exception_line_in_the_body(self) -> None:
        for name, body, why in (
            ("another PR", f"Likeness exception by the engineer: {comment_url(2, 414)}", "its link is to art#414"),
            ("no link", "Likeness exception by the engineer: yes", "its line in the PR's body is not"),
            ("the game repo", EXCEPTION_LINE.replace("prime-game-art", "prime-game"), "its line in the PR's body is not"),
            ("the PR, no comment", EXCEPTION_LINE.partition("#")[0], "its line in the PR's body is not"),
            ("words after it", f"{EXCEPTION_LINE} is not given yet", "its line in the PR's body is not"),
            ("quoted", f"> {EXCEPTION_LINE}", "its line in the PR's body is not"),
            ("two lines", f"{EXCEPTION_LINE}\n{EXCEPTION_LINE}", "the PR's body has 2 lines for it"),
            ("struck out", f"~~Earlier:\n{EXCEPTION_LINE}\nwithdrawn~~", "its line in the PR's body is not"),
            ("a quote's second line", f"> Not yet:\n{EXCEPTION_LINE}", "its line in the PR's body is not"),
            ("an example", f"```text\n{EXCEPTION_LINE}\n```", "its line in the PR's body is not"),
        ):
            with self.subTest(name):
                self.take(failed(), exception(), body=body)
                self.assert_no_exception(why)

    def test_the_exceptions_comment(self) -> None:
        at = f"7 of 10 at {HEAD}"
        line = f"Likeness exception: {at}"
        unread = "its comment needs one line"
        for name, comment, why in (
            ("deleted, or another PR's", exception(url=comment_url(3)), "no comment of this PR has its link"),
            ("another account", exception(author={"login": "SwiftySinister"}), "its comment is by SwiftySinister, not"),
            ("no author", exception(author=None), "its comment is by ?, not"),
            ("hidden", exception(isMinimized=True), "its comment is hidden on GitHub"),
            ("another head", exception(f"Likeness exception: 7 of 10 at {'d' * 40}"), "it is for dddddddddd, not the"),
            ("a short head", exception(f"Likeness exception: 7 of 10 at {HEAD[:8]}"), unread),
            ("another score", exception(f"Likeness exception: 6 of 10 at {HEAD}"), "it is for 6 of 10, not the"),
            ("no score", exception(f"Likeness exception: {HEAD}"), unread),
            ("no line", exception(f"Merge it, {at}."), unread),
            ("the general approval", exception(f"Approved by the engineer: {at}"), unread),
            ("a refusal", exception(f"{line} is refused"), unread),
            ("quoted", exception(f"> {line}"), unread),
            ("in a hint", exception(f"<!-- {line} -->"), unread),
            ("an example", exception(f"Write this:\n```text\n{line}\n```"), "its comment has a code block or HTML"),
            ("a code block a hint hides", exception(f"The `<!--` mark\n\n```\n-->\n\n{line}"),
             "its comment has a code block or HTML"),
            ("two lines", exception(f"{line}\nLikeness exception: 6 of 10 at {HEAD}"), unread),
            ("empty", exception(body=None), unread),
            ("before the verdict", exception(createdAt="2026-12-22T12:00:00Z"), "its comment is not newer than the"),
            ("the same second", exception(createdAt="2026-12-22T13:00:00Z"), "its comment is not newer than the"),
            ("no time", exception(createdAt=None), "its comment is not newer than the"),
            ("an odd time", exception(createdAt="x"), "its comment is not newer than the"),
            # Someone with write access can rewrite another account's comment; its author stays the same.
            ("edited", exception(includesCreatedEdit=True), "its comment was edited"),
            ("edited or not, unknown", exception(includesCreatedEdit=None), "its comment was edited"),
            ("hidden or not, unknown", exception(isMinimized=None), "its comment is hidden on GitHub"),
            ("struck out", exception(f"~~Earlier:\n{line}\nwithdrawn~~"), unread),
            ("a quote's second line", exception(f"> He was asked about\n{line}"), unread),
            ("an HTML example", exception(f"<pre>\n\n{line}\n\n</pre>"), "its comment has a code block or HTML"),
        ):
            with self.subTest(name):
                self.take(failed(), comment)
                self.assert_no_exception(why)

    def test_a_newer_verdict_ends_the_exception(self) -> None:
        later = "2026-12-22T15:00:00Z"
        self.take(failed(), exception(), failed(at=later))
        self.assert_no_exception("its comment is not newer than the")
        self.take(failed(), exception(), failed(score=6.0, critics="a 6 (decoy 2); b 8 (decoy 1)", at=later))
        self.assert_refused(f"its likeness verdict for {HEAD[:10]} is fail (6/10, pass at 8), and the exception does")
        # A newer block the gate cannot place (unreadable, another version, a short head) is no older verdict's leave.
        for name, block in (("unreadable", {"body": "<!-- likeness-verdict {not json} -->"}),
                            ("cut", {"body": "<!-- likeness-verdict {\"v\": 1"}),
                            ("another version", {"body": failed(v=2)["body"]}),
                            ("a short head", {"body": failed(head=HEAD[:8])["body"]})):  # fmt: skip
            with self.subTest(name):
                self.take(failed(), exception(), {**failed(at=later), **block})
                self.assert_no_exception("a newer likeness verdict on this PR")

    def test_no_exception_without_a_real_verdict(self) -> None:
        # No verdict for the head: refused as today, the exception does not stand in for it.
        for comments in ([], [failed(head="d" * 40)], [failed(v=2)]):
            with self.subTest(comments=len(comments)):
                self.take(*comments, exception())
                self.assert_refused(f"no likeness verdict for its head {HEAD[:10]}")
        # A lenient critic or a missing one makes the art repo's verdict "no-verdict"; nothing but "fail" is excused.
        for status in ("no-verdict", "stopped", None):
            with self.subTest(status=status):
                self.take(failed(status=status), exception())
                self.assert_refused(f"its likeness verdict for {HEAD[:10]} is {status} (7/10, pass at 8), and the "
                                    "exception does not count: only a `fail`")  # fmt: skip
        for name, verdict, why in (
            ("a failed decoy", failed(critics="a 7 (decoy 2); b 8 (decoy 5)"), "critic b scored the decoy 5 (at most 4"),
            ("no decoy", failed(critics="a 7 (decoy 2); b 8 (decoy -)"), "the verdict's comment has no readable"),
            ("one critic", failed(critics="a 7 (decoy 2)"), "the verdict has 1 critic"),
            ("one critic twice", failed(critics="a 7 (decoy 2); a 8 (decoy 1)"), "the verdict has 1 critic"),
            ("no critics", failed(critics=""), "the verdict's comment has no readable"),
            ("the critics' lowest is not the score", failed(critics="a 6 (decoy 2); b 8 (decoy 1)"),
             "its critics' lowest score is 6, not the verdict's 7"),
            ("another account's verdict", {**failed(), "author": {"login": "someone"}}, "the verdict is by someone, not"),
            ("an edited verdict", {**failed(), "includesCreatedEdit": True}, "the verdict's comment was edited"),
            ("edited or not, unknown", {**failed(), "includesCreatedEdit": None}, "the verdict's comment was edited"),
            ("no time", failed(at=None), "its comment is not newer than the"),
            ("two blocks", {**failed(), "body": failed()["body"] * 2}, "the verdict's comment has 2 verdict blocks"),
        ):  # fmt: skip
            with self.subTest(name):
                self.take(verdict, exception())
                self.assert_no_exception(why)
        for name, change in (("no score", {"score": None}), ("a word", {"score": "7"}), ("true", {"score": True}),
                             ("nan", {"score": float("nan")}), ("no threshold", {"threshold": None})):  # fmt: skip
            with self.subTest(name):
                self.take(failed(**change), exception())
                self.assertIn("exception does not count: the verdict has no readable score and threshold",
                              self.assert_refused(f"its likeness verdict for {HEAD[:10]} is fail"))  # fmt: skip

    def test_the_exception_is_not_an_exemption(self) -> None:
        self.take(failed(), exception(), body=f"{EXCEPTION_LINE}\n\nLikeness: not a player-facing piece (docs)")
        self.assert_refused("its body says it is not a player-facing piece (docs)")
        # On a pass nothing is excused: the line is not read and the gate says "no exception".
        self.take(likeness(), body="Likeness exception by the engineer: yes")
        rc, text = self.verdict()
        self.assertEqual(rc, 0, text)
        self.assertIn("no exception, nothing open", text)

    def test_comments_github_does_not_give_refuse(self) -> None:
        self.gh.prs[415]["comments"] = "HTTP 502"
        with self.assertRaises(Failure) as caught:
            merge.merge(415, base="main", repo="art")
        self.assertIn("could not read art#415's comments", str(caught.exception))
        self.assertEqual(self.gh.merges, [])

    def test_safety_files_are_the_engineers(self) -> None:
        for path in (".claude/settings.json", ".claude/settings.local.json", ".claude/githooks/pre-push",
                     "tools/githooks/pre-push"):  # fmt: skip
            with self.subTest(path):
                self.gh.files[415] = [{"filename": "assets/a.glb"}, {"filename": path}]
                self.assert_refused(f"permission and safety files ({path}): the engineer merges these")
        # A rename out of a safety path counts by its old path too.
        self.gh.files[415] = [{"filename": "tools/hooks/pre-push", "previous_filename": "tools/githooks/pre-push"}]
        self.assert_refused("permission and safety files (tools/githooks/pre-push): the engineer merges these")

    def test_ci_as_the_art_repo_requires_it(self) -> None:
        green = [{"name": "verify", "state": "SUCCESS", "bucket": "pass"}]
        self.gh.checks[415] = green
        rc, text = self.verdict()
        self.assertEqual(rc, 0, text)
        self.assertIn("(CI green on an up-to-date head; no exception, nothing open)", text)
        for name, found in (
            ("pending", [{"name": "verify", "state": "PENDING", "bucket": "pending"}]),
            ("failing", [*green, {"name": "lint", "state": "FAILURE", "bucket": "fail"}]),
        ):
            with self.subTest(name):
                self.gh.checks[415] = found
                self.assert_refused("CI is not green on its head")
        self.gh.checks[415] = "HTTP 502: Bad Gateway"
        self.assert_refused("could not read its checks: HTTP 502: Bad Gateway")
        # A workflow that reported nothing on the head: CI is expected.
        self.gh.checks[415] = "no checks reported on the 'fix/a' branch"
        self.gh.workflows = [{"name": "ci", "path": ".github/workflows/ci.yml", "state": "active"}]
        self.assert_refused("CI is not green on its head: no checks reported, but the art repo runs ci")
        self.gh.workflows = [{"name": "old", "path": ".github/workflows/old.yml", "state": "disabled_manually"}]
        self.assertEqual(self.verdict()[0], 0)
        # Required status checks, from branch protection and from a ruleset.
        self.gh.protection = {"required_status_checks": {"contexts": ["verify"], "checks": [{"context": "lint"}]}}
        self.gh.checks[415] = green
        self.assert_refused("required check not passed on its head: lint")
        self.gh.checks[415] = [*green, {"name": "lint", "state": "SKIPPED", "bucket": "skipping"}]
        self.assertEqual(self.verdict()[0], 0)  # skipped counts as passed, as on GitHub
        self.gh.protection = None
        self.gh.rules = [{"type": "required_status_checks",
                          "parameters": {"required_status_checks": [{"context": "verify"}, {"context": "nightly"}]}}]  # fmt: skip
        self.gh.checks[415] = "no checks reported on the 'fix/a' branch"
        self.assert_refused("required checks not passed on its head: nightly, verify")

    def test_a_head_behind_main(self) -> None:
        self.gh.behind_by = 2
        self.gh.main_files = [{"filename": "assets/b.glb"}]
        rc, text = self.verdict()
        self.assertEqual(rc, 0, text)
        self.assertIn("a head behind by 2 commits, no overlap", text)
        self.gh.main_files = [{"filename": "assets/a.glb"}]
        self.assert_refused(f"{BEHIND} and main changed 1 of its files since its fork: assets/a.glb")
        self.gh.main_files = [{"filename": "assets/c.glb", "previous_filename": "assets/a.glb"}]
        self.assert_refused(f"{BEHIND} and main changed 1 of its files since its fork: assets/a.glb")
        self.gh.main_files = [{"filename": f"x/{i}"} for i in range(merge_art.COMPARE_FILES_CAP)]
        self.assert_refused(f"{BEHIND} and main changed 300 or more files since its fork, too many to compare")
        # No overlap: GitHub's mergeable is asked again while it computes it, and must end MERGEABLE.
        self.gh.main_files = [{"filename": "assets/b.glb"}]
        self.gh.prs[415]["mergeable"] = "UNKNOWN"
        self.gh.mergeable_answers = ["UNKNOWN", "MERGEABLE"]
        self.assertEqual(self.verdict()[0], 0)
        self.gh.mergeable_answers = ["UNKNOWN"] * merge.MERGEABLE_TRIES
        self.assert_refused(f"{BEHIND} and GitHub does not report it MERGEABLE (UNKNOWN)")

    def test_every_page_of_the_prs_files_counts(self) -> None:
        self.gh.files[415] = [{"filename": f"assets/{i}.glb"} for i in range(100)] + [{"filename": ".claude/settings.json"}]
        self.assert_refused("permission and safety files (.claude/settings.json)")

    def test_a_short_or_odd_list_of_files_refuses(self) -> None:
        self.gh.changed_files = 2  # GitHub listed one of its two files
        self.assert_refused("GitHub listed 1 of its 2 changed files (it lists at most 3000): the gate cannot check")
        self.gh.changed_files = None
        self.gh.files[415] = [{"filename": f"assets/{i}.glb"} for i in range(merge_art.PR_FILES_CAP)]
        self.assert_refused("GitHub listed 3000 of its 3000 changed files")
        self.gh.files[415] = [{"filename": "assets/a.glb"}]
        for answer in ({"message": "Not Found"}, [{"filename": "assets/a.glb"}]):
            with self.subTest(answer=answer):
                self.gh.files_answer = answer
                with self.assertRaises(Failure) as caught:
                    merge.merge(415, base="main", repo="art")
                self.assertIn("could not read art#415's files", str(caught.exception))
        self.assertEqual(self.gh.merges, [])

    def test_an_odd_compare_answer_refuses(self) -> None:
        for name, setting, answer in (
            ("no behind_by", "compare_answer", {"status": "ahead", "files": []}),
            ("no files on a head behind main", "since_answer", {"behind_by": 1}),
        ):
            with self.subTest(name):
                self.gh.behind_by = 1
                setattr(self.gh, setting, answer)
                with self.assertRaises(Failure) as caught:
                    merge.merge(415, base="main", repo="art")
                self.assertIn("lacks behind_by or files", str(caught.exception))
                setattr(self.gh, setting, None)
        self.assertEqual(self.gh.merges, [])

    def test_merged_although_gh_pr_merge_failed(self) -> None:
        self.gh.merge_rc, self.gh.merged_anyway = 1, True
        rc, text = self.verdict(dry_run=False)
        self.assertEqual(rc, 0, text)
        self.assertIn("gh pr merge exited 1, but GitHub shows art#415 merged", text)
        self.assertTrue(self.printed[-1].startswith(f"wave: merged art#415 (feat/body-b-m8) into the art repo's main as "
                                                    f"{MERGED[:12]}"), self.printed[-1])  # fmt: skip

    def test_stacked_prs_are_notes(self) -> None:
        self.gh.add(425, base="feat/body-b-m8", head="fix/b")
        rc, text = self.verdict(dry_run=False)
        self.assertEqual(rc, 0, text)
        self.assertIn("gate: note: art#425 is stacked on it: GitHub retargets it to main when this merge deletes "
                      "feat/body-b-m8", text)  # fmt: skip
        self.assertIn("; 1 gate note above", self.printed[-1])

    def test_main_moved_after_the_gate(self) -> None:
        self.gh.tips = [TIP, "d" * 40]
        with self.assertRaises(Failure) as caught:
            merge.merge(415, base="main", repo="art")
        self.assertIn("the art repo's main moved since the gate read it (aaaaaaaaaa -> dddddddddd)", str(caught.exception))
        self.assertEqual(self.gh.merges, [])

    def test_github_refuses_the_merge(self) -> None:
        self.gh.merge_rc = 1
        with self.assertRaises(Failure) as caught:
            merge.merge(415, base="main", repo="art")
        self.assertIn("GitHub refused the merge of art#415: GraphQL: Pull Request is not mergeable. Nothing was merged.",
                      str(caught.exception))  # fmt: skip

    def test_only_one_pr_into_the_art_repos_main(self) -> None:
        for kwargs in ({"base": "release/m8"}, {"base": "main", "sync_main": True}):
            with self.subTest(**kwargs), self.assertRaises(Failure) as caught:
                merge.merge(None if kwargs.get("sync_main") else 415, repo="art", **kwargs)  # type: ignore[arg-type]
            self.assertIn("--repo art merges one PR into the art repo's main only", str(caught.exception))
        with self.assertRaises(Failure) as caught:
            merge.merge(415, base="main", repo="sound")
        self.assertIn("--repo is game or art, not sound", str(caught.exception))
        self.assertEqual(self.gh.merges, [])

    def test_a_real_merge_refuses_a_task_checkout(self) -> None:
        def refuse() -> None:
            raise Failure("a task's checkout")

        with mock.patch.object(merge, "refuse_task_checkout", refuse):
            with self.assertRaises(Failure):
                merge.merge(415, base="main", repo="art")
            self.assertEqual(self.verdict()[0], 0)  # a dry run changes nothing and runs anywhere
        self.assertEqual(self.gh.merges, [])

    def test_the_log_and_the_parser(self) -> None:
        args = cli.build_parser().parse_args(["merge", "415", "--repo", "art", "--base", "main", "--dry-run"])
        self.assertEqual((args.pr, args.repo, args.base, args.dry_run), (415, "art", "main", True))
        self.assertEqual(cli.build_parser().parse_args(["merge", "1", "--base", "main"]).repo, "game")
        with mock.patch.object(merge, "quiet", return_value=0) as quiet:
            merge.merge_command(415, base="main", dry_run=True, repo="art")
            merge.merge_command(1775, base="main", dry_run=True)
        self.assertEqual([c.kwargs["log_name"] for c in quiet.call_args_list], ["merge-art-415", "merge-1775"])


if __name__ == "__main__":
    unittest.main()
