class_name ProfileChangedEvent
extends MatchEvent
## A player's accepted SetProfile in the lobby (ARCHITECTURE §3.5, §4.2, #551): its name and body
## colour as the host settled them (the name cleaned and made unique, a taken colour moved to the
## first free one), and its look (#1738, PlayerLooks: the body type and the two detail slots).
## All are public (the engineer's answers on #73, #1738). Audience: everyone.

## The kind of audience() (ModeCheck reads it without an instance).
const AUDIENCE_KIND := Audience.Kind.EVERYONE

var peer: int
var player_name: String
## An index into PlayerColours.
var colour: int
## PlayerLooks' body type and detail slots.
var body: int
var lips: int
var detail: int


func _init(
	of_peer: int,
	new_name: String,
	new_colour: int,
	new_body := PlayerLooks.BODY_A,
	new_lips := PlayerLooks.OWN_PAINT,
	new_detail := PlayerLooks.OWN_PAINT
) -> void:
	peer = of_peer
	player_name = new_name
	colour = new_colour
	body = new_body
	lips = new_lips
	detail = new_detail


## The profile `player` has now.
static func of(player: PlayerState) -> ProfileChangedEvent:
	return ProfileChangedEvent.new(
		player.peer, player.name, player.colour, player.body, player.lips, player.detail
	)


func event_name() -> StringName:
	return &"ProfileChanged"


func audience() -> Audience:
	return Audience.everyone()


func to_dict() -> Dictionary:
	return {
		"peer": peer,
		"name": player_name,
		"colour": colour,
		"body": body,
		"lips": lips,
		"detail": detail,
	}
