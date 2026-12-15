extends SceneTree
## Renders every take of the pinball's hits and goals (#1761, m8_pinball_takes.gd; the bumper's take
## a is the bumper's sound of #1674) to <folder>/pinball_<sound>_<take>.wav for the engineer's ear:
## `tools\run.cmd run tools/sfx/render_pinball_takes.gd --headless`, then
## `tools\run.cmd sfx-check tools/out/sfx/1761_takes --page`. The folder is the first user argument,
## a res:// path (default FOLDER). The picked take goes into the game through m8_synth.gd's PICKS
## and render_m8_sounds.gd.

const Takes := preload("res://tools/sfx/m8_pinball_takes.gd")
const Lobby := preload("res://tools/sfx/m8_lobby_takes.gd")
const EngineSynth := preload("res://tools/sfx/engine_synth.gd")
const Synth := preload("res://tools/sfx/m8_synth.gd")
const FOLDER := "res://tools/out/sfx/1761_takes/"
## Each sound's takes: [the script, the function].
const TAKES: Dictionary[StringName, Array] = {
	&"pinball_bumper_a": [Lobby, "_pinball_bumper_a"],
	&"pinball_bumper_b": [Takes, "_pinball_bumper_b"],
	&"pinball_sling_a": [Takes, "_pinball_sling_a"],
	&"pinball_sling_b": [Takes, "_pinball_sling_b"],
	&"pinball_drop_a": [Takes, "_pinball_drop_a"],
	&"pinball_drop_b": [Takes, "_pinball_drop_b"],
	&"pinball_spinner_a": [Takes, "_pinball_spinner_a"],
	&"pinball_spinner_b": [Takes, "_pinball_spinner_b"],
	&"pinball_lane_a": [Takes, "_pinball_lane_a"],
	&"pinball_lane_b": [Takes, "_pinball_lane_b"],
	&"pinball_lanes_a": [Takes, "_pinball_lanes_a"],
	&"pinball_lanes_b": [Takes, "_pinball_lanes_b"],
	&"pinball_orbit_a": [Takes, "_pinball_orbit_a"],
	&"pinball_orbit_b": [Takes, "_pinball_orbit_b"],
	&"pinball_skill_a": [Takes, "_pinball_skill_a"],
	&"pinball_skill_b": [Takes, "_pinball_skill_b"],
	&"pinball_multiball_a": [Takes, "_pinball_multiball_a"],
	&"pinball_multiball_b": [Takes, "_pinball_multiball_b"],
	&"pinball_jackpot_a": [Takes, "_pinball_jackpot_a"],
	&"pinball_jackpot_b": [Takes, "_pinball_jackpot_b"],
	&"pinball_save_a": [Takes, "_pinball_save_a"],
	&"pinball_save_b": [Takes, "_pinball_save_b"],
	&"pinball_dock_a": [Takes, "_pinball_dock_a"],
	&"pinball_dock_b": [Takes, "_pinball_dock_b"],
}


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var folder: String = args[0] if args.size() > 0 else FOLDER
	if not folder.ends_with("/"):
		folder += "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	for take: StringName in TAKES:
		var script: GDScript = TAKES[take][0]
		var takes: Object = script.new()
		var raw: PackedFloat32Array = takes.call(StringName(str(TAKES[take][1])))
		var sound := StringName(String(take).left(-2))
		var bytes: PackedByteArray = EngineSynth.wav_bytes(
			EngineSynth.scaled(raw, Synth.PEAKS[sound])
		)
		var path := folder + String(take) + ".wav"
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			printerr("render_pinball_takes: cannot write %s" % path)
			quit(1)
			return
		file.store_buffer(bytes)
		file.close()
		print("render_pinball_takes: %s %.2f s" % [path, float(raw.size()) / EngineSynth.RATE])
	quit(0)
