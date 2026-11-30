class_name Match
extends RefCounted
## The one match loop (ARCHITECTURE §3.1, §3.3, §9.2). It knows no game mode: it runs the one it
## is given, owns the MatchState, creates a fresh phase object on every phase entry, sends each
## accepted intent to the phase class, the movement rule or a rule, handles facts depth first,
## checks the win conditions, resolves outcomes through the mode's transition table, emits
## events with their recipients, and records everything it is given in the command log (while
## `recording`).
##
## server/ (and the tests) drive it: start(tick) once, then for every host tick first apply()
## each command stamped with that tick, in the order received, then tick(tick). Each of these is
## a step; after every step the first outcome reported in it moves the match on. The kills a step
## queues (LifeRules.kill_later) land once the command's dispatch, the phase's own timers or each
## tick system has finished, before the step's win check, and never after its outcome (RE17).

## A chain of facts deeper than this is a bug (§9.2).
const MAX_FACT_DEPTH := 16
## A step that moves through more phases than this is a bug (a cycle of rows on entry).
const MAX_TRANSITIONS_PER_STEP := 16
## The outcome of a win condition; its argument is the side.
const WON := &"won"

var mode: GameMode
var state: MatchState
## The host's content hash (§4.3, E1): its game mode's ContentHash combined with the SHA-256 of
## every level file the mode names and of every scene and resource those levels reach (#118),
## which server/ computes; each Hello's `content` must equal it.
var content_hash := 0
var command_log: CommandLog
## Why the mode was refused (ModeCheck, §9.1), each problem once; empty when it runs.
var refusals := PackedStringArray()
## ModeCheck's warnings (a role-owned rule with a public event, §9.2).
var warnings := PackedStringArray()
## Errors and dropped outcomes while running, in order; each is also logged, in every build.
var diagnostics := PackedStringArray()
## Records each peer's snapshot and speakers per tick for view_of() (tests, the leak test). Off
## by default: on, a 10-player, 10-minute match at 20 Hz keeps about 1 GiB.
var keep_history := false
## Keeps what a replay needs (§3.3, §4.5.10): every command and every WorldQuery answer in
## command_log, and every event after take_outbox() handed it out (emitted()). On by default (the
## tests, Match.replay, the bots and the leak check); HostSession turns it off where no replay is
## written (a release build, a host that skips its replay). Off, the log keeps its header (seed,
## mode, layouts, ticks) and nothing that grows with time, and emitted() holds only the events
## take_outbox() has not handed out yet, unless keep_history keeps them for view_of(). Turning it
## off drops what was kept; it never comes back on: a log with a gap does not replay.
var recording := true:
	set(value):
		if value == recording:
			return
		if value:
			record_error("recording: it cannot come back on; the log has a gap")
			return
		recording = false
		_world = _given_world
		command_log.commands.clear()
		command_log.world_answers.clear()
		if not keep_history:
			_emitted = _emitted.slice(_outbox_from)
			_outbox_from = 0

## The WorldQuery Match was given; _world wraps it in a RecordingWorldQuery while `recording`.
var _given_world: WorldQuery
var _world: WorldQuery
var _layouts: Dictionary[String, LevelLayout] = {}
var _movement := MovementRule.new()
var _phase: Phase
var _phase_spec: PhaseSpec
var _started := false
var _now := 0
var _ticked_through := -1
## The tick of the commands applied last, and the last earlier tick any command was applied on (-1
## before any): a host stall applies none, so MovementRule's credit after a placement counts it
## from there (#1727).
var _apply_tick := -1
var _applied_before := -1
var _in_tick := false
## True while a row's actions and the old phase's exit run: no outcome may be reported then.
var _in_transition := false
## Errors recorded while a row's actions and the old phase's exit ran (row_error_count()).
var _row_errors := 0
var _step_has_outcome := false
var _step_outcome: StringName
var _step_argument: Variant
## The id of the win condition that reported this step's `won` (_check_wins), else empty: the
## row's MatchContext.outcome_reason (#548).
var _step_reason: StringName
var _fact_chain: Array[StringName] = []
var _emitted: Array[EmittedEvent] = []
var _outbox_from := 0
## Peer -> {tick: snapshot}.
var _snapshots: Dictionary[int, Dictionary] = {}
## Peer -> {tick: PackedInt32Array of speakers}.
var _speakers: Dictionary[int, Dictionary] = {}
## Peer -> {tick: voice_effects_for(peer)}, only the ticks with an effect (#1392).
var _effects: Dictionary[int, Dictionary] = {}


## A match of `game_mode`, seeded by the session seed, asking `world` its geometry, with the
## layouts of the mode's levels by path (§9.1), and the host's content hash that every joiner's
## Hello must carry (§4.3, E1). A mode with errors is refused: see `refusals`.
func _init(
	game_mode: GameMode,
	session_seed: int,
	world: WorldQuery,
	layouts: Dictionary[String, LevelLayout],
	host_content_hash: int = 0
) -> void:
	mode = game_mode
	state = MatchState.new(session_seed)
	content_hash = host_content_hash
	command_log = CommandLog.new()
	command_log.session_seed = session_seed
	command_log.content_hash = host_content_hash
	command_log.layouts = layouts.duplicate()
	_layouts = layouts.duplicate()
	_given_world = world
	_world = RecordingWorldQuery.new(world, command_log)
	if mode == null:
		refusals.append("no game mode")
		return
	command_log.mode_path = mode.resource_path
	command_log.mode_hash = ContentHash.of(mode)
	var check := ModeCheck.run(mode)
	refusals = check.errors
	# The second part of the check (§9.1): the mode against the layouts handed in (2b).
	refusals.append_array(LayoutCheck.run(mode, _layouts))
	warnings = check.warnings
	for warning: String in warnings:
		push_warning("match: %s" % warning)
	state.settings = mode.default_settings()
	state.player_rules = mode.player_rules
	state.map = mode.default_map()


## Replays a recorded match (§3.3): the same mode, seed, layouts, commands and ticks, with the
## recorded WorldQuery answers. Refused, with nothing run, when the mode's content hash differs.
## A replay that asked other questions than the recorded ones, or left answers unread, diverged:
## it says so in `diagnostics`.
static func replay(recorded: CommandLog, game_mode: GameMode) -> Match:
	var world := ReplayWorldQuery.new(recorded.world_answers)
	var replayed := Match.new(
		game_mode, recorded.session_seed, world, recorded.layouts, recorded.content_hash
	)
	if replayed.command_log.mode_hash != recorded.mode_hash:
		replayed.refusals.append(
			(
				"replay: the content of %s differs from the recorded %s (hash %d, recorded %d)"
				% [
					replayed.command_log.mode_path,
					recorded.mode_path,
					replayed.command_log.mode_hash,
					recorded.mode_hash
				]
			)
		)
		return replayed
	if not replayed.start(recorded.start_tick):
		return replayed
	for command: MatchCommand in recorded.commands:
		while replayed.ticked_through() < command.tick - 1:
			replayed.tick(replayed.ticked_through() + 1)
		replayed.apply(MatchCommand.from_dict(command.to_dict()))
	while replayed.ticked_through() < recorded.ticked_through:
		replayed.tick(replayed.ticked_through() + 1)
	if world.diverged or world.unread() > 0:
		replayed.record_error(
			(
				"replay: diverged from the recorded WorldQuery answers (%d left unread)"
				% world.unread()
			)
		)
	return replayed


## Enters the mode's first phase on `at_tick`: the "(start)" row. False when refused.
func start(at_tick: int) -> bool:
	if not refusals.is_empty():
		push_error("match: the game mode is refused: %s" % "; ".join(refusals))
		return false
	if _started:
		record_error("start: the match has started already")
		return false
	_started = true
	_now = at_tick
	_ticked_through = at_tick - 1
	command_log.start_tick = at_tick
	command_log.ticked_through = _ticked_through
	_begin_step()
	_world.use_level(_level_path(mode.find_phase(mode.first_phase)))
	_enter_phase(mode.first_phase)
	_finish_step()
	return true


## The last tick before the current commands' on which any command was applied, or -1 (#1727).
func applied_before() -> int:
	return _applied_before


## One command, stamped with the next tick to run: an intent or a server command. False when it
## cannot be applied (not started, or the wrong tick); a rejected intent still returns true.
## The command log keeps `command` itself (while `recording`): never change it after this call.
func apply(command: MatchCommand) -> bool:
	if not _started:
		record_error("apply: the match has not started")
		return false
	if command.tick != _ticked_through + 1:
		record_error(
			(
				"apply: %s is stamped with tick %d, the next tick is %d"
				% [command.kind, command.tick, _ticked_through + 1]
			)
		)
		return false
	_now = command.tick
	if _now != _apply_tick:
		_applied_before = _apply_tick
		_apply_tick = _now
	if recording:
		command_log.commands.append(command)
	_begin_step()
	_dispatch(command)
	_settle_kills()
	_finish_step()
	# A rule that read a field its intent does not declare is a bug a test must see (§4.4).
	for key: String in command.undeclared_reads:
		record_error(
			(
				"%s from peer %d: a rule read field %s, which Intents.FIELDS does not declare"
				% [command.kind, command.peer, key]
			)
		)
	command.undeclared_reads.clear()
	return true


## Runs tick `at_tick`, which must be the next one (§3.3): the phase's own timers, its tick
## systems in order, then the match clock if the phase's clock runs, then the SelfStatus of each
## player whose own numbers changed in the tick.
func tick(at_tick: int) -> bool:
	if not _started:
		record_error("tick: the match has not started")
		return false
	if at_tick != _ticked_through + 1:
		record_error("tick: tick %d, the next tick is %d" % [at_tick, _ticked_through + 1])
		return false
	_now = at_tick
	_in_tick = true
	_begin_step()
	_phase.on_tick(_context("phase %s" % _phase_spec.id))
	_settle_kills()
	for system: TickSystem in _phase_spec.tick_systems:
		system.run(_context("tick system of phase %s" % _phase_spec.id))
		_settle_kills()
	if _phase_spec.clock_runs and state.clock_ticks_left > 0:
		state.clock_ticks_left -= 1
		if state.clock_ticks_left == 0 and not state.clock_ended:
			state.clock_ended = true
			raise_fact(Fact.new(Facts.CLOCK_ENDED))
			_settle_kills()
	_finish_step()
	# SelfStatus goes out on change, at most once per tick, with the tick's final numbers (§4.2).
	SelfStatusFeed.flush(_context("self status"))
	_ticked_through = at_tick
	command_log.ticked_through = at_tick
	_in_tick = false
	_record_views(at_tick)
	return true


## The last tick run.
func ticked_through() -> int:
	return _ticked_through


## The current phase's id.
func phase_id() -> StringName:
	return _phase_spec.id if _phase_spec != null else &""


## The current phase object (for tests and server/'s inspection; parts get a MatchContext).
func current_phase() -> Phase:
	return _phase


## The layout of the level at `path`, as handed in on creation, or null. The lobby's fit check
## reads the chosen map's (2b); parts get theirs through MatchContext.
func layout(path: String) -> LevelLayout:
	return _layouts.get(path)


## Every event emitted so far, in order, with its recipients; with `recording` and keep_history
## both off, only those take_outbox() has not handed out yet.
func emitted() -> Array[EmittedEvent]:
	return _emitted.duplicate()


## The events emitted since the last call: what server/ sends next, one message per recipient.
## With `recording` and keep_history both off, Match keeps none of them once handed out.
func take_outbox() -> Array[EmittedEvent]:
	var batch := _emitted.slice(_outbox_from)
	if recording or keep_history:
		_outbox_from = _emitted.size()
	else:
		_emitted.clear()
		_outbox_from = 0
	return batch


## What `peer` is entitled to now: its snapshot, or empty when the phase sends none (§5). It holds
## the avatars and the pinball's ball while one is on the table (`ball`, #1399), all the host sends
## (items are not on the wire, E3); the history view_of() reads keeps the items and the bodies too
## (Snapshots.for_peer, #1198).
func snapshot_for(peer: int) -> Dictionary:
	if _phase_spec == null or not _phase_spec.snapshots or not state.is_present(peer):
		return {}
	return Snapshots.sent(state, peer, _ticked_through)


## The speakers `listener` may hear now (§6).
func speakers_for(listener: int) -> PackedInt32Array:
	if _phase_spec == null or _phase_spec.voice_rule == null:
		return PackedInt32Array()
	return _phase_spec.voice_rule.speakers_of(state, listener)


## The effects of the speakers `listener` may hear now (#1392, §6): speaker -> strength (1 to
## VoiceRule.MAX_STRENGTH), only for a heard speaker whose voice sounds drunk
## (VoiceRule.effects_of).
func voice_effects_for(listener: int) -> Dictionary[int, int]:
	if _phase_spec == null or _phase_spec.voice_rule == null:
		var none: Dictionary[int, int] = {}
		return none
	return _phase_spec.voice_rule.effects_of(state, listener)


## Each present player's voice strength now (#1392): speaker -> 1 to VoiceRule.MAX_STRENGTH, a
## strength 0 left out. The host's relay stamps each frame it routes with its speaker's entry, so a
## listener gets a strength only on a frame it hears (voice_effects_for is that per listener).
func voice_strengths() -> Dictionary[int, int]:
	var found: Dictionary[int, int] = {}
	if _phase_spec == null or _phase_spec.voice_rule == null:
		return found
	for speaker: int in state.present_peers():
		var strength := _phase_spec.voice_rule.effect_strength(state, speaker)
		if strength > 0:
			found[speaker] = strength
	return found


## Everything an honest client of `peer` can know (§5): its events in order, its snapshots, its
## speakers per tick and their effects (#1392).
func view_of(peer: int) -> PeerView:
	var view := PeerView.new(peer)
	for emitted_event: EmittedEvent in _emitted:
		if emitted_event.recipients.has(peer):
			view.events.append(emitted_event.event)
	var snapshots: Dictionary = _snapshots.get(peer, {})
	for at_tick: int in snapshots:
		view.snapshots[at_tick] = snapshots[at_tick]
	var speakers: Dictionary = _speakers.get(peer, {})
	for at_tick: int in speakers:
		view.speakers[at_tick] = speakers[at_tick]
	var effects: Dictionary = _effects.get(peer, {})
	for at_tick: int in effects:
		view.effects[at_tick] = effects[at_tick]
	return view


## Emits `event` now, to the recipients its audience names against the current state (§5).
## Parts call MatchContext.emit().
func emit_event(event: MatchEvent) -> void:
	var audience := event.audience()
	var directive := audience.kind == Audience.Kind.SERVER
	_emitted.append(EmittedEvent.new(_now, event, audience.recipients(state), directive))


## Handles a fact at once, depth first (§9.2): the mode's reactions (every one on the fact, in data
## order), then each task type's check
## in the mode's order, then the win conditions. Parts call MatchContext.raise_fact().
func raise_fact(fact: Fact) -> void:
	if _fact_chain.size() >= MAX_FACT_DEPTH:
		record_error(
			(
				"a chain of more than %d facts, stopped at %s: %s"
				% [MAX_FACT_DEPTH, fact.name, " > ".join(_fact_chain)]
			)
		)
		return
	_fact_chain.append(fact.name)
	for rule: Rule in mode.reactions:
		if rule.trigger == fact.name:
			var ctx := _context("reaction on %s of the mode" % fact.name)
			ctx.fact = fact
			RuleRunner.run(rule, ctx)
	for type: TaskType in mode.task_types:
		var ctx := _context("task type %s on %s" % [type.id, fact.name])
		ctx.fact = fact
		type.on_fact(ctx)
	_check_wins()
	_fact_chain.pop_back()


## Records `outcome` as this step's, unless the step has one already (§3.1): then it is dropped
## and logged, and when `sender`'s intent reported it, the sender gets `outcome_dropped`. Parts
## call MatchContext.report_outcome().
func report_outcome(outcome: StringName, argument: Variant, sender: MatchCommand) -> void:
	if _in_transition:
		# The row is already moving the match on; an outcome now would be taken as the next
		# phase's (a row action raising a fact that re-reports `won`, say).
		record_error("outcome %s reported during the row actions of %s" % [outcome, phase_id()])
		return
	if _step_has_outcome:
		var message := (
			"dropped: outcome %s of phase %s, because %s was reported first in this step"
			% [outcome, phase_id(), _step_outcome]
		)
		diagnostics.append(message)
		push_warning("match: %s" % message)
		# Rejected answers intents only (§4.2): a dropped outcome of PeerConnected is only logged.
		if sender != null and Intents.ALL.has(sender.kind):
			emit_event(RejectedEvent.new(sender.peer, sender.seq, RejectReasons.OUTCOME_DROPPED))
		return
	_step_has_outcome = true
	_step_outcome = outcome
	_step_argument = argument


## Whether the current step already has an outcome (MatchContext.step_has_outcome).
func step_has_outcome() -> bool:
	return _step_has_outcome


## Logs an error in every build and keeps it in `diagnostics`.
func record_error(message: String) -> void:
	diagnostics.append("error: %s" % message)
	push_error("match: %s" % message)
	if _in_transition:
		_row_errors += 1


## How many errors were recorded while a transition row ran (its actions, the deal's included,
## and the old phase's exit) since the match was created. server/ reads it after every apply()
## and tick(): a new one ends the session, so a round never starts from a failed deal, and server/
## names no phase or outcome of the mode (§4.5 "A failed deal is fatal"). Errors outside a row (a
## ForceRole naming a role the mode lacks, a phase's own timers) are only logged.
func row_error_count() -> int:
	return _row_errors


func _begin_step() -> void:
	_step_has_outcome = false
	_step_outcome = &""
	_step_argument = null
	_step_reason = &""


## The end of a step: the win check, then the first outcome's row, which enters the next phase;
## that entry is a step of its own, so a condition that already holds moves on at once.
func _finish_step() -> void:
	var transitions := 0
	while true:
		_check_wins()
		if not _step_has_outcome:
			return
		transitions += 1
		if transitions > MAX_TRANSITIONS_PER_STEP:
			record_error("more than %d transitions in one step" % MAX_TRANSITIONS_PER_STEP)
			_begin_step()
			return
		var outcome := _step_outcome
		var argument: Variant = _step_argument
		var reason := _step_reason
		_begin_step()
		if not _transition(outcome, argument, reason):
			return


## Kills the players queued in the command or tick system that just ran (LifeRules.settle_kills;
## the car repair ADR's RE17), before the step's win check.
func _settle_kills() -> void:
	if LifeRules.kills_queued(state):
		LifeRules.settle_kills(_context("kills"))


func _check_wins() -> void:
	if _in_transition or _step_has_outcome or _phase_spec == null or not _phase_spec.checks_wins:
		return
	for condition: WinCondition in mode.win_conditions:
		if condition.holds(_context("win condition %s" % condition.id)):
			report_outcome(WON, condition.side, null)
			# The step had no outcome (checked above), so this one is recorded: name its cause.
			_step_reason = condition.id
			return


## Runs the row of `outcome` from the current phase: its actions, the exit, the next entry. An
## outcome without a row fails loudly (§3.1). `reason`: the id of the win condition behind a
## `won`, else empty (MatchContext.outcome_reason).
func _transition(outcome: StringName, argument: Variant, reason: StringName) -> bool:
	var from := _phase_spec.id
	var row := mode.find_transition(from, outcome)
	if row == null:
		record_error("phase %s reported %s, which has no transition row" % [from, outcome])
		return false
	var ctx := _context("row %s, %s" % [from, outcome])
	ctx.outcome = outcome
	ctx.outcome_argument = argument
	ctx.outcome_reason = reason
	var to_spec := mode.find_phase(row.to)
	ctx.layout = _layout_of(to_spec)
	# The row's actions ask about the level of the phase it enters (§4.5, E9).
	_world.use_level(_level_path(to_spec))
	_in_transition = true
	# A channel (a raise) does not outlive its phase: it stops, and says so, before the row runs.
	Channels.stop_all(ctx)
	for action: RuleEffect in row.actions:
		action.run(ctx)
	_phase.exit(_context("phase %s" % from))
	# Nothing dies after the outcome (the car repair ADR's RD16 (c)): a kill queued now is dropped.
	LifeRules.drop_kills(state)
	_in_transition = false
	_enter_phase(row.to)
	return true


func _enter_phase(id: StringName) -> void:
	_phase_spec = mode.find_phase(id)
	_phase = _phase_spec.create_phase()
	_phase.entered_tick = _now
	var end := _phase.end_tick()
	if end < 0 and _phase_spec.clock_runs and state.clock_ticks_left > 0:
		end = _next_clock_tick() + state.clock_ticks_left - 1
	emit_event(PhaseChangedEvent.new(id, end))
	_phase.enter(_context("phase %s" % id))
	_settle_kills()


## The first tick whose clock step is still to run: during tick t's own step it has run.
func _next_clock_tick() -> int:
	return _ticked_through + (2 if _in_tick else 1)


func _dispatch(command: MatchCommand) -> void:
	var ctx := _context("%s from peer %d" % [command.kind, command.peer])
	ctx.actor = command.peer
	ctx.command = command
	if command.kind == Intents.PEER_CONNECTED:
		_phase.on_peer_connected(ctx, command.peer)
	elif command.kind == Intents.BODY_MOVED:
		LifeRules.body_moved(ctx, command)
	elif Intents.TABLE_REPORTS.has(command.kind):
		Pinball.report(ctx, command)
	elif command.kind == Intents.PEER_LEFT:
		_phase.on_peer_left(ctx, command.peer)
	elif command.kind == Intents.FORCE_ROLE:
		_force_role(command)
	elif command.kind == Intents.FORCE_CLOCK:
		_force_clock(command)
	elif not Intents.ALL.has(command.kind):
		record_error("unknown command %s from peer %d" % [command.kind, command.peer])
	elif not _accepts(command):
		_refuse(command, ctx)
	elif _phase.handles(command.kind):
		_phase.handle_intent(ctx, command)
	elif command.kind == Intents.MOVE_CLAIM:
		_movement.apply(ctx, command)
	else:
		_run_action(command, ctx)


## ForceRole (debug builds only, §8): in any phase, for the deals that follow; DealRoles gives the
## peer its role when it is present. An empty role clears it; a role the mode lacks is a match
## error and ignored. Kept in the command log like every command, so a replay deals the same.
func _force_role(command: MatchCommand) -> void:
	var role_id := StringName(command.get_string("role"))
	if role_id.is_empty():
		state.forced_roles.erase(command.peer)
	elif mode.find_role(role_id) == null:
		record_error("ForceRole: peer %d, role %s, which the mode lacks" % [command.peer, role_id])
	else:
		state.forced_roles[command.peer] = role_id


## ForceClock (debug builds only, §8): in any phase, for the match clocks StartClock starts from
## now on; 0 clears it, and a negative number is a match error and ignored. Kept in the command log.
func _force_clock(command: MatchCommand) -> void:
	var seconds := command.get_int("seconds", -1)
	if seconds < 0:
		record_error("ForceClock: %d seconds" % seconds)
	else:
		state.forced_clock_s = seconds


## An intent the phase's allowlist refuses (§3.1, §4.3) gets Rejected (`not_accepted`), except:
## - a MoveClaim is dropped silently (E15): one in flight at a phase change, which has no seq for
##   a Rejected to name and which clients ignore, so a looping client cannot fill the command log
##   and the outbox with Rejected events;
## - a Hello from a peer that is not a player gets Rejected (`joins_closed`) and, when it is a
##   newcomer, DisconnectPeer (E14): the phase takes no joins, so the joiner is told why at once
##   and does not linger. A peer that is neither was disconnected already (its connection was
##   refused, or Loading's entry dropped it) and gets no second DisconnectPeer.
func _refuse(command: MatchCommand, ctx: MatchContext) -> void:
	if command.kind == Intents.MOVE_CLAIM:
		return
	if command.kind == Intents.HELLO and state.player(command.peer) == null:
		ctx.reject(command, RejectReasons.JOINS_CLOSED)
		if state.newcomers.erase(command.peer):
			emit_event(DisconnectPeerEvent.new(command.peer))
		return
	ctx.reject(command, RejectReasons.NOT_ACCEPTED)


## An accepted intent that no phase class handles goes to the first rule for it (§9.2).
func _run_action(command: MatchCommand, ctx: MatchContext) -> void:
	# Only a phase class can take an intent from a newcomer (ModeCheck refuses the rest).
	if state.player(command.peer) == null:
		ctx.reject(command, RejectReasons.NOT_ACCEPTED)
		return
	var problem := _target_problem(command, ctx)
	if not problem.is_empty():
		ctx.reject(command, problem)
		return
	var rule := _find_action(command, ctx)
	if rule == null:
		ctx.reject(command, RejectReasons.NOTHING_TO_DO)
		return
	var reason := RuleRunner.run(rule, ctx)
	if not reason.is_empty():
		ctx.reject(command, reason)


## Whether the current phase's allowlist accepts the intent from its sender (§3.1). The dead send
## no intents as players but in the dead's hall (#1489): PLAYER, LIVING and DOWNED accept none, so
## an intent still in flight at a death never reaches a rule; a row with DEAD accepts a dead player
## in the hall. HOST still accepts the host's own player dead or printing for the session's
## controls (ReturnToLobby on the end screen, where whoever died in the round is still dead until
## ResetMatch), never for a player's action (Intents.PLAYER_ACTIONS). A printing player sends
## nothing else (#1489: it cannot move or act until Respawned). A limp
## player (#1393) sends no player's action but its MoveClaim (a facing: MovementRule holds its body
## still), so it interacts with nothing and uses nothing while it lies; Ready and the session's
## controls stay its own.
func _accepts(command: MatchCommand) -> bool:
	var from := _phase_spec.senders_of(command.kind)
	var player := state.player(command.peer)
	if player == null:
		return from & AcceptSpec.From.NEWCOMER != 0
	if not player.is_present():
		return false
	var host := from & AcceptSpec.From.HOST != 0 and command.peer == MatchState.HOST_PEER
	if player.life == PlayerState.Life.DEAD or player.is_printing():
		return (
			(host and not Intents.PLAYER_ACTIONS.has(command.kind))
			or (from & AcceptSpec.From.DEAD != 0 and player.in_hall)
		)
	if player.is_limp() and command.kind != Intents.MOVE_CLAIM:
		if Intents.PLAYER_ACTIONS.has(command.kind):
			return false
	var living := from & AcceptSpec.From.LIVING != 0 and player.life == PlayerState.Life.ALIVE
	var downed := from & AcceptSpec.From.DOWNED != 0 and player.life == PlayerState.Life.DOWNED
	return from & AcceptSpec.From.PLAYER != 0 or living or downed or host


## Why an accepted intent's target refuses it before any owner is tried, or empty. An intent that
## names a station (Interact) whose id names no placed station gets `nothing_to_do` (the Generator
## ADR's §2.2, GE2, #796): an unknown id, which is all a fixed switch is, so a role's or the mode's
## rule on it only ever sees a placed station, and a package carrier naming one hears
## `nothing_to_do`, not `two_handed`. Its `station` and `item` (the cooking ADR's CE1, #770) name
## exactly one target, else `bad_args`; an item id that names no item gets `nothing_to_do` too, and
## so does a station of a display kind (CE6: the boards), so no owner's rule ever receives one. A
## dead player naming a target outside its hall gets `out_of_hall` (#1489).
func _target_problem(command: MatchCommand, ctx: MatchContext) -> StringName:
	if not Stations.names_station(command.kind):
		return &""
	var names_item := command.get_int("item", -1) >= 0
	if names_item == (command.get_int("station", -1) >= 0):
		return RejectReasons.BAD_ARGS
	if names_item:
		var item := Items.target_of(ctx)
		if item == null:
			return RejectReasons.NOTHING_TO_DO
		return _hall_problem(command.peer, item.position)
	var station := Stations.target_of(ctx)
	if station == null or station.kind.display:
		return RejectReasons.NOTHING_TO_DO
	return _hall_problem(command.peer, station.position)


## `out_of_hall` when a dead `peer`'s named target at `point` lies outside its hall, else empty.
func _hall_problem(peer: int, point: Vector3) -> StringName:
	var player := state.player(peer)
	if player.life == PlayerState.Life.DEAD and not player.hall_holds(point):
		return RejectReasons.OUT_OF_HALL
	return &""


## The first rule for the intent among its owners (§9.2), with ctx.source naming it; null when
## none. An intent that names a placed station tries the station's kind's actions, then the
## actor's role's and the mode's, never the hand item's (GE2: ModeCheck refuses an item kind's
## rule on Interact); an intent that names an item (Interact's `item`, CE1) only that item's kind's
## target_actions, never the role's or the mode's, which are written for station targets; any other
## intent the held item's actions, the role's and the mode's.
func _find_action(command: MatchCommand, ctx: MatchContext) -> Rule:
	var player := state.player(command.peer)
	var station := Stations.target_of(ctx)
	if station == null and Stations.names_station(command.kind):
		# _target_problem passed: the intent names an item that exists.
		var target := Items.target_of(ctx)
		var target_rule := _first_rule(target.kind.target_actions, command.kind)
		if target_rule != null:
			ctx.source = "target action %s of item kind %s" % [command.kind, target.kind.id]
		return target_rule
	if station != null:
		var rule := _first_rule(station.kind.actions, command.kind)
		if rule != null:
			ctx.source = "action %s of station kind %s" % [command.kind, station.kind.id]
			return rule
	elif player.held_item >= 0 and state.items.has(player.held_item):
		var kind := state.items[player.held_item].kind
		var rule := _first_rule(kind.actions, command.kind)
		if rule != null:
			ctx.source = "action %s of item kind %s" % [command.kind, kind.id]
			return rule
	var dead := player.life == PlayerState.Life.DEAD
	if dead and command.kind == Intents.USE:
		# Bare hands in the hall: the mode's fallback hit is the living's (#1489).
		return null
	# A role's rules are the living's; the mode's run for what the Round's DEAD rows accept.
	var role := null if dead else mode.find_role(player.role)
	if role != null:
		var rule := _first_rule(role.actions, command.kind)
		if rule != null:
			ctx.source = "action %s of role %s" % [command.kind, role.id]
			return rule
	var mode_rule := _first_rule(mode.actions, command.kind)
	if mode_rule != null:
		ctx.source = "action %s of the mode" % command.kind
	return mode_rule


static func _first_rule(rules: Array[Rule], trigger: StringName) -> Rule:
	for rule: Rule in rules:
		if rule.trigger == trigger:
			return rule
	return null


func _context(source: String) -> MatchContext:
	var ctx := MatchContext.new(self)
	ctx.state = state
	ctx.mode = mode
	ctx.world = _world
	ctx.tick = _now
	ctx.layout = _layout_of(_phase_spec)
	ctx.source = source
	return ctx


func _layout_of(spec: PhaseSpec) -> LevelLayout:
	var path := _level_path(spec)
	return _layouts.get(path) if not path.is_empty() else null


## The path of the level `spec` plays in: the mode's lobby, the match's map, or empty.
func _level_path(spec: PhaseSpec) -> String:
	if spec == null:
		return ""
	match spec.level:
		PhaseSpec.Level.LOBBY:
			return mode.lobby_level
		PhaseSpec.Level.MAP:
			return state.map
	return ""


func _record_views(at_tick: int) -> void:
	if not keep_history:
		return
	for peer: int in state.present_peers():
		if _phase_spec.snapshots:
			if not _snapshots.has(peer):
				_snapshots[peer] = {}
			_snapshots[peer][at_tick] = Snapshots.for_peer(state, peer, at_tick)
		if not _speakers.has(peer):
			_speakers[peer] = {}
		_speakers[peer][at_tick] = speakers_for(peer)
		var effects := voice_effects_for(peer)
		if not effects.is_empty():
			if not _effects.has(peer):
				_effects[peer] = {}
			_effects[peer][at_tick] = effects
