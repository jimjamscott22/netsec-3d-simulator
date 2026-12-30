class_name TestConsoleTextSize
extends GdUnitTestSuite
## The "Console text size" setting enlarges the terminal, log viewer and code
## editor, which are the screens the player reads most.

const ProgressScript: GDScript = preload("res://game/progress.gd")
const TERMINAL_SCENE: PackedScene = preload("res://ui/terminal/terminal.tscn")
const LOG_VIEWER_SCENE: PackedScene = preload("res://ui/log_viewer.tscn")
const EDITOR_SCENE: PackedScene = preload("res://ui/patch_editor.tscn")
const TEMP_DIR: String = "user://text_size_test"
const SAVE: String = TEMP_DIR + "/progress.json"
const MISSION: String = "m1_vlan_ping"


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(TEMP_DIR)
	if FileAccess.file_exists(SAVE):
		DirAccess.remove_absolute(SAVE)
	assert_bool(Sim.load_scenario_id(MISSION).ok).is_true()


func after_test() -> void:
	Progress.close()
	Sim.load_scenario_id(MISSION)


func _font_size(screen: CanvasLayer) -> int:
	return (screen.get_child(0) as Control).theme.default_font_size


func _add(scene: PackedScene) -> CanvasLayer:
	var screen: CanvasLayer = auto_free(scene.instantiate()) as CanvasLayer
	add_child(screen)
	return screen


func test_each_console_screen_follows_the_setting() -> void:
	var screens: Array[CanvasLayer] = [_add(TERMINAL_SCENE), _add(LOG_VIEWER_SCENE), _add(EDITOR_SCENE)]
	var bases: Array[int] = [Terminal.FONT_SIZE, LogViewer.FONT_SIZE, PatchEditor.FONT_SIZE]
	for i: int in screens.size():
		assert_int(_font_size(screens[i])).is_equal(bases[i])
	Progress.set_console_text_size(ProgressScript.TextSize.EXTRA_LARGE)
	for i: int in screens.size():
		assert_int(_font_size(screens[i])).is_equal(roundi(bases[i] * 1.5))
	Progress.set_console_text_size(ProgressScript.TextSize.LARGE)
	for i: int in screens.size():
		assert_int(_font_size(screens[i])).is_equal(roundi(bases[i] * 1.25))


func test_a_screen_built_later_starts_at_the_saved_size() -> void:
	Progress.set_console_text_size(ProgressScript.TextSize.LARGE)
	assert_int(_font_size(_add(TERMINAL_SCENE))).is_equal(roundi(Terminal.FONT_SIZE * 1.25))


func test_the_size_is_saved_and_read_back() -> void:
	var p: Node = auto_free(ProgressScript.new())
	p.open(SAVE)
	assert_int(p.console_text_size()).is_equal(ProgressScript.TextSize.NORMAL)
	p.set_console_text_size(ProgressScript.TextSize.EXTRA_LARGE)
	var again: Node = auto_free(ProgressScript.new())
	again.open(SAVE)
	assert_int(again.console_text_size()).is_equal(ProgressScript.TextSize.EXTRA_LARGE)
	again.close()
	assert_int(again.console_text_size()).is_equal(ProgressScript.TextSize.NORMAL)


func test_a_bad_saved_size_is_clamped() -> void:
	var f: FileAccess = FileAccess.open(SAVE, FileAccess.WRITE)
	f.store_string('{"settings": {"console_text_size": 99}}')
	f.close()
	var p: Node = auto_free(ProgressScript.new())
	p.open(SAVE)
	assert_int(p.console_text_size()).is_equal(ProgressScript.TextSize.EXTRA_LARGE)


func test_the_settings_panel_shows_and_changes_it() -> void:
	Progress.set_console_text_size(ProgressScript.TextSize.LARGE)
	var panel: SettingsPanel = auto_free(SettingsPanel.new())
	add_child(panel)
	var options: OptionButton = panel.text_size_options()
	assert_int(options.item_count).is_equal(3)
	assert_int(options.selected).is_equal(ProgressScript.TextSize.LARGE)
	options.select(ProgressScript.TextSize.EXTRA_LARGE)
	options.item_selected.emit(ProgressScript.TextSize.EXTRA_LARGE)
	assert_int(Progress.console_text_size()).is_equal(ProgressScript.TextSize.EXTRA_LARGE)
