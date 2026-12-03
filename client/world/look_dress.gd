class_name LookDress
extends RefCounted
## What a roster member's look (#1738, ProfileLook) draws: its detail slots' colours, its body
## type's character, and a body dressed so (every view that draws a player alike).


## What a detail slot's pick draws: transparent for the art's own paint (PlayerLooks.OWN_PAINT),
## else the preset colour it names (BodyColours, the body colours' palette: the plainest
## placeholder until the engineer picks the slots' palettes, #1738).
static func slot_colour(pick: int) -> Color:
	if pick <= PlayerLooks.OWN_PAINT:
		return Color(0.0, 0.0, 0.0, 0.0)
	return BodyColours.of(pick - 1)


## The character `member`'s body type wears: `sets[body]` when it has one, else `fallback`.
static func character_for(
	member: ClientModel.Member, sets: Array[CharacterSet], fallback: CharacterSet
) -> CharacterSet:
	if member.body >= 0 and member.body < sets.size() and sets[member.body] != null:
		return sets[member.body]
	return fallback


## Dresses `body` as `peer`'s roster member: its body type's character, its colour and its detail
## slots (AvatarViews, the mirror's stand-in alike). True when it made a new rig, whose nodes the
## caller puts on its photo layers again.
static func dress(
	body: RemotePlayerBody,
	model: ClientModel,
	peer: int,
	sets: Array[CharacterSet],
	fallback: CharacterSet
) -> bool:
	var member := ProfileLook.of(model, peer)
	var before := body.character()
	body.set_character(character_for(member, sets, fallback))
	body.set_colour(BodyColours.of(member.colour))
	body.set_details(slot_colour(member.lips), slot_colour(member.detail))
	return body.character() != before
