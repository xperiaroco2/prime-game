extends RefCounted
## The M8 sounds (#1674): the project's own synthesis, as engine_synth.gd (synth_voices.gd's sums,
## no sample, preset or recording). render_m8_sounds.gd writes them to assets/audio/prime_m8/; each
## is mono 44.1 kHz 16-bit PCM, its mean taken out and scaled to its peak. The engineer picked each
## by ear on a listening page of 61 takes (2026-11-23, "все по рекомендаціях": every recommended
## take); the rest were dropped. The ten footsteps (#1746) are take a of m8_step_takes.gd until
## he picks between a and b on render_step_takes.gd's page. The pinball's hits and goals (#1761)
## are the takes of m8_pinball_takes.gd two fresh critics recommended, until he picks on
## render_pinball_takes.gd's page.

const EngineSynth := preload("res://tools/sfx/engine_synth.gd")
const FOLDER := "res://assets/audio/prime_m8/"
## The scripts whose functions `_<take>` sum the takes.
const TAKES: Array[GDScript] = [
	preload("res://tools/sfx/m8_life_takes.gd"),
	preload("res://tools/sfx/m8_lobby_takes.gd"),
	preload("res://tools/sfx/m8_engine_takes.gd"),
	preload("res://tools/sfx/m8_step_takes.gd"),
	preload("res://tools/sfx/m8_pinball_takes.gd"),
]

## Each sound's file name (without `.wav`, SfxSet's id) and the take it is: the function named
## `_<take>`.
const PICKS: Dictionary[StringName, StringName] = {
	&"hit_fist": &"hit_fist_a",
	&"hit_heavy": &"hit_crystal_a",
	&"swing": &"swing_fist_a",
	&"swing_heavy": &"swing_crystal_a",
	&"knockdown": &"knockdown_a",
	&"revive": &"revive_a",
	&"death": &"death_a",
	&"respawn": &"print_a",
	&"tap_pour": &"tap_pour_a",
	&"drink": &"drink_b",
	&"pinball_flipper": &"pinball_flipper_a",
	&"pinball_bumper": &"pinball_bumper_b",
	&"pinball_launch": &"pinball_launch_a",
	&"pinball_drain": &"pinball_drain_a",
	&"pinball_best": &"pinball_best_a",
	# The pinball's hits and goals (#1761, m8_pinball_takes.gd; the bumper's take b replaces #1674's
	# sound of every hit): the takes the fresh critics recommended, for the engineer's ear.
	&"pinball_sling": &"pinball_sling_a",
	&"pinball_drop": &"pinball_drop_b",
	&"pinball_spinner": &"pinball_spinner_a",
	&"pinball_lane": &"pinball_lane_a",
	&"pinball_lanes": &"pinball_lanes_a",
	&"pinball_orbit": &"pinball_orbit_a",
	&"pinball_skill": &"pinball_skill_a",
	&"pinball_multiball": &"pinball_multiball_a",
	&"pinball_jackpot": &"pinball_jackpot_b",
	&"pinball_save": &"pinball_save_a",
	# The unlit dock's placeholder: #1674's bell of every hit (the bumper's take a), until the
	# engineer names its sound.
	&"pinball_dock": &"pinball_bumper_a",
	&"mirror_open": &"mirror_open_a",
	&"engine_gill_open": &"engine_gill_open_a",
	&"engine_gill_shut": &"engine_gill_shut_a",
	&"engine_breaker_trip": &"engine_breaker_trip_a",
	&"engine_breaker_on": &"engine_breaker_on_a",
	&"engine_breaker_green": &"engine_breaker_green_a",
	&"engine_zap": &"engine_zap_k1",
	&"engine_crystal_charger": &"engine_crystal_in_a",
	&"engine_crystal_socket": &"engine_crystal_in_b",
	&"engine_charging": &"engine_charging_a",
	&"engine_charged": &"engine_charged_a",
	&"timer_tick": &"timer_tick_a",
	# The M8 footsteps (#1746): the metal and the soft set, five variants each (SfxSet's footsteps).
	&"footstep_metal_000": &"step_metal_a0",
	&"footstep_metal_001": &"step_metal_a1",
	&"footstep_metal_002": &"step_metal_a2",
	&"footstep_metal_003": &"step_metal_a3",
	&"footstep_metal_004": &"step_metal_a4",
	&"footstep_soft_000": &"step_soft_a0",
	&"footstep_soft_001": &"step_soft_a1",
	&"footstep_soft_002": &"step_soft_a2",
	&"footstep_soft_003": &"step_soft_a3",
	&"footstep_soft_004": &"step_soft_a4",
}
## Each sound's peak after the scaling.
const PEAKS: Dictionary[StringName, float] = {
	&"hit_fist": 0.8,
	&"hit_heavy": 0.85,
	&"swing": 0.5,
	&"swing_heavy": 0.6,
	&"knockdown": 0.8,
	&"revive": 0.5,
	&"death": 0.55,
	&"respawn": 0.55,
	&"tap_pour": 0.55,
	&"drink": 0.65,
	&"pinball_flipper": 0.6,
	&"pinball_bumper": 0.7,
	&"pinball_launch": 0.6,
	&"pinball_drain": 0.55,
	&"pinball_best": 0.5,
	&"pinball_sling": 0.8,
	&"pinball_drop": 0.75,
	&"pinball_spinner": 0.45,
	&"pinball_lane": 0.3,
	&"pinball_lanes": 0.6,
	&"pinball_orbit": 0.5,
	&"pinball_skill": 0.65,
	&"pinball_multiball": 0.5,
	&"pinball_jackpot": 0.85,
	&"pinball_save": 0.3,
	&"pinball_dock": 0.6,
	&"mirror_open": 0.45,
	&"engine_gill_open": 0.55,
	&"engine_gill_shut": 0.6,
	&"engine_breaker_trip": 0.7,
	&"engine_breaker_on": 0.65,
	&"engine_breaker_green": 0.4,
	&"engine_zap": 0.7,
	&"engine_crystal_charger": 0.65,
	&"engine_crystal_socket": 0.65,
	&"engine_charging": 0.5,
	&"engine_charged": 0.5,
	&"timer_tick": 0.4,
	&"footstep_metal_000": 0.6,
	&"footstep_metal_001": 0.6,
	&"footstep_metal_002": 0.6,
	&"footstep_metal_003": 0.6,
	&"footstep_metal_004": 0.6,
	&"footstep_soft_000": 0.5,
	&"footstep_soft_001": 0.5,
	&"footstep_soft_002": 0.5,
	&"footstep_soft_003": 0.5,
	&"footstep_soft_004": 0.5,
}
## The sounds that loop (their sum crossfades its end into its start): imported with a forward
## loop.
const LOOPS: Array[StringName] = [&"engine_charging"]


## The samples of sound `sound_name` (a key of PICKS), from -1 to 1; empty for another name.
static func samples(sound_name: StringName) -> PackedFloat32Array:
	if not PICKS.has(sound_name):
		return PackedFloat32Array()
	var method := "_%s" % PICKS[sound_name]
	for script: GDScript in TAKES:
		var takes: Object = script.new()
		if takes.has_method(method):
			var raw: PackedFloat32Array = takes.call(method)
			return EngineSynth.scaled(raw, PEAKS[sound_name])
	return PackedFloat32Array()
