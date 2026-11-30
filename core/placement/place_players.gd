class_name PlacePlayers
extends RuleEffect
## Places every present player at a distinct random marker of `tag` (ARCHITECTURE §3.2, §9.4): a
## transition action of the deal (`round_player`) and of `End -> Lobby` (`lobby_player`). The
## markers come from the layout of the level being entered; players are taken in peer-id order
## and the markers are shuffled with the RNG purpose `rng_purpose`; with `ordered` (#599, the
## tutorial's deal) they are not: the i-th player stands on the i-th marker in level order (the
## host's player, peer 1, on the first) and nothing is drawn. Each placed player gets a new
## epoch, so claims still in flight from the old scene are dropped as stale, and faces its marker's
## facing (#1522; a marker with none leaves the player's own).
##
## Emits: StopBody (server) for a limp player's body (#1393), PlayersPlaced (everyone: positions
## are public), then a Correction per player (its marker's facing, Vector3.ZERO for none), in
## peer-id order (that player only: its new epoch). Demands: one `tag` marker per player.

## The spawn tag of the markers: `round_player` in the deal, `lobby_player` on `End -> Lobby`.
@export var tag: StringName
## The shuffle's RNG purpose; unused (and not required) when `ordered`.
@export var rng_purpose: StringName = &"spawns"
## Players in peer-id order onto the markers in level order, with no draw. False: the shuffle.
@export var ordered := false


func run(ctx: MatchContext) -> void:
	if ctx.layout == null:
		ctx.error("PlacePlayers: no layout for the level being entered")
		return
	var spots := ctx.layout.positions(tag)
	var peers := ctx.state.present_peers()
	if spots.size() < peers.size():
		ctx.error(
			"PlacePlayers: %d %s marker(s) for %d players" % [spots.size(), tag, peers.size()]
		)
		return
	var order := PackedInt32Array()
	if ordered:
		order.resize(spots.size())
		for i in spots.size():
			order[i] = i
	else:
		order = RngStreams.shuffled_indices(spots.size(), ctx.rng(rng_purpose))
	var placed: Dictionary[int, Vector3] = {}
	var facings: Dictionary[int, Vector3] = {}
	for i in peers.size():
		var player := ctx.state.players[peers[i]]
		player.position = spots[order[i]]
		# The marker's facing (#1522), none for a marker without one: the player keeps its own.
		facings[player.peer] = ctx.layout.facing_at(tag, order[i])
		if facings[player.peer] != Vector3.ZERO:
			player.facing = facings[player.peer]
		player.crouched = false
		player.sneaking = false
		# The placed player stands up from the chair or the wheel pose: its client learns it in its
		# SelfStatus (#1383, #1485).
		var was_posed := player.stand_up()
		# A limp body never outlasts a placement (#1393): StopBody frees the host's body.
		LifeRules.clear_limp(ctx, player, true)
		if player.sober() or was_posed:
			SelfStatusFeed.touch(ctx.state, player.peer)
		player.velocity = Vector3.ZERO
		player.new_epoch(ctx.tick)
		placed[player.peer] = player.position
	ctx.emit(PlayersPlacedEvent.new(placed))
	for peer: int in peers:
		var player := ctx.state.players[peer]
		ctx.emit(
			CorrectionEvent.new(peer, player.epoch, player.position, player.velocity, facings[peer])
		)


func emits() -> Array[Script]:
	return [StopBodyEvent, PlayersPlacedEvent, CorrectionEvent]


func add_demands(_settings: Dictionary[StringName, int], players: int, into: Demands) -> void:
	into.add_markers(tag, players)


func check(_mode: GameMode) -> PackedStringArray:
	var found := PackedStringArray()
	if tag.is_empty():
		found.append("PlacePlayers has no tag")
	if rng_purpose.is_empty() and not ordered:
		found.append("PlacePlayers has no rng_purpose")
	return found
