# content/: mechanics as data (the content area)

Loaded when a file in `content/` is read. The content area: it changes only on the engineer's word (root
`CLAUDE.md`, Ownership). Roles, abilities, items, sabotages and task types live here as Godot `Resource` files (`.tres`), composed from parts the engine provides.
Read the root `CLAUDE.md`, `docs/GDD.md` and the **content API** section of `docs/ARCHITECTURE.md` first.

## The contract
- A mechanic is built from content-API parts (`docs/ARCHITECTURE.md` §9, content API v0): **rules** of a
  **trigger** (an intent such as `Use`, or a fact such as `item_rested`), **conditions** (only if; a **cost** is a
  condition that is also paid) and **effects** (what happens). A rule's owner decides whom it applies to: an item
  kind (while held), a role (its players) or the game mode (everyone). Task types (with their station kinds), win
  conditions and the game mode's phases are parts too. §9 lists every part, its settings, the events it emits and
  what its refusal reveals; a part is usable once its entry names the PR that built it. Use only those.
- Where the data lives (§9.6): `modes/`, `roles/`, `items/`, `tasks/`, `win_conditions/`, `poses/` (the pose
  wheel's poses, #1485), and `scenarios/` for
  bot scenarios (§9.7). `howto/` holds the how-to cards (#254, §4.7.36): one per task type in `howto/tasks/`
  (a content test fails a task type without one) and the Esc menu Guide's basics in `howto/basics/`; they are what
  the client draws, not rules (their classes, `HowtoCard` and `HowtoFrame`, are content API in `core/content/howto/`, §9.3). `tutorial/` holds the tutorial's lessons, client data on the parts
  of `core/content/tutorial/` (#602, §4.7.46). New data is provisional until the engineer plays it.

## A part that does not exist
- A mechanic that needs a missing part gets a code card with a precise spec, and the data waits for it:
  - what the part does, in one sentence, and its kind (condition or cost, effect, tick system, voice rule, task
    type, station kind; §9.3);
  - its settings (name, type, allowed values) and what it produces;
  - who may see its result (everyone, the actor, the target, a team, nobody until a reveal), and what a refusal
    tells the sender;
  - edge cases (downed and dead players, two players at once, the host's own player);
  - the mechanic that needs it, with a link to the `mechanic` issue.
- A request that would change how the engine works, rather than add a part, says so: the engineer decides.

## Designing with the engineer
- The engineer decides the game's content; change it only on his word. Propose options with trade-offs and let
  him pick; never invent final content (names, numbers, rules).
- Every mechanic states what is hidden and from whom. Hidden information is the core of this game, and the
  engine enforces it only if the design says it.
- Numbers (cooldowns, ranges, counts) live in the data, where he can tune them. Agents rebalance them only on
  the engineer's word.

## How work flows
- A new idea ("нова механіка: …"): skill `new-mechanic` (a `mechanic` issue, a GDD section with open questions,
  code cards for missing parts, then data once the parts exist). A card: skill `start-task`.
- Hand-written `.tres` files follow `.claude/rules/godot-resources.md`. He may have them open in the Godot editor:
  remind him of the save-first convention in `levels/CLAUDE.md`.
- Done is the root definition of done. Each mechanic gets a bot scenario (§9.7).
- The engineer judges results through screenshots and playtests, not code: put both in the PR where they apply.
