class_name ClientPinball
extends RefCounted
## The lobby's pinball as the own client knows it (#1398; ARCHITECTURE §9.5.28), folded from its
## public PinballState alone: ClientModel.fold hands it every event and it keeps the machine's. The
## game (who sits, the flippers, the balls, the score, the balls left, the goals' lights) is a match
## fact that
## clear_match forgets; the best score and its owner's name are the lobby's, kept until the client
## leaves it (the host keeps them in MatchState.session_part_state and tells them again after
## ResetMatch). Nothing is predicted: a view (#1400) draws these. Its public PinballMoments (#1760:
## a hit, a ball saved) are kept as the newest few with a running count, so each view plays the
## ones past the count it last read (moments_since).

## The moments kept: a tick sends at most one per target and ball, and a view reads every frame.
const MOST_MOMENTS := 32

## The game's serial, which the table's reports name; 0 before the first game.
var game := 0
## The seated player's peer, or -1 when the seat is free.
var player := -1
var left := false
var right := false
var in_play := false
var score := 0
var balls_left := 0
## The goals (#1753, PinballRules on the host): a bit per top lane lit and per drop down (the
## rules' order), the skill shot's blinking lane or -1, the dock lit, the bonus multiplier, the ball
## save on, the multiball on, the last ball's end-of-ball bonus.
var lanes := 0
var skill_lane := -1
var drops := 0
var dock_lit := false
var multiplier := 1
var saving := false
var multiball := false
var bonus := 0
## The lobby's best score and its owner's name ("" while nobody has played).
var best := 0
var best_name := ""
## The balls on the table as the newest snapshot shows them (#1399, #1753): the table's ball id ->
## its table-local place (Intents.BALL_MOVED on the host), and the host tick of that snapshot. A
## snapshot without a ball takes them away. #1400 draws them, interpolated.
var balls: Dictionary[int, Vector3] = {}
var ball_tick := 0
## The newest PinballMoments as decoded (`game`, `target` (&"": none), `ball` (-1: none),
## `points`, and the flags `skill`, `combo`, `jackpot`, `multiball`, `saved`), oldest first, at
## most MOST_MOMENTS; `moment_count` counts every one folded since the client started.
var moments: Array[Dictionary] = []
var moment_count := 0


## Folds one decoded event; any but PinballState and PinballMoment changes nothing.
func fold(event_name: StringName, fields: Dictionary) -> void:
	if event_name == &"PinballMoment":
		moments.append(fields.duplicate())
		if moments.size() > MOST_MOMENTS:
			moments.pop_front()
		moment_count += 1
		return
	if event_name != &"PinballState":
		return
	game = fields["game"]
	player = fields["player"]
	left = fields["left"]
	right = fields["right"]
	in_play = fields["in_play"]
	score = fields["score"]
	balls_left = fields["balls_left"]
	lanes = fields["lanes"]
	skill_lane = fields["skill_lane"]
	drops = fields["drops"]
	dock_lit = fields["dock_lit"]
	multiplier = fields["multiplier"]
	saving = fields["saving"]
	multiball = fields["multiball"]
	bonus = fields["bonus"]
	best = fields["best"]
	best_name = fields["best_name"]


## Folds the balls of one snapshot newer than the last folded (ClientModel.fold_snapshot checks the
## tick): its `balls`, or none when the key is absent.
func fold_snapshot(fields: Dictionary) -> void:
	ball_tick = fields["tick"]
	balls.clear()
	for entry: Variant in fields.get("balls", []):
		var ball := entry as Dictionary
		if ball != null and ball.get("at") is Vector3 and ball.get("ball") is int:
			balls[ball["ball"] as int] = ball["at"]


## The moments folded after the first `seen` (a view's last moment_count), oldest first: only
## those still kept when more than MOST_MOMENTS came since.
func moments_since(seen: int) -> Array[Dictionary]:
	var missed := clampi(moment_count - seen, 0, moments.size())
	return moments.slice(moments.size() - missed)


## The game's serial (`game`) for a client/ reader: the boundary guard (client_boundary_test, E18)
## reads any `.game` member as HostSession's, so client/world asks through this call.
func game_serial() -> int:
	return game


## Forgets the game and the balls, not the best (ClientModel.clear_match: LoadMatch, entering the
## lobby).
func clear_match() -> void:
	game = 0
	player = -1
	left = false
	right = false
	in_play = false
	score = 0
	balls_left = 0
	lanes = 0
	skill_lane = -1
	drops = 0
	dock_lit = false
	multiplier = 1
	saving = false
	multiball = false
	bonus = 0
	balls.clear()
	ball_tick = 0
	moments.clear()
