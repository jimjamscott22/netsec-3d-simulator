class_name TestValidatorM3Objectives
extends GdUnitTestSuite
## Validator rules for `vuln_patched` and `exploit_test` objectives (task 3.5).
## Each test adds one objective to the known-good M3 fixture and asserts the
## exact error list.

const FIXTURE: String = "res://tests/scenario/fixtures/valid_m3.json"
const FILE_ID: String = "m3_fixture"
const OBJ: String = "objectives[1]"


func _load() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	assert_bool(parsed is Dictionary).override_failure_message("fixture did not parse").is_true()
	return parsed


func _patched(overrides: Dictionary = {}) -> Dictionary:
	var obj: Dictionary = {
		"id": "fixed", "type": "vuln_patched", "device": "WEB1", "vuln": "sqli_login",
		"description": "Patch the login page",
	}
	obj.merge(overrides, true)
	return obj


func _exploit(overrides: Dictionary = {}) -> Dictionary:
	var obj: Dictionary = {
		"id": "proved", "type": "exploit_test", "from": "PC-1", "device": "WEB1",
		"vuln": "sqli_login", "expect": "vulnerable", "description": "Prove the SQL injection",
	}
	obj.merge(overrides, true)
	return obj


## Validates the fixture with `obj` added as objectives[1], after `edit`.
func _with(obj: Dictionary, edit: Callable = Callable()) -> Array[String]:
	var d: Dictionary = _load()
	(d["objectives"] as Array).append(obj)
	if edit.is_valid():
		edit.call(d)
	return ScenarioValidator.validate(d, FILE_ID)


func _without(obj: Dictionary, key: String) -> Array[String]:
	obj.erase(key)
	return _with(obj)


func test_valid_objectives() -> void:
	assert_array(_with(_patched())).is_empty()
	assert_array(_with(_patched({"vuln": "xss_search", "order": 2}))).is_empty()
	assert_array(_with(_exploit())).is_empty()
	assert_array(_with(_exploit({"expect": "patched", "vuln": "xss_search"}))).is_empty()


func test_every_param_is_required() -> void:
	for key: String in ["device", "vuln"]:
		assert_array(_without(_patched(), key)).override_failure_message(key).is_equal(["%s.%s: required" % [OBJ, key]])
	for key: String in ["from", "device", "vuln", "expect"]:
		assert_array(_without(_exploit(), key)).override_failure_message(key).is_equal(["%s.%s: required" % [OBJ, key]])


func test_unknown_keys() -> void:
	assert_array(_with(_patched({"from": "PC-1"}))).is_equal(["%s.from: unknown key" % OBJ])
	assert_array(_with(_exploit({"equals": true}))).is_equal(["%s.equals: unknown key" % OBJ])


func test_device_must_be_a_known_server() -> void:
	assert_array(_with(_patched({"device": "WEB9"}))).is_equal(['%s.device: unknown device "WEB9"' % OBJ])
	assert_array(_with(_patched({"device": "PC-1"}))).is_equal(["%s.device: must be a server (only servers have vulns)" % OBJ])
	assert_array(_with(_exploit({"device": 3}))).is_equal(["%s.device: must be a device id" % OBJ])


func test_vuln_must_be_one_of_that_servers_vulns() -> void:
	assert_array(_with(_patched({"vuln": "rce_upload"}))).is_equal(['%s.vuln: unknown vuln "rce_upload" on server "WEB1"' % OBJ])
	assert_array(_with(_exploit({"vuln": "nope"}))).is_equal(['%s.vuln: unknown vuln "nope" on server "WEB1"' % OBJ])
	assert_array(_with(_patched({"vuln": 7}))).is_equal(["%s.vuln: must be a vuln id" % OBJ])
	assert_array(_with(_patched({"vuln": ""}))).is_equal(["%s.vuln: must be a vuln id" % OBJ])


func test_a_vuln_on_another_server_is_unknown_here() -> void:
	var add_web2: Callable = func(d: Dictionary) -> void:
		var web2: Dictionary = (d["devices"][0] as Dictionary).duplicate(true)
		web2["id"] = "WEB2"
		web2["slot"] = 2
		web2["config"]["ip"] = "10.0.10.6"
		(web2["config"]["vulns"] as Array).remove_at(0)
		(d["devices"] as Array).append(web2)
	assert_array(_with(_patched({"device": "WEB2", "vuln": "xss_search"}), add_web2)).is_empty()
	assert_array(_with(_patched({"device": "WEB2"}), add_web2)).is_equal(['%s.vuln: unknown vuln "sqli_login" on server "WEB2"' % OBJ])


func test_a_server_with_no_vulns_has_none_to_name() -> void:
	var strip: Callable = func(d: Dictionary) -> void: d["devices"][0]["config"].erase("vulns")
	assert_array(_with(_patched(), strip)).is_equal(['%s.vuln: unknown vuln "sqli_login" on server "WEB1"' % OBJ])


func test_a_broken_vuln_list_is_not_flagged_again() -> void:
	# The vuln list itself is reported; the objective naming a vuln in it is not.
	var not_a_list: Callable = func(d: Dictionary) -> void: d["devices"][0]["config"]["vulns"] = "oops"
	assert_array(_with(_patched(), not_a_list)).is_equal(["devices[0].config.vulns: must be an array"])
	var bad_id: Callable = func(d: Dictionary) -> void: d["devices"][0]["config"]["vulns"][0]["id"] = "Bad Id"
	var errors: Array[String] = _with(_patched(), bad_id)
	assert_bool(errors.any(func(e: String) -> bool: return e.begins_with(OBJ))).is_false()
	assert_bool(errors.has("devices[0].config.vulns[0].id: must be snake_case (lowercase letters, digits and underscores, starting with a letter)")).is_true()


func test_from_must_be_a_pc() -> void:
	assert_array(_with(_exploit({"from": "WEB1"}))).is_equal(["%s.from: must be a PC (curl runs on the PC shell)" % OBJ])
	assert_array(_with(_exploit({"from": "PC-9"}))).is_equal(['%s.from: unknown device "PC-9"' % OBJ])


func test_expect() -> void:
	for bad: Variant in ["fixed", "Vulnerable", 1, null]:
		assert_array(_with(_exploit({"expect": bad}))).override_failure_message(str(bad)).is_equal(
			["%s.expect: must be one of vulnerable, patched" % OBJ]
		)
