---
name: new-level-piece
description: Build a reusable level piece (a room, prop, interactable or task-station sub-scene in levels/) by the agreed level conventions, normalize it and show a shot screenshot. Use when the engineer or a level card asks for a room, a prop, an interactable or a task station.
allowed-tools:
  - Bash(tools/run.sh *)
  - PowerShell(tools\run.cmd *)
  - Bash(gh pr list *)
  - PowerShell(gh pr list *)
  - Bash(gh issue create *)
  - PowerShell(gh issue create *)
---

# New level piece (docs/AGENT_WORKFLOW.md §7.1 and §11; the content area)

Read `levels/CLAUDE.md` and `.claude/rules/godot-resources.md` first. `levels/` changes only on the engineer's word
(the card). Talk in his language.

1. **Conventions:** `docs/decisions/2026-10-09-level-piece-conventions.md`, summarised in `levels/CLAUDE.md`. The
   piece goes in its folder (`<map>/rooms/`, `stations/`, `props/`, `kit/`); keep the grid (whole metres, 3.2 m floor
   to floor, 1.4 x 2.15 m doors); a room's origin is its north-west floor corner, with `metadata/size_m` and a `Doors`
   node of `Marker3D` openings; a map takes each room's position from its design doc (`docs/design/`). A room the
   design doc does not list, or a size it does not give, is his to decide: stop and ask, never invent one.
2. **A card.** The piece has an issue (`start-task` first). A scene another open PR changes
   (`gh pr list --state open --json number,files`) is never edited.
3. **Save first.** With the editor open, ask him to Save All Scenes (Ctrl+Shift+Alt+S, «Зберегти всі сцени») and not
   to edit by hand while you work; when Godot reports files changed on disk: «Джерело отримання».
4. **Engine parts.** Interactables and task stations come from the engine (`docs/ARCHITECTURE.md` §9). One that does
   not exist: a code card with the spec from `content/CLAUDE.md` (after his OK on its text); continue with a greybox
   stand-in. **A world toggle** (a secret passage, a cover, a camera, a breaker: `levels/CLAUDE.md` "World toggles",
   ARCHITECTURE §4.5.9): no station scene; its parts are layer-1 `StaticBody3D`s in the group `toggle_<key>` with the
   int metadata `toggle_index` (its `spawn_<tag>` marker's ordinal among its kind's markers), a mover with a child
   `Marker3D` `OnPose` (its open pose, relative to the part), a collider without one (gone while open). Place each
   marker on its floor (toggle markers are never snapped), in sight of both poses; a passage gets an `_inside` kind
   with a marker on the far side. Shoot both poses of a mover.
5. **Write the scene by hand:** one piece per `snake_case.tscn`, `PascalCase` nodes, other pieces instanced, not
   copied; box-mesh greybox with `levels/kit/`'s role materials; a room gets a `Label3D` `Name` on its root with its
   design-doc name and declares `metadata/room_id` (the file name as a `StringName`) and `metadata/name_key`
   (`"room.<id>"`), as `levels/house/rooms/attic.tscn` does; a missing deck key `room.<id>` comes from
   `prime-game-ui`'s copy deck, never invented. Colliders are `StaticBody3D` on layer 1; a look a player can hide
   behind (a partition, a tarp, a shelf) needs one covering it, or name plates show through (ARCHITECTURE §4.7.29).
   No `uid=` anywhere. Property names from `tools/out/godot-api/4.7.2/extension_api.json`. A `Transform3D(...)` in a
   `.tscn` lists the basis row by row.
6. **Normalize and check:** `tools\run.cmd normalize <file>` (a dropped property: fix that line, run it again), then
   `tools\run.cmd check`.
7. **Screenshot:** `tools\run.cmd shot <file>`. Read the PNG yourself and fix what looks wrong before he sees it; then
   send it to him. `gh` cannot upload images: he drags the PNG into the PR.
8. **Assets:** third-party models, textures or sounds go through Git LFS with `docs/credits/<asset>.md` in the same PR.
9. **Finish** with `finish-task`; he judges the piece in a playtest.
