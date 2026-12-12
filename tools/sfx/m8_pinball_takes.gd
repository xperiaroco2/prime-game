extends "res://tools/sfx/synth_voices.gd"
## The pinball's hits and goals (#1761, the decision page of #1741: its feedback table's "Звук"):
## two takes of each, a function `_<take>` returning its samples before the scaling, as the other
## M8 takes (m8_synth.gd's PICKS names the picked one). Notes in C major, as the drain's and the
## best's: the lane's ding is the chord's top, the fanfare and the jackpot's bell land on C.

const C5 := 523.25
const E5 := 659.25
const G5 := 783.99
const C6 := 1046.5
const E6 := 1318.5
const G4 := 392.0
## The table's hold of a ball in the dock (levels/pinball/pinball_table_spec.tres's dock_hold_s):
## the dock's sound plays at the catch, its kick-out when the table throws the ball.
const DOCK_HOLD_S := 1.0


## A pop bumper, b: a rubber "thwop" (a short sweep down from 450 Hz) under a solenoid's snap and a
## short ring on G5 (take a is m8_lobby_takes' _pinball_bumper_a, #1674's sound of every hit).
func _pinball_bumper_b() -> PackedFloat32Array:
	var out := _buf(0.3)
	_noise(
		out,
		0.0,
		0.025,
		1.0,
		Vector2(0.0005, 0.006),
		Shape.HIGH,
		Vector2(2500.0, 2500.0),
		0.7,
		SEED + 100
	)
	_tone(out, 0.0, 0.14, Vector2(450.0, 160.0), Vector2(0.001, 0.035), 0.9)
	_fm(out, 0.004, 0.25, G5, G5, 2.0, 1.5, 0.002, 0.05, 0.25)
	return out


## A sling, a: a sharp snap, a bright crack and a tight rubber "tack", too short to chirp.
func _pinball_sling_a() -> PackedFloat32Array:
	var out := _buf(0.1)
	_noise(
		out,
		0.0,
		0.02,
		1.4,
		Vector2(0.0003, 0.004),
		Shape.HIGH,
		Vector2(3500.0, 3500.0),
		0.7,
		SEED + 110
	)
	_tone(out, 0.0, 0.035, Vector2(900.0, 600.0), Vector2(0.0005, 0.008), 0.6, 0.0, Wave.TRIANGLE)
	return out


## A sling, b: a click with a low knock, like a switch thrown hard.
func _pinball_sling_b() -> PackedFloat32Array:
	var out := _buf(0.14)
	_noise(
		out,
		0.0,
		0.03,
		2.5,
		Vector2(0.0003, 0.006),
		Shape.BAND,
		Vector2(2200.0, 1600.0),
		2.5,
		SEED + 112
	)
	_tone(out, 0.0, 0.1, Vector2(240.0, 120.0), Vector2(0.001, 0.025), 0.7)
	return out


## A drop target falling, a: a hollow plastic clack and the target's thud as it lands below.
func _pinball_drop_a() -> PackedFloat32Array:
	var out := _buf(0.3)
	_noise(
		out,
		0.0,
		0.06,
		4.0,
		Vector2(0.0005, 0.014),
		Shape.BAND,
		Vector2(700.0, 700.0),
		5.0,
		SEED + 120
	)
	_noise(
		out,
		0.0,
		0.015,
		0.4,
		Vector2(0.0003, 0.003),
		Shape.HIGH,
		Vector2(3000.0, 3000.0),
		0.7,
		SEED + 121
	)
	_tone(out, 0.04, 0.12, Vector2(150.0, 90.0), Vector2(0.002, 0.025), 0.35)
	return out


## A drop target falling, b: a woody clack, then a short rattle as it drops.
func _pinball_drop_b() -> PackedFloat32Array:
	var out := _buf(0.3)
	_noise(
		out,
		0.0,
		0.06,
		3.5,
		Vector2(0.0005, 0.015),
		Shape.BAND,
		Vector2(950.0, 600.0),
		3.5,
		SEED + 122
	)
	var rattles: Array[float] = [1300.0, 1150.0, 1450.0]
	for i in rattles.size():
		_noise(
			out,
			0.06 + 0.035 * i,
			0.03,
			1.4 / (i + 1),
			Vector2(0.0005, 0.006),
			Shape.BAND,
			Vector2(rattles[i], rattles[i]),
			3.0,
			SEED + 123 + i
		)
	_tone(out, 0.04, 0.1, Vector2(220.0, 140.0), Vector2(0.006, 0.02), 0.2)
	return out


## A spinner's turn, a: a tiny bright tick (a wire flicking past its switch), a faint C7 in it.
func _pinball_spinner_a() -> PackedFloat32Array:
	var out := _buf(0.05)
	_noise(
		out,
		0.0,
		0.015,
		1.3,
		Vector2(0.0002, 0.003),
		Shape.BAND,
		Vector2(4200.0, 4200.0),
		2.0,
		SEED + 130
	)
	_tone(out, 0.0, 0.035, Vector2(C6 * 2.0, C6 * 2.0), Vector2(0.0005, 0.006), 0.15)
	return out


## A spinner's turn, b: a softer, lower tick with a little metallic ring.
func _pinball_spinner_b() -> PackedFloat32Array:
	var out := _buf(0.08)
	_noise(
		out,
		0.0,
		0.02,
		0.9,
		Vector2(0.0003, 0.004),
		Shape.BAND,
		Vector2(2600.0, 2600.0),
		3.0,
		SEED + 132
	)
	_fm(out, 0.0, 0.07, 3200.0, 3200.0, 1.41, 0.8, 0.0005, 0.015, 0.25)
	return out


## A top lane lit, a: a ding, a small bell on G6 (the chord's fifth, so the chord completes it).
func _pinball_lane_a() -> PackedFloat32Array:
	var out := _buf(0.45)
	_fm(out, 0.0, 0.45, G5 * 2.0, G5 * 2.0, 3.5, 0.9, 0.002, 0.12, 0.6)
	_tone(out, 0.0, 0.45, Vector2(G5 * 2.0, G5 * 2.0), Vector2(0.002, 0.14), 0.35)
	return out


## A top lane lit, b: a rollover switch's tick and a soft chime on G5.
func _pinball_lane_b() -> PackedFloat32Array:
	var out := _buf(0.6)
	_noise(
		out,
		0.0,
		0.015,
		0.5,
		Vector2(0.0003, 0.004),
		Shape.HIGH,
		Vector2(3000.0, 3000.0),
		0.7,
		SEED + 140
	)
	_tone(out, 0.01, 0.55, Vector2(G5, G5), Vector2(0.003, 0.16), 0.6)
	_tone(out, 0.01, 0.55, Vector2(G5 * 3.0, G5 * 3.0), Vector2(0.003, 0.07), 0.15)
	return out


## All three lanes lit, a: the lane's bell as a C major chord, rolled up C-E-G-C, over a soft C5.
func _pinball_lanes_a() -> PackedFloat32Array:
	var out := _buf(1.1)
	var notes: Array[float] = [C6, E6, G5 * 2.0, C6 * 2.0]
	for i in notes.size():
		_fm(out, 0.045 * i, 1.05, notes[i], notes[i], 3.5, 0.8, 0.002, 0.24, 0.32)
		_tone(out, 0.045 * i, 1.05, Vector2(notes[i], notes[i]), Vector2(0.002, 0.28), 0.18)
	_tone(out, 0.0, 1.05, Vector2(C5, C5), Vector2(0.004, 0.4), 0.2)
	return out


## All three lanes lit, b: the chord struck at once, warmer (square, low-passed), a little longer.
func _pinball_lanes_b() -> PackedFloat32Array:
	var out := _buf(1.3)
	var notes: Array[float] = [C5, E5, G5, C6]
	for f: float in notes:
		_tone(out, 0.0, 1.25, Vector2(f, f), Vector2(0.004, 0.4), 0.28, 0.004, Wave.SQUARE, 3200.0)
	_fm(out, 0.0, 0.8, C6 * 2.0, C6 * 2.0, 3.5, 0.6, 0.002, 0.2, 0.2)
	return out


## An orbit (or a combo), a: a whoosh round the loop, rising and back.
func _pinball_orbit_a() -> PackedFloat32Array:
	var out := _buf(0.55)
	_whoosh(out, 0.0, 0.55, 500.0, 2200.0, 1.0, SEED + 150)
	return out


## An orbit, b: a whoosh with a rising whistle on top, as the ball rides the rail.
func _pinball_orbit_b() -> PackedFloat32Array:
	var out := _buf(0.6)
	_whoosh(out, 0.0, 0.6, 400.0, 1800.0, 0.9, SEED + 152)
	_tone(out, 0.05, 0.45, Vector2(900.0, 1700.0), Vector2(0.12, 0.25), 0.18)
	return out


## The skill shot, a: a brass fanfare, "ta-ta-taaa" on G4, C5, E5 into a C major chord ringing out
## (its notes a hair apart, so their vibrato does not move as one).
func _pinball_skill_a() -> PackedFloat32Array:
	var out := _buf(1.3)
	var notes: Array[float] = [G4, C5, E5]
	for i in notes.size():
		_brass(out, 0.09 * i, 0.1, notes[i], 0.45)
	var chord: Array[float] = [C5 * 0.998, E5 * 1.002, G5 * 0.999, C6 * 1.001]
	for f: float in chord:
		_brass(out, 0.27, 1.0, f, 0.22, 0.4)
	return out


## The skill shot, b: a quick rising run of bells into a bright C6 bell, lighter than the brass.
func _pinball_skill_b() -> PackedFloat32Array:
	var out := _buf(1.2)
	var notes: Array[float] = [C5, E5, G5, C6, E6]
	for i in notes.size():
		_fm(out, 0.06 * i, 0.3, notes[i], notes[i], 3.5, 0.7, 0.002, 0.08, 0.3)
	_fm(out, 0.32, 0.85, C6 * 2.0, C6 * 2.0, 3.5, 1.0, 0.002, 0.28, 0.45)
	_brass(out, 0.32, 0.8, C5, 0.25)
	return out


## The multiball, a: a launch siren, a soft square tone rising and falling twice (500 to 1100 Hz),
## then the launch's spring (the second ball going in).
func _pinball_multiball_a() -> PackedFloat32Array:
	var out := _buf(1.95)
	for i in 2:
		_tone(
			out,
			0.8 * i,
			0.45,
			Vector2(500.0, 1100.0),
			Vector2(0.02, 0.6),
			0.4,
			0.0,
			Wave.SQUARE,
			2000.0
		)
		_tone(
			out,
			0.8 * i + 0.45,
			0.35,
			Vector2(1100.0, 600.0),
			Vector2(0.005, 0.25),
			0.4,
			0.0,
			Wave.SQUARE,
			2000.0
		)
	_tone(out, 1.6, 0.25, Vector2(140.0, 520.0), Vector2(0.002, 0.1), 0.6, 0.05, Wave.TRIANGLE)
	return out


## The multiball, b: an air-raid siren winding up once (a saw, 250 to 900 Hz) over a low rumble,
## with the launch's spring at the end.
func _pinball_multiball_b() -> PackedFloat32Array:
	var out := _buf(1.8)
	_tone(out, 0.0, 1.3, Vector2(250.0, 900.0), Vector2(0.3, 3.0), 0.45, 0.01, Wave.SAW, 2500.0)
	_tone(out, 1.3, 0.45, Vector2(900.0, 500.0), Vector2(0.005, 0.2), 0.45, 0.01, Wave.SAW, 2500.0)
	_noise(out, 0.0, 1.5, 0.3, Vector2(0.4, 1.0), Shape.LOW, Vector2(180.0, 260.0), 0.8, SEED + 160)
	_tone(out, 1.35, 0.25, Vector2(140.0, 520.0), Vector2(0.002, 0.1), 0.5, 0.05, Wave.TRIANGLE)
	return out


## The jackpot, a: a big hit, a knocker's boom under a crash and a long bright bell on C.
func _pinball_jackpot_a() -> PackedFloat32Array:
	var out := _buf(1.6)
	_tone(out, 0.0, 0.5, Vector2(110.0, 45.0), Vector2(0.002, 0.15), 1.0)
	_noise(
		out,
		0.0,
		0.6,
		0.6,
		Vector2(0.001, 0.15),
		Shape.HIGH,
		Vector2(2500.0, 1500.0),
		0.7,
		SEED + 170
	)
	_fm(out, 0.01, 1.55, C6, C6, 3.5, 1.4, 0.002, 0.45, 0.4)
	_fm(out, 0.01, 1.55, G5, G5, 3.5, 1.0, 0.002, 0.45, 0.3)
	return out


## The jackpot, b: two quick knocks, then a crash and the chord's bells over a brass C5 and the low
## boom, the longest sound of the table.
func _pinball_jackpot_b() -> PackedFloat32Array:
	var out := _buf(2.0)
	for i in 2:
		_thud(out, 0.12 * i, 120.0, 0.9, SEED + 172 + i)
		_noise(
			out,
			0.12 * i,
			0.03,
			0.9,
			Vector2(0.0005, 0.008),
			Shape.HIGH,
			Vector2(2000.0, 2000.0),
			0.7,
			SEED + 175 + i
		)
	_noise(
		out,
		0.24,
		0.6,
		0.6,
		Vector2(0.001, 0.15),
		Shape.HIGH,
		Vector2(2500.0, 1500.0),
		0.7,
		SEED + 177
	)
	for f: float in [C6, E6, G5 * 2.0]:
		_fm(out, 0.24, 1.7, f, f, 3.5, 1.1, 0.002, 0.4, 0.28)
	_brass(out, 0.24, 1.3, C5, 0.3, 0.4)
	_tone(out, 0.24, 0.6, Vector2(130.0, 65.0), Vector2(0.002, 0.2), 0.8)
	return out


## A ball saved, a: a short beep, two quick notes up to the tonic (G5, C6), softer than the drain's
## squares.
func _pinball_save_a() -> PackedFloat32Array:
	var out := _buf(0.3)
	_tone(out, 0.0, 0.1, Vector2(G5, G5), Vector2(0.003, 0.2), 0.5, 0.0, Wave.TRIANGLE)
	_tone(out, 0.11, 0.17, Vector2(C6, C6), Vector2(0.003, 0.08), 0.5, 0.0, Wave.TRIANGLE)
	return out


## A ball saved, b: one short soft beep on C6 (a sine with a little bite).
func _pinball_save_b() -> PackedFloat32Array:
	var out := _buf(0.2)
	_tone(out, 0.0, 0.18, Vector2(C6, C6), Vector2(0.003, 0.08), 0.6)
	_tone(out, 0.0, 0.18, Vector2(C6 * 3.0, C6 * 3.0), Vector2(0.003, 0.03), 0.12)
	return out


## The dock unlit, a (the engineer's word on #1761, 2026-12-12: "a dull thud with the ball
## kick-out"): the ball drops into the saucer, a dull low thud; the table holds it DOCK_HOLD_S, then
## the kicker's solenoid knocks it out with a short click, and the ball rolls off, a faint rumble.
func _pinball_dock_a() -> PackedFloat32Array:
	var out := _buf(DOCK_HOLD_S + 0.45)
	_thud(out, 0.0, 120.0, 1.0, SEED + 170)
	_thud(out, DOCK_HOLD_S, 190.0, 0.8, SEED + 171)
	_noise(
		out,
		DOCK_HOLD_S,
		0.025,
		1.2,
		Vector2(0.0005, 0.006),
		Shape.BAND,
		Vector2(2400.0, 1800.0),
		2.5,
		SEED + 172
	)
	_noise(
		out,
		DOCK_HOLD_S + 0.06,
		0.38,
		0.35,
		Vector2(0.03, 0.12),
		Shape.LOW,
		Vector2(500.0, 250.0),
		0.8,
		SEED + 173
	)
	return out


## The dock unlit, b (the fresh critic's pick, with its fixes): the ball lands in the saucer, a
## dull thud with a short metal clonk (the cup); the table holds it DOCK_HOLD_S, then the kicker
## knocks it out, a low knock sweeping up with a solenoid's click, and it rolls away at once.
func _pinball_dock_b() -> PackedFloat32Array:
	var out := _buf(DOCK_HOLD_S + 0.32)
	_thud(out, 0.0, 130.0, 1.0, SEED + 144)
	_fm(out, 0.0, 0.12, 330.0, 300.0, 1.4, 1.5, 0.001, 0.025, 0.3)
	_tone(
		out,
		DOCK_HOLD_S,
		0.09,
		Vector2(110.0, 240.0),
		Vector2(0.002, 0.03),
		0.7,
		0.0,
		Wave.SQUARE,
		700.0
	)
	_noise(
		out,
		DOCK_HOLD_S,
		0.03,
		1.0,
		Vector2(0.0005, 0.008),
		Shape.BAND,
		Vector2(1600.0, 1200.0),
		2.0,
		SEED + 145
	)
	_whoosh(out, DOCK_HOLD_S + 0.03, 0.24, 300.0, 700.0, 0.4, SEED + 146)
	return out


## A brass note at `at` s for `length` s on `f`: a saw low-passed, swelling in fast, with a
## little vibrato, its decay's time constant `decay` times its length.
func _brass(
	out: PackedFloat32Array, at: float, length: float, f: float, gain: float, decay := 1.0
) -> void:
	_tone(
		out,
		at,
		length,
		Vector2(f, f),
		Vector2(0.015, length * decay),
		gain,
		0.006,
		Wave.SAW,
		f * 5.0
	)
