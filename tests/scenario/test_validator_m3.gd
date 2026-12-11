class_name TestValidatorM3
extends GdUnitTestSuite
## Validator rules for server `files`, `services` and `vulns` (task 3.3, SPEC
## §7.5). Each test edits the known-good M3 fixture in one way and asserts the
## exact error list, so it also proves a mistake is reported once, at its JSON
## path.

const FIXTURE: String = "res://tests/scenario/fixtures/valid_m3.json"
const FILE_ID: String = "m3_fixture"

const WEB1: int = 0
const PC_1: int = 1
const SQLI: int = 0
const XSS: int = 1

const CFG: String = "devices[0].config"
const LOGIN: String = "/var/www/login.php"
const SEARCH: String = "/var/www/search.php"
const SNAKE: String = "must be snake_case (lowercase letters, digits and underscores, starting with a letter)"


# --- helpers ----------------------------------------------------------------


func _load() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	assert_bool(parsed is Dictionary).override_failure_message("fixture did not parse").is_true()
	return parsed


func _cfg(d: Dictionary) -> Dictionary:
	return d["devices"][WEB1]["config"]


func _vuln(d: Dictionary, index: int) -> Dictionary:
	return _cfg(d)["vulns"][index]


func _edit(edit: Callable) -> Array[String]:
	var d: Dictionary = _load()
	edit.call(d)
	return ScenarioValidator.validate(d, FILE_ID)


## Sets `key` of vuln `index` to `value`.
func _vuln_with(index: int, key: String, value: Variant) -> Array[String]:
	return _edit(func(d: Dictionary) -> void: _vuln(d, index)[key] = value)


func _vuln_without(index: int, key: String) -> Array[String]:
	return _edit(func(d: Dictionary) -> void: _vuln(d, index).erase(key))


func _region_of(index: int, region: Dictionary) -> Array[String]:
	return _vuln_with(index, "region", region)


func _v(index: int) -> String:
	return "%s.vulns[%d]" % [CFG, index]


func _file(path: String) -> String:
	return '%s.files["%s"]' % [CFG, path]


# --- the fixture itself -----------------------------------------------------


func test_fixture_is_valid() -> void:
	assert_array(ScenarioValidator.validate(_load(), FILE_ID)).is_empty()


func test_files_services_and_vulns_are_optional() -> void:
	assert_array(_edit(func(d: Dictionary) -> void:
		for key in ["files", "services", "vulns"]:
			_cfg(d).erase(key))).is_empty()
	assert_array(_edit(func(d: Dictionary) -> void: _cfg(d).erase("vulns"))).is_empty()


func test_only_servers_have_files_services_and_vulns() -> void:
	for key in ["files", "services", "vulns"]:
		assert_array(_edit(func(d: Dictionary) -> void: d["devices"][PC_1]["config"][key] = _cfg(d)[key])) \
			.is_equal(["devices[1].config.%s: only servers have %s" % [key, key]])


# --- files ------------------------------------------------------------------


func test_files_must_be_an_object_of_text() -> void:
	assert_array(_edit(func(d: Dictionary) -> void:
		_cfg(d)["files"] = []
		_cfg(d).erase("vulns"))).is_equal([CFG + ".files: must be an object"])
	assert_array(_edit(func(d: Dictionary) -> void: _cfg(d)["files"]["/etc/motd"] = 5)) \
		.is_equal([_file("/etc/motd") + ": must be the file's text (a string)"])
	assert_array(_edit(func(d: Dictionary) -> void: _cfg(d)["files"]["/etc/motd"] = "")).is_empty()


func test_file_paths_are_absolute_with_no_spaces() -> void:
	for bad: String in ["var/www/a.php", "/var/www/a b.php", "/var/www/", "/"]:
		assert_array(_edit(func(d: Dictionary) -> void: _cfg(d)["files"][bad] = "x")) \
			.is_equal([_file(bad) + ": must be an absolute file path such as /var/www/login.php (no spaces)"])


func test_a_file_path_cannot_also_be_a_directory() -> void:
	assert_array(_edit(func(d: Dictionary) -> void: _cfg(d)["files"]["/var/www"] = "x")) \
		.is_equal([_file("/var/www") + ': clashes with "%s": a path cannot be both a file and a directory' % LOGIN])


func test_a_file_cannot_share_a_path_with_a_log_on_the_same_device() -> void:
	assert_array(_edit(func(d: Dictionary) -> void: _cfg(d)["files"]["/var/log/nginx/access.log"] = "x")) \
		.is_equal([_file("/var/log/nginx/access.log") + ': same path as log "/var/log/nginx/access.log" (logs[0])'])
	assert_array(_edit(func(d: Dictionary) -> void: _cfg(d)["files"]["/var/log/nginx"] = "x")) \
		.is_equal([_file("/var/log/nginx") + ': clashes with log "/var/log/nginx/access.log" (logs[0]): a path cannot be both a file and a directory'])
	# The same path on another device is a different file.
	assert_array(_edit(func(d: Dictionary) -> void:
		d["logs"].append({"source": "PC-1", "file": LOGIN, "lines": []}))).is_empty()


# --- services ---------------------------------------------------------------


func test_services_shape() -> void:
	assert_array(_edit(func(d: Dictionary) -> void:
		_cfg(d)["services"] = {}
		_cfg(d).erase("vulns"))).is_equal([CFG + ".services: must be an array"])
	assert_array(_edit(func(d: Dictionary) -> void: _cfg(d)["services"].append(3))) \
		.is_equal([CFG + ".services[1]: must be an object"])
	assert_array(_edit(func(d: Dictionary) -> void: _cfg(d)["services"][0]["tls"] = true)) \
		.is_equal([CFG + ".services[0].tls: unknown key"])
	for key in ["id", "port", "root"]:
		assert_array(_edit(func(d: Dictionary) -> void:
			_cfg(d)["services"][0].erase(key)
			if key == "id":
				_cfg(d).erase("vulns"))).is_equal([CFG + ".services[0].%s: required" % key])


func test_service_id_is_snake_case_and_unique() -> void:
	assert_array(_edit(func(d: Dictionary) -> void:
		_cfg(d)["services"][0]["id"] = "Web"
		_cfg(d).erase("vulns"))).is_equal([CFG + ".services[0].id: " + SNAKE])
	assert_array(_edit(func(d: Dictionary) -> void:
		_cfg(d)["services"].append({"id": "http", "port": 8080, "root": "/srv"}))) \
		.is_equal([CFG + '.services[1].id: duplicate service id "http"'])


func test_service_port_is_a_free_port_number() -> void:
	for bad: Variant in [0, 65536, "80", 80.5]:
		assert_array(_edit(func(d: Dictionary) -> void: _cfg(d)["services"][0]["port"] = bad)) \
			.is_equal([CFG + ".services[0].port: must be a port number from 1 to 65535"])
	assert_array(_edit(func(d: Dictionary) -> void:
		_cfg(d)["services"].append({"id": "admin", "port": 80, "root": "/srv"}))) \
		.is_equal([CFG + '.services[1].port: port 80 is already used by service "http"'])


func test_service_root_is_an_absolute_directory() -> void:
	assert_array(_edit(func(d: Dictionary) -> void: _cfg(d)["services"][0]["root"] = "www")) \
		.is_equal([CFG + ".services[0].root: must be an absolute directory path such as /var/www (no spaces)"])


# --- vulns: shape -----------------------------------------------------------


func test_vulns_must_be_an_array_of_objects() -> void:
	assert_array(_edit(func(d: Dictionary) -> void: _cfg(d)["vulns"] = {})).is_equal([CFG + ".vulns: must be an array"])
	assert_array(_edit(func(d: Dictionary) -> void: _cfg(d)["vulns"].append("x"))).is_equal([_v(2) + ": must be an object"])
	assert_array(_vuln_with(SQLI, "cvss", 9)).is_equal([_v(SQLI) + ".cvss: unknown key"])


func test_required_vuln_keys() -> void:
	for key in ["id", "kind", "service", "route", "region", "accept", "accept_fixtures", "hint", "exploit"]:
		assert_array(_vuln_without(SQLI, key)).is_equal(["%s.%s: required" % [_v(SQLI), key]])
	assert_array(_vuln_without(SQLI, "reject_fixtures")).is_empty()


func test_vuln_id_is_snake_case_and_unique_per_server() -> void:
	assert_array(_vuln_with(SQLI, "id", "SQLi")).is_equal([_v(SQLI) + ".id: " + SNAKE])
	assert_array(_edit(func(d: Dictionary) -> void:
		_vuln(d, XSS)["id"] = "sqli_login")).is_equal([_v(XSS) + '.id: duplicate vuln id "sqli_login"'])


func test_vuln_kind() -> void:
	assert_array(_vuln_with(SQLI, "kind", "rce")).is_equal([_v(SQLI) + ".kind: must be one of sqli, xss"])


func test_vuln_service_must_be_on_the_same_server() -> void:
	assert_array(_vuln_with(SQLI, "service", "ssh")).is_equal([_v(SQLI) + '.service: unknown service "ssh" on this server'])
	assert_array(_vuln_with(SQLI, "service", 4)).is_equal([_v(SQLI) + ".service: must be a non-empty string"])
	# A broken services list is reported once, not again on every vuln.
	assert_array(_edit(func(d: Dictionary) -> void: _cfg(d)["services"] = 7)).is_equal([CFG + ".services: must be an array"])


func test_vuln_route_is_a_plain_path() -> void:
	for bad: String in ["login.php", "/login.php?user=x", "/a b", "/x#y"]:
		assert_array(_vuln_with(SQLI, "route", bad)) \
			.is_equal([_v(SQLI) + ".route: must be a path such as /login.php (no spaces, query or fragment)"])


func test_hint_is_required_text() -> void:
	assert_array(_vuln_with(SQLI, "hint", "")).is_equal([_v(SQLI) + ".hint: must be a non-empty string"])


func test_exploit_shape() -> void:
	assert_array(_vuln_with(SQLI, "exploit", [])).is_equal([_v(SQLI) + ".exploit: must be an object"])
	for key in ["param", "payload", "vulnerable_body", "patched_body"]:
		assert_array(_edit(func(d: Dictionary) -> void: _vuln(d, SQLI)["exploit"].erase(key))) \
			.is_equal(["%s.exploit.%s: required" % [_v(SQLI), key]])
		assert_array(_edit(func(d: Dictionary) -> void: _vuln(d, SQLI)["exploit"][key] = "")) \
			.is_equal(["%s.exploit.%s: must be a non-empty string" % [_v(SQLI), key]])
	assert_array(_edit(func(d: Dictionary) -> void: _vuln(d, SQLI)["exploit"]["payload"] = "   ")) \
		.is_equal([_v(SQLI) + ".exploit.payload: must not be blank"])
	assert_array(_edit(func(d: Dictionary) -> void: _vuln(d, SQLI)["exploit"]["extra"] = 1)) \
		.is_equal([_v(SQLI) + ".exploit.extra: unknown key"])


func test_exploit_bodies_must_differ() -> void:
	assert_array(_edit(func(d: Dictionary) -> void:
		_vuln(d, SQLI)["exploit"]["patched_body"] = "Welcome, admin!")) \
		.is_equal([_v(SQLI) + ".exploit.patched_body: must differ from vulnerable_body"])


# --- vulns: region ----------------------------------------------------------


func test_region_shape() -> void:
	assert_array(_vuln_with(SQLI, "region", "4-5")).is_equal([_v(SQLI) + ".region: must be an object"])
	for key in ["file", "first_line", "last_line"]:
		assert_array(_edit(func(d: Dictionary) -> void: _vuln(d, SQLI)["region"].erase(key))) \
			.is_equal(["%s.region.%s: required" % [_v(SQLI), key]])
	assert_array(_edit(func(d: Dictionary) -> void: _vuln(d, SQLI)["region"]["lines"] = 2)) \
		.is_equal([_v(SQLI) + ".region.lines: unknown key"])


func test_region_file_must_be_one_of_the_servers_files() -> void:
	assert_array(_region_of(SQLI, {"file": "/var/www/admin.php", "first_line": 1, "last_line": 1})) \
		.is_equal([_v(SQLI) + '.region.file: no file "/var/www/admin.php" on this server'])
	# A broken files object is reported once, not again on every vuln.
	assert_array(_edit(func(d: Dictionary) -> void: _cfg(d)["files"] = "x")).is_equal([CFG + ".files: must be an object"])


func test_region_lines_are_inside_the_file() -> void:
	assert_array(_region_of(SQLI, {"file": LOGIN, "first_line": 0, "last_line": 5})) \
		.is_equal([_v(SQLI) + ".region.first_line: must be an integer of at least 1"])
	assert_array(_region_of(SQLI, {"file": LOGIN, "first_line": 5, "last_line": 4})) \
		.is_equal([_v(SQLI) + ".region.last_line: line 4 is before first_line 5"])
	# login.php has 7 lines (its trailing newline only ends line 7).
	assert_array(_region_of(SQLI, {"file": LOGIN, "first_line": 4, "last_line": 8})) \
		.is_equal([_v(SQLI) + ".region.last_line: %s has only 7 lines" % LOGIN])
	assert_array(_region_of(SQLI, {"file": LOGIN, "first_line": 7, "last_line": 7})).is_empty()
	assert_array(_region_of(SQLI, {"file": LOGIN, "first_line": 1, "last_line": 7})).is_empty()


func test_a_region_that_starts_accepted_is_rejected() -> void:
	assert_array(_edit(func(d: Dictionary) -> void:
		_cfg(d)["files"][SEARCH] = "<?php\nfunction search() {\n  $q = $_GET['q'];\n  echo \"<p>Results for \" . htmlspecialchars($q) . \"</p>\";\n}\n")) \
		.is_equal([_v(XSS) + ".region: the starting code is already accepted as a fix"])


func test_regions_in_separate_files_are_independent() -> void:
	# The fixture's two vulns use the same line numbers in different files.
	assert_array(_region_of(XSS, {"file": SEARCH, "first_line": 4, "last_line": 5})).is_empty()


func test_a_file_has_at_most_one_patch_region() -> void:
	var identical: Array[String] = _region_of(XSS, {"file": LOGIN, "first_line": 4, "last_line": 5})
	var partial: Array[String] = _region_of(XSS, {"file": LOGIN, "first_line": 5, "last_line": 6})
	var apart: Array[String] = _region_of(XSS, {"file": LOGIN, "first_line": 2, "last_line": 2})
	assert_array(identical).is_equal([
		_v(XSS) + '.region: vulns "sqli_login" and "xss_search" have the same patch region in %s (lines 4-5)' % LOGIN,
	])
	assert_array(partial).is_equal([
		_v(XSS) + '.region: vulns "sqli_login" (lines 4-5) and "xss_search" (lines 5-6) have overlapping patch regions in %s' % LOGIN,
	])
	assert_array(apart).is_equal([
		_v(XSS) + '.region: vulns "sqli_login" and "xss_search" both have a patch region in %s; a file has at most one' % LOGIN,
	])


# --- vulns: accept patterns and fixtures ------------------------------------


func test_accept_is_a_non_empty_list_of_patterns() -> void:
	assert_array(_vuln_with(SQLI, "accept", "x")).is_equal([_v(SQLI) + ".accept: must be an array"])
	assert_array(_vuln_with(SQLI, "accept", [])).is_equal([_v(SQLI) + ".accept: needs at least one pattern"])
	assert_array(_edit(func(d: Dictionary) -> void: _vuln(d, SQLI)["accept"].append(""))) \
		.is_equal([_v(SQLI) + ".accept[1]: must be a non-empty string"])


func test_every_accept_pattern_must_compile() -> void:
	for bad: String in ["(unclosed", "a)|(b"]:
		assert_array(_edit(func(d: Dictionary) -> void: _vuln(d, SQLI)["accept"].append(bad))) \
			.is_equal([_v(SQLI) + ".accept[1]: does not compile as a regular expression"])


func test_accept_fixtures_must_all_be_accepted() -> void:
	assert_array(_vuln_with(SQLI, "accept_fixtures", [])).is_equal([_v(SQLI) + ".accept_fixtures: needs at least one fixture"])
	assert_array(_vuln_with(SQLI, "accept_fixtures", "x")).is_equal([_v(SQLI) + ".accept_fixtures: must be an array"])
	assert_array(_edit(func(d: Dictionary) -> void:
		_vuln(d, SQLI)["accept_fixtures"].append("$res = $db->prepare(\"SELECT * FROM users WHERE name = ?\");"))) \
		.is_equal([_v(SQLI) + ".accept_fixtures[2]: is not accepted by any accept pattern"])
	assert_array(_edit(func(d: Dictionary) -> void: _vuln(d, SQLI)["accept_fixtures"].append(5))) \
		.is_equal([_v(SQLI) + ".accept_fixtures[2]: must be a string"])


func test_reject_fixtures_must_all_be_rejected() -> void:
	assert_array(_vuln_with(SQLI, "reject_fixtures", {})).is_equal([_v(SQLI) + ".reject_fixtures: must be an array"])
	assert_array(_vuln_with(SQLI, "reject_fixtures", [])).is_empty()
	assert_array(_edit(func(d: Dictionary) -> void:
		_vuln(d, SQLI)["reject_fixtures"].append("$res = $db->prepare('SELECT * FROM users WHERE name = ?');\n$res->execute([$user]);"))) \
		.is_equal([_v(SQLI) + ".reject_fixtures[3]: is accepted, but should be rejected"])
	assert_array(_edit(func(d: Dictionary) -> void: _vuln(d, SQLI)["reject_fixtures"].append(null))) \
		.is_equal([_v(SQLI) + ".reject_fixtures[3]: must be a string"])


func test_fixtures_are_not_checked_against_a_broken_pattern() -> void:
	# Only the compile error: the fixtures can't be judged without the pattern.
	assert_array(_vuln_with(SQLI, "accept", ["(broken"])) \
		.is_equal([_v(SQLI) + ".accept[0]: does not compile as a regular expression"])


# --- debrief fields: explain and learn_more (task 3.9) ---------------------------


func test_explain_and_learn_more_are_optional_and_checked() -> void:
	var links: Array = [{"label": "OWASP: SQL Injection", "url": "https://owasp.org/www-community/attacks/SQL_Injection"}]
	assert_array(_vuln_with(SQLI, "explain", "Why it broke.")).is_empty()
	assert_array(_vuln_with(SQLI, "learn_more", links)).is_empty()
	assert_array(_vuln_with(SQLI, "explain", "")).is_equal([_v(SQLI) + ".explain: must be a non-empty string"])
	assert_array(_vuln_with(SQLI, "learn_more", "x")).is_equal([_v(SQLI) + ".learn_more: must be an array"])
	assert_array(_vuln_with(SQLI, "learn_more", [])).is_equal([_v(SQLI) + ".learn_more: needs at least one link"])
	var at: String = _v(SQLI) + ".learn_more[0]"
	assert_array(_vuln_with(SQLI, "learn_more", [5])).is_equal([at + ": must be an object"])
	assert_array(_vuln_with(SQLI, "learn_more", [{"url": "https://x.org"}])).is_equal([at + ".label: required"])
	assert_array(_vuln_with(SQLI, "learn_more", [{"label": "x"}])).is_equal([at + ".url: required"])
	assert_array(_vuln_with(SQLI, "learn_more", [{"label": "x", "url": "https://x.org", "alt": 1}])).is_equal([at + ".alt: unknown key"])
	for bad: Variant in ["http://owasp.org", "owasp.org", "https://", "https://a b", 3, "javascript:alert(1)"]:
		assert_array(_vuln_with(SQLI, "learn_more", [{"label": "x", "url": bad}])).override_failure_message(str(bad)).is_equal(
			[at + ".url: must be an https:// URL"])
