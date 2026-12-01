extends GdUnitTestSuite
## WireSchema's table (ARCHITECTURE §4.3): kind ranges, lanes and directions, caps against the
## fields at the wire's maxima, the transport's table built from it, the debug rows, the frozen
## rows 1 and 32 byte for byte, and the version.

const EngineErrors := preload("res://tests/unit/net/messages/engine_errors.gd")
const CLIENT_TO_HOST := NetKindTable.Direction.CLIENT_TO_HOST
## A usable return key (#638): 32 lowercase hex characters, 32 bytes on the wire.
const KEY := "0123456789abcdef0123456789abcdef"
const HOST_TO_CLIENT := NetKindTable.Direction.HOST_TO_CLIENT

## The rows whose content can take them past their cap at the maxima (WireBudget checks the mode).
const OVER_CAP_AT_MAXIMA := [&"ChangeSettings", &"Welcome", &"SettingsChanged", &"HerbsDealt"]
## A content-sized row whose cap holds it even at the maxima (32 settings and a 255-byte path).
const UNDER_CAP_AT_MAXIMA := [&"LoadMatch"]


func test_kinds_fall_in_their_ranges_with_their_direction_and_lane() -> void:
	for each: WireRow in WireSchema.game(true).rows():
		var message := "%s (kind %d)" % [each.name, each.kind]
		if each.kind < WireSchema.FIRST_DEBUG:
			assert_int(each.direction).override_failure_message(message).is_equal(CLIENT_TO_HOST)
			assert_bool(each.lane != NetKindTable.Lane.VOICE).is_true()
		elif each.kind < WireSchema.FIRST_EVENT:
			assert_int(each.direction).override_failure_message(message).is_equal(CLIENT_TO_HOST)
			assert_int(each.lane).is_equal(NetKindTable.Lane.RELIABLE)
		elif each.kind < WireSchema.FIRST_STATE:
			# Every event is RELIABLE: SelfStatus too, which is sent only on change.
			assert_int(each.direction).override_failure_message(message).is_equal(HOST_TO_CLIENT)
			assert_int(each.lane).override_failure_message(message).is_equal(
				NetKindTable.Lane.RELIABLE
			)
		elif each.kind < WireSchema.FIRST_VOICE:
			assert_int(each.lane).override_failure_message(message).is_equal(
				NetKindTable.Lane.LATEST
			)
		else:
			assert_int(each.kind).is_less_equal(WireSchema.LAST_VOICE)
			assert_int(each.lane).override_failure_message(message).is_equal(
				NetKindTable.Lane.VOICE
			)


func test_only_move_claim_and_the_snapshot_travel_latest() -> void:
	var latest: Array[StringName] = []
	for each: WireRow in WireSchema.game(true).rows():
		if each.lane == NetKindTable.Lane.LATEST:
			latest.append(each.name)
	assert_array(latest).contains_exactly([&"MoveClaim", &"Snapshot"])


## #429: MoveClaimReliable is MoveClaim's RELIABLE twin, field for field, with no seq: a claim
## the client must not lose (an epoch's first, and the last one again right before a player
## action) goes on it, and the host hands it to core/ as the plain MoveClaim command.
func test_the_claims_reliable_twin_is_kind_14_with_move_claims_fields() -> void:
	var schema := WireSchema.game(false)
	var claim := schema.row_named(&"MoveClaim")
	var twin := schema.row_named(&"MoveClaimReliable")
	assert_object(twin).is_not_null()
	if twin == null:
		return
	assert_int(twin.kind).is_equal(14)
	assert_int(twin.direction).is_equal(CLIENT_TO_HOST)
	assert_int(twin.lane).is_equal(NetKindTable.Lane.RELIABLE)
	assert_int(twin.cap).is_equal(claim.cap)
	assert_int(twin.max_size()).is_equal(claim.max_size())
	assert_array(Array(_every_name(twin.fields))).is_equal(Array(_every_name(claim.fields)))
	for i in claim.fields.size():
		assert_int(twin.fields[i].type).is_equal(claim.fields[i].type)
		assert_int(twin.fields[i].slot).is_equal(claim.fields[i].slot)
	assert_array(Array(_every_name(twin.fields))).not_contains(["seq"])
	assert_str(twin.command).is_equal(Intents.MOVE_CLAIM)
	assert_str(claim.command).is_equal(Intents.MOVE_CLAIM)


func test_a_fixed_rows_cap_is_its_size_at_the_maxima() -> void:
	for each: WireRow in WireSchema.game(true).rows():
		var message := (
			"%s (kind %d): cap %d, at most %d" % [each.name, each.kind, each.cap, each.max_size()]
		)
		if each.kind == WireSchema.HELLO:
			assert_int(each.cap).is_equal(NetKindTable.MAX_PAYLOAD)
		elif each.name == &"Snapshot":
			# The unreliable cap; 16 avatars take 789 bytes (49 each with two belt items, M4-5,
			# #1218, the drunk byte, #1390, and the wheel pose byte, #1485): a knocked-down viewer's
			# snapshot holds its own avatar (the knockdown rework's KE5); the pinball's balls block
			# adds 30 (its flag, a count and two balls of a u16 id and a vec3, #1399, #1753).
			assert_int(each.cap).is_equal(NetKindTable.MAX_UNRELIABLE_PAYLOAD)
			assert_int(each.max_size()).is_equal(819)
		elif each.name == &"VoiceBatch":
			# The unreliable cap bounds it first (M5-4b): 101 frames of one byte fit, of more do not.
			assert_int(each.cap).is_equal(NetKindTable.MAX_UNRELIABLE_PAYLOAD)
			assert_int(4 + 1 + WireSchema.MAX_BATCH_FRAMES * 10).is_less_equal(each.cap)
			assert_int(4 + 1 + (WireSchema.MAX_BATCH_FRAMES + 1) * 10).is_greater(each.cap)
			assert_int(each.max_size()).is_greater(each.cap)
		elif each.name in OVER_CAP_AT_MAXIMA:
			assert_bool(each.content_sized).is_true()
			assert_int(each.max_size()).override_failure_message(message).is_greater(each.cap)
		elif each.name in UNDER_CAP_AT_MAXIMA:
			assert_int(each.max_size()).override_failure_message(message).is_less(each.cap)
		else:
			assert_int(each.cap).override_failure_message(message).is_equal(each.max_size())


func test_a_field_s_fixed_offset_counts_the_fixed_sizes_before_it() -> void:
	var schema := WireSchema.game(true)
	var batch := schema.row_named(&"VoiceBatch")
	# The tick (4 bytes), then the frames, whose size varies.
	assert_int(batch.fixed_offset("tick")).is_equal(0)
	assert_int(batch.fixed_offset("frames")).is_equal(-1)
	assert_object(batch.field_named("listener")).is_null()
	# Inside each frame's record: speaker (a peer, 4 bytes), seq (u16), strength (u8, #1392), then
	# the sized Opus bytes.
	var frame := batch.field_named("frames").element
	assert_int(frame.fixed_offset("speaker")).is_equal(0)
	assert_int(frame.fixed_offset("seq")).is_equal(4)
	assert_int(frame.fixed_offset("strength")).is_equal(6)
	assert_int(frame.fixed_offset("opus")).is_equal(-1)
	assert_int(frame.fixed_offset("listener")).is_equal(-1)
	assert_int(frame.parts[1].type).is_equal(WireField.Type.U16)
	assert_int(frame.parts[2].type).is_equal(WireField.Type.U8)
	assert_int(frame.parts[3].type).is_equal(WireField.Type.SIZED_OPUS)
	# Only a record has parts to place.
	assert_int(batch.field_named("tick").fixed_offset("tick")).is_equal(-1)
	assert_object(schema.row_named(&"VoiceDown")).is_null()
	# A wire-only slot takes its bytes but is no payload field: Raise is seq (u32), then target.
	var raise := schema.row_named(&"Raise")
	assert_int(raise.fixed_offset("target")).is_equal(4)
	assert_int(raise.fixed_offset("seq")).is_equal(-1)
	assert_object(raise.field_named("seq")).is_null()
	# Behind a field whose size varies, no offset holds for every payload.
	var probe := WireRow.new(
		200,
		&"Probe",
		NetKindTable.Direction.HOST_TO_CLIENT,
		NetKindTable.Lane.RELIABLE,
		64,
		[WireField.id("name"), WireField.of("count", WireField.Type.U16)]
	)
	assert_int(probe.fixed_offset("count")).is_equal(-1)


func test_content_sized_rows_are_the_ones_wire_budget_checks() -> void:
	var sized: Array[StringName] = []
	for each: WireRow in WireSchema.game(true).rows():
		if each.content_sized:
			sized.append(each.name)
	(
		assert_array(sized)
		. contains_exactly_in_any_order(
			[
				&"ChangeSettings",
				&"Welcome",
				&"SettingsChanged",
				&"PlayersPlaced",
				&"LoadMatch",
				&"Teammates",
				&"StationPlaced",
				&"ItemSpawned",
				&"HerbsDealt",
				&"ShotTaken",
			]
		)
	)


func test_the_game_kind_table_is_built_from_the_rows() -> void:
	var table := NetKindTable.game()
	var schema := WireSchema.game(OS.is_debug_build())
	for kind: int in range(NetKindTable.MIN_KIND, NetKindTable.MAX_KIND + 1):
		var each := schema.row(kind)
		assert_bool(table.has(kind)).override_failure_message(str(kind)).is_equal(each != null)
		if each == null:
			continue
		assert_int(table.lane_of(kind)).is_equal(each.lane)
		assert_int(table.payload_cap(kind)).is_equal(each.cap)
		assert_bool(table.allows(kind, true)).is_equal(each.direction == HOST_TO_CLIENT)
		assert_bool(table.allows(kind, false)).is_equal(each.direction == CLIENT_TO_HOST)


func test_debug_commands_exist_only_in_a_debug_builds_table() -> void:
	var release := WireSchema.game(false)
	var debug := WireSchema.game(true)
	for kind: int in range(WireSchema.FIRST_DEBUG, WireSchema.FIRST_EVENT):
		assert_object(release.row(kind)).is_null()
		assert_bool(release.kind_table().has(kind)).is_false()
	assert_str(str(debug.row(28).name)).is_equal("ForceRole")
	assert_str(str(debug.row(29).name)).is_equal("ForceClock")
	assert_int(debug.rows().size()).is_equal(release.rows().size() + 2)
	for each: WireRow in release.rows():
		var twin := debug.row(each.kind)
		assert_str(str(twin.name)).is_equal(str(each.name))
		assert_int(twin.cap).is_equal(each.cap)
		assert_int(twin.lane).is_equal(each.lane)
		assert_int(twin.direction).is_equal(each.direction)


## WireField.write_all counts the declared keys a payload holds (#1234): a key two fields of one
## row both fill would be counted twice and hide an undeclared one.
func test_no_row_declares_one_payload_key_twice() -> void:
	for each: WireRow in WireSchema.game(true).rows():
		var seen := {}
		for field: WireField in each.fields:
			for filled: String in field.keys():
				(
					assert_bool(seen.has(filled))
					. override_failure_message("%s declares %s twice" % [each.name, filled])
					. is_false()
				)
				seen[filled] = true


func test_every_row_has_a_field_and_no_field_names_a_seed() -> void:
	for each: WireRow in WireSchema.game(true).rows():
		assert_bool(each.fields.is_empty()).is_false()
		for field_name: String in _every_name(each.fields):
			(
				assert_bool(field_name.to_lower().contains("seed"))
				. override_failure_message("%s.%s" % [each.name, field_name])
				. is_false()
			)


func test_the_hello_row_is_frozen_byte_for_byte() -> void:
	var schema := WireSchema.game(false)
	var hello := schema.row(WireSchema.HELLO)
	assert_str(str(hello.name)).is_equal("Hello")
	assert_int(hello.direction).is_equal(CLIENT_TO_HOST)
	assert_int(hello.lane).is_equal(NetKindTable.Lane.RELIABLE)
	assert_int(hello.cap).is_equal(8192)
	var fields := {"version": 0x0102, "content": 0x1122334455667788, "name": "Ді", "key": "abc"}
	var payload := schema.encode(WireMessage.new(&"Hello", fields))
	# The version first (frozen); since protocol 10 (#550) the name: u8 length, then UTF-8; since
	# protocol 25 (#638) the return key, an id: u8 length, then ASCII.
	var expected := [0x02, 0x01, 0x88, 0x77, 0x66, 0x55, 0x44, 0x33, 0x22, 0x11]
	expected.append_array([4, 0xD0, 0x94, 0xD1, 0x96])
	expected.append_array([3, 0x61, 0x62, 0x63])
	assert_array(Array(payload)).is_equal(expected)
	# The name and the key are required: a Hello without one is refused, not sent short.
	var nameless := schema.write(WireMessage.new(&"Hello", {"version": 1, "content": 2}))
	assert_str(nameless.problem).is_equal("a missing field name")
	var keyless := schema.write(WireMessage.new(&"Hello", {"version": 1, "content": 2, "name": ""}))
	assert_str(keyless.problem).is_equal("a missing field key")


func test_the_rejected_row_is_frozen_byte_for_byte() -> void:
	var schema := WireSchema.game(false)
	var rejected := schema.row(WireSchema.REJECTED)
	assert_str(str(rejected.name)).is_equal("Rejected")
	assert_int(rejected.direction).is_equal(HOST_TO_CLIENT)
	assert_int(rejected.lane).is_equal(NetKindTable.Lane.RELIABLE)
	assert_int(rejected.cap).is_equal(37)
	var payload := schema.encode(
		WireMessage.new(&"Rejected", {"seq": 0x01020304, "reason": &"wrong_version"})
	)
	var expected := [0x04, 0x03, 0x02, 0x01, 13]
	expected.append_array(Array("wrong_version".to_ascii_buffer()))
	assert_array(Array(payload)).is_equal(expected)


func test_a_hello_of_another_version_decodes_to_its_version_alone() -> void:
	var schema := WireSchema.game(false)
	var longer := PackedByteArray()
	longer.resize(2)
	longer.encode_u16(0, WireSchema.VERSION + 1)
	for i: int in 300:
		longer.append(i % 256)
	var decoded := schema.decode(WireSchema.HELLO, longer)
	assert_object(decoded).is_not_null()
	assert_dict(decoded.fields).is_equal({"version": WireSchema.VERSION + 1})
	var bare := schema.decode(WireSchema.HELLO, longer.slice(0, 2))
	assert_dict(bare.fields).is_equal({"version": WireSchema.VERSION + 1})
	assert_object(schema.decode(WireSchema.HELLO, longer.slice(0, 1))).is_null()


func test_a_hello_of_this_version_is_decoded_strictly() -> void:
	var schema := WireSchema.game(false)
	var fields := {"version": WireSchema.VERSION, "content": 5, "name": "Dima", "key": KEY}
	var payload := schema.encode(WireMessage.new(&"Hello", fields))
	assert_int(payload.size()).is_equal(2 + 8 + 5 + 33)
	var decoded := schema.decode(WireSchema.HELLO, payload)
	assert_dict(decoded.fields).is_equal(fields)
	# The key decodes as a String (WireField.id(..., true)): a StringName is no key to core/.
	assert_int(typeof(decoded.fields["key"])).is_equal(TYPE_STRING)
	assert_object(schema.decode(WireSchema.HELLO, payload.slice(0, 9))).is_null()
	# The name's end, with no key after it.
	assert_object(schema.decode(WireSchema.HELLO, payload.slice(0, 15))).is_null()
	# The key's length promises more bytes than follow.
	assert_object(schema.decode(WireSchema.HELLO, payload.slice(0, payload.size() - 1))).is_null()
	var trailing := payload.duplicate()
	trailing.append(0)
	assert_object(schema.decode(WireSchema.HELLO, trailing)).is_null()
	# A key outside the id alphabet or longer than 32 bytes: the encoder refuses it, and so does the
	# decoder, written by hand.
	for bad: String in [KEY.to_upper(), KEY + "0"]:
		var bad_fields := fields.duplicate()
		bad_fields["key"] = bad
		assert_str(schema.write(WireMessage.new(&"Hello", bad_fields)).problem).is_not_empty()
		var bad_payload := payload.slice(0, 15)
		bad_payload.append(bad.length())
		bad_payload.append_array(bad.to_ascii_buffer())
		(
			assert_object(schema.decode(WireSchema.HELLO, bad_payload))
			. override_failure_message(bad)
			. is_null()
		)


func test_the_version_is_cores_protocol_version() -> void:
	assert_int(WireSchema.VERSION).is_equal(JoinRules.PROTOCOL_VERSION)


## core/'s highest item id (MatchState.add_item, the cooking ADR's CE3) is the wire's highest item.
func test_the_highest_item_id_is_the_wires() -> void:
	var bounds: Array = WireField.INT_BOUNDS[WireField.Type.ITEM]
	assert_int(MatchState.MAX_ITEM_ID).is_equal(bounds[1] as int)


## An optional field of a full-width type (#1753: PinballState's `skill_lane`, a maybe<u8>) writes
## none as all ones, reads it back as none, and takes values up to one below: the top as a value is
## refused, never cut to another number on the wire.
func test_an_optional_u8_writes_none_as_its_top_and_refuses_the_top_as_a_value() -> void:
	var fields: Array[WireField] = [WireField.maybe("lane", WireField.Type.U8)]
	for value: int in [-1, 0, 254]:
		var writer := WireWriter.new()
		var message := WireMessage.new(&"Probe", {})
		assert_str(WireField.write_all(fields, {"lane": value}, writer, message)).is_empty()
		assert_int(writer.bytes.size()).is_equal(1)
		var read := {}
		var reader := WireReader.new(writer.bytes)
		WireField.read_all(fields, reader, read, message)
		assert_bool(reader.failed).is_false()
		assert_int(read["lane"] as int).override_failure_message(str(value)).is_equal(value)
	var none := WireWriter.new()
	WireField.write_all(fields, {"lane": -1}, none, WireMessage.new(&"Probe", {}))
	assert_int(none.bytes[0]).is_equal(0xFF)
	for wrong: int in [255, 256]:
		var writer := WireWriter.new()
		var problem := WireField.write_all(
			fields, {"lane": wrong}, writer, WireMessage.new(&"Probe", {})
		)
		assert_str(problem).override_failure_message(str(wrong)).is_not_empty()


## Host text travels as ids plus arguments (#548): no row carries a sentence (TEXT or NOTE) that
## a client would show in the host's language.
func test_no_row_carries_free_text() -> void:
	for each: WireRow in WireSchema.game(true).rows():
		for field: WireField in _every_field(each.fields):
			(
				assert_bool(field.type in [WireField.Type.TEXT, WireField.Type.NOTE])
				. override_failure_message("%s.%s carries free text" % [each.name, field.name])
				. is_false()
			)


func _every_field(fields: Array[WireField]) -> Array[WireField]:
	var found: Array[WireField] = []
	for field: WireField in fields:
		found.append(field)
		found.append_array(_every_field(field.parts))
		for inner: WireField in [field.element, field.key]:
			if inner != null:
				found.append_array(_every_field([inner]))
	return found


func _every_name(fields: Array[WireField]) -> PackedStringArray:
	var found := PackedStringArray()
	for field: WireField in fields:
		found.append(field.name)
		found.append_array(field.flags)
		found.append_array(_every_name(field.parts))
		for inner: WireField in [field.element, field.key]:
			if inner != null:
				found.append_array(_every_name([inner]))
	return found


## A row declared twice is logged and the first stays (the assert is stripped in a release build).
func test_a_row_declared_twice_is_logged_and_the_first_stays() -> void:
	var errors := EngineErrors.new()
	errors.start()
	var first := WireSchema.game(true).rows()[0]
	var schema := WireSchema.new()
	schema._declare(first)
	var same_kind := WireRow.new(
		first.kind, &"twin", first.direction, first.lane, first.cap, first.fields
	)
	schema._declare(same_kind)
	var same_name := WireRow.new(
		first.kind + 1000, first.name, first.direction, first.lane, first.cap, first.fields
	)
	schema._declare(same_name)
	errors.stop()
	assert_int(errors.count()).is_equal(2)
	assert_int(schema.rows().size()).is_equal(1)
	assert_object(schema.row(first.kind)).is_same(first)
	assert_object(schema.row_named(&"twin")).is_null()
	assert_object(schema.row_named(first.name)).is_same(first)
	assert_object(schema.row(first.kind + 1000)).is_null()


## Two rows on one kind leave one of them out of the table (#1489: PrintStarted took GillFlipped's
## 92): the table holds every row the schema lists.
func test_no_row_of_the_schema_is_left_out_of_the_table() -> void:
	var listed := (
		WireSchema._intents()
		+ WireSchema._events()
		+ WireSchema._state_and_voice()
		+ WireSchema._debug_commands()
	)
	var kinds: Array[int] = []
	var names: Array[StringName] = []
	for each: WireRow in listed:
		(
			assert_bool(kinds.has(each.kind))
			. override_failure_message("%s repeats kind %d" % [each.name, each.kind])
			. is_false()
		)
		(
			assert_bool(names.has(each.name))
			. override_failure_message("%s is listed twice" % each.name)
			. is_false()
		)
		kinds.append(each.kind)
		names.append(each.name)
	assert_int(WireSchema.game(true).rows().size()).is_equal(listed.size())
