"""`agents-check`: expected model families from the caller's request, the agent files and the model guard."""

import json
import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from runner import agents_check, metrics
from runner.agents_check import Transcript
from runner.common import ROOT, Failure

AGENTS = {"code-reviewer": "opus", "test-runner": "haiku", "godot-api-checker": "sonnet"}
ALLOWED = ["opus", "sonnet", "haiku"]


def t(agent_type: str, served: set[str], requested: str | None = None) -> Transcript:
    return Transcript("s", "a1", agent_type, requested, served)


class JudgeTest(unittest.TestCase):
    def verdict(self, transcript: Transcript) -> str:
        return agents_check.judge(transcript, AGENTS, ALLOWED)[0]

    def test_family(self) -> None:
        self.assertEqual(agents_check.family("claude-opus-5-5"), "opus")
        self.assertEqual(agents_check.family("claude-haiku-4-5-20251001"), "haiku")
        self.assertEqual(agents_check.family("sonnet"), "sonnet")
        self.assertIsNone(agents_check.family("<synthetic>"))

    def test_project_agents_use_their_frontmatter_model(self) -> None:
        self.assertEqual(self.verdict(t("test-runner", {"claude-haiku-4-5-20251001"})), "ok")
        self.assertEqual(self.verdict(t("godot-api-checker", {"claude-sonnet-5"})), "ok")  # families, not IDs
        self.assertEqual(self.verdict(t("code-reviewer", {"claude-sonnet-5-5"})), "FAIL")
        self.assertEqual(self.verdict(t("code-reviewer", {"claude-opus-5-5", "claude-sonnet-5-5"})), "FAIL")

    def test_the_callers_request_wins(self) -> None:
        self.assertEqual(self.verdict(t("general-purpose", {"claude-sonnet-5-5"}, "sonnet")), "ok")
        self.assertEqual(self.verdict(t("general-purpose", {"claude-opus-5-5"}, "sonnet")), "FAIL")

    def test_full_ids_and_case(self) -> None:
        self.assertEqual(self.verdict(t("general-purpose", {"claude-sonnet-5-5"}, "claude-sonnet-5-5")), "ok")
        self.assertEqual(self.verdict(t("general-purpose", {"claude-sonnet-5-5"}, "Sonnet")), "ok")
        self.assertEqual(self.verdict(t("general-purpose", {"claude-opus-5-5"}, "claude-fable-5-1")), "ok")

    def test_model_guard(self) -> None:
        # fable is outside availableModels: the request must fall back, never be served.
        self.assertEqual(self.verdict(t("general-purpose", {"claude-opus-5-5"}, "fable")), "ok")
        self.assertEqual(self.verdict(t("general-purpose", {"claude-fable-5-1"}, "fable")), "FAIL")

    def test_inherited_and_empty_are_not_judged(self) -> None:
        self.assertEqual(self.verdict(t("general-purpose", {"claude-opus-5-5"})), "skip")
        self.assertEqual(self.verdict(t("test-runner", {"<synthetic>"})), "skip")


class ReadTest(unittest.TestCase):
    def test_reads_transcripts_of_this_checkout_and_its_worktrees(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            root = Path("C:/prime-game")
            name = "C--prime-game"
            for folder, session in ((name, "s1"), (f"{name}--claude-worktrees-12", "s2"), ("C--prime-game2", "s3")):
                sub = base / "projects" / folder / session / "subagents"
                sub.mkdir(parents=True)
                lines = [
                    {"type": "user", "message": {"role": "user"}},
                    {"type": "assistant", "message": {"model": "claude-haiku-4-5-20251001"}},
                ]
                (sub / "agent-a1.jsonl").write_text("\n".join(map(json.dumps, lines)) + "\n", encoding="utf-8")
                (sub / "agent-a1.meta.json").write_text(json.dumps({"agentType": "test-runner"}), encoding="utf-8")
            dirs = agents_check.project_dirs(root, base)
            self.assertEqual([d.name for d in dirs], [name, f"{name}--claude-worktrees-12"])
            found = agents_check.read(dirs[0], None)
            self.assertEqual([(x.session, x.agent_type, x.served) for x in found], [("s1", "test-runner", {"claude-haiku-4-5-20251001"})])
            self.assertEqual(agents_check.read(dirs[0], "other-session"), [])

    def test_nothing_to_judge_is_a_failure(self) -> None:
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(agents_check, "project_dirs", return_value=[]):
            with mock.patch.object(agents_check, "say"), self.assertRaises(Failure) as raised:
                agents_check.main(all_sessions=True, config=Path(tmp))
        self.assertIn("no subagent transcript", str(raised.exception))

    def test_repo_agent_models_are_read(self) -> None:
        models = agents_check.agent_models()
        self.assertEqual(models.get("test-runner"), "haiku")
        self.assertEqual(agents_check.allowed_models(), [])  # #1615: the shared settings set no list

    def test_an_agent_is_judged_by_its_file_unless_the_call_names_a_model(self) -> None:
        # #466: an agent launched with no model must run on its file's; a call that passes a model is judged by it.
        # (The lean workflow types this test once used were retired on 2026-12-01; the reviewers carry the rule.)
        models = agents_check.agent_models()
        self.assertEqual((models.get("godot-api-checker"), models.get("night-skeptic")), ("sonnet", "opus"))
        cases = (
            (t("godot-api-checker", {"claude-sonnet-5-5"}), "ok"),
            (t("godot-api-checker", {"claude-opus-5-5"}), "FAIL"),
            (t("godot-api-checker", {"claude-opus-5-5"}, "opus"), "ok"),
            (t("godot-api-checker", {"claude-sonnet-5-5"}, "opus"), "FAIL"),
            (t("night-skeptic", {"claude-opus-5-5"}), "ok"),
            (t("night-skeptic", {"claude-sonnet-5-5"}, "sonnet"), "ok"),
            (t("night-skeptic", {"claude-sonnet-5-5"}), "FAIL"),
        )
        for transcript, want in cases:
            with self.subTest(agent=transcript.agent_type, requested=transcript.requested, served=transcript.served):
                self.assertEqual(agents_check.judge(transcript, models, ALLOWED)[0], want)


GIT = ["git", "-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false"]


def transcript(folder: Path, agent_id: str, meta: dict, served: str) -> None:
    folder.mkdir(parents=True, exist_ok=True)
    line = {"type": "assistant", "message": {"model": served}}
    (folder / f"agent-{agent_id}.jsonl").write_text(json.dumps(line) + "\n", encoding="utf-8")
    (folder / f"agent-{agent_id}.meta.json").write_text(json.dumps(meta), encoding="utf-8")


# Workflow agents' meta files as Claude Code writes them for a default launch (keys and values copied from the
# 2026-10-02 runs: a project reviewer and an implementer, which has no agent file and inherits the session's model).
def workflow_meta(agent_type: str, label: str, phase: str, **extra: str) -> dict:
    return {
        "agentType": agent_type,
        "description": label,
        "workflowPhase": phase,
        "spawnDepth": 1,
        "requestShape": "foreground",
        "requestNonInteractive": True,
        **extra,
    }


class WorkflowReadTest(unittest.TestCase):
    """#206: workflow agents (<session>/subagents/workflows/wf_*/agent-*.jsonl) are read beside hand-run ones."""

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name)
        transcript(self.folder / "s1" / "subagents", "h1", {"agentType": "test-runner"}, "claude-haiku-4-5-20251001")
        run = self.folder / "s1" / "subagents" / "workflows" / "wf_0407695f-d88"
        transcript(run, "w1", workflow_meta("code-reviewer", "review:code:#188", "Review"), "claude-opus-5-5")
        transcript(run, "w2", workflow_meta("workflow-subagent", "implement:#188", "Implement"), "claude-opus-5-5")
        # A launch that passes `models` (issue-task's agent({model})): recorded as `model`, like the Agent tool's.
        transcript(
            run, "w3", workflow_meta("netcode-security-reviewer", "review:netcode-2:#188", "Review", model="sonnet"),
            "claude-sonnet-5-5",
        )
        (run / "journal.jsonl").write_text('{"type":"launched"}\n', encoding="utf-8")
        other = self.folder / "s2" / "subagents" / "workflows" / "wf_1a525aa7-7c9"
        transcript(other, "w4", workflow_meta("code-reviewer", "review:code:#181", "Review"), "claude-opus-5-5")

    def test_reads_hand_run_and_workflow_agents(self) -> None:
        found = {x.agent_id: x for x in agents_check.read(self.folder, None)}
        self.assertEqual(sorted(found), ["h1", "w1", "w2", "w3", "w4"])
        h1, w1, w3, w4 = found["h1"], found["w1"], found["w3"], found["w4"]
        self.assertEqual((h1.session, h1.run, h1.label), ("s1", None, ""))
        self.assertEqual((w1.session, w1.run, w1.label), ("s1", "wf_0407695f-d88", "review:code:#188"))
        self.assertEqual((w1.agent_type, w1.requested, w1.served), ("code-reviewer", None, {"claude-opus-5-5"}))
        self.assertEqual((w3.requested, w3.served), ("sonnet", {"claude-sonnet-5-5"}))
        self.assertEqual((w4.session, w4.run), ("s2", "wf_1a525aa7-7c9"))
        self.assertEqual([x.unread_keys for x in found.values()], [()] * 5)

    def test_a_session_filter_keeps_that_sessions_workflow_agents(self) -> None:
        self.assertEqual(sorted(x.agent_id for x in agents_check.read(self.folder, "s2")), ["w4"])
        self.assertEqual(sorted(x.agent_id for x in agents_check.read(self.folder, "s1")), ["h1", "w1", "w2", "w3"])

    def test_default_launches_are_judged_by_their_agent_file_or_inherit(self) -> None:
        found = {x.agent_id: x for x in agents_check.read(self.folder, None)}
        self.assertEqual(agents_check.judge(found["w1"], AGENTS, ALLOWED)[0], "ok")
        self.assertEqual(agents_check.judge(found["w2"], AGENTS, ALLOWED)[0], "skip")  # workflow-subagent inherits
        verdict, why = agents_check.judge(found["w3"], AGENTS, ALLOWED)
        self.assertEqual((verdict, why.split(",")[0]), ("ok", "requested sonnet"))  # the request beats the file's opus

    def test_a_meta_key_that_may_name_a_model_under_another_name_fails(self) -> None:
        run = self.folder / "s1" / "subagents" / "workflows" / "wf_0407695f-d88"
        meta = workflow_meta("code-reviewer", "review:code:#188", "Review", requestedModel="sonnet")
        transcript(run, "w5", meta, "claude-opus-5-5")
        w5 = next(x for x in agents_check.read(self.folder, "s1") if x.agent_id == "w5")
        self.assertEqual(w5.unread_keys, ("requestedModel",))
        verdict, why = agents_check.judge(w5, AGENTS, ALLOWED)
        self.assertEqual(verdict, "FAIL")
        self.assertIn("requestedModel", why)

    def test_a_nested_meta_key_that_may_name_a_model_fails(self) -> None:
        run = self.folder / "s1" / "subagents" / "workflows" / "wf_0407695f-d88"
        meta = workflow_meta("workflow-subagent", "implement:#188", "Implement")
        meta["request"] = {"model": "sonnet", "tools": [{"name": "x", "defaultModel": "haiku"}]}
        transcript(run, "w5", meta, "claude-opus-5-5")
        w5 = next(x for x in agents_check.read(self.folder, "s1") if x.agent_id == "w5")
        self.assertEqual(w5.unread_keys, ("request.model", "request.tools.0.defaultModel"))
        verdict, why = agents_check.judge(w5, AGENTS, ALLOWED)
        self.assertEqual(verdict, "FAIL")
        self.assertIn("request.model", why)

    def test_picked_effort_model_is_no_request(self) -> None:
        """#1613: Claude Code (2.1.317 to 2.1.321 at least) writes the model it picked the effort for, the session's,
        not the request."""
        hand = self.folder / "s4" / "subagents"
        # Keys and values modelled on the engineer's 2026-11-11 hand-run reviewers (description dropped, toolUseId
        # shortened); a launch that names a model has no launchedWithDefaults.
        meta = {
            "isBuiltIn": False, "toolUseId": "toolu_01", "spawnDepth": 1, "requestShape": "background",
            "requestNonInteractive": True, "pickedEffortModel": "claude-opus-5-5", "finished": True,
        }  # fmt: skip
        default = {**meta, "launchedWithDefaults": True}
        transcript(hand, "p1", {"agentType": "code-reviewer", **default}, "claude-opus-5-5")
        transcript(hand, "p2", {"agentType": "godot-api-checker", **default}, "claude-sonnet-5-5")
        transcript(hand, "p3", {"agentType": "code-reviewer", "model": "sonnet", **meta}, "claude-sonnet-5-5")
        transcript(hand, "p4", {"agentType": "godot-api-checker", **default}, "claude-opus-5-5")
        run = self.folder / "s4" / "subagents" / "workflows" / "wf_x"
        meta = workflow_meta("code-reviewer", "review:code:#188", "Review", pickedEffortModel="claude-opus-5-5")
        transcript(run, "p5", meta, "claude-opus-5-5")
        found = {x.agent_id: x for x in agents_check.read(self.folder, "s4")}
        self.assertEqual([x.unread_keys for x in found.values()], [()] * 5)
        self.assertEqual(found["p3"].requested, "sonnet")
        verdicts = {k: agents_check.judge(x, AGENTS, ALLOWED)[0] for k, x in found.items()}
        # p4: the effort's opus stands in for no request, so the agent file's sonnet is still what must serve.
        self.assertEqual(verdicts, {"p1": "ok", "p2": "ok", "p3": "ok", "p4": "FAIL", "p5": "ok"})

    def test_picked_effort_model_is_known_only_at_the_top_level(self) -> None:
        run = self.folder / "s1" / "subagents" / "workflows" / "wf_0407695f-d88"
        meta = workflow_meta("code-reviewer", "review:code:#188", "Review", pickedEffortModel="claude-opus-5-5")
        meta.update(requestedModel="sonnet", request={"pickedEffortModel": "claude-opus-5-5"})
        transcript(run, "w5", meta, "claude-opus-5-5")
        w5 = next(x for x in agents_check.read(self.folder, "s1") if x.agent_id == "w5")
        self.assertEqual(w5.unread_keys, ("request.pickedEffortModel", "requestedModel"))
        self.assertEqual(agents_check.judge(w5, AGENTS, ALLOWED)[0], "FAIL")

    def test_model_not_named_is_no_request(self) -> None:
        """#1783: since 2.1.331 a launch that names no model records the resolved model as `model` with
        `modelNotNamed: true`; a launch that names one records the caller's word and no flag."""
        hand = self.folder / "s5" / "subagents"
        # Keys and values copied from the engineer's 2026-12-05 test-runner runs on 2.1.334 (description dropped,
        # toolUseId shortened).
        meta = {
            "isBuiltIn": False, "toolUseId": "toolu_01", "spawnDepth": 1, "requestShape": "background",
            "requestNonInteractive": True, "pickedEffortModel": "claude-opus-5-5", "finished": True,
        }  # fmt: skip
        default = {**meta, "launchedWithDefaults": True, "modelNotNamed": True}
        transcript(hand, "n1", {"agentType": "test-runner", "model": "claude-haiku-5-5", **default}, "claude-haiku-5-5")
        transcript(hand, "n2", {"agentType": "test-runner", "model": "haiku", **meta}, "claude-haiku-5-5")
        # No agent file: the resolved model is the session's, so it inherits and is listed, not judged as a request.
        transcript(hand, "n3", {"agentType": "general-purpose", "model": "claude-opus-5-5", **default}, "claude-opus-5-5")
        # The agent file's sonnet must serve; and Claude Code must have resolved its family (n5: it recorded opus).
        sonnet = {"agentType": "godot-api-checker", "model": "claude-sonnet-5-5", **default}
        transcript(hand, "n4", sonnet, "claude-opus-5-5")
        transcript(hand, "n5", {**sonnet, "model": "claude-opus-5-5"}, "claude-sonnet-5-5")
        # `false` changes nothing: `model` is the request.
        flag_off = {"agentType": "code-reviewer", "model": "sonnet", **meta, "modelNotNamed": False}
        transcript(hand, "n6", flag_off, "claude-sonnet-5-5")
        # 2.1.330 wrote the resolved model with no flag: read as a request, so an inherited one is judged, not listed.
        flagless = {"agentType": "general-purpose", "model": "claude-opus-5-5", **meta, "launchedWithDefaults": True}
        transcript(hand, "n7", flagless, "claude-opus-5-5")
        found = {x.agent_id: x for x in agents_check.read(self.folder, "s5")}
        self.assertEqual([(x.unread_keys, x.flag_error) for x in found.values()], [((), "")] * 7)
        requested = {k: (x.requested, x.resolved) for k, x in found.items()}
        self.assertEqual(requested, {
            "n1": (None, "claude-haiku-5-5"), "n2": ("haiku", None), "n3": (None, "claude-opus-5-5"),
            "n4": (None, "claude-sonnet-5-5"), "n5": (None, "claude-opus-5-5"), "n6": ("sonnet", None),
            "n7": ("claude-opus-5-5", None),
        })  # fmt: skip
        verdicts = {k: agents_check.judge(x, AGENTS, ALLOWED)[0] for k, x in found.items()}
        self.assertEqual(
            verdicts, {"n1": "ok", "n2": "ok", "n3": "skip", "n4": "FAIL", "n5": "FAIL", "n6": "ok", "n7": "ok"}
        )
        self.assertIn(".claude/agents/test-runner.md", agents_check.judge(found["n1"], AGENTS, ALLOWED)[1])
        why = agents_check.judge(found["n5"], AGENTS, ALLOWED)[1]
        self.assertIn("resolved claude-opus-5-5, .claude/agents/godot-api-checker.md says sonnet", why)

    def test_model_not_named_of_another_shape_fails(self) -> None:
        run = self.folder / "s1" / "subagents" / "workflows" / "wf_0407695f-d88"
        for index, value in enumerate(("true", 1, None, {"model": "sonnet"})):
            with self.subTest(value=value):
                meta = workflow_meta("code-reviewer", "review:code:#188", "Review", model="claude-opus-5-5")
                meta["modelNotNamed"] = value
                transcript(run, f"x{index}", meta, "claude-opus-5-5")
                found = next(x for x in agents_check.read(self.folder, "s1") if x.agent_id == f"x{index}")
                self.assertEqual(found.requested, "claude-opus-5-5")  # not guessed away
                verdict, why = agents_check.judge(found, AGENTS, ALLOWED)
                self.assertEqual(verdict, "FAIL")
                self.assertIn(f"modelNotNamed: {value!r}, not a boolean", why)

    def test_model_not_named_is_known_only_at_the_top_level(self) -> None:
        run = self.folder / "s1" / "subagents" / "workflows" / "wf_0407695f-d88"
        meta = workflow_meta("code-reviewer", "review:code:#188", "Review", model="sonnet")
        meta["request"] = {"modelNotNamed": True}
        transcript(run, "w5", meta, "claude-sonnet-5-5")
        w5 = next(x for x in agents_check.read(self.folder, "s1") if x.agent_id == "w5")
        self.assertEqual((w5.requested, w5.unread_keys), ("sonnet", ("request.modelNotNamed",)))
        self.assertEqual(agents_check.judge(w5, AGENTS, ALLOWED)[0], "FAIL")

    def test_odd_lines_and_a_broken_meta_file_are_skipped(self) -> None:
        run = self.folder / "s3" / "subagents" / "workflows" / "wf_x"
        run.mkdir(parents=True)
        lines = ['["assistant"]', '"assistant"', "{not json, assistant", json.dumps(
            {"type": "assistant", "message": {"model": "claude-haiku-4-5-20251001"}}
        )]
        (run / "agent-w6.jsonl").write_text("\n".join(lines) + "\n", encoding="utf-8")
        (run / "agent-w6.meta.json").write_text("{", encoding="utf-8")
        (w6,) = agents_check.read(self.folder, "s3")
        self.assertEqual((w6.agent_type, w6.requested, w6.served), ("?", None, {"claude-haiku-4-5-20251001"}))


class MainTest(unittest.TestCase):
    """main() end to end on a temporary repository with a worktree and a temporary Claude config folder."""

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.main = Path(tmp.name).resolve() / "game"
        (self.main / ".claude").mkdir(parents=True)
        (self.main / ".claude" / "settings.json").write_text(json.dumps({"availableModels": ALLOWED}), encoding="utf-8")
        (self.main / ".claude" / "agents").mkdir()
        (self.main / ".claude" / "agents" / "code-reviewer.md").write_text(
            "---\nname: code-reviewer\ndescription: x\nmodel: opus\n---\nReview.\n", encoding="utf-8"
        )
        subprocess.run([*GIT, "init", "-q"], cwd=self.main, check=True)
        subprocess.run([*GIT, "add", "."], cwd=self.main, check=True)
        subprocess.run([*GIT, "commit", "-q", "-m", "x"], cwd=self.main, check=True)
        self.worktree = self.main / ".claude" / "worktrees" / "7"
        subprocess.run([*GIT, "worktree", "add", "-q", str(self.worktree)], cwd=self.main, check=True)
        self.config = Path(tmp.name).resolve() / "config"
        # Workflow and hand-run agents of a session started in the main checkout log under its key.
        self.subagents = self.config / "projects" / metrics.project_key(self.main) / "s1" / "subagents"
        transcript(self.subagents, "a1", {"agentType": "general-purpose", "model": "sonnet"}, "claude-sonnet-5-5")
        for name in ("say", "ok", "bad", "skip"):
            patcher = mock.patch.object(agents_check, name)
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_from_a_worktree_it_reads_the_main_checkouts_transcripts(self) -> None:
        self.assertEqual(agents_check.main(all_sessions=True, root=self.worktree, config=self.config), 0)
        self.assertEqual(agents_check.main(all_sessions=True, root=self.main, config=self.config), 0)

    def test_a_default_launch_with_model_not_named_passes(self) -> None:
        # #1783: the 2.1.331+ meta file of a project agent launched with no model failed every session.
        meta = {"agentType": "code-reviewer", "launchedWithDefaults": True, "model": "claude-opus-5-5",
                "modelNotNamed": True, "pickedEffortModel": "claude-opus-5-5"}  # fmt: skip
        transcript(self.subagents, "a2", meta, "claude-opus-5-5")
        self.assertEqual(agents_check.main(all_sessions=True, root=self.worktree, config=self.config), 0)
        self.assertEqual(self.verdicts()["a2"], "ok")

    def test_a_user_scope_model_passes_only_while_the_user_list_holds_it(self) -> None:
        transcript(self.subagents, "a2", {"agentType": "general-purpose", "model": OUTSIDE}, f"claude-{OUTSIDE}-5-1")
        user_settings = self.config / "settings.json"
        user_settings.write_text(json.dumps({"availableModels": [OUTSIDE]}), encoding="utf-8")
        self.assertEqual(agents_check.main(all_sessions=True, root=self.worktree, config=self.config), 0)
        user_settings.unlink()
        self.assertEqual(agents_check.main(all_sessions=True, root=self.worktree, config=self.config), 1)

    def verdicts(self) -> dict[str, str]:
        """{agent id: ok | FAIL | skip} of the last main() run, from its printed lines."""
        found = {}
        for verdict, printer in (("ok", agents_check.ok), ("FAIL", agents_check.bad), ("skip", agents_check.skip)):
            for call in printer.call_args_list:
                found[re.search(r"agent (\w+)", call.args[0]).group(1)] = verdict
        return found

    def test_workflow_agents_get_the_same_verdicts(self) -> None:
        """#206: shared list, user-scope list, fell back and neither list, for agents of a workflow run."""
        run = self.subagents / "workflows" / "wf_1"
        served_outside = f"claude-{OUTSIDE}-5-1"
        cases = {
            "w1": (workflow_meta("code-reviewer", "review:code:#7", "Review"), "claude-opus-5-5", "ok"),
            "w2": (workflow_meta("code-reviewer", "review:code:#8", "Review"), "claude-sonnet-5-5", "FAIL"),
            "w3": (workflow_meta("workflow-subagent", "implement:#7", "Implement"), "claude-opus-5-5", "skip"),
            "w4": (workflow_meta("code-reviewer", "review:2:#7", "Review", model="sonnet"), "claude-sonnet-5-5", "ok"),
            "w5": (workflow_meta("code-reviewer", "review:2:#8", "Review", model=OUTSIDE), served_outside, "ok"),
            "w6": (workflow_meta("code-reviewer", "review:2:#9", "Review", model=OUTSIDE), "claude-opus-5-5", "skip"),
        }
        for agent_id, (meta, served, _) in cases.items():
            transcript(run, agent_id, meta, served)
        (self.config / "settings.json").write_text(json.dumps({"availableModels": [OUTSIDE]}), encoding="utf-8")
        self.assertEqual(agents_check.main(all_sessions=True, root=self.worktree, config=self.config), 1)
        got = self.verdicts()
        self.assertEqual({k: got[k] for k in cases}, {k: v[2] for k, v in cases.items()})
        self.assertEqual(got["a1"], "ok")  # the hand-run agent is still read
        printed = " ".join(c.args[0] for c in agents_check.bad.call_args_list)
        self.assertIn("review:code:#8", printed)
        self.assertIn("workflow wf_1", printed)
        summary = agents_check.say.call_args_list[-1].args[0]
        self.assertIn("5 checked, 4 of them in workflows; 1 wrong", summary)

    def test_a_workflow_agent_served_by_a_model_in_neither_list_fails(self) -> None:
        run = self.subagents / "workflows" / "wf_2"
        meta = workflow_meta("code-reviewer", "review:2:#7", "Review", model=OUTSIDE)
        transcript(run, "w1", meta, f"claude-{OUTSIDE}-5-1")
        self.assertEqual(agents_check.main(all_sessions=True, root=self.worktree, config=self.config), 1)
        self.assertEqual(self.verdicts()["w1"], "FAIL")
        self.assertIn("the model guard failed", agents_check.bad.call_args.args[0])


# The example of a model outside the shared list, taken from the family table so no test adds its name.
OUTSIDE = next(f for f in agents_check.FAMILIES if f not in ALLOWED)


class UserScopeJudgeTest(unittest.TestCase):
    """Amendment A of the model-guard ADR: the user-scope availableModels may hold a model the shared list does not."""

    def judge(self, served: set[str], requested: str, user: list[str]) -> tuple[str, str]:
        return agents_check.judge(t("general-purpose", served, requested), AGENTS, ALLOWED, user=user)

    def test_a_user_scope_model_that_served_is_ok(self) -> None:
        for user in ([OUTSIDE], [OUTSIDE.capitalize()], [f"claude-{OUTSIDE}-5-1"]):
            with self.subTest(user=user):
                verdict, why = self.judge({f"claude-{OUTSIDE}-5-1"}, OUTSIDE, user)
                self.assertEqual(verdict, "ok")
                self.assertIn("user-scope", why)

    def test_a_model_in_neither_list_that_served_stays_a_fail(self) -> None:
        for user in ([], ["sonnet"], ["claude-opus-5-5"]):
            with self.subTest(user=user):
                verdict, why = self.judge({f"claude-{OUTSIDE}-5-1"}, OUTSIDE, user)
                self.assertEqual(verdict, "FAIL")
                self.assertIn("the model guard failed", why)

    def test_a_user_scope_model_that_fell_back_is_listed_not_judged(self) -> None:
        # Not a FAIL: transcripts from before the user list held it (the 2026-09-28 guard check) would keep --all red.
        verdict, why = self.judge({"claude-opus-5-5"}, OUTSIDE, [OUTSIDE])
        self.assertEqual(verdict, "skip")
        self.assertIn("fell back", why)

    def test_an_inherited_model_in_neither_list_that_served_fails(self) -> None:
        # A workflow-subagent (no agent file) overridden by `models` with no key in its meta file: still guarded.
        inherited = t("workflow-subagent", {f"claude-{OUTSIDE}-5-1"})
        for user in ([], ["sonnet"]):
            with self.subTest(user=user):
                verdict, why = agents_check.judge(inherited, AGENTS, ALLOWED, user=user)
                self.assertEqual(verdict, "FAIL")
                self.assertIn("the model guard failed", why)
        self.assertEqual(agents_check.judge(inherited, AGENTS, ALLOWED, user=[OUTSIDE])[0], "skip")
        self.assertEqual(agents_check.judge(t("workflow-subagent", {"claude-opus-5-5"}), AGENTS, ALLOWED)[0], "skip")
        self.assertEqual(agents_check.judge(inherited, AGENTS, [])[0], "skip")  # no availableModels: no guard

    def test_the_user_list_changes_nothing_for_shared_models(self) -> None:
        self.assertEqual(self.judge({"claude-opus-5-5"}, "sonnet", ["sonnet", OUTSIDE])[0], "FAIL")
        self.assertEqual(self.judge({"claude-sonnet-5-5"}, "sonnet", [OUTSIDE])[0], "ok")
        self.assertEqual(self.judge({"claude-opus-5-5"}, OUTSIDE, ["sonnet"]), self.judge({"claude-opus-5-5"}, OUTSIDE, []))


class UserModelsTest(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.config = Path(tmp.name)
        self.settings = self.config / "settings.json"

    def test_reads_the_list(self) -> None:
        self.settings.write_text(json.dumps({"env": {}, "availableModels": ["x", "y"]}), encoding="utf-8")
        self.assertEqual(agents_check.user_models(self.config), ["x", "y"])
        self.settings.write_text(json.dumps({"availableModels": ["z"]}), encoding="utf-8-sig")  # PowerShell's BOM
        self.assertEqual(agents_check.user_models(self.config), ["z"])

    def test_no_file_or_no_key_is_an_empty_list(self) -> None:
        self.assertEqual(agents_check.user_models(self.config), [])
        self.settings.write_text("{}", encoding="utf-8")
        self.assertEqual(agents_check.user_models(self.config), [])

    def test_a_broken_file_is_a_failure_that_names_it(self) -> None:
        for text in ("{", "[]", '{"availableModels": "x"}', '{"availableModels": [1]}'):
            with self.subTest(text=text):
                self.settings.write_text(text, encoding="utf-8")
                with self.assertRaises(Failure) as caught:
                    agents_check.user_models(self.config)
                self.assertIn(str(self.settings), str(caught.exception))

    def test_claude_config_dir_is_honoured(self) -> None:
        self.settings.write_text(json.dumps({"availableModels": ["x"]}), encoding="utf-8")
        with mock.patch.dict(os.environ, {"CLAUDE_CONFIG_DIR": str(self.config)}):
            self.assertEqual(agents_check.user_models(), ["x"])


class NoListJudgeTest(unittest.TestCase):
    """#1615 (the model-guard ADR's amendment of 2026-11-16): the shared settings set no availableModels, so with no
    user list either nothing is guarded; a requested model, Fable included, must be what served it."""

    def judge(self, served: set[str], requested: str | None = None, agent_type: str = "general-purpose") -> str:
        return agents_check.judge(t(agent_type, served, requested), AGENTS, [], user=[])[0]

    def test_a_requested_model_must_be_what_served_it(self) -> None:
        self.assertEqual(self.judge({f"claude-{OUTSIDE}-5-2"}, OUTSIDE), "ok")
        self.assertEqual(self.judge({f"claude-{OUTSIDE}-5-2"}, f"claude-{OUTSIDE}-5-2"), "ok")
        self.assertEqual(self.judge({"claude-opus-5-5"}, OUTSIDE), "FAIL")
        self.assertEqual(self.judge({"claude-sonnet-5-5"}, "sonnet"), "ok")
        self.assertEqual(self.judge({"claude-opus-5-5"}, "sonnet"), "FAIL")

    def test_agent_files_and_inherited_models_as_before(self) -> None:
        self.assertEqual(self.judge({"claude-opus-5-5"}, agent_type="code-reviewer"), "ok")
        self.assertEqual(self.judge({"claude-sonnet-5-5"}, agent_type="code-reviewer"), "FAIL")
        self.assertEqual(self.judge({f"claude-{OUTSIDE}-5-2"}, agent_type="workflow-subagent"), "skip")

    def test_a_user_list_alone_is_judged_as_the_shared_one(self) -> None:
        # With no shared list a user list is the whole merged list: Claude Code restricts to exactly it.
        def judge(served: set[str], requested: str | None = None, agent_type: str = "general-purpose") -> str:
            return agents_check.judge(t(agent_type, served, requested), AGENTS, [], user=["sonnet"])[0]

        self.assertEqual(judge({"claude-sonnet-5-5"}, "sonnet"), "ok")
        self.assertEqual(judge({"claude-opus-5-5"}, "sonnet"), "FAIL")  # not "fell back": the list holds sonnet
        self.assertEqual(judge({"claude-opus-5-5"}, "opus"), "FAIL")  # outside the list, yet served
        self.assertEqual(judge({"claude-sonnet-5-5"}, "opus"), "ok")  # outside the list, fell back
        self.assertEqual(judge({"claude-opus-5-5"}, agent_type="workflow-subagent"), "FAIL")


if __name__ == "__main__":
    unittest.main()
