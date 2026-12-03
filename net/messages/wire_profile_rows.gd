class_name WireProfileRows
extends RefCounted
## A player's profile rows of WireSchema (ARCHITECTURE §4.3 rows 16 and 66, and Welcome's roster
## row): the name, the body colour (#551) and the look (#1738: the body type and the two detail
## slots, PlayerLooks). Split out of wire_schema.gd at its line limit, as WireBoothRows was;
## WireSchema lists them in kind order.


## SetProfile (#551, #1738): seq 4, the name 81 (its length byte and 80 bytes), the colour 1, then
## the look's three bytes (a client sends its own look whole; core keeps one a command leaves out).
static func set_profile() -> WireRow:
	var fields: Array[WireField] = [WireField.seq_number(), _of("name", WireField.Type.NAME)]
	fields.append(_of("colour", WireField.Type.U8))
	fields.append_array(look())
	var up := NetKindTable.Direction.CLIENT_TO_HOST
	return WireRow.new(16, &"SetProfile", up, NetKindTable.Lane.RELIABLE, 89, fields)


## ProfileChanged (#551, #1738): the peer, the name, the colour and the look, always.
static func profile_changed() -> WireRow:
	var fields: Array[WireField] = [_of("peer", WireField.Type.PEER)]
	fields.append(_of("name", WireField.Type.NAME))
	fields.append(_of("colour", WireField.Type.U8))
	fields.append_array(look())
	var down := NetKindTable.Direction.HOST_TO_CLIENT
	return WireRow.new(66, &"ProfileChanged", down, NetKindTable.Lane.RELIABLE, 89, fields)


## A Welcome roster row: the peer, the name, the ready flag, the colour and the look.
static func roster_entry() -> WireField:
	var fields: Array[WireField] = [_of("peer", WireField.Type.PEER)]
	fields.append(_of("name", WireField.Type.NAME))
	fields.append(_of("ready", WireField.Type.BOOL))
	fields.append(_of("colour", WireField.Type.U8))
	fields.append_array(look())
	return WireField.record("", fields)


## The look's three u8 fields (#1738, PlayerLooks).
static func look() -> Array[WireField]:
	var out: Array[WireField] = []
	for field_name: String in ["body", "lips", "detail"]:
		out.append(_of(field_name, WireField.Type.U8))
	return out


static func _of(field_name: String, type: WireField.Type) -> WireField:
	return WireField.of(field_name, type)
