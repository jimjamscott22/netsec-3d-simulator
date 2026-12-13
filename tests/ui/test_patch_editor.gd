class_name TestPatchEditor
extends GdUnitTestSuite
## The code editor (task 3.7): loading a file through Sim, locked lines outside
## the patch region, saving through Sim.write_patch with the hint on a rejected
## fix, and the unsaved-changes guard on close.

const EDITOR_SCENE: PackedScene = preload("res://ui/patch_editor.tscn")
const FIXTURE: String = "res://tests/scenario/fixtures/valid_m3.json"
const SCENARIO: String = "m3_patch_editor_test"
const TEMP_DIR: String = "user://patch_editor_test_scenarios"
const LOGIN: String = "/var/www/login.php"
const SEARCH: String = "/var/www/search.php"
## login.php is 7 lines plus the final newline; the region is lines 4-5.
const LOGIN_PREFIX: PackedStringArray = ["<?php", "function check_login($db) {", "  $user = $_POST['user'];"]
const LOGIN_SUFFIX: PackedStringArray = ["  return $res->fetch();", "}", ""]
const FIX: String = "  $res = $db->prepare(\"SELECT * FROM users WHERE name = ?\");\n  $res->execute([$user]);"
const HINT: String = "Use a prepared statement with a ? placeholder, then pass $user to execute()."


func before_test() -> void:
	var data: Dictionary = ScenarioRunner.read(FIXTURE)
	data["id"] = SCENARIO
	DirAccess.make_dir_recursive_absolute(TEMP_DIR)
	var file := FileAccess.open("%s/%s.json" % [TEMP_DIR, SCENARIO], FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	Sim.scenario_dir = TEMP_DIR
	assert_bool(Sim.load_scenario_id(SCENARIO).ok).is_true()


func after_test() -> void:
	Sim.scenario_dir = Sim.SCENARIO_DIR
	Sim.load_scenario_id("m1_vlan_ping")
	for name: String in DirAccess.get_files_at(TEMP_DIR):
		DirAccess.remove_absolute("%s/%s" % [TEMP_DIR, name])


func _editor() -> PatchEditor:
	var e: PatchEditor = auto_free(EDITOR_SCENE.instantiate()) as PatchEditor
	add_child(e)
	return e


func _opened(path: String = LOGIN) -> PatchEditor:
	var e: PatchEditor = _editor()
	assert_bool(e.open("WEB1", path)).is_true()
	return e


func _key(code: Key, ctrl: bool = false) -> InputEventKey:
	var k := InputEventKey.new()
	k.pressed = true
	k.keycode = code
	k.ctrl_pressed = ctrl
	return k


## Types `text` at line `line`, column `column`, as the player would.
func _type(e: PatchEditor, line: int, column: int, text: String) -> void:
	var code: CodeEdit = e.code_edit()
	code.set_caret_line(line)
	code.set_caret_column(column)
	code.insert_text_at_caret(text)
	e.enforce_locks()


## Replaces the whole region with `region`, keeping the locked lines.
func _set_region(e: PatchEditor, region: String) -> void:
	e.code_edit().text = "\n".join(LOGIN_PREFIX) + "\n" + region + "\n" + "\n".join(LOGIN_SUFFIX)
	e.enforce_locks()


# --- opening ---------------------------------------------------------------------


func test_starts_hidden() -> void:
	var e: PatchEditor = _editor()
	assert_bool(e.visible).is_false()
	assert_bool(e.is_open()).is_false()


func test_open_shows_the_whole_file_with_the_region_editable() -> void:
	var e: PatchEditor = _editor()
	var seen: Array = []
	e.opened.connect(func(id: String, p: String) -> void: seen.append([id, p]))
	assert_bool(e.open("WEB1", LOGIN)).is_true()
	assert_bool(e.is_open()).is_true()
	assert_str(e.text()).is_equal(Sim.read_file("WEB1", LOGIN))
	assert_str(e.vuln_id()).is_equal("sqli_login")
	assert_bool(e.is_read_only()).is_false()
	assert_bool(e.code_edit().editable).is_true()
	assert_array(e.region_lines()).is_equal([3, 4])
	assert_str(e.region_text()).is_equal(
		"  $q = \"SELECT * FROM users WHERE name = '\" . $user . \"'\";\n  $res = $db->query($q);"
	)
	assert_bool(e.is_dirty()).is_false()
	assert_bool(e.code_edit().gutters_draw_line_numbers).is_true()
	assert_bool(e.code_edit().syntax_highlighter is CodeHighlighter).is_true()
	assert_str((e.find_child("Title", true, false) as Label).text).is_equal("WEB1  ·  " + LOGIN)
	assert_str(e.status_text()).is_equal(PatchEditor.FOOTER)
	assert_array(seen).is_equal([["WEB1", LOGIN]])


func test_enter_keeps_the_two_space_indent_in_the_patch_region() -> void:
	var e: PatchEditor = _opened()
	var code: CodeEdit = e.code_edit()
	var line: int = code.get_caret_line()
	code.get_viewport().push_input(_key(KEY_ENTER))
	assert_int(code.get_caret_line()).is_equal(line + 1)
	assert_str(code.get_line(line + 1)).is_equal("  ")


func test_locked_lines_are_shaded_and_the_region_is_not() -> void:
	var e: PatchEditor = _opened()
	var code: CodeEdit = e.code_edit()
	for line in code.get_line_count():
		var want: Color = PatchEditor.REGION_LINE if line in [3, 4] else PatchEditor.LOCKED_LINE
		assert_that(code.get_line_background_color(line)).override_failure_message("line %d" % line).is_equal(want)


func test_an_unknown_file_stays_closed() -> void:
	var e: PatchEditor = _editor()
	assert_bool(e.open("WEB1", "/var/www/nope.php")).is_false()
	assert_bool(e.open("NOPE", LOGIN)).is_false()
	assert_bool(e.is_open()).is_false()


func test_a_file_without_a_region_is_read_only() -> void:
	(Sim._net as NetworkSim).add_source_file("WEB1", "/var/www/index.php", "<?php\necho 'hi';\n")
	var e: PatchEditor = _opened("/var/www/index.php")
	assert_bool(e.is_read_only()).is_true()
	assert_bool(e.code_edit().editable).is_false()
	assert_str(e.status_text()).is_equal(PatchEditor.MSG_READ_ONLY)
	assert_bool(e.save()).is_false()
	assert_bool(e.is_dirty()).is_false()


# --- locked lines ----------------------------------------------------------------


func test_typing_in_the_region_is_kept() -> void:
	var e: PatchEditor = _opened()
	_type(e, 4, 0, "// note\n")
	assert_array(e.region_lines()).is_equal([3, 4, 5])
	assert_str(e.region_text()).ends_with("// note\n  $res = $db->query($q);")
	assert_bool(e.is_dirty()).is_true()


func test_an_edit_to_a_locked_line_is_undone() -> void:
	var e: PatchEditor = _opened()
	var before: String = e.text()
	for spot: Array in [[0, 0], [2, 5], [5, 3], [6, 1]]:
		_type(e, spot[0], spot[1], "x")
		assert_str(e.text()).override_failure_message(str(spot)).is_equal(before)
		assert_str(e.status_text()).is_equal(PatchEditor.MSG_LOCKED)
	assert_bool(e.is_dirty()).is_false()


func test_joining_the_region_onto_a_locked_line_is_undone() -> void:
	var e: PatchEditor = _opened()
	var before: String = e.text()
	var code: CodeEdit = e.code_edit()
	# Backspace at the start of the region's first line joins it to line 3.
	code.set_caret_line(3)
	code.set_caret_column(0)
	code.backspace()
	e.enforce_locks()
	assert_str(e.text()).is_equal(before)


func test_a_new_line_after_the_last_locked_prefix_line_joins_the_region() -> void:
	var e: PatchEditor = _opened()
	_type(e, 2, LOGIN_PREFIX[2].length(), "\n  // checked")
	assert_array(e.region_lines()).is_equal([3, 4, 5])
	assert_str(e.region_text()).starts_with("  // checked\n")


func test_emptying_the_region_leaves_one_empty_line() -> void:
	var e: PatchEditor = _opened()
	_set_region(e, "")
	assert_array(e.region_lines()).is_equal([3])
	assert_str(e.region_text()).is_empty()


func test_region_of() -> void:
	var prefix: PackedStringArray = ["a"]
	var suffix: PackedStringArray = ["z"]
	assert_str(PatchEditor.region_of(["a", "b", "c", "z"], prefix, suffix)).is_equal("b\nc")
	assert_str(PatchEditor.region_of(["a", "", "z"], prefix, suffix)).is_equal("")
	assert_that(PatchEditor.region_of(["a", "z"], prefix, suffix)).is_null()
	assert_that(PatchEditor.region_of(["A", "b", "z"], prefix, suffix)).is_null()
	assert_that(PatchEditor.region_of(["a", "b", "Z"], prefix, suffix)).is_null()


# --- saving ----------------------------------------------------------------------


func test_saving_an_accepted_fix() -> void:
	var e: PatchEditor = _opened()
	var saves: Array = []
	e.saved.connect(func(v: String, ok: bool) -> void: saves.append([v, ok]))
	_set_region(e, FIX)
	assert_bool(e.is_dirty()).is_true()
	assert_bool(e.handle_key(_key(KEY_S, true))).is_true()
	assert_array(saves).is_equal([["sqli_login", true]])
	assert_str(e.status_text()).is_equal(PatchEditor.MSG_ACCEPTED)
	assert_bool(Sim.vuln_patched("WEB1", "sqli_login")).is_true()
	assert_str(Sim.read_file("WEB1", LOGIN)).contains("$db->prepare(")
	assert_bool(e.is_dirty()).is_false()
	assert_array(e.region_lines()).is_equal([3, 4])


func test_saving_code_that_is_not_a_fix_shows_the_hint() -> void:
	var e: PatchEditor = _opened()
	var saves: Array = []
	e.saved.connect(func(v: String, ok: bool) -> void: saves.append([v, ok]))
	_set_region(e, "  $res = $db->query(\"SELECT * FROM users WHERE name = '$user'\");")
	assert_bool(e.save()).is_true()
	assert_array(saves).is_equal([["sqli_login", false]])
	assert_str(e.status_text()).is_equal(PatchEditor.MSG_REJECTED % HINT)
	assert_bool(Sim.vuln_patched("WEB1", "sqli_login")).is_false()
	# The save still went through; the region is now one line.
	assert_array(e.region_lines()).is_equal([3])
	assert_bool(e.is_dirty()).is_false()


func test_locks_follow_the_saved_region() -> void:
	var e: PatchEditor = _opened()
	_set_region(e, "  a\n  b\n  c\n  d")
	e.save()
	assert_array(e.region_lines()).is_equal([3, 4, 5, 6])
	var before: String = e.text()
	_type(e, 7, 0, "x")
	assert_str(e.text()).is_equal(before)
	_type(e, 6, 0, "x")
	assert_str(e.region_text()).ends_with("x  d")


# --- closing ---------------------------------------------------------------------


func test_esc_closes_a_clean_editor_at_once() -> void:
	var e: PatchEditor = _opened()
	var closed: Array[bool] = []
	e.closed.connect(func() -> void: closed.append(true))
	assert_bool(e.handle_key(_key(KEY_ESCAPE))).is_true()
	assert_bool(e.is_open()).is_false()
	assert_array(closed).has_size(1)


func test_esc_with_unsaved_changes_warns_once_then_discards() -> void:
	var e: PatchEditor = _opened()
	var before: String = Sim.read_file("WEB1", LOGIN)
	_set_region(e, FIX)
	e.handle_key(_key(KEY_ESCAPE))
	assert_bool(e.is_open()).is_true()
	assert_str(e.status_text()).is_equal(PatchEditor.MSG_UNSAVED)
	e.handle_key(_key(KEY_ESCAPE))
	assert_bool(e.is_open()).is_false()
	assert_str(Sim.read_file("WEB1", LOGIN)).is_equal(before)
	assert_int(Sim._net.patch_rev("WEB1", "sqli_login")).is_equal(0)


func test_editing_after_the_warning_asks_again() -> void:
	var e: PatchEditor = _opened()
	_set_region(e, FIX)
	e.request_close()
	_type(e, 3, 0, " ")
	e.request_close()
	assert_bool(e.is_open()).is_true()


func test_save_after_the_warning_then_esc_closes() -> void:
	var e: PatchEditor = _opened()
	_set_region(e, FIX)
	e.request_close()
	e.save()
	e.request_close()
	assert_bool(e.is_open()).is_false()


func test_loading_a_scenario_closes_the_editor() -> void:
	var e: PatchEditor = _opened()
	Sim.scenario_dir = Sim.SCENARIO_DIR
	Sim.load_scenario_id("m1_vlan_ping")
	assert_bool(e.is_open()).is_false()


# --- the terminal hands over -----------------------------------------------------


func test_the_terminal_suspends_and_resumes_around_the_editor() -> void:
	var term: Terminal = auto_free(preload("res://ui/terminal/terminal.tscn").instantiate()) as Terminal
	add_child(term)
	term.reveal_enabled = false
	term.open("WEB1")
	term.submit_line("ls")
	var transcript: String = term.transcript()
	term.suspend()
	assert_bool(term.visible).is_false()
	assert_bool(term.is_open()).is_true()
	term.resume()
	assert_bool(term.visible).is_true()
	assert_str(term.transcript()).is_equal(transcript)
