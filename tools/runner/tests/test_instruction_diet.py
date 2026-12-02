"""The trimmed instruction files keep what other files cite (#561; the rebuild of 2026-12-01).

Root CLAUDE.md keeps every heading other files name ("root CLAUDE.md, Shell") and the Shell rules they point to; the
rules for a chat with the engineer load from docs/HUMAN_SESSIONS.md, found by root's pointer; the one process (the
release, epics and cards ADR, AGENT_WORKFLOW §7 and the director skill) keeps the director's status lines. The byte
budgets themselves are lint's (instructions.ROOT_BYTES and SKILL_BYTES, test_instructions.py).
"""

import re
import unittest

from runner import common

ROOT_HEADINGS = (
    "Hard rules",
    "Architecture invariants",
    "Commands",
    "Shell",
    "Ownership",
    "Routing",
    "Definition of done",
    "Stop and ask before",
    "Talking to the engineer",
)
HUMAN_SESSIONS = common.ROOT / "docs" / "HUMAN_SESSIONS.md"
WORKFLOW = common.ROOT / "docs" / "AGENT_WORKFLOW.md"
PROCESS_ADR = common.ROOT / "docs" / "decisions" / "2026-12-01-release-epics-cards.md"
DIRECTOR = common.ROOT / ".claude" / "skills" / "director" / "SKILL.md"
# The Shell rules other files cite or that keep an unattended run from a prompt or lost work.
SHELL_RULES = (
    "`Remove-Item` go in separate commands",
    "`tests/scratch/`",
    "Push only your task branch",
    "no hand force push",
    "No `git stash`",
    "`GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash origin/<base>`",
    "`wait <log>`",
    "block no call over 180 s",
    "only with `publish`",
    "AGENT_WORKFLOW §2.2",
)


def sections(text: str) -> dict[str, str]:
    """Each `## ` heading's title with the text up to the next `## ` heading."""
    found: dict[str, str] = {}
    title = ""
    for line in text.splitlines():
        if line.startswith("## "):
            title = line[3:]
            found[title] = ""
        elif title:
            found[title] += line + "\n"
    return found


def flat(text: str) -> str:
    return " ".join(text.split())


class RootClaudeMdTest(unittest.TestCase):
    def setUp(self) -> None:
        self.sections = sections((common.ROOT / "CLAUDE.md").read_text(encoding="utf-8"))

    def section(self, start: str) -> str:
        return next(text for title, text in self.sections.items() if title.startswith(start))

    def test_it_keeps_the_headings_other_files_cite_in_order(self) -> None:
        titles = list(self.sections)
        self.assertEqual(len(titles), len(ROOT_HEADINGS), titles)
        for title, expected in zip(titles, ROOT_HEADINGS):
            self.assertTrue(title.startswith(expected), (title, expected))

    def test_the_shell_section_keeps_the_rules_others_cite(self) -> None:
        shell = self.section("Shell")
        for rule in SHELL_RULES:
            self.assertIn(rule, shell)

    def test_talking_to_the_engineer_is_a_pointer_to_the_doc_that_holds_the_rules(self) -> None:
        # #836: a subagent acts on none of these lines, so a chat with the engineer reads them from the doc.
        talking = flat(self.section("Talking"))
        self.assertIn("`docs/HUMAN_SESSIONS.md`", talking)
        for word in ("dictation", "a command for him", "memory", "glossary"):
            self.assertIn(word, talking)
        self.assertLess(len(talking), 600, "a pointer, not the rules again")
        self.assertTrue(HUMAN_SESSIONS.is_file())

    def test_the_human_sessions_doc_is_read_again_after_a_compaction(self) -> None:
        # Review of #836: root is re-injected after a compaction, the doc is not, so each pointer says to read it again.
        intro = flat(HUMAN_SESSIONS.read_text(encoding="utf-8").split("\n## ")[0])
        for where, text in (("root CLAUDE.md", flat(self.section("Talking"))), ("the doc's intro", intro)):
            self.assertIn("again after a compaction", text, where)

    def test_the_moved_rules_load_from_the_human_sessions_doc(self) -> None:
        doc = sections(HUMAN_SESSIONS.read_text(encoding="utf-8"))
        self.assertEqual(list(doc), ["Talking to the engineer", "Dictation", "Memory", "Dictation glossary"])
        self.assertIn("\n- A command for him goes in the chat itself", "\n" + doc["Talking to the engineer"])
        self.assertIn("log-intervention", doc["Memory"])
        self.assertIn("Add a row per real misrecognition", doc["Dictation glossary"])
        self.assertRegex(doc["Dictation glossary"], r"\| Heard \| Meant \|\n\|---\|---\|\n\| ")

    def test_the_moved_rules_are_no_longer_loaded_by_every_agent(self) -> None:
        root = (common.ROOT / "CLAUDE.md").read_text(encoding="utf-8")
        for gone in ("A command for him goes in the chat itself", "personal → `~/.claude/CLAUDE.md`", "| Heard | Meant |"):
            self.assertNotIn(gone, root)

    def test_nothing_cites_the_old_talking_section(self) -> None:
        # The section was renamed with the designer's removal: a citation of the old name would point at nothing.
        files = [*(common.ROOT / ".claude" / "skills").rglob("*.md"), *(common.ROOT / "docs").glob("*.md")]
        for path in files:
            text = flat(path.read_text(encoding="utf-8"))
            self.assertNotIn('"Talking to the humans"', text, path)

    def test_log_intervention_promotes_a_talking_rule_into_the_human_sessions_doc(self) -> None:
        # Review of #836: without it the next correction on how to talk to him goes back into root.
        skill = (common.ROOT / ".claude" / "skills" / "log-intervention" / "SKILL.md").read_text(encoding="utf-8")
        self.assertIn("`docs/HUMAN_SESSIONS.md` for how an agent talks to the engineer", skill)

    def test_the_dropped_rows_and_sentences_keep_a_pointer(self) -> None:
        # Review of #561: the Routing table's skill rows and the retarget sentence of the Definition of done had none.
        self.assertIn("`start-task`, then the card path (AGENT_WORKFLOW §7.1)", flat(self.section("Routing")))
        done = flat(self.section("Definition of done"))
        self.assertIn("`gh pr edit <n> --base <its base>` (AGENT_WORKFLOW §8.5)", done)

    def test_every_section_reference_names_its_document(self) -> None:
        root = (common.ROOT / "CLAUDE.md").read_text(encoding="utf-8")
        for match in re.finditer(r"\(§\d", root):
            self.fail(f"a bare section reference at {match.start()}: {root[match.start():match.start() + 12]!r}")

    def test_the_shell_quirks_it_points_to_exist(self) -> None:
        workflow = WORKFLOW.read_text(encoding="utf-8")
        quirks = workflow.split("### 2.2 Shell notes for agents\n", 1)[1].split("\n## 3.", 1)[0]
        for quirk in ("`bash` on PATH is the WSL launcher", "`$PYTHON_BIN`", "arrives as", "%ERRORLEVEL%",
                      "quoted arguments containing spaces"):
            self.assertIn(quirk, quirks)


class OneProcessTest(unittest.TestCase):
    """The one process of 2026-12-01: its ADR, AGENT_WORKFLOW §7 and the director skill say the same things."""

    def test_the_process_doc_links_its_adr(self) -> None:
        workflow = WORKFLOW.read_text(encoding="utf-8")
        flow = workflow.split("\n## 7. ", 1)[1].split("\n## 8. ", 1)[0]
        self.assertIn("(decisions/2026-12-01-release-epics-cards.md)", flow)
        self.assertTrue(PROCESS_ADR.is_file())

    def test_the_director_ends_every_reply_with_the_two_blocks(self) -> None:
        # The engineer's standing rule: every reply ends with what runs now and what waits for him.
        for path in (DIRECTOR, WORKFLOW, PROCESS_ADR):
            text = path.read_text(encoding="utf-8")
            self.assertIn("Працює зараз", text, path)
            self.assertIn("Чекає на вас", text, path)

    def test_card_sessions_are_fresh_and_capped(self) -> None:
        for path in (WORKFLOW, PROCESS_ADR, DIRECTOR):
            text = flat(path.read_text(encoding="utf-8"))
            self.assertRegex(text, r"(?i)at most three", path)
            self.assertRegex(text, r"(?i)never two of one kind", path)
        self.assertIn("The next card is a **new** session", PROCESS_ADR.read_text(encoding="utf-8"))

    def test_no_superseded_process_layer_is_left(self) -> None:
        # Agents got lost when old and new process docs sat side by side (the ADR's Context).
        for rel in ("docs/MANAGERS.md", "docs/history", "docs/interventions", ".claude/workflows",
                    ".claude/skills/orchestrate-stage", ".claude/skills/design-manager",
                    "docs/decisions/2026-11-04-reborn-pipeline.md"):
            self.assertFalse((common.ROOT / rel).exists(), rel)


if __name__ == "__main__":
    unittest.main()
