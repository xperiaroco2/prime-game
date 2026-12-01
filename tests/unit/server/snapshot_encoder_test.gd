extends GdUnitTestSuite
## SnapshotEncoder (ARCHITECTURE §4.5 "Snapshots", #1234): each avatar's record encoded once per
## tick, and every viewer's payload byte for byte what WireSchema.encode gives for the Snapshot of
## the avatars Match.snapshot_for gave that viewer, a knocked-down viewer's own avatar included; an
## entry's bytes reused only for an equal record of the same types; the codec's refusals kept.

const Samples := preload("res://tests/unit/net/messages/wire_samples.gd")
const EngineErrors := preload("res://tests/unit/net/messages/engine_errors.gd")

var _schema := WireSchema.game(true)
var _errors: EngineErrors


func before_test() -> void:
	_errors = EngineErrors.new()
	_errors.start()


func after_test() -> void:
	_errors.stop()


func test_it_takes_the_snapshot_rows_kind_cap_and_most_avatars() -> void:
	var encoder := SnapshotEncoder.new(_schema)
	var row := _schema.row_named(&"Snapshot")
	assert_int(encoder.kind).is_equal(row.kind)
	assert_int(encoder.cap).is_equal(row.cap)
	assert_int(encoder.max_avatars).is_equal(WireSchema.MAX_AVATARS)


## The header shortcut patches the last byte of the empty payload: avatars must be the row's last
## field and its count one byte.
func test_avatars_is_the_last_field_of_the_row_and_counted_in_one_byte() -> void:
	var row := _schema.row_named(&"Snapshot")
	assert_str((row.fields.back() as WireField).name).is_equal(SnapshotEncoder.AVATARS)
	assert_bool(row.field_named(SnapshotEncoder.AVATARS).max_count <= 255).is_true()


func test_every_viewers_payload_is_the_codecs_for_its_snapshot_tick_after_tick() -> void:
	var game := _full_round()
	var peers := game.state.present_peers()
	var downed := peers.back() as int
	game.state.player(downed).life = PlayerState.Life.DOWNED
	game.state.player(2).life = PlayerState.Life.DEAD
	var encoder := SnapshotEncoder.new(_schema)
	var compared := 0
	for round_trip in 3:
		FixtureModes.run_ticks(game, 1)
		# Avatars move between ticks: last tick's entries must not stay.
		game.state.player(3).position += Vector3(0.5, 0, 0.25)
		var tick := game.ticked_through()
		encoder.start(tick)
		for viewer: int in peers:
			var avatars: Dictionary = game.snapshot_for(viewer)["avatars"]
			var payload := encoder.payload({"avatars": avatars})
			assert_bool(payload.is_empty()).is_false()
			assert_bool(payload == _encoded(tick, avatars)).is_true()
			var decoded := _decoded(payload)
			assert_bool(Samples.same(decoded, avatars)).is_true()
			assert_bool(decoded.has(2)).is_false()
			assert_bool(decoded.has(viewer)).is_equal(viewer == downed)
			compared += 1
	assert_int(compared).is_equal(3 * peers.size())
	assert_int(_errors.count()).is_equal(0)


func test_the_wires_worst_case_of_every_avatar_is_the_codecs() -> void:
	var game := _full_round()
	var avatars: Dictionary = game.snapshot_for(1)["avatars"]
	var padded := avatars.duplicate(true)
	for peer in range(1, WireSchema.MAX_AVATARS + 1):
		if not padded.has(peer):
			padded[peer] = (avatars[2] as Dictionary).duplicate()
	assert_int(padded.size()).is_equal(WireSchema.MAX_AVATARS)
	var encoder := SnapshotEncoder.new(_schema)
	encoder.start(0xFFFFFFFE)
	var payload := encoder.payload({"avatars": padded})
	assert_bool(payload.is_empty()).is_false()
	assert_bool(payload == _encoded(0xFFFFFFFE, padded)).is_true()
	assert_int(_errors.count()).is_equal(0)


func test_an_entry_is_reused_only_for_an_equal_record_of_the_same_types() -> void:
	var encoder := SnapshotEncoder.new(_schema)
	encoder.start(41)
	var moved := _avatar()
	moved["position"] = Vector3(4, 0, 4)
	var holding := _avatar()
	holding["held_item"] = 3
	var first := {2: _avatar(), 5: holding}
	var other := {2: moved, 5: holding}
	for avatars: Dictionary in [first, other, first]:
		var each := encoder.payload({"avatars": avatars})
		assert_bool(each == _encoded(41, avatars)).is_true()
		assert_bool(Samples.same(_decoded(each), avatars)).is_true()
	assert_int(_errors.count()).is_equal(0)
	# -0.0 == 0.0, but their f32 bytes differ: `==` would hand one viewer the other's bytes.
	var signed := _avatar()
	signed["velocity"] = Vector3(-0.0, 0, 0)
	assert_bool(signed == _avatar()).is_true()
	var with_signed := {2: signed, 5: holding}
	var payload := encoder.payload({"avatars": with_signed})
	assert_bool(payload == _encoded(41, with_signed)).is_true()
	assert_bool(payload == _encoded(41, first)).is_false()
	assert_bool(encoder.payload({"avatars": first}) == _encoded(41, first)).is_true()
	# The wire's item is an int: a 3.0 is refused as the codec refuses it, never sent as 3.
	var float_item := holding.duplicate()
	float_item["held_item"] = 3.0
	var refused := {2: _avatar(), 5: float_item}
	assert_bool(encoder.payload({"avatars": refused}).is_empty()).is_true()
	assert_int(_errors.count()).is_equal(1)
	assert_bool(_schema.encode(_message(41, refused)).is_empty()).is_true()


func test_what_the_codec_refuses_is_refused_and_logged() -> void:
	var encoder := SnapshotEncoder.new(_schema)
	encoder.start(7)
	var broken := _avatar()
	broken["velocity"] = Vector3(NAN, 0, 0)
	var undeclared := _avatar()
	undeclared["health"] = 100
	var too_many := {}
	for peer in range(1, WireSchema.MAX_AVATARS + 2):
		too_many[peer] = _avatar()
	for avatars: Dictionary in [
		{2: broken}, {2: undeclared}, {0: _avatar()}, {"2": _avatar()}, {2: 1}, too_many
	]:
		_errors.clear()
		assert_bool(encoder.payload({"avatars": avatars}).is_empty()).is_true()
		assert_int(_errors.count()).is_equal(1)
	# A tick the wire cannot carry refuses every payload of that tick.
	encoder.start(0x100000000)
	_errors.clear()
	assert_bool(encoder.payload({"avatars": {2: _avatar()}}).is_empty()).is_true()
	assert_bool(encoder.payload({"avatars": {}}).is_empty()).is_true()
	assert_int(_errors.count()).is_equal(1)
	# The next tick encodes again.
	encoder.start(8)
	(
		assert_bool(encoder.payload({"avatars": {2: _avatar()}}) == _encoded(8, {2: _avatar()}))
		. is_true()
	)
	assert_bool(encoder.payload({"avatars": {}}) == _encoded(8, {})).is_true()


## A round of PlayerColours.COUNT players, the most a mode holds.
func _full_round() -> Match:
	var peers: Array[int] = []
	for peer in range(1, PlayerColours.COUNT + 1):
		peers.append(peer)
	var mode := FixtureModes.basic()
	mode.max_players = peers.size()
	var game := Match.new(mode, 7, FlatWorldQuery.new(), FixtureModes.layouts(peers.size()))
	assert_array(Array(game.refusals)).is_empty()
	game.start(0)
	for peer: int in peers:
		FixtureModes.send(game, Intents.HELLO, peer, {"name": "p%d" % peer})
	for peer: int in peers:
		FixtureModes.send(game, Intents.SET_READY, peer, {"ready": true})
	FixtureModes.run_ticks(game, 1)
	assert_str(str(game.phase_id())).is_equal("round")
	return game


static func _avatar() -> Dictionary:
	return {
		"position": Vector3(1, 0, 2),
		"velocity": Vector3.ZERO,
		"facing": Vector3(0, 0, -1),
		"downed": false,
		"invulnerable": false,
		"crouched": false,
		"sneaking": false,
		"posed": false,
		"limp": false,
		"drunk": 0,
		"wheel_pose": 0,
		"held_item": -1,
		"belt_item": -1,
		"belt_item2": -1,
	}


func _message(tick: int, avatars: Dictionary) -> WireMessage:
	return WireMessage.new(&"Snapshot", {"tick": tick, "avatars": avatars})


func _encoded(tick: int, avatars: Dictionary) -> PackedByteArray:
	return _schema.encode(_message(tick, avatars))


func _decoded(payload: PackedByteArray) -> Dictionary:
	var decoded := _schema.decode(_schema.kind_of(&"Snapshot"), payload)
	assert_object(decoded).is_not_null()
	return decoded.fields["avatars"] if decoded != null else {}


## A second belt item that is not -1 survives the codec, beside the first (#1218).
func test_a_second_belt_item_round_trips_beside_the_first() -> void:
	var avatar := _avatar()
	avatar["held_item"] = 4
	avatar["belt_item"] = 5
	avatar["belt_item2"] = 6
	var avatars := {2: avatar}
	var decoded := _decoded(_encoded(7, avatars))
	assert_int((decoded[2] as Dictionary)["belt_item"] as int).is_equal(5)
	assert_int((decoded[2] as Dictionary)["belt_item2"] as int).is_equal(6)
	assert_bool(Samples.same(decoded, avatars)).is_true()
	assert_int(_errors.count()).is_equal(0)


## The pinball's balls (#1399, #1753) sit in the header: two viewers with a ball, a tick whose balls
## changed between viewers (a second ball), and no ball after one, each the codec's bytes; the balls
## decode back.
func test_the_balls_payloads_are_the_codecs() -> void:
	var encoder := SnapshotEncoder.new(_schema)
	var moved := _avatar()
	moved["position"] = Vector3(4, 0, 4)
	var place: Array[Dictionary] = [{"ball": 1, "at": Vector3(0.25, 0, -0.5)}]
	var other: Array[Dictionary] = [
		{"ball": 1, "at": Vector3(0.5, 0, -0.75)}, {"ball": 2, "at": Vector3(-0.3, 0.02, 0.4)}
	]
	encoder.start(41)
	for snapshot: Dictionary in [
		{"avatars": {2: _avatar(), 5: moved}, "balls": place},
		{"avatars": {2: _avatar()}, "balls": place},
		{"avatars": {2: _avatar(), 5: moved}, "balls": other},
		{"avatars": {5: moved}},
		{"avatars": {}, "balls": place},
		{"avatars": {2: _avatar(), 5: moved}},
	]:
		var payload := encoder.payload(snapshot)
		var built := WireMessage.new(&"Snapshot", _fields(41, snapshot))
		assert_bool(payload == _schema.encode(built)).is_true()
		assert_bool(payload.is_empty()).is_false()
		var decoded := _schema.decode(_schema.kind_of(&"Snapshot"), payload)
		assert_bool(decoded.fields.has("balls")).is_equal(snapshot.has("balls"))
		assert_bool(Samples.same(decoded.fields.get("balls"), snapshot.get("balls"))).is_true()
		assert_bool(Samples.same(decoded.fields["avatars"], snapshot["avatars"])).is_true()
	assert_int(_errors.count()).is_equal(0)


## The wire's worst case (every avatar at the wire's most) with both balls fits the row's cap, and
## the fallback past the most avatars keeps the balls.
func test_the_worst_case_with_the_ball_fits_the_cap() -> void:
	var avatars := {}
	for peer in range(1, WireSchema.MAX_AVATARS + 1):
		avatars[peer] = _avatar()
	var encoder := SnapshotEncoder.new(_schema)
	encoder.start(0xFFFFFFFE)
	var both: Array[Dictionary] = [
		{"ball": 0xFFFF, "at": Vector3(1, 2, 3)}, {"ball": 0xFFFE, "at": Vector3(3, 2, 1)}
	]
	var snapshot := {"avatars": avatars, "balls": both}
	var payload := encoder.payload(snapshot)
	assert_bool(payload.is_empty()).is_false()
	assert_int(payload.size()).is_less_equal(encoder.cap)
	var built := WireMessage.new(&"Snapshot", _fields(0xFFFFFFFE, snapshot))
	assert_bool(payload == _schema.encode(built)).is_true()
	var too_many := avatars.duplicate()
	too_many[WireSchema.MAX_AVATARS + 1] = _avatar()
	assert_bool(encoder.payload({"avatars": too_many, "balls": both}).is_empty()).is_true()
	assert_int(_errors.count()).is_equal(1)


func _fields(tick: int, snapshot: Dictionary) -> Dictionary:
	var fields := snapshot.duplicate()
	fields["tick"] = tick
	return fields
