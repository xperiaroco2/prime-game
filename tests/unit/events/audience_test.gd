extends GdUnitTestSuite
## Audience (ARCHITECTURE §5): recipients evaluated against the state, and each event class's
## AUDIENCE_KIND agreeing with its audience().

const P1 := 1
const P2 := 2
const P3 := 3


func test_recipients_follow_the_state() -> void:
	var state := MatchState.new(1)
	for peer: int in [P3, P1, P2]:
		state.add_player(peer, "p%d" % peer)
	state.player(P2).role = &"dissident"
	state.player(P3).life = PlayerState.Life.DOWNED
	assert_array(Array(Audience.everyone().recipients(state))).is_equal([P1, P2, P3])
	assert_array(Array(Audience.of_role(&"dissident").recipients(state))).is_equal([P2])
	assert_array(Array(Audience.of_life(PlayerState.Life.DOWNED).recipients(state))).is_equal([P3])
	assert_array(Array(Audience.only(P2).recipients(state))).is_equal([P2])
	assert_array(Array(Audience.sender(P2).recipients(state))).is_equal([P2])
	assert_array(Array(Audience.server().recipients(state))).is_empty()
	state.player(P2).life = PlayerState.Life.LEFT
	assert_array(Array(Audience.everyone().recipients(state))).is_equal([P1, P3])
	assert_array(Array(Audience.of_role(&"dissident").recipients(state))).is_empty()
	assert_array(Array(Audience.only(P2).recipients(state))).is_empty()
	assert_array(Array(Audience.sender(P2).recipients(state))).is_empty()


func test_only_and_sender_never_name_a_peer_id_of_zero_or_less() -> void:
	var state := MatchState.new(1)
	state.add_player(P1, "p1")
	assert_array(Array(Audience.only(0).recipients(state))).is_empty()
	assert_array(Array(Audience.only(-1).recipients(state))).is_empty()
	assert_array(Array(Audience.sender(0).recipients(state))).is_empty()
	assert_array(Array(Audience.sender(-1).recipients(state))).is_empty()


func test_only_a_sender_reaches_a_peer_that_is_not_a_player() -> void:
	# The engineer's answer on #49: a connected non-player (no accepted Hello yet, or removed from
	# the roster) gets its Rejected through SENDER, and nothing through ONLY.
	var state := MatchState.new(1)
	assert_array(Array(Audience.only(9).recipients(state))).is_empty()
	assert_array(Array(Audience.sender(9).recipients(state))).is_equal([9])
	state.add_player(P1, "p1")
	state.remove_player(P1)
	assert_array(Array(Audience.only(P1).recipients(state))).is_empty()
	assert_array(Array(Audience.sender(P1).recipients(state))).is_equal([P1])


func test_each_event_class_declares_its_audience_kind() -> void:
	var events: Array[MatchEvent] = [
		PhaseChangedEvent.new(&"lobby", -1),
		PlayersPlacedEvent.new({}),
		CorrectionEvent.new(P1, 1, Vector3.ZERO, Vector3.ZERO),
		RejectedEvent.new(P1, 0, &"x"),
		WelcomeEvent.new(P1, Vector3.ZERO, 1),
		PlayerJoinedEvent.new(P1, "p1", Vector3.ZERO, 0),
		PlayerLeftEvent.new(P1),
		ReadyChangedEvent.new(P1, true),
		ProfileChangedEvent.new(P1, "p1", 3),
		SettingsChangedEvent.new({}, "", 0, Demands.new(null), null, []),
		CountdownCancelledEvent.new(CountdownCancelledEvent.JOIN),
		LoadMatchEvent.new(0, "", {}),
		PlayerLoadedEvent.new(P1),
		RefuseJoinsEvent.new(),
		AllowJoinsEvent.new(),
		DisconnectPeerEvent.new(P1),
		LaunchBodyEvent.new(P1, 1, Vector3.ZERO, Vector3.ZERO),
		StopBodyEvent.new(P1),
		DisconnectingEvent.new(P1, DisconnectingEvent.LOAD_DEADLINE),
		SelfStatusEvent.new(P1, 0, 0, false),
		ItemSpawnedEvent.new(1, &"package", Vector3.ZERO),
		StationPlacedEvent.new(1, &"circle", Color.RED, Vector3.ZERO),
		PackageDeliveredEvent.new(1, 1),
		ItemVanishedEvent.new(1),
		ItemChangedEvent.new(1, &"fried"),
		OrderPostedEvent.new(1, &"bun", &"patty", 0),
		HerbsDealtEvent.new(PackedStringArray(["mint"]), PackedStringArray(["mint"])),
		TaskProgressEvent.new(0, 1),
		ZoneProgressEvent.new(1, 0, 20, true, 0),
		SwitchChangedEvent.new(2, true),
		ButtonPressedEvent.new(1),
		LiftChangedEvent.new(2, true, 40),
		PartNeededEvent.new(3, &"spark_plug"),
		FilmLoadedEvent.new(1, 2),
		ShotTakenEvent.new(1, 2, 0),
		GrillLoadedEvent.new(1, 2, 200, 300),
		IngredientPlacedEvent.new(2, 1),
		BurgerPlatedEvent.new(3, 1, &"bun", &"patty", &"herb"),
		BurgerServedEvent.new(1, false),
		EngineProblemOpenedEvent.new(1, PackedInt32Array([2, 3]), 40),
		EngineProblemFixedEvent.new(1),
		EngineBlastEvent.new(1),
		GillFlippedEvent.new(1, 2, true),
		BreakerChainEvent.new(1, PackedInt32Array([3, 5]), 1, 40),
		CrystalChangedEvent.new(2, 4, CrystalProblem.CHARGING, 1, 200),
		PinballStateEvent.new(),
		PinballMomentEvent.new(),
		MirrorPlacesEvent.new(PackedInt32Array([1, 2]), PackedInt32Array([3, 4])),
		FitChangedEvent.new(1, 2, 40),
		PartFittedEvent.new(1, 3),
		PhotoPrintedEvent.new(4, 0),
		PhotoHungEvent.new(4, 5, true),
		OfferMadeEvent.new(P1, 2),
		OfferEndedEvent.new(P1, 2),
		ItemThrownEvent.new(1, P1, Vector3.ZERO, Vector3.FORWARD, Vector3.DOWN, 0),
		SwungEvent.new(P1, Vector3.FORWARD),
		DamagedEvent.new(P1, 1, 0),
		ShipZappedEvent.new(P1),
		HitLandedEvent.new(P1),
		DiedEvent.new(P1, Vector3.ZERO),
	]
	for event: MatchEvent in events:
		var declared: Variant = (event.get_script() as Script).get_script_constant_map().get(
			"AUDIENCE_KIND"
		)
		assert_int(event.audience().kind).is_equal(declared)
