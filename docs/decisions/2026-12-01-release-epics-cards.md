# Releases, epics and cards: one fresh session per card

- **Status:** Accepted (the engineer, 2026-12-01, in the director's chat: "I don't like that we have legacy and
  reborn. Review all the documentation in the project, delete what is extra, and update our new flow. [...] Delete
  everything about the designer, that is legacy, and about reborn."; the flow below decided with him the same day)
- **Date:** 2026-12-01
- **Deciders:** the engineer
- **Supersedes:** every earlier process decision: the managers and stages, the director's shifts and tracks, the task
  workflows (`issue-task`, `quick-task`, `pr-rebase`) and their agent types, the weekly track budgets, the release
  branch per milestone, the trust ADR, and the Reborn ADR with its amendments (#1620, #1623, #1631). Git keeps them.

## Context
The process went through four eras (managers and stage orchestration; the director with shifts; workflows; Reborn
with releases, cards and lanes), and the docs kept all of them side by side, plus an optional designer who no longer
takes part. Agents read stale or conflicting rules and got lost. A long-lived lane that takes card after card loses
quality: the art lane reached about 2,000 messages, with compactions and timeouts. One focused session did the
pinball (#1741) well: research, concepts scored by a fresh critic, a blueprint, a decision page with options.

## Decision
1. **Release → epics → cards.** A release is a whole, playable match from the lobby to the End with only finished
   parts (`docs/ROADMAP.md` lists them). It starts with a **sit-down** with the engineer: what the release is, split
   into epics, each epic into cards. He approves the cards. Taste (art, visuals, game and level design, a release's
   goal, go/no-go) is settled at sit-downs and never taken for him; a taste question that comes up later waits for
   the next sit-down while the work keeps the plainest placeholder.
2. **One card = one fresh session, end to end.** A card is an issue from the `card` template; an epic is an issue
   with its cards as sub-issues. The session takes its card through research, concepts scored by a fresh-context
   critic, a blueprint, the build, the PR and a video or shots for him. A player-facing piece goes the whole
   **hero-piece path**; a pure code card skips the concepts. A card is one session's whole job: small fixes in one
   area are batched into one card. The next card is a **new** session, never the old one continued.
3. **At most three card sessions at once, each of a different kind** (code, art, level, UI, sound). Never two of one
   kind: they share Blender, a repo and heavy renders.
4. **One director session talks to the engineer.** It starts the card sessions and reads their notes, checks every
   result on GitHub (the PR, CI), merges through the gate on his word, keeps one "For you" list of his questions,
   and ends every reply with "Працює зараз / Чекає на вас". Card sessions never merge and never talk to him unless
   he opens one.
5. **The quality bar stays.** Done is good and fun, not "works": no demo-quality piece ships, and its defects are
   fixed before the release, never moved to a later one. A release ships when every card works, tests and bots are
   green, its look, sound and UI are final, friends played it, no blocker is known, and a tagged build has a short
   changelog. After a release its parts change only by bug fixes.
6. **Kept as before.** Nothing new and visible merges without his yes; PRs that change what a player sees or hears
   are shown to him in batches, with their shots or clips, and merge on his yes there. A technical choice takes the
   recommended option without a question and is listed in the report. Merges go through `tools\run.cmd merge <pr>
   --base main`'s gate: the content area (`content/ levels/ docs/GDD.md docs/design/`) and ADRs need an "Approved by
   the engineer: <GitHub link>" line; `.claude/settings*.json`, `.claude/githooks/` and the guard are his to merge.
   Night work is allowed; no cloud sessions (the director cannot see them end). The art lives in its own repo,
   `prime-game-art`; the UI pack and copy deck in `prime-game-ui`.
7. **One process.** This ADR is the decision; `docs/AGENT_WORKFLOW.md` §7 is how to run it. A process change needs
   something that actually broke and his word, and it edits those two in place; no layer is added beside them.

## Alternatives
- **Keep the lanes** (Reborn rule 9): one session per kind of work, card after card. Rejected: quality falls as the
  context grows.
- **Workflows per card:** cheaper per card, but the engineer cannot follow or steer them, and they repeat the
  orchestration layer this ADR removes.

## Consequences
- The managers, `orchestrate-stage`, the task workflows and their agent types, the design track, the designer and the
  interventions log are deleted. The rules that were still true live in root `CLAUDE.md`, `docs/AGENT_WORKFLOW.md`
  and `docs/HUMAN_SESSIONS.md`.
- Each card starts with a clean context, so its first reads (root `CLAUDE.md`, the card, its sections) matter more:
  the docs stay compact.
- The runner's workflow-era commands (`wave` but `--in-flight`/`--stalled`, `metrics`, `merge-train`) are retired in
  a follow-up card.
