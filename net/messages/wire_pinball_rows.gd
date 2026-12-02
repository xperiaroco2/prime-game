class_name WirePinballRows
extends RefCounted
## The pinball's wire parts of WireSchema (ARCHITECTURE §4.3; #1398, #1399, #1753): the event row
## PinballState (kind 94) and the Snapshot's ball block. Split out of wire_schema.gd at its line
## limit, as WireBoothRows; WireSchema lists the row in kind order and puts the block in the
## Snapshot.

## The balls in one Snapshot (the multiball's two).
const MAX_BALLS := 2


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


## The Snapshot's balls (#1399, #1753): `has_balls`, then up to MAX_BALLS records of a ball's id
## (`ball`, the table's) and its table-local place (`at`); the key is absent with no ball.
static func balls() -> WireField:
	var entry := WireField.record(
		"", [WireField.of("ball", WireField.Type.U16), WireField.of("at", WireField.Type.VEC3)]
	)
	return WireField.when("has_balls", [WireField.list("balls", entry, MAX_BALLS)])
