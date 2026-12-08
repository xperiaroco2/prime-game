class_name WirePinballRows
extends RefCounted
## The pinball's wire parts of WireSchema (ARCHITECTURE §4.3; #1398, #1399, #1753, #1760): the event
## rows PinballState (kind 94) and PinballMoment (102), and the Snapshot's ball block. Split out of
## wire_schema.gd at its line limit, as WireBoothRows; WireSchema lists the row in kind order and
## puts the block in the Snapshot.

## The balls in one Snapshot (the multiball's two).
const MAX_BALLS := 2
## PinballMoment's cap: game 4, has_target 1 and an id of up to 32 bytes behind its length byte,
## has_ball 1 and the ball 2, points 4, flags 1 (wire_schema_test checks every row's cap).
const MOMENT_CAP := 46


## The machine's whole state, to everyone on each change: the game, the seated player (none: -1),
## the flags, the score, the balls left, the goals (the lit lanes and the drops as bits, the skill
## shot's lane or none, the multiplier, the last ball's bonus), the best and its owner's name.
static func state() -> WireRow:
	var flags := PackedStringArray(["left", "right", "in_play", "dock_lit", "saving", "multiball"])
	return (
		WireRow
		. new(
			94,
			&"PinballState",
			NetKindTable.Direction.HOST_TO_CLIENT,
			NetKindTable.Lane.RELIABLE,
			107,
			[
				WireField.of("game", WireField.Type.U32),
				WireField.maybe("player", WireField.Type.PEER),
				WireField.bits(flags),
				WireField.of("score", WireField.Type.U32),
				WireField.of("balls_left", WireField.Type.U8),
				WireField.of("lanes", WireField.Type.U8),
				WireField.maybe("skill_lane", WireField.Type.U8),
				WireField.of("drops", WireField.Type.U8),
				WireField.of("multiplier", WireField.Type.U8),
				WireField.of("bonus", WireField.Type.U32),
				WireField.of("best", WireField.Type.U32),
				WireField.of("best_name", WireField.Type.NAME),
			]
		)
	)


## A moment of play, to everyone (#1760): the game, the target hit (`has_target`; none: a ball
## saved), the ball (`has_ball`; none: a hit naming no ball), the points it added, and the flags
## of the goals it made.
static func moment() -> WireRow:
	var flags := PackedStringArray(["skill", "combo", "jackpot", "multiball", "saved"])
	return (
		WireRow
		. new(
			102,
			&"PinballMoment",
			NetKindTable.Direction.HOST_TO_CLIENT,
			NetKindTable.Lane.RELIABLE,
			MOMENT_CAP,
			[
				WireField.of("game", WireField.Type.U32),
				WireField.when("has_target", [WireField.id("target")], {"target": &""}),
				WireField.when(
					"has_ball", [WireField.of("ball", WireField.Type.U16)], {"ball": -1}
				),
				WireField.of("points", WireField.Type.U32),
				WireField.bits(flags),
			]
		)
	)


## The Snapshot's balls (#1399, #1753): `has_balls`, then up to MAX_BALLS records of a ball's id
## (`ball`, the table's) and its table-local place (`at`); the key is absent with no ball.
static func balls() -> WireField:
	var entry := WireField.record(
		"", [WireField.of("ball", WireField.Type.U16), WireField.of("at", WireField.Type.VEC3)]
	)
	return WireField.when("has_balls", [WireField.list("balls", entry, MAX_BALLS)])
