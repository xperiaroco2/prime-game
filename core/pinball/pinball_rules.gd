class_name PinballRules
extends ContentPart
## The pinball's goals (#1753, #1741; ARCHITECTURE §7.1.22, §9.4; GDD §3 "The pinball"): which of
## UsePinball's targets form the top lanes, the drop bank, the dock and the orbits, and what each
## goal gives. The base points of every hit stay the targets' (PinballTarget); these are the bonuses
## on top and the timers. Pinball.report runs them; every number is provisional (the engineer tunes
## them on the grey table).
##
## - The skill shot: after a fresh ball's launch one top lane blinks; the ball's first hit in it
##   adds `skill_points` (any other hit first ends the chance). A flipper press shifts the lit lanes
##   and the blinking one (the lane change).
## - The top lanes: each lights when the ball passes; all lit add one to the bonus multiplier (to
##   `most_multiplier`) and go dark.
## - The drops: each stays down once hit; all down add `bank_points` and light the dock.
## - The dock: lit, it adds `dock_lit_points` and starts the multiball (`multiball_balls` balls, a
##   ball save of `multiball_save_s`, `jackpot_points` on each orbit while it runs); the drops stand
##   up when it ends (one ball left).
## - The orbits: a second orbit within `combo_s` of the last adds `combo_points`.
## - The ball save: a ball lost within `first_save_s` (the first ball) or `save_s` (the others) of
##   its launch comes back once, the game's ball count unchanged, with no new save or skill shot; a
##   multiball's save brings back every ball lost while it runs.
## - The end-of-ball bonus: `bonus_per_hit` per hit of the ball times the multiplier; then the
##   multiplier and the lit lanes reset.

## The most top lanes and drops (each a bit of PinballState's `lanes` and `drops`, a u8).
const MOST_BITS := 8
## The most balls a multiball holds (the table's MOST_BALLS, the snapshot's).
const MOST_BALLS := 2

## The top lanes' target ids, left to right (the lane change shifts along this order).
@export var lanes: Array[StringName] = []
@export var skill_points := 0
@export var most_multiplier := 1
## The drop bank's target ids.
@export var drops: Array[StringName] = []
@export var bank_points := 0
## The dock's target id.
@export var dock := &""
@export var dock_lit_points := 0
@export var multiball_balls := 2
@export var multiball_save_s := 0.0
@export var jackpot_points := 0
## The orbits' target ids.
@export var orbits: Array[StringName] = []
@export var combo_s := 0.0
@export var combo_points := 0
@export var first_save_s := 0.0
@export var save_s := 0.0
@export var bonus_per_hit := 0
## The RngStreams purpose that draws the skill shot's blinking lane.
@export var rng_purpose := &"pinball_skill"


## The problems of these rules against `targets`, the game's (UsePinball.targets).
func problems_with(targets: Array[PinballTarget]) -> PackedStringArray:
	var found := PackedStringArray()
	var ids: Array[StringName] = []
	for target: PinballTarget in targets:
		if target != null:
			ids.append(target.id)
	var named: Array[StringName] = []
	named.append_array(lanes)
	named.append_array(drops)
	named.append_array(orbits)
	if dock != &"":
		named.append(dock)
	for id: StringName in named:
		if not ids.has(id):
			found.append("PinballRules names %s, which is no target of the game" % id)
	for group: Array[StringName] in [lanes, drops, orbits]:
		var seen: Dictionary[StringName, bool] = {}
		for id: StringName in group:
			if seen.has(id):
				found.append("PinballRules names %s twice in one group" % id)
			seen[id] = true
	if lanes.size() > MOST_BITS or drops.size() > MOST_BITS:
		found.append("PinballRules has more than %d lanes or drops" % MOST_BITS)
	append_found(
		found,
		[
			out_of_bounds("most_multiplier", most_multiplier, 1, 9),
			out_of_bounds("multiball_balls", multiball_balls, 1, MOST_BALLS),
			out_of_bounds("skill_points", skill_points, 0, 1000000),
			out_of_bounds("bank_points", bank_points, 0, 1000000),
			out_of_bounds("dock_lit_points", dock_lit_points, 0, 1000000),
			out_of_bounds("jackpot_points", jackpot_points, 0, 1000000),
			out_of_bounds("combo_points", combo_points, 0, 1000000),
			out_of_bounds("bonus_per_hit", bonus_per_hit, 0, 100000),
			out_of_bounds("combo_s", combo_s, 0.0, 60.0),
			out_of_bounds("first_save_s", first_save_s, 0.0, 60.0),
			out_of_bounds("save_s", save_s, 0.0, 60.0),
			out_of_bounds("multiball_save_s", multiball_save_s, 0.0, 60.0),
		]
	)
	return found
