extends Node
## The `Progress` autoload (SPEC §8.5): completed mission ids, the missions whose
## bonus was earned, and player settings, saved to `user://progress.json`. It does file IO, so it lives in
## `game/`, never in `sim/`.
##
## It starts in memory only and touches no file until `open()` is called. The
## main menu opens the real save on startup, so a test or a scene run on its own
## never overwrites the player's save. Tests open a temp path instead and
## `close()` it afterwards.
##
## No `class_name`: the global name `Progress` comes from the autoload entry, as
## with `Sim`. Tests instantiate it through `preload("res://game/progress.gd")`.

## Any setting changed, whether by the player or by `open()` reading a save.
signal settings_changed

const DEFAULT_PATH: String = "user://progress.json"
const FORMAT_VERSION: int = 1

## Look sensitivity is a multiplier on the player's base mouse speed.
const LOOK_SENSITIVITY_DEFAULT: float = 1.0
const LOOK_SENSITIVITY_MIN: float = 0.25
const LOOK_SENSITIVITY_MAX: float = 3.0
## Master volume, linear 0 (muted) to 1 (full).
const VOLUME_DEFAULT: float = 0.8
## Text size on the screens the player reads most: the terminal, the log viewer
## and the code editor. `TEXT_SCALES` is indexed by it.
enum TextSize { NORMAL, LARGE, EXTRA_LARGE }
const TEXT_SCALES: Array[float] = [1.0, 1.25, 1.5]

var _path: String = ""
var _completed: Array[String] = []
## Missions finished with every bonus objective met, on some attempt.
var _bonus_earned: Array[String] = []
var _look_sensitivity: float = LOOK_SENSITIVITY_DEFAULT
var _fullscreen: bool = false
var _volume: float = VOLUME_DEFAULT
var _console_text_size: TextSize = TextSize.NORMAL
var _invert_look: bool = false
## Only the actions moved off their project default: action -> physical keycode.
var _keys: Dictionary[StringName, Key] = {}


func _ready() -> void:
	Sim.mission_completed.connect(_on_mission_completed)


## Reads the save at `path` (a missing or unreadable file means a fresh start),
## applies its settings, and saves every later change there.
func open(path: String = DEFAULT_PATH) -> void:
	_path = path
	_reset()
	_read()
	apply_settings()
	settings_changed.emit()


## Back to memory only, with defaults. Nothing is written.
func close() -> void:
	_path = ""
	_reset()
	KeyBindings.apply(_keys)
	settings_changed.emit()


func is_open() -> bool:
	return not _path.is_empty()


func path() -> String:
	return _path


# --- missions -------------------------------------------------------------------


func is_completed(scenario_id: String) -> bool:
	return scenario_id in _completed


func completed_ids() -> Array[String]:
	return _completed.duplicate()


func mark_completed(scenario_id: String) -> void:
	if scenario_id.is_empty() or is_completed(scenario_id):
		return
	_completed.append(scenario_id)
	_save()


func is_bonus_earned(scenario_id: String) -> bool:
	return scenario_id in _bonus_earned


## There is no way to take a bonus back: a later attempt without it keeps it.
func mark_bonus_earned(scenario_id: String) -> void:
	if scenario_id.is_empty() or is_bonus_earned(scenario_id):
		return
	_bonus_earned.append(scenario_id)
	_save()


# --- settings -------------------------------------------------------------------


func look_sensitivity() -> float:
	return _look_sensitivity


func set_look_sensitivity(value: float) -> void:
	value = clampf(value, LOOK_SENSITIVITY_MIN, LOOK_SENSITIVITY_MAX)
	if is_equal_approx(value, _look_sensitivity):
		return
	_look_sensitivity = value
	_changed()


func fullscreen() -> bool:
	return _fullscreen


func set_fullscreen(value: bool) -> void:
	if value == _fullscreen:
		return
	_fullscreen = value
	_changed()


func volume() -> float:
	return _volume


func set_volume(value: float) -> void:
	value = clampf(value, 0.0, 1.0)
	if is_equal_approx(value, _volume):
		return
	_volume = value
	_changed()


func console_text_size() -> TextSize:
	return _console_text_size


func set_console_text_size(value: TextSize) -> void:
	value = clampi(value, TextSize.NORMAL, TextSize.EXTRA_LARGE) as TextSize
	if value == _console_text_size:
		return
	_console_text_size = value
	_changed()


## `base` font size scaled by the console text size.
func console_font_size(base: int) -> int:
	return roundi(base * TEXT_SCALES[_console_text_size])


func invert_look() -> bool:
	return _invert_look


func set_invert_look(value: bool) -> void:
	if value == _invert_look:
		return
	_invert_look = value
	_changed()


## The physical keycode bound to `action`, one of `KeyBindings.ACTIONS`.
func key_for(action: StringName) -> Key:
	return _keys.get(action, KeyBindings.default_key(action))


## Binds `code` to `action`. An action already on that key takes the old one, so
## no two ever share. Esc and unknown actions are refused.
func bind_key(action: StringName, code: Key) -> void:
	if not action in KeyBindings.ACTIONS or not KeyBindings.is_bindable(code) or code == key_for(action):
		return
	_assign_key(action, code)
	_changed()


func reset_keys() -> void:
	if _keys.is_empty():
		return
	_keys.clear()
	_changed()


## Pushes the window, audio and key settings to the engine. Look sensitivity and
## invert look are read by `game/main.gd`, which hands them to the player.
func apply_settings() -> void:
	KeyBindings.apply(_keys)
	var master: int = AudioServer.get_bus_index("Master")
	AudioServer.set_bus_mute(master, _volume <= 0.0)
	AudioServer.set_bus_volume_db(master, linear_to_db(maxf(_volume, 0.0001)))
	# The headless test driver has no window to resize.
	if DisplayServer.get_name() == "headless":
		return
	var mode: DisplayServer.WindowMode = DisplayServer.window_get_mode()
	var is_full: bool = mode in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	if is_full != _fullscreen:
		DisplayServer.window_set_mode(
			DisplayServer.WINDOW_MODE_FULLSCREEN if _fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		)


# --- internals ------------------------------------------------------------------


## The debrief is what the player is told they did, taken as the mission ended,
## so a bonus counts only if it passed by then. A mission with several bonus
## objectives needs all of them.
func _on_mission_completed(scenario_id: String) -> void:
	mark_completed(scenario_id)
	var bonus: Array = Sim.debrief_view().objectives().filter(
		func(o: Dictionary) -> bool: return o["bonus"]
	)
	if not bonus.is_empty() and bonus.all(func(o: Dictionary) -> bool: return o["passed"]):
		mark_bonus_earned(scenario_id)


func _changed() -> void:
	apply_settings()
	_save()
	settings_changed.emit()


func _assign_key(action: StringName, code: Key) -> void:
	var old: Key = key_for(action)
	for other: StringName in KeyBindings.ACTIONS:
		if other != action and key_for(other) == code:
			_store_key(other, old)
	_store_key(action, code)


func _store_key(action: StringName, code: Key) -> void:
	if code == KeyBindings.default_key(action):
		_keys.erase(action)
	else:
		_keys[action] = code


func _reset() -> void:
	_completed = []
	_bonus_earned = []
	_look_sensitivity = LOOK_SENSITIVITY_DEFAULT
	_fullscreen = false
	_volume = VOLUME_DEFAULT
	_console_text_size = TextSize.NORMAL
	_invert_look = false
	_keys = {}


## Takes each value that is present and well-typed, and ignores the rest, so a
## hand-edited or older save never stops the game from starting.
func _read() -> void:
	if not FileAccess.file_exists(_path):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(_path))
	if not data is Dictionary:
		push_warning("%s: not a progress file, starting fresh" % _path)
		return
	_read_ids(data.get("completed"), _completed)
	# Saves from before bonus stars have no "bonus" key.
	_read_ids(data.get("bonus"), _bonus_earned)
	var settings: Variant = data.get("settings")
	if not settings is Dictionary:
		return
	var look: Variant = settings.get("look_sensitivity")
	if look is float or look is int:
		_look_sensitivity = clampf(float(look), LOOK_SENSITIVITY_MIN, LOOK_SENSITIVITY_MAX)
	var full: Variant = settings.get("fullscreen")
	if full is bool:
		_fullscreen = full
	var vol: Variant = settings.get("volume")
	if vol is float or vol is int:
		_volume = clampf(float(vol), 0.0, 1.0)
	var text_size: Variant = settings.get("console_text_size")
	if text_size is float or text_size is int:
		_console_text_size = clampi(int(text_size), TextSize.NORMAL, TextSize.EXTRA_LARGE) as TextSize
	var invert: Variant = settings.get("invert_look")
	if invert is bool:
		_invert_look = invert
	var keys: Variant = settings.get("keys")
	if keys is Dictionary:
		for action: StringName in KeyBindings.ACTIONS:
			var code: Variant = keys.get(String(action))
			if (code is float or code is int) and KeyBindings.is_bindable(int(code) as Key):
				_assign_key(action, int(code) as Key)


## Appends the mission ids in `value` to `into`, skipping anything else.
static func _read_ids(value: Variant, into: Array[String]) -> void:
	if not value is Array:
		return
	for id: Variant in value:
		if id is String and not id.is_empty() and not id in into:
			into.append(id)


func _save() -> void:
	if not is_open():
		return
	var data: Dictionary = {
		"version": FORMAT_VERSION,
		"completed": _completed,
		"bonus": _bonus_earned,
		"settings": {
			"look_sensitivity": _look_sensitivity,
			"fullscreen": _fullscreen,
			"volume": _volume,
			"console_text_size": _console_text_size,
			"invert_look": _invert_look,
			"keys": _keys,
		},
	}
	var file: FileAccess = FileAccess.open(_path, FileAccess.WRITE)
	if file == null:
		push_error("%s: could not save progress (%s)" % [_path, error_string(FileAccess.get_open_error())])
		return
	file.store_string(JSON.stringify(data, "\t") + "\n")
