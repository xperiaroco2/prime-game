extends "res://tools/sfx/synth_voices.gd"
## The M8 footsteps (#1746, the engineer's (a)): a metal set (the station's plates, the ship's
## grates and ramp) and a soft one (the landing pad), five variants each, as each Impact Sounds
## surface has (SfxSet.FOOTSTEP_VARIANTS). Two takes of each set for the engineer's ear: `a` and
## `b`; m8_synth.gd's PICKS names the one in the game. Each function `_<take><variant>` returns its
## samples before the scaling; the variants differ by pitch, weight and seed, as steps do.

## How much the variants spread: a pitch scale and a level each.
const PITCHES: Array[float] = [1.0, 0.94, 1.07, 0.97, 1.04]
const WEIGHTS: Array[float] = [1.0, 0.9, 0.95, 1.05, 0.85]


## Metal a, a plate: the heel's dull thud and a short clank of the plate (an FM pair at an
## inharmonic ratio), a tick of the sole on top.
func _metal_plate(i: int) -> PackedFloat32Array:
	var out := _buf(0.32)
	var p := PITCHES[i]
	var w := WEIGHTS[i]
	_thud(out, 0.0, 120.0 * p, 0.7 * w, SEED + 600 + i)
	_fm(out, 0.004, 0.22, 820.0 * p, 760.0 * p, 2.76, 1.4, 0.001, 0.045, 0.35 * w)
	_fm(out, 0.006, 0.16, 1930.0 * p, 1880.0 * p, 1.41, 0.8, 0.001, 0.03, 0.12 * w)
	_noise(
		out,
		0.0,
		0.04,
		0.25 * w,
		Vector2(0.0005, 0.008),
		Shape.BAND,
		Vector2(4200.0 * p, 2600.0 * p),
		1.5,
		SEED + 610 + i
	)
	return out


## Metal b, a grate: the thud, then the bars' short rattle (a few clicks a few ms apart) and a
## low hollow ring under the grate.
func _metal_grate(i: int) -> PackedFloat32Array:
	var out := _buf(0.34)
	var p := PITCHES[i]
	var w := WEIGHTS[i]
	_thud(out, 0.0, 105.0 * p, 0.65 * w, SEED + 620 + i)
	for k in 4:
		_noise(
			out,
			0.003 + 0.011 * k + 0.002 * i,
			0.02,
			(0.3 - 0.05 * k) * w,
			Vector2(0.0003, 0.004),
			Shape.BAND,
			Vector2(3100.0 * p, 2400.0 * p),
			2.5,
			SEED + 630 + 10 * i + k
		)
	_tone(out, 0.004, 0.25, Vector2(310.0 * p, 290.0 * p), Vector2(0.002, 0.06), 0.18 * w)
	return out


## Soft a, a padded deck: a low muffled thump and the sole's short low-passed brush.
func _soft_pad(i: int) -> PackedFloat32Array:
	var out := _buf(0.28)
	var p := PITCHES[i]
	var w := WEIGHTS[i]
	_tone(out, 0.0, 0.22, Vector2(95.0 * p, 55.0 * p), Vector2(0.004, 0.05), 0.7 * w)
	_noise(
		out,
		0.0,
		0.16,
		0.5 * w,
		Vector2(0.006, 0.045),
		Shape.LOW,
		Vector2(700.0 * p, 250.0 * p),
		0.7,
		SEED + 640 + i
	)
	return out


## Soft b, rubber matting: a lighter thump and a slightly brighter scuff that drags a little.
func _soft_mat(i: int) -> PackedFloat32Array:
	var out := _buf(0.3)
	var p := PITCHES[i]
	var w := WEIGHTS[i]
	_tone(out, 0.0, 0.18, Vector2(130.0 * p, 80.0 * p), Vector2(0.003, 0.04), 0.5 * w)
	_noise(
		out,
		0.01,
		0.2,
		0.45 * w,
		Vector2(0.015, 0.06),
		Shape.BAND,
		Vector2(1300.0 * p, 500.0 * p),
		0.8,
		SEED + 650 + i
	)
	return out


func _step_metal_a0() -> PackedFloat32Array:
	return _metal_plate(0)


func _step_metal_a1() -> PackedFloat32Array:
	return _metal_plate(1)


func _step_metal_a2() -> PackedFloat32Array:
	return _metal_plate(2)


func _step_metal_a3() -> PackedFloat32Array:
	return _metal_plate(3)


func _step_metal_a4() -> PackedFloat32Array:
	return _metal_plate(4)


func _step_metal_b0() -> PackedFloat32Array:
	return _metal_grate(0)


func _step_metal_b1() -> PackedFloat32Array:
	return _metal_grate(1)


func _step_metal_b2() -> PackedFloat32Array:
	return _metal_grate(2)


func _step_metal_b3() -> PackedFloat32Array:
	return _metal_grate(3)


func _step_metal_b4() -> PackedFloat32Array:
	return _metal_grate(4)


func _step_soft_a0() -> PackedFloat32Array:
	return _soft_pad(0)


func _step_soft_a1() -> PackedFloat32Array:
	return _soft_pad(1)


func _step_soft_a2() -> PackedFloat32Array:
	return _soft_pad(2)


func _step_soft_a3() -> PackedFloat32Array:
	return _soft_pad(3)


func _step_soft_a4() -> PackedFloat32Array:
	return _soft_pad(4)


func _step_soft_b0() -> PackedFloat32Array:
	return _soft_mat(0)


func _step_soft_b1() -> PackedFloat32Array:
	return _soft_mat(1)


func _step_soft_b2() -> PackedFloat32Array:
	return _soft_mat(2)


func _step_soft_b3() -> PackedFloat32Array:
	return _soft_mat(3)


func _step_soft_b4() -> PackedFloat32Array:
	return _soft_mat(4)
