class_name StubTable
extends RefCounted
## The pinball table with no physics (#1398, the table interface of ARCHITECTURE §7.1.22): sends
## the reports server/'s table (#1399) sends, as commands server/ originates (peer 0), each naming
## a game and a ball (play()'s hits name none). play() runs a script against the live game, one
## report per tick: &"launch" (a ball one above the highest on the table), [&"hit", target id] and
## &"lost" (the lowest ball on the table).


## BallLaunched of ball `ball` in game `serial`.
static func launch(game: Match, serial: int, ball := 1) -> void:
	_send(game, Intents.BALL_LAUNCHED, {"game": serial, "ball": ball})


## TargetHit of `target` in game `serial`, by ball `ball` (-1: naming no ball; below -1 sent as it
## is, a broken table's).
static func hit(game: Match, serial: int, target: StringName, ball := -1) -> void:
	var args := {"game": serial, "target": String(target)}
	if ball != -1:
		args["ball"] = ball
	_send(game, Intents.TARGET_HIT, args)


## BallLost of ball `ball` in game `serial`.
static func lost(game: Match, serial: int, ball := 1) -> void:
	_send(game, Intents.BALL_LOST, {"game": serial, "ball": ball})


## BallMoved of game `serial`: ball `ball` at `position` (table-local, #1399).
static func moved(game: Match, serial: int, position: Vector3, ball := 1) -> void:
	_send(game, Intents.BALL_MOVED, {"game": serial, "ball": ball, "position": position})


## Each step of `steps` against the game live when it is sent, then a tick.
static func play(game: Match, steps: Array) -> void:
	for step: Variant in steps:
		var played := Pinball.game(game.state)
		var serial := played.serial
		var on: Array[int] = []
		on.assign(played.balls.keys())
		on.sort()
		if step is Array:
			hit(game, serial, (step as Array)[1] as StringName)
		elif step == &"launch":
			launch(game, serial, (on[on.size() - 1] + 1) if not on.is_empty() else 1)
		else:
			lost(game, serial, on[0] if not on.is_empty() else 1)
		FixtureModes.run_ticks(game, 1)


## A whole ball: launched, `hits` (target ids) hit, lost.
static func ball(hits: Array[StringName]) -> Array:
	var steps: Array = [&"launch"]
	for target: StringName in hits:
		steps.append([&"hit", target])
	steps.append(&"lost")
	return steps


static func _send(game: Match, kind: StringName, args: Dictionary) -> void:
	game.apply(MatchCommand.new(kind, 0, game.ticked_through() + 1, args))
