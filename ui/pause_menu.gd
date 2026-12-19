class_name PauseMenu
extends CanvasLayer
## The pause menu over the room (from the plan's parking lot): Resume, Settings
## and Main menu. Esc in the room opens it (`Player.pause_requested`, wired by
## `game/main.gd`), once no cable is in hand.
##
## While open it takes every key and click, as `MissionCard` does, so nothing
## behind it reacts: the GUI gets the keys that move focus and press buttons,
## and the rest stop here. Esc goes back from Settings, then resumes. The sim
## has no clock, so nothing needs to stop running: the player simply can't act.

## Resume, Esc or `close()`: the mouse is the player's again.
signal resumed
## Main menu: the mission is left as it is (nothing is saved for it).
signal menu_requested

const TITLE: String = "Paused"
const LEAVE_NOTE: String = "Leaving for the main menu ends this attempt: the mission starts over next time."
const WIDTH: float = 460.0
const BACKDROP: Color = Color(0.0, 0.0, 0.0, 0.55)
const PANEL: Color = Color(0.11, 0.12, 0.14, 0.96)
const TEXT: Color = Color(0.92, 0.94, 0.92)
const MUTED: Color = Color(0.62, 0.64, 0.66)
const BUTTON_SIZE: Vector2 = Vector2(0.0, 40.0)

var _mission: Label
var _main: VBoxContainer
var _resume: Button
var _settings_button: Button
var _menu_button: Button
var _settings: VBoxContainer
var _settings_panel: SettingsPanel
var _back: Button


func _ready() -> void:
	layer = 20  # above the HUD and the cabling prompt
	_build()
	hide()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.keycode != KEY_ESCAPE:
		return
	get_viewport().set_input_as_handled()
	if settings_open():
		close_settings()
	else:
		close()


## Whatever the GUI (focus moves, button presses) left, nothing behind the menu gets.
func _unhandled_input(event: InputEvent) -> void:
	if visible and (event is InputEventKey or event is InputEventMouseButton):
		get_viewport().set_input_as_handled()


# --- public ---------------------------------------------------------------------


func open() -> void:
	var view: ScenarioView = Sim.scenario_view()
	_mission.text = view.title() if view != null else ""
	_settings.hide()
	_main.show()
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_resume.grab_focus.call_deferred()


## Resume: hides the menu and hands the mouse back to the player.
func close() -> void:
	if not visible:
		return
	hide()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	resumed.emit()


func is_open() -> bool:
	return visible


func open_settings() -> void:
	_main.hide()
	_settings.show()
	_back.grab_focus.call_deferred()


func close_settings() -> void:
	_settings.hide()
	_main.show()
	_settings_button.grab_focus.call_deferred()


func settings_open() -> bool:
	return visible and _settings.visible


func settings_panel() -> SettingsPanel:
	return _settings_panel


func mission_text() -> String:
	return _mission.text


## The main view's buttons, top to bottom: Resume, Settings, Main menu.
func buttons() -> Array[Button]:
	return [_resume, _settings_button, _menu_button]


# --- internals ------------------------------------------------------------------


func _leave() -> void:
	hide()
	menu_requested.emit()


func _build() -> void:
	# Full-screen and click-stopping, so a click beside the panel doesn't reach
	# the player (whose left click would take the mouse back).
	var backdrop := ColorRect.new()
	backdrop.color = BACKDROP
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = WIDTH
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL
	style.set_content_margin_all(24.0)
	style.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	panel.add_child(column)
	column.add_child(_label(TITLE, TEXT, 26))
	_mission = _label("", MUTED, 16)
	column.add_child(_mission)

	_main = VBoxContainer.new()
	_main.add_theme_constant_override("separation", 10)
	column.add_child(_main)
	_resume = _button("Resume", close, _main)
	_settings_button = _button("Settings", open_settings, _main)
	_menu_button = _button("Main menu", _leave, _main)
	var note: Label = _label(LEAVE_NOTE, MUTED, 13)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_main.add_child(note)

	_settings = VBoxContainer.new()
	_settings.add_theme_constant_override("separation", 18)
	_settings.hide()
	column.add_child(_settings)
	_settings_panel = SettingsPanel.new()
	_settings.add_child(_settings_panel)
	_back = Button.new()
	_back.text = "Back"
	_back.custom_minimum_size = Vector2(120.0, 36.0)
	_back.size_flags_horizontal = Control.SIZE_SHRINK_END
	_back.pressed.connect(close_settings)
	_settings.add_child(_back)


func _button(text: String, on_press: Callable, parent: Control) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = BUTTON_SIZE
	button.pressed.connect(on_press)
	parent.add_child(button)
	return button


func _label(text: String, color: Color, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", size)
	return label
