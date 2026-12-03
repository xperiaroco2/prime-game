class_name ProfileLook
extends RefCounted
## A roster member's look (#1738, PlayerLooks): the body type and the two detail slots' picks, as
## Welcome's roster rows and ProfileChanged carry them; the look a peer not in the roster has.
## What a look draws is LookDress's (client/world/): this fold, which bots run headless, stays free
## of the views.


## Takes `fields`' colour and look into `member` (a field left out keeps the member's).
static func take(member: ClientModel.Member, fields: Dictionary) -> void:
	member.colour = fields.get("colour", member.colour)
	member.body = fields.get("body", member.body)
	member.lips = fields.get("lips", member.lips)
	member.detail = fields.get("detail", member.detail)


## `peer`'s roster member in `model`, or a default one (the default look) for a peer not there.
static func of(model: ClientModel, peer: int) -> ClientModel.Member:
	var member: ClientModel.Member = model.roster.get(peer) if model != null else null
	return member if member != null else ClientModel.Member.new()
