# prime-game

A multiplayer social deduction game (first-person 3D, proximity voice) in Godot 4.7.2, statically typed GDScript.
The **engineer** is the only human: the project lead and the game designer. Agents write everything else. How we
work: `docs/AGENT_WORKFLOW.md` (its §7 is the flow: releases, epics, cards, the director); decisions: `docs/decisions/`.

## Hard rules
- The engineer writes zero code; he hand-makes only scene layout in the editor and imported third-party assets. You
  write the rest and verify it from the command line: claim it works only after running it (show command and
  result); else say so and tell him exactly what to check.
- Never weaken, skip or delete a test to make it pass without his explicit approval.
- Check an environment fact (repo, remote, branches, tools, versions, settings) live, read-only, before stating it;
  live state beats docs: fix the doc.
- Fast-moving tools (Godot 4.7, GdUnit4, Claude Code, GitHub Actions): not from memory. Godot: `check`,
  `tools/out/godot-api/4.7.2/`, `docs.godotengine.org/en/4.7/`; Godot 3 syntax is a bug.
- Hobby project: guard against accidents and lost work, not attackers; no privacy or security hardening unless asked.
  Never commit secrets.
- Moving state lives only in GitHub (cards, epics, PRs, the board); durable knowledge in `CLAUDE.md` files, `docs/`,
  ADRs; no Markdown status lists or planning files.
- The repo is English; chat follows the engineer's settings, never Russian. One logical change per commit,
  Conventional Commits.

## Architecture invariants (details: `docs/ARCHITECTURE.md`)
1. **Host-authoritative.** Clients send intents (`Use(facing)`, `CastVote(target)`), never state. The host
   validates every intent against the rules and emits events.
2. **Per-peer filtering.** Hidden information (roles, private events, votes before reveal, ability results) reaches
   only the peers entitled to it. The host's own client gets the same filtered view and never reads `core/` state.
3. **Pure core.** `core/` is rules as `RefCounted` classes with no Nodes, scenes, networking or audio. Deterministic:
   commands in, events out. Randomness only through an injected seeded RNG.
4. **Mechanics are data.** Roles, items, modes and win conditions are `Resource`s of rules (trigger → conditions →
   effects); task types are classes with settings. The parts are the **content API**, the engine–content contract.
5. **Explicit match state machine, phases per game mode.** Base: Lobby → Countdown → Loading → Pregame → Round →
   End → Lobby.
6. **Voice routing is game logic** in `core/` (who hears whom, and how). Spatialization happens on the listener.
7. **Movement:** client-side for the local player with host sanity checks; remote players are interpolated.
8. **Debug tools** (dev console, bots, forced roles) may show hidden info locally in debug builds only.
- The transport stays behind an abstraction (ENet now; Steam or WebRTC later).

## Commands
`tools\run.cmd <command>` (Git Bash, CI: `tools/run.sh`); `--help` says the rest. Docs by section, never whole:
`section <doc>`, then the § you need. Godot, Python, gdtoolkit only through the runner.
Commands: `agents-check` `board` `bots` (the information-leak test; `--chaos`: hostile peers) `check` `colliders` `credits` `ctx` `doctor` (first in every session) `export` `gaming` `host` `inbox` `join` `lint` `load` `merge` `merge-check` `merge-train` `metrics` `mutants` `normalize` `perf` `permissions` `pins` `playcheck` `publish` `run` `section` `selftest` `sfx-check` `shot` `signal` `slots` `start` `test` `ui-copy` `ui-sync` `unattended` `verify` `wait` `wave` `worktree-done`

## Shell
PowerShell 5.1 is primary (no `&&`/`||`: `A; if ($LASTEXITCODE -eq 0) { B }`); the Bash tool is Git Bash.
Messages and structured args go in scratchpad files (`-F`, `--body-file`); broken quoted args, `bash` or `python`
surprises, `\\` arriving as `\`, `.cmd` quirks: AGENT_WORKFLOW §2.2.
- File writes and `Remove-Item` go in separate commands (the delete guard misreads combined ones).
- Temporary files only in your scratchpad, or under `res://` in the gitignored `tests/scratch/`; no other temp folder.
- Push only your task branch and only with `publish` (it rebases, verifies, pushes with a lease), never `main`; no
  hand push, no hand force push (hook-blocked).
- No `git stash` (one for all worktrees): a WIP commit, later `git reset --soft HEAD~1`; a fix: `git commit
  --fixup=<sha>`, then `GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash origin/<base>`.
- verify, publish and mutants run in the background (`<cmd> > <log> 2>&1; echo "exit=$?" >> <log>`), polled with
  `wait <log>`, never rerun while running; subagents block no call over 180 s (AGENT_WORKFLOW §11.17).

## Ownership (`docs/AGENT_WORKFLOW.md` §9)
- The engineer owns everything (`.github/CODEOWNERS`).
- The content area (`content/ levels/ docs/GDD.md docs/design/`) changes only on his word (card, issue, comment,
  chat), else stop and ask; never invent content (names, numbers, rules).
- Never edit a scene in another open PR. Editor open: remind him to Save All Scenes first and Reload changed files; no
  hand edits meanwhile (AGENT_WORKFLOW §11.2).

## Routing
Code → `code-reviewer` (+ `netcode-security-reviewer`: `core/ server/ net/ voice/ tests/harness/ client/`, not `client/ui/`), `.gd/.tscn/.tres` → `godot-api-checker`, tests → `test-runner`; skills by description; a card: `start-task`, then the card path (AGENT_WORKFLOW §7.1); his director session: `director`.

## Definition of done (AGENT_WORKFLOW §4.2)
- **Done is good and fun, not "works":** no demo-quality piece ships; its defects are fixed before release, never
  moved to a later one; a player-facing piece goes references, concepts scored by a fresh critic, a blueprint, the
  build.
1. `verify` (lint and check) green, its tail pasted; CI (the full suite) green on the PR; red → stop and report
   (a design-only diff: §4.2).
2. Fresh-context review as routed above; fix findings or list them in the PR.
3. Docs updated if durable knowledge changed; credit entries if any.
4. `publish`, the PR (shots or a clip for anything visible), the handoff comment on the card.
5. Merges: only the director, on his word, through `merge <pr> --base main` (AGENT_WORKFLOW §10); a card session never
   merges. A child left on a merged parent: `gh pr edit <n> --base <its base>` (AGENT_WORKFLOW §8.5).

## Stop and ask before
- Adding a dependency or addon; changing an architecture boundary (each an ADR); the content area without his word.
- Anything destructive to git history or discarding work outside your own worktree and task branch (inside them git
  and deletes are free); anything costing money.
- Taste (art, visuals, game and level design, a release's goal, a go/no-go) is his, settled at a sit-down, never
  taken for him; it never blocks: keep the plainest placeholder and list it under "For you:" with a picture, options
  and a recommendation. A technical choice (code, engine, netcode, tooling, docs, process) is never asked: take the
  recommendation, list it in your report.
- Nothing new and visible (an effect, a prop, a look, a UI element, an animation) that the GDD, the card and his words
  do not name is built without his yes: build the rest, keep the plainest placeholder, list it as above. Details
  inside what he approved take the recommendation.
- A new permission ask or deny rule: first "can an agent work alone overnight?" (AGENT_WORKFLOW §8.1).

## Talking to the engineer
In a chat with him (the director, or a session he opens), read `docs/HUMAN_SESSIONS.md` before your first reply and
again after a compaction: dictation, a command for him to run, memory, the glossary.
