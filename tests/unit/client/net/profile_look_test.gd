extends GdUnitTestSuite
## ProfileLook (#1738): a roster member's look follows Welcome and ProfileChanged (the default for
## a joiner and a peer not on the roster).

const OWN := 2


func _model() -> ClientModel:
	var model := ClientModel.new(FixtureBaseMode.mode())
	model.own_peer = OWN
	return model


func test_the_look_follows_profile_changes() -> void:
	var model := _model()
	model.fold(&"PlayerJoined", {"peer": 3, "name": "Player3", "spot": Vector3.ZERO, "colour": 2})
	var joiner := ProfileLook.of(model, 3)
	assert_array([joiner.body, joiner.lips, joiner.detail]).is_equal([0, 0, 0])
	var changed := ProfileChangedEvent.new(3, "Player3", 2, PlayerLooks.BODY_B, 5, 9)
	model.fold(&"ProfileChanged", changed.to_dict())
	var member := ProfileLook.of(model, 3)
	assert_array([member.body, member.lips, member.detail]).is_equal([1, 5, 9])
	assert_int(member.colour).is_equal(2)
	assert_int(ProfileLook.of(model, 42).body).is_equal(PlayerLooks.BODY_A)


func test_welcome_gives_every_member_its_look() -> void:
	var model := _model()
	var welcome := WelcomeEvent.new(OWN, Vector3.ZERO, 1, Vector3.FORWARD)
	(
		welcome
		. roster
		. assign(
			[
				{
					"peer": 1,
					"name": "Ann",
					"ready": false,
					"colour": 0,
					"body": 1,
					"lips": 2,
					"detail": 3
				},
				{
					"peer": OWN,
					"name": "Bo",
					"ready": false,
					"colour": 1,
					"body": 0,
					"lips": 0,
					"detail": 0
				},
			]
		)
	)
	model.fold(&"Welcome", welcome.to_dict())
	var ann := ProfileLook.of(model, 1)
	assert_array([ann.colour, ann.body, ann.lips, ann.detail]).is_equal([0, 1, 2, 3])
