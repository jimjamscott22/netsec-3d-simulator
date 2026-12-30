class_name TestDisplaySettings
extends GdUnitTestSuite
## The interface grows with the window instead of staying at its 1280x720 pixel
## size on a large screen.


func test_the_interface_scales_with_the_window() -> void:
	assert_str(str(ProjectSettings.get_setting("display/window/stretch/mode"))).is_equal("canvas_items")
	# "expand" keeps the logical size at least 1280x720, with no black bars.
	assert_str(str(ProjectSettings.get_setting("display/window/stretch/aspect"))).is_equal("expand")
	assert_int(int(ProjectSettings.get_setting("display/window/size/viewport_width"))).is_equal(1280)
	assert_int(int(ProjectSettings.get_setting("display/window/size/viewport_height"))).is_equal(720)
