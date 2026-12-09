class_name CharacterRig
extends Node3D
## One avatar's character (#522, ARCHITECTURE §4.7.53): an instance of a CharacterSet's scene,
## turned to face -Z (the art faces +Z), playing AvatarClips' plan on an AnimationTree:
##
##   base (a Transition of SLOTS, each through its own TimeScale, cross-faded) -> carry (Blend2 with
##   Carry_Upper, filtered to the profile's carry root and every bone below it) -> grip (Blend2
##   with the profile's grip pose, filtered to the bones below the Hand socket's bone) -> wrist
##   (Blend2 with the grip's wrist pose, filtered to the Hand socket's bone) -> shot (a OneShot of
##   the pick-up or put-down clip) -> output; the carry, the grip, the wrist and the shot only with
##   their clips (#1693, #1788)
##
## The grip (#1788) closes the hand round a held item: set_grip() fades it in over GRIP_FADE_S
## while the hand holds one in its fist (ItemView.grips: ItemViews, a picture's puppet), whatever
## clip plays, so the relaxed idle, walk, crouch and talk hands hold it as the runs' fist does. Its
## pose is one still frame of the profile's grip_clip, built at make() into the player's own library
## GRIP_LIBRARY. The held item says what the wrist does (ItemView.wrist, a Wrist): a blade (the
## knife) fades in the wrist layer, the hand's bone at that frame's rotation turned by the
## profile's grip_wrist, and on top a WristAim turns the hand every frame so the blade's line in the
## fist (the profile's grip_aim) points AIM_AHEAD, whatever the arm does (#1788: a fixed wrist
## pointed it up the forearm in the runs); an upright item (a mug) keeps the clips' wrist under a
## WristAim that holds the Grip socket's up upright (the run's swing tipped the glass); the empty
## hand and any other item keep the clips' wrist. Each aim bends the hand at most AIM_MOST_BEND off
## the forearm (an upright item's, AIM_UPRIGHT_MOST_BEND) and fades with the grip.
##
## A slot is a clip (Idle, Sprint_Fwd, Crouch_Idle, Crouch_Fwd, and Walk and Crouch_Run, #1334,
## Jog_Fwd and Crouch_Fwd filling those inputs where the character lacks them: no plan names them
## then, as its extras are the rig's extra_clips()) or a move family
## of Locomotion (Front, Back, #1334): an AnimationNodeBlendSpace2D of the family's points whose
## clip the character has, at the plan's direction, its clips kept in step
## (SYNC_MODE_CYCLIC_MUTABLE: the art MVP set's clips differ in length); a family with fewer than
## three such points plays its main clip (Jog_Fwd, Jog_Bwd) alone. The two families are never
## blended into each other: the Transition cross-fades between them as between any two slots, for
## FAMILY_XFADE_S (between standing and crouching too: those poses differ most). A family's blend
## position does not jump to the plan's direction: step() turns it there at BLEND_TURN_DPS through
## the points between (Locomotion.turn_blend; #1771: set at once, a strafe changing side spun the
## hips half round in one frame); a family that has faded out takes the new direction at once. A
## slot asked for while a cross-fade runs waits for its end (a new request restarts the fade from
## the new slot's zero, dropping the rest of the old one at once), and each slot plays at its own
## rate, so a clip fading out keeps the rate it had (one shared rate sped up a crouch run fading
## into a walk twofold, #1771). A rig made `with_look` also has a HeadLook on its skeleton (when it
## has the Neck and Head bones), turned by set_look().
##
## The jump's clips (#1772) are slots too, where the character has them (an Idle stands in
## otherwise; no plan names them then): Jump_Start plays once from the profile's jump_takeoff_s (the
## body has left the floor when a client sees the jump: its crouch before that is not played),
## Jump_Air loops, Jump_Land plays once; each restarts when switched to.
##
## The tree runs in the physics callback (PHYSICS); the skeleton applies the pose in its deferred
## update, so a socket (and an item view on it) may show the previous step's bone pose: a one-step
## lag, accepted (ARCHITECTURE §4.7.53). No root motion: the clips are in place, the tree
## has no root motion track, and the rig node never moves itself; the body's code moves the body.
## Its meshes take a tint multiplied into the surfaces' albedo: the player's body colour (#551) on
## the skin alone when the character names its skin (#1737), a dead body's as a living one's
## (#1739). It has no PhysicalBoneSimulator3D: a living rig is no ray target.

## What the held item's wrist does (#1788, set_grip): the clips' own, the blade held ahead (the
## wrist layer and the blade's aim), or the item held upright (the upright aim).
enum Wrist { CLIPS, BLADE, UPRIGHT }

## The base clips' cross-fade, the carry layer's fade and the one-shot's fades, in seconds:
## placeholders, "not a decision".
const XFADE_S := 0.15
## The cross-fade between the front and back families and between a standing and a crouching slot,
## seconds (#1771): their poses differ most (a strafe's hips turned 60 degrees one way, a back
## diagonal's the other), so XFADE_S turned the hips 50 degrees a frame.
const FAMILY_XFADE_S := 0.3
## How fast a family's blend position turns toward the plan's direction, degrees a second (#1771):
## a strafe's left-right swing (180 degrees through ahead) takes a quarter second.
const BLEND_TURN_DPS := 720.0
## The Transition's inputs, in order.
const SLOTS: Array[StringName] = [
	AvatarClips.IDLE,
	Locomotion.FRONT,
	Locomotion.BACK,
	AvatarClips.SPRINT_FWD,
	AvatarClips.CROUCH_IDLE,
	AvatarClips.CROUCH_FWD,
	AvatarClips.WALK,
	AvatarClips.CROUCH_RUN,
	AvatarClips.JUMP_START,
	AvatarClips.JUMP_AIR,
	AvatarClips.JUMP_LAND,
]
const CARRY_FADE_S := 0.2
const SHOT_FADE_S := 0.15
## The grip's fade in and out, seconds (#1788): the fingers close as the item arrives. A look, "not
## a decision".
const GRIP_FADE_S := 0.15
## The rig's own animation library on the character's player, and the grip pose's clip in it: the
## art's clips stay in the default library.
const GRIP_LIBRARY := &"rig"
const GRIP := &"rig/Grip"
const GRIP_NAME := &"Grip"
const WRIST := &"rig/Wrist"
const WRIST_NAME := &"Wrist"
## Where WristAim keeps a held blade, in the rig's frame (the character faces -Z, its right hand
## +X): ahead, about 17 degrees down and 13 out. A look, "not a decision".
const AIM_AHEAD := Vector3(0.24, -0.31, -1.0)
## How far WristAim bends the hand off the forearm at most (the clips' own bend, if more, stays):
## where the run's forearm points ahead, a blade fully ahead hooked the wrist down at a right angle
## (#1788); there the wrist alone points it ahead and at most 38 degrees up, AIM_MOST_ELBOW below
## level.
const AIM_MOST_BEND := PI / 3.0
## How far WristAim may also straighten or bend the elbow for a blade the wrist alone cannot hold
## ahead (the runs' high swing, whose forearm points up; #1788). A look, "not a decision".
const AIM_MOST_ELBOW := PI * 5.0 / 12.0
## Where WristAim turns a blade's fist about the blade, in the rig's frame: the back of the hand
## (the Grip socket's +X, out at the idle) out and a little up, the palm toward the body and down,
## so no swing shows the fist palm up under its blade (#1788), and the curled fingers clear the
## thigh in the crouch walk (straight out, they touched it). A look, "not a decision".
const AIM_KNUCKLES := Vector3(0.89, 0.45, 0.0)
## How far WristAim twists an upright item's fist about the hand before turning it upright: 105
## degrees, so a mug's glass, behind the fist along its hollow, shows beside the hand from the
## front and before it from the out side, and the curled fingers keep off the thigh (at 90 they
## touched it in the idle and the crouch walk; #1788). A fixed twist: one toward a heading fixed in
## the rig turned the fist as fast as the arm swung, and from the front it hid the glass behind the
## fist. A look, "not a decision".
const AIM_UPRIGHT_TWIST := -PI * 7.0 / 12.0
## How far WristAim bends the hand and turns the elbow at most for an upright item: the twisted
## fist needs more than AIM_MOST_BEND to stand a mug upright at the runs' swing (34 degrees off
## upright with the wrist alone; #1788). A look, "not a decision".
const AIM_UPRIGHT_MOST_BEND := PI * 5.0 / 12.0
const AIM_UPRIGHT_MOST_ELBOW := PI / 3.0
## The client's port of the art's look scripts (its static skin, art#398): they dress a model from
## a look JSON and colour its skin.
const AlienDress := preload("res://client/player/character/alien_look/alien_dress.gd")
const AlienStatic := preload("res://client/player/character/alien_look/alien_static.gd")

## The character's scene root, its skeleton, its player and the tree driving it.
var model: Node3D
var skeleton: Skeleton3D
var player: AnimationPlayer
var tree: AnimationTree
## The character's profile (CharacterProfile, #1693): the bone the carry layer starts at, the
## sockets (name -> [bone, the point in the bone's own frame, fitted carrying]: Hand where a
## one-handed item's bottom sits in the hand; Belt on the outside of the hip at the waist; Carry the
## bottom of a two-handed item held in front of the chest; each standing upright in the rig at its
## fitting pose, the idle clip's first frame, carrying with Carry_Upper's first frame on the carry
## layer's bones where the character has that clip), the clips' own speeds.
var profile: CharacterProfile

var _base: StringName = AvatarClips.IDLE
var _slot: StringName = AvatarClips.IDLE
## Per family slot: the blend position the plan asks for and the one playing (#1771).
var _blend_want: Dictionary[StringName, Vector2] = {}
var _blend_now: Dictionary[StringName, Vector2] = {}
## Per slot: the clock when it was last left; the clock counts step()'s seconds.
var _left_at: Dictionary[StringName, float] = {}
var _clock := 0.0
## The slot the plan asks for while a cross-fade runs (empty: none), and the seconds of that fade
## the tree has still to play: counted down by step() for the advance that follows it, so a held
## request never cuts the fade's last step.
var _pending: StringName = &""
var _fade_left := 0.0
## The slots built as blend spaces.
var _spaces: Array[StringName] = []
var _look: HeadLook
var _carry_target := 0.0
var _carry := 0.0
var _tint := Color.WHITE
var _sockets: Dictionary[StringName, Node3D] = {}
var _materials: Array[BaseMaterial3D] = []
var _albedo: Array[Color] = []
## Per _materials entry: a skin surface (named as the art names its skin: AlienStatic.SUFFIX or
## BODY_SUFFIX, #1737).
var _is_skin: Array[bool] = []
## Whether the character names its skin: then the player's colour goes on the skin alone.
var _names_skin := false
## The look's skin materials (a profile with a look, #1693: the alien's), tinted through the look.
var _skins: Array[ShaderMaterial] = []
## The look's detail picks (#1738, set_details): `lips`, `detail` and `detail_on`, or none.
var _details: Dictionary = {}
var _has_carry := false
var _has_shot := false
## The grip layer (#1788): built where the profile names a grip clip the character has; its weight
## now and the one it fades to.
var _has_grip := false
var _grip_target := 0.0
var _grip := 0.0
## The wrist layer (#1788): built with the grip where the profile turns the wrist (grip_wrist);
## its weight now and the one it fades to.
var _has_wrist := false
var _wrist_target := 0.0
var _wrist := 0.0
## The wrist's aim (#1788): on the Grip socket's bone where it is the Hand socket's, else null;
## what it aims (Wrist.BLADE or Wrist.UPRIGHT), its weight now and the one it fades to.
var _aim: WristAim
var _aim_for := Wrist.CLIPS
var _aim_target := 0.0
var _aim_weight := 0.0
## AvatarClips.EXTRA_CLIPS the character has (read once).
var _extras: Array[StringName] = []
## Whether the Walk slot blends into AvatarClips.WALK_DRUNK (#1730): the character has both clips.
var _drunk_walk := false


## A rig of `character`'s scene, standing in its idle clip; `with_look`: with a HeadLook (a living
## body's rig; a ragdoll's or a picture's has none).
static func make(character: CharacterSet, with_look := false) -> CharacterRig:
	var rig := CharacterRig.new()
	rig.name = "Character"
	rig.profile = (
		character.profile if character.profile != null else CharacterSet.default_profile()
	)
	rig.model = character.scene.instantiate() as Node3D
	rig.model.name = "Model"
	rig.model.rotation = Vector3(0.0, PI, 0.0)
	rig.add_child(rig.model)
	rig.skeleton = rig.model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	rig.player = rig.model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	rig._has_carry = rig.player.has_animation(AvatarClips.CARRY_UPPER)
	for clip: StringName in AvatarClips.shot_clips() + AvatarClips.OPTIONAL_SHOTS:
		rig._has_shot = rig._has_shot or rig.player.has_animation(clip)
	for clip: StringName in AvatarClips.EXTRA_CLIPS:
		if rig.player.has_animation(clip):
			rig._extras.append(clip)
	rig._has_grip = rig._add_grip_pose()
	rig._build_tree()
	rig._add_sockets()
	rig._add_aim()
	rig._own_materials()
	rig._dress()
	if with_look:
		rig._add_look()
	return rig


## Plays `plan` (AvatarClips.plan()); a RAGDOLL plan changes nothing (the body hides the rig).
func apply(plan: AvatarClips.Plan) -> void:
	if plan.base == AvatarClips.RAGDOLL:
		return
	if plan.base != _base and player.has_animation(plan.base):
		_base = plan.base
	if SLOTS.has(plan.slot):
		_pending = plan.slot if plan.slot != _slot else &""
		_switch_when_faded()
	if _spaces.has(plan.slot):
		_blend_want[plan.slot] = plan.blend
		if not _blend_now.has(plan.slot):
			_set_blend(plan.slot, Locomotion.turn_blend(plan.slot, Vector2.ZERO, plan.blend, 0.0))
	if _drunk_walk and plan.slot == AvatarClips.WALK:
		tree.set("parameters/%s/blend_position" % AvatarClips.WALK, plan.drunk)
	if SLOTS.has(plan.slot):
		tree.set("parameters/%s_rate/scale" % plan.slot, rate_of(plan))
	_carry_target = 1.0 if plan.carry and _has_carry else 0.0


## The cross-fade from slot `from` to slot `to`, seconds: FAMILY_XFADE_S between the two families
## and between standing and crouching, else XFADE_S.
static func xfade_between(from: StringName, to: StringName) -> float:
	var families: Array[StringName] = [Locomotion.FRONT, Locomotion.BACK]
	if families.has(from) and families.has(to):
		return FAMILY_XFADE_S
	var crouched: Array[StringName] = [
		AvatarClips.CROUCH_IDLE, AvatarClips.CROUCH_FWD, AvatarClips.CROUCH_RUN
	]
	return FAMILY_XFADE_S if crouched.has(from) != crouched.has(to) else XFADE_S


## The rate slot `slot` plays at (the last plan's for it).
func slot_rate(slot: StringName) -> float:
	return tree.get("parameters/%s_rate/scale" % slot) as float


## The blend position family slot `slot` plays now (the plan's, once turned there); zero before
## its first plan.
func blend_now(slot: StringName) -> Vector2:
	return _blend_now.get(slot, Vector2.ZERO)


## The tree's rate for `plan` on this character: AvatarClips' rate times the profile's
## rate_factor (#1693: each clip at the ground its stride covers), within AvatarClips' clamp.
func rate_of(plan: AvatarClips.Plan) -> float:
	var rate := plan.rate * profile.rate_factor(plan.base, plan.slot, plan.blend)
	return clampf(rate, AvatarClips.MIN_RATE, AvatarClips.MAX_RATE)


## Plays `clip` once over the base and the carry layer, then fades back; nothing for a clip the
## character lacks.
func play_one_shot(clip: StringName) -> void:
	if not _has_shot or not player.has_animation(clip):
		return
	var node := (tree.tree_root as AnimationNodeBlendTree).get_node(&"shot_clip")
	(node as AnimationNodeAnimation).animation = clip
	tree.set("parameters/shot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


## The base clip playing: the plan's `base`, the art MVP set's clip nearest the move (a family
## blends it with its neighbours).
func base_clip() -> StringName:
	return _base


## `clip`'s length in seconds at rate 1, as this character has it; 0 for a clip it lacks (the
## footsteps' clip mode times the contacts by it, #1334).
func cycle_of(clip: StringName) -> float:
	return player.get_animation(clip).length if player.has_animation(clip) else 0.0


## How long the jump clip `clip` plays on this character, seconds (AvatarClips.State's start_s and
## land_s): Jump_Start from the profile's take-off; 0 for a clip it lacks.
func jump_length(clip: StringName) -> float:
	if not player.has_animation(clip):
		return 0.0
	var length := player.get_animation(clip).length
	if clip == AvatarClips.JUMP_START:
		return maxf(length - profile.jump_takeoff_s, 0.0)
	return length


## AvatarClips.EXTRA_CLIPS this character has (AvatarClips.plan()'s `extras`).
func extra_clips() -> Array[StringName]:
	return _extras.duplicate()


## The Transition's input playing (a clip, or Locomotion.FRONT or BACK).
func base_slot() -> StringName:
	return _slot


## Whether `slot` plays as a blend space of its family's points (else as one clip).
func is_blended(slot: StringName) -> bool:
	return _spaces.has(slot)


## Turns the head by the aim against the body: `yaw` (positive to the left) and `pitch`
## (positive up), radians; nothing for a rig without a HeadLook.
func set_look(yaw: float, pitch: float) -> void:
	if _look != null:
		_look.aim_yaw = yaw
		_look.aim_pitch = pitch


## The rig's HeadLook, or null.
func head_look() -> HeadLook:
	return _look


## The carry layer's weight now (0 off, 1 on).
func carry_weight() -> float:
	return _carry


## Closes the hand round a held item (`on`) or opens it to its clips (#1788), fading over
## GRIP_FADE_S; `wrist`: what the item's wrist does (ItemView.wrist, a Wrist), else the wrist plays
## its clips. `at_once`: the weights set now and the pose evaluated again at the clips' time (a
## picture's puppet, posed before its items were added). Nothing on a character without the grip;
## no wrist on one without the wrist layer.
func set_grip(on: bool, at_once := false, wrist := Wrist.CLIPS) -> void:
	_grip_target = 1.0 if on and _has_grip else 0.0
	_wrist_target = 1.0 if on and wrist == Wrist.BLADE and _has_wrist else 0.0
	_aim_target = 0.0
	if on and _can_aim(wrist):
		_aim_target = 1.0
		_aim_toward(wrist)
	if not at_once or not _has_grip:
		return
	_grip = _grip_target
	_wrist = _wrist_target
	_aim_weight = _aim_target
	_set_grip_weights()
	tree.advance(0.0)
	_settle()


## The grip layer's weight now (0 the clips' hand, 1 closed round the item).
func grip_weight() -> float:
	return _grip


## The wrist layer's weight now (0 the clips' wrist, 1 turned for the held blade).
func wrist_weight() -> float:
	return _wrist


## The wrist's aim's weight now (0 the hand as posed, 1 aimed), and what it aims (a Wrist).
func aim_weight() -> float:
	return _aim_weight


func aims_for() -> Wrist:
	return _aim_for


## The wrist's aim, or null (no grip, or the Grip socket off the Hand socket's bone).
func aim() -> WristAim:
	return _aim


## Whether this character has the grip layer (a profile's grip_clip it has, and fingers below the
## Hand socket's bone).
func has_grip() -> bool:
	return _has_grip


## Whether this character has the wrist layer (the grip, and a profile's grip_wrist other than
## IDENTITY).
func has_wrist() -> bool:
	return _has_wrist


## The bones the grip moves: every bone below the Hand socket's bone (the fingers), not the bone
## itself; none without a Hand socket or its bone.
func grip_bones() -> PackedStringArray:
	var out := PackedStringArray()
	if not profile.sockets.has(&"Hand"):
		return out
	var hand := skeleton.find_bone((profile.sockets[&"Hand"] as Array)[0] as StringName)
	if hand < 0:
		return out
	for i: int in skeleton.get_bone_count():
		var at := skeleton.get_bone_parent(i)
		while at >= 0 and at != hand:
			at = skeleton.get_bone_parent(at)
		if at == hand:
			out.append(skeleton.get_bone_name(i))
	return out


## Whether a one-shot plays (never on a character without its clips).
func is_shot_active() -> bool:
	return _has_shot and tree.get("parameters/shot/active") as bool


## The socket `socket_name` (Hand, Belt, Carry): a node that follows its bone.
func socket(socket_name: StringName) -> Node3D:
	return _sockets.get(socket_name) as Node3D


## Tints the character by `colour` (white: the art's own look). A character that names its skin
## (a `*_static_skin` or `*_body_skin` surface, the alien's) takes the player's colour on the skin
## alone, its clothes keeping the art's colours (#1737, the engineer: "No, the skin only",
## art#199). A character that names none (slice_m1) multiplies every surface. A character with a
## look takes the colour as its skin through the look (AlienStatic.set_skin), the rest of its paint
## following it as the art's does; white puts back the look's own skin.
func set_tint(colour: Color) -> void:
	_tint = colour
	for i: int in _materials.size():
		var paint := colour if _is_skin[i] or not _names_skin else Color.WHITE
		_materials[i].albedo_color = _albedo[i] * paint
	_paint_look()


## The look's detail slots (#1738; the art's colour slots, AlienStatic.set_colours): `lips` and
## `detail`, each a colour or, with alpha 0, the art's own paint. Nothing on a character without a
## look, and nothing visible on a look without its accent mask (the shipped alien has none yet).
func set_details(lips: Color, detail: Color) -> void:
	_details = {}
	if lips.a > 0.0:
		_details["lips"] = lips
	if detail.a > 0.0:
		_details["detail"] = detail
		_details["detail_on"] = true
	_paint_look()


## The look's colours now: the skin (the tint; white leaves the art's) and the detail picks.
func _paint_look() -> void:
	if _skins.is_empty():
		return
	if _details.is_empty() and _tint != Color.WHITE:
		# The skin alone, as before #1738 (set_skin also serves the merged #288 shader).
		AlienStatic.set_skin(_skins, _tint)
		return
	var picks := _details.duplicate()
	if _tint != Color.WHITE:
		picks["skin"] = _tint
	AlienStatic.set_colours(_skins, picks)


func tint() -> Color:
	return _tint


## The detail slots set_details() last took (#1738): `lips`, `detail` (and `detail_on`), each
## left out for the art's own paint; a copy.
func details() -> Dictionary:
	return _details.duplicate()


## The bones the carry layer moves: the profile's carry root and every bone below it.
func carry_bones() -> PackedStringArray:
	var out := PackedStringArray()
	var root := skeleton.find_bone(profile.carry_root)
	for i: int in skeleton.get_bone_count():
		var at := i
		while at >= 0 and at != root:
			at = skeleton.get_bone_parent(at)
		if at == root and root >= 0:
			out.append(skeleton.get_bone_name(i))
	return out


## Advances the carry fade and the tree by `delta` (the physics step; tests call it by hand).
func step(delta: float) -> void:
	_clock += delta
	_switch_when_faded()
	var turn := deg_to_rad(BLEND_TURN_DPS) * delta
	for slot: StringName in _blend_want:
		var now: Vector2 = _blend_now.get(slot, Vector2.ZERO)
		_set_blend(slot, Locomotion.turn_blend(slot, now, _blend_want[slot], turn))
	var fade := delta / CARRY_FADE_S
	_carry = move_toward(_carry, _carry_target, fade)
	if _has_carry:
		tree.set("parameters/carry/blend_amount", _carry)
	_grip = move_toward(_grip, _grip_target, delta / GRIP_FADE_S)
	_wrist = move_toward(_wrist, _wrist_target, delta / GRIP_FADE_S)
	_aim_weight = move_toward(_aim_weight, _aim_target, delta / GRIP_FADE_S)
	_set_grip_weights()
	_fade_left -= delta


## Stands the rig in the plan applied this instant, `seconds` into its clips with every fade done:
## the tree evaluated, the skeleton and the sockets updated now. For a rig drawn before its first
## physics step (a picture's puppet, #787), which the tree would leave in the arms-out rest.
func pose_now(seconds := FAMILY_XFADE_S) -> void:
	_fade_left = 0.0
	_switch_when_faded()
	for slot: StringName in _blend_want:
		_set_blend(slot, _blend_want[slot])
	_carry = _carry_target
	if _has_carry:
		tree.set("parameters/carry/blend_amount", _carry)
	_grip = _grip_target
	_wrist = _wrist_target
	_aim_weight = _aim_target
	_set_grip_weights()
	tree.advance(0.0)
	tree.advance(seconds)
	_settle()


func _physics_process(delta: float) -> void:
	step(delta)


## The grip's and the wrist's layer weights into the tree, where the layers are.
func _set_grip_weights() -> void:
	if _has_grip:
		tree.set("parameters/grip/blend_amount", _grip)
	if _has_wrist:
		tree.set("parameters/wrist/blend_amount", _wrist)
	if _aim != null:
		_aim.weight = _aim_weight
		_aim.active = _aim_weight > 0.0


## The skeleton's bones from the pose the tree set now, the blade's aim on them, and the sockets
## moved to them: a rig posed without a frame (a picture's puppet) shows what a frame would.
func _settle() -> void:
	skeleton.force_update_all_bone_transforms()
	if _aim != null:
		_aim.aim_now()
		skeleton.force_update_all_bone_transforms()
	for at: Node3D in _sockets.values():
		(at.get_parent() as BoneAttachment3D).on_skeleton_update()


## The wrist's aim (#1788): a WristAim on the Grip socket's bone, with the grip, where that bone is
## the Hand socket's; none otherwise. It aims nothing until set_grip names what.
func _add_aim() -> void:
	var grip := socket(&"Grip")
	if not _has_grip or grip == null:
		return
	var attach := grip.get_parent() as BoneAttachment3D
	if StringName(attach.bone_name) != _hand_bone():
		return
	_aim = WristAim.new()
	_aim.name = "WristAim"
	_aim.bone = skeleton.find_bone(_hand_bone())
	_aim.most_bend = AIM_MOST_BEND
	_aim.active = false
	skeleton.add_child(_aim)


## Whether the aim can do what `wrist` asks: a blade needs the wrist layer and the profile's
## grip_aim, an upright item the aim alone.
func _can_aim(wrist: Wrist) -> bool:
	if _aim == null:
		return false
	match wrist:
		Wrist.BLADE:
			return _has_wrist and not profile.grip_aim.is_zero_approx()
		Wrist.UPRIGHT:
			return true
	return false


## Points the aim at what `wrist` asks, in the hand bone's and the skeleton's frames: the blade's
## line in the fist (grip_aim, the Grip socket's frame) on AIM_AHEAD, or the Grip socket's up on
## the rig's up, the fist twisted AIM_UPRIGHT_TWIST about the hand first (none without grip_aim). A
## change takes the new one at once (an item swapped in the hand).
func _aim_toward(wrist: Wrist) -> void:
	_aim_for = wrist
	var grip := socket(&"Grip").transform.basis
	var to_skeleton := _frame_of(skeleton).basis.inverse()
	if wrist == Wrist.BLADE:
		_aim.axis = (grip * profile.grip_aim).normalized()
		_aim.target = (to_skeleton * AIM_AHEAD).normalized()
		_aim.turn_axis = (grip * Vector3.RIGHT).normalized()
		_aim.heading = (to_skeleton * AIM_KNUCKLES).normalized()
		_aim.most_bend = AIM_MOST_BEND
		_aim.most_elbow = AIM_MOST_ELBOW
		_aim.twist = 0.0
	else:
		_aim.axis = (grip * Vector3.UP).normalized()
		_aim.target = (to_skeleton * Vector3.UP).normalized()
		_aim.turn_axis = Vector3.ZERO
		_aim.heading = Vector3.ZERO
		_aim.twist = AIM_UPRIGHT_TWIST
		_aim.most_bend = AIM_UPRIGHT_MOST_BEND
		_aim.most_elbow = AIM_UPRIGHT_MOST_ELBOW


## Asks the Transition for the pending slot once no cross-fade runs.
func _switch_when_faded() -> void:
	if _pending == &"" or _fade_left > 0.0:
		return
	var fade := xfade_between(_slot, _pending)
	var base := (tree.tree_root as AnimationNodeBlendTree).get_node(&"base")
	(base as AnimationNodeTransition).xfade_time = fade
	_left_at[_slot] = _clock
	# A family still fading out shows its blend: it turns on from there; one gone takes the new.
	if _clock - (_left_at.get(_pending, -INF) as float) >= FAMILY_XFADE_S:
		_blend_now.erase(_pending)
	_slot = _pending
	_pending = &""
	_fade_left = fade
	tree.set("parameters/base/transition_request", String(_slot))


func _set_blend(slot: StringName, at: Vector2) -> void:
	_blend_now[slot] = at
	tree.set("parameters/%s/blend_position" % slot, at)


func _build_tree() -> void:
	var blend := AnimationNodeBlendTree.new()
	var base := AnimationNodeTransition.new()
	base.xfade_time = XFADE_S
	base.input_count = SLOTS.size()
	for i: int in SLOTS.size():
		base.set_input_name(i, String(SLOTS[i]))
		var jump := AvatarClips.JUMP_CLIPS.has(SLOTS[i])
		blend.add_node(SLOTS[i], _jump_node(SLOTS[i]) if jump else _slot_node(SLOTS[i]))
		var rate := StringName("%s_rate" % SLOTS[i])
		blend.add_node(rate, AnimationNodeTimeScale.new())
		blend.connect_node(rate, 0, SLOTS[i])
	blend.add_node(&"base", base)
	for i: int in SLOTS.size():
		blend.connect_node(&"base", i, StringName("%s_rate" % SLOTS[i]))
	# The carry layer and the one-shot only where the character has their clips (#1693: the alien
	# has neither): without them the base plays alone, as with a clip missing before.
	var last := &"base"
	if _has_carry:
		var carry_clip := AnimationNodeAnimation.new()
		carry_clip.animation = AvatarClips.CARRY_UPPER
		blend.add_node(&"carry_clip", carry_clip)
		var carry := AnimationNodeBlend2.new()
		carry.filter_enabled = true
		var prefix := String(model.get_path_to(skeleton)) + ":"
		for bone: String in carry_bones():
			carry.set_filter_path(NodePath(prefix + bone), true)
		blend.add_node(&"carry", carry)
		blend.connect_node(&"carry", 0, last)
		blend.connect_node(&"carry", 1, &"carry_clip")
		last = &"carry"
	if _has_grip:
		var grip_clip := AnimationNodeAnimation.new()
		grip_clip.animation = GRIP
		blend.add_node(&"grip_clip", grip_clip)
		var grip := AnimationNodeBlend2.new()
		grip.filter_enabled = true
		var path := String(model.get_path_to(skeleton)) + ":"
		for bone: String in grip_bones():
			grip.set_filter_path(NodePath(path + bone), true)
		blend.add_node(&"grip", grip)
		blend.connect_node(&"grip", 0, last)
		blend.connect_node(&"grip", 1, &"grip_clip")
		last = &"grip"
	if _has_wrist:
		var wrist_clip := AnimationNodeAnimation.new()
		wrist_clip.animation = WRIST
		blend.add_node(&"wrist_clip", wrist_clip)
		var wrist := AnimationNodeBlend2.new()
		wrist.filter_enabled = true
		var path := String(model.get_path_to(skeleton)) + ":" + String(_hand_bone())
		wrist.set_filter_path(NodePath(path), true)
		blend.add_node(&"wrist", wrist)
		blend.connect_node(&"wrist", 0, last)
		blend.connect_node(&"wrist", 1, &"wrist_clip")
		last = &"wrist"
	if _has_shot:
		var shot_clip := AnimationNodeAnimation.new()
		for clip: StringName in AvatarClips.shot_clips() + AvatarClips.OPTIONAL_SHOTS:
			if player.has_animation(clip):
				shot_clip.animation = clip
				break
		blend.add_node(&"shot_clip", shot_clip)
		var shot := AnimationNodeOneShot.new()
		shot.fadein_time = SHOT_FADE_S
		shot.fadeout_time = SHOT_FADE_S
		blend.add_node(&"shot", shot)
		blend.connect_node(&"shot", 0, last)
		blend.connect_node(&"shot", 1, &"shot_clip")
		last = &"shot"
	blend.connect_node(&"output", 0, last)
	tree = AnimationTree.new()
	tree.name = "Tree"
	tree.tree_root = blend
	model.add_child(tree)
	tree.root_node = tree.get_path_to(model)
	tree.anim_player = tree.get_path_to(player)
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	tree.active = true
	tree.set("parameters/base/transition_request", String(AvatarClips.IDLE))


## `slot`'s node: its clip, or its family's blend space (or main clip, below three points).
func _slot_node(slot: StringName) -> AnimationRootNode:
	if slot == AvatarClips.WALK and not player.has_animation(slot):
		return _clip_node(AvatarClips.JOG_FWD)
	if slot == AvatarClips.WALK and player.has_animation(AvatarClips.WALK_DRUNK):
		# Walk at 0, the drunk walk at 1, kept in step (#1730): Plan.drunk picks the point.
		var walk := AnimationNodeBlendSpace1D.new()
		walk.sync_mode = AnimationNodeBlendSpace1D.SYNC_MODE_CYCLIC_MUTABLE
		walk.add_blend_point(_clip_node(AvatarClips.WALK), 0.0)
		walk.add_blend_point(_clip_node(AvatarClips.WALK_DRUNK), 1.0)
		_drunk_walk = true
		return walk
	if slot == AvatarClips.CROUCH_RUN and not player.has_animation(slot):
		return _clip_node(AvatarClips.CROUCH_FWD)
	if slot != Locomotion.FRONT and slot != Locomotion.BACK:
		return _clip_node(slot)
	var points: Array[Dictionary] = []
	for point: Dictionary in Locomotion.points_of(slot):
		if player.has_animation(point["clip"] as StringName):
			points.append(point)
	if points.size() < 3:
		return _clip_node(AvatarClips.JOG_FWD if slot == Locomotion.FRONT else AvatarClips.JOG_BWD)
	var space := AnimationNodeBlendSpace2D.new()
	space.sync_mode = AnimationNodeBlendSpace2D.SYNC_MODE_CYCLIC_MUTABLE
	for point: Dictionary in points:
		var at := Locomotion.blend_position(deg_to_rad(point["heading_deg"] as float))
		var clip := point["clip"] as StringName
		space.add_blend_point(_clip_node(clip), at, -1, clip)
	_spaces.append(slot)
	return space


## A jump slot's node: its clip once (Jump_Start from the take-off), Jump_Air looping; the idle clip
## for a character without it.
func _jump_node(slot: StringName) -> AnimationNodeAnimation:
	if not player.has_animation(slot):
		return _clip_node(AvatarClips.IDLE)
	var out := _clip_node(slot)
	out.use_custom_timeline = true
	out.timeline_length = jump_length(slot)
	out.stretch_time_scale = false
	out.start_offset = profile.jump_takeoff_s if slot == AvatarClips.JUMP_START else 0.0
	out.loop_mode = (Animation.LOOP_LINEAR if slot == AvatarClips.JUMP_AIR else Animation.LOOP_NONE)
	return out


static func _clip_node(clip: StringName) -> AnimationNodeAnimation:
	var out := AnimationNodeAnimation.new()
	out.animation = clip
	return out


## A HeadLook on the skeleton when it has both bones the look turns.
func _add_look() -> void:
	if skeleton.find_bone(HeadLook.NECK) < 0 or skeleton.find_bone(HeadLook.HEAD) < 0:
		return
	_look = HeadLook.new()
	_look.name = "HeadLook"
	_look.frame = _frame_of(skeleton).basis.orthonormalized()
	skeleton.add_child(_look)


## Each socket sits at its point on its bone, turned to stand upright at the pose its item shows
## in, never the rest: the art's rest is an arms-out bind pose, against which the hand's item would
## turn with the arm as soon as a clip lowers it.
func _add_sockets() -> void:
	for socket_name: StringName in profile.sockets:
		var entry: Array = profile.sockets[socket_name]
		var bone := skeleton.find_bone(entry[0] as StringName)
		var attach := BoneAttachment3D.new()
		attach.name = "%sBone" % socket_name
		attach.bone_name = str(entry[0])
		skeleton.add_child(attach)
		var at := Node3D.new()
		at.name = "%sSocket" % socket_name
		at.transform = socket_transform(fit_pose(bone, entry[2] as bool), entry[1] as Vector3)
		attach.add_child(at)
		_sockets[socket_name] = at


## The socket's transform in its bone's frame: at `point` there, turned so it stands upright (no
## turn against the rig) while the bone is at `bone_pose` in the rig's frame.
static func socket_transform(bone_pose: Transform3D, point: Vector3) -> Transform3D:
	return Transform3D(bone_pose.basis.inverse(), point)


## `bone`'s pose in the rig's frame at a socket's fitting pose: the idle clip's first frame, with
## Carry_Upper's first frame on the carry layer's bones when `carrying` (the layer at full weight),
## sampled from the clips' tracks (a bone or a part a clip leaves alone keeps its rest), so no tree
## has to run first.
func fit_pose(bone: int, carrying: bool) -> Transform3D:
	var idle := player.get_animation(AvatarClips.IDLE)
	var carry := player.get_animation(AvatarClips.CARRY_UPPER) if _has_carry else idle
	var layered := carry_bones() if carrying and _has_carry else PackedStringArray()
	var prefix := String(model.get_path_to(skeleton)) + ":"
	var out := Transform3D.IDENTITY
	var at := bone
	while at >= 0:
		var bone_name := skeleton.get_bone_name(at)
		var clip := carry if layered.has(bone_name) else idle
		out = _first_frame(clip, NodePath(prefix + bone_name), at) * out
		at = skeleton.get_bone_parent(at)
	return _frame_of(skeleton) * out


func _first_frame(clip: Animation, path: NodePath, bone: int) -> Transform3D:
	var rest := skeleton.get_bone_rest(bone)
	var origin := rest.origin
	var turn := rest.basis.get_rotation_quaternion()
	var size := rest.basis.get_scale()
	var track := clip.find_track(path, Animation.TYPE_POSITION_3D)
	if track >= 0:
		origin = clip.position_track_interpolate(track, 0.0)
	track = clip.find_track(path, Animation.TYPE_ROTATION_3D)
	if track >= 0:
		turn = clip.rotation_track_interpolate(track, 0.0)
	track = clip.find_track(path, Animation.TYPE_SCALE_3D)
	if track >= 0:
		size = clip.scale_track_interpolate(track, 0.0)
	return Transform3D(Basis(turn) * Basis.from_scale(size), origin)


## The grip's pose (#1788): a still clip of grip_bones()' keys in the profile's grip_clip at its
## grip_at_s, added as GRIP in the player's own library GRIP_LIBRARY (never into the art's library,
## which every rig of the scene shares). False, and nothing added, without a grip clip, its clip on
## this character or a finger it keys.
func _add_grip_pose() -> bool:
	if profile.grip_clip == &"" or not player.has_animation(profile.grip_clip):
		return false
	var source := player.get_animation(profile.grip_clip)
	var bones := grip_bones()
	var at := profile.grip_at_s
	var pose := Animation.new()
	pose.length = 1.0
	pose.loop_mode = Animation.LOOP_LINEAR
	for track: int in source.get_track_count():
		var bone := source.track_get_path(track).get_concatenated_subnames()
		if not bones.has(bone):
			continue
		var type := source.track_get_type(track)
		var own := pose.add_track(type)
		pose.track_set_path(own, source.track_get_path(track))
		match type:
			Animation.TYPE_ROTATION_3D:
				var turn := source.rotation_track_interpolate(track, at)
				pose.rotation_track_insert_key(own, 0.0, turn)
			Animation.TYPE_POSITION_3D:
				var origin := source.position_track_interpolate(track, at)
				pose.position_track_insert_key(own, 0.0, origin)
			Animation.TYPE_SCALE_3D:
				var size := source.scale_track_interpolate(track, at)
				pose.scale_track_insert_key(own, 0.0, size)
			_:
				pose.remove_track(own)
	if pose.get_track_count() == 0:
		return false
	var library := AnimationLibrary.new()
	library.add_animation(GRIP_NAME, pose)
	var wrist := _wrist_pose(source)
	_has_wrist = wrist != null
	if _has_wrist:
		library.add_animation(WRIST_NAME, wrist)
	player.add_animation_library(GRIP_LIBRARY, library)
	return true


## The wrist's pose (#1788): a still clip of the Hand socket's bone at its rotation in `source` at
## the profile's grip_at_s (its rest where `source` keys no rotation of it), turned by its
## grip_wrist in the bone's own frame. Null where the profile turns no wrist or the skeleton has no
## such bone.
func _wrist_pose(source: Animation) -> Animation:
	var bone := skeleton.find_bone(_hand_bone())
	if profile.grip_wrist.is_equal_approx(Quaternion.IDENTITY) or bone < 0:
		return null
	var path := NodePath(String(model.get_path_to(skeleton)) + ":" + String(_hand_bone()))
	var track := source.find_track(path, Animation.TYPE_ROTATION_3D)
	var turn := skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
	if track >= 0:
		turn = source.rotation_track_interpolate(track, profile.grip_at_s)
	var pose := Animation.new()
	pose.length = 1.0
	pose.loop_mode = Animation.LOOP_LINEAR
	var own := pose.add_track(Animation.TYPE_ROTATION_3D)
	pose.track_set_path(own, path)
	pose.rotation_track_insert_key(own, 0.0, turn * profile.grip_wrist)
	return pose


## The Hand socket's bone's name (grip_bones() is not empty, so the profile has the socket).
func _hand_bone() -> StringName:
	return (profile.sockets[&"Hand"] as Array)[0] as StringName


## `node`'s transform in the rig's frame, from the local transforms (no tree needed).
func _frame_of(node: Node3D) -> Transform3D:
	var out := Transform3D.IDENTITY
	var at: Node = node
	while at != null and at != self:
		if at is Node3D:
			out = (at as Node3D).transform * out
		at = at.get_parent()
	return out


## Dresses the model in its profile's look (the alien's static skin, #1693): the look makes this
## avatar's own skin materials, which set_tint colours. Nothing for a profile without a look.
func _dress() -> void:
	if profile.look.is_empty():
		return
	_skins = AlienDress.dress_from(model, profile.look)


## Gives each surface its own copy of its material, so one avatar's tint leaves the others'.
func _own_materials() -> void:
	for node: Node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		for i: int in mesh.get_surface_override_material_count():
			var material := mesh.get_active_material(i) as BaseMaterial3D
			if material == null:
				continue
			var own := material.duplicate() as BaseMaterial3D
			mesh.set_surface_override_material(i, own)
			_materials.append(own)
			_albedo.append(own.albedo_color)
			var skin := (
				own.resource_name.ends_with(AlienStatic.SUFFIX)
				or own.resource_name.ends_with(AlienStatic.BODY_SUFFIX)
			)
			_is_skin.append(skin)
			_names_skin = _names_skin or skin
