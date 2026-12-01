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
   ADR sections they link (by section), and the `CLAUDE.md` of every area the card touches. The card's "Done when" is
   the definition of the task; anything new and visible that it does not name is not built (root `CLAUDE.md`).
3. **Ownership.** The content area (`content/ levels/ docs/GDD.md docs/design/`): go on only on the engineer's word
   (the card he approved, an issue, his comment or chat); else stop and ask. Scenes (`.tscn`) the card edits:
   `gh pr list --state open --json number,files`; a scene another open PR changes is never edited. Touching
   `.tscn`/`.tres` with the editor open: remind him to Save All Scenes (Ctrl+Shift+Alt+S, «Зберегти всі сцени»).
4. **Branch, worktree, board.** `tools\run.cmd start <n>`: creates or resumes `<area>/<n>-<slug>` from `origin/main`,
   assigns the card, moves it to In progress and prints `WORKTREE <path>`: enter it with EnterWorktree (else
   `cd <path> && ...` / `Set-Location <path>; ...` on every command). There git and deletes need no prompt.
   - Stacked on an open PR: `start <n> --base <parent branch>`.
   - "uncommitted changes": ask whether they belong to this card (`--include`) or go into a WIP commit on their
     branch; never discard, never `git stash`.
   - "no area label": ask which area and rerun with `--area <x>`.
   - "checked out in the worktree <path>": the card was started before; enter that worktree (EnterWorktree).
   - "another Claude session is working on this checkout": say which, and ask the engineer or the director to
     finish or close it; `--here` only when told it is idle.
   - Unsure: `start <n> --dry-run` only fetches and says what it would do.
5. **The path** (§7.1): research → concepts scored by a fresh-context critic → blueprint → build → finish, with a
   video or shots. A pure code card skips the concepts. Say which steps this card takes.
6. **Restate** in his chat language, briefly: the goal, "done when", the plan, the verification you will run, the
   risks. Then work; finish with `finish-task`. Every turn ends with the note of §7.1 step 7.
