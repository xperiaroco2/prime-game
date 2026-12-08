class_name PinballMomentEvent
extends MatchEvent
## A moment of the lobby's pinball that the whole state alone does not tell (ARCHITECTURE §4.2,
## §7.1.22; #1760): a scored hit, with its target (a PinballTarget's id), its ball and the points
## it added, bonuses included; or a ball saved (no target, no points). The flags say which goals
## the hit made: the skill shot, the orbits' combo, the multiball's jackpot, the multiball's start;
## `saved`, a ball the save brought back. One per target and ball a tick: a spinner's turns in one
## tick add up (Pinball.report queues, PinballTicks emits). The table's lights, the score pop, the
## backbox's texts and the sounds play from it. Public: everyone watches the same game.
## Audience: everyone.

## The kind of audience() (ModeCheck reads it without an instance).
const AUDIENCE_KIND := Audience.Kind.EVERYONE

## The game's serial (PinballState.game).
var game := 0
## The target hit, or &"" for a moment that is no hit (a ball saved).
var target := &""
## The table's ball id, or -1 (a hit naming no ball: StubTable's).
var ball := -1
## The points the moment added to the score.
var points := 0
var skill := false
var combo := false
var jackpot := false
var multiball := false
var saved := false


func event_name() -> StringName:
	return &"PinballMoment"


func audience() -> Audience:
	return Audience.everyone()


func to_dict() -> Dictionary:
	return {
		"game": game,
		"target": target,
		"ball": ball,
		"points": points,
		"skill": skill,
		"combo": combo,
		"jackpot": jackpot,
		"multiball": multiball,
		"saved": saved,
	}
