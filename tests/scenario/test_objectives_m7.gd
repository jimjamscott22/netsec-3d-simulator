class_name TestObjectivesM7
extends GdUnitTestSuite
## The `arp_entry` objective, `config` paths under `arp_inspection` and M7's
## scenario keys (task 7.3). MACs in id order: IMPLANT 1, PC-A 2, PRINT 3.

const FIXTURE: String = "res://tests/scenario/fixtures/valid_m7.json"
const FILE_ID: String = "m7_arp_spoof"
const UPLINK: String = "S1:GigabitEthernet0/1"

var _sim: NetworkSim


func before_test() -> void:
	_sim = _load(_data())


func _data() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))


func _load(data: Dictionary) -> NetworkSim:
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(data, FILE_ID).errors).is_empty()
	return sim


func _inspect(trust: bool = true) -> void:
	_sim.set_arp_inspection_vlan("S1", 10, true)
	if trust:
		_sim.set_arp_trust(UPLINK, true)


func _assert_arp(index: int, reason: String, hint: String, detail: String) -> void:
	var s: ObjectiveState = _sim.objective_states()[index]
	assert_int(s.type).is_equal(ObjectiveState.Type.ARP_ENTRY)
	assert_str(ArpResult.reason_name(s.arp_reason)).is_equal(reason)
	assert_bool(s.passed).is_equal(reason == "ARP_NONE")
	assert_str(s.hint).is_equal(hint)
	assert_str(s.detail).is_equal(detail)


func _passed() -> Dictionary:
	var out: Dictionary = {}
	for s: ObjectiveState in _sim.objective_states():
		out[s.id] = s.passed
	return out


func test_loader_starts_snooping_with_a_full_binding_table() -> void:
	var sw: Switch = _sim.get_device("S1")
	assert_bool(sw.snoops(10)).is_true()
	assert_bool(_sim.interface_at(UPLINK).dhcp_trusted).is_true()
	assert_array(sw.snooping_bindings.keys()).contains_exactly_in_any_order(["IMPLANT", "PC-A"])
	assert_array((_sim.get_device("IMPLANT") as Host).arp_spoof).is_equal(["R1", "PC-A"])


func test_spoofed_at_the_start() -> void:
	_assert_arp(0, "ARP_SPOOFED", "spoofed hint", "PC-A's ARP for R1 gets the wrong MAC")
	_assert_arp(1, "ARP_SPOOFED", "spoofed hint", "R1's ARP for PC-A gets the wrong MAC")


func test_blocked_when_inspection_trusts_nothing() -> void:
	_inspect(false)
	_assert_arp(0, "ARP_BLOCKED", "blocked hint", "a switch drops the ARP between PC-A and R1")


func test_no_answer_when_the_path_is_cut() -> void:
	_sim.set_admin_up(UPLINK, false)
	_assert_arp(0, "ARP_NO_ANSWER", "no answer hint", "PC-A gets no ARP answer for R1")


func test_no_answer_when_the_pc_has_no_address() -> void:
	_sim.dhcp_release("PC-A")
	_assert_arp(1, "ARP_NO_ANSWER", "no answer hint", "R1 gets no ARP answer for PC-A")


func test_inspection_and_the_access_list_pass_everything() -> void:
	_inspect()
	_assert_arp(0, "ARP_NONE", "", "")
	_assert_arp(1, "ARP_NONE", "", "")
	assert_dict(_passed()).is_equal({"gw_a": true, "back_a": true, "printer": false, "trusted": true, "inspected": true})
	assert_str(_sim.objective_states()[2].hint).is_equal("blocked hint")
	_sim.add_arp_acl_entry("S1", "PRINT-ARP", true, "192.168.10.20", _sim.host_mac("PRINT"))
	_sim.set_arp_filter("S1", "PRINT-ARP", 10)
	assert_bool(_passed()["printer"]).is_true()


func test_the_view_lists_inspection_and_hides_the_spoofer() -> void:
	_inspect()
	assert_dict(_sim.device_view("S1").arp_inspection()).is_equal({"vlans": [10], "trusted_ports": ["GigabitEthernet0/1"]})
	assert_dict(_sim.device_view("PC-A").arp_inspection()).is_empty()


func test_a_renew_that_only_restores_a_binding_re_evaluates() -> void:
	_inspect()
	_sim.set_dhcp_snooping("S1", false)
	_sim.set_dhcp_snooping("S1", true)
	assert_bool(_passed()["gw_a"]).is_false()
	var changed: Array[String] = []
	_sim.events.objective_updated.connect(func(id: String, _now: bool) -> void: changed.append(id))
	_sim.dhcp_renew("PC-A")
	assert_array(changed).contains(["gw_a", "back_a"])
