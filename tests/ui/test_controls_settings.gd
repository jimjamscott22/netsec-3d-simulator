class_name TestControlsSettings
extends GdUnitTestSuite
## The Controls view inside the settings panel, and the things that follow the
## bound keys: the player's look and the HUD's key prompt.

const MENU_SCENE: PackedScene = preload("res://ui/main_menu.tscn")
const MAIN_SCENE: PackedScene = preload("res://game/main.tscn")
const HUD_SCENE: PackedScene = preload("res://ui/mission_hud.tscn")
const MISSION: String = "m1_vlan_ping"


func before_test() -> void:
	Progress.close()
	assert_bool(Sim.load_scenario_id(MISSION).ok).is_true()


func after_test() -> void:
	Progress.close()
	Sim.load_scenario_id(MISSION)


func _panel() -> SettingsPanel:
	var panel: SettingsPanel = auto_free(SettingsPanel.new())
	add_child(panel)
	return panel


func _key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = code
	event.physical_keycode = code
	return event


func test_the_controls_view_opens_and_closes() -> void:
	var panel: SettingsPanel = _panel()
	assert_bool(panel.controls_open()).is_false()
	panel.controls_button().pressed.emit()
	assert_bool(panel.controls_open()).is_true()
	assert_bool(panel.volume_slider().is_visible_in_tree()).is_false()
	panel.close_controls()
	assert_bool(panel.volume_slider().is_visible_in_tree()).is_true()


func test_every_action_shows_its_key() -> void:
	var panel: SettingsPanel = _panel()
	assert_str(panel.key_button(&"move_forward").text).is_equal("W")
	assert_str(panel.key_button(&"hint").text).is_equal("H")
	Progress.bind_key(&"hint", KEY_J)
	assert_str(panel.key_button(&"hint").text).is_equal("J")


func test_clicking_a_key_then_pressing_one_rebinds_it() -> void:
	var panel: SettingsPanel = _panel()
	panel.open_controls()
	panel.key_button(&"interact").pressed.emit()
	assert_str(panel.key_button(&"interact").text).is_equal(SettingsPanel.WAITING)
	panel._input(_key(KEY_F))
	assert_int(Progress.key_for(&"interact")).is_equal(KEY_F)
	assert_str(panel.key_button(&"interact").text).is_equal("F")


func test_escape_cancels_the_wait_and_then_leaves_the_view() -> void:
	var panel: SettingsPanel = _panel()
	panel.open_controls()
	panel.key_button(&"interact").pressed.emit()
	panel._input(_key(KEY_ESCAPE))
	assert_str(panel.key_button(&"interact").text).is_equal("E")
	assert_bool(panel.controls_open()).is_true()
	panel._input(_key(KEY_ESCAPE))
	assert_bool(panel.controls_open()).is_false()


func test_invert_look_and_reset() -> void:
	var panel: SettingsPanel = _panel()
	panel.invert_toggle().button_pressed = true
	assert_bool(Progress.invert_look()).is_true()
	Progress.bind_key(&"hint", KEY_J)
	panel.reset_button().pressed.emit()
	assert_int(Progress.key_for(&"hint")).is_equal(KEY_H)


## Esc belongs to the panel while its Controls view is open, so the menu behind
## it stays where it is.
func test_esc_in_the_pause_menu_backs_out_one_step_at_a_time() -> void:
	var main: Node = auto_free(MAIN_SCENE.instantiate())
	add_child(main)
	(main.get_node("MissionCard") as MissionCard).close()
	var pause: PauseMenu = main.get_node("PauseMenu") as PauseMenu
	pause.open()
	pause.open_settings()
	pause.settings_panel().open_controls()
	get_viewport().push_input(_key(KEY_ESCAPE))
	assert_bool(pause.settings_panel().controls_open()).is_false()
	assert_bool(pause.settings_open()).is_true()


func test_leaving_settings_forgets_a_pending_key_wait() -> void:
	var menu: MainMenu = auto_free(MENU_SCENE.instantiate())
	add_child(menu)
	menu.open_settings()
	var panel: SettingsPanel = menu.settings_panel()
	panel.open_controls()
	panel.key_button(&"hint").pressed.emit()
	menu.close_settings()
	panel._input(_key(KEY_J))
	assert_int(Progress.key_for(&"hint")).is_equal(KEY_H)
	menu.open_settings()
	assert_bool(panel.controls_open()).is_false()


func test_the_controls_view_fits_a_720p_screen() -> void:
	var viewport: SubViewport = auto_free(SubViewport.new())
	viewport.size = Vector2i(1280, 720)
	add_child(viewport)
	var menu: MainMenu = MENU_SCENE.instantiate()
	viewport.add_child(menu)
	menu.open_settings()
	menu.settings_panel().open_controls()
	for frame: int in 4:
		await get_tree().process_frame
	var screen := Rect2(0, 0, 1280, 720)
	assert_bool(screen.encloses(menu.settings_panel().get_global_rect())).is_true()
	assert_bool(screen.encloses(menu.settings_back_button().get_global_rect())).is_true()


func test_invert_look_reaches_the_player() -> void:
	var main: Node = auto_free(MAIN_SCENE.instantiate())
	add_child(main)
	var player: Player = main.get_node("Player") as Player
	assert_bool(player.invert_look).is_false()
	Progress.set_invert_look(true)
	assert_bool(player.invert_look).is_true()


func test_the_hud_names_the_bound_keys() -> void:
	var hud: MissionHud = auto_free(HUD_SCENE.instantiate()) as MissionHud
	add_child(hud)
	assert_str(hud.prompt_text()).is_equal("H hint · Tab objectives")
	Progress.bind_key(&"hint", KEY_J)
	Progress.bind_key(&"toggle_objectives", KEY_O)
	assert_str(hud.prompt_text()).is_equal("J hint · O objectives")
