class_name TestNatRoundTrip
extends GdUnitTestSuite
## The static-NAT round trip (task 5.4) across a provider: PC-A (192.168.10.10)
## behind R1, which NATs to the outside; ISP, a router with no route back to
## 192.168.10.0/24; and SRV (198.51.100.10) behind ISP. Only the translation
## lets the reply come back in, and only the global address lets SRV reach PC-A.

const R := PingResult.FailReason
const LAN: String = "R1:GigabitEthernet0/0"
const WAN: String = "R1:GigabitEthernet0/1"


func _topo() -> TopoBuilder:
	var t := TopoBuilder.new()
	t.add("router_2port", "R1")
	t.add("router_2port", "ISP")
	t.add("pc", "PC-A")
	t.add("pc", "SRV")
	t.cable("PC-A:Ethernet0", LAN)
	t.cable(WAN, "ISP:GigabitEthernet0/0")
	t.cable("ISP:GigabitEthernet0/1", "SRV:Ethernet0")
	for port: String in [LAN, WAN, "ISP:GigabitEthernet0/0", "ISP:GigabitEthernet0/1"]:
		t.up(port)
	t.set_ip(LAN, "192.168.10.1", "255.255.255.0")
	t.set_ip(WAN, "203.0.113.1", "255.255.255.0")
	t.set_ip("ISP:GigabitEthernet0/0", "203.0.113.254", "255.255.255.0")
	t.set_ip("ISP:GigabitEthernet0/1", "198.51.100.1", "255.255.255.0")
	t.set_host("PC-A", "192.168.10.10", "255.255.255.0", "192.168.10.1")
	t.set_host("SRV", "198.51.100.10", "255.255.255.0", "198.51.100.1")
	assert_bool(t.sim.add_static_route("R1", "0.0.0.0", "0.0.0.0", "203.0.113.254").ok).is_true()
	return t


func _nat(t: TopoBuilder, global: String) -> void:
	assert_bool(t.sim.set_nat_role(LAN, NatRule.Role.INSIDE).ok).is_true()
	assert_bool(t.sim.set_nat_role(WAN, NatRule.Role.OUTSIDE).ok).is_true()
	assert_bool(t.sim.add_static_nat("R1", "192.168.10.10", global).ok).is_true()


func _assert_fail(r: PingResult, reason: PingResult.FailReason, at: String) -> void:
	assert_bool(r.success).override_failure_message("expected a failure, got success").is_false()
	assert_str(PingResult.reason_name(r.fail_reason)).is_equal(PingResult.reason_name(reason))
	assert_str(r.fail_at).is_equal(at)


func _assert_ok(r: PingResult, hops: Array) -> void:
	assert_str(PingResult.reason_name(r.fail_reason)).is_equal("NONE")
	assert_bool(r.success).is_true()
	assert_array(r.hops).is_equal(hops)


func test_without_nat_the_reply_has_no_way_back() -> void:
	var t := _topo()
	# The echo reaches SRV, but ISP has no route to 192.168.10.10 for the reply.
	_assert_fail(t.sim.ping("PC-A", "198.51.100.10"), R.NO_ROUTE, "ISP")
	_assert_fail(t.sim.ping("SRV", "192.168.10.10"), R.NO_ROUTE, "ISP")


func test_the_inside_host_reaches_the_server_and_the_reply_comes_back_in() -> void:
	var t := _topo()
	_nat(t, "203.0.113.10")
	_assert_ok(t.sim.ping("PC-A", "198.51.100.10"), ["PC-A", "R1", "ISP", "SRV"])


func test_the_server_reaches_the_inside_host_at_its_global_address() -> void:
	var t := _topo()
	_nat(t, "203.0.113.10")
	_assert_ok(t.sim.ping("SRV", "203.0.113.10"), ["SRV", "ISP", "R1", "PC-A"])
	# The private address stays unreachable from outside: NAT hides it.
	_assert_fail(t.sim.ping("SRV", "192.168.10.10"), R.NO_ROUTE, "ISP")


func test_a_global_block_routed_to_the_nat_router_works_too() -> void:
	# 192.0.2.0/24 isn't on any link: ISP routes it to R1, so no ARP alias is
	# involved, only the translation on R1's outside interface.
	var t := _topo()
	_nat(t, "192.0.2.10")
	_assert_fail(t.sim.ping("SRV", "192.0.2.10"), R.NO_ROUTE, "ISP")
	assert_bool(t.sim.add_static_route("ISP", "192.0.2.0", "255.255.255.0", "203.0.113.1").ok).is_true()
	_assert_ok(t.sim.ping("SRV", "192.0.2.10"), ["SRV", "ISP", "R1", "PC-A"])
	_assert_ok(t.sim.ping("PC-A", "198.51.100.10"), ["PC-A", "R1", "ISP", "SRV"])


func test_an_acl_at_the_provider_edge_filters_by_the_global_address() -> void:
	# The provider only lets R1's translated block in: the local address never
	# shows up past R1, so permitting it would not help.
	var t := _topo()
	_nat(t, "203.0.113.10")
	assert_bool(t.sim.add_acl_entry("ISP", 1, true, "192.168.10.0", "0.0.0.255").ok).is_true()
	assert_bool(t.sim.set_access_group("ISP:GigabitEthernet0/0", AclEntry.Direction.IN, 1).ok).is_true()
	_assert_fail(t.sim.ping("PC-A", "198.51.100.10"), R.ACL_DENIED, "ISP")
	assert_bool(t.sim.add_acl_entry("ISP", 1, true, "203.0.113.10", "0.0.0.0").ok).is_true()
	_assert_ok(t.sim.ping("PC-A", "198.51.100.10"), ["PC-A", "R1", "ISP", "SRV"])
