class_name TestObjectivesM3
extends GdUnitTestSuite
## `vuln_patched` and `exploit_test` objectives (task 3.5, SPEC §7.3): pure
## predicates over the patch regions and the HTTP log, re-checked on
## `patch_applied` and `http_requested`.

const FIXTURE: String = "res://tests/scenario/fixtures/valid_m3.json"
const FILE_ID: String = "m3_fixture"
const SQLI_FIX: String = "  $res = $db->prepare(\"SELECT * FROM users WHERE name = ?\");\n  $res->execute([$user]);"
const SQLI_BROKEN: String = "  $res = $db->query(\"SELECT * FROM users WHERE name = '$user'\");"
const SQLI_URL: String = "http://10.0.10.5/login.php?user=' OR '1'='1"
const SQLI_URL_WEB2: String = "http://10.0.10.6/login.php?user=' OR '1'='1"

var _updates: Array = []
var _completed: Array[String] = []


## The M3 fixture plus a switch, WEB2 (a copy of WEB1 at 10.0.10.6, same vuln
## ids) and PC-2, all cabled to S1, with the three-step SQLi objectives.
func _data() -> Dictionary:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	var devices: Array = d["devices"]
	var web2: Dictionary = (devices[0] as Dictionary).duplicate(true)
	web2["id"] = "WEB2"
	web2["hostname"] = "web2"
	web2["slot"] = 2
	web2["config"]["ip"] = "10.0.10.6"
	devices.append(web2)
	var pc2: Dictionary = (devices[1] as Dictionary).duplicate(true)
	pc2["id"] = "PC-2"
	pc2["hostname"] = "pc2"
	pc2["desk"] = "desk_2"
	pc2["config"]["ip"] = "10.0.10.21"
	devices.append(pc2)
	devices.append({"id": "S1", "type": "switch", "model": "switch_24", "rack": "rack_a", "slot": 3})
	d["links"] = [
		{"a": "PC-1:Ethernet0", "b": "S1:Fa0/1"},
		{"a": "WEB1:Ethernet0", "b": "S1:Fa0/2"},
		{"a": "WEB2:Ethernet0", "b": "S1:Fa0/3"},
		{"a": "PC-2:Ethernet0", "b": "S1:Fa0/4"},
	]
	d["objectives"] = [
		{"id": "proved", "type": "exploit_test", "from": "PC-1", "device": "WEB1", "vuln": "sqli_login",
			"expect": "vulnerable", "order": 1, "description": "Prove the SQL injection from PC-1"},
		{"id": "fixed", "type": "vuln_patched", "device": "WEB1", "vuln": "sqli_login",
			"order": 2, "description": "Patch login.php"},
		{"id": "retested", "type": "exploit_test", "from": "PC-1", "device": "WEB1", "vuln": "sqli_login",
			"expect": "patched", "order": 3, "description": "Show the exploit now fails"},
	]
	return d


func _sim(data: Dictionary = _data()) -> NetworkSim:
	var sim := NetworkSim.new()
	var r: LoadResult = sim.load_scenario(data, FILE_ID)
	assert_array(r.errors).is_empty()
	_updates.clear()
	_completed.clear()
	sim.events.objective_updated.connect(func(id: String, passed: bool) -> void: _updates.append([id, passed]))
	sim.events.mission_completed.connect(func(id: String) -> void: _completed.append(id))
	return sim


## Same objectives without `order`, so each one is judged on its own.
func _unordered() -> NetworkSim:
	var d: Dictionary = _data()
	for obj: Dictionary in d["objectives"]:
		obj.erase("order")
	return _sim(d)


func _state(sim: NetworkSim, id: String) -> ObjectiveState:
	for s in sim.objective_states():
		if s.id == id:
			return s
	fail("no objective " + id)
	return null


func test_types() -> void:
	var sim: NetworkSim = _unordered()
	assert_int(_state(sim, "proved").type).is_equal(ObjectiveState.Type.EXPLOIT_TEST)
	assert_int(_state(sim, "fixed").type).is_equal(ObjectiveState.Type.VULN_PATCHED)
	assert_int(_state(sim, "retested").type).is_equal(ObjectiveState.Type.EXPLOIT_TEST)


# --- vuln_patched ----------------------------------------------------------------


func test_vuln_patched_passes_only_with_an_accepted_fix() -> void:
	var sim: NetworkSim = _unordered()
	assert_bool(_state(sim, "fixed").passed).is_false()
	assert_str(_state(sim, "fixed").detail).is_empty()
	sim.write_patch("WEB1", "sqli_login", SQLI_BROKEN)
	assert_bool(_state(sim, "fixed").passed).is_false()
	assert_str(_state(sim, "fixed").detail).is_equal("the saved code is not an accepted fix yet")
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	assert_bool(_state(sim, "fixed").passed).is_true()
	assert_str(_state(sim, "fixed").detail).is_empty()
	# Breaking it again un-passes it.
	sim.write_patch("WEB1", "sqli_login", SQLI_BROKEN)
	assert_bool(_state(sim, "fixed").passed).is_false()


func test_patching_another_server_does_not_count() -> void:
	var sim: NetworkSim = _unordered()
	sim.write_patch("WEB2", "sqli_login", SQLI_FIX)
	assert_bool(_state(sim, "fixed").passed).is_false()


# --- exploit_test vulnerable -----------------------------------------------------


func test_vulnerable_passes_only_after_a_vulnerable_response_from_from() -> void:
	var sim: NetworkSim = _unordered()
	assert_bool(_state(sim, "proved").passed).is_false()
	# A plain request, or the exploit from another PC, is not proof.
	sim.http_request("PC-1", "http://10.0.10.5/login.php?user=bob")
	sim.http_request("PC-2", SQLI_URL)
	assert_bool(_state(sim, "proved").passed).is_false()
	sim.http_request("PC-1", SQLI_URL)
	assert_bool(_state(sim, "proved").passed).is_true()
	# Once proved, it stays proved after the fix.
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	sim.http_request("PC-1", SQLI_URL)
	assert_bool(_state(sim, "proved").passed).is_true()


func test_a_patched_response_alone_is_not_proof_of_the_exploit() -> void:
	var sim: NetworkSim = _unordered()
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	sim.http_request("PC-1", SQLI_URL)
	assert_bool(_state(sim, "proved").passed).is_false()


func test_a_request_to_a_different_server_with_the_same_vuln_id_does_not_count() -> void:
	var sim: NetworkSim = _unordered()
	sim.http_request("PC-1", SQLI_URL_WEB2)
	assert_bool(_state(sim, "proved").passed).is_false()
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	sim.write_patch("WEB2", "sqli_login", SQLI_FIX)
	sim.http_request("PC-1", SQLI_URL_WEB2)
	assert_bool(_state(sim, "retested").passed).is_false()


# --- exploit_test patched --------------------------------------------------------


func test_patched_fails_until_a_patched_response_is_logged_after_the_fix() -> void:
	var sim: NetworkSim = _unordered()
	sim.http_request("PC-1", SQLI_URL)
	assert_bool(_state(sim, "retested").passed).is_false()
	assert_str(_state(sim, "retested").detail).is_equal("patch the code first")
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	assert_bool(_state(sim, "retested").passed).is_false()
	assert_str(_state(sim, "retested").detail).is_equal("run the exploit again since your last save")
	sim.http_request("PC-1", SQLI_URL)
	assert_bool(_state(sim, "retested").passed).is_true()
	assert_str(_state(sim, "retested").detail).is_empty()


func test_patched_with_no_request_at_all_asks_for_one() -> void:
	var sim: NetworkSim = _unordered()
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	assert_str(_state(sim, "retested").detail).is_equal("run the exploit again to prove the fix")
	assert_bool(_state(sim, "retested").passed).is_false()


func test_patched_fails_again_when_the_latest_request_predates_the_latest_save() -> void:
	var sim: NetworkSim = _unordered()
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	sim.http_request("PC-1", SQLI_URL)
	assert_bool(_state(sim, "retested").passed).is_true()
	# Saving the same fix again makes the earlier test stale.
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	assert_bool(_state(sim, "retested").passed).is_false()
	sim.http_request("PC-1", SQLI_URL)
	assert_bool(_state(sim, "retested").passed).is_true()


func test_patch_curl_break_repatch_without_a_new_curl_fails() -> void:
	var sim: NetworkSim = _unordered()
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	sim.http_request("PC-1", SQLI_URL)
	sim.write_patch("WEB1", "sqli_login", SQLI_BROKEN)
	assert_bool(_state(sim, "retested").passed).is_false()
	assert_str(_state(sim, "retested").detail).is_equal("patch the code first")
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	assert_bool(_state(sim, "retested").passed).is_false()
	sim.http_request("PC-1", SQLI_URL)
	assert_bool(_state(sim, "retested").passed).is_true()


func test_only_the_latest_matching_request_counts() -> void:
	var sim: NetworkSim = _unordered()
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	sim.http_request("PC-1", SQLI_URL)
	# Requests that are not this test (other PC, plain page, other server, error) change nothing.
	sim.http_request("PC-2", SQLI_URL)
	sim.http_request("PC-1", "http://10.0.10.5/login.php")
	sim.http_request("PC-1", SQLI_URL_WEB2)
	sim.http_request("PC-1", "https://10.0.10.5/login.php")
	assert_bool(_state(sim, "retested").passed).is_true()


func test_a_request_from_another_pc_does_not_prove_the_fix() -> void:
	var sim: NetworkSim = _unordered()
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	sim.http_request("PC-2", SQLI_URL)
	assert_bool(_state(sim, "retested").passed).is_false()


# --- signals and order -----------------------------------------------------------


func test_objectives_are_rechecked_on_http_requested_and_patch_applied() -> void:
	var sim: NetworkSim = _sim()
	sim.http_request("PC-1", SQLI_URL)
	assert_array(_updates).is_equal([["proved", true]])
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	assert_array(_updates).is_equal([["proved", true], ["fixed", true]])
	assert_array(_completed).is_empty()
	sim.http_request("PC-1", SQLI_URL)
	assert_array(_updates).is_equal([["proved", true], ["fixed", true], ["retested", true]])
	assert_array(_completed).is_equal([FILE_ID])


func test_order_locks_the_fix_until_the_exploit_is_proved() -> void:
	var sim: NetworkSim = _sim()
	# Patching before proving the exploit: the patch holds, but the step is locked.
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	assert_bool(_state(sim, "fixed").locked).is_true()
	assert_bool(_state(sim, "fixed").passed).is_false()
	# The exploit can no longer be proved on patched code, so the player must break it again.
	sim.http_request("PC-1", SQLI_URL)
	assert_bool(_state(sim, "proved").passed).is_false()
	assert_array(_updates).is_empty()


func test_mission_stays_incomplete_when_patching_without_any_curl() -> void:
	var sim: NetworkSim = _sim()
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	for s in sim.objective_states():
		if s.type == ObjectiveState.Type.EXPLOIT_TEST:
			assert_bool(s.passed).override_failure_message(s.id).is_false()
	assert_array(_completed).is_empty()


# --- fixing before proving (task 3.10 playtest) -----------------------------------


func test_fixing_first_tells_the_player_how_to_get_back() -> void:
	var sim: NetworkSim = _sim()
	assert_str(_state(sim, "proved").detail).is_empty()
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	var proved: ObjectiveState = _state(sim, "proved")
	assert_bool(proved.passed).is_false()
	assert_str(proved.detail).is_equal(ObjectiveEvaluator.ALREADY_FIXED_DETAIL)
	# Putting the old code back clears it, and the exploit can be proved again.
	var server: Server = sim.get_device("WEB1") as Server
	sim.write_patch("WEB1", "sqli_login", server.files["/var/www/login.php"].start_region_text())
	assert_str(_state(sim, "proved").detail).is_empty()
	sim.http_request("PC-1", SQLI_URL)
	assert_bool(_state(sim, "proved").passed).is_true()


func test_once_proved_the_already_fixed_detail_never_shows() -> void:
	var sim: NetworkSim = _sim()
	sim.http_request("PC-1", SQLI_URL)
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	assert_bool(_state(sim, "proved").passed).is_true()
	assert_str(_state(sim, "proved").detail).is_empty()
