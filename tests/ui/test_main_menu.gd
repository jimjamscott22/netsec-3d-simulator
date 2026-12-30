class_name TestMainMenu
extends GdUnitTestSuite
## The main menu and its settings panel (task 1.31). Each test opens a temp
## save first, so the menu never opens the player's real one.

const MENU_SCENE: PackedScene = preload("res://ui/main_menu.tscn")
const TEMP_DIR: String = "user://main_menu_test"
const SAVE: String = TEMP_DIR + "/progress.json"
const MISSION: String = "m1_vlan_ping"
const SECOND: String = "m2_log_triage"
const EMPTY_DIR: String = "user://main_menu_test_no_scenarios"
const MANY_DIR: String = "user://main_menu_test_many_scenarios"


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(TEMP_DIR)
	if FileAccess.file_exists(SAVE):
		DirAccess.remove_absolute(SAVE)
	Progress.open(SAVE)


func after_test() -> void:
	Sim.scenario_dir = Sim.SCENARIO_DIR
	for file: String in DirAccess.get_files_at(MANY_DIR) if DirAccess.dir_exists_absolute(MANY_DIR) else PackedStringArray():
		DirAccess.remove_absolute(MANY_DIR.path_join(file))
	Progress.close()
	if FileAccess.file_exists(SAVE):
		DirAccess.remove_absolute(SAVE)
	Sim.load_scenario_id(MISSION)


func _menu() -> MainMenu:
	var menu: MainMenu = auto_free(MENU_SCENE.instantiate()) as MainMenu
	add_child(menu)
	return menu


## The menu laid out in a window of `window_size`.
func _menu_in(window_size: Vector2i) -> MainMenu:
	var window: SubViewport = auto_free(SubViewport.new()) as SubViewport
	window.size = window_size
	add_child(window)
	var menu: MainMenu = MENU_SCENE.instantiate() as MainMenu
	window.add_child(menu)
	for frame: int in 4:
		await get_tree().process_frame
	return menu


## Points the catalog at `count` copies of mission 1, all but the last completed.
func _use_missions(count: int) -> void:
	DirAccess.make_dir_recursive_absolute(MANY_DIR)
	var data: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string(Sim.SCENARIO_DIR.path_join(MISSION + ".json"))
	)
	for number: int in range(1, count + 1):
		data["id"] = "copy_%d" % number
		data["sequence"] = number
		var file := FileAccess.open(MANY_DIR.path_join("copy_%d.json" % number), FileAccess.WRITE)
		file.store_string(JSON.stringify(data))
		file.close()
		if number < count:
			Progress.mark_completed("copy_%d" % number)
	Sim.scenario_dir = MANY_DIR


func _is_inside(inner: Control, outer: Rect2) -> bool:
	return outer.encloses(inner.get_global_rect())


func test_keeps_a_save_that_is_already_open() -> void:
	_menu()
	assert_str(Progress.path()).is_equal(SAVE)


func test_lists_the_missions_in_sequence_order() -> void:
	var menu: MainMenu = _menu()
	assert_array(menu.mission_ids().slice(0, 2)).is_equal([MISSION, SECOND])
	assert_str(menu.mission_title_text(1)).is_equal("Who Knocked?")


func test_shows_the_first_mission_not_started() -> void:
	var menu: MainMenu = _menu()
	assert_str(menu.mission_title_text()).is_equal("Day One: Get Them Talking")
	assert_str(menu.mission_status_text()).is_equal("Not started")
	assert_bool(menu.start_button().disabled).is_false()
	assert_str(menu.error_text()).is_empty()
	assert_bool(menu.settings_open()).is_false()


func test_shows_a_completed_mission() -> void:
	Progress.mark_completed(MISSION)
	var menu: MainMenu = _menu()
	assert_str(menu.mission_status_text()).is_equal("Completed")


func test_the_next_mission_is_locked_until_the_one_before_is_completed() -> void:
	var menu: MainMenu = _menu()
	assert_bool(menu.is_mission_locked(0)).is_false()
	assert_bool(menu.is_mission_locked(1)).is_true()
	assert_str(menu.mission_status_text(1)).is_equal("Locked")
	assert_bool(menu.start_button(1).disabled).is_true()

	Progress.mark_completed(MISSION)
	menu.refresh_missions()
	assert_bool(menu.is_mission_locked(1)).is_false()
	assert_str(menu.mission_status_text(1)).is_equal("Not started")
	assert_bool(menu.start_button(1).disabled).is_false()


func test_a_locked_mission_cannot_be_started() -> void:
	var menu: MainMenu = _menu()
	var started: Array[String] = []
	menu.start_requested.connect(started.append)
	assert_bool(menu.start_mission(SECOND)).is_false()
	assert_array(started).is_empty()


func test_an_unknown_mission_cannot_be_started() -> void:
	var menu: MainMenu = _menu()
	assert_bool(menu.start_mission("no_such_mission")).is_false()


func test_starting_the_unlocked_second_mission_loads_it() -> void:
	Progress.mark_completed(MISSION)
	var menu: MainMenu = _menu()
	var started: Array[String] = []
	menu.start_requested.connect(started.append)
	menu.start_button(1).pressed.emit()
	assert_array(started).contains_exactly([SECOND])
	assert_str(Sim.scenario_view().scenario_id()).is_equal(SECOND)


func test_start_reloads_the_mission_from_scratch_and_announces_it() -> void:
	var menu: MainMenu = _menu()
	assert_bool(Sim.load_scenario_id(MISSION).ok).is_true()
	assert_bool(Sim.connect_link("S1:Fa0/2", "PC-B:Eth0").ok).is_true()
	var started: Array[String] = []
	menu.start_requested.connect(started.append)

	assert_bool(menu.start_mission()).is_true()
	assert_array(started).contains_exactly([MISSION])
	# The fresh load dropped the cable plugged in above.
	assert_object(Sim.device_view("PC-B").interface("Ethernet0")["peer"]).is_null()


func test_start_button_starts_the_mission() -> void:
	var menu: MainMenu = _menu()
	var started: Array[String] = []
	menu.start_requested.connect(started.append)
	menu.start_button().pressed.emit()
	assert_array(started).contains_exactly([MISSION])


func test_with_no_scenario_files_the_menu_says_so() -> void:
	DirAccess.make_dir_recursive_absolute(EMPTY_DIR)
	Sim.scenario_dir = EMPTY_DIR
	var menu: MainMenu = _menu()
	assert_array(menu.mission_ids()).is_empty()
	assert_str(menu.error_text()).starts_with("No missions found.")
	assert_bool(menu.start_mission()).is_false()
	assert_object(menu.start_button()).is_null()


# --- bonus stars ------------------------------------------------------------------


func test_only_a_mission_with_a_bonus_shows_a_star() -> void:
	var menu: MainMenu = _menu()
	assert_str(menu.mission_bonus_text(0)).is_empty()
	assert_object(menu.mission_bonus_star(0)).is_null()
	assert_str(menu.mission_bonus_text(1)).is_equal("Bonus not earned")
	assert_bool(menu.mission_bonus_star(1).earned).is_false()


## The words and the star's shape (filled or outline) say it, not just a colour.
func test_an_earned_bonus_shows_a_filled_star() -> void:
	Progress.mark_completed(MISSION)
	Progress.mark_completed(SECOND)
	Progress.mark_bonus_earned(SECOND)
	var menu: MainMenu = _menu()
	assert_str(menu.mission_status_text(1)).is_equal("Completed")
	assert_str(menu.mission_bonus_text(1)).is_equal("Bonus earned")
	assert_bool(menu.mission_bonus_star(1).earned).is_true()


func test_the_star_keeps_its_row_inside_a_720p_screen() -> void:
	Progress.mark_completed(MISSION)
	Progress.mark_completed(SECOND)
	Progress.mark_bonus_earned(SECOND)
	var menu: MainMenu = await _menu_in(Vector2i(1280, 720))
	menu.start_button(1).grab_focus()
	for frame: int in 4:
		await get_tree().process_frame
	var view: Rect2 = menu.missions_scroll().get_global_rect()
	var row: Control = menu.start_button(1).get_parent().get_parent()
	assert_bool(_is_inside(row, view)).is_true()
	var star: BonusStar = menu.mission_bonus_star(1)
	assert_bool(_is_inside(star, row.get_global_rect())).is_true()
	assert_float(star.size.x).is_greater(0.0)
	assert_float(star.size.y).is_greater(0.0)
	# The bonus line adds no height to the row, so the list is as long as before.
	var plain: Control = menu.start_button(0).get_parent().get_parent()
	assert_float(row.size.y).is_equal(plain.size.y)


# --- a long mission list ----------------------------------------------------------


func test_the_shipped_missions_keep_every_button_on_a_720p_screen() -> void:
	# Six missions no longer fit without scrolling.
	var menu: MainMenu = await _menu_in(Vector2i(1280, 720))
	var screen := Rect2(0, 0, 1280, 720)
	assert_bool(_is_inside(menu.missions_scroll(), screen)).is_true()
	assert_bool(_is_inside(menu.quit_button(), screen)).is_true()


func test_the_menu_opens_on_the_next_mission_to_play() -> void:
	_use_missions(9)
	var menu: MainMenu = await _menu_in(Vector2i(1280, 720))
	assert_bool(menu.start_button(8).has_focus()).is_true()
	var row: Control = menu.start_button(8).get_parent().get_parent()
	assert_bool(_is_inside(row, menu.missions_scroll().get_global_rect())).is_true()


func test_the_menu_opens_on_the_first_mission_when_all_are_completed() -> void:
	_use_missions(3)
	Progress.mark_completed("copy_3")
	var menu: MainMenu = await _menu_in(Vector2i(1280, 720))
	assert_bool(menu.start_button(0).has_focus()).is_true()


func test_a_long_mission_list_scrolls_and_keeps_every_button_on_screen() -> void:
	_use_missions(9)
	var menu: MainMenu = await _menu_in(Vector2i(1280, 720))
	var screen := Rect2(0, 0, 1280, 720)
	assert_int(menu.mission_ids().size()).is_equal(9)
	assert_bool(menu.missions_scroll().get_v_scroll_bar().visible).is_true()
	assert_bool(_is_inside(menu.missions_scroll(), screen)).is_true()
	assert_bool(_is_inside(menu.quit_button(), screen)).is_true()
	# Settings takes the place of the buttons and is taller than they are.
	menu.open_settings()
	for frame: int in 4:
		await get_tree().process_frame
	assert_bool(_is_inside(menu.settings_panel(), screen)).is_true()
	assert_bool(_is_inside(menu.settings_back_button(), screen)).is_true()
	assert_bool(_is_inside(menu.missions_scroll(), screen)).is_true()


func test_focusing_a_mission_below_the_fold_scrolls_to_it() -> void:
	_use_missions(9)
	var menu: MainMenu = await _menu_in(Vector2i(1280, 720))
	var view: Rect2 = menu.missions_scroll().get_global_rect()
	# The whole row, not just its button: the row's panel holds both.
	var row: Control = menu.start_button(8).get_parent().get_parent()
	menu.start_button(0).grab_focus()
	for frame: int in 4:
		await get_tree().process_frame
	assert_bool(_is_inside(row, view)).is_false()
	menu.start_button(8).grab_focus()
	for frame: int in 4:
		await get_tree().process_frame
	assert_bool(_is_inside(row, view)).is_true()


func test_the_mission_list_follows_the_window_size() -> void:
	_use_missions(9)
	var menu: MainMenu = await _menu_in(Vector2i(1280, 720))
	(menu.get_viewport() as SubViewport).size = Vector2i(1920, 1200)
	for frame: int in 4:
		await get_tree().process_frame
	assert_bool(menu.missions_scroll().get_v_scroll_bar().visible).is_false()
	assert_bool(_is_inside(menu.quit_button(), Rect2(0, 0, 1920, 1200))).is_true()


func test_settings_open_and_close() -> void:
	var menu: MainMenu = _menu()
	menu.open_settings()
	assert_bool(menu.settings_open()).is_true()
	menu.close_settings()
	assert_bool(menu.settings_open()).is_false()


func test_esc_closes_settings() -> void:
	var menu: MainMenu = _menu()
	menu.open_settings()
	var esc := InputEventAction.new()
	esc.action = "cancel"
	esc.pressed = true
	menu._unhandled_input(esc)
	assert_bool(menu.settings_open()).is_false()


func test_credits_open_in_place_of_the_missions_and_close() -> void:
	var menu: MainMenu = _menu()
	menu.credits_button().pressed.emit()
	assert_bool(menu.credits_open()).is_true()
	assert_bool(menu.start_button().is_visible_in_tree()).is_false()
	assert_str(menu.credits_panel().plain_text()).contains("Kenney")
	menu.close_credits()
	assert_bool(menu.credits_open()).is_false()
	assert_bool(menu.start_button().is_visible_in_tree()).is_true()


func test_esc_closes_credits() -> void:
	var menu: MainMenu = _menu()
	menu.open_credits()
	var esc := InputEventAction.new()
	esc.action = "cancel"
	esc.pressed = true
	menu._unhandled_input(esc)
	assert_bool(menu.credits_open()).is_false()


## A row of its own would take height from the mission list.
func test_credits_share_the_settings_row() -> void:
	var row: Node = _menu().credits_button().get_parent()
	assert_object(row).is_instanceof(HBoxContainer)
	var labels: Array = row.get_children().map(func(b: Button) -> String: return b.text)
	assert_array(labels).is_equal(["Settings", "Credits"])


# --- settings panel ---------------------------------------------------------------


func test_settings_show_the_saved_values() -> void:
	Progress.set_look_sensitivity(1.5)
	Progress.set_fullscreen(true)
	Progress.set_volume(0.25)
	var panel: SettingsPanel = _menu().settings_panel()
	assert_float(panel.look_slider().value).is_equal(1.5)
	assert_bool(panel.fullscreen_toggle().button_pressed).is_true()
	assert_float(panel.volume_slider().value).is_equal(0.25)
	assert_str(panel.look_value_text()).is_equal("1.50x")
	assert_str(panel.volume_value_text()).is_equal("25%")


func test_moving_the_controls_changes_and_saves_the_settings() -> void:
	var panel: SettingsPanel = _menu().settings_panel()
	panel.look_slider().value = 2.0
	panel.fullscreen_toggle().button_pressed = true
	panel.volume_slider().value = 0.4
	assert_float(Progress.look_sensitivity()).is_equal(2.0)
	assert_bool(Progress.fullscreen()).is_true()
	assert_float(Progress.volume()).is_equal(0.4)
	assert_str(panel.look_value_text()).is_equal("2.00x")
	assert_str(panel.volume_value_text()).is_equal("40%")
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	assert_float(saved["settings"]["volume"]).is_equal(0.4)
	Progress.set_fullscreen(false)


func test_the_panel_follows_changes_made_elsewhere() -> void:
	var panel: SettingsPanel = _menu().settings_panel()
	Progress.set_volume(0.1)
	assert_float(panel.volume_slider().value).is_equal(0.1)
	assert_str(panel.volume_value_text()).is_equal("10%")


# --- the build's version ------------------------------------------------------------


func test_version_text_names_a_stamped_build_and_a_checkout() -> void:
	assert_str(MainMenu.version_text("1.0.0")).is_equal("v1.0.0")
	assert_str(MainMenu.version_text("1.0.0-rc.2")).is_equal("v1.0.0-rc.2")
	assert_str(MainMenu.version_text("")).is_equal("Development build")
	assert_str(MainMenu.version_text("  ")).is_equal("Development build")


func test_the_menu_shows_the_version_the_release_stamped() -> void:
	var before: Variant = ProjectSettings.get_setting(MainMenu.VERSION_SETTING, "")
	ProjectSettings.set_setting(MainMenu.VERSION_SETTING, "1.2.3-rc.4")
	var menu: MainMenu = _menu()
	ProjectSettings.set_setting(MainMenu.VERSION_SETTING, before)
	assert_str(menu.version_label().text).is_equal("v1.2.3-rc.4")


func test_the_version_sits_in_the_bottom_right_corner() -> void:
	var window: SubViewport = auto_free(SubViewport.new()) as SubViewport
	window.size = Vector2i(1280, 720)
	add_child(window)
	var menu: MainMenu = MENU_SCENE.instantiate() as MainMenu
	window.add_child(menu)
	for frame: int in 4:
		await get_tree().process_frame
	var rect: Rect2 = menu.version_label().get_global_rect()
	assert_bool(Rect2(0, 0, 1280, 720).encloses(rect)).is_true()
	assert_float(rect.position.x).is_greater(640.0)
	assert_float(rect.position.y).is_greater(600.0)
	assert_bool(rect.intersects(menu.quit_button().get_global_rect())).is_false()
