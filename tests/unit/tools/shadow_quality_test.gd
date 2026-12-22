extends GdUnitTestSuite
## Lamp shadows are filtered at Soft Medium (#1795). At the engine's default, Soft Low, the lobby's
## pendants (SpotLight3D, shadow_blur 1.5) left a dotted dark pattern on another player's hand seen
## close: each pixel turns the filter's few samples by its own angle. Medium takes more samples at
## the same blur, so a shadow keeps its shape (High and Ultra also widen it). Headless draws
## nothing: `shot` shows it.


func test_lamp_shadows_are_filtered_at_soft_medium() -> void:
	var key := "rendering/lights_and_shadows/positional_shadow/soft_shadow_filter_quality"
	var quality: int = ProjectSettings.get_setting(key)
	assert_int(quality).is_equal(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
