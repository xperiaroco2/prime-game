# prime-game: the M8 sounds

- **Files:** `assets/audio/prime_m8/*`
- **Author:** prime-game, own synthesis: rendered from code by `tools/sfx/render_m8_sounds.gd` (the sums in
  `tools/sfx/m8_synth.gd`, `m8_life_takes.gd`, `m8_lobby_takes.gd`, `m8_engine_takes.gd`, `m8_step_takes.gd`,
  `m8_pinball_takes.gd` and `synth_voices.gd`) on 2026-11-23 for #1674, the footsteps on 2026-12-02 for #1746 and the
  pinball's hits and goals on 2026-12-12 for #1761
- **Source:** the synthesis code in this repository; `tools\run.cmd run tools/sfx/render_m8_sounds.gd --headless`
  writes the same files again (its noise has a fixed seed)
- **License:** own work of the project: no third party's sample, preset or recording is in any file
- **AI generated:** false (sums of sines, FM pairs and seeded filtered noise in code; no generative model)
- **Public repo OK:** true (own work)

48 WAV files, mono 44.1 kHz 16-bit, each with its mean taken out and scaled to its peak. The engineer picked the
27 moments' files by ear from 61 takes on a listening page (2026-11-23, "все по рекомендаціях по звуку": the recommended take of
every moment; #1674). `SfxSet` (`client/audio/`) plays each under the id of its file name (ARCHITECTURE §4.7.43).
- `hit_fist.wav` (0.35 s, peak 0.8, SHA-256 `2d060007dd4c585f897c46ab966de9b68112dec3f8ca4e8aa51db6788f95d7be`):
  a fist's hit landing, a low body thump (140 to 55 Hz) under a short muffled smack.
- `hit_heavy.wav` (0.9 s, peak 0.85, SHA-256 `1294757633283cf43777135fc68444ce06252d2859b83b31c9597721edf74e4c`):
  a two-handed item's (the crystal's) hit landing, a heavy thump, a crunch and a glassy ring.
- `swing.wav` (0.24 s, peak 0.5, SHA-256 `29427be79ee3e3f172652ffc7e9aae1c998d7161286caf9c273f5f343f0e540e`):
  a fist's whoosh, noise through a band that sweeps up and back.
- `swing_heavy.wav` (0.4 s, peak 0.6, SHA-256 `c6c7686459817c3d7fc2bba0bb24691cd0fb16e94365f617701697b4b3886285`):
  a two-handed swing, a lower, longer whoosh with a faint shimmer.
- `knockdown.wav` (0.8 s, peak 0.8, SHA-256 `1628464e090c16abec31fe804164fe8df80f6bf6b0b4027567440b77c7a7f31f`):
  a body falls: the knees, the body, a soft settle of cloth.
- `revive.wav` (0.6 s, peak 0.5, SHA-256 `5481caa17608d2fd83aff36c4f41794e89e095b13d2174f4717da364420b4ee8`):
  back on the feet, a soft rising sweep and a light pop.
- `death.wav` (1.8 s, peak 0.55, SHA-256 `c86763efad741fc7148a307f56e5d1ccae5f05e797bc72c055419e8de5caa745`):
  a soft low bell, twice, falling a fourth.
- `respawn.wav` (2.4 s, peak 0.55, SHA-256 `e01cbeab2d31860f6d9908e9bf8dd917fee5cb83f1c002f5b3213fdb8818fedf`):
  a dead player back, a hover hum under stepping chirps rising, a "ding" when done (made as the drone's print).
- `tap_pour.wav` (1.7 s, peak 0.55, SHA-256 `df628a3beb1acc44a1c02d027c6110275233f0fc6515d25b8265889e0348d8e8`):
  the bar's tap pours a mug, a fizzing stream rising as it fills, and bubbles.
- `drink.wav` (0.7 s, peak 0.65, SHA-256 `843e1c82a2cdb2d37b6066a9c13419cdd8fa642f4561831f7dcb2742ef221035`):
  two quick gulps.
- `pinball_flipper.wav` (0.2 s, peak 0.6, SHA-256 `8ccf2f6fb90f26180681a36cf617988d33cd929088a4ace625034c3180aa8a4c`):
  a solenoid's clack with a low thunk.
- `pinball_bumper.wav` (0.3 s, peak 0.7, SHA-256 `076aff504a5298f7b334870b8f20ac26e0b176612f2fde8f9207c108c78dca7c`):
  a pop bumper hit, a rubber "thwop" sweeping down from 450 Hz under a solenoid's snap and a short G5 ring (#1761's
  take b; #1674's pop and bright bell for every hit is its take a).
- `pinball_launch.wav` (0.8 s, peak 0.6, SHA-256 `993c28970e026e49335894e5c79b6b8f8e5bbb96ec3ea5d6bee45f43b17c7111`):
  a spring released, the ball rolling off.
- `pinball_drain.wav` (0.9 s, peak 0.55, SHA-256 `827e0fa9161359c528aeb4cb49591ccab58f3bd14947a813bb453c0ca21c600f`):
  the ball lost, three notes falling.
- `pinball_best.wav` (1.0 s, peak 0.5, SHA-256 `993f83f632045b08c8d46da277be3134696886f54a92257c9c2f2f035d59789b`):
  a new best score, a quick rising arpeggio.
- `mirror_open.wav` (0.8 s, peak 0.45, SHA-256 `30e510958c68afa62e9ddc2e91d274e2c99adef31086b3b8b314d47cea5495ea`):
  the mirror's menu opens, a soft glassy shimmer rising.
- `engine_gill_open.wav` (0.6 s, peak 0.55, SHA-256
  `6d6045ec69cd7af4fbf8b3ca2f89b635e39a630d377e9cd1b03ef3bf8f51b66e`): a gill opens, a puff of steam and a soft tick.
- `engine_gill_shut.wav` (0.4 s, peak 0.6, SHA-256
  `d4df09d16ce4625b2c3de18233eb6b96fc82e82efebba5f2b8cbfd83bb656451`): an open gill shut again, a dull clack and a
  short hiss.
- `engine_breaker_trip.wav` (1.6 s, peak 0.7, SHA-256
  `d82388f128f9607aa13b611eacd2f4849885f85c283dd9770499a214ace52428`): breakers trip, a pop like a cork, then smoke
  fizzing.
- `engine_breaker_on.wav` (1.6 s, peak 0.65, SHA-256
  `35e0ad0803f961759378863015931213cede195101e095c6a67e1af4b11f8a69`): a breaker switched on, its clunk and the hum
  Г1 (110 Hz with overtones and a slow beat) doubling in pitch.
- `engine_breaker_green.wav` (0.3 s, peak 0.4, SHA-256
  `17fa22ea3b23b0e29b8b8654ff67cd8b95f27df099652570792229d610c0de57`): the breaker's lamp turns green, a light
  two-note ding.
- `engine_zap.wav` (0.45 s, peak 0.7, SHA-256 `6a3203feb14f7cf878df1b3101fb86594e9850531be89e47cfe06d8fa4d7dea4`):
  a short circuit, К1: three falling zips, then an FM "bzzzt" falling from 260 to 120 Hz (it replaces
  `prime_engine/engine_zap.wav`).
- `engine_crystal_charger.wav` (0.3 s, peak 0.65, SHA-256
  `e808cc400cfdea2fe517b56e71dce5631255d84c08b6577b0d20fa69a45b384a`): the crystal into the charger, a latch, a
  knock and a low click.
- `engine_crystal_socket.wav` (0.8 s, peak 0.65, SHA-256
  `e25c97994aac2f348ca21b9dbea48fbe3eb59c0be56987ebbad72da83715bc46`): the crystal into its socket, the latch, then
  its light rising back.
- `engine_charging.wav` (1.95 s, peak 0.5, SHA-256
  `db3c2c11943fb069eaa46ba0e5a2873420fb16a2612d009fcf83a5e0d35fe238`): the charger charging, a loop (imported with a
  forward loop): a warm hum with a tremolo, a whistle orbiting and sparse crackles.
- `engine_charged.wav` (1.6 s, peak 0.5, SHA-256 `7ca639a44c6ccc05f6c5e921116c6a527cc617a54e8869e05404bafb586726d9`):
  the crystal charged, a glassy bell of two notes and glints.
- `timer_tick.wav` (0.12 s, peak 0.4, SHA-256 `86974b2fbb77beabd7f05553bdfe9872135ed668568a8a44ecfb97ea8f578875`):
  one of the match's last ten seconds, a soft wooden tick.

The M8 footsteps (#1746, the engineer's (a)): two sets of five variants, `SfxSet`'s footsteps on the `metal` and
`soft` surfaces (`FootstepSurface`). Each set's takes a and b are on a listening page for his pick (`tools/sfx/
render_step_takes.gd`); the files are take a, the recommended one; his pick is pending (#1746).
- `footstep_metal_000.wav` (0.32 s, peak 0.6, SHA-256 `afad0836eb94ba4f2e11cc2191ff7fe989c80304085ca37848773669795d28f0`):
  a step on metal plates: the heel's dull thud and a short inharmonic clank of the plate, a sole's tick.
- `footstep_metal_001.wav` (0.32 s, peak 0.6, SHA-256 `f17092dfb0b9582de10149768c7b70b802c72f6b52b71d577b492501adb7b41f`):
  a step on metal plates: the heel's dull thud and a short inharmonic clank of the plate, a sole's tick.
- `footstep_metal_002.wav` (0.32 s, peak 0.6, SHA-256 `a14db0c71203886eeebf39ec32bc77aa5e8e2e0a36576d51c2c2ff2de518e593`):
  a step on metal plates: the heel's dull thud and a short inharmonic clank of the plate, a sole's tick.
- `footstep_metal_003.wav` (0.32 s, peak 0.6, SHA-256 `231c2481f8d54db086b18c58b8f9ed8e69a8ea3e92c5f108d8bed258225a18e3`):
  a step on metal plates: the heel's dull thud and a short inharmonic clank of the plate, a sole's tick.
- `footstep_metal_004.wav` (0.32 s, peak 0.6, SHA-256 `6ffdbdba6ce36b7c4a6a97f400161bdcefa2a1a5f4156ceffedb05d3d60a9e9d`):
  a step on metal plates: the heel's dull thud and a short inharmonic clank of the plate, a sole's tick.
- `footstep_soft_000.wav` (0.28 s, peak 0.5, SHA-256 `a7d4f046896dce8a10c34131462acf97066fade192c17516a589ff2a45fc9670`):
  a step on the soft landing pad: a low muffled thump and the sole's short low-passed brush.
- `footstep_soft_001.wav` (0.28 s, peak 0.5, SHA-256 `71f962280f7f0136ec857a20ef26e315b459304ccd18f5371a20945cbe1033f6`):
  a step on the soft landing pad: a low muffled thump and the sole's short low-passed brush.
- `footstep_soft_002.wav` (0.28 s, peak 0.5, SHA-256 `8594f07f48900c5d5cd4b17b121f8efcf70e294af1eb87159c5ff6ac45120732`):
  a step on the soft landing pad: a low muffled thump and the sole's short low-passed brush.
- `footstep_soft_003.wav` (0.28 s, peak 0.5, SHA-256 `224990254e7ba048074d7d8c28e373a2022fce5e9312379aa8e6fe3a68600167`):
  a step on the soft landing pad: a low muffled thump and the sole's short low-passed brush.
- `footstep_soft_004.wav` (0.28 s, peak 0.5, SHA-256 `7521fef0530c82501b63db529e0328ddad9c762955aea7e419874ce3a183aa47`):
  a step on the soft landing pad: a low muffled thump and the sole's short low-passed brush.

The pinball's hits and goals (#1761, the decision page of #1741: its feedback table's sounds): `m8_pinball_takes.gd`
has two takes of each, rendered by `tools/sfx/render_pinball_takes.gd` for a listening page; two fresh-context
critics scored them, and the files are the recommended take of each with the critics' fixes, the engineer's pick
(2026-12-12, #1761). Notes in C major, as the drain's and the best's.
- `pinball_sling.wav` (0.1 s, peak 0.8, SHA-256 `1c50c2c376609de6c152c82b222309b16a878747278ab2837a8f6b2160c3a6f3`):
  a sling's click, a bright snap and a tight rubber "tack".
- `pinball_drop.wav` (0.3 s, peak 0.75, SHA-256 `83eb87eebe4113895403bbb449177506ad7bce9c9947c0a6adcd25eb2b09c7a1`):
  a drop target falling, a woody clack, a short rattle and a soft low knock.
- `pinball_spinner.wav` (0.05 s, peak 0.45, SHA-256 `4be9b6d41e6cf9cf2255ca5e0872775f9e919f3e88bc9f85be030fe60ae0f175`):
  one turn of the spinner, a tiny bright tick with a faint C7 in it.
- `pinball_lane.wav` (0.45 s, peak 0.3, SHA-256 `cd0cd00a8447e1decbc5ad8316a5447aa59d9a7d4a38d706a9f0f9971ee00fe6`):
  a top lane lit, a small FM bell's ding on G6.
- `pinball_lanes.wav` (1.1 s, peak 0.6, SHA-256 `a68ed3c848675f7ecd79eb59123e5871edcd71511181e2cd4951b67c088e33bc`):
  all three top lanes lit, the lane's bell as a C major chord rolled up C6-E6-G6-C7 over a soft C5.
- `pinball_orbit.wav` (0.55 s, peak 0.5, SHA-256 `146029b7111fbc099b015451a7cf8d5c491f017b7b07f2531231add94a086736`):
  an orbit or a combo, a whoosh round the loop.
- `pinball_skill.wav` (1.3 s, peak 0.65, SHA-256 `bce03060ca6cb7b99d2435115e337289b0c9f59aafac1222e6684d5a2cf280fa`):
  the skill shot, a brass fanfare G4-C5-E5 into a C major chord ringing out.
- `pinball_multiball.wav` (1.95 s, peak 0.5, SHA-256
  `44198cb3a6044299dc4ae56d1f59f83e4098f64bf1837cbba0b778e6384bba2f`): the multiball's start, a soft square siren rising
  and falling twice (500 to 1100 Hz), then the launch's spring.
- `pinball_jackpot.wav` (2.0 s, peak 0.85, SHA-256
  `4a8690e2eec2defafbc53cb872d5d8b9049c3f685a54853ad36f9f6aac37844b`): the jackpot, two knocks, then a crash, a boom and
  a C major chord of bells over a brass C5.
- `pinball_save.wav` (0.3 s, peak 0.3, SHA-256 `cf0826f8d2a7b8dea7f757f1b291196a2198227ddf63c714141c54c8873e6d9e`):
  a ball saved, a short beep of two notes up, G5 to C6.
- `pinball_dock.wav` (1.32 s, peak 0.6, SHA-256 `f497106eda5c0999e1f790b3c35a7058ef16180f2da69406ce8449bd2411831a`):
  the unlit dock, the engineer's "dull thud with the ball kick-out" (2026-12-12): the ball lands in the saucer with a
  dull thud and a short metal clonk; after the table's 1 s hold the kicker knocks it out (a low knock sweeping up, a
  solenoid's click) and it rolls away; take b of two, the fresh critic's pick with its fixes.
