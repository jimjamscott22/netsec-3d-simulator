class_name TestNat
extends GdUnitTestSuite
## Static NAT (task 5.2): NatRule, the NetworkSim setters, and NAT's place in
## the router pipeline (inbound ACL, outside→inside destination, route lookup,
## inside→outside source, outbound ACL; the reply runs the same steps).

const R := PingResult.FailReason
const INSIDE := NatRule.Role.INSIDE
const OUTSIDE := NatRule.Role.OUTSIDE
const LAN: String = "R1:GigabitEthernet0/0"
const WAN: String = "R1:GigabitEthernet0/1"


## PC-A (192.168.10.10) behind R1; EXT (203.0.113.50) on R1's outside subnet
## with no gateway, so it can only answer addresses in 203.0.113.0/24.
func _topo(ext_gateway: String = "") -> TopoBuilder:
	var t := TopoBuilder.new()
	t.add("router_2port", "R1")
	t.add("pc", "PC-A")
	t.add("pc", "EXT")
	t.cable("PC-A:Ethernet0", LAN)
	t.cable("EXT:Ethernet0", WAN)
	t.up(LAN)
	t.up(WAN)
	t.set_ip(LAN, "192.168.10.1", "255.255.255.0")
	t.set_ip(WAN, "203.0.113.1", "255.255.255.0")
	t.set_host("PC-A", "192.168.10.10", "255.255.255.0", "192.168.10.1")
	t.set_host("EXT", "203.0.113.50", "255.255.255.0", ext_gateway)
	return t


## The roles and one mapping, 192.168.10.10 <-> `global`.
func _nat(t: TopoBuilder, global: String = "203.0.113.10") -> void:
	assert_bool(t.sim.set_nat_role(LAN, INSIDE).ok).is_true()
	assert_bool(t.sim.set_nat_role(WAN, OUTSIDE).ok).is_true()
	assert_bool(t.sim.add_static_nat("R1", "192.168.10.10", global).ok).is_true()


func _assert_fail(r: PingResult, reason: PingResult.FailReason, at: String) -> void:
	assert_bool(r.success).override_failure_message("expected a failure, got success").is_false()
	assert_str(PingResult.reason_name(r.fail_reason)).is_equal(PingResult.reason_name(reason))
	assert_str(r.fail_at).is_equal(at)


func _assert_ok(r: PingResult) -> void:
	assert_str(PingResult.reason_name(r.fail_reason)).is_equal("NONE")
	assert_bool(r.success).is_true()


func _router(t: TopoBuilder) -> Router:
	return t.sim.get_device("R1")


func _rule_texts(t: TopoBuilder) -> Array:
	return _router(t).nat_rules.map(func(r: NatRule) -> String: return r.config_text())


# --- NatRule -------------------------------------------------------------------


func test_a_rule_keeps_both_addresses_in_canonical_form() -> void:
	var rule: NatRule = NatRule.make("192.168.10.10", "203.0.113.10")
	assert_str(rule.inside_local).is_equal("192.168.10.10")
	assert_str(rule.config_text()).is_equal("ip nat inside source static 192.168.10.10 203.0.113.10")
	assert_object(NatRule.make("192.168.10", "203.0.113.10")).is_null()
	assert_object(NatRule.make("192.168.10.10", "x")).is_null()
	var rules: Array = [rule]
	assert_object(NatRule.by_local(rules, IPv4.parse("192.168.10.10"))).is_same(rule)
	assert_object(NatRule.by_global(rules, IPv4.parse("203.0.113.10"))).is_same(rule)
	assert_object(NatRule.by_global(rules, IPv4.parse("192.168.10.10"))).is_null()


# --- NetworkSim ----------------------------------------------------------------


func test_add_static_nat_appends_in_order_and_ignores_repeats() -> void:
	var t := _topo()
	var changes: Array[String] = []
	t.sim.events.config_changed.connect(func(id: String) -> void: changes.append(id))
	assert_bool(t.sim.add_static_nat("R1", "192.168.10.10", "203.0.113.10").changed).is_true()
	assert_bool(t.sim.add_static_nat("R1", "192.168.10.11", "203.0.113.11").changed).is_true()
	var again: ConfigResult = t.sim.add_static_nat("R1", "192.168.10.10", "203.0.113.10")
	assert_bool(again.ok).is_true()
	assert_bool(again.changed).is_false()
	assert_array(_rule_texts(t)).is_equal([
		"ip nat inside source static 192.168.10.10 203.0.113.10",
		"ip nat inside source static 192.168.10.11 203.0.113.11",
	])
	assert_array(changes).is_equal(["R1", "R1"])


func test_static_nat_is_one_to_one() -> void:
	var t := _topo()
	assert_bool(t.sim.add_static_nat("R1", "192.168.10.10", "203.0.113.10").ok).is_true()
	assert_int(t.sim.add_static_nat("R1", "192.168.10.10", "203.0.113.20").reason).is_equal(ConfigResult.Reason.NAT_LOCAL_IN_USE)
	assert_int(t.sim.add_static_nat("R1", "192.168.10.20", "203.0.113.10").reason).is_equal(ConfigResult.Reason.NAT_GLOBAL_IN_USE)
	assert_int(_router(t).nat_rules.size()).is_equal(1)


func test_nat_setters_reject_bad_input() -> void:
	var t := _topo()
	assert_int(t.sim.add_static_nat("R1", "192.168.10", "203.0.113.10").reason).is_equal(ConfigResult.Reason.INVALID_VALUE)
	assert_int(t.sim.add_static_nat("PC-A", "192.168.10.10", "203.0.113.10").reason).is_equal(ConfigResult.Reason.WRONG_DEVICE_TYPE)
	assert_int(t.sim.add_static_nat("R9", "192.168.10.10", "203.0.113.10").reason).is_equal(ConfigResult.Reason.UNKNOWN_DEVICE)
	assert_int(t.sim.set_nat_role("PC-A:Ethernet0", INSIDE).reason).is_equal(ConfigResult.Reason.WRONG_DEVICE_TYPE)
	assert_int(t.sim.set_nat_role("R1:Gi9/9", INSIDE).reason).is_equal(ConfigResult.Reason.UNKNOWN_INTERFACE)
	assert_bool(_router(t).nat_rules.is_empty()).is_true()


func test_remove_static_nat_needs_the_exact_mapping() -> void:
	var t := _topo()
	assert_bool(t.sim.add_static_nat("R1", "192.168.10.10", "203.0.113.10").ok).is_true()
	assert_int(t.sim.remove_static_nat("R1", "192.168.10.10", "203.0.113.11").reason).is_equal(ConfigResult.Reason.NO_MATCHING_NAT)
	assert_bool(t.sim.remove_static_nat("R1", "192.168.10.10", "203.0.113.10").changed).is_true()
	assert_bool(_router(t).nat_rules.is_empty()).is_true()


func test_set_nat_role_replaces_the_role() -> void:
	var t := _topo()
	assert_bool(t.sim.set_nat_role(LAN, INSIDE).changed).is_true()
	assert_bool(t.sim.set_nat_role(LAN, INSIDE).changed).is_false()
	assert_bool(t.sim.set_nat_role(LAN, OUTSIDE).changed).is_true()
	assert_int(t.sim.interface_at(LAN).nat_role).is_equal(OUTSIDE)
	assert_bool(t.sim.set_nat_role(LAN, NatRule.Role.NONE).changed).is_true()
	assert_int(t.sim.interface_at(LAN).nat_role).is_equal(NatRule.Role.NONE)


func test_device_view_shows_the_mappings_and_roles() -> void:
	var t := _topo()
	_nat(t)
	var view: DeviceView = t.sim.device_view("R1")
	assert_array(view.nat_rules()).is_equal([{"inside_local": "192.168.10.10", "inside_global": "203.0.113.10"}])
	assert_int(view.interface("Gi0/0")["nat_role"]).is_equal(INSIDE)
	assert_int(view.interface("Gi0/1")["nat_role"]).is_equal(OUTSIDE)
	assert_array(t.sim.device_view("PC-A").nat_rules()).is_empty()


# --- the pipeline -----------------------------------------------------------------


func test_without_nat_the_outside_cannot_answer_a_private_address() -> void:
	var t := _topo()
	# The echo reaches EXT, but its reply to 192.168.10.10 has no gateway.
	_assert_fail(t.sim.ping("PC-A", "203.0.113.50"), R.NO_GATEWAY, "EXT")


func test_an_inside_host_reaches_the_outside_through_its_global_address() -> void:
	var t := _topo()
	_nat(t)
	var r: PingResult = t.sim.ping("PC-A", "203.0.113.50")
	_assert_ok(r)
	assert_array(r.hops).is_equal(["PC-A", "R1", "EXT"])


func test_nat_needs_both_roles_the_right_way_round() -> void:
	var t := _topo()
	assert_bool(t.sim.add_static_nat("R1", "192.168.10.10", "203.0.113.10").ok).is_true()
	_assert_fail(t.sim.ping("PC-A", "203.0.113.50"), R.NO_GATEWAY, "EXT")
	assert_bool(t.sim.set_nat_role(LAN, INSIDE).ok).is_true()
	_assert_fail(t.sim.ping("PC-A", "203.0.113.50"), R.NO_GATEWAY, "EXT")
	# Swapped roles translate nothing on the way out.
	assert_bool(t.sim.set_nat_role(LAN, OUTSIDE).ok).is_true()
	assert_bool(t.sim.set_nat_role(WAN, INSIDE).ok).is_true()
	_assert_fail(t.sim.ping("PC-A", "203.0.113.50"), R.NO_GATEWAY, "EXT")
	assert_bool(t.sim.set_nat_role(LAN, INSIDE).ok).is_true()
	assert_bool(t.sim.set_nat_role(WAN, OUTSIDE).ok).is_true()
	_assert_ok(t.sim.ping("PC-A", "203.0.113.50"))


func test_a_host_without_a_mapping_is_not_translated() -> void:
	var t := _topo()
	_nat(t)
	t.set_host("PC-A", "192.168.10.11", "255.255.255.0", "192.168.10.1")
	_assert_fail(t.sim.ping("PC-A", "203.0.113.50"), R.NO_GATEWAY, "EXT")


func test_the_outside_reaches_an_inside_host_at_its_global_address() -> void:
	var t := _topo()
	# Before the mapping exists, nothing answers for 203.0.113.10.
	_assert_fail(t.sim.ping("EXT", "203.0.113.10"), R.HOST_UNREACHABLE, "EXT")
	_nat(t)
	var r: PingResult = t.sim.ping("EXT", "203.0.113.10")
	_assert_ok(r)
	assert_array(r.hops).is_equal(["EXT", "R1", "PC-A"])


func test_the_router_answers_for_a_global_address_only_on_an_outside_port() -> void:
	var t := _topo()
	_nat(t)
	assert_bool(t.sim.set_nat_role(WAN, NatRule.Role.NONE).ok).is_true()
	_assert_fail(t.sim.ping("EXT", "203.0.113.10"), R.HOST_UNREACHABLE, "EXT")


func test_the_destination_is_translated_before_the_route_lookup() -> void:
	# 198.51.100.10 is in no connected subnet and R1 has no route to it: only a
	# translation before routing gets the packet to PC-A.
	var t := _topo("203.0.113.1")
	_assert_fail(t.sim.ping("EXT", "198.51.100.10"), R.NO_ROUTE, "R1")
	_nat(t, "198.51.100.10")
	var r: PingResult = t.sim.ping("EXT", "198.51.100.10")
	_assert_ok(r)
	assert_array(r.hops).is_equal(["EXT", "R1", "PC-A"])


func test_the_inbound_acl_on_the_inside_sees_the_local_source() -> void:
	var t := _topo()
	_nat(t)
	assert_bool(t.sim.add_acl_entry("R1", 1, true, "192.168.10.10", "0.0.0.0").ok).is_true()
	assert_bool(t.sim.set_access_group(LAN, AclEntry.Direction.IN, 1).ok).is_true()
	_assert_ok(t.sim.ping("PC-A", "203.0.113.50"))


func test_the_outbound_acl_on_the_outside_sees_the_global_source() -> void:
	var t := _topo()
	_nat(t)
	assert_bool(t.sim.add_acl_entry("R1", 2, true, "203.0.113.10", "0.0.0.0").ok).is_true()
	assert_bool(t.sim.set_access_group(WAN, AclEntry.Direction.OUT, 2).ok).is_true()
	_assert_ok(t.sim.ping("PC-A", "203.0.113.50"))
	assert_bool(t.sim.add_acl_entry("R1", 3, true, "192.168.10.0", "0.0.0.255").ok).is_true()
	assert_bool(t.sim.set_access_group(WAN, AclEntry.Direction.OUT, 3).ok).is_true()
	_assert_fail(t.sim.ping("PC-A", "203.0.113.50"), R.ACL_DENIED, "R1")


func test_the_inbound_acl_on_the_outside_runs_before_the_translation() -> void:
	# The reply to PC-A arrives on the outside port addressed to the global
	# address: a deny for EXT there drops it before NAT gets to it.
	var t := _topo()
	_nat(t)
	assert_bool(t.sim.add_acl_entry("R1", 4, false, "203.0.113.50", "0.0.0.0").ok).is_true()
	assert_bool(t.sim.add_acl_entry("R1", 4, true, "0.0.0.0", "255.255.255.255").ok).is_true()
	assert_bool(t.sim.set_access_group(WAN, AclEntry.Direction.IN, 4).ok).is_true()
	_assert_fail(t.sim.ping("PC-A", "203.0.113.50"), R.ACL_DENIED, "R1")
	_assert_fail(t.sim.ping("EXT", "203.0.113.10"), R.ACL_DENIED, "R1")


func test_the_router_does_not_translate_its_own_pings() -> void:
	var t := _topo()
	_nat(t)
	# R1 pings from 203.0.113.1, its own outside address: no mapping applies.
	_assert_ok(t.sim.ping("R1", "203.0.113.50"))
	# An inside host pinging its own global address is not hairpinned back in.
	_assert_fail(t.sim.ping("PC-A", "203.0.113.10"), R.HOST_UNREACHABLE, "R1")


func test_a_reply_from_an_untranslated_address_does_not_count() -> void:
	# Outside role and mapping, but the LAN port is not `ip nat inside`: the
	# request is translated in, but PC-A's reply leaves with its private source,
	# so EXT gets an answer from an address it never pinged and drops it.
	var t := _topo()
	assert_bool(t.sim.add_static_nat("R1", "192.168.10.10", "203.0.113.10").ok).is_true()
	assert_bool(t.sim.set_nat_role(WAN, OUTSIDE).ok).is_true()
	_assert_fail(t.sim.ping("EXT", "203.0.113.10"), R.HOST_UNREACHABLE, "EXT")
	assert_bool(t.sim.set_nat_role(LAN, INSIDE).ok).is_true()
	_assert_ok(t.sim.ping("EXT", "203.0.113.10"))
