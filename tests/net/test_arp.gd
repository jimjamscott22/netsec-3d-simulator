class_name TestArp
extends GdUnitTestSuite
## ARP, spoofing and Dynamic ARP Inspection (task 7.1), on M7's layout.

const F := PingResult.FailReason
const A := ArpResult.Reason
const C := ConfigResult.Reason
const UPLINK: String = "S1:GigabitEthernet0/1"
const ROGUE: String = "S1:FastEthernet0/5"
const GATEWAY: String = "192.168.10.1"
const PRINTER: String = "192.168.10.20"
const INTRA: String = "10.0.50.10"

var _t: TopoBuilder
var _sim: NetworkSim


func before_test() -> void:
	_t = TopoBuilder.arp_spoof()
	_sim = _t.sim


func _inspect(vlan: int = 10) -> void:
	_sim.set_arp_inspection_vlan("S1", vlan, true)
	_sim.set_arp_trust(UPLINK, true)


func _allow_printer(permit: bool = true) -> void:
	_sim.add_arp_acl_entry("S1", "PRINT-ARP", permit, PRINTER, _sim.host_mac("PRINT"))
	_sim.set_arp_filter("S1", "PRINT-ARP", 10)


func _who(asker: String, ip: String) -> String:
	var r: ArpResult = _sim.arp_resolve(asker, ip)
	return r.answerer_id if r.ok else str(A.keys()[r.reason])


func _ip(host: String) -> String:
	return (_sim.get_device(host) as Host).nic().ip


func _ping(src: String, ip: String) -> String:
	var r: PingResult = _sim.ping(src, ip)
	return "OK" if r.success else PingResult.reason_name(r.fail_reason)


# --- spoofing ----------------------------------------------------------------------


func test_spoofer_answers_for_the_gateway() -> void:
	assert_str(_who("PC-A", GATEWAY)).is_equal("IMPLANT")
	assert_str(_sim.arp_resolve("PC-A", GATEWAY).mac).is_equal(_sim.host_mac("IMPLANT"))
	assert_str(_who("R1", _ip("PC-A"))).is_equal("IMPLANT")
	assert_str(_who("PC-A", PRINTER)).is_equal("PRINT")


func test_ping_through_a_spoofer_has_the_same_hops() -> void:
	var spoofed: PingResult = _sim.ping("PC-A", INTRA)
	(_sim.get_device("IMPLANT") as Host).arp_spoof.clear()
	var clean: PingResult = _sim.ping("PC-A", INTRA)
	assert_bool(spoofed.success).is_true()
	assert_array(spoofed.hops).is_equal(clean.hops)


func test_nobody_answers_for_an_unused_or_unreachable_address() -> void:
	assert_str(_who("PC-A", "192.168.10.99")).is_equal("NO_ANSWER")
	assert_str(_who("PC-A", INTRA)).is_equal("NO_ANSWER")
	assert_str(_who("PC-A", _ip("PC-A"))).is_equal("NO_ANSWER")
	assert_str(_who("S1", GATEWAY)).is_equal("NO_ANSWER")


func test_a_spoofer_that_cannot_reach_the_owner_does_not_answer() -> void:
	# IMPLANT is cut off from R1 (moved out of the VLAN on SW2's side).
	_sim.interface_at("SW2:FastEthernet0/2").access_vlan = 5
	assert_str(_who("PC-A", GATEWAY)).is_equal("R1")


# --- inspection --------------------------------------------------------------------


func test_inspection_drops_the_spoofed_reply() -> void:
	_inspect()
	assert_str(_who("PC-A", GATEWAY)).is_equal("R1")
	assert_str(_who("R1", _ip("PC-A"))).is_equal("PC-A")
	assert_str(_ping("PC-A", INTRA)).is_equal("OK")


func test_inspection_in_another_vlan_changes_nothing() -> void:
	_inspect(20)
	assert_str(_who("PC-A", GATEWAY)).is_equal("IMPLANT")
	assert_str(_ping("PC-A", PRINTER)).is_equal("OK")


func test_no_trusted_port_blocks_the_gateway_too() -> void:
	_sim.set_arp_inspection_vlan("S1", 10, true)
	assert_str(_who("PC-A", GATEWAY)).is_equal("BLOCKED")
	assert_str(_ping("PC-A", INTRA)).is_equal("ARP_BLOCKED")


func test_trusting_the_spoofer_port_lets_it_back() -> void:
	_inspect()
	_sim.set_arp_trust(ROGUE, true)
	assert_str(_who("PC-A", GATEWAY)).is_equal("IMPLANT")


func test_static_host_without_an_entry_is_arp_blocked() -> void:
	_inspect()
	assert_str(_ping("PC-A", PRINTER)).is_equal("ARP_BLOCKED")
	assert_str(_ping("PRINT", _ip("PC-A"))).is_equal("ARP_BLOCKED")
	assert_str(_ping("PRINT", GATEWAY)).is_equal("ARP_BLOCKED")


func test_access_list_allows_the_static_host() -> void:
	_inspect()
	_allow_printer()
	assert_str(_ping("PC-A", PRINTER)).is_equal("OK")
	assert_str(_ping("PRINT", INTRA)).is_equal("OK")
	assert_str(_who("PC-A", GATEWAY)).is_equal("R1")


func test_an_entry_needs_both_the_address_and_the_mac() -> void:
	_inspect()
	_sim.add_arp_acl_entry("S1", "PRINT-ARP", true, PRINTER, _sim.host_mac("IMPLANT"))
	_sim.set_arp_filter("S1", "PRINT-ARP", 10)
	assert_str(_ping("PC-A", PRINTER)).is_equal("ARP_BLOCKED")


func test_deny_entry_does_not_fall_back_to_bindings() -> void:
	_inspect()
	var pc: String = _ip("PC-A")
	assert_str(_who("R1", pc)).is_equal("PC-A")
	_sim.add_arp_acl_entry("S1", "NO-A", false, pc, _sim.host_mac("PC-A"))
	_sim.set_arp_filter("S1", "NO-A", 10)
	assert_str(_who("R1", pc)).is_equal("BLOCKED")


func test_filter_naming_a_missing_list_uses_bindings() -> void:
	_inspect()
	_allow_printer()
	_sim.remove_arp_acl("S1", "PRINT-ARP")
	assert_str(_ping("PC-A", PRINTER)).is_equal("ARP_BLOCKED")
	assert_str(_ping("PC-A", INTRA)).is_equal("OK")


func test_removing_the_filter_blocks_the_static_host_again() -> void:
	_inspect()
	_allow_printer()
	_sim.set_arp_filter("S1", "", 10)
	assert_str(_ping("PC-A", PRINTER)).is_equal("ARP_BLOCKED")


func test_duplicate_entry_is_kept_once() -> void:
	_allow_printer()
	var again: ConfigResult = _sim.add_arp_acl_entry("S1", "PRINT-ARP", true, PRINTER, _sim.host_mac("PRINT"))
	assert_bool(again.ok).is_true()
	assert_bool(again.changed).is_false()
	assert_array((_sim.get_device("S1") as Switch).arp_acls["PRINT-ARP"]).has_size(1)
	assert_bool(_sim.remove_arp_acl_entry("S1", "PRINT-ARP", true, PRINTER, _sim.host_mac("PRINT")).changed).is_true()
	assert_array((_sim.get_device("S1") as Switch).arp_acls["PRINT-ARP"]).is_empty()


func test_snooping_off_and_on_blocks_until_renew() -> void:
	_inspect()
	_sim.set_dhcp_snooping("S1", false)
	_sim.set_dhcp_snooping("S1", true)
	assert_str(_ping("PC-A", INTRA)).is_equal("ARP_BLOCKED")
	assert_bool(_sim.dhcp_renew("PC-A").ok).is_true()
	assert_str(_ping("PC-A", INTRA)).is_equal("OK")


func test_dhcp_renew_works_with_inspection_on() -> void:
	_sim.set_arp_inspection_vlan("S1", 10, true)
	assert_bool(_sim.dhcp_renew("PC-A").ok).is_true()


func test_a_vlan_fault_is_reported_before_arp() -> void:
	_inspect()
	_sim.interface_at(ROGUE).access_vlan = 1
	assert_str(_ping("PC-A", PRINTER)).is_equal("VLAN_MISMATCH")


# --- MACs and setters --------------------------------------------------------------


func test_router_macs_leave_host_macs_alone() -> void:
	# Hosts in id order: IMPLANT, INTRA, PC-A, PC-B, PRINT.
	assert_str(_sim.host_mac("IMPLANT")).is_equal("020000000001")
	assert_str(_sim.host_mac("PRINT")).is_equal("020000000005")
	assert_str(_sim.host_mac("R1")).is_equal("020001000001")
	assert_str(_sim.host_mac("S1")).is_equal("")


func test_setters_reject_bad_targets_and_values() -> void:
	assert_int(_sim.set_arp_inspection_vlan("R1", 10, true).reason).is_equal(C.WRONG_DEVICE_TYPE)
	assert_int(_sim.set_arp_inspection_vlan("S1", 0, true).reason).is_equal(C.INVALID_VALUE)
	assert_int(_sim.set_arp_trust("R1:GigabitEthernet0/0", true).reason).is_equal(C.WRONG_DEVICE_TYPE)
	assert_int(_sim.set_arp_trust("S1:Nope0/1", true).reason).is_equal(C.UNKNOWN_INTERFACE)
	assert_int(_sim.add_arp_acl("NOPE", "X").reason).is_equal(C.UNKNOWN_DEVICE)
	assert_int(_sim.add_arp_acl("S1", "two words").reason).is_equal(C.INVALID_VALUE)
	assert_int(_sim.add_arp_acl_entry("S1", "X", true, "nope", "020000000001").reason).is_equal(C.INVALID_VALUE)
	assert_int(_sim.add_arp_acl_entry("S1", "X", true, PRINTER, "02-00").reason).is_equal(C.INVALID_VALUE)


func test_a_shut_subinterface_does_not_answer() -> void:
	var sim: NetworkSim = TopoBuilder.stick().sim
	assert_bool(sim.arp_resolve("PC-A", "192.168.10.1").ok).is_true()
	sim.set_admin_up("R1:GigabitEthernet0/0.10", false)
	assert_int(sim.arp_resolve("PC-A", "192.168.10.1").reason).is_equal(ArpResult.Reason.NO_ANSWER)
