# PrimeGame

Aliens throw a party on Earth. Disguised humans eventually try to spoil it. The fun comes from what players
do together, proximity voice and recoverable mistakes. This is a first-person, player-hosted Godot 4.7.2 game
in typed GDScript. The engineer is the project lead and game designer. Codex handles implementation and checks.

## Hard rules
- Start with `tools\run.cmd doctor`, Git status, remotes, worktrees and the relevant GitHub card, including its
  latest comments and PRs. Verify facts live. Distinguish local HEAD, GitHub main, open changes and released tags.
- Read [the workspace guide](docs/WORKSPACE.md) for repository boundaries, release scope and playable checks.
  Use [the workflow](docs/AGENT_WORKFLOW.md) §7 and its release ADR for the process. GitHub holds moving state.
  Keep durable rules in AGENTS.md, docs and ADRs. No Markdown backlogs.
- Chat in Ukrainian unless the engineer requests otherwise, never Russian. Use English for repository work and
  GitHub, Conventional Commits, one logical change per commit. Never commit secrets.
- Verify your own work from the command line. Give the command, result and limits. Never weaken, skip or delete a
  test to make it pass without the engineer's explicit approval. Reproduce a bug before fixing it.
- Read the applicable area AGENTS.md before editing, also when starting from another folder. For GDScript read
  `.claude/rules/gdscript.md`, for scenes, resources or sidecars `.claude/rules/godot-resources.md`, for tests
  `.claude/rules/tests.md`. Run their checks explicitly. Codex does not run Claude edit hooks.
- Keep the existing runner, Git hooks and machine settings. Treat Claude-specific commands, model names and
  transcripts in older docs as historical. Do not assume those tools ran or that old permissions carry over.
  Use the available tools and report any unperformed gate. Check engine APIs in the local dump or Godot 4.7 docs.

## Architecture invariants (details in `docs/ARCHITECTURE.md`)
1. Clients send intents. The host checks the sender and format, validates the rules and emits events.
2. Filter every view per recipient, including the host's own client. A client never reads host match state.
3. Keep `core/` deterministic and pure. Use RefCounted, command ticks and injected seeded RNG streams.
   Keep Nodes, scenes, network and audio outside it.
4. Mechanics use the content API. Data defines rules, triggers, conditions, effects, settings and win conditions.
5. The mode owns the phases. Base flow is Lobby → Countdown → Loading → Pregame → Round → End → Lobby.
6. The core decides who may hear whom. The listener spatializes voice.
7. Local movement runs on the client with host checks. Interpolate remote players from filtered snapshots.
8. Only debug builds may expose hidden data locally. Keep ENet, WebRTC and loopback behind the transport interface.

## Commands
Use `tools\run.cmd <command>` (Git Bash and CI use `tools/run.sh`). Read `<command> --help`.
Read long docs by section with `section <doc>`, then `section <doc> <number>`. Use the runner for Godot, Python and gdtoolkit.
Commands: `agents-check` `board` `bots` (the information-leak test; `--chaos`: hostile peers) `check` `colliders` `credits` `ctx` `doctor` (first in every session) `export` `gaming` `host` `inbox` `join` `lint` `load` `merge` `merge-check` `merge-train` `metrics` `mutants` `normalize` `perf` `permissions` `pins` `playcheck` `publish` `run` `section` `selftest` `sfx-check` `shot` `signal` `slots` `start` `test` `ui-copy` `ui-sync` `unattended` `verify` `wait` `wave` `worktree-done`

## Shell
- PowerShell 5.1 is primary. Check `$LASTEXITCODE` explicitly. See AGENT_WORKFLOW §2.2 for quoting,
  Git Bash and .cmd pitfalls. Use files for long messages and structured arguments.
- File writes and `Remove-Item` go in separate commands. Use a scratchpad or ignored `tests/scratch/` for
  probes. Keep copied assets with duplicate UIDs outside Godot's import scope.
- Push only your task branch and only with `publish` when authorized. Never push main, no hand force push.
- No `git stash` across shared worktrees. Keep work on its task branch. A fixup on your own unpublished branch
  can use `git commit --fixup=<sha>` and `GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash origin/<base>`.
- Run long jobs once in the background, capture the exit code and poll the session or use `wait <log>`.
  In review sessions block no call over 180 s (AGENT_WORKFLOW §11.17).

## Ownership (AGENT_WORKFLOW §9)
- The engineer owns the project. Change `content/`, `levels/`, `docs/GDD.md` and `docs/design/` only on his word
  in a card, issue, comment or chat. Never invent game content, rules, names or numbers.
- Scenes have one owner. Check open PRs first. If the editor is open, coordinate Save All Scenes before an edit
  and Reload from disk afterwards (AGENT_WORKFLOW §11.2). Leave unrelated worktrees and raw originals intact.

## Routing
- Follow the `.claude/skills/` checklists as local references where applicable. For a card use
  `start-task`, then the card path (AGENT_WORKFLOW §7.1). Use one fresh session per approved card.
- Review code for correctness, contracts and information leaks. See `.claude/agents/` for review checklists,
  including netcode for core, server, net, voice, harness and non-UI client code, and Godot APIs for resources
  and scripts. A local review cannot stand in for an independent review. Check the session's delegation rules.
- The coordinating session follows AGENT_WORKFLOW §7.2 for decisions and reporting. Check evidence before
  passing it on. A request for onboarding or status does not start the next card.

## Definition of done (AGENT_WORKFLOW §4.2)
1. Meet the release quality bar in AGENT_WORKFLOW §7. Player-facing work needs references, reviewed concepts,
   an approved choice, blueprint, build and visual review. Check the art repo's likeness and motion requirements.
2. Run focused checks, `verify --changed` and the appropriate playchecks. Report the summary. Check CI on the
   actual PR. Include separate LFS checks for art. Investigate failures and report unresolved ones.
3. Get fresh review as routed above, resolve or list findings, update affected contracts and credits.
4. For authorized delivery use `publish`, a PR, shots or clips, and a handoff on the issue.
5. Card sessions never merge. Only the coordinating session may merge on his word through
   `merge <pr> --base main` after a dry run and the required evidence. For a child left on a merged parent see
   `gh pr edit <n> --base <its base>` (AGENT_WORKFLOW §8.5).

## Stop and ask before
- New dependencies, addons or architecture boundary changes need the engineer's decision and an ADR.
  Get explicit approval for spending, destructive actions, lost work, gate exceptions and changes to permissions.
- The engineer decides taste, new visible content, game and level design, release goals and go/no-go.
  Do the approved parts. Keep the plainest placeholder for an undecided part and present the question visually
  with options and a recommendation. Decide routine technical details independently and report them.

## Talking to the engineer
Read `docs/HUMAN_SESSIONS.md` before your first reply in a human session and again after a compaction.
It covers dictation, a command for him to run, memory and the glossary.
