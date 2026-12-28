class_name TestDhcpSnooping
extends GdUnitTestSuite
## DHCP snooping (task 6.3): offers dropped on untrusted ports, the binding
## table, and nothing else touched. The layout is M6's: R1 on S1 Gi0/1 is the
## real server, HOME behind S1 Fa0/5 is the rogue that answers first.

const R := DhcpResult.Reason
const C := ConfigResult.Reason
const UPLINK: String = "S1:GigabitEthernet0/1"
const ROGUE: String = "S1:FastEthernet0/5"

var _t: TopoBuilder
var _sim: NetworkSim


func before_test() -> void:
	_t = TopoBuilder.rogue_dhcp()
	_sim = _t.sim


func _snoop(vlan: int = 10, sw: String = "S1") -> void:
	_sim.set_dhcp_snooping(sw, true)
	_sim.set_dhcp_snooping_vlan(sw, vlan, true)


func _switch(id: String = "S1") -> Switch:
	return _sim.get_device(id)


func _server(host: String = "PC-A") -> String:
	var r: DhcpResult = _sim.dhcp_check(host)
	return r.lease.server_id if r.ok else str(R.keys()[r.reason])


# --- which offers get through ------------------------------------------------------


func test_only_the_real_servers_port_trusted_blocks_the_rogue() -> void:
	assert_str(_server()).is_equal("HOME")
	_snoop()
	_sim.set_dhcp_trust(UPLINK, true)
	assert_str(_server()).is_equal("R1")
	assert_bool(_sim.dhcp_renew("PC-A").ok).is_true()
	assert_str((_sim.get_device("PC-A") as Host).nic().ip).is_equal("192.168.10.21")


func test_no_trusted_port_blocks_the_real_server_too() -> void:
	_snoop()
	assert_str(_server()).is_equal("NO_SERVER")


func test_trusting_the_rogues_port_lets_it_answer() -> void:
	_snoop()
	_sim.set_dhcp_trust(UPLINK, true)
	_sim.set_dhcp_trust(ROGUE, true)
	assert_str(_server()).is_equal("HOME")
	_sim.set_dhcp_trust(ROGUE, false)
	assert_str(_server()).is_equal("R1")


func test_the_clients_own_port_needs_no_trust_and_trusting_it_changes_nothing() -> void:
	_snoop()
	_sim.set_dhcp_trust("S1:FastEthernet0/1", true)
	assert_str(_server()).is_equal("NO_SERVER")


func test_it_takes_both_the_global_and_the_vlan_command() -> void:
	_sim.set_dhcp_trust(UPLINK, true)
	assert_str(_server()).is_equal("HOME")
	_sim.set_dhcp_snooping("S1", true)
	assert_str(_server()).is_equal("HOME")
	_sim.set_dhcp_snooping("S1", false)
	_sim.set_dhcp_snooping_vlan("S1", 10, true)
	assert_str(_server()).is_equal("HOME")
	_sim.set_dhcp_snooping("S1", true)
	assert_str(_server()).is_equal("R1")


func test_it_does_nothing_in_another_vlan() -> void:
	_sim.set_dhcp_trust(UPLINK, true)
	_snoop(20)
	assert_str(_server()).is_equal("HOME")


func test_every_snooping_switch_on_the_way_must_trust_its_ingress() -> void:
	# SW2 carries the rogue's offer in VLAN 1, out towards S1.
	_snoop(1, "SW2")
	assert_str(_server()).is_equal("R1")
	_sim.set_dhcp_trust("SW2:FastEthernet0/2", true)
	assert_str(_server()).is_equal("HOME")


func test_an_offer_dropped_on_one_port_still_passes_on_a_trusted_one() -> void:
	# A second cable between SW2 and S1: the untrusted copy arrives first.
	_t.cable("S1:FastEthernet0/6", "SW2:FastEthernet0/3")
	_t.access("S1:FastEthernet0/6", 10)
	_snoop()
	_sim.set_dhcp_trust("S1:FastEthernet0/6", true)
	assert_str(_server()).is_equal("HOME")


func test_pings_are_never_affected() -> void:
	_sim.set_host_network("PC-A", "192.168.10.50", "255.255.255.0", "192.168.10.1")
	_sim.set_host_network("PC-B", "192.168.10.51", "255.255.255.0", "192.168.10.1")
	_snoop()
	assert_bool(_sim.ping("PC-A", "192.168.10.51").success).is_true()
	assert_bool(_sim.ping("PC-A", "192.168.10.1").success).is_true()


# --- leases already given --------------------------------------------------------------


func test_turning_it_on_keeps_a_lease_until_the_host_asks_again() -> void:
	_sim.dhcp_renew("PC-A")
	_snoop()
	var host: Host = _sim.get_device("PC-A")
	assert_str(host.lease.server_id).is_equal("HOME")
	assert_str(host.nic().ip).starts_with("192.168.1.")
	assert_dict(_switch().snooping_bindings).is_empty()
	assert_str(R.keys()[_sim.dhcp_renew("PC-A").reason]).is_equal("NO_SERVER")
	assert_str(host.lease.server_id).is_equal("HOME")


func test_the_rogue_still_hears_a_release() -> void:
	_sim.dhcp_renew("PC-A")
	_snoop()
	assert_bool(_sim.dhcp_release("PC-A").ok).is_true()
	assert_dict((_sim.get_device("HOME") as Router).dhcp_pool.bindings).is_empty()


# --- the binding table ---------------------------------------------------------------------


func _lease_through_r1() -> void:
	_snoop()
	_sim.set_dhcp_trust(UPLINK, true)
	_sim.dhcp_renew("PC-A")


func test_a_lease_is_recorded_with_its_port_and_vlan() -> void:
	_lease_through_r1()
	assert_array(_switch().snooping_bindings.keys()).is_equal(["PC-A"])
	var b: SnoopBinding = _switch().snooping_bindings["PC-A"]
	assert_str(b.ip).is_equal("192.168.10.21")
	assert_int(b.vlan).is_equal(10)
	assert_str(b.port).is_equal("FastEthernet0/1")
	assert_dict(_switch("SW2").snooping_bindings).is_empty()


func test_a_check_records_nothing() -> void:
	_snoop()
	_sim.set_dhcp_trust(UPLINK, true)
	_sim.dhcp_check("PC-A")
	assert_dict(_switch().snooping_bindings).is_empty()


func test_a_lease_on_a_trusted_port_is_not_recorded() -> void:
	_sim.set_dhcp_trust("S1:FastEthernet0/1", true)
	_lease_through_r1()
	assert_dict(_switch().snooping_bindings).is_empty()


func test_a_renew_after_the_port_is_trusted_drops_the_old_binding() -> void:
	_lease_through_r1()
	_sim.set_dhcp_trust("S1:FastEthernet0/1", true)
	_sim.dhcp_renew("PC-A")
	assert_dict(_switch().snooping_bindings).is_empty()


func test_each_switch_on_a_trunk_path_checks_and_records() -> void:
	# R1 serves VLAN 10 from a subinterface, through trunks on S1 and S2.
	var t := TopoBuilder.new()
	t.add("router_2port", "R1")
	(t.add("pc", "PC-A") as Host).dhcp = true
	for id: String in ["S1", "S2"]:
		(t.add("switch_24", id) as Switch).add_vlan(10, "STAFF")
	t.cable("R1:GigabitEthernet0/0", "S1:GigabitEthernet0/1")
	t.cable("S1:GigabitEthernet0/2", "S2:GigabitEthernet0/1")
	t.cable("S2:FastEthernet0/1", "PC-A:Ethernet0")
	for port: String in ["S1:GigabitEthernet0/1", "S1:GigabitEthernet0/2", "S2:GigabitEthernet0/1"]:
		t.trunk(port)
	t.access("S2:FastEthernet0/1", 10)
	t.up("R1:GigabitEthernet0/0")
	t.subif("R1", "GigabitEthernet0/0.10", 10, "192.168.10.1", "255.255.255.0")
	(t.sim.get_device("R1") as Router).dhcp_pool = TopoBuilder.dhcp_pool("STAFF", "192.168.10.0", "192.168.10.1", "192.168.10.20")
	for id: String in ["S1", "S2"]:
		t.sim.set_dhcp_snooping(id, true)
		t.sim.set_dhcp_snooping_vlan(id, 10, true)
	t.sim.set_dhcp_trust("S1:GigabitEthernet0/1", true)
	assert_bool(t.sim.dhcp_renew("PC-A").ok).is_false()
	t.sim.set_dhcp_trust("S2:GigabitEthernet0/1", true)
	assert_bool(t.sim.dhcp_renew("PC-A").ok).is_true()
	assert_str((t.sim.get_device("S1") as Switch).snooping_bindings["PC-A"].port).is_equal("GigabitEthernet0/2")
	assert_str((t.sim.get_device("S2") as Switch).snooping_bindings["PC-A"].port).is_equal("FastEthernet0/1")


func test_a_release_removes_the_binding() -> void:
	_lease_through_r1()
	_sim.dhcp_release("PC-A")
	assert_dict(_switch().snooping_bindings).is_empty()


func test_turning_it_off_forgets_the_bindings() -> void:
	_lease_through_r1()
	_sim.set_dhcp_snooping_vlan("S1", 20, true)
	_sim.set_dhcp_snooping_vlan("S1", 20, false)
	assert_int(_switch().snooping_bindings.size()).is_equal(1)
	_sim.set_dhcp_snooping_vlan("S1", 10, false)
	assert_dict(_switch().snooping_bindings).is_empty()
	_lease_through_r1()
	_sim.set_dhcp_snooping("S1", false)
	assert_dict(_switch().snooping_bindings).is_empty()


# --- the setters and the view ----------------------------------------------------------------


func test_the_setters_signal_only_real_changes() -> void:
	var changed: Array[String] = []
	_sim.events.config_changed.connect(func(id: String) -> void: changed.append(id))
	for on: bool in [true, false]:
		for expected: bool in [true, false]:
			assert_bool(_sim.set_dhcp_snooping("S1", on).changed).is_equal(expected)
			assert_bool(_sim.set_dhcp_snooping_vlan("S1", 10, on).changed).is_equal(expected)
			assert_bool(_sim.set_dhcp_trust(UPLINK, on).changed).is_equal(expected)
	assert_int(changed.size()).is_equal(6)


func test_the_setters_refuse_what_is_not_a_switch_or_a_vlan() -> void:
	assert_int(_sim.set_dhcp_snooping("R1", true).reason).is_equal(C.WRONG_DEVICE_TYPE)
	assert_int(_sim.set_dhcp_snooping("nope", true).reason).is_equal(C.UNKNOWN_DEVICE)
	assert_int(_sim.set_dhcp_snooping_vlan("PC-A", 10, true).reason).is_equal(C.WRONG_DEVICE_TYPE)
	assert_int(_sim.set_dhcp_snooping_vlan("S1", 0, true).reason).is_equal(C.INVALID_VALUE)
	assert_int(_sim.set_dhcp_snooping_vlan("S1", 4095, true).reason).is_equal(C.INVALID_VALUE)
	assert_int(_sim.set_dhcp_trust("R1:GigabitEthernet0/0", true).reason).is_equal(C.WRONG_DEVICE_TYPE)
	assert_int(_sim.set_dhcp_trust("S1:FastEthernet0/99", true).reason).is_equal(C.UNKNOWN_INTERFACE)


func test_the_device_view_shows_the_settings_as_a_copy() -> void:
	assert_dict(_sim.device_view("S1").dhcp_snooping()).is_equal({"enabled": false, "vlans": [], "trusted_ports": []})
	_snoop(20)
	_snoop(10)
	_sim.set_dhcp_trust(UPLINK, true)
	var view: DeviceView = _sim.device_view("S1")
	var want: Dictionary = {"enabled": true, "vlans": [10, 20], "trusted_ports": ["GigabitEthernet0/1"]}
	assert_dict(view.dhcp_snooping()).is_equal(want)
	(view.dhcp_snooping()["vlans"] as Array).clear()
	assert_dict(view.dhcp_snooping()).is_equal(want)
	assert_dict(_sim.device_view("R1").dhcp_snooping()).is_empty()
