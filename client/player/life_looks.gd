class_name LifeLooks
extends RefCounted
## The greybox looks of the life states (the M4 ADR's D8 (a), placeholders "distinct at a glance in
## a `shot`"): a knocked-down player is their capsule as a ragdoll in their colour (RagdollView, the
## knockdown ADR's KE7); a body the same ragdoll, unmarked, as a limp player looks (#1739, KD7 (a)
## amended: no grey, no cross);
## invulnerability a translucent white shell that pulses; a crouched player the shorter crouched
## capsule (the crouch ADR, KE7, until #522's clips). Shared by RagdollView, the own
## PlayerController, RemotePlayerBody and the body views (client/world/body_views.gd), sized from
## the client's own copy of the mode's PlayerRules.

## A player's colour where no roster gives one (offline: the dev room, the controller's tests);
## on a session a body wears its player's colour (BodyColours, #551).
const PLAYER_COLOUR := Color(0.25, 0.45, 0.85)
const SHELL_COLOUR := Color(1.0, 1.0, 1.0, 0.35)
## How much bigger than the capsule the shell is, in metres, and how fast it pulses.
const SHELL_MARGIN := 0.08
const SHELL_PULSES_PER_S := 2.0


## A capsule of the rules' size in `colour`, of the crouched capsule's height where `crouched` (the
## crouch ADR, KE7: the greybox's crouch until #522's clips replace it).
static func capsule(
	rules: PlayerRules, colour: Color, margin := 0.0, crouched := false
) -> CapsuleMesh:
	var mesh := CapsuleMesh.new()
	mesh.radius = rules.capsule_radius_m + margin
	mesh.height = rules.height_of(crouched) + margin * 2.0
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	mesh.material = material
	return mesh


## Where a capsule mesh stands, from the feet; the crouched capsule where `crouched`.
static func standing(rules: PlayerRules, crouched := false) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0.0, rules.height_of(crouched) * 0.5, 0.0))


## The invulnerable shell: a translucent white capsule a little larger than the body (crouched
## where `crouched`), unshaded, whose alpha pulse() moves.
static func shell(rules: PlayerRules, crouched := false) -> CapsuleMesh:
	var mesh := capsule(rules, SHELL_COLOUR, SHELL_MARGIN, crouched)
	var material := mesh.material as StandardMaterial3D
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mesh


## The shell's alpha at `seconds`: between a third and the whole of SHELL_COLOUR's.
static func shell_alpha(seconds: float) -> float:
	var wave := 0.5 + 0.5 * sin(seconds * TAU * SHELL_PULSES_PER_S)
	return SHELL_COLOUR.a * lerpf(0.35, 1.0, wave)


## Sets `shell`'s alpha for `seconds` (its material is its own).
static func pulse(shell_mesh: MeshInstance3D, seconds: float) -> void:
	var capsule_mesh := shell_mesh.mesh as CapsuleMesh
	var material := capsule_mesh.material as StandardMaterial3D
	material.albedo_color.a = shell_alpha(seconds)
