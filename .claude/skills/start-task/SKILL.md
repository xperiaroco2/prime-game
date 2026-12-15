---
name: start-task
description: Start a prime-game card (a GitHub issue) in this session - doctor, read the card, ownership check, task branch and worktree, board In progress, then the card's path and plan. Use when a session is started on a card, or the engineer says "start task 42", "почни задачу 42", "візьми задачу 42" or runs /start-task 42.
argument-hint: "[issue-number]"
allowed-tools:
  - Bash(tools/run.sh *)
  - PowerShell(tools\run.cmd *)
  - Bash(gh issue view *)
  - PowerShell(gh issue view *)
  - Bash(gh pr list *)
  - PowerShell(gh pr list *)
---

# Start a card (docs/AGENT_WORKFLOW.md §4.1 and §7.1)

Issue: $ARGUMENTS. If no number was given, ask for it: one short question, nothing else. One card per session: if
this session already worked on another card, say the card needs a new session and stop.

Commands use the PowerShell form `tools\run.cmd`; in Git Bash `tools/run.sh`.

1. **Environment.** `tools\run.cmd doctor --quick`. Red blocks the card: explain the fix in plain words and stop.
2. **Read.** `gh issue view <n> --comments`: the card, its epic (the parent issue), the latest handoff, the docs and
   ADR sections they link (by section), and the `AGENTS.md` of every area the card touches. The card's "Done when" is
   the definition of the task; anything new and visible that it does not name is not built (root `AGENTS.md`).
3. **Ownership.** The content area (`content/ levels/ docs/GDD.md docs/design/`): go on only on the engineer's word
   (the card he approved, an issue, his comment or chat); else stop and ask. Scenes (`.tscn`) the card edits:
   `gh pr list --state open --json number,files`; a scene another open PR changes is never edited. Touching
   `.tscn`/`.tres` with the editor open: remind him to Save All Scenes (Ctrl+Shift+Alt+S, «Зберегти всі сцени»).
4. **Branch, worktree, board.** In Codex run from the card worktree attached to the director chat. Confirm the
   absolute checkout, task branch, status, remote, live base and existing PR. Create or resume it as described
   in [§4.1](../../../docs/AGENT_WORKFLOW.md). Keep other worktrees intact. Confirm assignment and move the card
   to In progress if necessary. The runner's start command remains available for runner-managed checkouts.
   Read start --help first. Treat the Claude-specific session probe as a legacy ownership signal.

5. **The path** (§7.1): research → concepts scored by a fresh-context critic → blueprint → build → finish, with a
   video or shots. A pure code card skips the concepts. Say which steps this card takes.
6. **Restate** in his chat language, briefly: the goal, "done when", the plan, the verification you will run, the
   risks. Then work; finish with `finish-task`. Every turn ends with the note of §7.1 step 7.
