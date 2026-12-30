class_name TestM6RogueDhcp
extends GdUnitTestSuite
## The real `scenarios/m6_rogue_dhcp.json` (task 6.5): a home router at
## reception hands out addresses, and DHCP snooping on S1 stops it. Each test
## checks one step of the intended path or one known shortcut.

const PATH: String = "res://scenarios/m6_rogue_dhcp.json"
const FILE_ID: String = "m6_rogue_dhcp"
const SNOOP: Array[String] = ["ip dhcp snooping", "ip dhcp snooping vlan 10"]
const TRUST_R1: Array[String] = ["interface g0/1", "ip dhcp snooping trust"]
const ALL: Array[String] = ["lease_a", "lease_b", "intra_a", "intra_b", "printer", "only_r1_trusted"]

var _sim: NetworkSim


func before_test() -> void:
	_sim = NetworkSim.new()
	assert_array(_sim.load_scenario(_data(), FILE_ID).errors).is_empty()


# --- helpers ----------------------------------------------------------------


func _data() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	assert_bool(parsed is Dictionary).override_failure_message("scenario did not parse").is_true()
	return parsed


func _s1(lines: Array) -> void:
	var session: CliSession = _sim.open_session("S1")
	for line: String in ["enable", "configure terminal"] + lines:
		var r: CliResult = session.submit(line)
		assert_bool(r.ok).override_failure_message("'%s' -> %s" % [line, r.output]).is_true()


func _renew() -> void:
	for id: String in ["PC-A", "PC-B"]:
		_sim.open_session(id).submit("ipconfig /renew")


func _state(id: String) -> ObjectiveState:
	for s: ObjectiveState in _sim.objective_states():
		if s.id == id:
			return s
	fail("no objective %s" % id)
	return ObjectiveState.new()


## The objectives that have not passed, in file order.
func _open() -> Array[String]:
	var out: Array[String] = []
	for s: ObjectiveState in _sim.objective_states():
		if not s.passed:
			out.append(s.id)
	return out


func _lease_reason() -> String:
	return LeaseCheck.reason_name(_state("lease_a").lease_reason)


# --- shape ------------------------------------------------------------------


func test_shape() -> void:
	var data: Dictionary = _data()
	assert_str(data["id"]).is_equal(FILE_ID)
	assert_int(int(data["sequence"])).is_equal(6)
	assert_int(int(data["spare_cables"])).is_equal(0)
	for link: Dictionary in data["links"]:
		assert_bool(link.get("locked", false)).override_failure_message(str(link)).is_true()
	for dev: Dictionary in data["devices"]:
		if dev["type"] in ["host", "server"]:
			assert_bool(dev["config"].get("locked", false)).override_failure_message(dev["id"]).is_true()


func test_the_text_never_gives_away_a_password() -> void:
	var data: Dictionary = _data()
	var shown: String = data["briefing"] + data["debrief"] + str(data["hints"]) + str(data["objectives"])
	for dev: Dictionary in data["devices"]:
		for key: String in ["console_password", "enable_secret"]:
			if dev["config"].has(key):
				assert_str(shown).not_contains(dev["config"][key])


# --- the intended path ---------------------------------------------------------


func test_at_the_start_the_rogue_serves_the_pcs_and_nothing_passes() -> void:
	assert_array(_open()).is_equal(ALL)
	var text: String = _sim.open_session("PC-A").submit("ipconfig /all").output
	assert_str(text).contains(": 192.168.1.100(Preferred)").contains("DHCP Server . . . . . . . . . . . : 192.168.1.1")
	assert_str(_lease_reason()).is_equal("DHCP_WRONG_SERVER")
	assert_str(_state("lease_a").hint).contains("ipconfig /all")
	# The diagnosis is the player's: the HUD line must not name the culprit.
	assert_str(_state("lease_a").detail).is_equal("a renew now would not get it from R1")


func test_r1_can_be_read_without_its_secret_and_has_leased_nothing() -> void:
	var r1: CliSession = _sim.open_session("R1")
	var r: CliResult = r1.submit("show ip dhcp binding")
	assert_bool(r.ok).is_true()
	assert_str(r.output).not_contains("Automatic")


func test_each_step_of_the_fix_changes_the_hint_until_it_is_done() -> void:
	_s1(SNOOP)
	assert_str(_lease_reason()).is_equal("DHCP_BLOCKED")
	assert_str(_state("lease_a").hint).contains("Gi0/1")
	_s1(TRUST_R1)
	assert_str(_lease_reason()).is_equal("DHCP_STALE_LEASE")
	assert_str(_state("lease_a").hint).contains("ipconfig /renew")
	_sim.open_session("PC-A").submit("ipconfig /renew")
	assert_array(_open()).is_equal(["lease_b", "intra_b"])
	_sim.open_session("PC-B").submit("ipconfig /renew")
	assert_array(_open()).is_empty()


func test_the_order_of_the_commands_does_not_matter() -> void:
	_s1(TRUST_R1 + ["exit", "ip dhcp snooping vlan 10", "ip dhcp snooping"])
	_renew()
	assert_array(_open()).is_empty()


# --- shortcuts ----------------------------------------------------------------


func test_shutting_receptions_port_cuts_the_print_server_off() -> void:
	_s1(["interface fa0/5", "shutdown"])
	_renew()
	_s1(TRUST_R1)
	assert_array(_open()).is_equal(["printer"])
	assert_str(_state("printer").hint).contains("Fa0/5 has to stay up")


func test_moving_receptions_port_away_cuts_the_print_server_off() -> void:
	for lines: Array in [["switchport access vlan 1"], ["switchport mode trunk"]]:
		before_test()
		_s1(["interface fa0/5"] + lines)
		_renew()
		_s1(TRUST_R1)
		assert_array(_open()).override_failure_message(str(lines)).is_equal(["printer"])


func test_shut_renew_and_open_again_does_not_count() -> void:
	_s1(["interface fa0/5", "shutdown"])
	_renew()
	_s1(["interface fa0/5", "no shutdown"])
	_s1(TRUST_R1)
	# Everything works for now, but the next renew goes wrong again.
	assert_array(_open()).is_equal(["lease_a", "lease_b"])
	assert_str(_lease_reason()).is_equal("DHCP_WRONG_SERVER")


func test_moving_one_pc_away_from_the_rogue_is_not_enough() -> void:
	# R1 has one port on S1, so a VLAN without the rogue leaves someone behind.
	_s1(["vlan 20", "exit", "interface fa0/2", "switchport access vlan 20", "interface g0/1", "switchport access vlan 20"] + TRUST_R1)
	_renew()
	assert_array(_open()).contains(["lease_a", "intra_a"])


func test_addresses_cannot_be_typed_in() -> void:
	for id: String in ["PC-A", "PC-B"]:
		var r: CliResult = _sim.open_session(id).submit("ipconfig /set 192.168.10.30 255.255.255.0 192.168.10.1")
		assert_bool(r.ok).is_false()
	assert_array(_open()).is_equal(ALL)


func test_no_cable_can_be_unplugged() -> void:
	for link: Dictionary in _data()["links"]:
		for end: String in ["a", "b"]:
			assert_bool(_sim.disconnect_link(link[end]).ok).override_failure_message(link[end]).is_false()


func test_receptions_consoles_ask_for_a_password() -> void:
	for id: String in ["SW2", "HOME"]:
		var session: CliSession = _sim.open_session(id)
		for line: String in ["", "admin", "cisco", "enable", "show ip dhcp binding"]:
			session.submit(line)
			assert_str(session.prompt()).override_failure_message("%s after '%s'" % [id, line]).is_equal(CliSession.PASSWORD_PROMPT)


func test_r1_cannot_be_configured() -> void:
	var session: CliSession = _sim.open_session("R1")
	assert_bool(session.submit("configure terminal").ok).is_false()
	session.submit("enable")
	for guess: String in ["cisco", "CORE", "admin"]:
		session.submit(guess)
	assert_str(session.prompt()).is_equal("CORE>")


func test_trusting_too_much_does_not_count() -> void:
	for extra: String in ["fa0/5", "fa0/1"]:
		before_test()
		_s1(SNOOP + TRUST_R1 + ["interface " + extra, "ip dhcp snooping trust"])
		_renew()
		var want: Array = ["only_r1_trusted"]
		if extra == "fa0/5":
			want = ALL
		assert_array(_open()).override_failure_message(extra).is_equal(want)


func test_trust_without_snooping_does_nothing() -> void:
	for lines: Array in [[], ["ip dhcp snooping"], ["ip dhcp snooping vlan 10"], ["ip dhcp snooping", "ip dhcp snooping vlan 1"]]:
		before_test()
		_s1(lines + TRUST_R1)
		_renew()
		assert_array(_open()).override_failure_message(str(lines)).is_equal(["lease_a", "lease_b", "intra_a", "intra_b", "printer"])


func test_snooping_turned_off_again_loses_the_lease_objective() -> void:
	_s1(SNOOP + TRUST_R1)
	_sim.open_session("PC-A").submit("ipconfig /renew")
	_s1(["no ip dhcp snooping"])
	assert_array(_open()).contains(["lease_a"])
