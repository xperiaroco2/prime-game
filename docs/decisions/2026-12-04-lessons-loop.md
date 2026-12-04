# A lessons loop: record each mistake caught late, fix it mechanically, review the week

- **Status:** Accepted (the engineer, 2026-12-04, in the director's chat, recorded on
  [#1777](https://github.com/xperiaroco2/prime-game/issues/1777#issuecomment-7421202813): "a feedback loop that
  evaluates the latest decisions and how they affected the result [...] exclude similar scenarios in future and learn
  from mistakes"; to the director's design below: "Yes, great")
- **Date:** 2026-12-04
- **Deciders:** the engineer

## Context
The interventions log (`docs/interventions/`, each of his corrections as an entry) was retired with the other legacy
process layers in 73675e04a; its live rules moved into root `CLAUDE.md`, `docs/HUMAN_SESSIONS.md` and
`docs/AGENT_WORKFLOW.md`. Since then the only look back is a release-end retrospective (§7). Between releases nothing
records a mistake that was caught late, asks why our checks missed it, or notices when the same kind comes back.

On 2026-12-03/04 three such mistakes cost review rounds: the director forwarded body B's review page without opening
its hand sheet, and the engineer found the crossed fingers himself (art#415); a posture edit wrote STEP keys, so the
chest, neck and head jumped at every 24 fps key, and no check looked at interpolation (art#423); a review video
script stepped the rig twice, which made #1773's smooth turn look like a snap.

## Decision
1. **Record.** A lesson is a GitHub issue from `.github/ISSUE_TEMPLATE/lesson.md`, label `lesson`, opened on any of
   three triggers, always in this repo (an art-repo fix closes it with `Closes xperiaroco2/prime-game#<n>`): the
   engineer corrects or rejects something; a defect is found in a piece after it was called done
   (an escaped defect); a check raised a false alarm. It says the decision and who made it, the outcome, why our
   checks missed it, what would catch it next time, and a class a repeat would share. Moving state stays on GitHub:
   no Markdown log.
2. **Fix mechanically first.** A test, a gate, an art part-check or a probe; a prose rule only when nothing mechanical
   can catch it, in the narrowest instruction file (`log-intervention` places it). A lesson closes with the PR that
   adds the check.
3. **Weekly review.** The night audit's `lessons` lens (Sunday) looks back 7 days: the decisions taken (the director's
   "choices taken by recommendation" on #507, recommendation lines in merged PRs), their outcomes (fix PRs, reverts,
   his corrections, reopened issues), new lesson candidates through the skeptic, and repeats. A class of mistake that
   comes back after its lesson closed means the fix failed: it is filed again with the label `repeat` and goes first
   at the next sit-down. The summary goes on "Night jobs" (§15).
4. **Hooks where the triggers happen:** the director records a lesson when he corrects or rejects; `finish-task`
   records one when a card finds or fixes a defect in a piece an earlier card called done, or a check raised a false
   alarm.
5. **Lessons become work through him.** A lesson is not a card: the director puts each new lesson on his list as a
   proposed card with its check as the recommendation; a `repeat` goes first at the next sit-down.

## Alternatives
- **Bring back the interventions log.** Rejected: a Markdown list is moving state in the repo, it grew into rules
  nobody checked, and it recorded only his corrections, not escaped defects or false alarms.
- **Only the release retrospective.** Rejected: a release spans weeks; a repeat inside it goes unseen.
- **Prose rules for every lesson.** Rejected: instruction files have budgets, and a rule an agent must remember fails
  the way the mistake did; a check fails loudly.

## Consequences
- Two labels, `lesson` and `repeat`, and the lesson template; `docs/AGENT_WORKFLOW.md` §7.4 holds the flow.
- The night audit gains one lens and reads PRs (`gh pr list`, `gh pr view`); the `flaky` lens keeps Wednesday and gives
  up Sunday (it looks back 14 days, so once a week covers it).
- A lesson whose check cannot be built yet stays open; the weekly lens lists open lessons older than 14 days.
