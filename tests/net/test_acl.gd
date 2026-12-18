class_name TestAcl
extends GdUnitTestSuite
## Standard ACLs (task 5.1): AclEntry matching, the NetworkSim setters, and
## ACL_DENIED in the router pipeline (inbound ACL, route lookup, outbound ACL;
## the reply path runs the same checks).

const R := PingResult.FailReason
const IN := AclEntry.Direction.IN
const OUT := AclEntry.Direction.OUT
const SUB10: String = "R1:GigabitEthernet0/0.10"
const SUB20: String = "R1:GigabitEthernet0/0.20"


func _assert_fail(r: PingResult, reason: PingResult.FailReason, at: String) -> void:
	assert_bool(r.success).override_failure_message("expected a failure, got success").is_false()
	assert_str(PingResult.reason_name(r.fail_reason)).is_equal(PingResult.reason_name(reason))
	assert_str(r.fail_at).is_equal(at)


func _assert_ok(r: PingResult) -> void:
	assert_str(PingResult.reason_name(r.fail_reason)).is_equal("NONE")
	assert_bool(r.success).is_true()


func _acl(t: TopoBuilder, number: int, permit: bool, address: String, wildcard: String) -> void:
	assert_bool(t.sim.add_acl_entry("R1", number, permit, address, wildcard).ok).is_true()


func _group(t: TopoBuilder, port: String, direction: AclEntry.Direction, number: int) -> void:
	assert_bool(t.sim.set_access_group(port, direction, number).ok).is_true()


func _router(t: TopoBuilder) -> Router:
	return t.sim.get_device("R1")


# --- AclEntry ----------------------------------------------------------------


func test_an_entry_clears_the_wildcard_bits_of_its_address() -> void:
	var e: AclEntry = AclEntry.make(false, "192.168.10.77", "0.0.0.255")
	assert_str(e.address).is_equal("192.168.10.0")
	assert_str(e.wildcard).is_equal("0.0.0.255")
	assert_object(AclEntry.make(true, "10.0.0", "0.0.0.0")).is_null()
	assert_object(AclEntry.make(true, "10.0.0.1", "x")).is_null()


func test_matching_uses_the_wildcard() -> void:
	var net: AclEntry = AclEntry.make(false, "192.168.10.0", "0.0.0.255")
	assert_bool(net.matches(IPv4.parse("192.168.10.200"))).is_true()
	assert_bool(net.matches(IPv4.parse("192.168.11.1"))).is_false()
	var host: AclEntry = AclEntry.make(true, "10.0.0.5", "0.0.0.0")
	assert_bool(host.matches(IPv4.parse("10.0.0.5"))).is_true()
	assert_bool(host.matches(IPv4.parse("10.0.0.6"))).is_false()
	var any: AclEntry = AclEntry.make(true, "0.0.0.0", "255.255.255.255")
	assert_bool(any.matches(IPv4.parse("203.0.113.9"))).is_true()
	# Non-contiguous wildcards are legal: here, every odd last octet in 10.1.1.x.
	var odd: AclEntry = AclEntry.make(true, "10.1.1.1", "0.0.0.254")
	assert_bool(odd.matches(IPv4.parse("10.1.1.7"))).is_true()
	assert_bool(odd.matches(IPv4.parse("10.1.1.8"))).is_false()


func test_first_match_wins_and_a_list_ends_in_an_implicit_deny() -> void:
	var entries: Array = [
		AclEntry.make(false, "192.168.10.5", "0.0.0.0"),
		AclEntry.make(true, "192.168.10.0", "0.0.0.255"),
	]
	assert_bool(AclEntry.permits(entries, IPv4.parse("192.168.10.5"))).is_false()
	assert_bool(AclEntry.permits(entries, IPv4.parse("192.168.10.6"))).is_true()
	assert_bool(AclEntry.permits(entries, IPv4.parse("172.16.0.1"))).is_false()
	assert_bool(AclEntry.permits([], IPv4.parse("172.16.0.1"))).is_true()


func test_config_text() -> void:
	assert_str(AclEntry.make(false, "192.168.10.0", "0.0.0.255").config_text()).is_equal("deny   192.168.10.0 0.0.0.255")
	assert_str(AclEntry.make(true, "0.0.0.0", "255.255.255.255").config_text()).is_equal("permit any")
	assert_str(AclEntry.make(true, "10.0.0.5", "0.0.0.0").config_text()).is_equal("permit 10.0.0.5")
	assert_str(AclEntry.make(false, "10.0.0.5", "0.0.0.0").config_text()).is_equal("deny   10.0.0.5")


# --- NetworkSim ----------------------------------------------------------------


func test_add_acl_entry_appends_in_order_and_ignores_repeats() -> void:
	var t := TopoBuilder.stick()
	var changes: Array[String] = []
	t.sim.events.config_changed.connect(func(id: String) -> void: changes.append(id))
	_acl(t, 1, false, "192.168.10.5", "0.0.0.0")
	_acl(t, 1, true, "0.0.0.0", "255.255.255.255")
	var again: ConfigResult = t.sim.add_acl_entry("R1", 1, true, "0.0.0.0", "255.255.255.255")
	assert_bool(again.ok).is_true()
	assert_bool(again.changed).is_false()
	var texts: Array = (_router(t).acls[1] as Array).map(func(e: AclEntry) -> String: return e.config_text())
	assert_array(texts).is_equal(["deny   192.168.10.5", "permit any"])
	assert_array(changes).is_equal(["R1", "R1"])


func test_acl_setters_reject_bad_input() -> void:
	var t := TopoBuilder.stick()
	assert_int(t.sim.add_acl_entry("R1", 100, true, "10.0.0.1", "0.0.0.0").reason).is_equal(ConfigResult.Reason.INVALID_VALUE)
	assert_int(t.sim.add_acl_entry("R1", 0, true, "10.0.0.1", "0.0.0.0").reason).is_equal(ConfigResult.Reason.INVALID_VALUE)
	assert_int(t.sim.add_acl_entry("R1", 1, true, "10.0.0", "0.0.0.0").reason).is_equal(ConfigResult.Reason.INVALID_VALUE)
	assert_int(t.sim.add_acl_entry("S1", 1, true, "10.0.0.1", "0.0.0.0").reason).is_equal(ConfigResult.Reason.WRONG_DEVICE_TYPE)
	assert_int(t.sim.add_acl_entry("R9", 1, true, "10.0.0.1", "0.0.0.0").reason).is_equal(ConfigResult.Reason.UNKNOWN_DEVICE)
	assert_int(t.sim.set_access_group("S1:FastEthernet0/1", IN, 1).reason).is_equal(ConfigResult.Reason.WRONG_DEVICE_TYPE)
	assert_int(t.sim.set_access_group("R1:Gi9/9", IN, 1).reason).is_equal(ConfigResult.Reason.UNKNOWN_INTERFACE)
	assert_int(t.sim.set_access_group(SUB10, IN, 100).reason).is_equal(ConfigResult.Reason.INVALID_VALUE)
	assert_bool(_router(t).acls.is_empty()).is_true()


func test_remove_acl_deletes_the_whole_list_and_leaves_the_access_group() -> void:
	var t := TopoBuilder.stick()
	_acl(t, 1, false, "192.168.10.10", "0.0.0.0")
	_group(t, SUB10, IN, 1)
	assert_bool(t.sim.remove_acl("R1", 1).changed).is_true()
	assert_bool(_router(t).acls.has(1)).is_false()
	assert_int(t.sim.interface_at(SUB10).acl_in).is_equal(1)
	assert_bool(t.sim.remove_acl("R1", 1).changed).is_false()


func test_set_access_group_replaces_and_clears_one_direction() -> void:
	var t := TopoBuilder.stick()
	_group(t, SUB10, IN, 1)
	_group(t, SUB10, OUT, 2)
	_group(t, SUB10, IN, 3)
	var i: Interface = t.sim.interface_at(SUB10)
	assert_int(i.acl_in).is_equal(3)
	assert_int(i.acl_out).is_equal(2)
	assert_bool(t.sim.set_access_group(SUB10, IN, 3).changed).is_false()
	_group(t, SUB10, IN, 0)
	assert_int(i.acl_in).is_equal(0)
	assert_int(i.acl_out).is_equal(2)


# --- the router pipeline ---------------------------------------------------------


func test_an_inbound_deny_drops_the_packet_at_the_router() -> void:
	var t := TopoBuilder.stick()
	_acl(t, 1, false, "192.168.10.10", "0.0.0.0")
	_acl(t, 1, true, "0.0.0.0", "255.255.255.255")
	_group(t, SUB10, IN, 1)
	_assert_fail(t.sim.ping("PC-A", "192.168.20.10"), R.ACL_DENIED, "R1")
	# The inbound list also guards the router's own addresses.
	_assert_fail(t.sim.ping("PC-A", "192.168.10.1"), R.ACL_DENIED, "R1")
	# PC-B's packets come in on the other subinterface.
	_assert_ok(t.sim.ping("PC-B", "192.168.20.1"))


func test_an_outbound_deny_drops_forwarded_packets() -> void:
	var t := TopoBuilder.stick()
	_acl(t, 1, false, "192.168.10.0", "0.0.0.255")
	_acl(t, 1, true, "0.0.0.0", "255.255.255.255")
	_group(t, SUB20, OUT, 1)
	_assert_fail(t.sim.ping("PC-A", "192.168.20.10"), R.ACL_DENIED, "R1")
	# PC-A can still reach the router itself: outbound lists filter only what
	# leaves through the interface.
	_assert_ok(t.sim.ping("PC-A", "192.168.10.1"))
	_assert_ok(t.sim.ping("PC-A", "192.168.20.1"))


func test_the_router_s_own_packets_skip_its_outbound_list() -> void:
	var t := TopoBuilder.stick()
	_acl(t, 1, false, "0.0.0.0", "255.255.255.255")
	_group(t, SUB20, OUT, 1)
	_assert_ok(t.sim.ping("R1", "192.168.20.10"))


func test_the_reply_path_is_filtered_too() -> void:
	var t := TopoBuilder.stick()
	# Only PC-B's replies are blocked: the request from PC-A passes in on .10,
	# but PC-B's answer comes in on .20 and is denied there.
	_acl(t, 2, false, "192.168.20.10", "0.0.0.0")
	_acl(t, 2, true, "0.0.0.0", "255.255.255.255")
	_group(t, SUB20, IN, 2)
	_assert_fail(t.sim.ping("PC-A", "192.168.20.10"), R.ACL_DENIED, "R1")


func test_a_router_answers_from_the_address_that_was_pinged() -> void:
	# PC-A pings R2's LAN address 172.16.0.1. R2 answers from that address, not
	# from 10.0.0.2 (its egress toward R1), so R1's inbound list that lets only
	# 172.16.0.0/24 in from R2 passes the reply.
	var t := TopoBuilder.stick()
	t.add("router_2port", "R2")
	t.cable("R1:GigabitEthernet0/1", "R2:GigabitEthernet0/0")
	t.up("R1:GigabitEthernet0/1")
	t.up("R2:GigabitEthernet0/0")
	t.up("R2:GigabitEthernet0/1")
	t.set_ip("R1:GigabitEthernet0/1", "10.0.0.1", "255.255.255.252")
	t.set_ip("R2:GigabitEthernet0/0", "10.0.0.2", "255.255.255.252")
	t.set_ip("R2:GigabitEthernet0/1", "172.16.0.1", "255.255.255.0")
	assert_bool(t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.2").ok).is_true()
	assert_bool(t.sim.add_static_route("R2", "192.168.10.0", "255.255.255.0", "10.0.0.1").ok).is_true()
	_acl(t, 4, true, "172.16.0.0", "0.0.0.255")
	_group(t, "R1:GigabitEthernet0/1", IN, 4)
	_assert_ok(t.sim.ping("PC-A", "172.16.0.1"))
	# Its link address is outside the list, so a ping to it gets no answer.
	_assert_fail(t.sim.ping("PC-A", "10.0.0.2"), R.ACL_DENIED, "R1")


func test_the_implicit_deny_blocks_anything_not_permitted() -> void:
	var t := TopoBuilder.stick()
	_acl(t, 1, true, "192.168.99.0", "0.0.0.255")
	_group(t, SUB10, IN, 1)
	_assert_fail(t.sim.ping("PC-A", "192.168.20.10"), R.ACL_DENIED, "R1")


func test_an_applied_list_that_does_not_exist_permits_everything() -> void:
	var t := TopoBuilder.stick()
	_group(t, SUB10, IN, 7)
	_assert_ok(t.sim.ping("PC-A", "192.168.20.10"))
	_acl(t, 7, false, "192.168.10.0", "0.0.0.255")
	_assert_fail(t.sim.ping("PC-A", "192.168.20.10"), R.ACL_DENIED, "R1")
	assert_bool(t.sim.remove_acl("R1", 7).ok).is_true()
	_assert_ok(t.sim.ping("PC-A", "192.168.20.10"))


func test_a_list_on_the_physical_port_does_not_filter_its_subinterfaces() -> void:
	var t := TopoBuilder.stick()
	_acl(t, 1, false, "0.0.0.0", "255.255.255.255")
	_group(t, "R1:GigabitEthernet0/0", IN, 1)
	_assert_ok(t.sim.ping("PC-A", "192.168.20.10"))


func test_a_link_fault_is_reported_before_the_acl() -> void:
	var t := TopoBuilder.stick()
	_acl(t, 1, false, "0.0.0.0", "255.255.255.255")
	_group(t, SUB10, IN, 1)
	assert_bool(t.sim.set_admin_up("R1:GigabitEthernet0/0", false).ok).is_true()
	_assert_fail(t.sim.ping("PC-A", "192.168.20.10"), R.ADMIN_DOWN, "PC-A")


func test_a_vlan_fault_past_the_router_is_reported_before_its_outbound_acl() -> void:
	# The trunk no longer carries VLAN 20, so the frame out of .20 can't reach
	# PC-B. That fault comes before the deny-all outbound list in the hint order.
	var t := TopoBuilder.stick()
	var allowed: Array[int] = [10]
	t.trunk("S1:GigabitEthernet0/1", allowed)
	_acl(t, 1, false, "0.0.0.0", "255.255.255.255")
	_group(t, SUB20, OUT, 1)
	_assert_fail(t.sim.ping("PC-A", "192.168.20.10"), R.VLAN_MISMATCH, "R1")
	# With the trunk fixed, the list is what stops it.
	t.trunk("S1:GigabitEthernet0/1")
	_assert_fail(t.sim.ping("PC-A", "192.168.20.10"), R.ACL_DENIED, "R1")


func test_device_view_shows_lists_and_access_groups() -> void:
	var t := TopoBuilder.stick()
	_acl(t, 5, false, "192.168.10.0", "0.0.0.255")
	_acl(t, 5, true, "0.0.0.0", "255.255.255.255")
	_group(t, SUB10, IN, 5)
	var view: DeviceView = t.sim.device_view("R1")
	assert_dict(view.acls()).is_equal({5: [
		{"permit": false, "address": "192.168.10.0", "wildcard": "0.0.0.255"},
		{"permit": true, "address": "0.0.0.0", "wildcard": "255.255.255.255"},
	]})
	assert_int(view.interface("Gi0/0.10")["acl_in"]).is_equal(5)
	assert_int(view.interface("Gi0/0.10")["acl_out"]).is_equal(0)
	# A copy: changing it leaves the sim alone.
	view.acls()[5].clear()
	assert_int((_router(t).acls[5] as Array).size()).is_equal(2)
	assert_dict(t.sim.device_view("PC-A").acls()).is_empty()
