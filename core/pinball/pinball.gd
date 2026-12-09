class_name Pinball
extends RefCounted
## The lobby's pinball machine (#1398; ARCHITECTURE §7.1.22, §9.4; GDD §3 "The pinball"): one
## player at a time works both flippers while the others watch; the machine shows this lobby's best
## score and the name of the player who made it; it cannot be nudged (no such intent, no TILT).
##
## The machine is a station of no task type (StationTicks places it); its Interact rule seats the
## actor and starts a game (UsePinball), or gives the seat up when the actor is the seated player.
## The game (who sits, the balls, the score, the flippers) is per-part state (MatchState.part_state,
## cleared by ResetMatch); the best score, its owner's name and the games' count are session state
## (MatchState.session_part_state, kept by ResetMatch), so the best stays from match to match while
## the lobby stays, and is gone when the host closes it. The owner's name is copied when the game
## starts, so it stays when the owner leaves.
##
## The table (the balls' physics, server/, #1399, #1753) reports into core through four commands
## that server/ originates (Intents.TABLE_REPORTS), each naming the game it belongs to (`game`, the
## serial PinballState carries) and the ball (`ball`, the table's id; a hit may name none):
## BallLaunched, TargetHit (`target`, a PinballTarget's id) and BallLost (report()), and BallMoved,
## a ball's place for the snapshots (shown_balls()). A report of a game that is not the live one
## (none seated, or another game since) is ignored: a report in flight at a release is a normal
## race. Every change but BallMoved goes out as one public PinballState, the whole state
## (announce()); each scored hit and each ball saved is also a public PinballMoment (#1760), queued
## and emitted at the tick (flush_moments(), PinballTicks), one per target and ball a tick. The
## goals (the skill shot, the lanes and the multiplier, the drops and the dock, the multiball, the
## orbits' combo, the ball save, the end-of-ball bonus) are UsePinball's PinballRules (#1753); the
## table reads back what it needs: how many balls core/ wants on the table and the drops down.
##
## A game ends (end(): the best updated, the seat freed) after its last ball, on the seated
## player's Interact again (UsePinball), through PinballTicks when the seated player is no longer
## present, alive and standing, or out of the machine's cylinder (walked away; a knockdown, a death,
## a limp, a leave), and through EndPinball on a row out of the phases that list PinballTicks (no
## seat survives into a match). The score of a game that ends early counts for the best too.

## Its key in MatchState's per-part state (the game) and session state (the best).
const PART_KEY := &"pinball"
## The reason a Flippers gets from anyone but the seated, standing player (PinballSeated).
const NOT_SEATED := &"not_seated"
## The highest score a game reaches: the display's nine digits (the wire carries a u32).
const MAX_SCORE := 999_999_999
## The highest ball id a BallLaunched may name (the Snapshot carries it as a u16).
const MOST_BALL_ID := 0xFFFF


## The machine's game: the last one stays (its score, no player) until the next starts.
class Machine:
	extends RefCounted
	## The game's serial in the session (Session.games when it started), 0 before the first.
	var serial := 0
	## The seated player's peer, or -1: no game running.
	var player := -1
	## The seated player's name when the game started: the best's owner's name if that player left.
	var player_name := ""
	## The station the game is played at, or -1.
	var station := -1
	var balls_left := 0
	## Whether a ball is on the table (a BallLaunched, until the last one's BallLost).
	var in_play := false
	## The balls on the table by the table's id, each with its place once a BallMoved placed it:
	## table-local metres (Intents.BALL_MOVED), public in every snapshot (#1399, §5); null before.
	var balls: Dictionary[int, Variant] = {}
	## How many balls the table should hold: one, the multiball's while it runs.
	var wanted := 1
	var score := 0
	var left := false
	var right := false
	## The targets' points, target id -> points: UsePinball's data, copied when the game starts.
	var points: Dictionary[StringName, int] = {}
	## The goals (UsePinball's; an empty PinballRules when it has none).
	var rules := PinballRules.new()
	## The ball's number in the game (1 for the first), counted at each fresh ball.
	var ball_number := 0
	## Whether the next launch starts a fresh ball (a save's relaunch does not).
	var fresh := true
	## The ball save's last tick while it runs, -1 when off.
	var save_until := -1
	## The skill shot's blinking lane (an index into rules.lanes) while it can be made, -1 when not.
	var skill_lane := -1
	## The lit lanes and the drops down, a bit per index into rules.lanes and rules.drops.
	var lanes := 0
	var drops := 0
	var dock_lit := false
	var multiplier := 1
	var multiball := false
	## The ball's hits (the end-of-ball bonus counts them).
	var hits := 0
	## The tick of the last orbit (the combo), or one long ago.
	var orbit_tick := -1000000
	## The last ball's end-of-ball bonus (0 until a ball ended; the display counts it in).
	var bonus := 0
	## The players present at the last PinballState: PinballTicks tells the state again when one is
	## missing (a joiner; every player after ResetMatch made a new Machine).
	var told: Dictionary[int, bool] = {}
	## The moments of this tick not emitted yet (flush_moments): a spinner's turns add up.
	var moments: Array[PinballMomentEvent] = []


## What the session keeps (ResetMatch does not clear it; nothing is written to disk).
class Session:
	extends RefCounted
	var best := 0
	var best_name := ""
	## How many games the session started: the next game's serial is one more.
	var games := 0


## The machine's game, made on first use.
static func game(state: MatchState) -> Machine:
	return state.part_state(PART_KEY, func() -> RefCounted: return Machine.new()) as Machine


## The session's best score and games' count, made on first use.
static func session(state: MatchState) -> Session:
	return state.session_part_state(PART_KEY, func() -> RefCounted: return Session.new()) as Session


## The seated player's peer, or -1.
static func seated(state: MatchState) -> int:
	return game(state).player


## Whether `player` may keep the seat: present, alive or dead in the hall (#1489), and standing
## (not limp).
static func standing(player: PlayerState) -> bool:
	return (
		player != null
		and player.is_present()
		and (player.life == PlayerState.Life.ALIVE or player.in_hall)
		and not player.is_limp()
	)


## The actor takes the seat at station `station_id` and a game starts: `balls` balls, score 0, no
## ball on the table, both flippers down, the targets' points copied, the goals `rules` (none: an
## empty PinballRules) from their start. One PinballState.
static func start(
	ctx: MatchContext,
	station_id: int,
	balls: int,
	targets: Array[PinballTarget],
	rules: PinballRules = null
) -> void:
	var played := game(ctx.state)
	var kept := session(ctx.state)
	var actor := ctx.actor_state()
	kept.games += 1
	played.serial = kept.games
	played.player = ctx.actor
	played.player_name = actor.name if actor != null else ""
	played.station = station_id
	played.balls_left = balls
	played.in_play = false
	played.balls.clear()
	played.wanted = 1
	played.score = 0
	played.left = false
	played.right = false
	played.rules = rules if rules != null else PinballRules.new()
	played.ball_number = 0
	played.fresh = true
	played.save_until = -1
	played.skill_lane = -1
	played.lanes = 0
	played.drops = 0
	played.dock_lit = false
	played.multiplier = 1
	played.multiball = false
	played.hits = 0
	played.orbit_tick = -1000000
	played.bonus = 0
	played.moments.clear()
	played.points.clear()
	for target: PinballTarget in targets:
		if target != null:
			played.points[target.id] = target.points
	announce(ctx)


## The running game ends: a score above the best (strictly: a tie keeps the older) replaces it
## with the player's name; the seat is freed, the balls and the flippers cleared, the score kept for
## the display. One PinballState; nothing when no game runs.
static func end(ctx: MatchContext) -> void:
	var played := game(ctx.state)
	if played.player < 0:
		return
	var kept := session(ctx.state)
	if played.score > kept.best:
		kept.best = played.score
		# The name now (a SetProfile mid-game renames the owner); the copy from the game's start
		# only for a player already gone.
		var owner := ctx.state.player(played.player)
		kept.best_name = owner.name if owner != null else played.player_name
	played.player = -1
	played.player_name = ""
	played.station = -1
	played.balls_left = 0
	played.in_play = false
	played.balls.clear()
	played.wanted = 1
	played.save_until = -1
	played.skill_lane = -1
	played.multiball = false
	played.lanes = 0
	played.drops = 0
	played.dock_lit = false
	played.left = false
	played.right = false
	announce(ctx)


## The seated player's flippers are now `left` and `right`: one PinballState when one changed, none
## when both are as they were (the client sends its held state again; a lost one sticks nothing). A
## press (up from down) of the left flipper shifts the lit lanes and the skill shot's lane one to
## the left, of the right one to the right (the lane change).
static func set_flippers(ctx: MatchContext, left: bool, right: bool) -> void:
	var played := game(ctx.state)
	if played.player < 0 or (played.left == left and played.right == right):
		return
	var count := played.rules.lanes.size()
	if count > 1:
		var shift := (
			(1 if right and not played.right else 0) - (1 if left and not played.left else 0)
		)
		if shift != 0:
			played.lanes = _rotated(played.lanes, count, shift)
			if played.skill_lane >= 0:
				played.skill_lane = posmod(played.skill_lane + shift, count)
	played.left = left
	played.right = right
	announce(ctx)


## `bits` of `count` lanes shifted by `shift` (positive: to the right, wrapping).
static func _rotated(bits: int, count: int, shift: int) -> int:
	var turned := 0
	for i in count:
		if bits & (1 << i):
			turned |= 1 << posmod(i + shift, count)
	return turned


## Whether the drop `id` is down in `played` (the table reads it to lower the drop).
static func drop_down(played: Machine, id: StringName) -> bool:
	var index := played.rules.drops.find(id)
	return index >= 0 and (played.drops & (1 << index)) != 0


## Whether the ball save runs at `tick`.
static func saving(played: Machine, tick: int) -> bool:
	return played.save_until >= 0 and tick <= played.save_until


## A table report (Intents.TABLE_REPORTS; Match._dispatch, in every phase) of the game `game`:
## BallLaunched puts its ball on the table while it holds fewer than core/ wants and balls are left;
## TargetHit adds the target's points and runs the goals while a ball is on the table; BallLost
## takes its ball off (_lost). A report of a game that is not the live one, or one that does not fit
## (a ball launched twice or past the wanted count, a hit with no ball on the table, a loss of a
## ball not on it) is ignored, with no event; a target id the game's data does not hold is a table
## bug (ctx.error). Each change: one PinballState. BallMoved (#1399) only places a ball on the table
## for the snapshots (shown_balls()): no event, a ball's place is no PinballState.
static func report(ctx: MatchContext, command: MatchCommand) -> void:
	var played := game(ctx.state)
	if played.player < 0 or command.get_int("game", -1) != played.serial:
		return
	var ball := command.get_int("ball", -1)
	match command.kind:
		Intents.BALL_MOVED:
			var position := command.get_vector3("position")
			if played.balls.has(ball) and position.is_finite():
				played.balls[ball] = position
			return
		Intents.BALL_LAUNCHED:
			var most := mini(played.wanted, PinballRules.MOST_BALLS)
			if (
				ball < 0
				or ball > MOST_BALL_ID
				or played.balls.has(ball)
				or played.balls.size() >= most
			):
				return
			if played.balls_left <= 0:
				return
			_launched(ctx, played, ball)
		Intents.TARGET_HIT:
			var target := StringName(command.get_string("target"))
			if not played.points.has(target):
				ctx.error("TargetHit: the pinball has no target %s" % target)
				return
			# A hit of a ball core/ never took (a launch past `wanted` in flight) or no longer holds
			# scores nothing; a hit naming no ball counts for the game (StubTable's).
			# A ball below -1 names nothing: it never reaches the moment everyone gets.
			if not played.in_play or ball < -1 or (ball >= 0 and not played.balls.has(ball)):
				return
			_hit(ctx, played, target, ball)
		Intents.BALL_LOST:
			if not played.balls.has(ball):
				return
			if _lost(ctx, played, ball):
				return
	announce(ctx)


# A ball on the table: a fresh ball starts its save and its skill shot.
static func _launched(ctx: MatchContext, played: Machine, ball: int) -> void:
	played.balls[ball] = null
	played.in_play = true
	if not played.fresh:
		return
	played.fresh = false
	played.ball_number += 1
	var rules := played.rules
	var seconds := rules.first_save_s if played.ball_number == 1 else rules.save_s
	played.save_until = ctx.tick + Ticks.from_seconds(seconds) if seconds > 0.0 else -1
	played.skill_lane = -1
	if not rules.lanes.is_empty() and rules.skill_points > 0:
		played.skill_lane = ctx.rng(rules.rng_purpose).randi_range(0, rules.lanes.size() - 1)


# The hit of `target` by `ball`: its points and the goals it reaches, and its moment.
static func _hit(ctx: MatchContext, played: Machine, target: StringName, ball: int) -> void:
	var rules := played.rules
	var gained: int = played.points[target]
	var moment := PinballMomentEvent.new()
	played.hits += 1
	var lane := rules.lanes.find(target)
	if played.skill_lane >= 0:
		if lane == played.skill_lane:
			gained += rules.skill_points
			moment.skill = true
		played.skill_lane = -1
	if lane >= 0:
		played.lanes |= 1 << lane
		if played.lanes == (1 << rules.lanes.size()) - 1:
			played.lanes = 0
			played.multiplier = mini(played.multiplier + 1, rules.most_multiplier)
	var drop := rules.drops.find(target)
	if drop >= 0 and (played.drops & (1 << drop)) == 0:
		played.drops |= 1 << drop
		if played.drops == (1 << rules.drops.size()) - 1:
			gained += rules.bank_points
			played.dock_lit = true
	if target == rules.dock and played.dock_lit and not played.multiball:
		gained += rules.dock_lit_points
		played.dock_lit = false
		if rules.multiball_balls > 1:
			played.multiball = true
			moment.multiball = true
			played.wanted = mini(rules.multiball_balls, PinballRules.MOST_BALLS)
			# The multiball's own save, or none: a ball's save still running would otherwise save
			# every drain of the multiball.
			played.save_until = -1
			if rules.multiball_save_s > 0.0:
				played.save_until = ctx.tick + Ticks.from_seconds(rules.multiball_save_s)
		else:
			played.drops = 0
	if rules.orbits.has(target):
		if played.multiball:
			gained += rules.jackpot_points
			moment.jackpot = rules.jackpot_points > 0
		var window := Ticks.from_seconds(rules.combo_s)
		if rules.combo_s > 0.0 and ctx.tick - played.orbit_tick <= window:
			gained += rules.combo_points
			moment.combo = rules.combo_points > 0
		played.orbit_tick = ctx.tick
	var before := played.score
	played.score = mini(played.score + gained, MAX_SCORE)
	moment.target = target
	moment.ball = ball
	moment.points = played.score - before
	_queue(played, moment)


# Queues `moment` of the live game for flush_moments(); a hit of a target and ball already queued
# this tick (a spinner's turns) adds to that one: its points, its flags.
static func _queue(played: Machine, moment: PinballMomentEvent) -> void:
	moment.game = played.serial
	if moment.target != &"":
		for queued: PinballMomentEvent in played.moments:
			if queued.target == moment.target and queued.ball == moment.ball:
				queued.points = mini(queued.points + moment.points, MAX_SCORE)
				queued.skill = queued.skill or moment.skill
				queued.combo = queued.combo or moment.combo
				queued.jackpot = queued.jackpot or moment.jackpot
				queued.multiball = queued.multiball or moment.multiball
				return
	played.moments.append(moment)


# A ball the save brings back: its moment.
static func _saved(played: Machine, ball: int) -> void:
	var moment := PinballMomentEvent.new()
	moment.ball = ball
	moment.saved = true
	_queue(played, moment)


## Emits the moments queued since the last call (PinballTicks, each tick), oldest first, to
## everyone; a game's moments outlive its end by up to that tick (its last ball's).
static func flush_moments(ctx: MatchContext) -> void:
	var played := game(ctx.state)
	if played.moments.is_empty():
		return
	var queued := played.moments
	played.moments = []
	for moment: PinballMomentEvent in queued:
		ctx.emit(moment)


# The ball `ball` left the table. With another still on it, the multiball ends unless the save
# runs; with none, a saved ball comes back (the table relaunches it, the ball count kept), else the
# ball ends: its bonus, one ball fewer, and the last ends the game (true: end() announced it).
static func _lost(ctx: MatchContext, played: Machine, ball: int) -> bool:
	played.balls.erase(ball)
	var saved := saving(played, ctx.tick)
	if not played.balls.is_empty():
		if saved:
			_saved(played, ball)
		else:
			_end_multiball(played)
		return false
	played.in_play = false
	if saved:
		_saved(played, ball)
		# A single ball's save works once (its light goes out); a multiball's saves every drain
		# while it runs.
		if not played.multiball:
			played.save_until = -1
			played.skill_lane = -1
		return false
	_end_multiball(played)
	played.bonus = mini(played.rules.bonus_per_hit * played.hits * played.multiplier, MAX_SCORE)
	played.score = mini(played.score + played.bonus, MAX_SCORE)
	played.hits = 0
	played.multiplier = 1
	played.lanes = 0
	played.skill_lane = -1
	played.save_until = -1
	played.fresh = true
	played.balls_left -= 1
	if played.balls_left <= 0:
		end(ctx)
		return true
	return false


# The multiball ends: one ball wanted, the drops stand up.
static func _end_multiball(played: Machine) -> void:
	if not played.multiball:
		return
	played.multiball = false
	played.wanted = 1
	played.drops = 0


## The balls every snapshot shows (#1399, #1753, §5: public, the same for every viewer):
## {"balls": [{"ball": id, "at": its table-local place}, ...]} by id, each ball of the game the
## table has placed; else empty, and the snapshot holds no balls.
static func shown_balls(state: MatchState) -> Dictionary:
	var played := game(state)
	if played.player < 0 or played.balls.is_empty():
		return {}
	var ids: Array[int] = []
	ids.assign(played.balls.keys())
	ids.sort()
	var shown: Array[Dictionary] = []
	for id: int in ids:
		var at: Variant = played.balls[id]
		if at is Vector3:
			shown.append({"ball": id, "at": at})
	if shown.is_empty():
		return {}
	return {"balls": shown}


## Whether the session's machine has anything to show: a game was ever started (before that every
## peer's default is the state, so nothing is told).
static func started(state: MatchState) -> bool:
	return session(state).games > 0


## Whether every present player was told the current state.
static func told_all(state: MatchState) -> bool:
	var told := game(state).told
	for peer: int in state.peers():
		if state.players[peer].is_present() and not told.has(peer):
			return false
	return true


## One PinballState (everyone) with the whole state; every present player is now told.
static func announce(ctx: MatchContext) -> void:
	var played := game(ctx.state)
	played.told.clear()
	for peer: int in ctx.state.peers():
		if ctx.state.players[peer].is_present():
			played.told[peer] = true
	ctx.emit(state_event(ctx.state))


## The machine's whole state as an event.
static func state_event(state: MatchState) -> PinballStateEvent:
	var played := game(state)
	var kept := session(state)
	var shown := PinballStateEvent.new()
	shown.game = played.serial
	shown.player = played.player
	shown.left = played.left
	shown.right = played.right
	shown.in_play = played.in_play
	shown.score = played.score
	shown.balls_left = played.balls_left
	shown.lanes = played.lanes
	shown.skill_lane = played.skill_lane
	shown.drops = played.drops
	shown.dock_lit = played.dock_lit
	shown.multiplier = played.multiplier
	shown.saving = played.save_until >= 0
	shown.multiball = played.multiball
	shown.bonus = played.bonus
	shown.best = kept.best
	shown.best_name = kept.best_name
	return shown


## Every rule of `mode` (its actions, its roles', its item kinds' and its station kinds') that holds
## `part` among its conditions or effects: where a pinball part sits (its check()).
static func rules_holding(mode: GameMode, part: ContentPart) -> Array[Rule]:
	var lists: Array[Array] = [mode.actions]
	for role: GameRole in mode.roles:
		if role != null:
			lists.append(role.actions)
	for kind: ItemKind in mode.item_kinds:
		if kind != null:
			lists.append(kind.actions)
			lists.append(kind.target_actions)
	for kind: StationKind in Stations.kinds_in(mode):
		lists.append(kind.actions)
	var found: Array[Rule] = []
	for rules: Array in lists:
		for entry: Variant in rules:
			var rule := entry as Rule
			if rule == null or found.has(rule):
				continue
			if _rule_holds(rule, part):
				found.append(rule)
	return found


## Whether `rule` holds `part` among its effects or its conditions. Each typed array's `has` is
## given only its own element type: a RuleEffect asked of Array[Condition] prints an engine error.
static func _rule_holds(rule: Rule, part: ContentPart) -> bool:
	if part is RuleEffect:
		return rule.effects.has(part as RuleEffect)
	if part is Condition:
		return rule.conditions.has(part as Condition)
	return false


## Whether `rule` holds a condition of class `type` that is not negated.
static func holds_condition(rule: Rule, type: Script) -> bool:
	for condition: Condition in rule.conditions:
		if condition != null and condition.get_script() == type and not condition.negate:
			return true
	return false
