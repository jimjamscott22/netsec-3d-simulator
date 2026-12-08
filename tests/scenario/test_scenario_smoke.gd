class_name TestScenarioSmoke
extends GdUnitTestSuite
## Smoke test for every file in `res://scenarios/` (task 1.20): it loads, at
## least one objective fails at the start, and after the file's own `solution`
## is applied every objective passes. A new scenario file is picked up
## automatically; there is nothing to register here.


func test_there_are_scenario_files_and_m1_is_one_of_them() -> void:
	# Guards against the folder scan silently finding nothing and passing vacuously.
	assert_array(ScenarioRunner.scenario_files()).contains(["m1_vlan_ping.json"])


func test_every_scenario_passes_the_smoke_test() -> void:
	var report: Array[String] = []
	for file_name: String in ScenarioRunner.scenario_files():
		var data: Dictionary = ScenarioRunner.read("%s/%s" % [ScenarioRunner.SCENARIO_DIR, file_name])
		if data.is_empty():
			report.append("%s: not a readable JSON object" % file_name)
			continue
		for problem: String in ScenarioRunner.smoke(data, ScenarioRunner.file_id(file_name)):
			report.append("%s: %s" % [file_name, problem])
	assert_array(report).is_empty()


# --- the `report` solution step (task 2.9) ----------------------------------------

const REPORT_FIXTURE: String = "res://tests/scenario/fixtures/valid_m2.json"


func _report_fixture(steps: Array) -> Dictionary:
	var data: Dictionary = ScenarioRunner.read(REPORT_FIXTURE)
	# The fixture's config objective already holds at the start; only reports are open.
	data["solution"] = steps
	return data


func test_report_steps_play_the_report_and_complete_the_mission() -> void:
	var data: Dictionary = _report_fixture([
		{"report": {"field": "attacker_ip", "value": "203.0.113.45"}},
		{"report": {"field": "attack_type", "value": "brute force"}},
		{"report": {"field": "compromised_user", "value": "deploy"}},
	])
	assert_array(ScenarioRunner.smoke(data, "m2_fixture")).is_empty()


func test_a_wrong_report_step_is_reported() -> void:
	var data: Dictionary = _report_fixture([
		{"report": {"field": "attacker_ip", "value": "198.51.100.7"}},
	])
	var problems: Array[String] = ScenarioRunner.smoke(data, "m2_fixture")
	assert_str("\n".join(PackedStringArray(problems))).contains("was not the right answer")


func test_a_refused_report_step_is_reported() -> void:
	var data: Dictionary = _report_fixture([
		{"report": {"field": "attacker_ip", "value": "not an ip"}},
	])
	var problems: Array[String] = ScenarioRunner.smoke(data, "m2_fixture")
	assert_str("\n".join(PackedStringArray(problems))).contains("refused (INVALID_VALUE)")


# --- the `patch` and `http` solution steps (task 3.8) ------------------------------

const M3: String = "res://scenarios/m3_web_patch.json"


func _m3(steps: Array) -> Dictionary:
	var data: Dictionary = ScenarioRunner.read(M3)
	data["solution"] = steps
	return data


func _problems(steps: Array) -> String:
	return "\n".join(PackedStringArray(ScenarioRunner.smoke(_m3(steps), "m3_web_patch")))


func test_m3_is_one_of_the_scenario_files() -> void:
	assert_array(ScenarioRunner.scenario_files()).contains(["m3_web_patch.json"])


func test_a_patch_step_that_is_not_a_fix_is_reported() -> void:
	assert_str(_problems([{"device": "WEB1", "patch": {"vuln": "sqli_login", "text": "  $res = $db->query($q);"}}])).contains(
		"solution[0]: patch sqli_login on WEB1 was saved but is not an accepted fix")


func test_a_patch_step_for_an_unknown_vuln_is_reported() -> void:
	# The validator already refuses this file, so replay it straight onto a loaded sim.
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(ScenarioRunner.read(M3), "m3_web_patch").errors).is_empty()
	var steps: Dictionary = {"solution": [{"device": "WEB1", "patch": {"vuln": "nope", "text": "x"}}]}
	assert_array(ScenarioRunner.apply_solution(sim, steps)).is_equal(["solution[0]: patch nope on WEB1 refused (no such vuln)"])


func test_an_http_step_that_gets_no_answer_is_reported() -> void:
	assert_str(_problems([{"device": "PC-1", "http": "http://10.0.10.5:8080/login.php"}])).contains(
		"solution[0]: http from PC-1 to 'http://10.0.10.5:8080/login.php' -> curl: (7) Failed to connect to 10.0.10.5 port 8080")


func test_a_solution_that_skips_the_retests_leaves_them_failing() -> void:
	var data: Dictionary = ScenarioRunner.read(M3)
	var steps: Array = data["solution"]
	var no_retest: Array = [steps[0], steps[1], steps[3], steps[4]]
	assert_str(_problems(no_retest)).contains("objectives still failing: sqli_retested, xss_proved, xss_fixed, xss_retested")
