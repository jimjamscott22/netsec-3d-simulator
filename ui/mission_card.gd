class_name MissionCard
extends CanvasLayer
## Ticket-style briefing and debrief cards (SPEC §7.2, §8.3). The briefing
## reads `Sim.scenario_view()`; the debrief reads `Sim.debrief_view()`, which is
## null until the mission has ended. The card holds no state of its own beyond
## which one is showing.
##
## A mission that ended by failing gets the same card in a failed form
## (SPEC §7.2 step 6): which objective failed, the report's answers and the log
## lines that were the evidence, and two choices, Retry and Main menu. Esc does
## not dismiss it, so the player picks one.
##
## While a card is open it takes every key and click, so nothing behind it
## reacts. Enter, Esc or the button closes it and hands the mouse back to the
## player.

signal closed(kind: Kind)
## The failed card's Retry: the mission should reload from its start.
signal retry_requested
## The failed card's Main menu.
signal menu_requested

enum Kind { NONE, BRIEFING, DEBRIEF, FAILED }

const BRIEFING_LABEL: String = "NEW TICKET"
const DEBRIEF_LABEL: String = "TICKET RESOLVED"
const BRIEFING_BUTTON: String = "Start"
const DEBRIEF_BUTTON: String = "Continue"
const FAILED_LABEL: String = "TICKET FAILED"
const RETRY_BUTTON: String = "Retry"
const MENU_BUTTON: String = "Main menu"
const FAILED_NOTE: String = "You ran out of attempts, so this ticket cannot be resolved. Here is what the answers were and where the evidence was."
const REPORT_HEIGHT: float = 220.0
## The report block gives up height, down to this, so the whole card (and its
## Continue button) fits on a 1280x720 screen, the smallest the game supports.
const MIN_REPORT_HEIGHT: float = 100.0
const SCREEN_HEIGHT: float = 720.0
## Room kept free above and below the card.
const SCREEN_MARGIN: float = 8.0
## How the debrief names a vuln `kind`; an unknown kind is shown as it is.
const KIND_NAMES: Dictionary[String, String] = {
	"sqli": "SQL injection",
	"xss": "Cross-site scripting (XSS)",
}
const PATCH_FIXED: String = "fixed"
const PATCH_NOT_FIXED: String = "not fixed"
const PATCH_UNCHANGED: String = "  (you did not change this code)"
const CODE_FONTS: PackedStringArray = ["DejaVu Sans Mono", "Consolas", "Menlo", "Liberation Mono", "monospace"]
## Keys the GUI uses to move focus between buttons. The failed card, and any
## card with links, lets them through so a keyboard-only player can reach Main
## menu and the links.
const FOCUS_KEYS: Array[Key] = [KEY_TAB, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]
const WIDTH: float = 720.0
const PAPER: Color = Color(0.95, 0.93, 0.87)
const INK: Color = Color(0.12, 0.13, 0.15)
const MUTED_INK: Color = Color(0.40, 0.40, 0.42)
const STAMP: Color = Color(0.70, 0.18, 0.15)
const PASSED_INK: Color = Color(0.15, 0.45, 0.20)

var _kind: Kind = Kind.NONE

var _label: Label
var _heading: Label
var _results: Label
var _body: Label
var _report_scroll: ScrollContainer
var _panel: PanelContainer
var _report: Label
var _links: HFlowContainer
var _code_font: SystemFont
var _button: Button
var _secondary: Button


func _ready() -> void:
	layer = 20
	_build()
	hide()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	var key: InputEventKey = event as InputEventKey
	if key == null:
		return
	if not blocks_key(_kind, key.keycode, has_links()):
		return
	# Enter or Space on a focused link goes to the GUI, which opens the link;
	# _unhandled_input still keeps it from the world.
	if focused_link() != null and key.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		return
	# Keys never reach the world or HUD behind the card. Mark the event handled
	# before closing: closing can switch scenes, and this node then has no viewport.
	get_viewport().set_input_as_handled()
	if not key.pressed or key.echo:
		return
	if _kind == Kind.FAILED:
		# Esc cannot dismiss it: the player picks Retry or Main menu, with the
		# button that has focus (Retry to start with).
		if key.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			_choose(not _secondary.has_focus())
	elif key.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE]:
		close()


## A focus key the failed card passes to the GUI that nobody uses would still
## reach the world and HUD behind it, so whatever it leaves is swallowed here.
func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventKey:
		get_viewport().set_input_as_handled()


## True when the card swallows `keycode` while open in `kind`: every key, except
## that the failed card and a card with links let focus keys through to their
## buttons.
static func blocks_key(kind_: Kind, keycode: Key, with_links: bool = false) -> bool:
	return not ((kind_ == Kind.FAILED or with_links) and keycode in FOCUS_KEYS)


## True while the card shows `learn_more` links.
func has_links() -> bool:
	return _links.get_child_count() > 0


## The link button that has keyboard focus, or null.
func focused_link() -> LinkButton:
	var owner_: Control = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return owner_ as LinkButton if owner_ != null and _links.is_ancestor_of(owner_) else null


# --- public ---------------------------------------------------------------------


## Shows the loaded scenario's ticket. False (and nothing shown) before a
## scenario has loaded.
func show_briefing() -> bool:
	var view: ScenarioView = Sim.scenario_view()
	if view == null:
		return false
	_label.text = BRIEFING_LABEL
	_label.add_theme_color_override("font_color", MUTED_INK)
	_heading.text = view.title()
	_results.text = ""
	_results.hide()
	_body.text = view.briefing()
	_button.text = BRIEFING_BUTTON
	_set_report("")
	_set_links([])
	_secondary.hide()
	_open(Kind.BRIEFING)
	return true


## Shows how the mission ended: the resolved ticket, or the failed card when
## the mission was failed. False (and nothing shown) while it is still being played.
func show_debrief() -> bool:
	var view: DebriefView = Sim.debrief_view()
	if view == null:
		return false
	_heading.text = view.title()
	_results.text = results_lines(view.objectives())
	_results.visible = not view.objectives().is_empty()
	# Green ticks suit a resolved ticket; on a failed one they read as success.
	_results.add_theme_color_override("font_color", PASSED_INK if view.completed() else INK)
	var patches: Array[Dictionary] = view.patches()
	var blocks: PackedStringArray = []
	for block: String in [report_text(view.report_fields()), patch_text(patches)]:
		if not block.is_empty():
			blocks.append(block)
	_set_report("\n\n".join(blocks))
	# Code lines up only in a monospaced font.
	if patches.is_empty():
		_report.remove_theme_font_override("font")
	else:
		_report.add_theme_font_override("font", _code_font)
	_set_links(patches)
	if view.completed():
		_label.text = DEBRIEF_LABEL
		_label.add_theme_color_override("font_color", STAMP)
		_body.text = view.text()
		_button.text = DEBRIEF_BUTTON
		_secondary.hide()
		_open(Kind.DEBRIEF)
	else:
		_label.text = FAILED_LABEL
		_label.add_theme_color_override("font_color", STAMP)
		_body.text = failed_note(view.objectives())
		_button.text = RETRY_BUTTON
		_secondary.text = MENU_BUTTON
		_secondary.show()
		_open(Kind.FAILED)
	return true


## One line per objective: `[x]` passed, `[!]` failed for good, `[ ]` otherwise.
## A bonus objective's line starts with "Bonus: ", as on the HUD.
static func results_lines(objectives: Array[Dictionary]) -> String:
	var lines: PackedStringArray = []
	for o: Dictionary in objectives:
		var mark: String = "[x]" if o["passed"] else ("[!]" if o["failed"] else "[ ]")
		var bonus: String = MissionHud.BONUS if o.get("bonus", false) else ""
		lines.append("%s %s%s" % [mark, bonus, o["description"]])
	return "\n".join(lines)


## Says which objective ended the mission, then why the answers follow.
static func failed_note(objectives: Array[Dictionary]) -> String:
	for o: Dictionary in objectives:
		if o["failed"] and not o.get("bonus", false):
			return "Failed: %s\n%s" % [o["description"], FAILED_NOTE]
	return FAILED_NOTE


## The report block: per field its label, the right answer (and what the player
## filed), and the log lines that showed it. "" when there are no fields.
static func report_text(fields: Array[Dictionary]) -> String:
	var blocks: PackedStringArray = []
	for f: Dictionary in fields:
		var lines: PackedStringArray = [f["label"]]
		var filed: String = f["last_value"]
		if f["solved"]:
			lines.append("  Answer: %s  (solved)" % f["answer"])
		elif filed.is_empty():
			lines.append("  Answer: %s  (not filed)" % f["answer"])
		else:
			lines.append("  Answer: %s  (you filed: %s)" % [f["answer"], filed])
		for e: Dictionary in f["evidence"]:
			lines.append("  Evidence: %s %s line %d: %s" % [e["source"], e["file"], e["line"], e["text"]])
		blocks.append("\n".join(lines))
	return "\n\n".join(blocks)


## The M3 block: per vuln what it was, whether the saved code fixes it, why,
## and a diff of the starting code against the code as last saved. "" when the
## scenario has no vulns.
static func patch_text(patches: Array[Dictionary]) -> String:
	var blocks: PackedStringArray = []
	for p: Dictionary in patches:
		var kind_name: String = KIND_NAMES.get(p["kind"], p["kind"])
		var lines: PackedStringArray = [
			"%s in %s on %s: %s" % [kind_name, p["file"], p["device"], PATCH_FIXED if p["fixed"] else PATCH_NOT_FIXED]
		]
		if not (p["explain"] as String).is_empty():
			lines.append(p["explain"])
		lines.append("Your change:")
		var diff: Array = p["diff"]
		if diff.all(func(line: String) -> bool: return line.begins_with("  ")):
			lines.append(PATCH_UNCHANGED)
		for line: String in diff:
			lines.append("  " + line)
		blocks.append("\n".join(lines))
	return "\n\n".join(blocks)


## Every `learn_more` link of the patches, in order, without repeats:
## `{label, url}`.
static func patch_links(patches: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	for p: Dictionary in patches:
		for link: Dictionary in p["learn_more"]:
			if not seen.has(link["url"]):
				seen[link["url"]] = true
				out.append({"label": link["label"], "url": link["url"]})
	return out


func close() -> void:
	if _kind == Kind.NONE:
		return
	if _kind == Kind.FAILED:
		# Closing it any other way is the same as leaving for the menu.
		_choose(false)
		return
	var was: Kind = _kind
	_kind = Kind.NONE
	hide()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	closed.emit(was)


func kind() -> Kind:
	return _kind


func is_open() -> bool:
	return _kind != Kind.NONE


func label_text() -> String:
	return _label.text


func heading_text() -> String:
	return _heading.text


## The debrief's objective results, one line each; "" on a briefing.
func results_text() -> String:
	return _results.text


func body_text() -> String:
	return _body.text


## The answers and evidence block, "" when the card has none.
## The link buttons' `{label, url}`, in order, for tests.
func link_items() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for b: Node in _links.get_children():
		var link := b as LinkButton
		out.append({"label": link.text, "url": link.uri})
	return out


func report_block_text() -> String:
	return _report.text


## The second button's text, "" while it is not shown.
func secondary_button_text() -> String:
	return _secondary.text if _secondary.visible else ""


func button_text() -> String:
	return _button.text


# --- internals ------------------------------------------------------------------


## Shrinks the report block when the card would be taller than the screen.
## Measured once on opening, then again from `resized` once the link row has
## wrapped to its real width.
func _fit_report() -> void:
	_report_scroll.custom_minimum_size.y = REPORT_HEIGHT
	_shrink_report(_panel.get_combined_minimum_size().y)


func _on_panel_resized() -> void:
	_shrink_report(_panel.size.y)


func _shrink_report(card_height: float) -> void:
	if _report_scroll == null or not _report_scroll.visible:
		return
	var overflow: float = card_height - (SCREEN_HEIGHT - 2.0 * SCREEN_MARGIN)
	if overflow > 0.0:
		var height: float = _report_scroll.custom_minimum_size.y
		_report_scroll.custom_minimum_size.y = maxf(MIN_REPORT_HEIGHT, height - overflow)


func _set_report(text: String) -> void:
	_report.text = text
	_report_scroll.visible = not text.is_empty()


## One link button per `learn_more` link; a LinkButton opens its `uri` in the
## player's browser when pressed.
func _set_links(patches: Array[Dictionary]) -> void:
	for child: Node in _links.get_children():
		_links.remove_child(child)
		child.queue_free()
	for link: Dictionary in patch_links(patches):
		var button := LinkButton.new()
		button.text = link["label"]
		button.uri = link["url"]
		button.tooltip_text = link["url"]
		button.add_theme_color_override("font_color", STAMP)
		button.focus_mode = Control.FOCUS_ALL
		_links.add_child(button)
	_links.visible = _links.get_child_count() > 0


func _on_primary() -> void:
	if _kind == Kind.FAILED:
		_choose(true)
	else:
		close()


## Leaves the failed card for Retry or the main menu.
func _choose(retry: bool) -> void:
	if _kind != Kind.FAILED:
		return
	_kind = Kind.NONE
	hide()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if retry:
		retry_requested.emit()
	else:
		menu_requested.emit()


func _open(kind_: Kind) -> void:
	_kind = kind_
	_fit_report()
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_button.grab_focus.call_deferred()


func _build() -> void:
	# A full-screen shade that also swallows clicks meant for the world.
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.0, 0.6)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.add_child(center)

	var panel := PanelContainer.new()
	_panel = panel
	panel.custom_minimum_size.x = WIDTH
	panel.resized.connect(_on_panel_resized)
	var style := StyleBoxFlat.new()
	style.bg_color = PAPER
	style.set_content_margin_all(24.0)
	style.set_corner_radius_all(3)
	style.border_color = Color(0.80, 0.77, 0.70)
	style.set_border_width_all(1)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	style.shadow_size = 8
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	_label = _text_label(MUTED_INK, 13)
	box.add_child(_label)
	_heading = _text_label(INK, 24)
	box.add_child(_heading)
	box.add_child(HSeparator.new())
	_results = _text_label(PASSED_INK, 15)
	box.add_child(_results)
	_body = _text_label(INK, 15)
	box.add_child(_body)

	_report_scroll = ScrollContainer.new()
	_report_scroll.custom_minimum_size = Vector2(WIDTH - 48.0, REPORT_HEIGHT)
	_report_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(_report_scroll)
	_report = _text_label(INK, 13)
	_report.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_report_scroll.add_child(_report)
	_report_scroll.hide()

	_links = HFlowContainer.new()
	_links.add_theme_constant_override("h_separation", 16)
	box.add_child(_links)
	_links.hide()
	_code_font = SystemFont.new()
	_code_font.font_names = CODE_FONTS

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 10)
	box.add_child(buttons)
	_button = Button.new()
	_button.custom_minimum_size = Vector2(120.0, 36.0)
	_button.pressed.connect(_on_primary)
	buttons.add_child(_button)
	_secondary = Button.new()
	_secondary.custom_minimum_size = Vector2(120.0, 36.0)
	_secondary.pressed.connect(_choose.bind(false))
	buttons.add_child(_secondary)
	_secondary.hide()


func _text_label(color: Color, size: int) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = WIDTH - 48.0
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", size)
	return label
