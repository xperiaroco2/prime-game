# The base alien alien_chameleon (prime-game-art)

- **Files:** `assets/characters/alien_chameleon/**`
- **Author:** the prime-game art track (own work: the body refitted to the approved concept, the paint and the look,
  the rig, the ragdoll data, the fitted clips), on Universal Base Characters by Quaternius (CC0 1.0) and Universal
  Animation Library by Quaternius (CC0 1.0); the back runs from The 100STYLE Dataset by Ian Mason (CC BY 4.0,
  https://doi.org/10.5281/zenodo.8127870)
- **Source:** xperiaroco2/prime-game-art `main` at `9ddff545` (the package's version 9, the darker skin and the clear
  eyes, the look only: PR xperiaroco2/prime-game-art#452, art #450; the GLB and the ragdoll data are version 8's, the
  four-digit hand of PR xperiaroco2/prime-game-art#434, art #431; version 1 was PR
  xperiaroco2/prime-game-art#398 at `009f2b95`, art #393), `assets/character/alien_chameleon/export/`:
  `alien_chameleon.glb` (SHA-256 `1c561a77f410891a34b722d52b77078597267d3c84926e8e38a47899c3bb4ff9`),
  `alien_chameleon.ragdoll.json` and `look/` (the look's scripts, shaders, JSON and mask, `alien_chameleon_mask.png`
  SHA-256 `b16f1e7b9ba5e2de61cacd00bdf384d2048c68d584a8cc28e2a1286b3acc948e`), each matching the package's
  `package.json`; the manifest `assets/character/alien_chameleon/manifest.toml`, approved by xperiaroco2 on 2026-11-23
  in xperiaroco2/prime-game-art#398 (the engineer's pick, option A, prime-game#1095). Godot's importer may extract the
  GLB's embedded textures beside it.
- **License:** own work of the project (https://github.com/xperiaroco2/prime-game); the Quaternius parts CC0 1.0
  (https://creativecommons.org/publicdomain/zero/1.0/); the 100STYLE clips CC BY 4.0
  (https://creativecommons.org/licenses/by/4.0/; attribution: Ian Mason, The 100STYLE Dataset); the head (Meshy
  multi-image to 3D from the project's own OpenAI concept views) and the two crouch runs (Meshy text to motion) are
  owned output of the Meshy paid plan
- **AI generated:** true (the manifest's `ai_generated`: the head and the clips marked below)
- **Public repo OK:** true (the manifest's `public_repo_ok`)

M8's base alien (the recovered chameleon of art #196): the body, its humanoid rig and 18 clips in one GLB, the
ragdoll data (16 bodies) the game builds its `PhysicalBone3D`s from, and the look (`look/alien_dress.gd` swaps the
head's and the body's materials for the static-skin shader; with no colour picked it wears the look's own skin, a
player's colour goes on through `AlienStatic.set_skin`). The clips, as Godot imports them (the `_Loop` suffix dropped):

| Clip | Source | License | AI generated |
|---|---|---|---|
| `Idle`, `Crouch_Idle`, `Jump_Air`, `Jump_Start`, `Jump_Land`, `Walk`, `Talk_Upper` | Quaternius Universal Animation Library | CC0 1.0 | false |
| `Jog_Fwd`, `Jog_Fwd_Left`, `Jog_Fwd_Right`, `Sprint_Fwd`, `Strafe_Left`, `Strafe_Right` | Quaternius Universal Animation Library, fitted (turned, mirrored, retimed) by the art track | CC0 1.0 | false |
| `Jog_Bwd`, `Jog_Bwd_Left`, `Jog_Bwd_Right` | The 100STYLE Dataset (`Neutral_BR`), fitted by the art track | CC BY 4.0 | false |
| `Crouch_Fwd`, `Crouch_Run` | Meshy text to motion (the art manifest: task ids lost with D:, art's `docs/research/2026-11-18-d-loss.md`) | owned output (Meshy paid plan) | true |

**Changed here:** the package's two look scripts, `look/alien_dress.gd` and `look/alien_static.gd`, are not in
`assets/` (data only, ARCHITECTURE §11.1): the client ports them to `client/player/character/alien_look/`, with `as`
casts on the values they read from JSON and dictionaries (14 lines, for the game's warnings-as-errors typing), their
preloads made absolute (the shaders stay in the package's `look/`) and their comments re-wrapped for `lint`; the logic
is the package's, but for `alien_dress.gd`'s optional colour slots (`accent`, `gill`, `bases`): they are body B's, the
chameleon's look file has none, and they are not ported. The art track takes the casts back into its package.
