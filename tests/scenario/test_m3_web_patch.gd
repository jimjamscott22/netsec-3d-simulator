class_name TestM3WebPatch
extends GdUnitTestSuite
## The real M3 mission (task 3.8). The smoke test already proves its solution
## works; these tests pin the shortcuts that must not complete it: patching
## without ever running the exploit, running only harmless requests, and
## skipping the re-test after the last save. They also check that the curl
## commands the briefing prints really work from the PC shell.

const PATH: String = "res://scenarios/m3_web_patch.json"
const SQLI_URL: String = "http://10.0.10.5/login.php?user=%27%20OR%20%271%27%3D%271"
const XSS_URL: String = "http://10.0.10.5/search.php?q=%3Cscript%3Ealert(1)%3C%2Fscript%3E"
const SQLI_FIX: String = "  $res = $db->prepare(\"SELECT * FROM users WHERE name = ?\");\n  $res->execute([$user]);"
const XSS_FIX: String = "  echo \"<p>Results for \" . htmlspecialchars($q) . \"</p>\";"
const PROVED: Array[String] = ["sqli_proved", "xss_proved"]
const RETESTED: Array[String] = ["sqli_retested", "xss_retested"]


func _data() -> Dictionary:
	var data: Dictionary = ScenarioRunner.read(PATH)
	assert_bool(data.is_empty()).is_false()
	return data


func _sim() -> NetworkSim:
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(_data(), "m3_web_patch").errors).is_empty()
	return sim


func _state(sim: NetworkSim, id: String) -> ObjectiveState:
	for s: ObjectiveState in sim.objective_states():
		if s.id == id:
			return s
	return null


func _passing(sim: NetworkSim) -> Array[String]:
	var ids: Array[String] = []
	for s: ObjectiveState in sim.objective_states():
		if s.passed:
			ids.append(s.id)
	return ids


func _patch_both(sim: NetworkSim) -> void:
	assert_bool(sim.write_patch("WEB1", "sqli_login", SQLI_FIX)).is_true()
	assert_bool(sim.write_patch("WEB1", "xss_search", XSS_FIX)).is_true()
	assert_bool(sim.vuln_patched("WEB1", "sqli_login")).is_true()
	assert_bool(sim.vuln_patched("WEB1", "xss_search")).is_true()


func test_it_is_the_third_mission_and_nothing_passes_at_the_start() -> void:
	var data: Dictionary = _data()
	assert_array(ScenarioValidator.validate(data, "m3_web_patch")).is_empty()
	assert_int(int(data["sequence"])).is_equal(3)
	assert_array(_passing(_sim())).is_empty()


func test_each_vuln_is_proved_then_fixed_then_retested_in_order() -> void:
	var order: Array[String] = []
	var objectives: Array = _data()["objectives"]
	objectives.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["order"] < b["order"])
	for obj: Dictionary in objectives:
		order.append("%s %s %s" % [obj["type"], obj["vuln"], obj.get("expect", "")])
	assert_array(order).is_equal([
		"exploit_test sqli_login vulnerable", "vuln_patched sqli_login ", "exploit_test sqli_login patched",
		"exploit_test xss_search vulnerable", "vuln_patched xss_search ", "exploit_test xss_search patched",
	])


func test_patching_without_any_curl_leaves_the_exploit_tests_failing() -> void:
	var sim: NetworkSim = _sim()
	_patch_both(sim)
	assert_array(_passing(sim)).is_empty()
	for id: String in PROVED + RETESTED:
		assert_bool(_state(sim, id).passed).override_failure_message(id).is_false()
	# Proving the exploit now is impossible: the patched server only says "Login failed."
	assert_int(sim.http_request("PC-1", SQLI_URL).outcome).is_equal(HttpResult.Outcome.PATCHED)
	assert_bool(_state(sim, "sqli_proved").passed).is_false()


func test_plain_page_requests_prove_nothing() -> void:
	var sim: NetworkSim = _sim()
	for url: String in ["http://10.0.10.5/login.php?user=alice", "http://10.0.10.5/search.php?q=cables",
			"http://10.0.10.5/login.php", "http://10.0.10.5/"]:
		assert_int(sim.http_request("PC-1", url).outcome).override_failure_message(url).is_equal(HttpResult.Outcome.NORMAL)
	_patch_both(sim)
	for url: String in ["http://10.0.10.5/login.php?user=alice", "http://10.0.10.5/search.php?q=cables"]:
		sim.http_request("PC-1", url)
	assert_array(_passing(sim)).is_empty()


func test_a_retest_must_come_after_the_last_save() -> void:
	var sim: NetworkSim = _sim()
	sim.http_request("PC-1", SQLI_URL)
	assert_bool(sim.write_patch("WEB1", "sqli_login", SQLI_FIX)).is_true()
	sim.http_request("PC-1", SQLI_URL)
	assert_bool(_state(sim, "sqli_retested").passed).is_true()
	# Saving again (even the same text) needs a fresh retest.
	assert_bool(sim.write_patch("WEB1", "sqli_login", SQLI_FIX)).is_true()
	assert_bool(_state(sim, "sqli_retested").passed).is_false()
	sim.http_request("PC-1", SQLI_URL)
	assert_bool(_state(sim, "sqli_retested").passed).is_true()


func test_breaking_the_fix_again_undoes_the_retest() -> void:
	var sim: NetworkSim = _sim()
	sim.http_request("PC-1", SQLI_URL)
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	sim.http_request("PC-1", SQLI_URL)
	sim.write_patch("WEB1", "sqli_login", "  $res = $db->query($q);")
	assert_bool(_state(sim, "sqli_fixed").passed).is_false()
	assert_bool(_state(sim, "sqli_retested").passed).is_false()


func test_the_login_page_comes_first() -> void:
	var sim: NetworkSim = _sim()
	sim.http_request("PC-1", XSS_URL)
	assert_bool(_state(sim, "xss_proved").locked).is_true()
	assert_bool(_state(sim, "xss_proved").passed).is_false()


func test_the_curl_commands_in_the_briefing_work_from_the_pc_shell() -> void:
	var sim: NetworkSim = _sim()
	var re: RegEx = RegEx.create_from_string('curl "[^"]+"')
	var commands: Array[String] = []
	for m: RegExMatch in re.search_all(_data()["briefing"]):
		commands.append(m.get_string())
	assert_int(commands.size()).is_equal(2)
	var pc: CliSession = sim.open_session("PC-1")
	for line: String in commands:
		var r: CliResult = pc.submit(line)
		assert_bool(r.ok).override_failure_message("%s -> %s" % [line, r.output]).is_true()
	var log: Array[HttpLogEntry] = sim.http_log()
	assert_int(log.size()).is_equal(2)
	for entry: HttpLogEntry in log:
		assert_int(entry.outcome).is_equal(HttpResult.Outcome.VULNERABLE)


func test_the_edit_commands_in_the_briefing_open_the_editor() -> void:
	var web: CliSession = _sim().open_session("WEB1")
	for path: String in ["/var/www/login.php", "/var/www/search.php"]:
		assert_str(_data()["briefing"]).contains("edit " + path)
		var r: CliResult = web.submit("edit " + path)
		assert_int(r.action).is_equal(CliResult.ShellAction.OPEN_EDITOR)
		assert_str(CliResult.editor_path(r.action_arg)).is_equal(path)


# --- the debrief (task 3.9) ----------------------------------------------------------


func _solved() -> NetworkSim:
	var sim: NetworkSim = _sim()
	assert_array(ScenarioRunner.apply_solution(sim, _data())).is_empty()
	return sim


func test_no_patch_debrief_until_the_end() -> void:
	var sim: NetworkSim = _sim()
	_patch_both(sim)
	assert_object(sim.debrief_view()).is_null()


func test_the_debrief_shows_each_vuln_before_and_after() -> void:
	var patches: Array[Dictionary] = _solved().debrief_view().patches()
	assert_array(patches.map(func(p: Dictionary) -> String: return p["vuln"])).is_equal(["sqli_login", "xss_search"])
	var sqli: Dictionary = patches[0]
	assert_str(sqli["device"]).is_equal("WEB1")
	assert_str(sqli["kind"]).is_equal("sqli")
	assert_str(sqli["file"]).is_equal("/var/www/login.php")
	assert_bool(sqli["fixed"]).is_true()
	assert_str(sqli["before"]).is_equal("  $q = \"SELECT * FROM users WHERE name = '\" . $user . \"'\";\n  $res = $db->query($q);")
	assert_str(sqli["after"]).is_equal(SQLI_FIX)
	assert_array(sqli["diff"]).is_equal([
		"-   $q = \"SELECT * FROM users WHERE name = '\" . $user . \"'\";",
		"-   $res = $db->query($q);",
		"+   $res = $db->prepare(\"SELECT * FROM users WHERE name = ?\");",
		"+   $res->execute([$user]);",
	])
	var xss: Dictionary = patches[1]
	assert_array(xss["diff"]).is_equal([
		"-   echo \"<p>Results for \" . $q . \"</p>\";",
		"+   echo \"<p>Results for \" . htmlspecialchars($q) . \"</p>\";",
	])


func test_each_vuln_explains_itself_and_links_to_owasp() -> void:
	for p: Dictionary in _solved().debrief_view().patches():
		assert_str(p["explain"]).override_failure_message(p["vuln"]).is_not_empty()
		var links: Array = p["learn_more"]
		assert_array(links).override_failure_message(p["vuln"]).is_not_empty()
		for link: Dictionary in links:
			assert_str(link["label"]).starts_with("OWASP")
			assert_bool((link["url"] as String).begins_with("https://owasp.org/") or
				(link["url"] as String).begins_with("https://cheatsheetseries.owasp.org/")).is_true()


func test_the_debrief_keeps_the_code_as_it_was_when_the_mission_ended() -> void:
	var sim: NetworkSim = _solved()
	sim.write_patch("WEB1", "sqli_login", "  $res = $db->query($q);")
	assert_str(sim.debrief_view().patches()[0]["after"]).is_equal(SQLI_FIX)
	assert_bool(sim.debrief_view().patches()[0]["fixed"]).is_true()


# --- backups for a player who fixed first (task 3.10 playtest) ----------------------


func test_web1_keeps_read_only_backups_of_the_original_code() -> void:
	var sim: NetworkSim = _sim()
	var web: CliSession = sim.open_session("WEB1")
	for path: String in ["/var/www/login.php", "/var/www/search.php"]:
		var original: Variant = sim.read_file("WEB1", path)
		assert_str(sim.read_file("WEB1", path + ".bak")).is_equal(original)
		assert_array(sim.patch_views("WEB1", path + ".bak")).is_empty()
		assert_str(web.submit("ls /var/www").output).contains(path.get_file() + ".bak")
	# The backup keeps the original even after the live file is fixed.
	_patch_both(sim)
	assert_str(sim.read_file("WEB1", "/var/www/login.php.bak")).contains("$res = $db->query($q);")
	assert_str(_data()["briefing"]).contains("login.php.bak")


func test_a_backup_is_not_a_route_with_the_exploit() -> void:
	var sim: NetworkSim = _sim()
	var r: HttpResult = sim.http_request("PC-1", "http://10.0.10.5/login.php.bak?user=%27%20OR%20%271%27%3D%271")
	assert_int(r.outcome).is_equal(HttpResult.Outcome.NORMAL)
