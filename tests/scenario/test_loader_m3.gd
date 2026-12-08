class_name TestScenarioLoaderM3
extends GdUnitTestSuite
## Loads the known-good M3 fixture through NetworkSim.load_scenario and checks
## that server files, services and vulns are installed (task 3.3), and that
## nothing hidden reaches the views.

const FIXTURE: String = "res://tests/scenario/fixtures/valid_m3.json"
const FILE_ID: String = "m3_fixture"
const LOGIN: String = "/var/www/login.php"
const SEARCH: String = "/var/www/search.php"


func _data() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	assert_bool(parsed is Dictionary).override_failure_message("fixture did not parse").is_true()
	return parsed


func _loaded() -> NetworkSim:
	var sim := NetworkSim.new()
	var result: LoadResult = sim.load_scenario(_data(), FILE_ID)
	assert_array(result.errors).is_empty()
	assert_bool(result.ok).is_true()
	return sim


func test_files_load_with_their_text() -> void:
	var sim := _loaded()
	var data: Dictionary = _data()
	var files: Dictionary = data["devices"][0]["config"]["files"]
	assert_array(sim.source_paths("WEB1")).is_equal([LOGIN, SEARCH])
	assert_str(sim.read_file("WEB1", LOGIN)).is_equal(files[LOGIN])
	assert_str(sim.read_file("WEB1", SEARCH)).is_equal(files[SEARCH])
	assert_array(sim.source_paths("PC-1")).is_empty()


func test_each_vuln_marks_its_region() -> void:
	var sim := _loaded()
	var login: Array[PatchView] = sim.patch_views("WEB1", LOGIN)
	assert_array(login).has_size(1)
	assert_str(login[0].vuln_id()).is_equal("sqli_login")
	assert_int(login[0].first_line()).is_equal(4)
	assert_int(login[0].last_line()).is_equal(5)
	var search: Array[PatchView] = sim.patch_views("WEB1", SEARCH)
	assert_str(search[0].vuln_id()).is_equal("xss_search")
	assert_int(search[0].first_line()).is_equal(4)
	assert_int(search[0].last_line()).is_equal(4)
	assert_int(sim.patch_rev("WEB1", "sqli_login")).is_equal(0)


func test_vulns_carry_their_hidden_metadata() -> void:
	var server: Server = _loaded().get_device("WEB1") as Server
	var v: Vuln = server.vuln("sqli_login")
	assert_str(v.kind).is_equal("sqli")
	assert_str(v.service).is_equal("http")
	assert_str(v.route).is_equal("/login.php")
	assert_array(v.accept).has_size(1)
	assert_str(v.exploit["payload"]).is_equal("' OR '1'='1")
	assert_array(server.vulns.map(func(x: Vuln) -> String: return x.id)).is_equal(["sqli_login", "xss_search"])


func test_a_correct_patch_is_accepted_after_load() -> void:
	var sim := _loaded()
	var v: Vuln = (sim.get_device("WEB1") as Server).vuln("sqli_login")
	assert_bool(sim.write_patch("WEB1", "sqli_login", v.accept_fixtures[0])).is_true()
	var region: String = (sim.get_device("WEB1") as Server).files[LOGIN].region_text()
	assert_bool(PatchMatcher.is_accepted(region, v.accept)).is_true()


func test_services_reach_the_device_view() -> void:
	var view: DeviceView = _loaded().device_view("WEB1")
	assert_array(view.services()).is_equal([{"id": "http", "port": 80, "root": "/var/www"}])


func test_logs_and_source_files_live_side_by_side() -> void:
	var sim := _loaded()
	assert_array(sim.log_paths("WEB1")).is_equal(["/var/log/nginx/access.log"])
	assert_array(sim.source_paths("WEB1")).has_size(2)


func test_reloading_replaces_the_files_and_patch_state() -> void:
	var sim := _loaded()
	sim.write_patch("WEB1", "sqli_login", "x")
	assert_bool(sim.load_scenario(_data(), FILE_ID).ok).is_true()
	assert_int(sim.patch_rev("WEB1", "sqli_login")).is_equal(0)
	assert_str(sim.read_file("WEB1", LOGIN)).is_equal(_data()["devices"][0]["config"]["files"][LOGIN])


func test_debrief_fields_load_and_default_to_empty() -> void:
	var data: Dictionary = _data()
	var sqli: Dictionary = data["devices"][0]["config"]["vulns"][0]
	sqli["explain"] = "Why it broke."
	sqli["learn_more"] = [{"label": "OWASP", "url": "https://owasp.org/"}]
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(data, "m3_fixture").errors).is_empty()
	var server: Server = sim.get_device("WEB1") as Server
	assert_str(server.vuln("sqli_login").explain).is_equal("Why it broke.")
	assert_array(server.vuln("sqli_login").learn_more).is_equal([{"label": "OWASP", "url": "https://owasp.org/"}])
	assert_str(server.vuln("xss_search").explain).is_empty()
	assert_array(server.vuln("xss_search").learn_more).is_empty()
