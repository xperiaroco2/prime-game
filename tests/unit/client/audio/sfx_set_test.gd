extends GdUnitTestSuite
## SfxSet (#525): every sound id's files exist and load (in CI the LFS stand-in), each from a pack
## with its docs/credits/ entry, each id is one AudioStreamRandomizer of them with a small random
## pitch and volume, every surface has its five footsteps, the task's success and error are the
## engineer's U2 and P1 (#1341), the engine's six its own synthesis (#1501), and an id whose files
## do not load has no stream (nothing plays). A missing file fails the first test.


func test_every_file_of_every_id_exists_and_loads() -> void:
	for id: StringName in SfxSet.ids():
		var paths := SfxSet.paths_for(id)
		assert_int(paths.size()).is_greater(0)
		for path: String in paths:
			assert_str(path).starts_with("res://assets/audio/")
			# Every pack has its credits entry, named after its folder (§11.1).
			var pack := path.get_base_dir().get_file()
			var credits := "res://docs/credits/%s.md" % pack
			assert_bool(FileAccess.file_exists(credits)).override_failure_message(credits).is_true()
			# The file itself, not only its import: a deleted file's import still loads (#1501).
			assert_bool(FileAccess.file_exists(path)).override_failure_message(path).is_true()
			assert_bool(ResourceLoader.exists(path)).override_failure_message(path).is_true()
			# Kenney's packs ship Ogg; the project's own task, engine and M8 sounds are WAV (§4.7.43,
			# §4.7.70).
			var stream := load(path)
			if pack in ["prime_task_feedback", "prime_engine", "prime_m8"]:
				assert_object(stream as AudioStreamWAV).override_failure_message(path).is_not_null()
			else:
				assert_str(pack).starts_with("kenney_")
				(
					assert_object(stream as AudioStreamOggVorbis)
					. override_failure_message(path)
					. is_not_null()
				)


func test_the_task_success_and_error_are_the_engineer_s_two_files() -> void:
	var success := SfxSet.paths_for(SfxSet.TASK_SUCCESS)
	assert_that(Array(success)).is_equal(
		["res://assets/audio/prime_task_feedback/task_success.wav"]
	)
	var error := SfxSet.paths_for(SfxSet.TASK_ERROR)
	assert_that(Array(error)).is_equal(["res://assets/audio/prime_task_feedback/task_error.wav"])
	assert_bool(SfxSet.ids().has(SfxSet.TASK_SUCCESS)).is_true()
	assert_bool(SfxSet.ids().has(SfxSet.TASK_ERROR)).is_true()


## The short circuit's zap is the engineer's K1 among the M8 sounds since #1674.
func test_the_engine_s_five_sounds_are_its_own_synthesis() -> void:
	var expected: Dictionary[StringName, String] = {
		SfxSet.ENGINE_CALL: "prime_engine/engine_call",
		SfxSet.ENGINE_BEEP: "prime_engine/engine_beep",
		SfxSet.ENGINE_WAIL: "prime_engine/engine_wail",
		SfxSet.ENGINE_ZAP: "prime_m8/engine_zap",
		SfxSet.ENGINE_BLAST: "prime_engine/engine_blast",
	}
	for id: StringName in expected:
		assert_bool(SfxSet.ids().has(id)).override_failure_message(String(id)).is_true()
		assert_that(Array(SfxSet.paths_for(id))).is_equal(
			["res://assets/audio/%s.wav" % expected[id]]
		)


func test_each_id_is_one_randomizer_of_its_files() -> void:
	var sfx := SfxSet.new()
	for id: StringName in SfxSet.ids():
		var stream := sfx.stream_for(id)
		assert_object(stream).is_not_null()
		assert_object(sfx.stream_for(id)).is_same(stream)
		assert_int(stream.streams_count).is_equal(SfxSet.paths_for(id).size())
		assert_float(stream.random_pitch).is_greater(1.0)
		assert_float(stream.random_volume_offset_db).is_greater(0.0)
		# No repeats needs two files to choose between: a one-file id (the outro, #657) is random.
		var mode := (
			AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
			if SfxSet.paths_for(id).size() > 1
			else AudioStreamRandomizer.PLAYBACK_RANDOM
		)
		assert_int(stream.playback_mode).override_failure_message(String(id)).is_equal(mode)


func test_every_surface_has_its_five_footsteps() -> void:
	for surface: StringName in FootstepSurface.SURFACES:
		var paths := SfxSet.paths_for(SfxSet.footstep(surface))
		assert_int(paths.size()).is_equal(SfxSet.FOOTSTEP_VARIANTS)
		for path: String in paths:
			assert_str(path).contains("/footstep_%s_" % surface)
		# M8's own steps (#1746) are the synthesis' WAVs, the others Impact Sounds' OGGs.
		var own := surface in SfxSet.OWN_STEPS
		assert_str(paths[0]).starts_with(SfxSet.M8 if own else SfxSet.IMPACT)


func test_an_id_with_no_file_that_loads_has_no_stream() -> void:
	assert_int(SfxSet.paths_for(&"door_open").size()).is_equal(0)
	assert_object(SfxSet.new().stream_for(&"door_open")).is_null()
	var missing := PackedStringArray(["res://assets/audio/nothing/here.ogg"])
	var stream := SfxSet.randomizer(missing)
	assert_int(stream.streams_count).is_equal(0)
	assert_int(stream.playback_mode).is_equal(AudioStreamRandomizer.PLAYBACK_RANDOM)
