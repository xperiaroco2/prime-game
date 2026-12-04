---
name: log-intervention
description: Turn the engineer's correction of how agents work into a rule in the right instruction file, in one PR that quotes his words. Use when the engineer corrects the agent's way of working, or says "запам'ятай" or "remember" and chooses the project over personal memory.
allowed-tools:
  - Bash(tools/run.sh *)
  - PowerShell(tools\run.cmd *)
  - Bash(git log *)
  - PowerShell(git log *)
---

# Log an intervention (docs/AGENT_WORKFLOW.md §3)

1. **Project or personal?** After "запам'ятай" or "remember", ask exactly one question in his language: "для проєкту
   (PR) чи тільки для вас?". Personal: propose the exact line for `~/.claude/CLAUDE.md`, write it only after he
   approves, and stop. Never put shared rules or task state in auto memory.
2. **Where it lands.** On a task branch `<area>/<n>-<slug>`: in this branch, so it ships with the card. Otherwise a
   card (label `area:tooling`, "log intervention: <rule>") and `start-task`.
3. **A check before a rule.** If a test, a gate or a part-check would catch the mistake, that is the fix: a lesson
   (`docs/AGENT_WORKFLOW.md` §7.4) whose PR adds the check. A prose rule only when nothing mechanical works.
   **Find the rule's home first.** `git grep` for it: a rule already stated is sharpened in place, never repeated
   elsewhere. Otherwise the narrowest place loaded when it matters:
   - root `CLAUDE.md` only for a rule every session needs (always loaded; its byte budget is tight: trim another rule
     into its doc in the same PR);
   - `docs/HUMAN_SESSIONS.md` for how an agent talks to the engineer in a chat;
   - `docs/AGENT_WORKFLOW.md` (the section it belongs to) for the process; an area `CLAUDE.md` for one area;
   - `.claude/rules/<topic>.md` with `paths:` for a kind of file; a skill step for a procedure;
   - a hook or permission rule when it must be enforced (ask him first: those merges are his).
   Write it as an instruction an agent can follow, short.
4. **Check budgets:** `tools\run.cmd lint`.
5. **Commit and PR:** `docs: rule <slug>`. The PR body records the intervention: his words (quoted, with the date and
   the chat or issue), what the agent did, why that was wrong, and where the rule now lives. Then `finish-task`.
