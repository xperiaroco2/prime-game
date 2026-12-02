---
name: new-mechanic
description: 'The front door for a game-mechanic idea (role, ability, item, sabotage, task, information tool) from the engineer - interview, a GDD section with open questions, then mechanic and code cards after his OK; never invented content. Use for "нова механіка: …", "new mechanic: …" or when the engineer describes a mechanic idea.'
allowed-tools:
  - Bash(tools/run.sh *)
  - PowerShell(tools\run.cmd *)
  - Bash(gh issue list *)
  - PowerShell(gh issue list *)
  - Bash(gh issue view *)
  - PowerShell(gh issue view *)
  - Bash(gh issue create *)
  - PowerShell(gh issue create *)
  - Bash(gh issue edit *)
  - PowerShell(gh issue edit *)
---

# New mechanic (docs/AGENT_WORKFLOW.md §7 and §9; the content area)

The engineer decides the game's content. You interview, structure, record and file; you never invent names, numbers
or rules: anything he has not decided is written down as an open question. Talk in his language; the repo and the
issues are English.

1. **Read first:** `content/CLAUDE.md`, the relevant parts of `docs/GDD.md`, and `docs/ARCHITECTURE.md` §9 (the
   parts the engine offers) by section. Look for an existing issue on the same idea:
   `gh issue list --state all --search "<keywords>"`. Found one: show it and ask whether to continue there.
2. **Interview,** at most three questions per message, following `.github/ISSUE_TEMPLATE/mechanic.md`: the intent
   (what it should feel like, why the game needs it); the rules step by step; the hidden information (who knows what,
   when); the edge cases (dead players, two players at once, the host's own player, a disconnect); the numbers he
   gives. Asked for ideas: two or three options with their trade-offs; he picks.
3. **Map it to engine parts** from §9: a rule (trigger → conditions and costs → effects) and its owner (an item
   kind, a role, the game mode), a task type with its station kind, or a win condition; for each, the events it
   emits, who sees them, what a refusal tells the sender. A part that does not exist becomes a code card with the
   spec `content/CLAUDE.md` asks for; one that would change how the engine works, rather than add a part, says so.
4. **Stop for OK.** Show him the exact texts: the `mechanic` issue and each card. Change them until he says yes.
   Then create them from scratchpad files (`gh issue create --label <area> --body-file <file>`), the cards as
   sub-issues of the mechanic or of the release's epic, and link them from the mechanic's "Engine parts".
5. **GDD section** in `docs/GDD.md`, where it belongs: intent, rules, hidden information, edge cases, numbers, engine
   parts (with links) and **open questions**. Only what he said, in his meaning.
6. **Content data** (`.tres` in `content/`) only when §9 lists every part it needs: follow
   `.claude/rules/godot-resources.md`, `tools\run.cmd normalize <files>`, `tools\run.cmd check`, and a bot scenario
   in `content/scenarios/` (§9.7).
7. **Finish** with `finish-task`; the PR says what he should check in a playtest.
