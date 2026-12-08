class_name TestCurlCommand
extends GdUnitTestSuite
## `curl <url>` on the PC shell (task 3.6): parsing (full name only, quoted URLs
## with spaces and single quotes, usage fallbacks), the request it makes, and
## the output goldens.

const LOGIN: String = "/var/www/login.php"
const LOGIN_TEXT: String = "<?php\nfunction check_login($db) {\n  $user = $_POST['user'];\n  $q = \"SELECT * FROM users WHERE name = '\" . $user . \"'\";\n  $res = $db->query($q);\n  return $res->fetch();\n}\n"
const SQLI_ACCEPT: String = "\\$res=\\$db->prepare\\(([\"'])SELECT \\* FROM users WHERE name = \\?\\1\\);\\$res->execute\\((\\[\\$user\\]|array\\(\\$user\\))\\);"
const SQLI_FIX: String = "  $res = $db->prepare(\"SELECT * FROM users WHERE name = ?\");\n  $res->execute([$user]);"
const EXPLOIT: String = "curl \"http://192.168.10.5/login.php?user=' OR '1'='1\""
const USAGE: String = "Usage: curl <url>\n       curl \"<url with spaces>\""
const NOT_RECOGNIZED: String = "'%s' is not recognized as an internal or external command,\noperable program or batch file."

var _t: TopoBuilder
var _a: CliSession


## TopoBuilder.stick() plus WEB1 (192.168.10.5, VLAN 10) serving http on port 80
## with the SQLi vuln in login.php.
func before_test() -> void:
	_t = TopoBuilder.stick()
	var web: Server = _t.add("server", "WEB1")
	web.services = [{"id": "http", "port": 80, "root": "/var/www"}]
	_t.cable("WEB1:Ethernet0", "S1:FastEthernet0/3")
	_t.access("S1:FastEthernet0/3", 10)
	_t.set_host("WEB1", "192.168.10.5", "255.255.255.0", "192.168.10.1")
	assert_bool(_t.sim.add_source_file("WEB1", LOGIN, LOGIN_TEXT)).is_true()
	var v := Vuln.new("sqli_login", LOGIN, 4, 5)
	v.service = "http"
	v.route = "/login.php"
	v.accept.assign([SQLI_ACCEPT])
	v.exploit = {"param": "user", "payload": "' OR '1'='1", "vulnerable_body": "Welcome, admin!", "patched_body": "Login failed."}
	assert_bool(_t.sim.add_vuln("WEB1", v)).is_true()
	_a = _t.sim.open_session("PC-A")


func _ok(line: String) -> String:
	var r: CliResult = _a.submit(line)
	assert_bool(r.ok).override_failure_message("'%s' failed: %s" % [line, r.output]).is_true()
	return r.output


func _fails(line: String) -> String:
	var r: CliResult = _a.submit(line)
	assert_bool(r.ok).override_failure_message("'%s' should fail, printed: %s" % [line, r.output]).is_false()
	return r.output


# --- parsing ---------------------------------------------------------------------


func test_curl_runs_by_its_full_name_only_in_any_case() -> void:
	assert_str(_ok("curl http://192.168.10.5/")).is_equal(HttpResult.normal_page("/"))
	assert_str(_ok("CURL http://192.168.10.5/")).is_equal(HttpResult.normal_page("/"))
	assert_str(_fails("cur http://192.168.10.5/")).is_equal(NOT_RECOGNIZED % "cur")
	assert_str(_fails("curly http://192.168.10.5/")).is_equal(NOT_RECOGNIZED % "curly")


func test_a_quoted_url_keeps_its_spaces_and_single_quotes() -> void:
	assert_str(_ok(EXPLOIT)).is_equal("Welcome, admin!")
	var log: Array[HttpLogEntry] = _t.sim.http_log()
	assert_int(log.size()).is_equal(1)
	assert_str(log[0].vuln_id).is_equal("sqli_login")


func test_a_percent_encoded_url_needs_no_quotes() -> void:
	assert_str(_ok("curl http://192.168.10.5/login.php?user=%27%20OR%20%271%27%3D%271")).is_equal("Welcome, admin!")


func test_an_unquoted_url_with_spaces_prints_the_usage_and_sends_nothing() -> void:
	assert_str(_fails("curl http://192.168.10.5/login.php?user=' OR '1'='1")).is_equal(USAGE)
	assert_array(_t.sim.http_log()).is_empty()


func test_usage_fallbacks() -> void:
	assert_str(_fails("curl")).is_equal(USAGE)
	assert_str(_fails("curl -i http://192.168.10.5/")).is_equal(USAGE)
	assert_str(_fails("curl -v")).is_equal(USAGE)
	assert_array(_t.sim.http_log()).is_empty()


func test_help_tab_and_question_mark() -> void:
	assert_str(_ok("help curl")).is_equal(
		"Requests a web page and prints what the server sends back.\n\ncurl <url>\ncurl \"<url with spaces>\""
	)
	assert_str(_a.complete("cu")).is_equal("curl ")
	assert_str(_a.help("")).contains("curl")
	assert_str(_a.help("curl ")).contains("WORD")


# --- output goldens ----------------------------------------------------------------


func test_the_exploit_then_the_fix() -> void:
	assert_str(_ok(EXPLOIT)).is_equal("Welcome, admin!")
	_t.sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	assert_str(_ok(EXPLOIT)).is_equal("Login failed.")


func test_a_plain_page() -> void:
	assert_str(_ok("curl http://192.168.10.5/login.php?user=bob")).is_equal(
		"<html><body><h1>/login.php</h1><p>200 OK</p></body></html>"
	)


func test_errors_print_curls_line() -> void:
	assert_str(_fails("curl http://192.168.10.5:8080/")).is_equal(
		"curl: (7) Failed to connect to 192.168.10.5 port 8080: Connection refused"
	)
	assert_str(_fails("curl https://192.168.10.5/")).is_equal('curl: (1) Protocol "https" not supported')
	assert_str(_fails("curl http://web1/")).is_equal("curl: (6) Could not resolve host: web1")
	_t.sim.disconnect_link("WEB1:Ethernet0")
	assert_str(_fails("curl http://192.168.10.5/")).is_equal(
		"curl: (28) Failed to connect to 192.168.10.5 port 80: Connection timed out"
	)


func test_curl_through_the_router() -> void:
	var b: CliSession = _t.sim.open_session("PC-B")
	assert_str(b.submit(EXPLOIT).output).is_equal("Welcome, admin!")
	assert_str(_t.sim.http_log()[0].src_id).is_equal("PC-B")


func test_the_formatter() -> void:
	assert_str(CliFormatters.curl(HttpResult.answered(HttpResult.Outcome.NORMAL, "hi", "WEB1", ""))).is_equal("hi")
	assert_str(CliFormatters.curl(HttpResult.failed("curl: (6) Could not resolve host: x"))).is_equal(
		"curl: (6) Could not resolve host: x"
	)


# --- typing `?` in a URL (Codex review on PR #30) ---------------------------------


func test_question_mark_is_a_character_in_a_quote_or_a_url_on_the_pc() -> void:
	for before: String in ['curl "http://192.168.10.5/login.php', 'curl "abc', 'curl "a b c',
			"curl http://192.168.10.5/login.php", "curl 192.168.10.5/search.php", "type C:/x/y"]:
		assert_bool(_a.question_mark_is_literal(before)).override_failure_message(before).is_true()


func test_question_mark_still_asks_for_help_on_the_pc() -> void:
	for before: String in ["", "cu", "curl ", "ipconfig /", 'curl "x" ', "curl http:", "ping 1.2.3.4"]:
		assert_bool(_a.question_mark_is_literal(before)).override_failure_message(before).is_false()


func test_question_mark_is_always_help_on_ios() -> void:
	var ios: CliSession = _t.sim.open_session("R1")
	for before: String in ["", "show ", 'show "a', "copy http://x/y"]:
		assert_bool(ios.question_mark_is_literal(before)).override_failure_message(before).is_false()
