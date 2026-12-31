class_name MainMenu
extends Control
## The startup screen (SPEC §7.2 step 1, tasks 1.31, 2.10 and R.6): mission
## select, Settings, Credits and Quit. One row per mission from `Sim.scenario_catalog()`, in
## `sequence` order, each with its status (Completed, Not started, or Locked until
## the mission before it is completed in the saved progress) and a Start button.
## A mission with a bonus objective also shows a star under its status.
## The rows scroll once they no longer fit the window, so Quit stays on screen.
##
## It opens the player's save (`Progress.open()`) the first time it appears,
## unless something opened one already (tests open a temp file first).

## The player chose to start a mission and it loaded. When the menu is the
## running scene it then switches to the game scene itself.
signal start_requested(scenario_id: String)

const GAME_SCENE: String = "res://game/main.tscn"
const GAME_TITLE: String = "NetSec 3D Simulator"
## Where the release workflow stamps the version tag (tools/set_version.sh).
const VERSION_SETTING: String = "application/config/version"
const BACKGROUND: Color = Color(0.07, 0.08, 0.10)
const PANEL: Color = Color(0.12, 0.14, 0.17)
const TEXT: Color = Color(0.85, 0.88, 0.90)
const MUTED: Color = Color(0.55, 0.58, 0.62)
const DONE: Color = Color(0.35, 0.75, 0.40)
const ERROR: Color = Color(0.90, 0.40, 0.35)
const WIDTH: float = 560.0
## Space kept free above and below the menu before the mission list scrolls.
const SCREEN_MARGIN: float = 12.0
## The mission list never shrinks below about one row and a half.
const MISSIONS_MIN_HEIGHT: float = 120.0
## Room between the rows and the scroll bar, while there is one.
const SCROLL_BAR_GAP: int = 8

## Earned bonus star and its words.
const BONUS: Color = Color(0.95, 0.78, 0.30)
const BONUS_EARNED: String = "Bonus earned"
const BONUS_NOT_EARNED: String = "Bonus not earned"

## One entry per listed mission: `{id, title, locked, completed, panel,
## title_label, status_label, bonus_label, bonus_star, button}`; the two bonus
## ones are null for a mission without a bonus.
var _rows: Array[Dictionary] = []
var _column: VBoxContainer
var _missions_scroll: ScrollContainer
var _missions_margin: MarginContainer
var _missions_box: VBoxContainer
var _error: Label
var _buttons: VBoxContainer
var _settings_button: Button
var _quit: Button
var _settings: VBoxContainer
var _settings_panel: SettingsPanel
var _back: Button
var _credits_button: Button
var _credits: VBoxContainer
var _credits_panel: CreditsPanel
var _credits_back: Button
var _version: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if not Progress.is_open():
		Progress.open()
	_build()
	_add_version_label()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	refresh_missions()
	_focus_first_open_mission()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("cancel"):
		return
	if settings_open():
		close_settings()
		get_viewport().set_input_as_handled()
	elif credits_open():
		close_credits()
		get_viewport().set_input_as_handled()


# --- public ---------------------------------------------------------------------


## Reads the catalog and the saved progress again and redraws the mission rows.
func refresh_missions() -> void:
	for row: Dictionary in _rows:
		(row["panel"] as Node).free()
	_rows.clear()
	_error.hide()
	var missions: Array[ScenarioSummary] = Sim.scenario_catalog()
	var completed: Array[String] = Progress.completed_ids()
	for index: int in missions.size():
		_add_row(missions[index], index, Sim.is_mission_locked(missions, index, completed), completed)
	var problems: Array[String] = Sim.catalog_problems()
	if missions.is_empty():
		_show_error("No missions found.", problems)
	elif not problems.is_empty():
		_show_error("Some scenario files were left out:", problems)


## Loads a mission and announces it; `scenario_id` "" means the first mission in
## the list. A locked or unknown mission is refused. On a load error the menu stays,
## shows the problem and returns false.
func start_mission(scenario_id: String = "") -> bool:
	var row: Dictionary = _row_for(scenario_id)
	if row.is_empty() or row["locked"]:
		return false
	var id: String = row["id"]
	var result: LoadResult = Sim.load_scenario_id(id)
	if not result.ok:
		_show_error("Could not load the mission:", result.errors)
		return false
	start_requested.emit(id)
	if get_tree().current_scene == self:
		get_tree().change_scene_to_file(GAME_SCENE)
	return true


func open_settings() -> void:
	_buttons.hide()
	_settings.show()
	_back.grab_focus.call_deferred()


func close_settings() -> void:
	_settings.hide()
	_buttons.show()
	_settings_button.grab_focus.call_deferred()


func settings_open() -> bool:
	return _settings.visible


func settings_panel() -> SettingsPanel:
	return _settings_panel


func settings_back_button() -> Button:
	return _back


func open_credits() -> void:
	_buttons.hide()
	_missions_scroll.hide()
	_credits.show()
	_credits_back.grab_focus.call_deferred()


func close_credits() -> void:
	_credits.hide()
	_missions_scroll.show()
	_buttons.show()
	_credits_button.grab_focus.call_deferred()


func credits_open() -> bool:
	return _credits.visible


func credits_panel() -> CreditsPanel:
	return _credits_panel


func credits_button() -> Button:
	return _credits_button


func missions_scroll() -> ScrollContainer:
	return _missions_scroll


## The ids of the listed missions, in order.
func mission_ids() -> Array[String]:
	var ids: Array[String] = []
	for row: Dictionary in _rows:
		ids.append(row["id"])
	return ids


## Title of the mission at `index` in the list ("" if there is none).
func mission_title_text(index: int = 0) -> String:
	return (_rows[index]["title_label"] as Label).text if index < _rows.size() else ""


## "Completed", "Not started" or "Locked" for the mission at `index`.
func mission_status_text(index: int = 0) -> String:
	return (_rows[index]["status_label"] as Label).text if index < _rows.size() else ""


## "Bonus earned" or "Bonus not earned" for the mission at `index`; "" when it has
## no bonus.
func mission_bonus_text(index: int = 0) -> String:
	if index >= _rows.size() or _rows[index]["bonus_label"] == null:
		return ""
	return (_rows[index]["bonus_label"] as Label).text


## The bonus star of the mission at `index`, or null when it has no bonus.
func mission_bonus_star(index: int = 0) -> BonusStar:
	return _rows[index]["bonus_star"] if index < _rows.size() else null


func is_mission_locked(index: int) -> bool:
	return index < _rows.size() and _rows[index]["locked"]


func error_text() -> String:
	return _error.text


## The Start button of the mission at `index`, or null if there is none.
func start_button(index: int = 0) -> Button:
	return _rows[index]["button"] if index < _rows.size() else null


func quit_button() -> Button:
	return _quit


## The build's version in the corner, so a bug report can say which build it was.
func version_label() -> Label:
	return _version


## How the menu shows `version` (the project's application/config/version):
## "v1.0.0" for a stamped build, "Development build" for one made from a checkout.
static func version_text(version: String) -> String:
	return "Development build" if version.strip_edges().is_empty() else "v" + version.strip_edges()


# --- internals ------------------------------------------------------------------


func _row_for(scenario_id: String) -> Dictionary:
	for row: Dictionary in _rows:
		if scenario_id.is_empty() or row["id"] == scenario_id:
			return row
	return {}


func _focus_first_open_mission() -> void:
	# The next mission to play, which may be below the fold; with every mission
	# completed, the first one.
	var first: Button = null
	for row: Dictionary in _rows:
		if row["locked"]:
			continue
		if first == null or not row["completed"]:
			first = row["button"]
		if not row["completed"]:
			break
	(first if first != null else _settings_button).grab_focus.call_deferred()


## Gives the mission list its full height, or what the window leaves once the
## title, any error and the buttons (or the open settings) have theirs.
func _fit_missions() -> void:
	var others: float = _column.get_combined_minimum_size().y - _missions_scroll.get_combined_minimum_size().y
	var available: float = maxf(size.y - 2.0 * SCREEN_MARGIN - others, MISSIONS_MIN_HEIGHT)
	var wanted: float = _missions_box.get_combined_minimum_size().y
	_missions_scroll.custom_minimum_size.y = minf(wanted, available)
	_missions_margin.add_theme_constant_override("margin_right", SCROLL_BAR_GAP if wanted > available else 0)


func _show_error(heading: String, lines: Array[String]) -> void:
	_error.text = "\n".join([heading] + lines)
	_error.show()


func _build() -> void:
	var background := ColorRect.new()
	background.color = BACKGROUND
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var column := VBoxContainer.new()
	column.custom_minimum_size.x = WIDTH
	column.add_theme_constant_override("separation", 18)
	center.add_child(column)
	_column = column

	var title := _label(GAME_TITLE, TEXT, 40)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var tagline := _label("Cable it. Configure it. Defend it.", MUTED, 16)
	tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(tagline)

	_missions_box = VBoxContainer.new()
	_missions_box.add_theme_constant_override("separation", 10)
	_missions_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_missions_margin = MarginContainer.new()
	_missions_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_missions_margin.add_child(_missions_box)
	_missions_scroll = ScrollContainer.new()
	_missions_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_missions_scroll.add_child(_missions_margin)
	column.add_child(_missions_scroll)

	_error = _label("", ERROR, 14)
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.hide()
	column.add_child(_error)

	_buttons = VBoxContainer.new()
	_buttons.add_theme_constant_override("separation", 10)
	column.add_child(_buttons)
	# Settings and Credits share a row, which leaves more height for the missions.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_buttons.add_child(row)
	_settings_button = _button("Settings", open_settings, row)
	_credits_button = _button("Credits", open_credits, row)
	for button: Button in [_settings_button, _credits_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quit = _button("Quit", get_tree().quit)
	# A browser tab can't be quit from inside the page.
	_quit.visible = not OS.has_feature("web")

	_settings = VBoxContainer.new()
	_settings.add_theme_constant_override("separation", 18)
	_settings.hide()
	column.add_child(_settings)
	_settings.add_child(_label("Settings", TEXT, 22))
	_settings_panel = SettingsPanel.new()
	_settings.add_child(_settings_panel)
	_back = Button.new()
	_back.text = "Back"
	_back.custom_minimum_size = Vector2(120.0, 36.0)
	_back.size_flags_horizontal = Control.SIZE_SHRINK_END
	_back.pressed.connect(close_settings)
	_settings.add_child(_back)

	# The credits are long, so they take the missions' place while open.
	_credits = VBoxContainer.new()
	_credits.add_theme_constant_override("separation", 18)
	_credits.hide()
	column.add_child(_credits)
	_credits.add_child(_label("Credits", TEXT, 22))
	_credits_panel = CreditsPanel.new()
	_credits.add_child(_credits_panel)
	_credits_back = Button.new()
	_credits_back.text = "Back"
	_credits_back.custom_minimum_size = Vector2(120.0, 36.0)
	_credits_back.size_flags_horizontal = Control.SIZE_SHRINK_END
	_credits_back.pressed.connect(close_credits)
	_credits.add_child(_credits_back)

	_missions_box.minimum_size_changed.connect(_fit_missions)
	column.minimum_size_changed.connect(_fit_missions)
	resized.connect(_fit_missions)


func _add_row(mission: ScenarioSummary, index: int, locked: bool, completed: Array[String]) -> void:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL
	style.set_content_margin_all(16.0)
	style.set_corner_radius_all(4)
	panel.add_theme_stylebox_override("panel", style)
	_missions_box.add_child(panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	panel.add_child(row)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	text.add_child(_label("MISSION %d" % mission.sequence, MUTED, 12))
	var title: Label = _label(mission.title, MUTED if locked else TEXT, 20)
	text.add_child(title)

	var done: bool = completed.has(mission.id)
	var status_text: String = "Locked" if locked else ("Completed" if done else "Not started")
	var status: Label = _label(status_text, DONE if done else MUTED, 14)
	status.size_flags_horizontal = Control.SIZE_SHRINK_END
	# Status over the bonus line: the two are no taller than number and title.
	var state := VBoxContainer.new()
	state.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	state.add_theme_constant_override("separation", 2)
	state.add_child(status)
	row.add_child(state)
	var bonus_label: Label = null
	var bonus_star: BonusStar = null
	if mission.has_bonus:
		var earned: bool = Progress.is_bonus_earned(mission.id)
		var color: Color = BONUS if earned else MUTED
		var line := HBoxContainer.new()
		line.size_flags_horizontal = Control.SIZE_SHRINK_END
		line.add_theme_constant_override("separation", 5)
		bonus_star = BonusStar.new()
		bonus_star.earned = earned
		bonus_star.color = color
		line.add_child(bonus_star)
		bonus_label = _label(BONUS_EARNED if earned else BONUS_NOT_EARNED, color, 12)
		line.add_child(bonus_label)
		state.add_child(line)

	var button := Button.new()
	button.text = "Start"
	button.custom_minimum_size = Vector2(90.0, 36.0)
	button.disabled = locked
	button.pressed.connect(start_mission.bind(mission.id))
	# Not `follow_focus`: that shows only the button, and cuts the row's edge off.
	button.focus_entered.connect(_missions_scroll.ensure_control_visible.bind(panel))
	row.add_child(button)

	_rows.append({
		"id": mission.id, "title": mission.title, "locked": locked, "completed": done, "panel": panel,
		"title_label": title, "status_label": status, "button": button,
		"bonus_label": bonus_label, "bonus_star": bonus_star,
	})


func _button(text: String, on_press: Callable, parent: Container = null) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0.0, 40.0)
	button.pressed.connect(on_press)
	(parent if parent != null else _buttons).add_child(button)
	return button


func _label(text: String, color: Color, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", size)
	return label


## Bottom right, outside the centred column, so it never moves the mission rows.
func _add_version_label() -> void:
	_version = _label(version_text(str(ProjectSettings.get_setting(VERSION_SETTING, ""))), MUTED, 12)
	_version.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	_version.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_version.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_version)
