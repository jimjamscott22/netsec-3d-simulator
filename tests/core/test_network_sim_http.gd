class_name TestNetworkSimHttp
extends GdUnitTestSuite
## NetworkSim.http_request, the HTTP log, vuln_patched and `http_requested`
## (task 3.4, SPEC §7.6).

const O := HttpResult.Outcome
const R := PingResult.FailReason
const LOGIN: String = "/var/www/login.php"
const SEARCH: String = "/var/www/search.php"
const LOGIN_TEXT: String = "<?php\nfunction check_login($db) {\n  $user = $_POST['user'];\n  $q = \"SELECT * FROM users WHERE name = '\" . $user . \"'\";\n  $res = $db->query($q);\n  return $res->fetch();\n}\n"
const SEARCH_TEXT: String = "<?php\nfunction search() {\n  $q = $_GET['q'];\n  echo \"<p>Results for \" . $q . \"</p>\";\n}\n"
const SQLI_ACCEPT: String = "\\$res=\\$db->prepare\\(([\"'])SELECT \\* FROM users WHERE name = \\?\\1\\);\\$res->execute\\((\\[\\$user\\]|array\\(\\$user\\))\\);"
const SQLI_FIX: String = "  $res = $db->prepare(\"SELECT * FROM users WHERE name = ?\");\n  $res->execute([$user]);"
const XSS_ACCEPT: String = "echo\"<p>Results for \"\\.htmlspecialchars\\(\\$q(,ENT_QUOTES)?\\)\\.\"</p>\";"
const XSS_FIX: String = "  echo \"<p>Results for \" . htmlspecialchars($q) . \"</p>\";"
const SQLI_URL: String = "http://192.168.10.5/login.php?user=' OR '1'='1"
const SQLI_ENCODED: String = "http://192.168.10.5/login.php?user=%27%20OR%20%271%27%3D%271"
const XSS_URL: String = "http://192.168.10.5/search.php?q=%3Cscript%3Ealert(1)%3C%2Fscript%3E"

var _signals: Array = []


func _vuln(id: String, file: String, first: int, last: int, route: String, accept: String, exploit: Dictionary) -> Vuln:
	var v := Vuln.new(id, file, first, last)
	v.service = "http"
	v.route = route
	v.accept.assign([accept])
	v.exploit = exploit
	return v


## TopoBuilder.stick() plus WEB1 (192.168.10.5, VLAN 10, the same subnet as
## PC-A; PC-B reaches it through R1) running http on port 80 with a SQLi and an
## XSS vuln.
func _topo() -> TopoBuilder:
	var t := TopoBuilder.stick()
	var web: Server = t.add("server", "WEB1")
	web.services = [{"id": "http", "port": 80, "root": "/var/www"}]
	t.cable("WEB1:Ethernet0", "S1:FastEthernet0/3")
	t.access("S1:FastEthernet0/3", 10)
	t.set_host("WEB1", "192.168.10.5", "255.255.255.0", "192.168.10.1")
	var sim: NetworkSim = t.sim
	assert_bool(sim.add_source_file("WEB1", LOGIN, LOGIN_TEXT)).is_true()
	assert_bool(sim.add_source_file("WEB1", SEARCH, SEARCH_TEXT)).is_true()
	assert_bool(sim.add_vuln("WEB1", _vuln("sqli_login", LOGIN, 4, 5, "/login.php", SQLI_ACCEPT, {
		"param": "user", "payload": "' OR '1'='1",
		"vulnerable_body": "Welcome, admin!", "patched_body": "Login failed.",
	}))).is_true()
	assert_bool(sim.add_vuln("WEB1", _vuln("xss_search", SEARCH, 4, 4, "/search.php", XSS_ACCEPT, {
		"param": "q", "payload": "<script>alert(1)</script>",
		"vulnerable_body": "<p>Results for <script>alert(1)</script></p>",
		"patched_body": "<p>Results for &lt;script&gt;alert(1)&lt;/script&gt;</p>",
	}))).is_true()
	_signals.clear()
	sim.events.http_requested.connect(func(src: String, vuln: String, outcome: int) -> void:
		_signals.append([src, vuln, outcome]))
	return t


func _assert_entry(entry: HttpLogEntry, src: String, dst: String, vuln: String, rev: int, outcome: O) -> void:
	assert_str(entry.src_id).is_equal(src)
	assert_str(entry.dst_device).is_equal(dst)
	assert_str(entry.vuln_id).is_equal(vuln)
	assert_int(entry.patch_rev).is_equal(rev)
	assert_str(HttpResult.outcome_name(entry.outcome)).is_equal(HttpResult.outcome_name(outcome))


# --- responses -------------------------------------------------------------------


func test_a_normal_request_gets_the_routes_page() -> void:
	var sim: NetworkSim = _topo().sim
	var r: HttpResult = sim.http_request("PC-A", "http://192.168.10.5/login.php?user=bob")
	assert_bool(r.ok()).is_true()
	assert_int(r.outcome).is_equal(O.NORMAL)
	assert_int(r.status).is_equal(200)
	assert_str(r.body).is_equal(HttpResult.normal_page("/login.php"))
	assert_str(r.error).is_empty()
	assert_str(r.dst_device).is_equal("WEB1")
	assert_str(r.vuln_id).is_empty()


func test_the_exploit_gets_the_vulnerable_body_until_patched() -> void:
	var sim: NetworkSim = _topo().sim
	var r: HttpResult = sim.http_request("PC-A", SQLI_URL)
	assert_int(r.outcome).is_equal(O.VULNERABLE)
	assert_str(r.body).is_equal("Welcome, admin!")
	assert_str(r.vuln_id).is_equal("sqli_login")
	assert_bool(sim.vuln_patched("WEB1", "sqli_login")).is_false()
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	assert_bool(sim.vuln_patched("WEB1", "sqli_login")).is_true()
	r = sim.http_request("PC-A", SQLI_URL)
	assert_int(r.outcome).is_equal(O.PATCHED)
	assert_str(r.body).is_equal("Login failed.")
	assert_str(r.vuln_id).is_equal("sqli_login")


func test_a_rejected_patch_stays_vulnerable() -> void:
	var sim: NetworkSim = _topo().sim
	sim.write_patch("WEB1", "sqli_login", "")
	assert_bool(sim.vuln_patched("WEB1", "sqli_login")).is_false()
	assert_int(sim.http_request("PC-A", SQLI_URL).outcome).is_equal(O.VULNERABLE)


func test_raw_and_percent_encoded_payloads_match_the_same_way() -> void:
	var sim: NetworkSim = _topo().sim
	assert_int(sim.http_request("PC-A", SQLI_URL).outcome).is_equal(O.VULNERABLE)
	assert_int(sim.http_request("PC-A", SQLI_ENCODED).outcome).is_equal(O.VULNERABLE)
	assert_int(sim.http_request("PC-A", "http://192.168.10.5/login.php?user=%27+OR+%271%27%3D%271").outcome).is_equal(O.VULNERABLE)
	# Surrounding spaces are trimmed; anything else is a different value.
	assert_int(sim.http_request("PC-A", "http://192.168.10.5/login.php?user=+%27+OR+%271%27%3D%271+").outcome).is_equal(O.VULNERABLE)
	assert_int(sim.http_request("PC-A", "http://192.168.10.5/login.php?user=' OR '1'='2").outcome).is_equal(O.NORMAL)


func test_a_raw_payload_holding_a_url_still_reaches_the_server() -> void:
	var sim: NetworkSim = _topo().sim
	var r: HttpResult = sim.http_request("PC-A", "192.168.10.5/search.php?q=http://evil.test")
	assert_int(r.outcome).is_equal(O.NORMAL)
	assert_str(r.dst_device).is_equal("WEB1")


func test_each_vuln_is_matched_on_its_own_route_and_param() -> void:
	var sim: NetworkSim = _topo().sim
	var xss: HttpResult = sim.http_request("PC-A", XSS_URL)
	assert_int(xss.outcome).is_equal(O.VULNERABLE)
	assert_str(xss.vuln_id).is_equal("xss_search")
	# The SQLi payload on the search page, or in the wrong param, is just a request.
	assert_int(sim.http_request("PC-A", "http://192.168.10.5/search.php?user=' OR '1'='1").outcome).is_equal(O.NORMAL)
	assert_int(sim.http_request("PC-A", "http://192.168.10.5/login.php?name=' OR '1'='1").outcome).is_equal(O.NORMAL)
	# Patching one vuln leaves the other vulnerable.
	sim.write_patch("WEB1", "xss_search", XSS_FIX)
	assert_int(sim.http_request("PC-A", XSS_URL).outcome).is_equal(O.PATCHED)
	assert_int(sim.http_request("PC-A", SQLI_URL).outcome).is_equal(O.VULNERABLE)


func test_a_routed_request_reaches_the_server() -> void:
	var sim: NetworkSim = _topo().sim
	var r: HttpResult = sim.http_request("PC-B", SQLI_URL)
	assert_int(r.outcome).is_equal(O.VULNERABLE)
	assert_str(r.dst_device).is_equal("WEB1")


# --- errors ----------------------------------------------------------------------


func test_every_ping_fail_reason_maps_to_a_curl_error() -> void:
	var ip: String = "10.0.10.5"
	var expected: Dictionary = {
		R.NO_IP: "curl: (7) Failed to connect to 10.0.10.5 port 80: Network is unreachable",
		R.NO_GATEWAY: "curl: (7) Failed to connect to 10.0.10.5 port 80: Network is unreachable",
		R.WRONG_SUBNET: "curl: (7) Failed to connect to 10.0.10.5 port 80: Network is unreachable",
		R.NO_ROUTE: "curl: (7) Failed to connect to 10.0.10.5 port 80: No route to host",
		R.ACL_DENIED: "curl: (7) Failed to connect to 10.0.10.5 port 80: No route to host",
		R.NO_LINK: "curl: (28) Failed to connect to 10.0.10.5 port 80: Connection timed out",
		R.ADMIN_DOWN: "curl: (28) Failed to connect to 10.0.10.5 port 80: Connection timed out",
		R.VLAN_MISMATCH: "curl: (28) Failed to connect to 10.0.10.5 port 80: Connection timed out",
		R.HOST_UNREACHABLE: "curl: (28) Failed to connect to 10.0.10.5 port 80: Connection timed out",
		R.ARP_BLOCKED: "curl: (28) Failed to connect to 10.0.10.5 port 80: Connection timed out",
	}
	for reason: int in R.values():
		if reason == R.NONE:
			continue
		assert_bool(expected.has(reason)).override_failure_message(
			"no curl error listed for %s" % PingResult.reason_name(reason)
		).is_true()
		assert_str(HttpResult.unreachable_error(reason, ip, 80)).is_equal(expected[reason])


func test_an_unreachable_server_gives_the_ping_reason_and_is_logged() -> void:
	var t: TopoBuilder = _topo()
	t.sim.disconnect_link("WEB1:Ethernet0")
	var r: HttpResult = t.sim.http_request("PC-A", SQLI_URL)
	assert_bool(r.ok()).is_false()
	assert_int(r.status).is_equal(0)
	assert_str(PingResult.reason_name(r.fail_reason)).is_equal("NO_LINK")
	assert_str(r.error).is_equal("curl: (28) Failed to connect to 192.168.10.5 port 80: Connection timed out")
	assert_str(r.dst_device).is_equal("WEB1")
	assert_str(r.vuln_id).is_empty()
	_assert_entry(t.sim.http_log()[0], "PC-A", "WEB1", "", -1, O.ERROR)


func test_no_gateway_and_no_route() -> void:
	var t: TopoBuilder = _topo()
	t.set_host("PC-B", "192.168.20.10", "255.255.255.0", "")
	var r: HttpResult = t.sim.http_request("PC-B", SQLI_URL)
	assert_str(PingResult.reason_name(r.fail_reason)).is_equal("NO_GATEWAY")
	assert_str(r.error).ends_with("Network is unreachable")
	r = t.sim.http_request("PC-A", "http://172.16.0.9/")
	assert_str(PingResult.reason_name(r.fail_reason)).is_equal("NO_ROUTE")
	assert_str(r.error).is_equal("curl: (7) Failed to connect to 172.16.0.9 port 80: No route to host")
	assert_str(r.dst_device).is_empty()


func test_no_service_on_the_port_is_refused() -> void:
	var sim: NetworkSim = _topo().sim
	var r: HttpResult = sim.http_request("PC-A", "http://192.168.10.5:8080/login.php")
	assert_bool(r.ok()).is_false()
	assert_str(r.error).is_equal("curl: (7) Failed to connect to 192.168.10.5 port 8080: Connection refused")
	assert_str(r.dst_device).is_equal("WEB1")
	assert_str(PingResult.reason_name(r.fail_reason)).is_equal("NONE")


func test_a_reachable_device_that_is_not_a_server_refuses() -> void:
	var sim: NetworkSim = _topo().sim
	var r: HttpResult = sim.http_request("PC-A", "http://192.168.20.10/")
	assert_str(r.error).is_equal("curl: (7) Failed to connect to 192.168.20.10 port 80: Connection refused")
	assert_str(r.dst_device).is_equal("PC-B")
	r = sim.http_request("PC-A", "http://192.168.10.1/")
	assert_str(r.error).ends_with("Connection refused")
	assert_str(r.dst_device).is_equal("R1")


func test_bad_urls_are_curl_errors_and_are_logged() -> void:
	var sim: NetworkSim = _topo().sim
	assert_str(sim.http_request("PC-A", "https://192.168.10.5/").error).is_equal('curl: (1) Protocol "https" not supported')
	assert_str(sim.http_request("PC-A", "").error).is_equal("curl: (3) URL rejected: No host part in the URL")
	assert_str(sim.http_request("PC-A", "192.168.10.5:99999/").error).is_equal(
		"curl: (3) URL rejected: Port number was not a decimal number between 0 and 65535"
	)
	assert_str(sim.http_request("PC-A", "http://web1/login.php").error).is_equal("curl: (6) Could not resolve host: web1")
	var log: Array[HttpLogEntry] = sim.http_log()
	assert_int(log.size()).is_equal(4)
	for entry in log:
		_assert_entry(entry, "PC-A", "", "", -1, O.ERROR)


func test_a_source_that_cannot_run_curl_is_refused_and_not_logged() -> void:
	var sim: NetworkSim = _topo().sim
	assert_bool(sim.http_request("R1", SQLI_URL).ok()).is_false()
	assert_bool(sim.http_request("NOPE", SQLI_URL).ok()).is_false()
	assert_array(sim.http_log()).is_empty()
	assert_array(_signals).is_empty()


# --- the log and the signal --------------------------------------------------------


func test_each_request_is_logged_with_its_target_and_outcome() -> void:
	var sim: NetworkSim = _topo().sim
	sim.http_request("PC-A", SQLI_URL)
	sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	sim.http_request("PC-B", SQLI_ENCODED)
	sim.http_request("PC-A", "http://192.168.10.5/")
	sim.http_request("PC-A", XSS_URL)
	var log: Array[HttpLogEntry] = sim.http_log()
	assert_int(log.size()).is_equal(4)
	_assert_entry(log[0], "PC-A", "WEB1", "sqli_login", 0, O.VULNERABLE)
	_assert_entry(log[1], "PC-B", "WEB1", "sqli_login", 1, O.PATCHED)
	_assert_entry(log[2], "PC-A", "WEB1", "", -1, O.NORMAL)
	_assert_entry(log[3], "PC-A", "WEB1", "xss_search", 0, O.VULNERABLE)
	assert_array(_signals).is_equal([
		["PC-A", "sqli_login", O.VULNERABLE],
		["PC-B", "sqli_login", O.PATCHED],
		["PC-A", "", O.NORMAL],
		["PC-A", "xss_search", O.VULNERABLE],
	])


func test_the_log_is_handed_out_as_copies() -> void:
	var sim: NetworkSim = _topo().sim
	sim.http_request("PC-A", SQLI_URL)
	sim.http_log()[0].outcome = O.PATCHED
	sim.http_log().clear()
	assert_int(sim.http_log().size()).is_equal(1)
	assert_int(sim.http_log()[0].outcome).is_equal(O.VULNERABLE)


func test_loading_a_scenario_clears_the_log() -> void:
	var sim := NetworkSim.new()
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://tests/scenario/fixtures/valid_m3.json"))
	assert_bool(sim.load_scenario(data, "m3_fixture").ok).is_true()
	sim.http_request("PC-1", "http://10.0.10.5/")
	assert_int(sim.http_log().size()).is_equal(1)
	assert_bool(sim.load_scenario(data, "m3_fixture").ok).is_true()
	assert_array(sim.http_log()).is_empty()


func test_vuln_patched_is_false_for_unknown_devices_and_vulns() -> void:
	var sim: NetworkSim = _topo().sim
	assert_bool(sim.vuln_patched("WEB1", "nope")).is_false()
	assert_bool(sim.vuln_patched("PC-A", "sqli_login")).is_false()
	assert_bool(sim.vuln_patched("NOPE", "sqli_login")).is_false()
