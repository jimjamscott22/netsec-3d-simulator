class_name TestDhcp
extends GdUnitTestSuite
## DHCP servers and leases (task 6.1): which server answers, which address it
## gives, and what a renew, a release and a hand-typed address do to a host.

const R := DhcpResult.Reason
const MASK: String = "255.255.255.0"


## The M6 layout without the intranet server: R1 (the real server) and two PCs
## on S1's VLAN 10, and the home router behind SW2, which is in VLAN 1.
func _topo(with_home: bool = true) -> TopoBuilder:
	var t := TopoBuilder.new()
	t.add("router_2port", "R1")
	var s1: Switch = t.add("switch_24", "S1")
	s1.add_vlan(10, "STAFF")
	t.add("switch_24", "SW2")
	for id: String in ["PC-A", "PC-B"]:
		(t.add("pc", id) as Host).dhcp = true
	t.cable("R1:GigabitEthernet0/0", "S1:GigabitEthernet0/1")
	t.cable("S1:FastEthernet0/1", "PC-A:Ethernet0")
	t.cable("S1:FastEthernet0/2", "PC-B:Ethernet0")
	t.cable("S1:FastEthernet0/5", "SW2:FastEthernet0/1")
	for port: String in ["GigabitEthernet0/1", "FastEthernet0/1", "FastEthernet0/2", "FastEthernet0/5"]:
		t.access("S1:" + port, 10)
	t.up("R1:GigabitEthernet0/0")
	t.set_ip("R1:GigabitEthernet0/0", "192.168.10.1", MASK)
	_router(t, "R1").dhcp_pool = _pool("STAFF", "192.168.10.0", "192.168.10.1", "192.168.10.20")
	if with_home:
		t.add("router_2port", "HOME")
		t.cable("SW2:FastEthernet0/2", "HOME:GigabitEthernet0/0")
		t.up("HOME:GigabitEthernet0/0")
		t.set_ip("HOME:GigabitEthernet0/0", "192.168.1.1", MASK)
		var home: DhcpPool = _pool("LAN", "192.168.1.0", "192.168.1.1", "192.168.1.99")
		home.answers_first = true
		_router(t, "HOME").dhcp_pool = home
	return t


## A /24 pool with `gateway` as default router, excluding it up to `last_excluded`.
func _pool(pool_name: String, network: String, gateway: String, last_excluded: String) -> DhcpPool:
	var p := DhcpPool.new()
	p.name = pool_name
	p.network = network
	p.mask = MASK
	p.default_router = gateway
	p.exclude(gateway, last_excluded)
	return p


func _router(t: TopoBuilder, id: String) -> Router:
	return t.sim.get_device(id)


func _host(t: TopoBuilder, id: String = "PC-A") -> Host:
	return t.sim.get_device(id)


func _assert_ip(t: TopoBuilder, id: String, ip: String, gateway: String) -> void:
	assert_str(_host(t, id).nic().ip).is_equal(ip)
	assert_str(_host(t, id).gateway).is_equal(gateway)


func _assert_reason(r: DhcpResult, reason: DhcpResult.Reason) -> void:
	assert_str(R.keys()[r.reason]).is_equal(R.keys()[reason])
	assert_bool(r.ok).is_equal(reason == R.NONE)


# --- who answers -----------------------------------------------------------------


func test_a_renew_configures_the_host_from_the_pool() -> void:
	var t: TopoBuilder = _topo(false)
	var r: DhcpResult = t.sim.dhcp_renew("PC-A")
	_assert_reason(r, R.NONE)
	assert_bool(r.changed).is_true()
	assert_str(r.lease.server_id).is_equal("R1")
	_assert_ip(t, "PC-A", "192.168.10.21", "192.168.10.1")
	assert_str(_host(t).nic().mask).is_equal(MASK)
	assert_str(_host(t).lease.server_ip).is_equal("192.168.10.1")
	assert_dict(_router(t, "R1").dhcp_pool.bindings).is_equal({"PC-A": "192.168.10.21"})
	assert_bool(t.sim.ping("PC-A", "192.168.10.1").success).is_true()


func test_the_server_that_answers_first_wins() -> void:
	var t: TopoBuilder = _topo()
	assert_str(t.sim.dhcp_renew("PC-A").lease.server_id).is_equal("HOME")
	_assert_ip(t, "PC-A", "192.168.1.100", "192.168.1.1")
	assert_dict(_router(t, "R1").dhcp_pool.bindings).is_empty()


func test_between_equals_the_first_device_id_wins() -> void:
	var t: TopoBuilder = _topo()
	_router(t, "R1").dhcp_pool.answers_first = true
	assert_str(t.sim.dhcp_check("PC-A").lease.server_id).is_equal("HOME")
	_router(t, "HOME").dhcp_pool.answers_first = false
	assert_str(t.sim.dhcp_check("PC-A").lease.server_id).is_equal("R1")


func test_a_server_in_another_vlan_is_not_heard() -> void:
	var t: TopoBuilder = _topo()
	(t.sim.get_device("S1") as Switch).add_vlan(20, "GUEST")
	t.access("S1:FastEthernet0/5", 20)
	assert_str(t.sim.dhcp_renew("PC-A").lease.server_id).is_equal("R1")


func test_a_shut_port_silences_a_server() -> void:
	var t: TopoBuilder = _topo()
	t.sim.set_admin_up("S1:FastEthernet0/5", false)
	assert_str(t.sim.dhcp_renew("PC-A").lease.server_id).is_equal("R1")


func test_a_pool_needs_an_interface_in_its_own_network() -> void:
	var t: TopoBuilder = _topo(false)
	t.set_ip("R1:GigabitEthernet0/0", "192.168.99.1", MASK)
	_assert_reason(t.sim.dhcp_renew("PC-A"), R.NO_SERVER)
	t.set_ip("R1:GigabitEthernet0/0", "192.168.10.1", "255.255.0.0")
	_assert_reason(t.sim.dhcp_renew("PC-A"), R.NO_SERVER)


func test_a_subinterface_serves_only_its_vlan() -> void:
	var t: TopoBuilder = TopoBuilder.stick()
	_router(t, "R1").dhcp_pool = _pool("SALES", "192.168.20.0", "192.168.20.1", "192.168.20.1")
	for id: String in ["PC-A", "PC-B"]:
		t.set_host(id, "", "")
		_host(t, id).dhcp = true
	_assert_reason(t.sim.dhcp_renew("PC-A"), R.NO_SERVER)
	_assert_reason(t.sim.dhcp_renew("PC-B"), R.NONE)
	_assert_ip(t, "PC-B", "192.168.20.2", "192.168.20.1")


# --- which address ---------------------------------------------------------------


func test_each_client_gets_its_own_address_and_keeps_it() -> void:
	var t: TopoBuilder = _topo(false)
	t.sim.dhcp_renew("PC-B")
	t.sim.dhcp_renew("PC-A")
	_assert_ip(t, "PC-B", "192.168.10.21", "192.168.10.1")
	_assert_ip(t, "PC-A", "192.168.10.22", "192.168.10.1")
	var again: DhcpResult = t.sim.dhcp_renew("PC-A")
	_assert_reason(again, R.NONE)
	assert_bool(again.changed).is_false()
	_assert_ip(t, "PC-A", "192.168.10.22", "192.168.10.1")


func test_a_client_gets_its_old_address_back_from_a_server_it_left() -> void:
	var t: TopoBuilder = _topo()
	t.sim.set_admin_up("S1:FastEthernet0/5", false)
	t.sim.dhcp_renew("PC-A")
	t.sim.dhcp_renew("PC-B")
	t.sim.set_admin_up("S1:FastEthernet0/5", true)
	t.sim.dhcp_renew("PC-B")
	_assert_ip(t, "PC-B", "192.168.1.100", "192.168.1.1")
	t.sim.set_admin_up("S1:FastEthernet0/5", false)
	t.sim.dhcp_renew("PC-B")
	_assert_ip(t, "PC-B", "192.168.10.22", "192.168.10.1")


func test_excluded_ranges_and_addresses_in_use_are_skipped() -> void:
	var t: TopoBuilder = _topo(false)
	var pool: DhcpPool = _router(t, "R1").dhcp_pool
	pool.exclude("192.168.10.22", "192.168.10.30")
	t.add("server", "PRINT")
	t.cable("SW2:FastEthernet0/3", "PRINT:Ethernet0")
	t.set_host("PRINT", "192.168.10.21", MASK)
	t.sim.dhcp_renew("PC-A")
	_assert_ip(t, "PC-A", "192.168.10.31", "192.168.10.1")


func test_a_full_pool_makes_no_offer() -> void:
	var t: TopoBuilder = _topo(false)
	_router(t, "R1").dhcp_pool.exclude("192.168.10.22", "192.168.10.254")
	_assert_reason(t.sim.dhcp_renew("PC-A"), R.NONE)
	_assert_reason(t.sim.dhcp_renew("PC-B"), R.NO_SERVER)
	# Its own binding still renews.
	_assert_reason(t.sim.dhcp_renew("PC-A"), R.NONE)


func test_a_full_pool_leaves_the_client_to_the_next_server() -> void:
	var t: TopoBuilder = _topo()
	_router(t, "HOME").dhcp_pool.exclude("192.168.1.100", "192.168.1.254")
	assert_str(t.sim.dhcp_renew("PC-A").lease.server_id).is_equal("R1")


# --- no offer, release, static ---------------------------------------------------


func test_a_failed_renew_keeps_the_old_lease() -> void:
	var t: TopoBuilder = _topo(false)
	t.sim.dhcp_renew("PC-A")
	t.sim.set_admin_up("S1:GigabitEthernet0/1", false)
	var r: DhcpResult = t.sim.dhcp_renew("PC-A")
	_assert_reason(r, R.NO_SERVER)
	assert_object(r.lease).is_null()
	_assert_ip(t, "PC-A", "192.168.10.21", "192.168.10.1")
	t.sim.set_admin_up("S1:FastEthernet0/1", false)
	_assert_reason(t.sim.dhcp_renew("PC-A"), R.MEDIA_DISCONNECTED)
	_assert_reason(t.sim.dhcp_release("PC-A"), R.MEDIA_DISCONNECTED)
	_assert_ip(t, "PC-A", "192.168.10.21", "192.168.10.1")


func test_a_release_clears_the_host_and_the_binding() -> void:
	var t: TopoBuilder = _topo(false)
	t.sim.dhcp_renew("PC-A")
	var r: DhcpResult = t.sim.dhcp_release("PC-A")
	_assert_reason(r, R.NONE)
	assert_bool(r.changed).is_true()
	_assert_ip(t, "PC-A", "", "")
	assert_str(_host(t).nic().mask).is_empty()
	assert_object(_host(t).lease).is_null()
	assert_dict(_router(t, "R1").dhcp_pool.bindings).is_empty()
	_assert_reason(t.sim.dhcp_release("PC-A"), R.NO_LEASE)
	assert_str(PingResult.reason_name(t.sim.ping("PC-A", "192.168.10.1").fail_reason)).is_equal("NO_IP")


func test_a_release_the_server_cannot_hear_leaves_its_binding() -> void:
	var t: TopoBuilder = _topo(false)
	t.sim.dhcp_renew("PC-A")
	t.sim.set_admin_up("S1:GigabitEthernet0/1", false)
	_assert_reason(t.sim.dhcp_release("PC-A"), R.NONE)
	assert_dict(_router(t, "R1").dhcp_pool.bindings).is_equal({"PC-A": "192.168.10.21"})


func test_static_hosts_and_other_devices_have_no_lease() -> void:
	var t: TopoBuilder = _topo()
	_host(t).dhcp = false
	for r: DhcpResult in [t.sim.dhcp_check("PC-A"), t.sim.dhcp_renew("PC-A"), t.sim.dhcp_release("PC-A")]:
		_assert_reason(r, R.NOT_DHCP)
	for id: String in ["R1", "S1", "nope"]:
		_assert_reason(t.sim.dhcp_renew(id), R.NOT_A_HOST)


func test_a_typed_address_ends_dhcp() -> void:
	var t: TopoBuilder = _topo(false)
	t.sim.dhcp_renew("PC-A")
	# Even the very address it had: the adapter is static from now on.
	assert_bool(t.sim.set_host_network("PC-A", "192.168.10.21", MASK, "192.168.10.1").changed).is_true()
	assert_bool(_host(t).dhcp).is_false()
	assert_object(_host(t).lease).is_null()
	_assert_reason(t.sim.dhcp_renew("PC-A"), R.NOT_DHCP)


func test_a_locked_host_renews_but_refuses_a_typed_address() -> void:
	var t: TopoBuilder = _topo(false)
	_host(t).locked = true
	_assert_reason(t.sim.dhcp_renew("PC-A"), R.NONE)
	assert_int(t.sim.set_host_network("PC-A", "192.168.10.50", MASK, "192.168.10.1").reason).is_equal(ConfigResult.Reason.LOCKED)
	assert_bool(_host(t).dhcp).is_true()
	_assert_reason(t.sim.dhcp_release("PC-A"), R.NONE)


# --- read-only check, signals, MACs ----------------------------------------------


func test_a_check_changes_nothing() -> void:
	var t: TopoBuilder = _topo()
	var fired: Array[String] = []
	t.sim.events.config_changed.connect(func(id: String) -> void: fired.append(id))
	assert_str(t.sim.dhcp_check("PC-A").lease.ip).is_equal("192.168.1.100")
	_assert_ip(t, "PC-A", "", "")
	assert_dict(_router(t, "HOME").dhcp_pool.bindings).is_empty()
	assert_array(fired).is_empty()


func test_config_changed_fires_once_per_real_change() -> void:
	var t: TopoBuilder = _topo()
	var fired: Array[String] = []
	t.sim.events.config_changed.connect(func(id: String) -> void: fired.append(id))
	t.sim.dhcp_renew("PC-A")
	t.sim.dhcp_renew("PC-A")
	assert_array(fired).is_equal(["PC-A"])
	t.sim.dhcp_release("PC-A")
	t.sim.dhcp_release("PC-A")
	assert_array(fired).is_equal(["PC-A", "PC-A"])


func test_the_result_is_a_copy() -> void:
	var t: TopoBuilder = _topo()
	t.sim.dhcp_renew("PC-A").lease.ip = "1.2.3.4"
	assert_str(_host(t).lease.ip).is_equal("192.168.1.100")


func test_macs_are_fixed_and_unique() -> void:
	var t: TopoBuilder = _topo()
	assert_str(t.sim.host_mac("PC-A")).is_equal("020000000001")
	assert_str(t.sim.host_mac("PC-B")).is_equal("020000000002")
	assert_str(t.sim.host_mac("R1")).is_empty()
	assert_str(t.sim.host_mac("nope")).is_empty()
