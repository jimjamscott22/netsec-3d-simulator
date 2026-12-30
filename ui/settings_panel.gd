class_name SettingsPanel
extends VBoxContainer
## Mouse sensitivity, fullscreen, volume and console text size (task 1.31), and
## a Controls view that rebinds keys and inverts the mouse. Each change goes
## straight to the `Progress` autoload, which applies and saves it; the controls
## follow `Progress.settings_changed`, so they always show what is saved. Built
## in code, like the other UI screens.
##
## In the Controls view, clicking a key button waits for the next key press.
## Esc stops the wait, and a second Esc goes back to the other settings.

const LABEL_WIDTH: float = 180.0
const CONTROL_WIDTH: float = 260.0
const ACTION_WIDTH: float = 110.0
const KEY_WIDTH: float = 110.0
const TEXT: Color = Color(0.85, 0.88, 0.90)
const TEXT_SIZE_NAMES: PackedStringArray = ["Normal", "Large", "Extra large"]
## Shown on a key button while it waits for the new key.
const WAITING: String = "Press a key"

var _rows: VBoxContainer
var _controls: VBoxContainer
var _look: HSlider
var _look_value: Label
var _fullscreen: CheckButton
var _volume: HSlider
var _volume_value: Label
var _text_size: OptionButton
var _controls_button: Button
var _invert: CheckButton
var _key_buttons: Dictionary[StringName, Button] = {}
var _reset_keys: Button
var _done: Button
## The action whose new key is awaited, or empty.
var _waiting_for: StringName = &""


func _ready() -> void:
	add_theme_constant_override("separation", 14)
	_build()
	_sync()
	Progress.settings_changed.connect(_sync)
	visibility_changed.connect(_on_visibility_changed)


## Keys are taken here, before the GUI and before the menu behind reads Esc.
func _input(event: InputEvent) -> void:
	if not controls_open() or not is_visible_in_tree():
		return
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if _waiting_for.is_empty():
		if key.keycode != KEY_ESCAPE:
			return
		close_controls()
	else:
		var action: StringName = _waiting_for
		_waiting_for = &""
		if key.keycode != KEY_ESCAPE:
			Progress.bind_key(action, key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode)
		_sync()
	if is_inside_tree():
		get_viewport().set_input_as_handled()


# --- public ---------------------------------------------------------------------


func open_controls() -> void:
	_rows.hide()
	_controls.show()
	_done.grab_focus.call_deferred()


func close_controls() -> void:
	_waiting_for = &""
	_controls.hide()
	_rows.show()
	_sync()
	_controls_button.grab_focus.call_deferred()


func controls_open() -> bool:
	return _controls.visible


func look_slider() -> HSlider:
	return _look


func fullscreen_toggle() -> CheckButton:
	return _fullscreen


func volume_slider() -> HSlider:
	return _volume


func text_size_options() -> OptionButton:
	return _text_size


func controls_button() -> Button:
	return _controls_button


func invert_toggle() -> CheckButton:
	return _invert


## The button showing `action`'s key, one of `KeyBindings.ACTIONS`.
func key_button(action: StringName) -> Button:
	return _key_buttons.get(action)


func reset_button() -> Button:
	return _reset_keys


## The value text beside each slider, e.g. "1.00x" and "80%".
func look_value_text() -> String:
	return _look_value.text


func volume_value_text() -> String:
	return _volume_value.text


# --- internals ------------------------------------------------------------------


func _sync() -> void:
	_look.set_value_no_signal(Progress.look_sensitivity())
	_fullscreen.set_pressed_no_signal(Progress.fullscreen())
	_volume.set_value_no_signal(Progress.volume())
	_text_size.select(Progress.console_text_size())
	_invert.set_pressed_no_signal(Progress.invert_look())
	_look_value.text = "%.2fx" % Progress.look_sensitivity()
	_volume_value.text = "%d%%" % roundi(Progress.volume() * 100.0)
	for action: StringName in _key_buttons:
		_key_buttons[action].text = WAITING if action == _waiting_for else KeyBindings.key_name(
			Progress.key_for(action)
		)


func _on_visibility_changed() -> void:
	if not is_visible_in_tree() and controls_open():
		close_controls()


func _wait_for_key(action: StringName) -> void:
	_waiting_for = action
	_sync()


func _build() -> void:
	_rows = _box()
	add_child(_rows)

	_look = _slider(
		Progress.LOOK_SENSITIVITY_MIN, Progress.LOOK_SENSITIVITY_MAX, 0.05, Progress.set_look_sensitivity
	)
	_look_value = _label("", 56.0)
	_row("Mouse sensitivity", [_look, _look_value])

	_fullscreen = CheckButton.new()
	_fullscreen.toggled.connect(Progress.set_fullscreen)
	_row("Fullscreen", [_fullscreen])

	_volume = _slider(0.0, 1.0, 0.05, Progress.set_volume)
	_volume_value = _label("", 56.0)
	_row("Volume", [_volume, _volume_value])

	# Item ids are the Progress.TextSize values, in order.
	_text_size = OptionButton.new()
	for item: String in TEXT_SIZE_NAMES:
		_text_size.add_item(item)
	_text_size.custom_minimum_size.x = CONTROL_WIDTH
	_text_size.item_selected.connect(Progress.set_console_text_size)
	_row("Console text size", [_text_size])

	_controls_button = Button.new()
	_controls_button.text = "Change"
	_controls_button.custom_minimum_size.x = CONTROL_WIDTH
	_controls_button.pressed.connect(open_controls)
	_row("Controls", [_controls_button])

	_build_controls()


func _build_controls() -> void:
	_controls = _box()
	_controls.hide()
	add_child(_controls)

	_invert = CheckButton.new()
	_invert.text = "Invert mouse look"
	_invert.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_invert.toggled.connect(Progress.set_invert_look)
	_controls.add_child(_invert)

	# Two actions to a line, so the view fits a 720p screen under the menu.
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	_controls.add_child(grid)
	for action: StringName in KeyBindings.ACTIONS:
		grid.add_child(_label(KeyBindings.TITLES[action], ACTION_WIDTH))
		var button := Button.new()
		button.custom_minimum_size.x = KEY_WIDTH
		button.pressed.connect(_wait_for_key.bind(action))
		grid.add_child(button)
		_key_buttons[action] = button

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	_controls.add_child(footer)
	_reset_keys = Button.new()
	_reset_keys.text = "Reset keys"
	_reset_keys.pressed.connect(Progress.reset_keys)
	footer.add_child(_reset_keys)
	_done = Button.new()
	_done.text = "Done"
	_done.pressed.connect(close_controls)
	footer.add_child(_done)


func _box() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	return box


func _slider(min_value: float, max_value: float, step: float, on_change: Callable) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.custom_minimum_size = Vector2(CONTROL_WIDTH, 24.0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(on_change)
	return slider


func _label(text: String, width: float) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = width
	label.add_theme_color_override("font_color", TEXT)
	return label


func _row(title: String, controls: Array[Control]) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(_label(title, LABEL_WIDTH))
	for control in controls:
		row.add_child(control)
	_rows.add_child(row)
