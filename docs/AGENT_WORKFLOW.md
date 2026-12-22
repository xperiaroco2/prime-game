# Agent Workflow

How agents work on prime-game: what we do, not why (the reasons: `docs/decisions/`). The process itself is §7 and
[its ADR](decisions/2026-12-01-release-epics-cards.md). 👤 marks a step only the engineer can do.

**Codex entry point.** Follow the [root instructions](../AGENTS.md) and [workspace guide](WORKSPACE.md).
The project uses the release and review rules below. References to Claude sessions, slash commands, model
selection, automatic hooks and permissions describe the previous client. Use the runner and checklists
explicitly in Codex. Check the actual session permissions and tools before relying on any automation.
Old `CLAUDE.md` files forward to their sibling `AGENTS.md` so that existing references still work.

## 1. Ground rules

- **Moving state lives in GitHub**: issues (cards, epics as issues with sub-issues), PRs and the board. Durable
  knowledge lives in `AGENTS.md` files, `docs/` and ADRs. No planning files, no Markdown status lists.
- **No workflow framework:** plain plan mode plus our own skills (§6)
  ([ADR](decisions/2026-09-28-no-workflow-framework.md)).
- **Proportionate protection:** a hobby project for the engineer and his friends. Protections stop accidents and lost
  work, not attackers; no privacy or security hardening nobody asked for. Secrets are never committed.
- **The repo is English**: code, comments, docs, commits, issues, PRs. Chat follows the engineer's settings.
- **The engineer writes zero code.** An agent verifies its own work from the command line and never claims something
  works without running it.

## 2. Environment

| Item | Rule |
|---|---|
| Surface | Codex on Windows. The runner can use existing machine paths without launching Claude Code. |
| Shell | PowerShell 5.1 is primary (no `&&`/`\|\|`: `A; if ($LASTEXITCODE -eq 0) { B }`); the Bash tool is Git Bash. Structured arguments go in files |
| Machine paths | `GODOT_BIN`, `GODOT_GUI_BIN`, `PYTHON_BIN`, `GDTOOLKIT_DIR` in the `env` of `~/.claude/settings.json` ([ADR](decisions/2026-09-28-machine-env-in-user-settings.md)); the runner also reads them from there (and from `.claude/settings.local.json`) when the process lacks one, so a plain terminal needs no Windows variables. It puts an 8.3 short `TEMP`/`TMP` into its long form; `doctor` says where each value came from |
| Checkouts | Locate the main checkout with `git rev-parse --path-format=absolute --git-common-dir` and existing task folders with `git worktree list`. The older runner creates `<main>\.claude\worktrees\<n>`. See the [workspace guide](WORKSPACE.md) for sibling repositories. |
| Personal settings | `~/.claude/settings.json`: `"language"`, `"permissions": {"defaultMode": ...}`, the machine paths; personal rules in `~/.claude/CLAUDE.md`. `.claude/settings.local.json` is gitignored: personal approvals and the `claudeMdExcludes` that `doctor` adds (§3) |
| Godot import scope | `docs/.gdignore` keeps the editor from importing `docs/` |

### 2.1 Cloud sessions
Not used: the director cannot see a cloud session end ([ADR](decisions/2026-12-01-release-epics-cards.md)). A Linux
container (CI-like) that must run the runner starts with `tools/cloud/setup.sh` (pinned Godot, gdtoolkit and Node;
the Windows-only TwoVoIP extension left out by a sparse checkout), then `tools/run.sh doctor`. It cannot open Godot
windows (`shot`, `playcheck`) or run the Windows-only steps.

### 2.2 Shell notes for agents
Known shell failures on this machine (root `AGENTS.md`, Shell, keeps the rules that prevent prompts and lost work):
- PowerShell 5.1 breaks quoted arguments containing spaces for native exes (`gh --jq '.a + " " + .b'`): use Bash.
- `bash` on PATH is the WSL launcher, not Git Bash (§11.15). In Git Bash `python` is a Store stub: use `$PYTHON_BIN`.
- In the Bash tool `\\` arrives as `\`, even in single quotes and heredocs: write such code to a file with Write.
- `.cmd` files are CRLF and never read `%ERRORLEVEL%` inside a `( )` block.
- PowerShell's `*>` writes UTF-16 and its `$?` is a boolean: background jobs with a log run in the Bash tool (§11.17).

## 3. Instruction files and memory

| File | Loaded | Content | Budget (`lint`) |
|---|---|---|---|
| Root `AGENTS.md` | Read at the start and after compaction | Hard rules, architecture invariants, command names, shell rules, ownership, routing, definition of done, stop-and-ask, a pointer to `docs/HUMAN_SESSIONS.md` | 150 lines and 9,216 bytes loaded, with any unscoped rule |
| Area `AGENTS.md` (`core/ server/ net/ client/ voice/ content/ levels/`) | Read before work in that folder | That area's rules | 100 lines and 10,240 bytes each |
| `.claude/rules/*.md` with `paths:` | Read explicitly for matching files | `gdscript.md`, `tests.md`, `godot-resources.md` | 60 lines each |
| `.claude/skills/<name>/SKILL.md` | On invocation, whole | §6 | 500 lines and 16,000 bytes; detail in files beside it |
| `docs/HUMAN_SESSIONS.md` | Read by a chat with the engineer before its first reply and after a compaction | Talking to him, memory, the dictation glossary | none |
| `docs/*.md` | Only when read, by section | Architecture (with the content API), GDD, roadmap, ADRs | none |

- Codex reads project instructions from the worktree root down to its launch directory. If a session starts
  at the root and works in another area, read that area's `AGENTS.md` before editing. Verify discovery in a
  fresh CLI context with `codex exec --ephemeral --json --sandbox read-only -C <dir>` and a prompt that
  requests a distinctive rule from the injected instructions without reading files or running tools.
- The invariants live in root because area files drop out after a compaction
  ([ADR](decisions/2026-09-29-instruction-files-and-budgets.md)). `lint` keeps the original budgets: frontmatter
  and block-level HTML comments are free. A rule added to root trims another into its doc in the same PR.
- **Legacy exclusions.** A Claude Code session started in `<main>` reads the forwarding file. A worktree session
  loads only that worktree's copies. `doctor` (the full one) puts `**/.claude/worktrees/*/CLAUDE.md` and
  `**/.claude/worktrees/*/.claude/rules/**` into the main checkout's `.claude/settings.local.json`, so a main-started
  session that reads worktree files loads no second copy; never into the tracked settings, where it would remove a
  worktree session's only root file.
- **Commands:** root lists only the names; each command's `--help` (its description in `tools/runner/cli.py`) says
  the rest. `test_cli_help.py` fails a name missing on either side.
- **Docs by section:** `tools\run.cmd section <doc>` prints the outline (§, title, lines, tokens), `section <doc> <§>...`
  those sections; `section <file.py|.gd|.js> [symbol]` outlines code. § numbers are stable: a section is never
  renumbered or moved, since code and issues cite them; a deleted section's number may later hold new content. `lint` fails a duplicate §, an unnumbered heading under a
  numbered one in ARCHITECTURE or AGENT_WORKFLOW, and a § reference to those two that resolves to nothing
  (`tools/runner/refs.py`). Read an ADR by section too, and each section once per context.
- **Memory:** auto memory is personal and never holds shared rules or task state (`docs/HUMAN_SESSIONS.md`, Memory).

## 4. Session protocol

### 4.1 Start a card
1. The director opens one fresh named Codex child for an approved issue and binds its task worktree (§7.2).
   Run `tools\run.cmd doctor --quick`. A red result blocks the card with a plain-language fix.
2. Use `gh issue view <n> --comments`. Read the latest handoff, the linked docs and ADR sections, and the area
   AGENTS.md files. Check live main, the task branch and the open PRs for overlapping ownership (§9).
3. Confirm the absolute worktree path, branch, status and base with `git rev-parse --show-toplevel`,
   `git status -sb`, `git remote -v` and `git worktree list`. Run every task command from the task worktree.
4. Create new checkouts with `git worktree add` under the Codex worktree directory, from live `origin/main`
   for a normal card. Use `codex/<n>-<slug>` unless the card names a branch. For a stacked card use
   `start <n> --base <parent>` to preserve the recorded parent and base tip used by publish after parent
   retargeting. Attach the checkout to the director chat. Confirm assignment and board status, using
   `board move <n> in-progress` where needed.
5. Restate the goal, acceptance criteria, plan, verification and risks. The approved card and its blueprint
   stand for a plan approval. A session opened directly by the engineer uses plan mode for non-trivial work.

The runner's start command still supports runner-managed worktrees under .claude/worktrees/<n>.
Read `start --help` for `--here`, `--include`, `--base` and `--dry-run`. Its client-session probe covers Claude Code.
Confirm actual ownership independently. After merge, use `worktree-done` for an idle runner-managed worktree.
For a Codex-linked checkout, confirm it is idle, that its head is preserved and the status is clean before
removing it through the host or Git.

### 4.2 Finish the card
1. `tools\run.cmd verify --changed` in the background with `wait <log>` (§11.17); paste the tail; red → stop and
   report. A plain `verify` runs `doctor --quick`, `lint` and `check`; every test runs on CI's `verify --full`, so CI
   green on the PR is the test gate ([ADR](decisions/2026-10-09-tests-on-ci-local-lint-and-check.md)). Never weaken a
   test. **A design-only diff** (every path on `.github/design-only-paths.txt`: Markdown nothing reads) runs `doctor`
   and `lint` only, and CI skips its Godot parts.
2. Fresh-context reviews, from the changed paths: code → `code-reviewer` (docs-only or content-data diff: optional fresh docs review); `core/ server/ net/ voice/ tests/harness/` or `client/` (not
   `client/ui/`) → also `netcode-security-reviewer`; `.gd/.tscn/.tres` → also `godot-api-checker`. None for a
   design-only diff. Fix findings or list them in the PR.
3. Update the doc that owns any durable knowledge that changed. `docs/ARCHITECTURE.md` is a contract, not a
   changelog: edit the stale section, add no "Built in #n" text. A third-party asset gets its credit (§10).
4. `tools\run.cmd publish` in the background with `wait <log>`: rebase on the PR's base (else the recorded parent,
   else `main`), `verify` unless an identical tree was just verified green, push with a lease (§8.3).
5. Open a draft PR from the template: `Closes #42`, summary, the verify tail, `shot` PNGs or a clip and "what changed on
   screen" for anything visible (a placeholder labelled "PLACEHOLDER" on the image; a player-facing piece's likeness
   sheet and passing verdict linked, §7.1 "Player-facing pieces"), docs updated yes/no, and "Approved by the
   engineer: <link>" when the content area or an ADR changed on his recorded word.
6. The handoff comment on the issue (Done / Left / Decisions / Gotchas, the PR link); `tools\run.cmd board move 42
   in-review`. Merging is the director's (§7.2).

### 4.3 Context hygiene
- One card per session; the next card is a new session (§7.1).
- After a compaction, read the area `AGENTS.md` again before editing, and `docs/HUMAN_SESSIONS.md` in a chat with the
  engineer.
- Read docs by section and logs by search (grep the failing test or `FAIL`), never whole: what is read stays in
  every later call.

## 5. Subagents and models

Use native Codex children for independent review, blind critique and bounded investigations where the active
session authorizes delegation. Read the matching .claude/agents/ file as a review checklist. Its YAML model,
tool and permission fields configure Claude Code. In the Codex brief give the child a task name, one question
or deliverable, the absolute worktree and exact head, relevant instructions and constraints, and when to
stop. Keep reviewers read-only, give them fresh context and ask for findings with file, line and reasoning.
Verify their findings before acting.

| Checklist | Job |
|---|---|
| code-reviewer | Check the diff against AGENTS.md, relevant ARCHITECTURE sections and the content API |
| netcode-security-reviewer | Check information leaks, intent validation and host trust against ARCHITECTURE §5, §4.2 and §4.6 |
| godot-api-checker | Check scene, resource and script APIs against the pinned Godot version and generated API dump |
| test-runner | Run the named runner checks and return their outcome |
| night-skeptic | Recheck audit candidates against §15 |

Report child name, scope, head, findings and model or effort when the launch or runtime exposes it. Mark
other values unverified. Report a missing independent review and leave its gate open. Existing visual
calibration and model requirements still apply (§7.1).

agents-check audits Claude Code subagent transcripts. Run it when that client performed the work and report
it as a Claude audit. The metrics and wave transcript reports and permissions replay also cover Claude Code.
Use Codex child results, runner exit codes and the exact PR head for the current workflow.

## 6. Skills

Read the committed checklists directly from `.claude/skills/<name>/SKILL.md` in Codex. Their frontmatter configures Claude Code.

| Skill | Does |
|---|---|
| `start-task`, `finish-task` | §4.1, §4.2; `start-task` also sets the card's path (§7.1) |
| `director` | The engineer's director session (§7.2) |
| `new-mechanic` | The front door for a mechanic idea: interview, the GDD section with open questions, cards on his OK; never invented content |
| `new-level-piece` | A room, prop, interactable or task station in `levels/` by the level conventions; `normalize`; a `shot` |
| `log-intervention` | His correction of how agents work becomes a rule in the right instruction file, in one PR |
| `onboard` | Set up a machine: `doctor`, user settings after approval, hooks and LFS, the human-only checklist |
| `night-audit` | One read-only audit lens a night, each finding re-checked by `night-skeptic` (§15) |

- No skill is named `doctor`, `verify` or `run` (they would replace bundled commands). Every skill stays
  model-invocable, so a dictated "заверши задачу" works; `start-task` and `finish-task` never use `context: fork`.
- `lint` checks the frontmatter: a strict YAML subset, `name` = folder, no unknown field (Claude Code ignores one
  silently), `description` + `when_to_use` within the 1,536-character listing cap, a PowerShell twin for every Bash
  rule in `allowed-tools`, and every relative link in a skill's files naming a file that exists.
- Claude Code compatibility: of the bundled skills, only `code-review` (step 2 of §4.2) and `workflow-authoring` stay in the model's listing;
  `skillOverrides` in `.claude/settings.json` sets the rest to `"user-invocable-only"`
  ([ADR](decisions/2026-10-08-skill-listing-and-account-connectors.md)). A Claude Code update that brings a new
  bundled skill needs a new entry.
- In Claude Code, `allowed-tools` pre-approves only for the invoking turn; ask and deny rules still win. A running session sees edits
  to existing skills at once, a new skill folder only after `/reload-skills`.

## 7. The flow: releases, epics, cards

The decision: [ADR](decisions/2026-12-01-release-epics-cards.md). One release at a time (`docs/ROADMAP.md`).

- **The sit-down** opens a release, with the engineer and the director: what the release is, its epics, each epic's
  cards. The director brings every open question of the release in one batch, with pictures, options and a
  recommendation; he answers and approves the cards. Taste is settled there, never taken for him.
- **A card** is an issue from the `card` template (what the player sees and does, a picture, the numbers, what is not
  in it, done when), a sub-issue of its epic, with one `area:*` label. It is sized to be one session's whole job;
  small fixes in one area are batched into one card. Anything new and visible that is not on an approved card is a new
  card for him, never added quietly.
- **Kinds:** code, art, level, UI, sound. At most three card sessions at once, never two of one kind (they share
  Blender, a repo and the PC's heavy renders and `verify`s).
- **Review sit-downs:** every two or three days, or when the approved cards run out: the visible PRs in a batch (their
  shots or clips), the questions that waited, the next cards. Visible PRs merge on his yes there.
- **A release ends** when it meets the ADR's bar (rule 5), with a tagged build (§11.24) and a short retrospective;
  between releases mistakes caught late go through the lessons loop (§7.4).

### 7.1 A card session
One fresh worker per approved card, started by the director (§7.2), in the task worktree of the repository it changes. The worker takes the card end to end and sends its handoff to the director.

1. **Start:** read the start-task checklist (§4.1). Read the card, its epic and the sections it links.
2. **Research:** how good games solve the same thing (references, the engine's options, our code's seams). Notes stay
   in the session or the PR, never in a planning file.
3. **Concepts** (player-facing pieces; a pure code card skips this step): several distinct concepts, each scored by a
   **fresh-context critic** (a subagent that did not write it) against the card, the GDD's tone and the quality bar.
   The best one, or a decision page with the options and a recommendation when the card leaves a taste choice open.
   Every critic of a visible piece works by the critic protocol, `docs/critic/README.md` <!-- see #1789 -->:
   - an open question in an art lead's role ("what looks wrong or unfinished, as a player would notice it?"), never
     naming the defects already known;
   - one subject per image, at least 512 px across; motion as strips of 4 to 6 key frames, never a whole-clip grid;
   - a reference beside the build (the approved concept or build; for concepts, a reference picture);
   - two or three independent blind critics, neutral file names; every finding is checked by eye; a critic of a
     hand's shape runs on Opus;
   - calibration: known-bad crops of the same kind (`docs/critic/calibration/`) hidden among the images; a critic
     that misses one gives no verdict until the images or the prompt change.
4. **Blueprint:** what gets built, where (files, scenes, ARCHITECTURE sections), the numbers, how it is tested.
5. **Build** to the blueprint, checking each step against it; a visible piece passes its own gates and the
   protocol's critics against its concept before anyone sees it; a player-facing build passes the **likeness gate**
   (the art repo's `likeness`, its `docs/likeness.md`: the build beside its concept at the concept's angles, scored
   by fresh critics, pass at 8 of 10, parts the card cannot change named `--fixed`; two failed builds change the
   route through the director; the verdict is posted on the art PR, `likeness record --comment pr:<n>`, and the art
   merge gate refuses a head without a passing one, §10) <!-- see #1799 -->.
   It reports done only after a **blind sweep** <!-- see #1789 -->: the
   session and two or three calibrated critics see every close-up angle a player can see and every frame of every
   clip, close up and at game distance, as the protocol's images; the PR lists the sweep, each finding's fate and the
   calibration result.
6. **Finish:** read the finish-task checklist (§4.2): verify, reviews, publish, the PR with a **video or shots** for anything visible,
   the handoff comment. Give the director absolute private paths or attachments for visual evidence. Open each before handing it off. Never merge. A fix of a piece an earlier card called done records a lesson (§7.4).
7. **The note** that ends each turn: `done:` (the PR and CI links) / `running:` / `For you:` (numbered; only taste,
   go/no-go, money or destructive items, each with options and a recommendation). A taste question never blocks: keep
   the plainest placeholder, list it, go on. A technical choice takes the recommendation and is listed in the PR.

When the card is done the session stops; the next card is a new session.

**Player-facing pieces: the order** <!-- see #1799 -->. A piece the player sees (a character, a garment, a prop, a
room, a field, a machine) is built in this order, never behaviour first:
1. references; 2. concepts scored by a fresh critic, his yes on one; 3. the blueprint; 4. the art build, merged
with a passing likeness verdict for its head, or the engineer's written exception (the art merge gate checks it, §10; a
PR that is no player-facing piece says so in its body, `Likeness: not a player-facing piece (<why>)`); 5. behaviour and juice on the real art; 6. the review for him.
- An epic orders its cards so: the piece's art card comes before its behaviour cards, and a card that shows him the
  piece for judgment (a review, a "final" clip) is not opened or started until that art has merged.
- Before the art lands, behaviour may run on a placeholder, but every shot or clip of a placeholder carries
  "PLACEHOLDER" burned into the image itself, never only in the caption; a picture without it goes back unshown.

### 7.2 The director

The engineer talks to one top-level Codex chat rooted in the main checkout. That chat owns orchestration,
decisions, evidence and status. It never edits tracked files, commits, publishes or decides taste.

- **Start work** only on an approved card. Start a native child with fresh context where the host exposes
  that option. Give it a clear name, for example
  tooling_1806_codex_migration. Give it the card and approval links, acceptance criteria, absolute task
  worktree and applicable instructions. Keep the card worker and its handoffs inside the director chat.
  A cross-repository card can have multiple attached task worktrees. Report each head separately.
- **Check each handoff** against the actual PR with gh pr view and gh pr checks and read the issue comment.
  Match the live SHA to the verified head. Open each exact private artifact before sharing it with the
  engineer and check its visual gates. Ask the worker to fix red results or stale evidence.
- **Merge** only on his word. Run `tools\run.cmd merge <pr> --base main --dry-run`, then repeat without
  `--dry-run` (§10). For art pass `--repo art`. A visible PR waits for his review of its shots or clip.
- **One "For you" list** covers taste, go/no-go, money, destructive steps and gate exceptions. Include the
  evidence, options and recommendation. Read the history first. Read back an ambiguous choice before relaying
  it to the child, which records the answer on GitHub. Use the lessons loop (§7.4) for a correction or rejection.
- **Status** comes from live child state and GitHub. End with "Працює зараз:" and "Чекає на вас:". When no
  work is active, state what restarts it. Surface any specific blocker. The former Claude Desktop heartbeat
  and session controls describe that client. Monitor Codex work in the active chat. A separately scheduled
  automation needs its own authorization.
- **Context:** before replacing the director context, post "Handover to a fresh director" on #507 with the
  active children, paths and heads, next approved cards, pending decisions and GitHub evidence. Read the
  latest handover and newer decisions after resuming.

### 7.3 Effort and delegation

- Use high effort for substantial card work and independent review where the available host supports it.
  Record exact settings when visible. Keep them out of shared settings.
- Keep child assignments bounded (§5). A paid workflow needs separate approval with its agent count,
  spend estimate, limits and what to drop first. Use session scratch space or gitignored tests/scratch/
  for files that need res:// (§8.2.4).

### 7.4 Lessons ([ADR](decisions/2026-12-04-lessons-loop.md))
A mistake caught late is recorded once, fixed so a check catches the next one, and watched for repeats.

- **Record** a lesson on any of three triggers: the engineer corrects or rejects something (the director records
  it); a defect is found in a piece after it was called done, an escaped defect (the card session that finds or fixes
  it records it, `finish-task`); a check raised a false alarm (the session it misled). A lesson is an issue from the
  `lesson` template in this repo, always (an art-repo fix too), labels `lesson` and the area of the fix
  (`area:tooling` for a tool, gate or art check): the trigger, a class a repeat would share, the decision and who
  made it, the outcome (his words quoted and translated), why our checks missed it, what catches it next time.
  Search first (`gh issue list --label lesson --state all --search "<words>"`): one lesson per mistake.
- **Fix it mechanically first:** a test, a gate, an art part-check, a probe of a tool against the game. A prose rule
  only when nothing mechanical works, in the narrowest instruction file (`log-intervention`). The lesson closes with
  the PR that adds the check (`Closes #<lesson>`; from the art repo `Closes xperiaroco2/prime-game#<lesson>`); one
  already fixed is closed with that PR's link.
- **Into work:** a lesson is not a card. The director puts each new lesson on the engineer's list as a proposed card,
  its check as the recommendation; a repeat goes first at the next sit-down.
- **Weekly review:** the night audit's `lessons` lens on Sunday (§15) traces the week's outcomes (fix PRs, reverts,
  his corrections, reopened issues) back to the decisions behind them, files new lessons through the skeptic, and
  files a **repeat** (labels `lesson` and `repeat`) when a closed lesson's class comes back: its check failed. Open
  lessons older than 14 days go in its summary.

## 8. Permissions, guards and hooks

The client-side settings and tool hooks below configure Claude Code. Git hooks and runner gates still run at
Git and runner entry points. In Codex check the active session's permissions and run the applicable checks
explicitly. Keep machine settings and tracked client guard rules intact.

([ADR](decisions/2026-09-28-permissions-and-thin-guard.md))

### 8.1 Permission rules
`.claude/settings.json`, strict JSON; every `Bash(...)` rule has a `PowerShell(...)` twin; deny beats ask beats
allow, and deny and ask apply in every mode, bypass included. **The goal: an agent can work alone overnight**
([ADR](decisions/2026-09-28-unattended-work-permissions.md)); the test for a new ask or deny rule is that question,
replayed: `tools\run.cmd permissions --before origin/main` (also `--since`, `--mode`, `--list`, `--observed`) runs
this project's transcripts through the rules and the guard of both trees.
- **Allow:** the runner; routine git (`fetch`, `add`, `commit`, `log`, `switch`, `branch`, `push [-u] origin
  <branch>`); `gh` issues, PRs, runs, labels, the project, `api` GET and POST; reads of other repositories; WebFetch to
  the docs sites.
- **Ask:** edits to `.claude/settings*.json` (the agent's own permissions) and `addons/` (dependencies); `gh api`
  PUT/PATCH/DELETE; deleting issues, labels, projects; `gh pr review`; `gh workflow run|enable|disable`; releases,
  secrets, variables, repo settings. Git that discards work or rewrites history, and recursive deletes, are judged by
  the guard by where they act (§8.2).
- **Deny:** force pushes; any push to `main` (a bare `git push`, `git push [-u] origin` with no branch, any push naming
  `HEAD`: always push an explicit branch); `--no-verify`, remote deletes, `--prune`, `--mirror`, `--all`; `git config`
  on `hooksPath` or `--unset`, `--upload-pack`, `--output`; `gh pr merge` and `mcp__ccd_pr__set_auto_merge`; `gh repo delete`; token-printing `gh auth`. A deny
  matches reads too: read the hooks path with `git rev-parse --git-path hooks`, the merge help with `gh help pr
  merge`; each `git push` deny has `git -C * push` and `git -c * push` twins, so a commit message containing `push` goes in a
  file (`-F`).
- Godot, Python and gdtoolkit run without a prompt only through the runner. `GH_PROMPT_DISABLED=1` is set.

### 8.2 The thin guard
A PreToolUse hook on `Bash|PowerShell` (`.claude/hooks/run-hook.sh` → `run hook guard`, logic in
`tools/runner/guard.py` and `hooks.py`, tested by `selftest`; [ADR](decisions/2026-09-29-claude-code-hooks-in-git-bash.md)).
Fail-closed: no Python, a crash or an odd exit code blocks the call. No network calls; about 0.2 s a command. It
asks before three kinds of shell command, judged by their **targets**, where a text rule would stop routine work:
- commands that lose work outside the session's own worktree and task branch (§8.2.1, §8.2.3 to §8.2.6);
- `gh` commands that may write to another owner's repository (§8.2.7);
- shell writes to the ask-protected paths (`.claude/settings*.json`, `addons/`, in any checkout): redirects,
  `Copy-Item`/`Move-Item`/`Set-Content`, `cp`/`mv`/`rm`, `sed -i`, interpreters' inline code, pipelines and loops
  over them. Test "what happens without an addon" in a scratch clone, never by moving `addons/` in a worktree.

The prompt appears in every mode. 👤 Answer it with a one-time Yes or No: "don't ask again" silences the guard for the
session.

#### 8.2.1 The session's own worktree and task branch are free
The own worktree is the `.claude/worktrees/<n>` the session's working directory is in (or the first one a command of
a main-started session enters with `cd`, `Set-Location` or `git -C`, unless another live session works there). On its
task branch `<area>/<n>-<slug>` and that branch's helpers (`<task branch>-x`, `/x`, `.x`, `_x`) every git operation and
every delete runs without a prompt: reset, checkout, restore, clean, rebase (interactive too), branch deletes, `git
worktree remove` inside it. `.git`, `.claude` and globs that may name them stay outside. The main checkout is never
owned; another worktree, another branch or a detached `main` asks.

#### 8.2.2 A session's shell stays where its work is
The hook judges by the session's working directory. A main-started session enters a worktree per command (`(cd <wt>
&& ...)`, `git -C <wt>`, `Push-Location`/`Pop-Location`), never by leaving its shell there.

#### 8.2.3 Recursive deletes
(`rm -r`, `Remove-Item -Recurse`, `rmdir /s`, `rd /s`, `del /s`, an unfiltered `find -delete`, `shutil.rmtree`,
`[IO.Directory]::Delete(x, $true)`, inside `bash -c`, pipelines, `xargs` and loops too.) They ask when a target is the
project or inside it (not inside the own worktree; the worktree folder itself asks), above it, a drive root, `/`, or
the home or temp folder itself. A target it cannot resolve asks when its text names the project. Free: `tools/out/`,
`.godot/`, `__pycache__/`, `tests/scratch/`, the scratchpad, `$TEMP/x`, `/tmp/x`, `~/x`; filtered deletes; a glob in
the temp folder unless it may match a scratchpad root or a worktree. Neither shell keeps variables between calls, so
an unassigned bash variable counts as empty (`rm -rf "$X"/*` asks).

#### 8.2.4 `tests/scratch/`
For temporary files that must be under `res://` (a probe test). Gitignored, not gdignored: `test tests/scratch/<f>`
runs it, while full `check`, `test` and `lint` leave it out. No `class_name` there and no uid copied from a project
file (Godot gives a uid to whichever file it scans last). Never a link or junction: PowerShell 5.1 `Remove-Item
-Recurse` on a junction deletes what it points to.

#### 8.2.5 `git reset`
Asks with `--hard`, `--merge` or `--keep`, or when it moves the branch, anywhere but the own worktree. Unstaging
passes (`git reset`, `git reset -- <paths>`, `git reset HEAD -- <paths>`).

#### 8.2.6 Other git that discards work or rewrites history
`checkout` of paths or `-f`, `switch -f`, `restore` (not `--staged` alone), `clean` (not `-n`), `rebase`, `worktree
remove|move`, `update-ref HEAD` pass in the own worktree on its task branch and in a repository outside the project;
they ask in the main checkout, in another worktree, for a pathspec reaching another checkout, and after the same
command switched away from the task branch. Branches and the stash are shared, so they are judged by name: branch
deletes and forced moves pass only for the task branch and its helpers. Agents use no stash (root `AGENTS.md`, Shell).
An interactive rebase passes like any other; agents still write `GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash
origin/<base>`, and reword through an `amend!` commit (`git commit --allow-empty -F <file>`), so no editor opens.
Always ask: `rebase --update-refs`, `rebase -x|--exec`, `update-ref --stdin`, `git -c core.hooksPath=...`.

#### 8.2.7 `gh` aimed at another repository
Asks unless it only reads (`view`, `list`, `diff`, `checks`, `status`, `search`, `gh api` GET/HEAD). The repository
comes from `-R|--repo`, `GH_REPO`, a github.com URL, `gh repo <sub> x/y` or a `gh api repos/x/y/...` endpoint. A
repository of gh's own account (`xperiaroco2/*`, read from gh's `hosts.yml`) passes like this one, except the
commands a deny or ask rule names (`pr merge|review`, repo, release, secret and workflow changes:
`guard.GH_OWNER_KEPT`) and `gh api` writes to merge, secret, key, release or transfer endpoints.

#### 8.2.8 Targets and the prompt
Each target is resolved against the working directory, `cd` and the variables the same command assigns. Content is
not a target (`Add-Content .gitignore "addons/"` stays silent). Out of scope: scripts it would have to run, globs that
match only by expansion, `git apply`, `awk -i`, `ed`. It does not check ownership or the editor.

#### 8.2.9 Replays
Every guard or permission change is replayed before it lands (`tools\run.cmd permissions --since <date>`, both
trees); no change may make a silent call ask. The known false ask: a heredoc whose text holds a delete.

#### 8.2.10 Unattended `acceptEdits` sessions
In a session the desktop app started unattended (`CLAUDE_CODE_SESSION_ATTENDED` 0/false, or the desktop entrypoint
without it) in `acceptEdits`, the hook answers `allow` for a shell call it finds nothing to ask for, so it runs as in
bypass. Deny and ask rules, the guard's asks and Claude Code's own protected paths (`.claude/` outside worktrees,
`.git`) still hold; no hook can allow an Edit under `.claude/`.

#### 8.2.11 The "nobody is watching" sign
A permission card has no timeout and holds a session's notifications until clicked. Before working unattended, a
session sets `tools\run.cmd unattended --until 07:30` (or `--hours N`, at most 16 h; `--off`, `--status`): for that
session id every guard `ask` becomes a `deny` with "unattended: put this command in the For-you block". The agent gets
an error and goes on; the command goes to the engineer's list. Fail-closed: another session, an expired or unreadable
sign changes nothing.

### 8.3 Pre-push hook and publishing
`.claude/githooks/pre-push` (`doctor` sets `core.hooksPath`) blocks pushes to `main`, deletions and force pushes,
except the current task branch `<area>/<n>-*` pushed by `tools\run.cmd publish`, whose `--force-with-lease` push
carries `PRIME_GAME_PUBLISH=force-with-lease` ([ADR](decisions/2026-09-28-force-with-lease-on-task-branches.md)). A
merge into `main` is GitHub's merge commit through the gate (§10), never a push.
- `publish`: `git fetch --prune origin`, rebase on `--base`, else the open PR's base, else the parent `start --base`
  recorded, else `main`; `verify` (`--changed` in an agent's shell) unless `wait --verified` finds an identical tree
  verified green under 2 hours ago; the lease push. It stops before touching anything when the remote branch has a
  commit the local one never had. A conflict aborts the rebase; a red verify pushes nothing. A branch that already
  holds its base's tip is not rebased. A stacked child replays only its own commits; once its parent is merged
  (`main` holds the parent's last known tip) it moves to `main` and drops the record, else it stops and asks
  (`publish --base main` is the word that the parent is merged).
- **Art tests (#1809).** A branch that changes a file under `LFS_INCLUDE` of `nightly.yml`'s `lfs` job, or one of its
  `LFS_SUITES`, or the lists themselves, also runs those suites here on the real LFS content (about 75 s); a pointer
  file (`git lfs pull`), a missing or untracked file or a red suite pushes nothing. The green result goes on the pushed
  head as the commit status `lfs-suites`, which the merge gate asks for (§10). Other branches run nothing more. The
  lists live only in `nightly.yml`; the code is `tools/runner/lfs_suites.py`. `publish --art-tests` does only this
  part for a pushed head that `publish` does not push (a release branch's). A red run on a head already pushed is
  recorded too, over its earlier green.
- `core.hooksPath` switches off Git LFS's own hooks, so the hook runs `git lfs pre-push` itself; use `git lfs install
  --skip-repo`, never `git lfs update --force`.

### 8.4 `.gd` post-edit hook
PostToolUse on `Edit|Write` of a project `*.gd` (not `addons/`, `tools/out/`, `.godot/`, `.claude/`): gdformat and
gdlint, LF line ends, then an engine load of that file (`tools/check/check_project.gd`), importing once when a new
`class_name` is missing; all within 120 s. Problems → exit 2 with `file:line: message`; a reformat or warnings come
back as context ("Read it again before the next Edit"). A shell write to a `.gd` skips it; `lint` covers that.
Autoloads must be side-effect-free under `--check-mode`.

### 8.5 Server side 👤
`main` has rulesets without bypass: no deletions or non-fast-forward pushes; a PR (0 approvals) with the required
checks `verify` and `runner on the minimum Python` (`python-min`). Classic branch protection adds nothing beyond them.
A ruleset change is the engineer's step in the settings. "Automatically delete head branches" is on: a merged PR's
branch is deleted and GitHub retargets its stacked children to `main` (if one still shows the old parent, `gh pr
edit <n> --base <its base>`).

## 9. Ownership

- **The engineer** is the only human and owns everything (`.github/CODEOWNERS`): the project lead and the game
  designer. Game design, narrative, taste and the pillars are his alone.
- **The content area** (`content/ levels/ docs/GDD.md docs/design/`) changes only on his word: the card, an issue,
  his comment or his chat. Without it, stop and ask. Never invent content (names, numbers, rules): options with a
  recommendation go to him. Into `main`, such a PR carries "Approved by the engineer: <GitHub link>" (§10).
- A scene another open PR changes is never edited (`gh pr list --state open --json number,files`).

## 10. GitHub coordination

- **Repo:** public, GitHub Free ([ADR](decisions/2026-09-28-public-repo-on-github-free.md)).
- **Merging: `tools\run.cmd merge <pr> --base main [--dry-run]`**, run by the director from `<main>` on the
  engineer's word (`gh pr merge` stays denied). The gate prints every refusal: not open into `main`, a draft, not
  authored by and run as the engineer's account; CI not green on the head; `mergeable` CONFLICTING; `origin/<head>`
  not the PR's head; `main` not in the head (unless no path it changes overlaps `main`'s changes and GitHub says
  MERGEABLE); the content area or an ADR added, changed or deleted without "Approved by the engineer: <GitHub link>";
  `.claude/settings*.json`, `.claude/githooks/` or the guard (always his to merge); an item under "Needs the engineer"
  without "Answered: <GitHub link>" (a sentence of a list item that wraps before "Needs the engineer." is prose, #1808); art or a
  suite of the nightly `lfs` job changed without a green `lfs-suites` status by the engineer's account on the head, or
  behind a `main` that changed such files too (run `publish`, §8.3). Markers inside HTML comments do not count. It re-reads `origin/main`, merges with
  a merge commit pinned to the checked head, and prints the commit. If `main` breaks after a merge: a revert PR
  (`git revert -m 1 <merge>` on a task branch) through the same gate. `merge-check [<pr>...]` lists textual conflicts
  and symbol overlaps between open PRs; `--trial` merges them in a scratch worktree and verifies.
- **Art PRs: `tools\run.cmd merge <pr> --repo art --base main [--dry-run]`** merges a PR of
  `xperiaroco2/prime-game-art` the same way (#1775), read from GitHub alone, with a merge commit pinned to the checked
  head. Its gate: open into `main`, not a draft, the engineer's account; the checks the art repo's active workflows,
  branch protection and rulesets ask for, read live (it has none today: the verdict says so, and the PR's own
  `verify` tail is the lane's claim; once any workflow is active, a head with no checks is refused, so a scheduled-only
  workflow there blocks every art PR); `mergeable` CONFLICTING; behind `main` only with no overlapping path and
  MERGEABLE; `.claude/settings*.json`, `.claude/githooks/`, `tools/githooks/` (always his); "Needs the engineer" as
  above; a file list GitHub cut short; no passing likeness verdict for its head among its comments (#1799: the art
  repo's `likeness record --comment pr:<n>`, its `docs/likeness.md`) unless its body says `Likeness: not a
  player-facing piece (<why>)` with a real reason and no verdict was ever posted on it (the exemption shows as a gate
  note). The engineer can take a failed score in writing (#1815): a comment on the art PR with the line `Likeness
  exception: <score> of 10 at <the full head commit>` as a paragraph of its own (plain text, no code block or HTML),
  posted after the verdict and never edited, and in the PR's body the line
  `Likeness exception by the engineer: <that comment's link>`. It excuses only that head's newest verdict, a real `fail`
  with its critics and decoys in range; a new commit or verdict ends it, anything unclear refuses, and `Approved by the
  engineer:` does not count. **Only the director records one**, quoting the engineer's words in that comment; a card
  session never does, because the gate sees only the account, which sessions share with him. The director then takes
  the PR out of draft (the art repo's `likeness check` still says fail). Log:
  `tools/out/logs/merge-art-<pr>-output.log`. A stacked art PR merges after its parent, once GitHub retargets it to `main` (the art repo deletes a merged head branch).
- **Board:** [Project 1](https://github.com/users/xperiaroco2/projects/1) "prime-game", Backlog → Ready → In
  progress → In review → Done; its built-in workflows set Backlog on add and Done on close or merge. Agents set only
  In progress and In review: `tools\run.cmd board move <issue> in-progress|in-review`.
- **Issue templates:** `card`, `mechanic`, `bug`, `lesson` (§7.4) in `.github/ISSUE_TEMPLATE/`, plus
  `.github/pull_request_template.md`. Agents build bodies from them and pass `--label` explicitly.
- **Labels:** one area label per folder (`area:core`, `area:server`, `area:net`, `area:client`, `area:voice`,
  `area:content`, `area:level`, `area:tooling`), plus `blocked`, `bug`, `lesson` and `repeat` (§7.4). Releases are
  GitHub milestones.
- **ADRs:** `docs/decisions/YYYY-MM-DD-<slug>.md` (dates, never sequence numbers): status, date, deciders, context,
  decision, alternatives, consequences. Kept only while the decision is live; a superseded one is deleted (git keeps
  it) and its successor says so.
- **Credits:** one file per asset or pack, `docs/credits/<slug>.md` ([ADR](decisions/2026-09-28-one-file-per-entry-logs.md),
  [example](credits/gdunit4.md)): `# <name>`, then `- **Files:**` (repo-relative globs in backticks), `- **Author:**`,
  `- **Source:**`, `- **License:**`; an LFS asset adds `- **AI generated:**` and `- **Public repo OK:**` (true/false;
  `check` refuses false); a file still to come adds `- **Pending:** <what lands>`. `tools\run.cmd credits` writes
  `CREDITS.md`; nobody edits it by hand. `check` fails an LFS file outside `addons/` with no entry, an entry's glob
  that matches nothing, and a stale `CREDITS.md`.
- **LFS in CI:** CI checks out without LFS content; `check` imports a stand-in for each pointer file. A build runs
  `check --lfs-content`, which fails on any pointer ([ADR](decisions/2026-09-29-git-lfs-for-binary-assets.md)).

## 11. Godot specifics

### 11.1 Stack ([ADR](decisions/2026-09-29-technical-stack-from-the-brief.md))
Godot 4.7.2 standard build (not .NET), typed GDScript, GdUnit4, gdtoolkit, ENet behind a transport abstraction, Opus
voice. Native Windows, never WSL: agents run the `*_console.exe`. Binary assets through Git LFS; `addons/` outside it.

### 11.2 Editor convention ([ADR](decisions/2026-09-28-godot-editor-save-first-convention.md))
Nobody edits by hand while an agent works. Before asking the agent anything with the editor open: Scene → **Save All
Scenes** (Ctrl+Shift+Alt+S, «Зберегти всі сцени»). When Godot asks about files changed on disk: **Reload from disk**
(«Джерело отримання»), never «Ігнорувати зовнішні зміни». The agent reminds; nothing blocks.

### 11.3 `.tscn` / `.tres` ([ADR](decisions/2026-09-29-hand-written-scenes-then-normalize.md))
Hand-write readable text; never copy a uid or a `.uid` sidecar. `tools\run.cmd normalize <files>` re-saves in headless
editor context (header uid, node `unique_id`s); a second run is byte-identical. Godot silently drops an unknown
property, one at its default and anything after a parse error: `normalize` compares keys and fails on a loss, and
`check` fails on a `content/**/*.tres` key its class lacks, on UID problems, on files `--import` left modified, and on
an `ext_resource` uid naming another file than its `path=`. Godot 4.7.2 sometimes crashes at exit (0xC0000005) after
a clean `check` summary: `check` passes it with a `GODOT CRASHED AT EXIT` warning; a crash before the summary stays
red.

### 11.4 `shot <scene>`
A real window off every screen (never headless: Godot then never draws), started 1×1 and moved to -30000,-30000 by
`tools/offscreen/offscreen.gd` `place()`; the run fails if its `OFFSCREEN` line is missing or the window meets a
screen. A 60 s watchdog; the PNG in `tools/out/shots/`. A scene with no camera gets one that frames its geometry, and a
light if it has none. Desktop only; `gh` cannot upload images, so the engineer drags the PNG into the PR.
- **Focus** (`tools/runner/focus.py`): the windows start without activation, set `WINDOW_FLAG_NO_FOCUS`, hold
  `LockSetForegroundWindow` and hand the foreground back if a window of the run takes it.
- **Gaming mode:** `tools\run.cmd gaming --on|--off|--status` (a file in `%LOCALAPPDATA%\prime-game\`, shared by every
  checkout). While on, `shot`, `playcheck`, windowed `run`, `host` and `join` refuse with exit 3: list the window run
  for later and go on; never wait for it. Headless commands run as usual.

### 11.5 `run <scene.tscn | script.gd>`
Runs a scene, or a `-s` script extending `SceneTree`; arguments after `--` reach `OS.get_cmdline_user_args()`.
`--headless` (`GODOT_BIN`; an agent's own checks always), a window (`GODOT_GUI_BIN`), `--offscreen` (as `shot`).
`--seconds N` (default 60) kills the tree; `--instances N` (≤ 8) starts copies with `PRIME_INSTANCE=<i>` and logs in
`tools/out/logs/run/`; `--audio dummy|default`. Fails on a non-zero exit, a timeout or an `ERROR:`/`SCRIPT ERROR:` line,
so a scene that never calls `quit()` fails at `--seconds`.

### 11.6 The import before a launch
`host`, `join`, `run`, `bots`, `perf`, `playcheck`, `shot` and `verify`'s `game` step import the project first when a
file Godot sees changed since the runner's last import (`.godot/runner_import.stamp`): only an import rebuilds the
class cache. No `check` is needed after a switch or a pull. A file dated in the future makes every launch import, with
a `warn` naming it: `touch` it.

### 11.7 `mutants <spec.json> [--seconds N]`
Shows that a change's tests fail when its code is wrong: each mutant names a tracked `file` under `core/ server/ net/
client/ voice/`, the `line` where `original` starts, its `replacement` and the `tests` that should catch it (`mutants
--help`; no `class_name` or `extends` line). It runs HEAD in a scratch worktree `tools/out/mutants/tree-<checkout>`,
so the task's tree is never written: a baseline run, then each mutant `killed`, `survived` (a finding) or `error`;
the table in `tools/out/mutants/<spec>.md`. One run per checkout. Exit 0 completed, 1 could not run, 2 the scratch
tree could not be removed (tell the engineer). Runs take minutes: background and `wait` (§11.17).

### 11.8 `host` and `join`
`host [--port P] [--clients N] [--local] [--seconds S]`, `join <address> [--port P]`: the game over ENet (port 24600,
a placeholder); `PRIME_INSTANCE` gives each window its own settings file. Lines are echoed live as `[host]`, `[client
2]`, `[join]` and kept in `tools/out/logs/session/`. They stop cleanly on Ctrl+C, `--seconds` or every window closed;
a killed runner leaves no process holding the port.

#### 11.8.1 Windows (a human's default)
Each process is `client/app/game.tscn` with `--host [--local]` or `--join=<address>`, straight to the lobby, tiled
over the primary screen. A window never welcomed into a lobby fails the run.

#### 11.8.2 `--headless`
`tools/run/headless_session.gd`: `session:` lines with the roster, the phase and the counters; a refused join says
why (`wrong_version`, `wrong_content`, `joins_closed`, `full`).

#### 11.8.3 An agent's shell (`CLAUDECODE` is set)
Headless by default, so no window opens on the engineer's screen; agents never pass `--windows`. Windows for him: the
command goes to him to run, starting with `cd`. An agent's own check: `host --clients 2 --local --seconds S`.

### 11.9 `bots [scenario ...]`
Plays the bot scenarios of `content/scenarios/` and `tests/fixtures/scenarios/` through `HostSession` and one
`ClientSession` per bot on a simulated clock, and asserts the information-leak test (ARCHITECTURE §5, §4.6) for
every bot, a lurker and a refused bot. `--instances N` plays one scenario over ENet, a process per bot. A failure
prints its seed and writes the replayable command log to `tools/out/bots/<scenario>/`. `bots --chaos [--seed N]
[--runs K] [--long] [--enet]` runs the hostile and malformed peers (ARCHITECTURE §4.6.5); a failure prints `CHAOS
seed <n>: FAILED` and each broken rule.

### 11.10 `perf [--bots N] [--seconds S] [--enet] [--baseline FILE]`
The host's cost with 10 bots (`tests/harness/perf/`): host step and stage times (p50/p95/max), events and snapshot
bytes per peer, frame bytes up and down, memory, against the wire budgets; `tools/out/perf/<date>.json` and
`summary.md`, compared with the baseline and flagging moves over 20%. Not in `verify`: the nightly `perf` job runs it.
The pinned Godot is a debug build: compare runs with each other.

### 11.11 `wave --stalled | --in-flight`
Read-only views of the other sessions' transcripts (the checkouts and their worktrees, last 24 hours).
`--stalled [--minutes M]` flags a live session whose finished work or notification has waited unread, and quotes the
guard's reason when it waits on a permission card (exit 3 when it flags one). `--in-flight` lists sessions with
background work still running (agents, background commands). The rest of `wave` and `metrics` (§11.12) belong to the
retired workflows.

### 11.12 `metrics`
Time, tokens and API list $ from the transcripts; built for the retired workflows. `metrics --help` has its tables.

### 11.13 `playcheck [scenario ...]`
The real game in off-screen windows running scripted steps, with screenshots at named steps. A scenario,
`tools/playcheck/scenarios/<name>.txt` (grammar: `tools/runner/playcheck.py`), names its players: window 1 hosts, up
to two more join, the rest are bots (`bots <file.tres>`); `mode <file.tres>` sets the game mode. Each window runs its
own steps (`wait phase|screen|life|text|shown|...`, `press`, `hold`/`release`, `button <text>`, `aim item|player`,
`frames N`, `seconds S`, `shot <name>`), reading only its own client, never the host or `core/` (invariant 2). Assert a
short stable part of a text (`has`/`lacks`), never a whole sentence. PNGs in `tools/out/playcheck/<scenario>/`; a
failed wait saves `failed-window-<n>.png`. Under a full-PC load it can fail without a bug: run it again when the load
ends. Desktop only; never on CI.

### 11.14 Warnings
`untyped_declaration`, `unsafe_method_access`, `unsafe_property_access`, `unsafe_call_argument` are errors; the rest
warn through `check`; `inferred_declaration` is off.

### 11.15 Runner ([ADR](decisions/2026-09-29-python-task-runner.md))
`tools/run.py` behind `tools\run.cmd` and `tools/run.sh`; pins and pass/fail rules:
[ADR](decisions/2026-09-28-toolchain-pins.md). `bash` on PATH is the WSL launcher; `doctor` finds Git Bash through
git's install folder. Logs in `tools/out/logs/`, GdUnit reports in `tools/out/gdunit/`. Commands run in loops are quiet
(`--verbose` prints all): a summary when green, a capped excerpt with the exit code and the log path when red; `lint`,
`check`, `merge-check`, `merge` and `verify` keep their whole output in `tools/out/logs/<command>-output.log` (the
previous verify as `verify-output.prev.log`).

### 11.16 CI and `verify`
- **Plain `verify`:** `doctor --quick`, `lint` and `check` at once, then the clean-tree check; no tests
  ([ADR](decisions/2026-10-09-tests-on-ci-local-lint-and-check.md)). `--changed` lints only the GDScript changed
  against the base (agents pass it; `publish` adds it in an agent's shell); `verify --full` refuses it. `--fail-fast`
  only in an inner loop, never for the run that gates.
- **`verify --full`** (CI's run; locally only when needed): `doctor --quick`, then three lanes at once: Python
  (`lint`, `signal`, `selftest`), Godot (`check`, `test`, the network runs `enet`, `freeze`, `stall` and their WebRTC
  twins, `bots`, `bots-enet`, `bots-webrtc`, `chaos`, `chaos-webrtc`, `game`), and `selftest-godot`. The details:
  the docstrings of `tools/runner/verify.py`, `slots.py`, `load.py`, `suspend.py` and `verify --help`.
- **CI** (`.github/workflows/ci.yml`) runs `verify --full` on ubuntu-24.04 in parallel parts (`verify.PARTS`; `test`
  in two halves, the network runs in two); the job `verify` is green only when every part was; `python-min` runs the
  runner's tests on the minimum Python. Both are required (§8.5). A job `changes` skips the Godot parts for a
  design-only PR. CI runs on every PR and on pushes to `main`. It removes the Windows-only TwoVoIP extension and keeps
  webrtc-native. A problem seen only on Linux is low priority: the game targets Windows.
- **Verify slots:** on a PC `verify --full` and `load` take one of 2 machine-wide slots, waiting at most 600 s
  (then `OVER THE LIMIT`); `slots --status` shows holders. A machine that slept stops a run (`the machine slept`):
  run it again. A process Windows could not start (0xC0000142) is restarted once with a `NOT STARTED` warning.
- **History:** each run appends to `tools/out/logs/verify-history.jsonl`, which `wait --verified` and `publish` read.

### 11.17 Bounded waits: `wait <log> [--max S]` and `wait --verified`
`verify`, `publish`, `mutants` and long `metrics` run in the background (a slot wait alone can reach 600 s, where a
foreground call is killed), each with a new log in the scratchpad, from the Bash tool:
`cd <worktree> && tools/run.sh verify > <log> 2>&1; echo "exit=$?" >> <log>` with `run_in_background`; then
`tools/run.sh wait <log>` (tool timeout 300000). `wait` polls for at most S seconds (default and maximum 180); the job
is done only when the log's last complete line is `exit=<n>`: it prints the summary and exits n. Else `wait: still
running ...` and 124: call `wait` again, never start the job again. No log after 10 s: exit 2. A subagent blocks no
call over 180 s (its prompt cache lives 5 minutes). A foreground `sleep N` before another command and `Start-Sleep`
are refused by Claude Code: use `wait`, `run_in_background` or Monitor. CI: `timeout 180 gh pr checks <pr> --watch
--interval 30; echo rc=$?`, repeated while rc is 124 or 8. `wait --verified` exits 0 when the newest verify record
passed at HEAD on a clean, identical tree under 2 hours ago.

### 11.18 An own `user://` per worktree
Before Godot starts in a linked worktree, the runner writes a gitignored `override.cfg` giving it
`user://` = `app_userdata/PrimeGame-<folder>-<6 hex>`, so worktrees never share GdUnit4 files. The main checkout keeps
the default `PrimeGame` folder. `worktree-done` deletes the removed worktree's folder. Saving project settings in a
worktree's editor copies the two keys into `project.godot`: `check` fails; delete those lines.

### 11.19 `test` in shards
`test` with no paths runs the suites in K GdUnit4 processes (half the logical CPUs, at most 4; `--shards K` or
`PRIME_TEST_SHARDS`), balanced by the last per-suite times (`tools/out/logs/gdunit-times.json`), each with its own
`user://`; the merged `results.xml` is counted against a one-process scan, so every suite ran exactly once. A
shard's watchdog is 1.5x its seconds by each suite's slowest of the last 10 runs, at least 600 s and at most
`gdunit.SHARD_TIMEOUT_CAP`; on CI the cap itself (#1804: a fast run must not lower it under a slow runner's honest
shard, and CI saves the times only after a green job, so its file may hold no slow run). `test <paths>` is one
process unless `--shards`. `PRIME_TEST_HALF=1|2` makes `test --repeat` run one half (the nightly split).

### 11.20 The frame-bound suites at fixed fps
`test` with no paths (so `verify` and CI) runs `gdunit.FIXED_FPS_SUITES` with `--fixed-fps 60` (game time per frame,
as fast as the CPU allows) and the rest real-time; `--real-time` runs all real-time; `test <paths> --fixed-fps` opts
in. Fixed fps hides load bugs where a frame runs several physics steps: the nightly real-time `test --repeat 3` covers
that class.

### 11.21 The real app-data folder stays clean
Runner tests that start Godot run in a class marked `@starts_godot`, which points `APPDATA` (Linux `XDG_DATA_HOME`)
at a temporary folder; `selftest` fails a test that wrote to the stand-in. Scratch worktrees (`merge`, `merge-check
--trial`, `mutants`) delete the `user://` folders their Godot runs made.

### 11.22 No Godot MCP server
Not needed: the bots and `playcheck` cover it ([ADR](decisions/2026-09-29-no-godot-mcp-before-m4.md)). API facts come
from `check`, the API dump `doctor` writes to `tools/out/godot-api/4.7.2/`, and `docs.godotengine.org/en/4.7/`.

### 11.23 `inbox [--since T] [--repo OWNER/NAME ...]`
The director's GitHub digest, read-only (default: the last 72 hours of the game repo and its siblings): open PRs'
"Needs the engineer" items without "Answered:", the gate's exceptions of each ready PR into `main`, and the "For you:"
blocks of each thread's latest comment. A source that fails prints "Unavailable: <error>" and exits 1.

### 11.24 Exported builds: `export [--version V] [--rev R]`
The friends' Windows x86_64 builds from `export_presets.cfg` (`Windows Release`, `Windows Debug`), Linux only (CI):
pinned export templates, a clean `git archive` tree imported once, the license notices (`CREDITS.md`, the shipped
addons' `LICENSE*` and `docs/credits/licenses/<folder>/`) under `licenses/` beside the `.exe`, zipped into
`tools/out/export/`, with checks (the release `.exe` byte for byte, the release libraries, exactly `export.NOTICES`,
no console wrapper) and the content-hash probe `tools/export/export_probe.gd`. The two zips of one run play together;
another run's do not. `.github/workflows/release.yml` runs it on a pushed `v*` tag and attaches the release zip to the
GitHub Release: the engineer tags a merged commit (`git tag v0.8.0 <commit>; git push origin v0.8.0`). Never turn on
`application/modify_resources` or `binary_format/embed_pck`. A new addon with a `LICENSE*` goes into
`export.SHIPPED_ADDONS` or `UNSHIPPED_ADDONS`; `test_export.py` fails until it does.

### 11.25 `sfx-check <files or folders> [--page] [--category C] [--out DIR]`
The gate a sound passes before it enters the game (`tools/runner/sfx.py`, standard library only). Each category's
limits (sample rates, peak, silence, leading silence, DC offset, RMS band, duration, file globs) are data in
`tools/sfx/categories.json`. A WAV fails by rule (`format`, `pcm16`, `mono`, `sample-rate`, `category`, `duration`,
`peak`, `rms`, `leading-silence`, `dc-offset`); an OGG is header-checked only (mono or stereo). The report goes to
`tools/out/sfx/<set>.json`; `--page` writes a self-contained HTML page to listen, approve or reject and export
`sfx-verdicts.json`.

### 11.26 `ui-sync [tag] [--check] [--force] [--source S]`
Pins `prime-game-ui`'s pack (`dist/pack/` at a tag `ui-<semver>`) for the generated theme (ARCHITECTURE §4.7.25):
checked in memory (format, schema, version, each asset's sha256) before anything is written, then byte for byte into
`client/ui/theme/pack/` under a `.gdignore`, with `client/ui/theme/pack.lock.json`; the pack's assets also land in
`assets/ui/toy_pack/` (ARCHITECTURE §4.7.34). `--check` (and a runner test) verifies the pinned copy offline. Then
`tools\run.cmd run tools/theme/build_theme.gd --headless` regenerates the themes.

### 11.27 `ui-copy <tag> [--from DIR]`
`prime-game-ui`'s copy deck `copy/strings.csv` at a tag `ui-<x.y.z>` becomes `client/i18n/strings.csv` byte for byte,
with `client/i18n/strings.lock.json`. It refuses another tag form, a non-UTF-8 deck, CR line ends, a BOM or another
header than `keys,en,uk,?plural,?context`. Commit the deck, the lock and a changed `strings.csv.import`
(ARCHITECTURE §4.7.26).

## 15. Night jobs

Deterministic jobs on GitHub's free runners, and one Claude audit lens on the engineer's PC.

| What | Where and when | Report |
|---|---|---|
| `nightly.yml` `flaky`: `test --repeat 3`, one job per half of the suites | GitHub Actions, 01:17 UTC, per ref: `main` and the newest `release/*` if any; or by hand (`gh workflow run nightly.yml`, `-f ref=<ref>`) | Summary page, artifact `nightly-flaky-half<n>-<ref>`; a failure comments on the "Night jobs" issue |
| `perf` against the same ref's last good night | Same | Artifact `nightly-perf-<ref>`; moves are listed, never a failure |
| `chaos`: `bots --chaos --long --runs 10`, then `--enet` | Same | Artifact `nightly-chaos-<ref>`; a failure comments |
| `lfs`: pulls the LFS art the art suites load, runs those suites (`publish` runs them too for a branch that changes them, §8.3) | Same | Artifact `nightly-lfs-<ref>`; a failure comments |
| `windows`: `selftest --group python` on Windows PowerShell 5.1 | Same, `windows-latest` | Artifact `nightly-windows-<ref>`; a failure comments |
| Skill `night-audit`: one lens by weekday (Sunday `lessons`, §7.4) | The Desktop scheduled task `night-audit`, 23:30 local, in a detached worktree at `origin/main` | Confirmed findings as issues (`Found by: night-audit <lens>`); a summary on "Night jobs" |

- `ci.yml` and `nightly.yml` share the setup action `.github/actions/setup-toolchain`, so a pin changes only in
  `tools/runner/pins.py`. `tools/runner/tests/test_github_workflows.py` checks triggers, permissions, the shared setup
  and the jobs; a new third-party action is the engineer's call.
- A scheduled workflow is disabled after 60 days without repo activity (Actions → Nightly → Enable workflow).
- **Reading them:** flaky tests are an issue to fix the test or the race (never skip or delete it without his
  approval); "failed in every run" is a regression: fix first. A perf jump that stays after a merge is worth an
  issue. A wrong night-audit issue is closed by the engineer (label `invalid`).
