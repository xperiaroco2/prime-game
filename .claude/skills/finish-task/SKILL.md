---
name: finish-task
description: Finish the current prime-game card by the definition of done - verify, fresh-context reviews, docs, publish, the PR with shots or a video, the handoff comment. Use when the card's work is built, or the engineer says "finish", "заверши задачу", "оформлюй PR" or runs /finish-task.
allowed-tools:
  - Bash(tools/run.sh *)
  - PowerShell(tools\run.cmd *)
  - Bash(git status*)
  - PowerShell(git status*)
  - Bash(git diff *)
  - PowerShell(git diff *)
  - Bash(git log *)
  - PowerShell(git log *)
  - Bash(gh issue view *)
  - PowerShell(gh issue view *)
  - Bash(gh issue comment *)
  - PowerShell(gh issue comment *)
  - Bash(gh issue list *)
  - PowerShell(gh issue list *)
  - Bash(gh issue create *)
  - PowerShell(gh issue create *)
  - Bash(gh pr view *)
  - PowerShell(gh pr view *)
  - Bash(gh pr create *)
  - PowerShell(gh pr create *)
  - Bash(gh pr edit *)
  - PowerShell(gh pr edit *)
---

# Finish a card (docs/AGENT_WORKFLOW.md §4.2, the definition of done)

Commands use the PowerShell form `tools\run.cmd`; in Git Bash `tools/run.sh`. Multi-line texts (commit messages, PR
bodies, comments) go in a scratchpad file: `git commit -F`, `--body-file`.

0. **Which card.** `git branch --show-current` must be the card's task branch (`codex/<n>-<slug>` or `<area>/<n>-<slug>`); `<n>` is the card. Else stop and ask.
   Everything committed (Conventional Commits, one logical change each).
1. **Quality first.** A visible piece passes its own gates and a fresh critic against its concept before anything
   else (§7.1). Not good and fun yet: it is not done; keep building.
2. **Verify.** `tools\run.cmd verify --changed` in the background with `wait <log>` (root `AGENTS.md`, Shell). Paste
   its summary (from "verify summary" to the end). `--fail-fast` only in your inner loop, never for this run. Red:
   stop and report. Never weaken, skip or delete a test to make it pass.
3. **Fresh-context reviews.** Select the relevant checklist for each changed path as in
   [§4.2](../../../docs/AGENT_WORKFLOW.md). Use a named read-only native Codex child with fresh context, the
   exact head and base, worktree path and requested checks. Ask for findings with file and line. Verify the
   findings, fix them or document why they remain, and rerun affected checks. Record the independent review,
   including model and effort where visible. Report a missing reviewer as an open gate. Run agents-check
   only for reviews performed by Claude Code and report that client audit separately.

4. **Docs.** Durable knowledge changed → the owning doc (`docs/ARCHITECTURE.md` by section, `docs/AGENT_WORKFLOW.md`,
   `docs/GDD.md` on his word, an ADR). A third-party asset → `docs/credits/<asset>.md`, then `tools\run.cmd credits`.
5. **Publish.** `tools\run.cmd publish` in the background with `wait <log>`: it rebases on the PR's base, verifies
   unless an identical tree was just verified green, pushes with a lease; its line `base origin/<base>` names the
   base. If it stops (a conflict, red verify, remote commits the branch never had), report what it said. Never push
   or force-push by hand. "cannot confirm that the parent … was merged": `publish --base main` only after the
   parent's merge is confirmed.
6. **A lesson first** (AGENT_WORKFLOW §7.4) when this card found or fixed a defect in a piece an earlier card called
   done, or a check misled you with a false alarm: none covers it yet (`gh issue list --label lesson --state all
   --search "<words>"`) → `gh issue create --title "lesson: <what>" --label lesson --label area:<x> --body-file
   <scratchpad file>` with the `lesson` template's sections; if this PR adds the check, its body gets
   `Closes #<lesson>`.
   **Pull request.** None yet (`gh pr view`): fill `.github/pull_request_template.md` in a scratchpad file, then
   `gh pr create --draft --base <base> --title "<conventional title>" --body-file <file>`; else `gh pr edit --body-file`.
   - `Closes #<n>`; a summary; the verify tail; docs updated yes/no.
   - **What changed on screen:** `shot` PNGs, a `playcheck` run or a video for anything a player sees or hears (`gh`
     cannot upload images: send the files to the engineer and say what each shows); else "none". Give the director absolute private paths or attachments for evidence and open them before handoff.
   - The content area or an ADR changed: the link to his recorded word, as "Approved by the engineer: <link>" (the
     gate reads it); `content/` and `levels/` files are provisional until he plays them.
   - "Needs the engineer": his open taste items, each with options and a recommendation, or "None".
   - End the body with the attribution line this session requires.
7. **Handoff.** `gh issue comment <n> --body-file <file>`: Done, Left, Decisions (the technical choices taken by
   recommendation), Gotchas, the PR link. Then `tools\run.cmd board move <n> in-review`.
8. **The note** (§7.1 step 7): `done:` the PR and its CI link / `running:` / `For you:`. Never merge: the director
   merges on the engineer's word through the gate. After the merge follow the checkout cleanup in
   [§4.1](../../../docs/AGENT_WORKFLOW.md) once the worker is idle.
