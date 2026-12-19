class_name TestPauseMenu
extends GdUnitTestSuite
## The pause menu over the room (from the plan's parking lot): Esc in the room
## opens it once no cable is in hand; it offers Resume, Settings and Main menu,
## and takes every key while open. Keys go through the viewport, as a player's
## would. (Headless runs can't capture the mouse, so the player is always in
## its "mouse got away" branch here, where Esc pauses too.)

const MAIN_SCENE: PackedScene = preload("res://game/main.tscn")


func after_test() -> void:
	Sim.load_scenario_id("m1_vlan_ping")


func _main(mission: String = "m1_vlan_ping") -> Node:
	assert_bool(Sim.load_scenario_id(mission).ok).is_true()
	var main: Node = auto_free(MAIN_SCENE.instantiate())
	add_child(main)
	(main.get_node("MissionCard") as MissionCard).close()
	return main


func _pause(main: Node) -> PauseMenu:
	return main.get_node("PauseMenu") as PauseMenu


func _key(code: Key) -> InputEventKey:
	var k := InputEventKey.new()
	k.pressed = true
	k.keycode = code
	k.physical_keycode = code
	return k


func _press(code: Key) -> void:
	get_viewport().push_input(_key(code))
	var up := _key(code)
	up.pressed = false
	get_viewport().push_input(up)


func test_starts_closed() -> void:
	var pause: PauseMenu = _pause(_main())
	assert_bool(pause.is_open()).is_false()
	assert_bool(pause.visible).is_false()


func test_esc_in_the_room_opens_it_and_esc_resumes() -> void:
	var main: Node = _main()
	var pause: PauseMenu = _pause(main)
	_press(KEY_ESCAPE)
	assert_bool(pause.is_open()).is_true()
	assert_str(pause.mission_text()).is_equal("Day One: Get Them Talking")
	var resumed: Array[bool] = []
	pause.resumed.connect(func() -> void: resumed.append(true))
	_press(KEY_ESCAPE)
	assert_bool(pause.is_open()).is_false()
	assert_array(resumed).is_equal([true])


func test_resume_settings_and_main_menu_buttons() -> void:
	var main: Node = _main()
	var pause: PauseMenu = _pause(main)
	pause.open()
	var labels: Array = pause.buttons().map(func(b: Button) -> String: return b.text)
	assert_array(labels).is_equal(["Resume", "Settings", "Main menu"])
	pause.buttons()[0].pressed.emit()
	assert_bool(pause.is_open()).is_false()


func test_settings_open_inside_it_and_esc_goes_back_first() -> void:
	var pause: PauseMenu = _pause(_main())
	pause.open()
	pause.buttons()[1].pressed.emit()
	assert_bool(pause.settings_open()).is_true()
	assert_object(pause.settings_panel()).is_not_null()
	# A change made here is the same saved setting the main menu shows.
	var before: float = Progress.look_sensitivity()
	pause.settings_panel().look_slider().value = 1.5
	assert_float(Progress.look_sensitivity()).is_equal_approx(1.5, 0.001)
	Progress.set_look_sensitivity(before)
	_press(KEY_ESCAPE)
	assert_bool(pause.settings_open()).is_false()
	assert_bool(pause.is_open()).is_true()
	_press(KEY_ESCAPE)
	assert_bool(pause.is_open()).is_false()


func test_main_menu_leaves_the_mission() -> void:
	var main: Node = _main()
	var pause: PauseMenu = _pause(main)
	var asked: Array[bool] = []
	main.connect("menu_requested", func() -> void: asked.append(true))
	pause.open()
	pause.buttons()[2].pressed.emit()
	assert_array(asked).is_equal([true])
	assert_bool(pause.is_open()).is_false()


func test_keys_do_not_reach_the_room_or_hud_while_open() -> void:
	var main: Node = _main()
	var hud: MissionHud = main.get_node("MissionHUD") as MissionHud
	_press(KEY_ESCAPE)
	assert_bool(hud.objectives_visible()).is_true()
	_press(KEY_TAB)
	_press(KEY_H)
	assert_bool(hud.is_hint_shown()).is_false()
	# Tab moves focus in the menu instead of hiding the objectives.
	assert_bool(hud.objectives_visible()).is_true()
	assert_bool(_pause(main).is_open()).is_true()


func test_esc_with_a_cable_in_hand_drops_it_first() -> void:
	var main: Node = _main()
	var builder: RoomBuilder = main.get_node("Room/RoomBuilder") as RoomBuilder
	var player: Player = main.get_node("Player") as Player
	var status: Label = main.get_node("CablingHUD/Status") as Label
	var target: Area3D = builder.socket_for("S1:FastEthernet0/2").get_node("Target") as Area3D
	player.interacted.emit(target)
	assert_str(status.text).contains("Cable from Fa0/2")
	# The player's own Esc path: cancel first, pause only with nothing to cancel.
	assert_bool(player.cancel_action.call()).is_true()
	assert_bool(_pause(main).is_open()).is_false()
	assert_str(status.text).not_contains("Cable from")
	assert_bool(player.cancel_action.call()).is_false()


func test_esc_does_not_pause_over_a_card_or_a_window() -> void:
	var main: Node = _main()
	var pause: PauseMenu = _pause(main)
	var card: MissionCard = main.get_node("MissionCard") as MissionCard
	card.show_briefing()
	_press(KEY_ESCAPE)  # closes the briefing, which takes the key
	assert_bool(card.is_open()).is_false()
	assert_bool(pause.is_open()).is_false()
	var terminal: Terminal = main.get_node("Terminal") as Terminal
	assert_bool(terminal.open("R1")).is_true()
	_press(KEY_ESCAPE)  # closes the terminal
	assert_bool(terminal.is_open()).is_false()
	assert_bool(pause.is_open()).is_false()
	# Even if a pause request slipped through, it is ignored behind a window.
	assert_bool(terminal.open("R1")).is_true()
	(main.get_node("Player") as Player).pause_requested.emit()
	assert_bool(pause.is_open()).is_false()


func test_the_player_alone_just_frees_the_mouse() -> void:
	var player: Player = auto_free(preload("res://world/player.tscn").instantiate()) as Player
	add_child(player)
	var asked: Array[bool] = []
	# With no pause menu connected, Esc never emits a request no one hears.
	assert_bool(player.pause_requested.get_connections().is_empty()).is_true()
	player.pause_requested.connect(func() -> void: asked.append(true))
	_press(KEY_ESCAPE)
	assert_array(asked).is_equal([true])
