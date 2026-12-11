class_name TestPerfRun
extends GdUnitTestSuite
## The R.2 perf script is run by hand on other machines, so CI at least checks
## that it compiles and that its viewpoints stand inside the room.

const SCRIPT_PATH: String = "res://tools/perf/perf_run.gd"
## The room's inner walls (world/room.tscn): x ±4, z ±3.
const ROOM_HALF: Vector2 = Vector2(4.0, 3.0)


func test_the_script_compiles() -> void:
	var script: GDScript = load(SCRIPT_PATH) as GDScript
	assert_object(script).is_not_null()
	assert_bool(script.can_instantiate()).is_true()


func test_it_measures_every_mission() -> void:
	var missions: Array = (load(SCRIPT_PATH) as GDScript).get_script_constant_map()["MISSIONS"]
	for file_name: String in DirAccess.get_files_at("res://scenarios"):
		if file_name.ends_with(".json"):
			assert_array(missions).contains([file_name.get_basename()])


func test_every_view_stands_inside_the_room() -> void:
	var views: Array = (load(SCRIPT_PATH) as GDScript).get_script_constant_map()["VIEWS"]
	assert_int(views.size()).is_greater(0)
	for view: Dictionary in views:
		var pos: Vector3 = view["pos"]
		assert_bool(absf(pos.x) < ROOM_HALF.x and absf(pos.z) < ROOM_HALF.y) \
			.override_failure_message("%s stands outside the room at %s" % [view["name"], pos]).is_true()
