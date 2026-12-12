class_name TestMainWorldRendering
extends GdUnitTestSuite
## The room stops rendering while a full-screen window covers it (task R.2).

const MAIN_SCENE: PackedScene = preload("res://game/main.tscn")


func after_test() -> void:
	get_viewport().disable_3d = false
	Sim.load_scenario_id("m1_vlan_ping")


func _main(mission: String) -> Node:
	assert_bool(Sim.load_scenario_id(mission).ok).is_true()
	var main: Node = auto_free(MAIN_SCENE.instantiate())
	add_child(main)
	(main.get_node("MissionCard") as MissionCard).close()
	return main


func test_the_terminal_and_editor_hide_the_world_until_both_close() -> void:
	var main: Node = _main("m3_web_patch")
	var terminal: Terminal = main.get_node("Terminal") as Terminal
	var editor: PatchEditor = main.get_node("PatchEditor") as PatchEditor
	assert_bool(get_viewport().disable_3d).is_false()
	assert_bool(terminal.open("WEB1")).is_true()
	assert_bool(get_viewport().disable_3d).is_true()
	terminal.editor_requested.emit("WEB1", "/var/www/login.php")
	assert_bool(editor.is_open()).is_true()
	assert_bool(get_viewport().disable_3d).is_true()
	# Closing the editor brings the terminal back, which still covers the room.
	editor.close()
	assert_bool(terminal.is_open()).is_true()
	assert_bool(get_viewport().disable_3d).is_true()
	terminal.close()
	assert_bool(get_viewport().disable_3d).is_false()


func test_the_log_viewer_and_report_form_hide_the_world() -> void:
	var main: Node = _main("m2_log_triage")
	var viewer: LogViewer = main.get_node("LogViewer") as LogViewer
	var form: ReportForm = main.get_node("ReportForm") as ReportForm
	assert_bool(viewer.open()).is_true()
	assert_bool(get_viewport().disable_3d).is_true()
	# F2 swaps the viewer for the report form: the room stays hidden.
	viewer.report_requested.emit()
	assert_bool(form.is_open()).is_true()
	assert_bool(get_viewport().disable_3d).is_true()
	form.close()
	assert_bool(get_viewport().disable_3d).is_false()


func test_the_briefing_card_leaves_the_world_visible() -> void:
	assert_bool(Sim.load_scenario_id("m1_vlan_ping").ok).is_true()
	var main: Node = auto_free(MAIN_SCENE.instantiate())
	add_child(main)
	assert_bool((main.get_node("MissionCard") as MissionCard).is_open()).is_true()
	assert_bool(get_viewport().disable_3d).is_false()


func test_leaving_the_mission_turns_the_world_back_on() -> void:
	var main: Node = _main("m1_vlan_ping")
	assert_bool((main.get_node("Terminal") as Terminal).open("S1")).is_true()
	assert_bool(get_viewport().disable_3d).is_true()
	remove_child(main)
	assert_bool(get_viewport().disable_3d).is_false()
