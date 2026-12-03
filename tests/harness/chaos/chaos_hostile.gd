class_name ChaosHostile
extends RefCounted
## The "hostile but valid" chaos peer (ARCHITECTURE invariant 1: the host validates every intent):
## a player that plays the whole round as ChaosScenario's bot 4 and, on the same connection, sends
## what a modified client can, from a seeded RandomNumberGenerator, once its own SetReady is in:
## - intents the phase or the rules refuse whatever the timing (ChaosOracle), with fresh, repeated,
##   replayed and out-of-order seqs (seq is only echoed, §4.3), and a Hello with seq 0;
## - hostile MoveClaims (ChaosFrames.Claim; knocked down, walking ones too), at most one LATEST
##   message per frame with its bot's own claim, so the LATEST merge supersedes none;
## - malformed frames, fewer than ChaosFrames' limit within the host's window, so the host never
##   disconnects it (§4.5: 50 within 10 s), and debug kinds;
## - its synthetic voice in every phase and life state (frames the leak test can read), and one
##   burst past the voice bucket in the round and one past the reliable-intent bucket in the
##   countdown (§4.5: dropped and counted, no reply, no disconnect).
## - PickUps of items that rest far from it (out_of_reach, §9.4), some right after a claim that
##   teleports it next to the item, which the host corrects: reach is measured from the host's
##   last accepted position, never the claimed one (§7.1).
## Never an intent the rules could accept: SetReady only to the flag it has, GiveUp only outside the
## round or when dead, PickUp only of an item that does not exist or rests FAR_M away, PutDown,
## Use only in Loading (every hand hits where a phase takes it, #1437), PutDown and Throw (its
## facings: ChaosFrames.THROW_FACINGS) only with the empty hand its bot always
## has (it never picks anything up; Round takes Throw from the living since #646, so a Throw there
## is `empty_hand`), SetProfile with a new name and colour only while its client is in loading or
## pregame (the host cannot be back in the lobby then; the round ends in End and then the lobby)
## and else with its own (unchanged in the lobby, #551), Interact naming any id (on the
## greybox no target has an Interact rule: the Generator plays on the House alone, #800), nothing a
## race could turn into an action.

## Of each frame, the chance it sends something.
const ACT_CHANCE := 0.4
## Malformed messages it allows itself within the host's window: under HostSession.MALFORMED_LIMIT.
const MALFORMED_CAP := 40
## The bursts: past the intents bucket (100) and the voice bucket (500) of PeerBudget.
const BURST_INTENTS := 130
const BURST_VOICE := 530
## Voice frames it sends as soon as the silent pregame shows (#213), under the voice bucket so the
## round's burst still meets a full one: nobody may decode them.
const PREGAME_VOICE := 20
## How far an item it names in a PickUp rests from it at least: past the pick-up's 2 m and past
## the over-speed claim's SPEED_M, with a margin; only a carried item moves, and that one is
## unavailable.
const FAR_M := 8.0
## Of the PickUps of a far item, the share sent right after a claim next to it.
const NEAR_CLAIM_CHANCE := 0.5
## Its chaos voice frames count from here (LeakCheck.voice_frame's counter), apart from its bot's.
const VOICE_COUNTER := 500_000
## The name of its SetProfiles outside the lobby (#551); ChaosRun fails a player who has it.
const HACKED_NAME := "Hacked"
## The client phases in which the host is surely not in the lobby: a changed profile is refused. Not
## the round: a frame sent in its last moments could meet the host back in the lobby after End.
const NO_LOBBY_PHASES: Array[StringName] = [&"loading", &"pregame"]
## The keys its extra Hellos carry in turn (#639), none drawn from rng (its stream stays the
## seeds'): a malformed one, the honest bot's its join carried, another player's, and one no
## player holds. Each stays not_accepted, whatever it carries.
static var hello_keys: PackedStringArray = [
	"nokey",
	ScenarioBot.key_of(ChaosScenario.KEY_BOT),
	ScenarioBot.key_of(1),
	ScenarioBot.key_of(ChaosScenario.BOTS + 1),
]

var rng := RandomNumberGenerator.new()
## Returns true while it must send no claim (ChaosRun._hostile_quiet says when).
var quiet := Callable()
## Intent name -> how many it sent; the malformed shapes and claim shapes sent; for the report.
var sent: Dictionary[String, int] = {}
## The hostile MoveClaims that went out while its client knew it was alive in the round: ChaosRun
## fails a run with none, so a quiet rule (ChaosRun._hostile_quiet) cannot silence class 5 unseen.
var round_alive_claims := 0

var _client: BotClient
var _bot: ScenarioBot
var _schema: WireSchema
var _send_raw: Callable
var _budget: ChaosBudget
var _seqs: Array[int] = []
var _next_seq := ChaosFrames.CHAOS_SEQ
var _voice_counter := VOICE_COUNTER
var _claims := 0
var _intent_burst_done := false
var _hellos := 0
var _voice_burst_done := false
var _pregame_voice_done := false


## The chaos of `bot`, whose `client` runs on a chaos transport with `send_raw`; `budget` replays
## the host's malformed count for it (null over ENet: the cap is then kept by its own count).
func _init(
	bot: ScenarioBot,
	client: BotClient,
	schema: WireSchema,
	send_raw: Callable,
	budget: ChaosBudget,
	chaos_seed: int
) -> void:
	_bot = bot
	_client = client
	_schema = schema
	_send_raw = send_raw
	_budget = budget
	rng.seed = chaos_seed


## One frame at host time `now_usec`. `claimed`: its bot's client sent a MoveClaim this frame.
func act(now_usec: int, claimed: bool) -> void:
	if _client.is_ended() or not _client.is_welcomed() or not _is_ready():
		return
	var phase := _client.model.phase
	var life := _client.model.life_of(_bot.peer)
	if phase == &"countdown" and not _intent_burst_done:
		_intent_burst_done = true
		for _i in BURST_INTENTS:
			_send(ChaosFrames.message(_schema, Intents.RETURN_TO_LOBBY, {}, _fresh_seq()))
		return
	if phase == &"pregame" and not _pregame_voice_done:
		_pregame_voice_done = true
		for _i in PREGAME_VOICE:
			_voice()
		return
	if phase == &"round" and life == ClientModel.Life.ALIVE and not _voice_burst_done:
		_voice_burst_done = true
		for _i in BURST_VOICE:
			_voice()
		return
	if rng.randf() >= ACT_CHANCE:
		return
	var roll := rng.randf()
	if roll < 0.45:
		_refused(phase, life, claimed)
	elif roll < 0.65:
		if not claimed:
			_claim()
	elif roll < 0.85:
		_malformed(now_usec, claimed)
	else:
		for _i in rng.randi_range(1, 6):
			_voice()


func _is_ready() -> bool:
	var me: ClientModel.Member = _client.model.roster.get(_bot.peer)
	return me != null and me.ready


## A well-formed intent the rules refuse in `phase` for `life`, as its own client knows them; a
## copy of it now and then (a duplicate), with a fresh, repeated or lower seq. `claimed`: a
## MoveClaim already goes out in this frame.
func _refused(phase: StringName, life: ClientModel.Life, claimed: bool) -> void:
	var choices: Array[StringName] = [
		Intents.SET_READY,
		Intents.CHANGE_SETTINGS,
		Intents.RETURN_TO_LOBBY,
		Intents.LOAD_ACK,
		Intents.PICK_UP,
		Intents.PUT_DOWN,
		Intents.USE_SECONDARY,
		Intents.THROW,
		Intents.SWAP,
		Intents.DRAW,
		Intents.STOP_RAISE,
		Intents.RAISE,
		Intents.HELLO,
		Intents.NEXT_STAGE,
		Intents.SET_PROFILE,
		Intents.INTERACT,
		Intents.POSE,
		Intents.HAND_OVER,
		Intents.TAKE_OFFER,
		Intents.CANCEL_OFFER,
		Intents.FLIPPERS,
		Intents.WHEEL_POSE,
	]
	if phase == &"loading":
		# Every hand hits (#1437): a living Use in the lobby, the countdown or the round would
		# swing. Loading never takes it, nor the pregame that follows (no race into the round).
		choices.append(Intents.USE)
	if phase != &"round" or life == ClientModel.Life.DEAD:
		# Outside the round, or dead, nothing can turn a GiveUp into a death.
		choices.append(Intents.GIVE_UP)
	var intent := choices[rng.randi_range(0, choices.size() - 1)]
	var seq := _seq_for(intent)
	var args := _args_of(intent, phase)
	# PickUp's item only: Interact's (#770) may be none (-1) or NO_ITEM, which the model lacks.
	var item: int = args.get("item", ChaosOracle.NO_ITEM) if intent == Intents.PICK_UP else -1
	# Only a resting item is far (FAR_M): a carried one may be next to it, where a claim is a step.
	var resting := _client.model.items.has(item) and _client.model.items[item].rests()
	if resting and not claimed and rng.randf() < NEAR_CLAIM_CHANCE and not _quiet():
		_claim_at(ChaosFrames.Claim.NEAR_ITEM, _client.model.items[item].position)
	var packet := ChaosFrames.message(_schema, intent, args, seq)
	_send(packet)
	if rng.randf() < 0.15:
		_send(packet)


func _args_of(intent: StringName, phase: StringName) -> Dictionary:
	var args := {}
	match intent:
		Intents.SET_READY:
			args = {"ready": true}
		Intents.CHANGE_SETTINGS:
			args = {"settings": {"packages": 2}, "lobby_name": "Hacked"}
		Intents.LOAD_ACK:
			args = {"match_id": 1000 + rng.randi_range(0, 999)}
		Intents.PICK_UP:
			args = {"item": _item_to_pick()}
		Intents.PUT_DOWN, Intents.USE, Intents.USE_SECONDARY:
			args = {"facing": Vector3.FORWARD}
		Intents.THROW:
			var facings := ChaosFrames.THROW_FACINGS
			args = {"facing": facings[rng.randi_range(0, facings.size() - 1)]}
		Intents.INTERACT:
			args = _interact_args()
		Intents.RAISE:
			args = {"target": _raise_target()}
		Intents.HAND_OVER:
			# Its own bot never holds an item, so whom it names, itself, another player or a peer
			# that is no player, the answer is empty_hand (HoldsItem comes first, #1389).
			args = {"target": _raise_target() if rng.randf() < 0.8 else ChaosOracle.NO_ITEM}
		Intents.TAKE_OFFER:
			# Nobody offers its bot anything: no_offer, or bad_args naming itself (#1434).
			args = {"target": _raise_target() if rng.randf() < 0.8 else ChaosOracle.NO_ITEM}
		Intents.CANCEL_OFFER:
			# Its bot never offers: no_offer (Offering, #1434).
			args = {}
		Intents.FLIPPERS:
			# Its bot never sits at the pinball: not_seated (PinballSeated, #1398).
			args = {"left": rng.randf() < 0.5, "right": rng.randf() < 0.5}
		Intents.HELLO:
			args = {
				"version": WireSchema.VERSION,
				"content": 0,
				"name": "",
				"key": hello_keys[_hellos % hello_keys.size()]
			}
			_hellos += 1
		Intents.SET_PROFILE:
			args = _profile_args(phase)
		Intents.DRAW:
			# A place past the three (0..2) that the wire's byte still carries: no_such_place.
			args = {"place": rng.randi_range(PlayerState.PLACES, 255)}
		Intents.WHEEL_POSE:
			# A half pick: one index past every mode's lists (WheelPoseCode.MAX_COUNT..255), the other
			# any byte, so WheelPoseInRange answers no_such_pose and no pose is ever taken (#1485).
			var far := rng.randi_range(WheelPoseCode.MAX_COUNT, 255)
			var any := rng.randi_range(0, 255)
			args = {"legs": far, "arms": any} if rng.randf() < 0.5 else {"legs": any, "arms": far}
	return args


## SetProfile's args (#551): while its client is in a phase where the host cannot be in the lobby,
## half the time a new name and the next colour (not_accepted there, whatever the others hold);
## otherwise its own name and colour as its client knows them (unchanged in the lobby, not_accepted
## elsewhere), which no race can turn into a change: nobody else renames it.
func _profile_args(phase: StringName) -> Dictionary:
	var me: ClientModel.Member = _client.model.roster.get(_bot.peer)
	# The own look whole (#1738): the wire carries it; the chaos peers never change it.
	var look := {"body": me.body, "lips": me.lips, "detail": me.detail}
	if NO_LOBBY_PHASES.has(phase) and rng.randf() < 0.5:
		var hacked := {"name": HACKED_NAME, "colour": (me.colour + 1) % PlayerColours.COUNT}
		hacked.merge(look)
		return hacked
	var own := {"name": me.name, "colour": me.colour}
	own.merge(look)
	return own


## A chaos seq: mostly the next one; sometimes one sent before (replayed), or one below the last
## (out of order). Hello's is always 0 (its layout has none, §4.3).
func _seq_for(intent: StringName) -> int:
	if intent == Intents.HELLO:
		return 0
	var roll := rng.randf()
	if roll < 0.2 and not _seqs.is_empty():
		return _seqs[rng.randi_range(0, _seqs.size() - 1)]
	if roll < 0.3 and _next_seq > ChaosFrames.CHAOS_SEQ + 2:
		return _next_seq - 2
	return _fresh_seq()


func _fresh_seq() -> int:
	var seq := _next_seq
	_next_seq += 1
	_seqs.append(seq)
	return seq


## Interact's args (#770): a station id 0 to 9, an item (one its client knows, or NO_ITEM, which
## names nothing), both or neither (-1 is none). Round takes Interact from the living (#800), and
## Lobby and Countdown (#1388); on the greybox each is bad_args or nothing_to_do (no target there
## has an Interact rule), in the lobby the tap's and the pinball's are out_of_reach from afar
## (#1390, #1398), else not_accepted.
func _interact_args() -> Dictionary:
	var named := rng.randi_range(0, 3)
	var station := rng.randi_range(0, 9) if named & 1 else -1
	var item := -1
	if named & 2:
		var known: Array[int] = []
		for id: int in _client.model.items:
			known.append(id)
		known.append(ChaosOracle.NO_ITEM)
		item = known[rng.randi_range(0, known.size() - 1)]
	return {"station": station, "item": item}


## The item a PickUp names, as its client knows the items: one resting at least FAR_M from it
## (out_of_reach), one another player carries (unavailable: bot 1's knife, bot 2's package, so
## the two runs of class 8 name what the swapped players hold), or NO_ITEM; NO_ITEM when there is
## no such item.
func _item_to_pick() -> int:
	var far: Array[int] = []
	var carried: Array[int] = []
	for id: int in _client.model.items:
		var item: ClientModel.Item = _client.model.items[id]
		if item.holder != ClientModel.NO_HOLDER and item.holder != _bot.peer:
			carried.append(id)
		elif item.rests() and not item.delivered:
			if item.position.distance_to(_bot.position) > FAR_M:
				far.append(id)
	var roll := rng.randf()
	var pool: Array[int] = []
	if roll < 0.4:
		pool = far
	elif roll < 0.7:
		pool = carried
	if pool.is_empty():
		return ChaosOracle.NO_ITEM
	return pool[rng.randi_range(0, pool.size() - 1)]


## Whom a Raise names: any player of the roster, itself included. None of them is ever downed while
## the hostile may send a Raise (only bot 4 is knocked down, and then it may not), so the answer is
## not_downed whatever the target's hidden role: bots 1 and 3 swap roles between the two runs of
## class 8.
func _raise_target() -> int:
	var players: Array[int] = []
	for peer: int in _client.model.roster:
		players.append(peer)
	if players.is_empty():
		return _bot.peer
	return players[rng.randi_range(0, players.size() - 1)]


func _claim() -> void:
	var shape := rng.randi_range(0, ChaosFrames.RANDOM_CLAIMS - 1) as ChaosFrames.Claim
	# Knocked down, half of them walk a step a living walk could: the host takes only the look of
	# a knocked-down claim and corrects none (KE4).
	if _client.model.life_of(_bot.peer) == ClientModel.Life.DOWNED and rng.randf() < 0.5:
		shape = ChaosFrames.Claim.WALK
	if not _quiet():
		_claim_at(shape, _bot.position)


func _quiet() -> bool:
	return quiet.is_valid() and quiet.call()


func _claim_at(shape: ChaosFrames.Claim, at: Vector3) -> void:
	var packet := (
		ChaosFrames
		. claim(
			shape,
			_schema,
			_client.model.epoch,
			maxi(_client.last_claim_tick(), 0),
			at,
			_claims,
			# No direction: the host keeps the last facing (stored_facing), so a knocked-down claim it
			# takes the look of (KE4) changes nothing the honest bots decode.
			Vector3.ZERO
		)
	)
	_claims += 1
	var alive := _client.model.life_of(_bot.peer) == ClientModel.Life.ALIVE
	if _send(packet) and alive and _client.model.phase == &"round":
		round_alive_claims += 1


## A malformed frame, while the host's window holds fewer than MALFORMED_CAP of its own; never a
## second LATEST frame NetFrame accepts in a frame that has one (`claimed`), which the LATEST merge
## would supersede before the codec sees it.
func _malformed(now_usec: int, claimed: bool) -> void:
	if _budget != null and _budget.malformed_within(now_usec) >= MALFORMED_CAP:
		return
	if _budget == null and _count_of_malformed() >= MALFORMED_CAP:
		return
	var shape := rng.randi_range(0, ChaosFrames.Shape.size() - 1) as ChaosFrames.Shape
	var packet := ChaosFrames.malformed(shape, rng, _schema, _bot.peer)
	if claimed and packet.frame_valid and packet.lane == NetKindTable.Lane.LATEST:
		return
	_send(packet)


func _voice() -> void:
	var frame := LeakCheck.voice_frame(_bot.peer, _voice_counter)
	_voice_counter += 1
	var fields := {"seq": rng.randi_range(0, 0xFFFF), "opus": frame}
	_send(ChaosFrames.message(_schema, &"VoiceUp", fields))


## Over ENet (no replay of the host's window) it keeps under the cap for the whole run.
func _count_of_malformed() -> int:
	var count := 0
	for label: String in sent:
		if label.begins_with("malformed"):
			count += sent[label]
	return count


## Whether the packet went out.
func _send(packet: ChaosFrames.Packet) -> bool:
	if packet == null:
		push_error("chaos: the encoder refused a chaos message")
		return false
	if not (_send_raw.call(packet) as bool):
		return false
	sent[packet.label] = sent.get(packet.label, 0) + 1
	return true
