class_name TestEditCommand
extends GdUnitTestSuite
## `edit <file>` on the server shell (task 3.6), and the server's source files
## showing up in its file tree for `ls`, `cat`, `grep` and `tail`. Uses the M3
## fixture: WEB1 has a log and two source files.

const FIXTURE: String = "res://tests/scenario/fixtures/valid_m3.json"
const LOGIN: String = "/var/www/login.php"
const SEARCH: String = "/var/www/search.php"
const ACCESS: String = "/var/log/nginx/access.log"

var _sim: NetworkSim
var _web: CliSession


func before_test() -> void:
	_sim = NetworkSim.new()
	assert_array(_sim.load_scenario(ScenarioRunner.read(FIXTURE), "m3_fixture").errors).is_empty()
	_web = _sim.open_session("WEB1")


func _ok(line: String) -> CliResult:
	var r: CliResult = _web.submit(line)
	assert_bool(r.ok).override_failure_message("'%s' failed: %s" % [line, r.output]).is_true()
	return r


func _fails(line: String) -> CliResult:
	var r: CliResult = _web.submit(line)
	assert_bool(r.ok).override_failure_message("'%s' should fail, printed: %s" % [line, r.output]).is_false()
	assert_int(r.action).override_failure_message("'%s' should not act" % line).is_equal(CliResult.ShellAction.NONE)
	return r


# --- edit ------------------------------------------------------------------------


func test_edit_opens_the_editor_on_the_file() -> void:
	var r: CliResult = _ok("edit " + LOGIN)
	assert_int(r.action).is_equal(CliResult.ShellAction.OPEN_EDITOR)
	assert_str(r.action_arg).is_equal("WEB1:" + LOGIN)
	assert_str(CliResult.editor_device(r.action_arg)).is_equal("WEB1")
	assert_str(CliResult.editor_path(r.action_arg)).is_equal(LOGIN)
	assert_str(r.output).is_empty()


func test_edit_normalises_the_path() -> void:
	for typed: String in ["var/www/search.php", "/var//www/search.php", "\"/var/www/search.php\""]:
		var r: CliResult = _ok("edit " + typed)
		assert_str(r.action_arg).override_failure_message(typed).is_equal("WEB1:" + SEARCH)


func test_edit_changes_nothing_by_itself() -> void:
	var before: String = _sim.read_file("WEB1", LOGIN)
	_ok("edit " + LOGIN)
	assert_str(_sim.read_file("WEB1", LOGIN)).is_equal(before)
	assert_int(_sim.patch_rev("WEB1", "sqli_login")).is_equal(0)


func test_edit_errors_have_no_action() -> void:
	assert_str(_fails("edit /var/www/nope.php").output).is_equal("edit: /var/www/nope.php: No such file or directory")
	assert_str(_fails("edit /var/www").output).is_equal("edit: /var/www: Is a directory")
	assert_str(_fails("edit " + ACCESS).output).is_equal("edit: %s: Read-only file (logs can't be edited)" % ACCESS)
	assert_str(_fails("edit -n " + LOGIN).output).is_equal(ServerFormatters.usage("edit"))
	assert_str(_fails("edit").output).is_equal(ServerFormatters.usage("edit"))
	assert_str(_fails("edit %s %s" % [LOGIN, SEARCH]).output).is_equal(ServerFormatters.usage("edit"))


func test_edit_runs_by_its_full_name_only() -> void:
	assert_str(_fails("ed " + LOGIN).output).is_equal("bash: ed: command not found")
	assert_bool(_ok("EDIT " + LOGIN).action == CliResult.ShellAction.OPEN_EDITOR).is_true()
	assert_str(_web.complete("ed")).is_equal("edit ")


func test_edit_help() -> void:
	assert_str(_ok("help edit").output).is_equal("edit: Open a source file in the code editor\nUsage: edit <file>")


# --- source files in the file tree ---------------------------------------------------


func test_ls_shows_source_files_next_to_logs() -> void:
	assert_str(_ok("ls").output).is_equal("var/")
	assert_str(_ok("ls /var").output).is_equal("log/\nwww/")
	assert_str(_ok("ls /var/www").output).is_equal("login.php\nsearch.php")


func test_cat_prints_a_source_file_as_written() -> void:
	assert_str(_ok("cat " + SEARCH).output).is_equal(
		"<?php\nfunction search() {\n  $q = $_GET['q'];\n  echo \"<p>Results for \" . $q . \"</p>\";\n}"
	)


func test_cat_follows_a_saved_patch() -> void:
	_sim.write_patch("WEB1", "xss_search", "  echo htmlspecialchars($q);")
	assert_str(_ok("cat " + SEARCH).output).is_equal(
		"<?php\nfunction search() {\n  $q = $_GET['q'];\n  echo htmlspecialchars($q);\n}"
	)


func test_grep_and_tail_read_source_files() -> void:
	assert_str(_ok("grep query " + LOGIN).output).is_equal("  $res = $db->query($q);")
	assert_str(_ok("tail -n 2 " + LOGIN).output).is_equal("  return $res->fetch();\n}")


func test_a_source_file_without_a_trailing_newline_keeps_its_last_line() -> void:
	_sim.add_source_file("WEB1", "/srv/a.php", "one\ntwo")
	assert_str(_ok("cat /srv/a.php").output).is_equal("one\ntwo")


func test_question_mark_is_a_character_in_a_path_on_the_server() -> void:
	assert_bool(_web.question_mark_is_literal("cat /var/www/lo")).is_true()
	assert_bool(_web.question_mark_is_literal('grep "a')).is_true()
	assert_bool(_web.question_mark_is_literal("cat /")).is_false()
	assert_bool(_web.question_mark_is_literal("ed")).is_false()
	assert_bool(_web.question_mark_is_literal("edit ")).is_false()
