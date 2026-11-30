extends GdUnitTestSuite
## The credit after a placement (#1727; ARCHITECTURE §7.1): it counts from the later of the
## placement's tick and the current phase's entry, not from the epoch's first claim. That claim may
## wait out a host stall (in the socket, or queued while the catch-up ticks run first) and be
## applied many ticks after the placement, and the client's next claim honestly covers that time;
## before #1727 the credit started at TICK_LEAD when the first claim was applied, so that claim was
## corrected (the playchecks' honest bots, joined right before the setup's stall). It counts only
## a host stall: TICK_LEAD plus the host ticks since the latest of the placement, the phase's entry
## and the last tick any command was applied on, at most MAX_TICK_CREDIT, its ticks paying their own
## stamina. A run_ticks with no command is a stall here; a first claim withheld while the others
## claim gains nothing.

const P1 := 1
## Host ticks between the placement and the first claim's apply: the playcheck's 2.65 s stall.
const STALL := 53


func test_a_stall_before_the_epochs_first_claim_is_applied_costs_no_correction() -> void:
	var game := FixtureMoves.in_round([P1])
	var player := game.state.player(P1)
	var at := player.position
	# The placement's own Correction (epoch 1) is no refusal: count from it.
	var seen := FixtureMoves.corrections(game, P1).size()
	assert_int(player.epoch_tick).is_equal(game.ticked_through() + 1)
	# The first claim, sent right after the placement, is applied after the stall's catch-up.
	FixtureModes.run_ticks(game, STALL)
	FixtureMoves.claim(game, P1, at, {"client_tick": 0})
	FixtureModes.run_ticks(game, 1)
	# The next covers the stall the client lived through.
	FixtureMoves.claim(game, P1, at, {"client_tick": STALL + 1})
	FixtureModes.run_ticks(game, 1)
	assert_int(FixtureMoves.corrections(game, P1).size()).is_equal(seen)
	assert_int(player.claim_tick).is_equal(STALL + 1)


func test_the_credit_is_the_lead_and_the_ticks_since_the_placement_exactly() -> void:
	for over: int in [0, 1]:
		var game := FixtureMoves.in_round([P1])
		var player := game.state.player(P1)
		var seen := FixtureMoves.corrections(game, P1).size()
		FixtureModes.run_ticks(game, STALL)
		var since := game.ticked_through() + 1 - player.epoch_tick
		FixtureMoves.claim(game, P1, player.position, {"client_tick": 0})
		# In the first claim's own tick: the lead and the ticks since the placement, less the one
		# tick the first claim covered.
		var covers := MovementRule.TICK_LEAD + since - 1 + over
		FixtureMoves.claim(game, P1, player.position, {"client_tick": covers})
		FixtureModes.run_ticks(game, 1)
		var refused := FixtureMoves.corrections(game, P1).size() - seen
		assert_int(refused).override_failure_message("over %d" % over).is_equal(over)


func test_the_credit_is_at_most_max_tick_credit() -> void:
	for over: int in [0, 1]:
		var game := FixtureMoves.in_round([P1])
		var player := game.state.player(P1)
		var seen := FixtureMoves.corrections(game, P1).size()
		FixtureModes.run_ticks(game, MovementRule.MAX_TICK_CREDIT + 100)
		FixtureMoves.claim(game, P1, player.position, {"client_tick": 0})
		var covers := MovementRule.MAX_TICK_CREDIT - 1 + over
		FixtureMoves.claim(game, P1, player.position, {"client_tick": covers})
		FixtureModes.run_ticks(game, 1)
		var refused := FixtureMoves.corrections(game, P1).size() - seen
		assert_int(refused).override_failure_message("over %d" % over).is_equal(over)


## A placement in a phase that takes no claims (the round's, in the Pregame) earns no credit
## before the next phase's entry: the credit counts from there.
func test_the_credit_counts_from_the_phase_entry_when_it_is_later() -> void:
	for over: int in [0, 1]:
		var game := FixtureMoves.in_round([P1])
		var player := game.state.player(P1)
		var seen := FixtureMoves.corrections(game, P1).size()
		FixtureModes.run_ticks(game, STALL)
		# The round entered 5 ticks ago, long after the placement.
		game.current_phase().entered_tick = game.ticked_through() - 5
		var since := game.ticked_through() + 1 - game.current_phase().entered_tick
		FixtureMoves.claim(game, P1, player.position, {"client_tick": 0})
		var covers := MovementRule.TICK_LEAD + since - 1 + over
		FixtureMoves.claim(game, P1, player.position, {"client_tick": covers})
		FixtureModes.run_ticks(game, 1)
		var refused := FixtureMoves.corrections(game, P1).size() - seen
		assert_int(refused).override_failure_message("over %d" % over).is_equal(over)


func test_an_unknown_placement_tick_gives_the_lead_alone() -> void:
	var game := FixtureMoves.in_round([P1])
	var player := game.state.player(P1)
	var at := player.position
	player.epoch_tick = -1
	var seen := FixtureMoves.corrections(game, P1).size()
	FixtureModes.run_ticks(game, STALL)
	FixtureMoves.claim(game, P1, at, {"client_tick": 0})
	FixtureMoves.claim(game, P1, at, {"client_tick": MovementRule.TICK_LEAD + 1})
	FixtureModes.run_ticks(game, 1)
	assert_int(FixtureMoves.corrections(game, P1).size()).is_equal(seen + 1)


## The ticks the credit covers pay their own stamina: a sprint through them is charged, not
## settled as standing still at the first claim.
func test_a_sprint_through_the_credited_ticks_pays_its_stamina() -> void:
	var game := FixtureMoves.in_round([P1])
	var player := game.state.player(P1)
	var rules := game.state.player_rules
	var full := Ticks.thousandths(rules.stamina)
	FixtureModes.run_ticks(game, STALL)
	FixtureMoves.claim(game, P1, player.position, {"client_tick": 0})
	FixtureModes.run_ticks(game, 1)
	assert_int(player.stamina).is_equal(full)
	var sprint := FixtureMoves.sprinting()
	sprint["client_tick"] = STALL
	FixtureMoves.claim(game, P1, player.position + Vector3(2, 0, 0), sprint)
	FixtureModes.run_ticks(game, 1)
	assert_int(player.claim_tick).is_equal(STALL)
	var ten_ticks := Ticks.per_tick(rules.sprint_cost_per_s) * 10
	assert_int(player.stamina).is_less(full - ten_ticks)


## A first claim withheld while the host applies others' commands each tick (no stall) gains
## nothing: the lead and the one tick since the last command.
func test_a_withheld_first_claim_gains_nothing_while_others_claim() -> void:
	const P2 := 2
	for over: int in [0, 1]:
		var game := FixtureMoves.in_round([P1, P2])
		var player := game.state.player(P1)
		var seen := FixtureMoves.corrections(game, P1).size()
		for i: int in STALL:
			FixtureMoves.step(game, P2, Vector3.ZERO)
		FixtureMoves.claim(game, P1, player.position, {"client_tick": 0})
		var covers := MovementRule.TICK_LEAD + over
		FixtureMoves.claim(game, P1, player.position, {"client_tick": covers})
		FixtureModes.run_ticks(game, 1)
		var refused := FixtureMoves.corrections(game, P1).size() - seen
		assert_int(refused).override_failure_message("over %d" % over).is_equal(over)
