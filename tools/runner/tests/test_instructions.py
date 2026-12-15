"""Instruction-file lint: frontmatter parsing, loaded-line counting, budgets, agent frontmatter."""

import json
import tempfile
import unittest
from pathlib import Path

from runner import instructions

AGENT = """---
name: helper
description: Read-only helper. Never edits files.
model: sonnet
tools: Read, Grep
disallowedTools: Edit, Write, NotebookEdit, Agent
---

Body.
"""

# A writable agent: no project agent may be one (AGENT_WORKFLOW §5).
WRITER = AGENT.replace("disallowedTools: Edit, Write, NotebookEdit, Agent", "disallowedTools: NotebookEdit, Agent")


def write(root: Path, rel: str, text: str) -> None:
    path = root / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(text.encode("utf-8"))  # exact bytes: write_text would turn "\n" into CRLF on Windows


def lines(n: int) -> str:
    return "".join(f"line {i}\n" for i in range(n))


class ParseTest(unittest.TestCase):
    def test_list_and_scalar(self) -> None:
        fm = instructions.parse('---\npaths:\n  - "**/*.gd"\n  - "tests/**"\nname: x\n---\nbody\n')
        self.assertIsNone(fm.error)
        self.assertEqual(fm.fields, {"paths": ["**/*.gd", "tests/**"], "name": "x"})
        self.assertEqual(fm.body, ["body"])

    def test_unquoted_glob_is_rejected(self) -> None:
        # YAML reads a leading * as an alias; Claude Code would then load the rule unscoped.
        self.assertIn("quote", instructions.parse("---\npaths:\n  - **/*.gd\n---\n").error or "")

    def test_colon_space_in_plain_value_is_rejected(self) -> None:
        self.assertIsNotNone(instructions.parse("---\ndescription: Use it: now\n---\n").error)

    def test_unclosed_frontmatter(self) -> None:
        self.assertIn("closing", instructions.parse("---\nname: x\n").error or "")

    def test_no_frontmatter(self) -> None:
        fm = instructions.parse("# Title\ntext\n")
        self.assertEqual((fm.fields, fm.error, fm.body), ({}, None, ["# Title", "text"]))


class LoadedLinesTest(unittest.TestCase):
    def test_comments_are_free_but_not_inside_code(self) -> None:
        body = [
            "# T",
            "<!-- see docs/x.md -->",
            "<!--",
            "multi-line note",
            "-->",
            "```",
            "<!-- kept in code -->",
            "```",
            "text <!-- inline --> stays",
        ]
        self.assertEqual(instructions.loaded_lines(body), 5)

    def test_bytes_count_only_the_loaded_lines(self) -> None:
        # #561: the byte budgets measure what Claude Code injects, so an HTML note costs nothing.
        body = ["# T", "text é"]
        self.assertEqual(instructions.loaded_bytes(body), len("# T\ntext é\n".encode("utf-8")))
        noted = [body[0], "<!-- see docs/x.md -->", "<!--", "note", "-->", body[1]]
        self.assertEqual(instructions.loaded_bytes(noted), instructions.loaded_bytes(body))


class BudgetTest(unittest.TestCase):
    def check(self, files: dict[str, str]) -> instructions.Report:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for rel, text in files.items():
                write(root, rel, text)
            return instructions.check(root)

    def test_within_budgets(self) -> None:
        report = self.check(
            {
                "AGENTS.md": lines(120),
                "core/AGENTS.md": lines(100),
                ".claude/rules/gdscript.md": '---\npaths:\n  - "**/*.gd"\n---\n' + lines(60),
                ".claude/agents/helper.md": AGENT,
            }
        )
        self.assertEqual(report.errors, [])
        self.assertIn("launch-time instructions 120/150 lines (AGENTS.md 120)", report.notes)

    def test_root_byte_budget_counts_loaded_bytes(self) -> None:
        # #561: 88 lines of 100 bytes pass the line budget but not the bytes; comments stay free.
        line = "x" * 99 + "\n"
        fits = line * (instructions.ROOT_BYTES // len(line))
        note = "<!-- see docs/x.md -->\n" * 20
        report = self.check({"AGENTS.md": fits + note})
        self.assertEqual(report.errors, [])
        size = len(fits)
        self.assertIn(f"launch-time instructions {size}/{instructions.ROOT_BYTES} bytes (AGENTS.md {size})", report.notes)
        report = self.check({"AGENTS.md": fits + line})
        self.assertEqual(len(report.errors), 1, report.errors)
        self.assertIn(f"{size + len(line)} bytes", report.errors[0])
        self.assertIn(f"budget {instructions.ROOT_BYTES}", report.errors[0])

    def test_an_unscoped_rule_counts_toward_root_bytes(self) -> None:
        # Each half alone fits the budget; together they exceed it.
        half = ("y" * 99 + "\n") * (instructions.ROOT_BYTES // 200 + 1)
        report = self.check({"AGENTS.md": half, ".claude/rules/style.md": half})
        self.assertTrue(any(f"{2 * len(half)} bytes" in e for e in report.errors), report.errors)

    def test_unscoped_rule_counts_toward_root_budget(self) -> None:
        report = self.check({"AGENTS.md": lines(120), ".claude/rules/style.md": lines(31)})
        self.assertTrue(any("151 lines" in e and "budget 150" in e for e in report.errors), report.errors)

    def test_broken_rule_frontmatter_fails(self) -> None:
        report = self.check({"AGENTS.md": lines(10), ".claude/rules/x.md": "---\npaths:\n  - **/*.gd\n---\n"})
        self.assertTrue(any("load this rule at every launch" in e for e in report.errors), report.errors)

    def test_nested_and_rule_budgets(self) -> None:
        report = self.check(
            {
                "AGENTS.md": lines(10),
                "content/AGENTS.md": lines(101),
                ".claude/rules/big.md": '---\npaths: "tests/**"\n---\n' + lines(61),
                "addons/x/AGENTS.md": lines(500),
            }
        )
        self.assertEqual(
            sorted(report.errors),
            [".claude/rules/big.md: 61 lines, budget 60", "content/AGENTS.md: 101 lines, budget 100"],
        )

    def test_nested_byte_budget_counts_long_lines_not_comments(self) -> None:
        # #1242: a few very long lines meet the line cap and still cost every agent that reads a file in the folder.
        long_line = "x" * (instructions.NESTED_BYTES // 10) + "\n"
        report = self.check(
            {
                "AGENTS.md": lines(10),
                "client/AGENTS.md": long_line * 11,
                "server/AGENTS.md": long_line * 9,
                "net/AGENTS.md": "<!-- " + "x" * instructions.NESTED_BYTES + " -->\n" + lines(5),
            }
        )
        self.assertEqual(len(report.errors), 1, report.errors)
        self.assertIn("client/AGENTS.md:", report.errors[0])
        self.assertIn(f"budget {instructions.NESTED_BYTES}", report.errors[0])

    def test_missing_root_agents_md(self) -> None:
        self.assertIn("AGENTS.md is missing at the repo root", self.check({}).errors)
        self.assertIn("AGENTS.md is missing at the repo root", self.check({"CLAUDE.md": "@AGENTS.md\n"}).errors)

    def test_control_character_in_markdown_fails(self) -> None:
        # The real case: "\r" from a script escape turned `tools\run.cmd` into "tools<CR>un.cmd".
        report = self.check({"AGENTS.md": "ok\r\n", "docs/x.md": "a\r\n`tools\run.cmd`\n\tindented tab is fine\n"})
        self.assertEqual(report.errors, ["docs/x.md:2: control character 0x0D"])  # CRLF on line 1 is fine

    def test_agent_model_guard_and_read_only(self) -> None:
        bad = AGENT.replace("model: sonnet", "model: gpt").replace(", Agent", "")
        report = self.check({"AGENTS.md": "x\n", ".claude/agents/helper.md": bad})
        joined = " | ".join(report.errors)
        self.assertIn("model: must be one of", joined)
        self.assertIn("disallowedTools: must include Agent", joined)
        # #1615: the guard on Fable ended, so an agent file may name it.
        fable = self.check({"AGENTS.md": "x\n", ".claude/agents/helper.md": AGENT.replace("model: sonnet", "model: fable")})
        self.assertEqual(fable.errors, [])

    def test_every_agent_is_read_only_whatever_its_name(self) -> None:
        # The lean writer types are gone (docs/decisions/2026-12-01-release-epics-cards.md): no name is exempt.
        for name in ("helper", "task-implementer", "lean-writer"):
            with self.subTest(name=name):
                text = WRITER.replace("name: helper", f"name: {name}")
                report = self.check({"AGENTS.md": "x\n", f".claude/agents/{name}.md": text})
                self.assertEqual(
                    report.errors,
                    [f".claude/agents/{name}.md: disallowedTools: must include Edit, Write (subagents are read-only)"],
                )
        report = self.check({"AGENTS.md": "x\n", ".claude/agents/helper.md": AGENT})
        self.assertIn("1 subagents: frontmatter, model family, read-only, body paths", report.notes)

    def test_an_agent_names_only_files_that_exist(self) -> None:
        # #557: an agent body sent agents to `.claude/skills/<name>/SKILL.md`, which did not exist. A body's backticked
        # docs/ or .claude/ path must exist; a placeholder (`<name>`) or a glob is not a path.
        cases = (
            ("Read `docs/nope.md`.", {}, ["body names docs/nope.md, which does not exist"]),
            ("Read `.claude/skills/nope/SKILL.md`.", {}, ["body names .claude/skills/nope/SKILL.md, which does not exist"]),
            ("Read `docs/here.md`.", {"docs/here.md": "x\n"}, []),
            ("Read `.claude/skills/<name>/SKILL.md`, `docs/*.md` and `tools/run.sh`.", {}, []),
        )
        for body, extra, want in cases:
            with self.subTest(body=body):
                files = {"AGENTS.md": "x\n", ".claude/agents/helper.md": AGENT.replace("Body.", body), **extra}
                report = self.check(files)
                self.assertEqual([e.split(": ", 1)[1] for e in report.errors], want)

    def test_no_agent_sets_permission_mode(self) -> None:
        # Project subagents inherit the session's permission mode; a field that could change it is an error.
        changed = AGENT.replace("\n---\n\n", "\npermissionMode: acceptEdits\n---\n\n", 1)
        report = self.check({"AGENTS.md": "x\n", ".claude/agents/helper.md": changed})
        self.assertEqual(len(report.errors), 1, report.errors)
        self.assertIn("permissionMode: project subagents inherit the session's", report.errors[0])


SKILL = """---
name: start-task
description: Start work on an issue. Use for "start task 42".
argument-hint: "[issue-number]"
allowed-tools:
  - Bash(tools/run.sh *)
  - PowerShell(tools\\run.cmd *)
  - Bash(gh issue view *)
  - PowerShell(gh issue view *)
---

Body.
"""


class SkillTest(unittest.TestCase):
    def problems(self, text: str, folder: str = "start-task") -> list[str]:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write(root, "AGENTS.md", "x\n")
            write(root, f".claude/skills/{folder}/SKILL.md", text)
            return instructions.check(root).errors

    def test_valid_skill(self) -> None:
        self.assertEqual(self.problems(SKILL), [])

    def test_tool_rules_split_outside_parentheses(self) -> None:
        self.assertEqual(
            instructions.tool_rules("Read Grep, Bash(git add *) PowerShell(git add *)"),
            ["Read", "Grep", "Bash(git add *)", "PowerShell(git add *)"],
        )

    def test_bash_rule_needs_a_powershell_twin(self) -> None:
        text = SKILL.replace("  - PowerShell(gh issue view *)\n", "")
        self.assertEqual(self.problems(text), [".claude/skills/start-task/SKILL.md: allowed-tools: Bash(gh issue view *) has no PowerShell twin"])

    def test_swapped_runner_wrappers_and_bare_shells_fail(self) -> None:
        swapped = SKILL.replace("Bash(tools/run.sh *)", "Bash(tools\\run.cmd *)").replace(
            "PowerShell(tools\\run.cmd *)", "PowerShell(tools/run.sh *)"
        )
        self.assertEqual(sum("other shell's runner" in p for p in self.problems(swapped)), 2)
        bare = SKILL.replace("  - Bash(gh issue view *)\n", "  - Bash\n")
        self.assertTrue(any("a bare Bash" in p for p in self.problems(bare)))

    def test_section_6_rules(self) -> None:
        cases = {
            "context: fork\n": "context: fork loses the conversation",
            "disable-model-invocation: true\n": "model-invocable",
            "user-invocable: no\n": "user-invocable",
            "allowed_tools: Read\n": "unknown field(s) allowed_tools",
            "shell: cmd\n": "shell: must be",
        }
        for line, text in cases.items():
            with self.subTest(line=line):
                joined = " | ".join(self.problems(SKILL.replace("---\n\nBody", line + "---\n\nBody")))
                self.assertIn(text, joined)

    def test_names(self) -> None:
        self.assertIn("name: must be 'start-task'", " ".join(self.problems(SKILL.replace("name: start-task", "name: begin"))))
        reserved = self.problems(SKILL.replace("name: start-task", "name: doctor"), folder="doctor")
        self.assertTrue(any("bundled /doctor" in p for p in reserved), reserved)
        # #557: a project skill named like the bundled workflow-authoring would shadow it in the managers' sessions.
        reserved = self.problems(SKILL.replace("name: start-task", "name: workflow-authoring"), folder="workflow-authoring")
        self.assertTrue(any("bundled /workflow-authoring" in p for p in reserved), reserved)

    def test_a_relative_link_in_a_skill_must_name_a_file(self) -> None:
        # #415: SKILL.md points to a supporting file, which links the ADRs.
        links = (
            "See [budget](budget.md#the-unit), [ADR](../../../docs/decisions/x.md), [web](https://example.com/a.md),\n"
            "[top](#top) and [mail](mailto:a@b.c).\n```text\n[example](not-there.md)\n```\n"
            "Inline `[span](not-there.md)` and a tilde fence:\n~~~text\n[tilde](not-there.md)\n~~~\n"
        )
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write(root, "AGENTS.md", "x\n")
            write(root, ".claude/skills/start-task/SKILL.md", SKILL + links)
            write(root, ".claude/skills/start-task/budget.md", "Back to [the skill](SKILL.md); [gone](gone.md).\n")
            write(root, "docs/decisions/x.md", "x\n")
            self.assertEqual(instructions.check(root).errors, [".claude/skills/start-task/budget.md:1: link gone.md names no file"])
            (root / "docs" / "decisions" / "x.md").unlink()
            (root / ".claude" / "skills" / "start-task" / "budget.md").unlink()
            errors = instructions.check(root).errors
        self.assertEqual(errors, [
            ".claude/skills/start-task/SKILL.md:13: link budget.md#the-unit names no file",
            ".claude/skills/start-task/SKILL.md:13: link ../../../docs/decisions/x.md names no file",
        ])

    def test_skill_byte_budget_counts_the_loaded_body(self) -> None:
        # #561: the body an invocation injects, frontmatter and comments left out; detail goes to supporting files.
        head = "\nBody.\n"  # SKILL's body after its frontmatter
        line = "z" * 79 + "\n"
        body = line * ((instructions.SKILL_BYTES - len(head)) // len(line))
        fits = SKILL + body + "<!-- see docs/x.md -->\n" * 50
        self.assertEqual(self.problems(fits), [])
        size = len(head + body + line)
        self.assertEqual(
            self.problems(SKILL + body + line),
            [
                f".claude/skills/start-task/SKILL.md: {size} bytes, budget {instructions.SKILL_BYTES}: "
                "move detail into a supporting file read on demand"
            ],
        )

    def test_listing_cap_and_missing_file(self) -> None:
        long = SKILL.replace("Use for", "x" * 1600)
        self.assertTrue(any("listing cuts at 1536" in p for p in self.problems(long)))
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write(root, "AGENTS.md", "x\n")
            (root / ".claude" / "skills" / "empty").mkdir(parents=True)
            self.assertIn(".claude/skills/empty/SKILL.md: missing", " ".join(instructions.check(root).errors))


class SkillOverridesTest(unittest.TestCase):
    """`skillOverrides` in .claude/settings.json hides bundled skills from the listing, never ours (#562)."""

    def errors(self, settings: dict) -> list[str]:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            write(root, "AGENTS.md", "x\n")
            write(root, ".claude/skills/start-task/SKILL.md", SKILL)
            write(root, ".claude/skills/director/SKILL.md", SKILL.replace("name: start-task", "name: director"))
            write(root, ".claude/settings.json", json.dumps(settings))
            return instructions.check(root).errors

    def test_hiding_bundled_skills_passes(self) -> None:
        self.assertEqual(self.errors({"skillOverrides": {"simplify": "user-invocable-only", "init": "off"}}), [])
        self.assertEqual(self.errors({"skillOverrides": {"start-task": "on", "workflow-authoring": "on"}}), [])

    def test_a_project_skill_stays_listed(self) -> None:
        for name in ("start-task", "director"):
            for value in ("name-only", "user-invocable-only", "off"):
                with self.subTest(name=name, value=value):
                    errors = self.errors({"skillOverrides": {name: value}})
                    self.assertEqual(len(errors), 1, errors)
                    self.assertIn(f"skillOverrides hides the project's own {name!r}", errors[0])

    def test_workflow_authoring_stays_listed(self) -> None:
        errors = self.errors({"skillOverrides": {"workflow-authoring": "user-invocable-only"}})
        self.assertEqual(len(errors), 1, errors)
        self.assertIn("'workflow-authoring'", errors[0])

    def test_code_review_stays_invocable(self) -> None:
        # #562 review: finish-task step 2 and AGENT_WORKFLOW §4.2 send a docs-only diff to the bundled /code-review.
        for value in ("name-only", "user-invocable-only", "off"):
            with self.subTest(value=value):
                errors = self.errors({"skillOverrides": {"code-review": value}})
                self.assertEqual(len(errors), 1, errors)
                self.assertIn("'code-review'", errors[0])
                self.assertIn("finish-task", errors[0])

    def test_an_unknown_value_or_shape_fails(self) -> None:
        self.assertIn("'hidden' is not one of", " ".join(self.errors({"skillOverrides": {"simplify": "hidden"}})))
        self.assertIn("skillOverrides must be an object", " ".join(self.errors({"skillOverrides": ["simplify"]})))

    def test_disable_bundled_skills_fails(self) -> None:
        # It removes workflow-authoring with the rest, and a skillOverrides "on" cannot bring it back.
        self.assertIn("disableBundledSkills", " ".join(self.errors({"disableBundledSkills": True})))
        self.assertEqual(self.errors({"disableBundledSkills": False}), [])

    def test_the_shared_settings_hide_bundled_skills_but_keep_ours(self) -> None:
        from runner.common import ROOT

        settings = json.loads((ROOT / ".claude" / "settings.json").read_text(encoding="utf-8"))
        overrides = settings.get("skillOverrides", {})
        self.assertIn("simplify", overrides)
        for kept in ("workflow-authoring", "code-review"):
            self.assertNotIn(kept, overrides)
        self.assertEqual(set(overrides.values()), {"user-invocable-only"})  # humans can still type /name
        self.assertNotIn("disableBundledSkills", settings)
        errors = [e for e in instructions.check(ROOT).errors if "settings.json" in e]
        self.assertEqual(errors, [])


if __name__ == "__main__":
    unittest.main()
