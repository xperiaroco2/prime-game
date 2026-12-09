extends RefCounted
## Samples of every wire row for the codec's suites: core/'s own events (so a round trip compares
## with to_dict()), intents as MatchCommand args, the debug command, the snapshot and the voice
## frames. Also the strict comparison the suites use: `==` ignores Variant types (a String equals
## a StringName, a typed Dictionary an untyped one), so same() checks the types as well.

const ID_32 := "abcdefghijklmnopqrstuvwxyz_01234"
## The Hello sample's content hash (§4.3): any 64-bit number; this one needs all 8 bytes.
const CONTENT_HASH := -0x123456789ABCDEF
## A usable return key (#638, ReturnKey): 32 lowercase hex characters.
const KEY := "0123456789abcdef0123456789abcdef"


## One event of every class core/ sends to a peer, keyed by class name (ItemSpawned twice: a knife
## and a package, whose station and colour exist only then).
static func events() -> Dictionary[String, Array]:
	var found: Dictionary[String, Array] = {}
	found["RejectedEvent"] = [RejectedEvent.new(3, 0xFFFFFFFF, &"wrong_version")]
	var welcome := WelcomeEvent.new(3, Vector3(1.5, 0.0, -2.25), 7, Vector3(0, 0, 1))
	(
		welcome
		. roster
		. assign(
			[
				{
					"peer": 1,
					"name": "Player1",
					"ready": true,
					"colour": 0,
					"body": 0,
					"lips": 0,
					"detail": 0,
				},
				{
					"peer": 3,
					"name": "Діма 2",
					"ready": false,
					"colour": 9,
					"body": 1,
					"lips": 10,
					"detail": 3,
				},
			]
		)
	)
	welcome.settings = {&"tasks": 2, &"knives": 1, &"match_duration": 600}
	welcome.map = "res://levels/maps/test_map.tscn"
	welcome.phase = &"lobby"
	welcome.positions = {1: Vector3(0.1, 0.2, 0.3)}
	welcome.lobby_name = "Лобі Діми " + String.chr(0x1F600)
	welcome.items.assign(welcome_items())
	found["WelcomeEvent"] = [welcome]
	found["PlayerJoinedEvent"] = [
		PlayerJoinedEvent.new(0x7FFFFFFF, "Player12", Vector3.ONE, 9),
		PlayerJoinedEvent.new(4, "Ann " + String.chr(0x1F600), Vector3.ZERO, 0),
		PlayerJoinedEvent.new(7, "Ж".repeat(40), Vector3(-1.5, 0.25, 8.0), 9),
	]
	found["PlayerLeftEvent"] = [PlayerLeftEvent.new(5)]
	found["ReadyChangedEvent"] = [ReadyChangedEvent.new(5, true)]
	found["ProfileChangedEvent"] = [
		ProfileChangedEvent.new(0x7FFFFFFF, "Ж".repeat(40), 9),
		ProfileChangedEvent.new(2, "Ann " + String.chr(0x1F600), 0),
		ProfileChangedEvent.new(5, "Bea", 4, PlayerLooks.BODY_B, 10, 1),
	]
	found["SettingsChangedEvent"] = [_settings_changed()]
	found["PhaseChangedEvent"] = [
		PhaseChangedEvent.new(&"countdown", 4096), PhaseChangedEvent.new(&"end", -1)
	]
	found["CountdownCancelledEvent"] = [CountdownCancelledEvent.new(CountdownCancelledEvent.JOIN)]
	var spots: Dictionary[int, Vector3] = {9: Vector3(1, 2, 3), 2: Vector3(-1, 0, 4)}
	found["PlayersPlacedEvent"] = [PlayersPlacedEvent.new(spots)]
	var numbers: Dictionary[StringName, int] = {&"tasks": 3, &"knives": -2}
	found["LoadMatchEvent"] = [
		LoadMatchEvent.new(0xFFFFFFFF, "res://levels/maps/a-b.c.tscn", numbers)
	]
	found["PlayerLoadedEvent"] = [PlayerLoadedEvent.new(2)]
	found["RoundStartedEvent"] = [RoundStartedEvent.new(1234)]
	found["RoleAssignedEvent"] = [RoleAssignedEvent.new(2, &"dissident")]
	found["TeammatesEvent"] = [TeammatesEvent.new(&"dissident", PackedInt32Array([4, 2]))]
	found["StationPlacedEvent"] = [
		StationPlacedEvent.new(0, &"circle", Color(0.9, 0.1, 0.2, 1.0), Vector3(3, 0, 3))
	]
	found["ItemSpawnedEvent"] = [
		ItemSpawnedEvent.new(1, &"knife", Vector3(0, 1, 0)),
		ItemSpawnedEvent.new(0xFFFE, &"package", Vector3(2, 1, 0), 0xFFFE, Color.RED),
	]
	found["ItemPickedUpEvent"] = [
		ItemPickedUpEvent.new(2, 1), ItemPickedUpEvent.new(2, 0, 0xFFFE, 2)
	]
	found["ItemPlacedEvent"] = [ItemPlacedEvent.new(1, Vector3(0.5, 0.05, 0.5), &"put_down")]
	found["PackageDeliveredEvent"] = [PackageDeliveredEvent.new(3, 1)]
	found["ItemVanishedEvent"] = [ItemVanishedEvent.new(1), ItemVanishedEvent.new(0xFFFE)]
	found["ItemChangedEvent"] = [
		ItemChangedEvent.new(1, &"patty_fried"), ItemChangedEvent.new(0xFFFE, &"k")
	]
	found["OrderPostedEvent"] = [
		OrderPostedEvent.new(3, &"bun_white", &"patty_light", 0),
		OrderPostedEvent.new(0xFFFE, StringName(ID_32), StringName(ID_32), 254),
	]
	found["HerbsDealtEvent"] = [
		HerbsDealtEvent.new(
			PackedStringArray(["mint", "basil", "dill"]),
			PackedStringArray(["dill", "mint", "basil"])
		),
		HerbsDealtEvent.new(PackedStringArray(), PackedStringArray()),
	]
	found["TaskProgressEvent"] = [TaskProgressEvent.new(2, 0xFFFF)]
	found["SwungEvent"] = [SwungEvent.new(2, Vector3(0.6, 0, -0.8))]
	found["DamagedEvent"] = [DamagedEvent.new(2, 250, -0x80000000)]
	found["SelfStatusEvent"] = [
		SelfStatusEvent.new(2, 1000, 0x7FFFFFFF, false),
		SelfStatusEvent.new(2, 0, 0, true, 0xFFFFFFFF),
		SelfStatusEvent.new(2, 70, 400, true, 12, 255),
		SelfStatusEvent.new(2, 500, 250, false, 12, 3, true),
		SelfStatusEvent.new(2, 500, 250, false, 12, 3, false, WheelPoseCode.encode(5, 7)),
		SelfStatusEvent.new(2, 500, 250, false, 12, 0, false, 0xFF),
	]
	found["DiedEvent"] = [DiedEvent.new(2, Vector3(4, 0, 4))]
	found["KnockedDownEvent"] = [KnockedDownEvent.new(0xFFFE, Vector3(-2, 0.5, 3))]
	found["RespawnedEvent"] = [RespawnedEvent.new(0x7FFFFFFF, Vector3(20, 0, -22))]
	found["PrintStartedEvent"] = [PrintStartedEvent.new(0x7FFFFFFF, Vector3(20, 0, -2), 2.0)]
	found["RaiseStartedEvent"] = [RaiseStartedEvent.new(3, 0x7FFFFFFF)]
	found["RaiseStoppedEvent"] = [RaiseStoppedEvent.new(0x7FFFFFFF, 1)]
	found["RevivedEvent"] = [RevivedEvent.new(2)]
	found["OfferMadeEvent"] = [OfferMadeEvent.new(3, 0x7FFFFFFF)]
	found["OfferEndedEvent"] = [OfferEndedEvent.new(0x7FFFFFFF, 1)]
	found["SwappedEvent"] = [SwappedEvent.new(0x7FFFFFFF), SwappedEvent.new(2, 2)]
	found["TaskStateEvent"] = [
		TaskStateEvent.new(1, &"delivery", 0, 3), TaskStateEvent.new(0xFF, ID_32, 0xFFFF, 0xFFFF)
	]
	found["ZoneProgressEvent"] = [
		ZoneProgressEvent.new(0, 0, 1, false, 0),
		ZoneProgressEvent.new(0xFFFE, 0xFFFF, 0xFFFF, true, 0xFFFFFFFE),
	]
	found["ItemThrownEvent"] = [
		ItemThrownEvent.new(
			3, 2, Vector3(1.5, 1.6, -2.25), Vector3(0, 6, -8), Vector3(0, -9.8, 0), 4096
		),
		ItemThrownEvent.new(
			0xFFFE,
			0x7FFFFFFF,
			Vector3(-1e6, 1e-30, 1e30),
			Vector3(-40, 0.1, -0.0),
			Vector3(0, -40, 0),
			0xFFFFFFFE
		),
	]
	found["SwitchChangedEvent"] = [
		SwitchChangedEvent.new(2, true), SwitchChangedEvent.new(0xFFFE, false)
	]
	found["ButtonPressedEvent"] = [ButtonPressedEvent.new(1), ButtonPressedEvent.new(0xFFFE)]
	found["EngineProblemOpenedEvent"] = [
		EngineProblemOpenedEvent.new(1, PackedInt32Array([2]), 40),
		EngineProblemOpenedEvent.new(
			0xFFFF, PackedInt32Array([1, 2, 3, 4, 5, 6, 7, 0xFFFE]), 0xFFFFFFFE
		),
	]
	found["EngineProblemFixedEvent"] = [
		EngineProblemFixedEvent.new(1), EngineProblemFixedEvent.new(0xFFFF)
	]
	found["EngineBlastEvent"] = [EngineBlastEvent.new(1), EngineBlastEvent.new(3)]
	found["ShipZappedEvent"] = [ShipZappedEvent.new(1)]
	found["HitLandedEvent"] = [HitLandedEvent.new(1)]
	# #1760: a hit naming no ball, a save with no target, and the widest values the wire takes.
	found["PinballMomentEvent"] = [
		_moment(1, &"pop", -1, 100, []),
		_moment(2, &"", 3, 0, [&"saved"]),
		_moment(
			0xFFFFFFFF,
			StringName("t".repeat(32)),
			0xFFFF,
			999999999,
			[&"skill", &"combo", &"jackpot", &"multiball", &"saved"]
		),
	]
	found["GillFlippedEvent"] = [
		GillFlippedEvent.new(1, 0, true), GillFlippedEvent.new(0xFFFE, 4, false)
	]
	found["BreakerChainEvent"] = [
		BreakerChainEvent.new(1, PackedInt32Array([3]), 0, -1),
		BreakerChainEvent.new(0xFFFF, PackedInt32Array([1, 2, 3, 4, 5, 6, 7, 0xFFFE]), 7, 0),
		BreakerChainEvent.new(2, PackedInt32Array([3, 5]), 2, 0xFFFFFFFE),
	]
	found["CrystalChangedEvent"] = [
		CrystalChangedEvent.new(2, -1, CrystalProblem.EMPTY, -1, -1),
		CrystalChangedEvent.new(2, -1, CrystalProblem.EMPTY, 7, -1),
		CrystalChangedEvent.new(0xFFFE, 0xFFFE, CrystalProblem.CHARGING, 0xFFFE, 0xFFFFFFFE),
	]
	found["PinballStateEvent"] = [
		_pinball(0, -1, [false, false, false], [0, 0, 0], ""),
		_pinball(3, 2, [true, false, true], [1200, 2, 500], "Діма"),
		_pinball(
			0xFFFFFFFF, 0x7FFFFFFF, [true, true, true], [999999999, 9, 999999999], "P".repeat(80)
		),
		# #1753's goals: the lanes and the drops as bits, the skill shot's lane, the multiplier, the
		# last ball's bonus, and the dock, save and multiball flags; the widest values the wire takes.
		_pinball(
			5,
			1,
			[false, true, true, true, true, true],
			[0xFFFFFFFF, 255, 0xFFFFFFFF],
			"Ана",
			[0xFF, 254, 0xFF, 0xFF, 0xFFFFFFFF]
		),
		_pinball(
			6, 1, [true, false, true, true, false, false], [50, 3, 0], "", [0b101, 2, 0b011, 5, 900]
		),
	]
	found["MirrorPlacesEvent"] = [
		MirrorPlacesEvent.new(),
		MirrorPlacesEvent.new(PackedInt32Array([3, 7]), PackedInt32Array([2, 0x7FFFFFFF])),
		_mirror_full(),
	]
	found["LiftChangedEvent"] = [
		LiftChangedEvent.new(2, true, 40), LiftChangedEvent.new(0xFFFE, false, 0xFFFFFFFE)
	]
	found["PartNeededEvent"] = [
		PartNeededEvent.new(3, &"spark_plug"),
		PartNeededEvent.new(3, &""),
		PartNeededEvent.new(0xFFFE, StringName("p".repeat(32)))
	]
	found["FilmLoadedEvent"] = [FilmLoadedEvent.new(1, 2), FilmLoadedEvent.new(0xFFFE, 0xFFFE)]
	var rows: Array[Dictionary] = [
		{
			"peer": 2,
			"position": Vector3(1, 0, -2.5),
			"facing": Vector3.FORWARD,
			"downed": false,
			"crouched": true,
			"held_item": -1,
			"belt_item": 3,
			"belt_item2": -1,
		},
		{
			"peer": WireField.PEER_MAX,
			"position": Vector3(-0.0, 0, 5),
			"facing": Vector3.LEFT,
			"downed": true,
			"crouched": false,
			"held_item": 0xFFFE,
			"belt_item": -1,
			"belt_item2": 0xFFFD,
		},
	]
	var none: Array[Dictionary] = []
	found["ShotTakenEvent"] = [
		ShotTakenEvent.new(1, 2, 0, none), ShotTakenEvent.new(0xFFFE, 0xFFFE, 0xFFFF, rows)
	]
	found["BoothStepEvent"] = _booth_steps()
	found["BoothReplayEvent"] = _booth_replays()
	found["GrillLoadedEvent"] = [
		GrillLoadedEvent.new(3, 7, 220, 320),
		GrillLoadedEvent.new(0xFFFE, 0xFFFE, 0xFFFFFFFD, 0xFFFFFFFE),
	]
	found["IngredientPlacedEvent"] = [
		IngredientPlacedEvent.new(7, 4), IngredientPlacedEvent.new(0xFFFE, 0xFFFE)
	]
	found["BurgerPlatedEvent"] = [
		BurgerPlatedEvent.new(9, 4, &"bun_white", &"patty_beef", &"herb_mint"),
		BurgerPlatedEvent.new(
			0xFFFE,
			0xFFFE,
			StringName("b".repeat(32)),
			StringName("p".repeat(32)),
			StringName("h".repeat(32))
		),
	]
	found["BurgerServedEvent"] = [
		BurgerServedEvent.new(4, true), BurgerServedEvent.new(0xFFFE, false)
	]
	found["FitChangedEvent"] = [
		FitChangedEvent.new(1, 2, 40),
		FitChangedEvent.new(1, 0, 41),
		FitChangedEvent.new(0xFFFE, 0x7FFFFFFF, 0xFFFFFFFE)
	]
	found["PartFittedEvent"] = [PartFittedEvent.new(1, 2), PartFittedEvent.new(0xFFFE, 0xFFFE)]
	found["PhotoPrintedEvent"] = [
		PhotoPrintedEvent.new(7, 0), PhotoPrintedEvent.new(0xFFFE, 0xFFFF)
	]
	found["PhotoHungEvent"] = [
		PhotoHungEvent.new(7, 5, true), PhotoHungEvent.new(0xFFFE, 0xFFFE, false)
	]
	found["CorrectionEvent"] = [
		CorrectionEvent.new(2, 3, Vector3(1, 0, 1), Vector3(-0.0, 0, 5)),
		CorrectionEvent.new(2, 4, Vector3(1, 0, 1), Vector3.ZERO, Vector3(-0.6, 0, 0.8)),
	]
	found["MatchEndedEvent"] = [
		MatchEndedEvent.new(&"crew"),
		MatchEndedEvent.new(&"dissidents", &"time_up", {&"time": 600}),
		MatchEndedEvent.new(&"crew", StringName(ID_32), {}),
		# #1627: an aliens-only match that ran out of time names no side.
		MatchEndedEvent.new(&"", &"time_up_no_humans", {&"time": 300}),
	]
	found["DisconnectingEvent"] = [DisconnectingEvent.new(2, DisconnectingEvent.LOAD_DEADLINE)]
	return found


## BoothStep (#1396): each step, a FLASH with no row and one with every flag at its extremes.
static func _booth_steps() -> Array:
	var started := BoothStepEvent.new(1, 0, BoothStepEvent.STARTED)
	started.presser = WireField.PEER_MAX
	started.frames = 4
	started.countdown = 60
	started.gap = 40
	var empty := BoothStepEvent.new(0xFFFE, 0xFFFF, BoothStepEvent.FLASH)
	var flash := BoothStepEvent.new(3, 7, BoothStepEvent.FLASH)
	flash.frame = 3
	flash.record = [
		{
			"peer": 2,
			"colour": 0,
			"position": Vector3(18.5, 0, -9.5),
			"facing": Vector3.FORWARD,
			"crouched": true,
			"sneaking": false,
			"posed": true,
			"limp": false,
		},
		{
			"peer": WireField.PEER_MAX,
			"colour": 9,
			"position": Vector3(-0.0, 0.25, 5),
			"facing": Vector3.LEFT,
			"crouched": false,
			"sneaking": true,
			"posed": false,
			"limp": true,
		},
	]
	var printed := BoothStepEvent.new(3, 7, BoothStepEvent.PRINTED)
	printed.items = PackedInt32Array([1, 0xFFFE])
	var stopped := BoothStepEvent.new(3, 8, BoothStepEvent.STOPPED)
	return [started, empty, flash, printed, stopped]


## A running session's replay with no frames and no strips at the id extremes, and a print's with
## a frame left blank (#1474). The largest (booth_replay_at_maxima) is not a sample: the fuzz test
## changes every byte of every sample, and its 3890 bytes would take minutes.
static func _booth_replays() -> Array:
	var empty := BoothReplayEvent.new(WireField.PEER_MAX, 0xFFFE, 0xFFFF)
	var rows: Array[Dictionary] = (_booth_steps()[2] as BoothStepEvent).record
	var none: Array[Dictionary] = []
	var some := BoothReplayEvent.new(2, 3, 7)
	some.records = [rows, none]
	some.items = PackedInt32Array([1, 0xFFFE])
	return [empty, some]


## The largest BoothReplay the wire takes (wire_booth_replay_test's): WireSchema.MAX_BOOTH_FRAMES
## frames of MAX_PLAYERS rows with the flag extremes, and MAX_PLAYERS strips.
static func booth_replay_at_maxima() -> BoothReplayEvent:
	var full := BoothReplayEvent.new(WireField.PEER_MAX, 0xFFFE, 0xFFFF)
	for frame in WireSchema.MAX_BOOTH_FRAMES:
		var rows: Array[Dictionary] = []
		for peer in WireSchema.MAX_PLAYERS:
			var odd := (peer + frame) % 2 == 1
			(
				rows
				. append(
					{
						"peer": WireField.PEER_MAX - peer,
						"colour": 255 - peer,
						"position": Vector3(-1000.5, 2.25, 999.75),
						"facing": Vector3.BACK,
						"crouched": odd,
						"sneaking": not odd,
						"posed": odd,
						"limp": not odd,
					}
				)
			)
		full.records.append(rows)
	for k in WireSchema.MAX_PLAYERS:
		full.items.append(0xFFFE - k)
	return full


## Every intent as a client sends it: the args of its MatchCommand, and its seq.
static func intents() -> Array[WireMessage]:
	var settings := {&"tasks": 3, &"banned_task_types": PackedStringArray(["delivery"])}
	return [
		WireMessage.new(
			&"Hello",
			{"version": WireSchema.VERSION, "content": CONTENT_HASH, "name": "Діма", "key": KEY}
		),
		# A wire-valid id that is no usable key: core/ reads it as none (P7).
		WireMessage.new(
			&"Hello", {"version": WireSchema.VERSION, "content": 0, "name": "", "key": "zz"}
		),
		WireMessage.new(&"SetReady", {"ready": true}, 7),
		WireMessage.new(&"ChangeSettings", {"settings": settings}, 8),
		WireMessage.new(&"ChangeSettings", {"settings": {}, "lobby_name": "Діма's den"}, 13),
		WireMessage.new(&"ChangeSettings", {"settings": {}, "lobby_name": ""}, 14),
		WireMessage.new(
			&"ChangeSettings", {"settings": {}, "map": "res://levels/maps/test_map.tscn"}, 9
		),
		WireMessage.new(&"LoadAck", {"match_id": 2}, 10),
		WireMessage.new(&"MoveClaim", _claim()),
		WireMessage.new(&"MoveClaimReliable", _claim()),
		WireMessage.new(&"PickUp", {"item": 0}, 11),
		WireMessage.new(&"PutDown", {"facing": Vector3(0, 0, -1)}, 12),
		WireMessage.new(&"Use", {"facing": Vector3.ZERO}, 0xFFFFFFFF),
		WireMessage.new(&"ReturnToLobby", {}, 13),
		WireMessage.new(&"Raise", {"target": 0x7FFFFFFF}, 14),
		WireMessage.new(&"StopRaise", {}, 15),
		WireMessage.new(&"GiveUp", {}, 16),
		WireMessage.new(&"Swap", {}, 17),
		WireMessage.new(&"Draw", {"place": 2}, 17),
		WireMessage.new(&"Draw", {"place": 255}, 0xFFFFFFFF),
		WireMessage.new(&"Pose", {}, 17),
		WireMessage.new(&"HandOver", {"target": 2}, 17),
		WireMessage.new(&"HandOver", {"target": 0x7FFFFFFF}, 0xFFFFFFFF),
		WireMessage.new(&"TakeOffer", {"target": 2}, 17),
		WireMessage.new(&"TakeOffer", {"target": 0x7FFFFFFF}, 0xFFFFFFFF),
		WireMessage.new(&"CancelOffer", {}, 17),
		WireMessage.new(&"UseSecondary", {"facing": Vector3(0, 0, -1)}, 17),
		WireMessage.new(&"UseSecondary", {"facing": Vector3.ZERO}, 0xFFFFFFFF),
		WireMessage.new(&"Flippers", {"left": true, "right": false}, 17),
		WireMessage.new(&"Flippers", {"left": false, "right": true}, 0xFFFFFFFF),
		WireMessage.new(&"WheelPose", {"legs": 5, "arms": 7}, 17),
		WireMessage.new(&"WheelPose", {"legs": 0, "arms": 0}, 0),
		# WheelPoseInRange refuses it; the wire carries any byte.
		WireMessage.new(&"WheelPose", {"legs": 255, "arms": 255}, 0xFFFFFFFF),
		WireMessage.new(&"NextStage", {}, 18),
		WireMessage.new(&"NextStage", {}, 0xFFFFFFFF),
		WireMessage.new(
			&"SetProfile", {"name": "Діма", "colour": 9, "body": 0, "lips": 0, "detail": 0}, 19
		),
		WireMessage.new(
			&"SetProfile",
			{"name": "P".repeat(80), "colour": 255, "body": 255, "lips": 255, "detail": 255},
			0xFFFFFFFF
		),
		WireMessage.new(
			&"SetProfile", {"name": "", "colour": 0, "body": 0, "lips": 0, "detail": 0}, 20
		),
		WireMessage.new(
			&"SetProfile", {"name": "Bea", "colour": 4, "body": 1, "lips": 10, "detail": 0}, 21
		),
		WireMessage.new(&"Throw", {"facing": Vector3(0, 0.6, -0.8)}, 21),
		WireMessage.new(&"Throw", {"facing": Vector3(1e-30, 0, 0)}, 0xFFFFFFFF),
		WireMessage.new(&"Interact", {"station": 0, "item": -1}, 22),
		WireMessage.new(&"Interact", {"station": 0xFFFE, "item": -1}, 0xFFFFFFFF),
		WireMessage.new(&"Interact", {"station": -1, "item": 0}, 23),
		WireMessage.new(&"Interact", {"station": -1, "item": 0xFFFE}, 24),
		WireMessage.new(&"Interact", {"station": -1, "item": -1}, 25),
		WireMessage.new(&"Interact", {"station": 3, "item": 7}, 26),
	]


## ForceRole and ForceClock, which only a debug build's table has: set, then cleared.
static func debug_commands() -> Array[WireMessage]:
	return [
		WireMessage.new(&"ForceRole", {"role": "dissident"}, 1, 3),
		WireMessage.new(&"ForceRole", {"role": ""}, 2, 3),
		WireMessage.new(&"ForceClock", {"seconds": 40}, 3, 1),
		WireMessage.new(&"ForceClock", {"seconds": 0}, 0xFFFFFFFF, 0x7FFFFFFF),
	]


## A snapshot in the shape of Snapshots.for_peer's avatars, and the voice rows.
static func state_and_voice() -> Array[WireMessage]:
	var avatars := {
		2: _avatar(Vector3(1, 0, 1), false, false, -1, -1),
		5: _avatar(Vector3(-3, 1.5, 0), true, false, 0xFFFE, 0),
		7: _avatar(Vector3(4, 0, -4), false, true, 3, 0xFFFE, 0xFFFD, 255),
	}
	var frame := PackedByteArray()
	frame.resize(WireSchema.MAX_OPUS)
	frame.fill(0xFC)
	return [
		WireMessage.new(&"Snapshot", {"tick": 99, "avatars": avatars}),
		WireMessage.new(&"Snapshot", {"tick": 0, "avatars": {}}),
		WireMessage.new(
			&"Snapshot",
			{
				"tick": 7,
				"balls": _balls([{"ball": 1, "at": Vector3(0.25, 0, -1.5)}]),
				"avatars": avatars
			}
		),
		(
			WireMessage
			. new(
				&"Snapshot",
				{
					"tick": 8,
					"balls":
					_balls(
						[
							{"ball": 3, "at": Vector3(0.25, 0, -1.5)},
							{"ball": 0xFFFF, "at": Vector3(-0.3, 0.02, 0.6)},
						]
					),
					"avatars": {},
				}
			)
		),
		WireMessage.new(&"VoiceUp", {"seq": 0xFFFF, "opus": PackedByteArray([1])}),
		_batch(7, [{"speaker": 4, "seq": 0, "strength": 0, "opus": frame}]),
		_batch(0xFFFFFFFE, [] as Array[Dictionary]),
		_batch(
			7,
			[
				{
					"speaker": 0x7FFFFFFF,
					"seq": 0xFFFF,
					"strength": 255,
					"opus": PackedByteArray([1])
				},
				{"speaker": 2, "seq": 9, "strength": 128, "opus": frame.slice(0, 45)},
				{"speaker": 2, "seq": 10, "strength": 0, "opus": frame.slice(0, 2)},
			]
		),
	]


## A VoiceBatch (M5-4b): one poll's frames for one listener, each speaker, seq and bytes.
static func _batch(tick: int, frames: Array[Dictionary]) -> WireMessage:
	return WireMessage.new(&"VoiceBatch", {"tick": tick, "frames": frames})


## Every sample as a message: the events by their name and to_dict().
static func all_messages() -> Array[WireMessage]:
	var found: Array[WireMessage] = []
	for samples: Array in events().values():
		for event: MatchEvent in samples:
			found.append(WireMessage.new(event.event_name(), event.to_dict()))
	found.append_array(intents())
	found.append_array(debug_commands())
	found.append_array(state_and_voice())
	return found


## Welcome's item rows (#1404), one of each rest state: on the floor, in a hand at the highest
## place, locked at a station, on a belt; the highest item id and a 32-character kind among them.
static func welcome_items() -> Array[Dictionary]:
	var rows: Array[Dictionary] = [
		_welcome_item(5, &"tool", ItemState.Where.HAND, 0x7FFFFFFF, 2, Vector3(0.5, 1.0, -0.5)),
		_welcome_item(MatchState.MAX_ITEM_ID, &"mug", ItemState.Where.BELT, 1, 0, Vector3.ONE),
		_welcome_item(1, StringName(ID_32), ItemState.Where.GROUND, 0, 0, Vector3(-3, 0, 4.25)),
		_welcome_item(7, &"package", ItemState.Where.LOCKED, 0, 0, Vector3(2, 0.5, -2)),
	]
	return rows


static func _welcome_item(
	id: int, kind: StringName, where: ItemState.Where, holder: int, place: int, at: Vector3
) -> Dictionary:
	return {
		"item": id,
		"kind": kind,
		"where": where as int,
		"holder": holder,
		"place": place,
		"position": at,
	}


## Equal, with the same Variant types all the way down, typed containers typed alike.
static func same(a: Variant, b: Variant) -> bool:
	if typeof(a) != typeof(b):
		return false
	match typeof(a):
		TYPE_DICTIONARY:
			return _same_dictionaries(a as Dictionary, b as Dictionary)
		TYPE_ARRAY:
			return _same_arrays(a as Array, b as Array)
	return a == b


static func _same_dictionaries(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	if a.get_typed_key_builtin() != b.get_typed_key_builtin():
		return false
	if a.get_typed_value_builtin() != b.get_typed_value_builtin():
		return false
	for key: Variant in a:
		var match_key: Variant = null
		for other: Variant in b:
			if same(key, other):
				match_key = other
		if match_key == null or not same(a[key], b[match_key]):
			return false
	return true


static func _same_arrays(a: Array, b: Array) -> bool:
	if a.size() != b.size() or a.get_typed_builtin() != b.get_typed_builtin():
		return false
	for i: int in a.size():
		if not same(a[i], b[i]):
			return false
	return true


static func _settings_changed() -> SettingsChangedEvent:
	var demands := Demands.new(null)
	demands.add_markers(&"circle", 3)
	demands.add_markers(&"player", 10)
	demands.markers[&"package"] = 3
	demands.colours[&"circle"] = 3
	demands.palettes[&"circle"] = 8
	var layout := LevelLayout.new("res://levels/maps/test_map.tscn")
	layout.add_marker(&"circle", Vector3.ZERO)
	var numbers: Dictionary[StringName, int] = {&"tasks": 1, &"knives": 2}
	var sets: Dictionary[StringName, PackedStringArray] = {
		&"banned_task_types": PackedStringArray(["delivery", ID_32])
	}
	var problems: Array[HostText] = [
		HostText.of(
			HostText.PLAYERS_MANY, PackedStringArray(), {&"count": 1, &"min": 4, &"max": 10}
		),
		HostText.of(HostText.NO_LAYOUT),
		HostText.of(HostText.MARKERS, PackedStringArray(["circle"]), {&"need": 3, &"have": 1}),
		HostText.of(HostText.COLOURS, PackedStringArray([ID_32]), {&"need": 9, &"have": -8}),
		HostText.of(
			HostText.PLAYERS_FEW, PackedStringArray(), {&"count": 1, &"min": 4, &"max": 10}
		),
	]
	return SettingsChangedEvent.new(
		numbers,
		"res://levels/maps/test_map.tscn",
		11,
		demands,
		layout,
		problems,
		sets,
		"Dima's den"
	)


static func _claim() -> Dictionary:
	return {
		"epoch": 4,
		"client_tick": 0xFFFFFFFF,
		"position": Vector3(1.25, 0, -7),
		"velocity": Vector3(0, -9.8, 0),
		"facing": Vector3(0, 0, -1),
		"sprint": true,
		"moving": false,
		"on_floor": true,
		"crouched": false,
		"sneaking": true,
		"jumps": 0xFFFF,
		"sprint_ticks": 0xFFFFFFFF,
		"moved_ticks": 0,
	}


static func _avatar(
	at: Vector3,
	downed: bool,
	invulnerable: bool,
	held: int,
	belt: int,
	belt2: int = -1,
	drunk := 40
) -> Dictionary:
	return {
		"position": at,
		"velocity": Vector3(0.5, 0, 0),
		"facing": Vector3(1, 0, 0),
		"downed": downed,
		"invulnerable": invulnerable,
		"crouched": not (downed or invulnerable),
		"sneaking": invulnerable and not downed,
		"posed": not (downed or invulnerable),
		"limp": not (downed or invulnerable),
		"drunk": drunk,
		"wheel_pose": WheelPoseCode.encode(14, 14) if invulnerable and not downed else 0,
		"held_item": held,
		"belt_item": belt,
		"belt_item2": belt2,
	}


## The pinball's balls as the wire decodes a list of records (#1753): an Array[Dictionary].
static func _balls(entries: Array[Dictionary]) -> Array[Dictionary]:
	return entries


## A PinballMoment: its game, target (&"": none), ball (-1: none), points and the flags set.
static func _moment(
	game: int, target: StringName, ball: int, points: int, flags: Array[StringName]
) -> PinballMomentEvent:
	var made := PinballMomentEvent.new()
	made.game = game
	made.target = target
	made.ball = ball
	made.points = points
	for flag: StringName in flags:
		made.set(flag, true)
	return made


## A PinballState: its game, player, [left, right, in_play, dock_lit, saving, multiball] (the last
## three false when left out), [score, balls_left, best], best_name, and [lanes, skill_lane, drops,
## multiplier, bonus] (none, -1, none, 1, 0 when empty).
static func _pinball(
	game: int,
	player: int,
	flags: Array[bool],
	numbers: Array[int],
	best_name: String,
	goals: Array[int] = []
) -> PinballStateEvent:
	var made := PinballStateEvent.new()
	made.game = game
	made.player = player
	made.left = flags[0]
	made.right = flags[1]
	made.in_play = flags[2]
	made.score = numbers[0]
	made.balls_left = numbers[1]
	made.best = numbers[2]
	made.best_name = best_name
	if flags.size() > 3:
		made.dock_lit = flags[3]
		made.saving = flags[4]
		made.multiball = flags[5]
	if not goals.is_empty():
		made.lanes = goals[0]
		made.skill_lane = goals[1]
		made.drops = goals[2]
		made.multiplier = goals[3]
		made.bonus = goals[4]
	return made


## The largest MirrorPlaces the wire takes: WireSchema.MAX_MIRROR_PLACES places, the highest ids.
static func _mirror_full() -> MirrorPlacesEvent:
	var stations := PackedInt32Array()
	var peers := PackedInt32Array()
	for i in WireSchema.MAX_MIRROR_PLACES:
		stations.append(0xFFFE - i)
		peers.append(0x7FFFFFFF - i)
	return MirrorPlacesEvent.new(stations, peers)
