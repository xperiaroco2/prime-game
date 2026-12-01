class_name PhaseSpec
extends ContentPart
## One phase of a game mode (ARCHITECTURE §3.1, §9.3): the phase class with its settings, the
## intents it accepts and from whom, its tick systems in order, whether it checks the win
## conditions, whether the match clock runs, its voice rule, its level and whether snapshots are
## sent. On each entry Match creates a fresh object of `phase_class` (a Phase) and drops it on
## exit (§9.1).

## Which level the phase plays in: none, the mode's lobby, or the match's map.
enum Level { NONE, LOBBY, MAP }

@export var id: StringName
## A script extending Phase.
@export var phase_class: Script
## The phase class's settings, in seconds and whole numbers (Countdown: `seconds`).
@export var settings: Dictionary[StringName, float] = {}
@export var accepts: Array[AcceptSpec] = []
@export var tick_systems: Array[TickSystem] = []
@export var checks_wins := false
@export var clock_runs := false
## Null: nobody hears anybody.
@export var voice_rule: VoiceRule
@export var level := Level.NONE
@export var snapshots := false
## What a hit to 0 health does here (#1439; ARCHITECTURE §7.1.10, §7.1.21). Null: the victim is
## knocked down (LifeRules.knock_down). A GoLimp: the victim goes limp for its limp_s instead and
## gets up at full health (the base mode's Lobby and Countdown); the phase needs a LimpTicks.
@export var hit_limp: GoLimp
## Whether a landed hit here is everyone's to see (#1731, the engineer's (b)): beside the victim's
## own Damaged, a strike that takes health sends everyone a HitLanded naming only the victim's
## peer, and every client plays its flinch; other damage (the ship zap) sends none.
## On in the base mode's Lobby, Countdown and Round (the engineer's yes for the Round, #1731,
## issuecomment-7293304582); off by default, where a hit stays the victim's alone (everyone sees
## only the Swung).
@export var public_hits := false


## A fresh phase object, or null when `phase_class` is missing or not a Phase.
func create_phase() -> Phase:
	var script := phase_class as GDScript
	if script == null or not script.can_instantiate():
		return null
	var created: Variant = script.new()
	if created is Phase:
		var phase: Phase = created
		phase.spec = self
		return phase
	return null


## The flags of AcceptSpec.From under which `intent` is accepted; 0 when it is not.
func senders_of(intent: StringName) -> int:
	var flags := 0
	for entry: AcceptSpec in accepts:
		if entry != null and entry.intent == intent:
			flags |= entry.from
	return flags


func check(_mode: GameMode) -> PackedStringArray:
	var found := PackedStringArray()
	if id.is_empty():
		found.append("a phase has no id")
	var phase := create_phase()
	if phase == null:
		found.append("phase %s: phase_class is not a script extending Phase" % id)
	else:
		for message: String in phase.check_settings(settings):
			found.append("phase %s: %s" % [id, message])
	for entry: AcceptSpec in accepts:
		if entry == null:
			found.append("phase %s: an empty accepts entry" % id)
		elif not Intents.ALL.has(entry.intent):
			found.append("phase %s accepts %s, which is no intent" % [id, entry.intent])
		elif entry.from == 0:
			found.append("phase %s accepts %s from nobody" % [id, entry.intent])
		elif entry.from & ~AcceptSpec.ALL_FROM != 0:
			var stray := entry.from & ~AcceptSpec.ALL_FROM
			var text := "phase %s accepts %s from bits %d, which name no sender%s"
			var hint := " (8 was the ghosts', retired)" if stray & 8 != 0 else ""
			found.append(text % [id, entry.intent, stray, hint])
	if (
		hit_limp != null
		and not tick_systems.any(func(s: TickSystem) -> bool: return s is LimpTicks)
	):
		# GoLimp's own check (LimpTicks.problems) looks mode-wide: a phase of its own without one
		# would leave a hit's limp lying for good.
		found.append("phase %s: hit_limp needs a LimpTicks in its tick_systems" % id)
	return found
