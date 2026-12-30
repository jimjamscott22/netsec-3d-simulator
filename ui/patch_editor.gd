class_name PatchEditor
extends CanvasLayer
## The server code editor (SPEC §8.3, task 3.7), opened by `edit <file>` in a
## server terminal. A `CodeEdit` with line numbers and basic PHP colours shows the
## whole file; only the vuln's patch region can change. Lines outside it are
## shaded, and an edit that touches them is undone at once. Ctrl+S saves the
## region through `Sim.write_patch`; when the saved code is not an accepted fix
## the vuln's hint shows. Esc closes, and asks once more first when there are
## unsaved changes.
##
## It owns no network truth: the text comes from `Sim.read_file`, the region and
## hint from `Sim.patch_views`, and whether a save is a fix from
## `Sim.vuln_patched`. A file with no patch region opens read-only.

signal opened(device_id: String, path: String)
signal closed
## A save went through; `accepted` is whether the region now holds a fix.
signal saved(vuln_id: String, accepted: bool)

const FONT_NAMES: PackedStringArray = ["Consolas", "DejaVu Sans Mono", "Liberation Mono", "Menlo", "monospace"]
const FONT_SIZE: int = 16
const BACKGROUND: Color = Color(0.05, 0.06, 0.08, 0.98)
const TEXT_COLOR: Color = Color(0.86, 0.88, 0.90)
const DIM_COLOR: Color = Color(0.55, 0.60, 0.66)
const LOCKED_LINE: Color = Color(0.0, 0.0, 0.0, 0.35)
const REGION_LINE: Color = Color(0.20, 0.32, 0.18, 0.35)
const OK_COLOR: Color = Color(0.55, 0.85, 0.55)
const WARN_COLOR: Color = Color(0.95, 0.75, 0.35)
const KEYWORD_COLOR: Color = Color(0.78, 0.55, 0.95)
const STRING_COLOR: Color = Color(0.80, 0.85, 0.50)
const COMMENT_COLOR: Color = Color(0.45, 0.52, 0.48)
const NUMBER_COLOR: Color = Color(0.95, 0.65, 0.45)
const FUNCTION_COLOR: Color = Color(0.50, 0.75, 0.95)
const SYMBOL_COLOR: Color = Color(0.70, 0.75, 0.80)
const PHP_KEYWORDS: PackedStringArray = [
	"function", "return", "echo", "if", "else", "elseif", "foreach", "for", "while", "as",
	"new", "null", "true", "false", "array", "isset", "empty", "php", "class", "public",
	"private", "static", "require", "include",
]
const FOOTER: String = "Edit the highlighted lines · Ctrl+S save · Esc close"
const MSG_LOCKED: String = "Only the highlighted lines can be changed."
const MSG_READ_ONLY: String = "This file has no patch region: read only."
const MSG_ACCEPTED: String = "Saved. The fix is accepted."
const MSG_REJECTED: String = "Saved, but this isn't a fix yet. Hint: %s"
const MSG_UNSAVED: String = "Unsaved changes. Ctrl+S to save, or Esc again to close without saving."

var _device_id: String = ""
var _path: String = ""
var _vuln_id: String = ""
var _hint: String = ""
## The read-only lines before and after the region, as last loaded.
var _prefix: PackedStringArray = []
var _suffix: PackedStringArray = []
## The region text as last saved (or loaded), for the unsaved-changes guard.
var _saved_region: String = ""
## The last text whose locked lines were intact, and its caret, to undo to.
var _good_text: String = ""
var _good_caret: Vector2i = Vector2i.ZERO
var _close_armed: bool = false

var _theme: Theme
var _title: Label
var _code: CodeEdit
var _status: Label


func _ready() -> void:
	layer = 11
	_build()
	hide()
	Sim.scenario_loaded.connect(_on_scenario_loaded)
	Progress.settings_changed.connect(_apply_text_size)
	_apply_text_size()


## Esc and Ctrl+S are caught before the GUI so they work wherever the focus is.
func _input(event: InputEvent) -> void:
	if not visible:
		return
	var key: InputEventKey = event as InputEventKey
	if key != null and handle_key(key):
		get_viewport().set_input_as_handled()


# --- public ---------------------------------------------------------------------


## Opens `path` of server `device_id`. Returns false (and stays closed) when the
## file does not exist.
func open(device_id: String, path: String) -> bool:
	var text: Variant = Sim.read_file(device_id, path)
	if text == null:
		return false
	_device_id = device_id
	_path = path
	_load(text)
	_saved_region = region_text()
	_close_armed = false
	_title.text = "%s  ·  %s" % [device_id, path]
	_set_status(MSG_READ_ONLY if _vuln_id.is_empty() else "", DIM_COLOR)
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_code.grab_focus()
	if not _vuln_id.is_empty():
		_code.set_caret_line(_prefix.size())
		_code.set_caret_column(_code.get_line(_prefix.size()).length())
	opened.emit(device_id, path)
	return true


## Closes at once, dropping unsaved changes. The terminal it was opened from
## takes the screen back, so the mouse mode is left as it is.
func close() -> void:
	if not visible:
		return
	hide()
	_close_armed = false
	_device_id = ""
	_path = ""
	closed.emit()


## Esc: closes, unless there are unsaved changes and this is the first Esc since
## the last edit, which only warns.
func request_close() -> void:
	if is_dirty() and not _close_armed:
		_close_armed = true
		_set_status(MSG_UNSAVED, WARN_COLOR)
		return
	close()


func is_open() -> bool:
	return visible


func device_id() -> String:
	return _device_id


func path() -> String:
	return _path


## The vuln whose region is editable, or "" for a read-only file.
func vuln_id() -> String:
	return _vuln_id


func is_read_only() -> bool:
	return _vuln_id.is_empty()


## The CodeEdit itself, so tests can type into it as the player does.
func code_edit() -> CodeEdit:
	return _code


func text() -> String:
	return _code.text


## The editable lines as they stand now, joined by newlines.
func region_text() -> String:
	var region: Variant = region_of(_code.text.split("\n"), _prefix, _suffix)
	return region if region != null else ""


## True when the region differs from what was last saved.
func is_dirty() -> bool:
	return not is_read_only() and region_text() != _saved_region


func status_text() -> String:
	return _status.text


## 0-based line numbers of the editable lines.
func region_lines() -> Array[int]:
	var out: Array[int] = []
	if is_read_only():
		return out
	for line in range(_prefix.size(), _code.get_line_count() - _suffix.size()):
		out.append(line)
	return out


## Saves the region (Ctrl+S). Returns false for a read-only file. Shows whether
## the save is an accepted fix, with the hint when it isn't.
func save() -> bool:
	if is_read_only() or not visible:
		return false
	enforce_locks()
	if not Sim.write_patch(_device_id, _vuln_id, region_text()):
		return false
	var accepted: bool = Sim.vuln_patched(_device_id, _vuln_id)
	var caret := Vector2i(_code.get_caret_line(), _code.get_caret_column())
	var text_now: Variant = Sim.read_file(_device_id, _path)
	if text_now != null:
		_load(text_now)
		_code.set_caret_line(mini(caret.x, _code.get_line_count() - 1))
		_code.set_caret_column(caret.y)
	_saved_region = region_text()
	_close_armed = false
	if accepted:
		_set_status(MSG_ACCEPTED, OK_COLOR)
	else:
		_set_status(MSG_REJECTED % _hint, WARN_COLOR)
	saved.emit(_vuln_id, accepted)
	return true


## Undoes any edit that changed a line outside the region (or merged the region
## into one), and re-shades the lines. Runs on every text change.
func enforce_locks() -> void:
	if is_read_only():
		return
	if region_of(_code.text.split("\n"), _prefix, _suffix) == null:
		_code.text = _good_text
		_code.set_caret_line(_good_caret.x)
		_code.set_caret_column(_good_caret.y)
		_set_status(MSG_LOCKED, WARN_COLOR)
	else:
		_remember_good()
		_close_armed = false
	_shade()


## Handles a key the way the window does, for tests too. True when it was used.
func handle_key(key: InputEventKey) -> bool:
	if not key.pressed:
		return false
	if key.keycode == KEY_ESCAPE:
		request_close()
		return true
	if key.keycode == KEY_S and (key.ctrl_pressed or key.meta_pressed):
		save()
		return true
	return false


## The region between the locked `prefix` and `suffix` lines of `lines`, or null
## when a locked line changed or the region lost its last line (it always keeps
## at least one, possibly empty, line).
static func region_of(lines: PackedStringArray, prefix: PackedStringArray, suffix: PackedStringArray) -> Variant:
	if lines.size() < prefix.size() + suffix.size() + 1:
		return null
	for i in prefix.size():
		if lines[i] != prefix[i]:
			return null
	var tail: int = lines.size() - suffix.size()
	for i in suffix.size():
		if lines[tail + i] != suffix[i]:
			return null
	return "\n".join(lines.slice(prefix.size(), tail))


# --- internals ------------------------------------------------------------------


## Shows `text` and works out the locked lines from the file's patch view.
func _load(text: String) -> void:
	var lines: PackedStringArray = text.split("\n")
	var views: Array[PatchView] = Sim.patch_views(_device_id, _path)
	_prefix = PackedStringArray()
	_suffix = PackedStringArray()
	_vuln_id = ""
	_hint = ""
	if not views.is_empty():
		var view: PatchView = views[0]
		_vuln_id = view.vuln_id()
		_hint = view.hint()
		_prefix = lines.slice(0, view.first_line() - 1)
		_suffix = lines.slice(view.last_line())
	_code.text = text
	_code.editable = not _vuln_id.is_empty()
	_code.clear_undo_history()
	_remember_good()
	_shade()


func _remember_good() -> void:
	_good_text = _code.text
	_good_caret = Vector2i(_code.get_caret_line(), _code.get_caret_column())


func _shade() -> void:
	var count: int = _code.get_line_count()
	var first: int = _prefix.size()
	var last: int = count - _suffix.size() - 1
	for line in count:
		if is_read_only() or line < first or line > last:
			_code.set_line_background_color(line, LOCKED_LINE)
		else:
			_code.set_line_background_color(line, REGION_LINE)


func _set_status(text: String, color: Color) -> void:
	_status.text = text if not text.is_empty() else FOOTER
	_status.add_theme_color_override("font_color", color if not text.is_empty() else DIM_COLOR)


func _apply_text_size() -> void:
	_theme.default_font_size = Progress.console_font_size(FONT_SIZE)


func _on_scenario_loaded(_scenario_id: String) -> void:
	close()


func _build() -> void:
	var font := SystemFont.new()
	font.font_names = FONT_NAMES
	var theme := Theme.new()
	theme.default_font = font
	_theme = theme
	theme.set_color("font_color", "Label", TEXT_COLOR)

	var root := Panel.new()
	root.name = "Root"
	root.theme = theme
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := StyleBoxFlat.new()
	bg.bg_color = BACKGROUND
	root.add_theme_stylebox_override("panel", bg)
	add_child(root)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	root.add_child(margin)

	var column := VBoxContainer.new()
	margin.add_child(column)

	_title = Label.new()
	_title.name = "Title"
	_title.add_theme_color_override("font_color", DIM_COLOR)
	column.add_child(_title)
	column.add_child(HSeparator.new())

	_code = CodeEdit.new()
	_code.name = "Code"
	_code.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_code.gutters_draw_line_numbers = true
	_code.gutters_zero_pad_line_numbers = false
	_code.indent_automatic = true
	_code.indent_size = 2
	_code.indent_use_spaces = true
	_code.auto_brace_completion_enabled = false
	_code.syntax_highlighter = _php_highlighter()
	_code.add_theme_color_override("font_color", TEXT_COLOR)
	_code.text_changed.connect(enforce_locks)
	column.add_child(_code)

	column.add_child(HSeparator.new())
	_status = Label.new()
	_status.name = "Status"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status)
	_set_status("", DIM_COLOR)


static func _php_highlighter() -> CodeHighlighter:
	var h := CodeHighlighter.new()
	h.number_color = NUMBER_COLOR
	h.symbol_color = SYMBOL_COLOR
	h.function_color = FUNCTION_COLOR
	h.member_variable_color = TEXT_COLOR
	for word in PHP_KEYWORDS:
		h.add_keyword_color(word, KEYWORD_COLOR)
	h.add_color_region("\"", "\"", STRING_COLOR)
	h.add_color_region("'", "'", STRING_COLOR)
	h.add_color_region("//", "", COMMENT_COLOR, true)
	h.add_color_region("#", "", COMMENT_COLOR, true)
	h.add_color_region("/*", "*/", COMMENT_COLOR)
	return h
