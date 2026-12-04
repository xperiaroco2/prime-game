"""`agents-check`: assert that each subagent was served by the model family it asked for (docs/AGENT_WORKFLOW.md §5).

Claude Code writes each subagent's transcript to
~/.claude/projects/<project>/<session>/subagents/agent-<id>.jsonl, with agent-<id>.meta.json next to it. The meta file
holds `agentType` and `model`: the caller's request, or since 2.1.330 the model Claude Code resolved for a launch that
named none (see `modelNotNamed` below); every assistant line of the transcript holds the model that actually answered. The expected family is the caller's `model`, else the `model:` of the project agent in
.claude/agents/<agentType>.md; a subagent with neither inherits the session's model and is only listed, unless a
model in neither availableModels list served it (a failure, as below). Families, not exact IDs, are compared.

`availableModels` is the shared list (.claude/settings.json) plus the user-scope one (settings.json in the config
folder: ~/.claude, or CLAUDE_CONFIG_DIR), merged as Claude Code merges lists across non-managed scopes
(code.claude.com/docs/en/settings, "Lists merge instead of overriding", read 2026-10-02). Not modelled: managed
settings, whose list replaces the merged one (none on the engineer's PC, checked 2026-10-02), and
.claude/settings.local.json. Since #1615 the shared settings set no list (the model guard ended 2026-11-16), so with no user list either nothing is guarded:
a requested model must be what served it, whatever its family; a user list alone is the whole list and is judged as
the shared one. When a list exists, a requested model from it must be what served it. With both lists, a model only
in the user list is ok when it served; when another family served it, it
fell back and is listed, not judged (its transcripts from before the user list held it would otherwise keep `--all`
red). A requested model in no list must NOT be what served it (the model guard); a broken user settings file is a
failure that names it.

The folders read are the main checkout's and its .claude/worktrees/* sessions' (the main checkout is found as `metrics`
finds it, from git's common dir), so a run from a worktree reads what a run from the main checkout reads.

Workflow agents (#206) are read too, with the same verdicts: <session>/subagents/workflows/wf_*/agent-<id>.jsonl and
its .meta.json, the layout `metrics` reads (whose meta reader this module reuses). A default launch's meta file holds
`agentType` (a project agent such as code-reviewer, judged by its file's `model:`; else `workflow-subagent`, which
inherits the session's model), `description` (the workflow's label, such as review:code:#188), `workflowPhase`,
`spawnDepth`, `requestShape` and `requestNonInteractive`, and no model.
A launch that passes `models` records the requested model as `model`, as the Agent tool's meta file does (seen with
Claude Code 2.1.321: a task-implementer launched with sonnet); any other meta key that names a model
(`MODEL_KEY_RE`, at any depth, such as `request.model`) still fails, so a different key cannot pass silently as an
unrequested model.
One such key is known and read as no request (#1613): the top-level `pickedEffortModel`, which Claude Code writes
since 2.1.317 at the latest (seen through 2.1.321) beside `model` in hand-run and workflow agents' meta files alike. In its source the two are separate: `model` is
the caller's request, `pickedEffortModel` the model the effort level was picked for (unset: the session's main-loop
model). On the engineer's PC (2026-11-12) it said claude-opus-5-5 in every file, godot-api-checker runs and
`model: sonnet` launches included, whose transcripts sonnet alone answered.

The other known one (#1783) is the top-level `modelNotNamed`. Since 2.1.330 a launch that names no model records as
`model` the model Claude Code resolved for it (the agent file's, else the session's), as a full ID: 2.1.330 with no
flag, 2.1.331 on (seen through 2.1.334) with `modelNotNamed: true` beside it. A launch that names one records the
caller's word (`model: "haiku"`) and no flag. So `modelNotNamed: true` means `model` is no request: the agent is
judged by its agent file, or inherits, as a default launch with no `model` was before; and for an agent file the
resolved model must be of its family too (on the engineer's PC, 2026-12-05, it always was), else Claude Code recorded
one model and served another, a silent pass. `false` changes nothing; any other value fails. 2.1.330's flagless resolved `model` still reads as a request: it is the agent
file's model, or the session's for an agent with none, so the verdict is the same but for an inherited one, which is
judged instead of listed.

Unknown keys: one whose name holds "model" fails, by design: a request recorded under a key this module does not read
would otherwise pass as no request, the silent pass the check exists to catch. Every other key is ignored, so a new
meta key breaks the check only when it may change what a model means.
"""

from __future__ import annotations

import json
import os
import re
from collections.abc import Sequence
from dataclasses import dataclass
from pathlib import Path

from . import instructions
from .common import ROOT, Failure, bad, ok, say, skip

FAMILY_RE = re.compile(r"^claude-([a-z]+)-")
FAMILIES = ("opus", "sonnet", "haiku", "fable")
# A meta key that may hold a requested model under a name this module does not read (`model` is read).
MODEL_KEY_RE = re.compile(r"model", re.IGNORECASE)
# Top-level keys MODEL_KEY_RE matches that hold no request or are read elsewhere: the model Claude Code picked the
# effort level for (#1613), and the flag that `model` holds the resolved model, not the caller's (#1783; read in
# requested_model).
NOT_NAMED_KEY = "modelNotNamed"
NOT_REQUEST_KEYS = frozenset({"pickedEffortModel", NOT_NAMED_KEY})


@dataclass
class Transcript:
    session: str
    agent_id: str
    agent_type: str
    requested: str | None
    served: set[str]
    run: str | None = None  # the workflow run's folder (wf_*), None for a hand-run subagent
    label: str = ""  # a workflow agent's label (the meta file's description)
    unread_keys: tuple[str, ...] = ()  # meta keys (dotted paths) but `model` and NOT_REQUEST_KEYS that may name a model
    resolved: str | None = None  # the model Claude Code resolved, when modelNotNamed says `model` holds it (#1783)
    flag_error: str = ""  # why modelNotNamed could not be read: a value that is not a boolean


def config_dir() -> Path:
    return Path(os.environ.get("CLAUDE_CONFIG_DIR") or str(Path.home() / ".claude"))


def project_dirs(root: Path = ROOT, base: Path | None = None) -> list[Path]:
    """A checkout's transcript folders: the checkout itself and its .claude/worktrees/* sessions (`base`: the config
    folder)."""
    name = re.sub(r"[^A-Za-z0-9]", "-", str(root))
    projects = (base or config_dir()) / "projects"
    if not projects.is_dir():
        return []
    return sorted(
        p for p in projects.iterdir() if p.is_dir() and (p.name == name or p.name.startswith(f"{name}--claude-worktrees-"))
    )


def family(model: str) -> str | None:
    """'claude-opus-5-5' -> 'opus'; an alias ('sonnet') is its own family; '<synthetic>' and unknowns -> None."""
    model = model.lower()
    if model in FAMILIES:
        return model
    match = FAMILY_RE.match(model)
    return match.group(1) if match and match.group(1) in FAMILIES else None


def served_models(path: Path) -> set[str]:
    """Every model that answered in a transcript: the `model` of its assistant lines."""
    served = set()
    with path.open(encoding="utf-8", errors="replace") as lines:
        for line in lines:
            if '"assistant"' not in line:  # most lines of a long transcript are tool results: skip their parse
                continue
            try:
                entry = json.loads(line)
            except ValueError:
                continue
            if not isinstance(entry, dict):
                continue
            message = entry.get("message")
            if entry.get("type") == "assistant" and isinstance(message, dict) and message.get("model"):
                served.add(str(message["model"]))
    return served


def model_keys(value: object, prefix: str = "") -> list[str]:
    """Dotted paths of the keys at any depth of a meta file that may name a model, except the top-level `model` and
    NOT_REQUEST_KEYS."""
    found = []
    if isinstance(value, dict):
        for key, item in value.items():
            path = f"{prefix}{key}"
            if path != "model" and path not in NOT_REQUEST_KEYS and MODEL_KEY_RE.search(str(key)):
                found.append(path)
            found += model_keys(item, f"{path}.")
    elif isinstance(value, list):
        for index, item in enumerate(value):
            found += model_keys(item, f"{prefix}{index}.")
    return found


def requested_model(meta: dict) -> tuple[str | None, str | None, str]:
    """(the caller's request, the model Claude Code resolved, why the flag could not be read) from `model` and
    `modelNotNamed` (#1783): with the flag true `model` is the resolved model, else the request."""
    not_named = meta.get(NOT_NAMED_KEY, False)
    model = str(meta["model"]) if meta.get("model") else None
    if not isinstance(not_named, bool):  # an unknown shape of a known key: fail, never guess
        return model, None, f"its meta file holds {NOT_NAMED_KEY}: {not_named!r}, not a boolean"
    return (None, model, "") if not_named else (model, None, "")


def read(folder: Path, session: str | None) -> list[Transcript]:
    """The hand-run subagents and the workflow agents of one project folder (`session`: only that session's)."""
    from . import metrics  # here, not at the top: metrics imports this module

    found = []
    prefix = session or "*"
    paths = [
        *folder.glob(f"{prefix}/subagents/agent-*.jsonl"),
        *folder.glob(f"{prefix}/subagents/workflows/wf_*/agent-*.jsonl"),
    ]
    for path in sorted(paths):
        parts = path.relative_to(folder).parts  # (session, "subagents", [ "workflows", run, ] file)
        workflow = len(parts) == 5
        meta = metrics.read_meta(path)
        requested, resolved, flag_error = requested_model(meta)
        found.append(
            Transcript(
                session=parts[0],
                agent_id=path.stem.removeprefix("agent-"),
                agent_type=str(meta.get("agentType", "?")),
                requested=requested,
                served=served_models(path),
                run=parts[3] if workflow else None,
                label=str(meta.get("description", "")) if workflow else "",
                unread_keys=tuple(sorted(model_keys(meta))),
                resolved=resolved,
                flag_error=flag_error,
            )
        )
    return found


def agent_models(root: Path = ROOT) -> dict[str, str]:
    models = {}
    for path in sorted((root / ".claude" / "agents").glob("*.md")):
        value = instructions.parse(path.read_text(encoding="utf-8")).fields.get("model")
        if isinstance(value, str) and value:
            models[path.stem] = value
    return models


def allowed_models(root: Path = ROOT) -> list[str]:
    settings = json.loads((root / ".claude" / "settings.json").read_text(encoding="utf-8"))
    return list(settings.get("availableModels", []))


def user_models(config: Path | None = None) -> list[str]:
    """The user-scope `availableModels` (settings.json in the config folder); [] when the file or the key is missing."""
    path = (config or config_dir()) / "settings.json"
    if not path.is_file():
        return []
    try:
        settings = json.loads(path.read_text(encoding="utf-8-sig"))
    except ValueError as exc:
        raise Failure(f"{path}: not valid JSON ({exc})") from exc
    if not isinstance(settings, dict):
        raise Failure(f"{path}: not a JSON object")
    value = settings.get("availableModels", [])
    if not isinstance(value, list) or not all(isinstance(m, str) for m in value):
        raise Failure(f"{path}: availableModels must be a list of model names, not {value!r}")
    return value


def judge(t: Transcript, agents: dict[str, str], allowed: list[str], user: Sequence[str] = ()) -> tuple[str, str]:
    """('ok' | 'FAIL' | 'skip', explanation). `allowed`: the shared availableModels; `user`: the user-scope one."""
    # With no shared list (#1615) a user list alone is the whole merged list, so Claude Code restricts to exactly it:
    # it is judged as the shared one, not as an extra.
    if not allowed:
        allowed, user = list(user), ()
    families = {family(m) for m in t.served} - {None}
    served = ", ".join(sorted(t.served)) or "nothing"
    if t.flag_error:  # first: a flag of another shape is the cause, any key below it a symptom
        return "FAIL", f"{t.flag_error}: teach tools/runner/agents_check.py that value"
    if t.unread_keys:
        return "FAIL", (
            f"its meta file holds {', '.join(t.unread_keys)}, which may name a requested model under a key "
            "agents-check does not read (it reads `model`): teach tools/runner/agents_check.py that key"
        )
    if not families:
        return "skip", f"no model answered ({served})"
    source = "requested"
    expected = t.requested if t.requested and t.requested != "inherit" else None
    if expected is None and t.agent_type in agents and agents[t.agent_type] != "inherit":
        expected, source = agents[t.agent_type], f".claude/agents/{t.agent_type}.md"
    if expected is None:
        # No request and no agent file: whatever served it must still be in a list (the model guard), else a
        # `models` override recorded under no key at all would pass as an inherited model.
        outside = families - {family(m) for m in (*allowed, *user)}
        if (allowed or user) and outside:
            return "FAIL", (
                f"inherits, yet served {served}, outside availableModels (shared and user scope): "
                "the model guard failed"
            )
        return "skip", f"inherits the session model; served {served}"
    want = family(expected)
    if want is None:
        return "FAIL", f"{source} model {expected!r} is not a known family"
    if t.resolved and family(t.resolved) != want:
        return "FAIL", f"{NOT_NAMED_KEY}: Claude Code resolved {t.resolved}, {source} says {expected}; served {served}"
    # By family, so a full ID such as claude-sonnet-5-5 counts as the allowed alias sonnet. With no list at all
    # nothing is guarded (#1615): the requested model must be what served it, as for a listed one.
    if allowed and want not in {family(a) for a in allowed}:
        if want in {family(u) for u in user}:
            scope = f"{source} {expected} (user-scope availableModels), served {served}"
            if families == {want}:
                return "ok", scope
            return "skip", f"{scope}: it fell back (the user list did not hold it then, or the model was unavailable)"
        if want in families:
            return "FAIL", (
                f"{source} {expected}, outside availableModels (shared and user scope), yet served {served}: "
                "the model guard failed"
            )
        return "ok", f"{source} {expected} is outside availableModels; the guard served {served} instead"
    if families == {want}:
        return "ok", f"{source} {expected}, served {served}"
    return "FAIL", f"{source} {expected}, served {served}"


def main(
    session: str | None = None,
    all_sessions: bool = False,
    *,
    root: Path = ROOT,
    config: Path | None = None,
) -> int:
    """`root`: the checkout whose agent files and shared settings apply; `config`: the Claude config folder."""
    from . import metrics  # here, not at the top: metrics imports this module

    if not session and not all_sessions:
        session = os.environ.get("CLAUDE_CODE_SESSION_ID") or None
    scope = "all sessions" if all_sessions or not session else f"session {session}"
    say(f"agents-check ({scope})")
    agents, allowed, user = agent_models(root), allowed_models(root), user_models(config)
    say(f"availableModels: shared {', '.join(allowed) or 'none'}; user scope {', '.join(user) or 'none'}")
    # The main checkout's folders and its worktrees' sessions, from any worktree, as metrics reads them (#178).
    folders = project_dirs(metrics.main_checkout(root), config)
    transcripts = [t for folder in folders for t in read(folder, None if all_sessions else session)]
    judged = failed = in_workflows = 0
    for t in transcripts:
        verdict, why = judge(t, agents, allowed, user)
        where = f"agent {t.agent_id[:10]}, session {t.session[:8]}"
        if t.run:
            where = f"{t.label or '?'}, agent {t.agent_id[:10]}, workflow {t.run}, session {t.session[:8]}"
        label = f"{t.agent_type} ({where}): {why}"
        if verdict == "ok":
            ok(label)
        elif verdict == "FAIL":
            bad(label)
            failed += 1
        else:
            skip(label)
            continue
        judged += 1
        in_workflows += t.run is not None
    if judged == 0:
        raise Failure(
            f"no subagent transcript with an expected model in {scope}. Run a project subagent (for example "
            "test-runner) first, or pass --all."
        )
    say(
        f"agents-check: {'FAILED' if failed else 'passed'} ({judged} checked, {in_workflows} of them in workflows; "
        f"{failed} wrong)"
    )
    return 1 if failed else 0
