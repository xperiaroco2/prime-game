extends SceneTree
## Renders every take of the M8 footsteps (#1746, m8_step_takes.gd: the metal and the soft set,
## takes a and b, five variants each) to <folder>/footstep_<set>_<take>_<variant>.wav for the
## engineer's ear: `tools\run.cmd run tools/sfx/render_step_takes.gd --headless`, then
## `tools\run.cmd sfx-check tools/out/sfx/1746_takes --page`. The folder is the first user argument,
## a res:// path (default FOLDER). The picked take goes into the game through m8_synth.gd's PICKS
## and render_m8_sounds.gd.

const Takes := preload("res://tools/sfx/m8_step_takes.gd")
const EngineSynth := preload("res://tools/sfx/engine_synth.gd")
const FOLDER := "res://tools/out/sfx/1746_takes/"
const PEAKS: Dictionary[String, float] = {"metal": 0.6, "soft": 0.5}


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var folder: String = args[0] if args.size() > 0 else FOLDER
	if not folder.ends_with("/"):
		folder += "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var takes: Object = Takes.new()
	for set_name: String in PEAKS:
		for take: String in ["a", "b"]:
			for i: int in SfxSet.FOOTSTEP_VARIANTS:
				var raw: PackedFloat32Array = takes.call("_step_%s_%s%d" % [set_name, take, i])
				var bytes: PackedByteArray = EngineSynth.wav_bytes(
					EngineSynth.scaled(raw, PEAKS[set_name])
				)
				var path := folder + "footstep_%s_%s_%03d.wav" % [set_name, take, i]
				var file := FileAccess.open(path, FileAccess.WRITE)
				if file == null:
					printerr("render_step_takes: cannot write %s" % path)
					quit(1)
					return
				file.store_buffer(bytes)
				file.close()
				print("render_step_takes: %s" % path)
	quit(0)
