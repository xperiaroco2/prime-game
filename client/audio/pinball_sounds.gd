class_name PinballSounds
extends RefCounted
## When the lobby's pinball sounds (#1674, #1761; GDD §3 "The pinball"; ARCHITECTURE §4.7.63):
## SfxSet's pinball ids from the own ClientPinball alone (its public PinballState and
## PinballMoments), never core/ state. PinballViews hands each moment it plays (when its ball is
## drawn there, with the lights) to hit(), then asks due() each physics frame and hands each cue to
## WorldSounds as a SoundChooser.CUE at the table, so it is cut at the hearing range and muffled
## like any world sound: the dead's machine is heard by the dead around it only.
##
## From the state's edges, within one game (its serial):
## - a flipper raised (`left` or `right` up): PINBALL_FLIPPER;
## - a ball launched (`in_play` up, a saved ball's relaunch too): PINBALL_LAUNCH; a ball lost
##   (`in_play` down with a ball fewer, the last one ending the game; a saved ball keeps its count,
##   so its drain is its moment's beep alone): PINBALL_DRAIN;
## - a new best (`best` up, at the game's end): PINBALL_BEST.
## The first state seen, a new game and the state told again after a join or ResetMatch play
## nothing; clear() forgets it (LoadMatch).
##
## From each moment (sound_of, the decision page of #1741): the goal it made, else the kind of the
## table's body it hit (the table scene's `kind`):
## - a ball saved: PINBALL_SAVE; the multiball's start: PINBALL_MULTIBALL; a jackpot:
##   PINBALL_JACKPOT; the skill shot: PINBALL_SKILL;
## - a top lane: PINBALL_LANE, or PINBALL_LANES when it lit the last of them (`lanes_done`);
## - an orbit (a combo too): PINBALL_ORBIT; a pop bumper: PINBALL_BUMPER; a sling: PINBALL_SLING;
##   a drop target: PINBALL_DROP; the dock (holding the ball, unlit): PINBALL_DOCK;
## - a spinner: PINBALL_SPINNER for each turn, at most PinballFeel.SPIN_HZ a second and at most
##   PinballFeel.MOST_SPINS turns behind, so it never machine-guns nor ticks on long after it
##   stopped;
## - anything else (a body the table does not know): nothing.
## One cue of each id a frame, however many moments asked for it.

var _seeded := false
var _game := 0
var _left := false
var _right := false
var _in_play := false
var _balls_left := 0
var _best := 0
## The moments' cues asked for since the last due(), in order, each id once.
var _asked: Array[StringName] = []
## The spinner's turns still to tick, and the seconds until the next may.
var _spins := 0
var _spin_wait := 0.0


## The sound of moment `moment` (ClientPinball's fields; `lanes_done`, PinballViews' own mark, true
## when the lane hit lit the last lane) that hit a body of kind `kind` (&"" for none), or &"" for
## none.
static func sound_of(moment: Dictionary, kind: StringName) -> StringName:
	if moment.get("saved", false):
		return SfxSet.PINBALL_SAVE
	if moment.get("multiball", false):
		return SfxSet.PINBALL_MULTIBALL
	if moment.get("jackpot", false):
		return SfxSet.PINBALL_JACKPOT
	if moment.get("skill", false):
		return SfxSet.PINBALL_SKILL
	match kind:
		&"lane":
			return SfxSet.PINBALL_LANES if moment.get("lanes_done", false) else SfxSet.PINBALL_LANE
		&"orbit":
			return SfxSet.PINBALL_ORBIT
		&"pop":
			return SfxSet.PINBALL_BUMPER
		&"sling":
			return SfxSet.PINBALL_SLING
		&"drop":
			return SfxSet.PINBALL_DROP
		&"spinner":
			return SfxSet.PINBALL_SPINNER
		&"dock":
			return SfxSet.PINBALL_DOCK
	return &""


## Moment `moment` plays now on a body of kind `kind`; a spinner's adds `turns` turns (at least
## one) to tick.
func hit(moment: Dictionary, kind: StringName, turns := 1) -> void:
	var id := sound_of(moment, kind)
	if id == SfxSet.PINBALL_SPINNER:
		_spins = mini(_spins + maxi(turns, 1), PinballFeel.MOST_SPINS)
	elif id != &"" and not _asked.has(id):
		_asked.append(id)


## The cues due now, `delta` seconds after the last call, each a SoundChooser.CUE's fields, for
## `pinball` at the table's place `at`: the state's edges, then the moments' asked since, then the
## spinner's tick if one is due.
func due(pinball: ClientPinball, at: Vector3, delta := 0.0) -> Array[Dictionary]:
	var ids: Array[StringName] = []
	if _seeded and pinball.game_serial() == _game:
		if (pinball.left and not _left) or (pinball.right and not _right):
			ids.append(SfxSet.PINBALL_FLIPPER)
		if pinball.in_play and not _in_play:
			ids.append(SfxSet.PINBALL_LAUNCH)
		elif _in_play and not pinball.in_play and pinball.balls_left < _balls_left:
			ids.append(SfxSet.PINBALL_DRAIN)
	if _seeded and pinball.best > _best:
		ids.append(SfxSet.PINBALL_BEST)
	_seeded = true
	_game = pinball.game_serial()
	_left = pinball.left
	_right = pinball.right
	_in_play = pinball.in_play
	_balls_left = pinball.balls_left
	_best = pinball.best
	for id: StringName in _asked:
		if not ids.has(id):
			ids.append(id)
	_asked.clear()
	_spin_wait = maxf(_spin_wait - delta, 0.0)
	if _spins > 0 and _spin_wait <= 0.0:
		_spins -= 1
		_spin_wait = 1.0 / PinballFeel.SPIN_HZ
		ids.append(SfxSet.PINBALL_SPINNER)
	var cues: Array[Dictionary] = []
	for id: StringName in ids:
		cues.append({"id": id, "position": at})
	return cues


## Forgets the state seen and the cues not played: the next due() only seeds.
func clear() -> void:
	_seeded = false
	_asked.clear()
	_spins = 0
	_spin_wait = 0.0
