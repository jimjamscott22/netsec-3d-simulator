class_name TestM7ArpSpoof
extends GdUnitTestSuite
## The real `scenarios/m7_arp_spoof.json` (task 7.4): a box at reception answers
## ARP for the gateway and the PCs, and Dynamic ARP Inspection on S1 stops it.
## Each test checks one step of the intended path or one known shortcut.

const PATH: String = "res://scenarios/m7_arp_spoof.json"
const FILE_ID: String = "m7_arp_spoof"
const INSPECT: Array[String] = ["ip arp inspection vlan 10"]
const TRUST_R1: Array[String] = ["interface g0/1", "ip arp inspection trust", "exit"]
const ALLOW_PRINT: Array[String] = [
	"arp access-list PRINT-ARP",
	"permit ip host 192.168.10.20 mac host 0200.0000.0005",
	"exit",
	"ip arp inspection filter PRINT-ARP vlan 10",
]
const ALL_ARP: Array[String] = ["gw_a", "gw_b", "back_a", "back_b"]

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


func _arp(id: String) -> String:
	return _sim.open_session(id).submit("arp -a").output


## `permit` lines for every device on the staff network as it is right now.
func _permit_everyone() -> Array:
	var out: Array = ["arp access-list ALL"]
	for pair: Array in [["192.168.10.22", "PC-A"], ["192.168.10.23", "PC-B"], ["192.168.10.20", "PRINT"]]:
		out.append("permit ip host %s mac host %s" % [pair[0], _sim.host_mac(pair[1]).replace(":", "").to_lower().insert(8, ".").insert(4, ".")])
	out.append_array(["exit", "ip arp inspection filter ALL vlan 10"])
	return out


# --- shape ------------------------------------------------------------------


func test_shape() -> void:
	var data: Dictionary = _data()
	assert_str(data["id"]).is_equal(FILE_ID)
	assert_int(int(data["sequence"])).is_equal(7)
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
			if dev.get("config", {}).has(key):
				assert_str(shown).not_contains(dev["config"][key])


# --- the intended path ---------------------------------------------------------


func test_at_the_start_everything_pings_and_arp_lies() -> void:
	assert_array(_open()).is_equal(ALL_ARP + ["only_r1_trusted"])
	var text: String = _arp("PC-A")
	var implant: String = _sim.host_mac("IMPLANT").to_upper().insert(10, "-").insert(8, "-").insert(6, "-").insert(4, "-").insert(2, "-")
	var gateway: int = 0
	for line: String in text.split("\n"):
		if line.contains(implant):
			gateway += 1
	# IMPLANT's own address and the gateway's share one MAC (and PC-B's too).
	assert_int(gateway).is_equal(3)
	assert_str(_state("gw_a").detail).is_equal("PC-A's ARP for R1 gets the wrong MAC")
	assert_str(_state("gw_a").hint).contains("arp -a")


func test_each_step_of_the_fix_changes_what_is_left() -> void:
	_s1(INSPECT)
	assert_str(ArpResult.reason_name(_state("gw_a").arp_reason)).is_equal("ARP_BLOCKED")
	assert_str(_state("gw_a").hint).contains("Gi0/1")
	_s1(TRUST_R1)
	assert_array(_open()).is_equal(["printer"])
	assert_str(_state("printer").hint).contains("show ip arp inspection log")
	var log_text: String = _sim.open_session("S1").submit("show ip arp inspection log").output
	assert_str(log_text).contains("0200.0000.0005").contains("192.168.10.20")
	_s1(ALLOW_PRINT)
	assert_array(_open()).is_empty()


func test_the_order_of_the_commands_does_not_matter() -> void:
	_s1(ALLOW_PRINT + TRUST_R1 + INSPECT)
	assert_array(_open()).is_empty()


# --- shortcuts ----------------------------------------------------------------


func test_shutting_receptions_port_cuts_the_print_server_off() -> void:
	_s1(["interface fa0/5", "shutdown"])
	assert_array(_open()).contains(["printer"])
	assert_str(_state("printer").hint).contains("Fa0/5 has to stay up")


func test_moving_receptions_port_away_cuts_the_print_server_off() -> void:
	for lines: Array in [["switchport access vlan 1"], ["switchport mode trunk"]]:
		before_test()
		_s1(["interface fa0/5"] + lines)
		assert_array(_open()).override_failure_message(str(lines)).contains(["printer"])


func test_trusting_receptions_port_lets_the_lies_in() -> void:
	_s1(INSPECT + TRUST_R1 + ["interface fa0/5", "ip arp inspection trust"])
	assert_array(_open()).is_equal(ALL_ARP + ["only_r1_trusted"])


func test_trusting_every_port_does_not_count() -> void:
	_s1(INSPECT)
	for port: String in ["g0/1", "fa0/1", "fa0/2", "fa0/5"]:
		_s1(["interface " + port, "ip arp inspection trust"])
	assert_array(_open()).is_equal(ALL_ARP + ["only_r1_trusted"])


func test_an_extra_trusted_pc_port_does_not_count() -> void:
	_s1(INSPECT + TRUST_R1 + ALLOW_PRINT + ["interface fa0/1", "ip arp inspection trust"])
	assert_array(_open()).is_equal(["only_r1_trusted"])


func test_allowing_the_boxs_own_mac_for_the_gateway_does_not_help() -> void:
	var mac: String = _sim.host_mac("IMPLANT").replace(":", "").insert(8, ".").insert(4, ".")
	_s1(INSPECT + TRUST_R1 + [
		"arp access-list OPEN", "permit ip host 192.168.10.1 mac host " + mac, "exit",
		"ip arp inspection filter OPEN vlan 10"])
	assert_array(_open()).contains(["gw_a", "gw_b"])


func test_protecting_only_the_pcs_leaves_the_replies_going_astray() -> void:
	# R1 learns PC addresses over Gi0/1's far side: a list on the PCs' ARP alone
	# is not enough while inspection is off.
	_s1(TRUST_R1 + ALLOW_PRINT)
	assert_array(_open()).is_equal(ALL_ARP)


func test_turning_snooping_off_after_listing_the_pcs_does_not_count() -> void:
	_s1(INSPECT + TRUST_R1 + _permit_everyone() + ["no ip dhcp snooping"])
	assert_array(_open()).is_equal(["snooping_on"])
	_s1(["ip dhcp snooping", "no ip dhcp snooping vlan 10"])
	assert_array(_open()).is_equal(["snooping_vlan"])


func test_moving_the_whole_office_to_another_vlan_does_not_count() -> void:
	# Snooping would still "be on for VLAN 10", protecting a VLAN nobody is in.
	var lines: Array = ["vlan 20", "exit"]
	for port: String in ["g0/1", "fa0/1", "fa0/2", "fa0/5"]:
		lines.append_array(["interface " + port, "switchport access vlan 20", "exit"])
	var listed: Array = _permit_everyone()
	listed[-1] = "ip arp inspection filter ALL vlan 20"
	_s1(lines + ["ip arp inspection vlan 20"] + TRUST_R1 + listed)
	assert_array(_open()).is_equal(["reception_vlan"])


func test_addresses_cannot_be_typed_in() -> void:
	for id: String in ["PC-A", "PC-B"]:
		var r: CliResult = _sim.open_session(id).submit("ipconfig /set 192.168.10.30 255.255.255.0 192.168.10.1")
		assert_bool(r.ok).is_false()


func test_renewing_does_not_shake_the_box_off() -> void:
	for id: String in ["PC-A", "PC-B"]:
		var session: CliSession = _sim.open_session(id)
		session.submit("ipconfig /release")
		session.submit("ipconfig /renew")
	assert_array(_open()).is_equal(ALL_ARP + ["only_r1_trusted"])


func test_no_cable_can_be_unplugged() -> void:
	for link: Dictionary in _data()["links"]:
		for end: String in ["a", "b"]:
			assert_bool(_sim.disconnect_link(link[end]).ok).override_failure_message(link[end]).is_false()


func test_receptions_switch_asks_for_a_password() -> void:
	var session: CliSession = _sim.open_session("SW2")
	for line: String in ["", "admin", "cisco", "enable", "show ip arp inspection"]:
		session.submit(line)
		assert_str(session.prompt()).override_failure_message("after '%s'" % line).is_equal(CliSession.PASSWORD_PROMPT)


func test_the_box_can_be_looked_at_but_not_changed() -> void:
	var session: CliSession = _sim.open_session("IMPLANT")
	for line: String in ["ls", "ipconfig /release", "shutdown", "service http stop", "help"]:
		session.submit(line)
	assert_array(_open()).is_equal(ALL_ARP + ["only_r1_trusted"])


func test_r1_cannot_be_configured() -> void:
	var session: CliSession = _sim.open_session("R1")
	assert_bool(session.submit("configure terminal").ok).is_false()
	session.submit("enable")
	for guess: String in ["cisco", "CORE", "admin"]:
		session.submit(guess)
	assert_str(session.prompt()).is_equal("CORE>")


func test_trunking_every_port_into_another_vlan_does_not_count() -> void:
	# A trunk keeps `access_vlan` 10 while its untagged frames land in VLAN 1.
	var lines: Array = []
	for port: String in ["g0/1", "fa0/1", "fa0/2", "fa0/5"]:
		lines.append_array(["interface " + port, "switchport mode trunk", "exit"])
	var listed: Array = _permit_everyone()
	listed[-1] = "ip arp inspection filter ALL vlan 1"
	_s1(lines + ["ip arp inspection vlan 1"] + TRUST_R1 + listed)
	assert_array(_open()).is_equal(["reception_vlan"])


func test_moving_dhcp_trust_to_receptions_port_does_not_count() -> void:
	_s1(INSPECT + TRUST_R1 + ALLOW_PRINT)
	_s1(["interface fa0/5", "ip dhcp snooping trust", "interface g0/1", "no ip dhcp snooping trust"])
	assert_array(_open()).is_equal(["snooping_trust"])
