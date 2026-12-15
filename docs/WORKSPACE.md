# PrimeGame workspace

Use this map when entering a repository or picking up a card. Check the [board](https://github.com/users/xperiaroco2/projects/1),
[milestones](https://github.com/xperiaroco2/prime-game/milestones), issue comments, linked PRs and
[releases](https://github.com/xperiaroco2/prime-game/releases) for current state. Read the last decision before
asking for a choice. The opening description may predate both a decision and a partial implementation.

## Find the right checkout

The five repositories below are siblings on the development machine. Each has its own Git history and AGENTS.md.
Confirm paths with `git rev-parse --show-toplevel`, `git remote -v`, `git status -sb` and `git worktree list`.
A linked checkout can hold the latest build of an open PR while the main checkout holds a different release.
Check the head SHA, untracked files and the PR's base before resuming. Old worktrees may predate these instructions.
Do not prune, reset or stash another task's work.

| Repository under xperiaroco2 | Start here | What reaches the game |
| --- | --- | --- |
| `prime-game` | [Game design](GDD.md), [roadmap](ROADMAP.md), [architecture](ARCHITECTURE.md), [workflow](AGENT_WORKFLOW.md) | The playable Godot project, rules, levels, approved assets and tests |
| `prime-game-art` | `docs/pipeline.md`, `docs/likeness.md`, `docs/contract.md`, `assets/`, `specs/` | A reviewed package through a separate game change with credits, imports, contract checks and in-game shots |
| `prime-game-ui` | `docs/ui-decisions.md`, `tokens/`, `copy/`, `docs/handoff/` | Tagged pack and copy via the game's `ui-sync` and `ui-copy`. Check `client/ui/theme/pack.lock.json` and `client/i18n/strings.lock.json` independently |
| `prime-game-design` | `dashboard/model.json`, `ideas/`, `research/` | Consult for rationale, discarded alternatives and prototypes. Adopt decisions in the game's GDD and design docs only on the engineer's word |
| `prime-game-audio` | `sound-map/`, `LICENCES.md`, `references/` | Check the actual cues in `client/audio/` and `client/world/`, shipped files in `assets/audio/` and attribution in `docs/credits/` |

`prime-art-raw` holds originals and review evidence outside Git. Resolve it via `ART_RAW_DIR` or the sibling
folder. Keep private material out of public commits. `prime-game-art-wt` contains linked art worktrees.
Neither is another source repository. Find older game branches via `git worktree list`, including those in
`.claude/worktrees/`. Keep older branches' settings, hooks, outputs and histories intact.

## Decide what belongs in a build

Read [the design compass](design/COMPASS.md) for tone and the GDD for the approved rules. The roadmap and the
later **The M8 release** subsection in GDD §3 narrow the earlier slice and broader design notes. Old ideas,
an existing task class or a test fixture alone do not put a feature into the playable release. See the
[release decision](decisions/2026-12-01-release-epics-cards.md) for quality and approval criteria.

In M8 the host sets **Humans to 0**. The normal multiplayer default can assign a human. Everyone readies with F.
The ship's engine on the clearing is the match's one task. Repair the problems before their deadlines. The
last completed stage wins. A timeout with no humans displays "The aliens lost". Death costs time and the player
returns. See [Playing with friends](PLAYING.md) for hosting, joining and the console.

## Follow a change through the game

- `project.godot` starts `client/app/game.tscn`. `client/app/game.gd` keeps a persistent root while levels change.
  `content/modes/base_mode.tres` selects phases, settings, maps, roles, task types and win conditions.
  Check map eligibility on each task and the bench maps before inferring what's playable.
- A local input becomes an intent via `client/net/client_session.gd`. Look up its row in
  `net/messages/wire_schema.gd`. `server/host_session.gd` validates transport facts, calls
  `core/match/match.gd` and delivers only the events a peer may see. Trace rendering from the client's
  filtered model through `client/world/`, `client/player/`, `client/ui/` and `client/audio/`.
- For the engine start with `content/tasks/ship_engine.tres`, `core/tasks/ship_engine.gd` and
  `levels/clearing/clearing.tscn`. The problem kinds are gills, breakers and crystal. The mode sets the
  stage count. The task sets how many problems open and when. For pinball compare the scene contract in
  `levels/pinball/`, host physics in `server/pinball_table.gd`, rules in `core/pinball/` and
  `client/world/pinball_table_view.gd`. A mismatched art package falls back to simple geometry.
- Voice routing belongs to core. The host relays permitted frames. `voice/` handles capture, Opus and playback,
  and the client positions the sound. A run with the Dummy audio driver cannot assess a live conversation.

## Reproduce the evidence

Run from the game root in PowerShell. Use the corresponding `tools/run.sh` in Git Bash. Inspect the result
of each command before continuing. Never start concurrent imports in the same checkout.

| Question | Command |
| --- | --- |
| Is the toolchain ready? | `tools\run.cmd doctor` and `tools\run.cmd pins` |
| Are the binaries present and the project loadable? | `tools\run.cmd check --lfs-content` then `tools\run.cmd check` |
| Does a two-client match return to the lobby? | `tools\run.cmd playcheck m8_match` |
| Do engine repairs win? | `tools\run.cmd bots crew_mends_the_ships_engine.tres` and `tools\run.cmd test tests/unit/match/match_engine_finish_test.gd` |
| What do the lobby interactions look like? | `tools\run.cmd playcheck pinball lobby_tap` |
| Do the actual hand assets work with the client? | `tools\run.cmd test tests/integration/client/player/fp_hands_art_test.gd` |
| Did runner or instruction changes break checks? | `tools\run.cmd selftest --group python` and `tools\run.cmd lint --changed` |

Read the script in `tools/playcheck/scenarios/` before interpreting its pictures. The M8 script sets a three-minute
clock and deliberately lets the engine fail. It checks the timeout, damage, death and return path. It does not
solve the task, select a mirror colour or guarantee a crystal hit. The separate
[`crew_mends_the_ships_engine`](../content/scenarios/crew_mends_the_ships_engine.tres) scenario gives three
bots the repair work and a fourth the human role. It checks a crew win without an engine blast. A live M8
playtest still needs a host who sets Humans to 0.

Inspect fresh PNGs in
`tools/out/playcheck/<scenario>/` and logs in `tools/out/logs/`. The next run replaces the scenario's evidence.
For release decisions also check CI, Nightly with real LFS assets, the release build, and the friends' playtest.

### Runner tests on Windows

The Python group uses real temporary Git repositories and process trees. In
[`test_hostjoin.py`](../tools/runner/tests/test_hostjoin.py) a child deliberately ignores the stop file.
The runner needs to be able to terminate its own child processes. If the session blocks this, use an
authorized environment that permits it. Check the original run has stopped before retrying.

If temporary `git init` calls report `missing config value GIT_CONFIG_VALUE_0`, check whether the launcher
provided a Git configuration count but a child process lost an empty value. Never print the values. For
the offline test group only, use a fresh PowerShell process with `$env:GIT_CONFIG_COUNT = $null` before
`tools\run.cmd selftest --group python`. This lets [the test setup](../tools/runner/tests/__init__.py)
install its temporary Git settings. Keep the normal environment for repository work.
