# 2026-12-01: A release ships no demo-quality piece

- **Who intervened:** the engineer.
- **Session:** his director session (Claude Code Desktop, `C:\prime-game`, Opus 5.5), during M8's extras (the
  alien's clothes, the lobby's activities).

**What happened.**
- He saw the alien's dungarees (art#199, round r11), and they did not match the concept: the bib sat too low and the
  sneakers were wrong. The round had gone to him although its own measured gate said it failed, and no critic had
  compared the game's frames with the concept.
- The female avatar was proposed for M9 while the male one got clothes. A dead body was still drawn grey with a
  cross, a greybox placeholder kept from the capsule days.
- He played the lobby's pinball (#1398-#1400, #1702) and called it "a prototype that is no fun to play at all". He
  asked why it was not made the way the research for hero props describes (art#411): references from other games,
  concept arts scored and the best one picked, a blueprint, and then the 3D.
- He said that the sessions treat the game as tasks to close quickly, not as something to make good.
- His word ([#507 comment 7293213555](https://github.com/xperiaroco2/prime-game/issues/507#issuecomment-7293213555)):
  M8 must be a complete, good-looking, working prototype, not a demo. Everything is done well the first time, and
  finished or redone before the release, never fixed later, because low-quality bits pile up. "ЗАПАМ'ЯТАЙ"; he chose
  the project.

**Why it happened.**
- "Done" meant that the tests were green and the feature worked. The pinball's cards asked for physics, a camera and
  a score, and they were closed when those worked. Nobody asked whether it was fun or looked good.
- Defects found on the way were filed for later milestones ("Later", M9) because they were small, so they piled up.
- The hero-prop approach was adopted only "after M8", so M8's own player-facing pieces never got it.

**Rule adopted.**
1. A release ships nothing that reads as a demo. A known defect, a rough look or a placeholder in what the release
   ships is fixed before the release. It is never moved to a later milestone for being small.
2. A player-facing piece (a prop, an activity, a look) is made like a hero piece. First come references from other
   games, then concepts scored by a fresh-context critic, then a blueprint, then the build. Each step is checked
   before the next.
3. Nothing goes to the engineer half-done. A visible piece passes its own gates and a critic against its concept
   first.
4. "It works" is not done. Done is good-looking and, for an activity, fun.

**Where the rule lives now.**
- This entry and [#507 comment 7293213555](https://github.com/xperiaroco2/prime-game/issues/507#issuecomment-7293213555).
- Root `CLAUDE.md`, "Definition of done": the rule in one line, without the details. To keep the launch-time budget, the
  "Talking to the humans" pointer, Definition of done item 1's parenthesis and item 5's "task PRs included" were
  shortened; their detail is already
  in `docs/HUMAN_SESSIONS.md` and AGENT_WORKFLOW §4.2.
- The reborn ADR's rule 6 (the process is frozen) allows this rule: something broke.
