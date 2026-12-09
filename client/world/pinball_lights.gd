class_name PinballLights
extends RefCounted
## The pinball table's lights as everyone near the machine sees them (#1760; ARCHITECTURE §4.7.63):
## pure logic, from the own ClientPinball's public state and its PinballMoments alone (§4.6.1.3), no
## node. PinballTableView asks each light's level and each body's flash and draws them; PinballViews
## steps it and hands it each moment as its ball is drawn there. The decision page's feedback table
## (#1741), every number in PinballFeel:
## - the inserts from the state: the lanes lit (the skill shot's lane blinking), the drops down,
##   the dock's ring of seven running round while the dock is lit, the multiplier's four (x2 to x5),
##   the orbits' arrows blinking while the combo can be made and through the multiball (its
##   jackpot), the ball save blinking while it runs;
## - a hit target's body flashes (a pop's cap, a sling's face);
## - the whole field flashes on the skill shot and the jackpot; every light blinks for a second at
##   the multiball's start and the cabinet's strips pulse; the field dims for a second at a drain;
## - a new best runs every light round fast; nobody seated: the attract mode, a slow chase round.
## The inserts are named for the art card's meshes (InsertLane1..3, InsertDrop1..3,
## InsertDock1..7, InsertMultiplier1..4, InsertOrbitLeft, InsertOrbitRight, InsertSave).

const LANE := "InsertLane"
const DROP := "InsertDrop"
const DOCK := "InsertDock"
const MULTIPLIER := "InsertMultiplier"
const ORBIT_LEFT := &"InsertOrbitLeft"
const ORBIT_RIGHT := &"InsertOrbitRight"
const SAVE := &"InsertSave"
## The dock's ring of lights.
const RING := 7
## Long ago: no timer runs.
const NEVER := -1000.0

## The orbits' target ids, left then right, and the combo's window in seconds (the own mode's
## PinballRules copy; empty and 0: no arrow blinks for a combo).
var orbits: Array[StringName] = []
var combo_s := 0.0
## Every insert in the order the chases run (PinballTableView: round the field).
var chase: Array[StringName] = []
## Seconds since the lights began (step's deltas).
var time := 0.0

var _flash_until: Dictionary[StringName, float] = {}
var _field_flash_at := NEVER
var _blink_all_until := NEVER
var _pulse_at := NEVER
var _dim_at := NEVER
var _best_at := NEVER
var _combo_until := NEVER
## The orbit just hit (0 left, 1 right): the other one's arrow blinks.
var _combo_from := -1
## The state at the last step: [game, player, in_play, balls_left, best]; empty before the first.
var _last: Array = []


## One frame: the time runs on and the state's edges since the last frame start their effects (a
## drain dims the field; a game ending with a higher best runs the new best's chase).
func step(delta: float, pinball: ClientPinball) -> void:
	time += delta
	var now: Array = [
		pinball.game_serial(),
		pinball.player,
		pinball.in_play,
		pinball.balls_left,
		pinball.best,
	]
	if not _last.is_empty() and now[0] == _last[0]:
		var ended: bool = _last[1] >= 0 and pinball.player < 0
		# The last drain of a game with a new best comes in one state: the best's chase, no dim.
		if ended and pinball.best > _last[4]:
			_best_at = time
		elif _last[2] and not pinball.in_play and (pinball.balls_left < _last[3] or ended):
			_dim_at = time
	_last = now


## Moment `moment` (a decoded PinballMoment) as its ball is drawn there; `body` is the table's
## body it hit (PinballTableView.body_for), or &"" for none.
func hit(moment: Dictionary, body: StringName) -> void:
	if body != &"":
		_flash_until[body] = time + PinballFeel.FLASH_S
	if moment.get("skill", false) or moment.get("jackpot", false):
		_field_flash_at = time
	if moment.get("multiball", false):
		_blink_all_until = time + PinballFeel.MULTIBALL_BLINK_S
		_pulse_at = time
	var orbit := orbits.find(StringName(str(moment.get("target", ""))))
	if orbit >= 0 and combo_s > 0.0:
		_combo_until = time + combo_s
		_combo_from = orbit


## Whether body `body` flashes now.
func flashing(body: StringName) -> bool:
	return time < _flash_until.get(body, NEVER)


## The whole field's flash now: the white's opacity, 0 when none.
func field_flash() -> float:
	return _fading(_field_flash_at, PinballFeel.FIELD_FLASH_S) * PinballFeel.FIELD_FLASH_ALPHA


## The field's dim now: the black's opacity, 0 when none.
func dim() -> float:
	return _fading(_dim_at, PinballFeel.DIM_S) * PinballFeel.DIM_ALPHA


## The cabinet's strips' pulse now, 0 to 1.
func pulse() -> float:
	var since := time - _pulse_at
	if since < 0.0 or since >= PinballFeel.PULSE_S:
		return 0.0
	return 0.5 - 0.5 * cos(TAU * PinballFeel.PULSE_HZ * since)


## Insert `insert`'s level now, 0 (off) to 1 (lit), for `pinball`'s state.
func level(insert: StringName, pinball: ClientPinball) -> float:
	var off := PinballFeel.OFF_LEVEL
	if dim() > 0.0:
		return off
	if time - _best_at < PinballFeel.BEST_S:
		return 1.0 if _chased(insert, PinballFeel.BEST_HZ) else off
	if pinball.player < 0:
		return 1.0 if _chased(insert, PinballFeel.ATTRACT_HZ) else off
	if time < _blink_all_until:
		return 1.0 if _blink() else off
	if field_flash() > 0.0:
		return 1.0
	return 1.0 if _lit(String(insert), pinball) else off


## Forgets every effect and the last state (the session ended or a new match).
func clear() -> void:
	_flash_until.clear()
	_field_flash_at = NEVER
	_blink_all_until = NEVER
	_pulse_at = NEVER
	_dim_at = NEVER
	_best_at = NEVER
	_combo_until = NEVER
	_combo_from = -1
	_last = []


# Whether `insert` is lit by the state alone (a blinking one in its on half).
func _lit(insert: String, pinball: ClientPinball) -> bool:
	var lit := false
	if insert.begins_with(LANE):
		var lane := _index(insert, LANE)
		lit = (pinball.lanes & (1 << lane)) != 0 or (pinball.skill_lane == lane and _blink())
	elif insert.begins_with(DROP):
		lit = (pinball.drops & (1 << _index(insert, DROP))) != 0
	elif insert.begins_with(DOCK):
		var turn := floori(time * PinballFeel.RING_HZ)
		lit = pinball.dock_lit and posmod(turn - _index(insert, DOCK), RING) < PinballFeel.RING_LIT
	elif insert.begins_with(MULTIPLIER):
		lit = pinball.multiplier >= _index(insert, MULTIPLIER) + 2
	elif insert == ORBIT_LEFT or insert == ORBIT_RIGHT:
		var side := 0 if insert == ORBIT_LEFT else 1
		var combo := time < _combo_until and side != _combo_from
		lit = (pinball.multiball or combo) and _blink()
	elif insert == SAVE:
		lit = pinball.saving and _blink()
	return lit


# A numbered insert's index from 0 (InsertLane1: 0).
static func _index(insert: String, prefix: String) -> int:
	return insert.trim_prefix(prefix).to_int() - 1


func _blink() -> bool:
	return fmod(time * PinballFeel.BLINK_HZ, 1.0) < 0.5


# Whether `insert` is in the chase's lit run at `hz` steps a second.
func _chased(insert: StringName, hz: float) -> bool:
	var at := chase.find(insert)
	if at < 0:
		return false
	return posmod(floori(time * hz) - at, chase.size()) < PinballFeel.CHASE_LIT


# 1 at `started`, down to 0 over `seconds`; 0 outside.
func _fading(started: float, seconds: float) -> float:
	var since := time - started
	if since < 0.0 or since >= seconds:
		return 0.0
	return 1.0 - since / seconds
