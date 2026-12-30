class_name TestKeyBindings
extends GdUnitTestSuite
## Rebinding the movement, interact, hint and objectives keys. `Progress` saves
## the changes and puts them into the InputMap.

const ProgressScript: GDScript = preload("res://game/progress.gd")
const TEMP_DIR: String = "user://key_bindings_test"
const SAVE: String = TEMP_DIR + "/progress.json"


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(TEMP_DIR)
	if FileAccess.file_exists(SAVE):
		DirAccess.remove_absolute(SAVE)
	Progress.close()


func after_test() -> void:
	Progress.close()


func _opened() -> Node:
	var p: Node = auto_free(ProgressScript.new())
	p.open(SAVE)
	return p


func _press(physical: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.pressed = true
	event.physical_keycode = physical
	return event


func _write(text: String) -> void:
	var f: FileAccess = FileAccess.open(SAVE, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func test_the_defaults_are_the_project_input_map() -> void:
	assert_int(Progress.key_for(&"move_forward")).is_equal(KEY_W)
	assert_int(Progress.key_for(&"crouch")).is_equal(KEY_CTRL)
	assert_int(Progress.key_for(&"interact")).is_equal(KEY_E)
	assert_int(Progress.key_for(&"hint")).is_equal(KEY_H)


func test_a_new_key_replaces_the_old_one_in_the_input_map() -> void:
	Progress.bind_key(&"move_forward", KEY_I)
	assert_int(Progress.key_for(&"move_forward")).is_equal(KEY_I)
	assert_bool(_press(KEY_I).is_action_pressed(&"move_forward")).is_true()
	assert_bool(_press(KEY_W).is_action_pressed(&"move_forward")).is_false()


func test_rebinding_interact_keeps_the_left_click() -> void:
	Progress.bind_key(&"interact", KEY_F)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	assert_bool(click.is_action_pressed(&"interact")).is_true()
	assert_bool(_press(KEY_F).is_action_pressed(&"interact")).is_true()


func test_taking_another_actions_key_swaps_the_two() -> void:
	Progress.bind_key(&"move_forward", KEY_S)
	assert_int(Progress.key_for(&"move_forward")).is_equal(KEY_S)
	assert_int(Progress.key_for(&"move_back")).is_equal(KEY_W)
	assert_bool(_press(KEY_S).is_action_pressed(&"move_back")).is_false()


func test_escape_and_no_key_are_refused() -> void:
	Progress.bind_key(&"hint", KEY_ESCAPE)
	Progress.bind_key(&"hint", KEY_NONE)
	assert_int(Progress.key_for(&"hint")).is_equal(KEY_H)
	assert_bool(_press(KEY_ESCAPE).is_action_pressed(&"cancel")).is_true()


func test_reset_restores_every_default() -> void:
	Progress.bind_key(&"hint", KEY_J)
	Progress.bind_key(&"crouch", KEY_C)
	Progress.reset_keys()
	assert_int(Progress.key_for(&"hint")).is_equal(KEY_H)
	assert_int(Progress.key_for(&"crouch")).is_equal(KEY_CTRL)
	assert_bool(_press(KEY_J).is_action_pressed(&"hint")).is_false()


func test_closing_the_save_restores_the_default_input_map() -> void:
	Progress.bind_key(&"hint", KEY_J)
	Progress.close()
	assert_bool(_press(KEY_H).is_action_pressed(&"hint")).is_true()


func test_keys_and_invert_look_are_saved_and_read_back() -> void:
	var p: Node = _opened()
	assert_bool(p.invert_look()).is_false()
	p.bind_key(&"move_forward", KEY_S)
	p.bind_key(&"crouch", KEY_C)
	p.set_invert_look(true)
	p.close()
	assert_bool(p.invert_look()).is_false()
	var again: Node = _opened()
	assert_int(again.key_for(&"move_forward")).is_equal(KEY_S)
	assert_int(again.key_for(&"move_back")).is_equal(KEY_W)
	assert_int(again.key_for(&"crouch")).is_equal(KEY_C)
	assert_bool(again.invert_look()).is_true()


func test_a_hand_edited_save_never_leaves_two_actions_on_one_key() -> void:
	_write('{"settings": {"keys": {"move_forward": 74, "move_back": 74, "hint": "x", "jump": 75, "crouch": 4194305}}}')
	var p: Node = _opened()
	assert_int(p.key_for(&"move_back")).is_equal(KEY_J)
	assert_int(p.key_for(&"move_forward")).is_not_equal(KEY_J)
	assert_int(p.key_for(&"hint")).is_equal(KEY_H)
	assert_int(p.key_for(&"crouch")).is_equal(KEY_CTRL)


func test_a_change_emits_settings_changed_once() -> void:
	var count: Array[int] = [0]
	var on_change: Callable = func() -> void: count[0] += 1
	Progress.settings_changed.connect(on_change)
	Progress.bind_key(&"hint", KEY_J)
	Progress.bind_key(&"hint", KEY_J)
	Progress.set_invert_look(true)
	Progress.settings_changed.disconnect(on_change)
	assert_int(count[0]).is_equal(2)
