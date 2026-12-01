extends GdUnitTestSuite
## The public hit invariant of ScenarioInvariants (#1731; ARCHITECTURE §5, "invariants that do not
## trust the declarations"): a HitLanded only in a phase whose PhaseSpec.public_hits the mode sets,
## and only right after a Damaged of some health to the peer it names and a Swung, in the same
## tick. HitLanded is declared to everyone, so view_of accepts it anywhere: a rule that sent it
## where hits are not public, or for damage that is no strike (the ship zap, which would tell the
## carrier's health), would pass the bots without this check.

const P1 := FixtureLobbyHit.P1
const P2 := FixtureLobbyHit.P2
const P3 := FixtureLobbyHit.P3
const TICK := 7
const EVERYONE := [P1, P2, P3]


func _invariants(made: GameMode) -> ScenarioInvariants:
	var scenario := BotScenario.new()
	scenario.bots = 3
	return ScenarioInvariants.new(FixtureLobbyHit.armed(made, [P1, P2, P3]), scenario)


func _emitted(event: MatchEvent, to: Array, tick := TICK) -> EmittedEvent:
	return EmittedEvent.new(tick, event, PackedInt32Array(to), false)


func _found(invariants: ScenarioInvariants, damaged: int, tick := TICK, swung := true) -> String:
	var found := PackedStringArray()
	if swung:
		found.append_array(
			invariants.check_event(_emitted(SwungEvent.new(P1, Vector3.FORWARD), EVERYONE))
		)
	if damaged >= 0:
		found.append_array(
			invariants.check_event(_emitted(DamagedEvent.new(P2, damaged, 50000), [P2]))
		)
	found.append_array(invariants.check_event(_emitted(HitLandedEvent.new(P2), EVERYONE, tick)))
	return " ".join(found)


func test_a_public_hit_after_its_damage_has_no_problem() -> void:
	assert_str(_found(_invariants(FixtureLobbyHit.mode()), 5000)).is_empty()


func test_a_hit_landed_where_hits_are_not_public_is_a_problem() -> void:
	var made := FixtureLobbyHit.mode()
	made.find_phase(&"lobby").public_hits = false
	assert_str(_found(_invariants(made), 5000)).contains("whose hits are not public")


func test_a_hit_landed_with_no_damage_of_its_peer_is_a_problem() -> void:
	var invariants := _invariants(FixtureLobbyHit.mode())
	assert_str(_found(invariants, -1)).contains("with no Damaged")
	assert_str(_found(invariants, 0)).contains("with no Damaged")
	# A Damaged of an earlier tick does not cover a later HitLanded.
	assert_str(_found(invariants, 5000, TICK + 1)).contains("with no Damaged")


## #1731: a hit is a strike's; a HitLanded after a Damaged with no Swung (the ship zap's damage)
## is a problem: it would tell everyone whether the carrier stood above the health floor.
func test_a_hit_landed_with_no_swing_is_a_problem() -> void:
	var invariants := _invariants(FixtureLobbyHit.mode())
	assert_str(_found(invariants, 5000, TICK, false)).contains("with no Swung")
