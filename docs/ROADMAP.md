# Roadmap

The releases and their goals only; cards, epics and their state live in GitHub (issues, the
[board](https://github.com/users/xperiaroco2/projects/1), [milestones](https://github.com/xperiaroco2/prime-game/milestones)).
Owned by the engineer. How a release runs, and the bar it ships at:
[the process ADR](decisions/2026-12-01-release-epics-cards.md).

Each release is a whole, playable match from the lobby to the End with only finished parts, played by friends and
tagged as a build. The game is aliens-only until the humans' block: the host sets 0 humans.

Before them, milestones M0 to M7 built the foundation: the agent setup and tooling, the host-authoritative core and
its content API, the networked match loop with bots and the information-leak test, the first-person client,
proximity voice, play over the internet, the UI pack, sound and the tutorial. Their open issues were sorted into the
releases below or "later".

| Release | Adds |
|---|---|
| **M8** The ship | The lobby finished (everything but the photo booth: the bar, the pinball, changing the character), the ship's engine as the match's one task, the timer; the first-person hand with its animations, hits with the fist and the crystal; death, the dead's room (the lobby hall, the dead as see-through ghosts) and the return |
| **M9** The photo | The photo zone in the gazebo (the photo task) and the photo booth in the lobby |
| **M10** The greenhouse | The greenhouse and the well: the flowers and the watering |
| **M11** The burgers | Cooking: the pantry, the grill, the summer kitchen and the serving board in the living room |
| **M12** The Wi-Fi | The library and the security room |

Not planned yet, in no order: the laboratory (a greybox on its spot until then), points and mutations, the humans'
block (their levers, the blackout, the cameras, the mischief, the neighbours' anger, still an idea), a technical release
for Steam (Steam lobbies, settings, a stable build), car tuning last (GDD §8), then polish, balance and the store
page (it opens only when every 1.0 mechanic is in the game).
