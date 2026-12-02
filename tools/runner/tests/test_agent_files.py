"""The reviewer agent files read docs by section (#433, #339): a reviewer launched by finish-task or the routing table
reads only the sections it needs."""

import re
import unittest

from runner import guard, instructions, permissions
from runner.common import ROOT

from .test_permissions import MAIN, OwnRepo

AGENTS = ROOT / ".claude" / "agents"
REVIEWERS = ("code-reviewer", "netcode-security-reviewer")
# The runner commands each reviewer may run: `section` only prints part of a doc or a code file (#468); `bots` is the
# information-leak test.
RUNNER_COMMANDS = {"code-reviewer": {"section"}, "netcode-security-reviewer": {"bots", "section"}}
OUTLINE = "`tools/run.sh section docs/ARCHITECTURE.md`"
# The always-read sections of the netcode reviewer (AGENT_WORKFLOW §5).
NETCODE_PARTS = (
    "§5 (per-peer filtering)",
    "§4.2 (each event's audience)",
    "§4.6 (the client, the bots and the leak test)",
    "tools/run.sh section docs/ARCHITECTURE.md 5 4.2 4.6`",
)
RUN_RE = re.compile(r"tools[\\/]run\.(?:sh|cmd) ([a-z][\w-]*)")
SPAN_RE = re.compile(r"`([^`]*)`")
SECTION_RE = re.compile(r"tools[\\/]run\.(?:sh|cmd) section((?: [^ ]+)*)")
SETTINGS = permissions.Rules.load(ROOT / ".claude" / "settings.json")


def text(name: str) -> str:
    return (AGENTS / f"{name}.md").read_text(encoding="utf-8")


def allowed(name: str) -> str:
    """The "Allowed shell commands" item of the agent file, its lines joined."""
    body = text(name).split("\n- ")
    item = next(part for part in body if part.startswith("Read-only. Allowed shell commands:"))
    return " ".join(item.split())


class ReviewerAgentFilesTest(unittest.TestCase):
    def test_they_name_architecture_sections_never_the_whole_doc(self) -> None:
        for name in REVIEWERS:
            whole = " ".join(text(name).split())
            with self.subTest(agent=name):
                # Every mention of the doc, the description included, is a `section` call on it: the bare file name
                # ("against CLAUDE.md, ARCHITECTURE.md and the content API") is the old whole-doc wording.
                self.assertEqual(re.findall(r"(?<!section docs/)ARCHITECTURE\.md", whole), [])
                # The outline prints the size; a figure in the file goes stale as the doc grows.
                self.assertNotRegex(whole, r"\d+k tokens")
                self.assertIn(OUTLINE + " prints", whole)
                self.assertRegex(whole, r"`tools/run\.sh section docs/ARCHITECTURE\.md \d+(\.\d+)*( \d+(\.\d+)*)*`")

    def test_the_netcode_reviewer_always_reads_the_leak_sections(self) -> None:
        whole = " ".join(text("netcode-security-reviewer").split())
        sentence = re.search(r"Always read ARCHITECTURE §5.*?`\.", whole)
        self.assertIsNotNone(sentence, "no 'Always read ARCHITECTURE §5 ...' sentence")
        assert sentence is not None
        self.assertIn("whatever the change touches", sentence.group(0))
        for part in NETCODE_PARTS:
            self.assertIn(part, sentence.group(0))

    def test_they_allow_section_in_both_shells_and_no_other_runner_command(self) -> None:
        for name in REVIEWERS:
            item = allowed(name)
            with self.subTest(agent=name):
                self.assertIn("`tools/run.sh section`", item)
                self.assertIn("`tools\\run.cmd section`", item)
                self.assertEqual(set(RUN_RE.findall(item)), RUNNER_COMMANDS[name], item)

    def test_they_run_section_from_the_worktree_under_review(self) -> None:
        # A reviewer may start with its cwd in the main checkout: without a `cd`, `section` would print
        # main's doc, not the branch's, and a diff that edits ARCHITECTURE would be read against the old text.
        for name in REVIEWERS:
            whole = " ".join(text(name).split())
            with self.subTest(agent=name):
                self.assertIn("from the worktree under review (prefix `cd <worktree> &&`", whole)
                self.assertIn("`cd <dir> &&`", allowed(name))
        command = "cd C:/prime-game/.claude/worktrees/433 && tools/run.sh section docs/ARCHITECTURE.md 5 4.2 4.6"
        got = permissions.verdict(SETTINGS, guard, "Bash", command, str(ROOT), MAIN, OwnRepo(), False)
        self.assertEqual(got[0], permissions.PASS, got)

    def test_they_stay_read_only(self) -> None:
        for name in REVIEWERS:
            fm = instructions.parse(text(name))
            tools = instructions._as_list(fm.fields.get("tools"))
            disallowed = instructions._as_list(fm.fields.get("disallowedTools"))
            with self.subTest(agent=name):
                self.assertEqual(instructions.agent_problems(AGENTS / f"{name}.md"), [])
                self.assertEqual(sorted(tools), sorted(["Read", "Grep", "Glob", "Bash", "PowerShell"]))
                for tool in instructions.READ_ONLY:
                    self.assertIn(tool, disallowed)

    def test_each_section_call_they_show_runs_without_a_prompt(self) -> None:
        # The shared permission rules and the guard already let `section` run outside bypass: the agent files need no
        # settings or guard change (.claude/settings*.json and the guard are the engineer's).
        spans = [span for name in REVIEWERS for span in SPAN_RE.findall(text(name))]
        # The arguments of each `section` call the files show; a bare `section` is shown with the outline's doc.
        args = {m.group(1).strip() or "docs/ARCHITECTURE.md" for s in spans if (m := SECTION_RE.fullmatch(s))}
        self.assertGreaterEqual(len(args), 3, sorted(args))
        for arg in sorted(args):
            for tool, runner in (("Bash", "tools/run.sh"), ("PowerShell", "tools\\run.cmd")):
                command = f"{runner} section {arg}"
                with self.subTest(tool=tool, command=command):
                    got = permissions.verdict(SETTINGS, guard, tool, command, str(ROOT), MAIN, OwnRepo(), False)
                    self.assertEqual(got[0], permissions.PASS, got)


class PrintCapTest(unittest.TestCase):
    """#760, #766: what a command prints stays in the context to the end, so the reviewers, which read diffs, carry one
    bullet that caps a read."""

    PHRASE = "What a command prints stays in your context to the end"

    def test_the_reviewers_carry_the_cap(self) -> None:
        for name in REVIEWERS:
            with self.subTest(agent=name):
                body = " ".join(" ".join(instructions.parse(text(name)).body).split())
                self.assertEqual(body.count(self.PHRASE), 1)
                item = next(part for part in body.split(" - ") if self.PHRASE in part)
                self.assertIn("--stat", item)
                self.assertIn("section", item)

    def test_a_reviewer_reads_the_diff_stat_first_then_file_by_file(self) -> None:
        for name in REVIEWERS:
            with self.subTest(agent=name):
                body = " ".join(" ".join(instructions.parse(text(name)).body).split())
                item = next(part for part in body.split(" - ") if self.PHRASE in part)
                for phrase in ("`git diff --stat` first", "file by file or by range", "never a whole large doc"):
                    self.assertIn(phrase, item)


if __name__ == "__main__":
    unittest.main()
