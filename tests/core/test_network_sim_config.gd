class_name TestNetworkSimConfig
extends GdUnitTestSuite

var _configs: Array[String] = []
var _states: Array = []


func _topo() -> TopoBuilder:
	var t := TopoBuilder.new(1)
	t.add("router_2port", "R1")
	t.add("switch_24", "S1")
	t.add("pc", "PC-A")
	t.cable("S1:GigabitEthernet0/1", "R1:GigabitEthernet0/0")
	_configs = []
	_states = []
	t.sim.events.config_changed.connect(func(id: String) -> void: _configs.append(id))
	t.sim.events.interface_state_changed.connect(func(port: String, up: bool) -> void: _states.append([port, up]))
	return t


func _assert_fails(r: ConfigResult, reason: ConfigResult.Reason) -> void:
	assert_bool(r.ok).is_false()
	assert_int(r.reason).is_equal(reason)
	assert_array(_configs).is_empty()


# --- hostname ---------------------------------------------------------------


func test_set_hostname() -> void:
	var t := _topo()
	var r: ConfigResult = t.sim.set_hostname("R1", "EDGE")
	assert_bool(r.ok and r.changed).is_true()
	assert_str(t.sim.get_device("R1").hostname).is_equal("EDGE")
	assert_array(_configs).is_equal(["R1"])


func test_set_hostname_same_value_is_silent() -> void:
	var t := _topo()
	var r: ConfigResult = t.sim.set_hostname("R1", "R1")
	assert_bool(r.ok).is_true()
	assert_bool(r.changed).is_false()
	assert_array(_configs).is_empty()


func test_set_hostname_rejections() -> void:
	var t := _topo()
	_assert_fails(t.sim.set_hostname("nope", "X"), ConfigResult.Reason.UNKNOWN_DEVICE)
	_assert_fails(t.sim.set_hostname("R1", ""), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.set_hostname("R1", "A B"), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.set_hostname("PC-A", "X"), ConfigResult.Reason.WRONG_DEVICE_TYPE)


# --- enable secret and local users (task 4.1) -----------------------------------


func test_set_enable_secret_and_clear_it() -> void:
	var t := _topo()
	var r: ConfigResult = t.sim.set_enable_secret("R1", "cisco123")
	assert_bool(r.ok and r.changed).is_true()
	assert_str(t.sim.get_device("R1").enable_secret).is_equal("cisco123")
	r = t.sim.set_enable_secret("R1", "")
	assert_bool(r.ok and r.changed).is_true()
	assert_str(t.sim.get_device("R1").enable_secret).is_empty()
	assert_array(_configs).is_equal(["R1", "R1"])


func test_set_enable_secret_same_value_is_silent() -> void:
	var t := _topo()
	t.sim.set_enable_secret("S1", "x")
	_configs.clear()
	var r: ConfigResult = t.sim.set_enable_secret("S1", "x")
	assert_bool(r.ok).is_true()
	assert_bool(r.changed).is_false()
	assert_bool(t.sim.set_enable_secret("R1", "").changed).is_false()
	assert_array(_configs).is_empty()


func test_set_enable_secret_rejections() -> void:
	var t := _topo()
	_assert_fails(t.sim.set_enable_secret("nope", "x"), ConfigResult.Reason.UNKNOWN_DEVICE)
	_assert_fails(t.sim.set_enable_secret("PC-A", "x"), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.set_enable_secret("R1", "a b"), ConfigResult.Reason.INVALID_VALUE)


func test_set_user_secret_adds_and_updates_in_place() -> void:
	var t := _topo()
	assert_bool(t.sim.set_user_secret("R1", "admin", "one").changed).is_true()
	assert_bool(t.sim.set_user_secret("R1", "ops", "two").changed).is_true()
	assert_bool(t.sim.set_user_secret("R1", "admin", "three").changed).is_true()
	var users: Dictionary = t.sim.get_device("R1").users
	assert_array(users.keys()).is_equal(["admin", "ops"])
	assert_str(users["admin"]).is_equal("three")
	assert_array(_configs).is_equal(["R1", "R1", "R1"])
	assert_bool(t.sim.set_user_secret("R1", "ops", "two").changed).is_false()
	assert_int(_configs.size()).is_equal(3)


func test_set_user_secret_rejections() -> void:
	var t := _topo()
	_assert_fails(t.sim.set_user_secret("nope", "a", "b"), ConfigResult.Reason.UNKNOWN_DEVICE)
	_assert_fails(t.sim.set_user_secret("PC-A", "a", "b"), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	for bad: Array in [["", "b"], ["a b", "c"], ["a", ""], ["a", "b c"]]:
		_assert_fails(t.sim.set_user_secret("R1", bad[0], bad[1]), ConfigResult.Reason.INVALID_VALUE)


func test_remove_user() -> void:
	var t := _topo()
	t.sim.set_user_secret("S1", "admin", "x")
	_configs.clear()
	assert_bool(t.sim.remove_user("S1", "ghost").changed).is_false()
	assert_array(_configs).is_empty()
	var r: ConfigResult = t.sim.remove_user("S1", "admin")
	assert_bool(r.ok and r.changed).is_true()
	assert_bool(t.sim.get_device("S1").users.is_empty()).is_true()
	assert_array(_configs).is_equal(["S1"])
	_configs.clear()
	_assert_fails(t.sim.remove_user("PC-A", "admin"), ConfigResult.Reason.WRONG_DEVICE_TYPE)


# --- SSH setup: domain name, RSA key, vty lines (task 4.2) ------------------------


func test_routers_and_switches_have_sixteen_default_vty_lines_and_hosts_none() -> void:
	var t := _topo()
	for id: String in ["R1", "S1"]:
		var lines: Array[VtyLine] = t.sim.get_device(id).vty_lines
		assert_int(lines.size()).is_equal(16)
		for line: VtyLine in lines:
			assert_bool(line.transport_ssh or line.login_local).is_false()
	assert_array(t.sim.get_device("PC-A").vty_lines).is_empty()


func test_set_domain_name_and_clear_it() -> void:
	var t := _topo()
	assert_bool(t.sim.set_domain_name("R1", "lab.local").changed).is_true()
	assert_str(t.sim.get_device("R1").domain_name).is_equal("lab.local")
	assert_bool(t.sim.set_domain_name("R1", "lab.local").changed).is_false()
	assert_bool(t.sim.set_domain_name("R1", "").changed).is_true()
	assert_array(_configs).is_equal(["R1", "R1"])
	_configs.clear()
	_assert_fails(t.sim.set_domain_name("PC-A", "x"), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.set_domain_name("R1", "a b"), ConfigResult.Reason.INVALID_VALUE)


func test_rsa_key_needs_a_hostname_of_its_own_then_a_domain_name() -> void:
	var t := _topo()
	t.sim.set_hostname("R1", "Router")
	t.sim.set_hostname("S1", "Switch")
	_configs.clear()
	_assert_fails(t.sim.generate_rsa_key("R1"), ConfigResult.Reason.DEFAULT_HOSTNAME)
	_assert_fails(t.sim.generate_rsa_key("S1"), ConfigResult.Reason.DEFAULT_HOSTNAME)
	t.sim.set_hostname("R1", "EDGE")
	_configs.clear()
	_assert_fails(t.sim.generate_rsa_key("R1"), ConfigResult.Reason.NO_DOMAIN_NAME)
	t.sim.set_domain_name("R1", "lab.local")
	_configs.clear()
	var r: ConfigResult = t.sim.generate_rsa_key("R1")
	assert_bool(r.ok and r.changed).is_true()
	assert_bool(t.sim.get_device("R1").has_rsa_key).is_true()
	assert_array(_configs).is_equal(["R1"])
	assert_bool(t.sim.generate_rsa_key("R1").changed).is_false()
	assert_int(_configs.size()).is_equal(1)
	_configs.clear()
	_assert_fails(t.sim.generate_rsa_key("PC-A"), ConfigResult.Reason.WRONG_DEVICE_TYPE)


func test_set_vty_option_changes_only_the_range() -> void:
	var t := _topo()
	var r: ConfigResult = t.sim.set_vty_option("R1", 0, 4, VtyLine.Option.TRANSPORT_SSH, true)
	assert_bool(r.ok and r.changed).is_true()
	var lines: Array[VtyLine] = t.sim.get_device("R1").vty_lines
	for n in 16:
		assert_bool(lines[n].transport_ssh).override_failure_message("line %d" % n).is_equal(n <= 4)
		assert_bool(lines[n].login_local).is_false()
	assert_bool(t.sim.set_vty_option("R1", 0, 4, VtyLine.Option.TRANSPORT_SSH, true).changed).is_false()
	assert_bool(t.sim.set_vty_option("R1", 3, 3, VtyLine.Option.TRANSPORT_SSH, false).changed).is_true()
	assert_bool(lines[3].transport_ssh).is_false()
	assert_array(_configs).is_equal(["R1", "R1"])


func test_set_vty_option_rejections() -> void:
	var t := _topo()
	_assert_fails(t.sim.set_vty_option("PC-A", 0, 4, VtyLine.Option.LOGIN_LOCAL, true), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.set_vty_option("nope", 0, 4, VtyLine.Option.LOGIN_LOCAL, true), ConfigResult.Reason.UNKNOWN_DEVICE)
	for bad: Vector2i in [Vector2i(-1, 2), Vector2i(4, 3), Vector2i(0, 16)]:
		_assert_fails(t.sim.set_vty_option("R1", bad.x, bad.y, VtyLine.Option.LOGIN_LOCAL, true), ConfigResult.Reason.INVALID_VALUE)


# --- shutdown ---------------------------------------------------------------


func test_no_shutdown_brings_a_cabled_port_up() -> void:
	var t := _topo()
	assert_bool(t.sim.is_oper_up("R1:Gi0/0")).is_false()
	var r: ConfigResult = t.sim.set_admin_up("R1:g0/0", true)
	assert_bool(r.ok and r.changed).is_true()
	assert_bool(t.sim.is_oper_up("R1:Gi0/0")).is_true()
	assert_array(_states).is_equal([["R1:GigabitEthernet0/0", true], ["S1:GigabitEthernet0/1", true]])
	assert_array(_configs).is_equal(["R1"])


func test_shutdown_takes_subinterfaces_down_too() -> void:
	var t := _topo()
	t.up("R1:Gi0/0")
	t.subif("R1", "Gi0/0.10", 10, "10.0.0.1", "255.255.255.0")
	_states.clear()
	t.sim.set_admin_up("R1:Gi0/0", false)
	assert_array(_states).is_equal([
		["R1:GigabitEthernet0/0", false],
		["R1:GigabitEthernet0/0.10", false],
		["S1:GigabitEthernet0/1", false],
	])


func test_shutdown_on_a_subinterface_flips_only_itself() -> void:
	var t := _topo()
	t.up("R1:Gi0/0")
	t.subif("R1", "Gi0/0.10", 10, "10.0.0.1", "255.255.255.0")
	_states.clear()
	t.sim.set_admin_up("R1:Gi0/0.10", false)
	assert_array(_states).is_equal([["R1:GigabitEthernet0/0.10", false]])
	assert_bool(t.sim.is_oper_up("R1:Gi0/0")).is_true()


func test_admin_state_unchanged_is_silent() -> void:
	var t := _topo()
	var r: ConfigResult = t.sim.set_admin_up("R1:Gi0/0", false)
	assert_bool(r.ok).is_true()
	assert_bool(r.changed).is_false()
	assert_array(_configs).is_empty()
	assert_array(_states).is_empty()


func test_admin_state_rejections() -> void:
	var t := _topo()
	_assert_fails(t.sim.set_admin_up("R1:Gi0/9", true), ConfigResult.Reason.UNKNOWN_INTERFACE)
	_assert_fails(t.sim.set_admin_up("PC-A:Eth0", false), ConfigResult.Reason.WRONG_DEVICE_TYPE)


# --- ip address -------------------------------------------------------------


func test_set_and_clear_ip_address() -> void:
	var t := _topo()
	var r: ConfigResult = t.sim.set_ip_address("R1:g0/1", "10.0.0.1", "255.255.255.0")
	assert_bool(r.ok and r.changed).is_true()
	var i: Interface = t.sim.interface_at("R1:Gi0/1")
	assert_str(i.ip).is_equal("10.0.0.1")
	assert_str(i.mask).is_equal("255.255.255.0")
	assert_array(_configs).is_equal(["R1"])
	_configs.clear()
	r = t.sim.clear_ip_address("R1:Gi0/1")
	assert_bool(r.ok and r.changed).is_true()
	assert_bool(i.has_address()).is_false()
	assert_array(_configs).is_equal(["R1"])


func test_ip_address_repeats_and_empty_clear_are_silent() -> void:
	var t := _topo()
	t.sim.set_ip_address("R1:Gi0/1", "10.0.0.1", "255.255.255.0")
	_configs.clear()
	assert_bool(t.sim.set_ip_address("R1:Gi0/1", "10.0.0.1", "255.255.255.0").changed).is_false()
	assert_bool(t.sim.clear_ip_address("R1:Gi0/0").changed).is_false()
	assert_array(_configs).is_empty()


func test_ip_address_rejections() -> void:
	var t := _topo()
	_assert_fails(t.sim.set_ip_address("R1:Gi0/9", "10.0.0.1", "255.255.255.0"), ConfigResult.Reason.UNKNOWN_INTERFACE)
	_assert_fails(t.sim.set_ip_address("R1:Gi0/1", "300.0.0.1", "255.255.255.0"), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.set_ip_address("R1:Gi0/1", "10.0.0.1", "255.0.255.0"), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.set_ip_address("S1:Fa0/1", "10.0.0.1", "255.255.255.0"), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.set_ip_address("PC-A:Eth0", "10.0.0.1", "255.255.255.0"), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.clear_ip_address("S1:Fa0/1"), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	assert_bool(t.sim.interface_at("R1:Gi0/1").has_address()).is_false()


# --- subinterfaces and dot1Q ------------------------------------------------


func test_create_subinterface() -> void:
	var t := _topo()
	var r: ConfigResult = t.sim.create_subinterface("R1", "g0/0.10")
	assert_bool(r.ok and r.changed).is_true()
	var sub: Interface = t.sim.interface_at("R1:Gi0/0.10")
	assert_object(sub).is_not_null()
	assert_str(sub.parent).is_equal("GigabitEthernet0/0")
	assert_bool(sub.admin_up).is_true()
	assert_int(sub.dot1q_vlan).is_equal(0)
	assert_array(_configs).is_equal(["R1"])


func test_create_existing_subinterface_is_silent() -> void:
	var t := _topo()
	t.sim.create_subinterface("R1", "g0/0.10")
	_configs.clear()
	var r: ConfigResult = t.sim.create_subinterface("R1", "Gi0/0.10")
	assert_bool(r.ok).is_true()
	assert_bool(r.changed).is_false()
	assert_array(_configs).is_empty()


func test_create_subinterface_rejections() -> void:
	var t := _topo()
	_assert_fails(t.sim.create_subinterface("nope", "g0/0.10"), ConfigResult.Reason.UNKNOWN_DEVICE)
	_assert_fails(t.sim.create_subinterface("S1", "g0/1.10"), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.create_subinterface("R1", "g0/0"), ConfigResult.Reason.NOT_SUBINTERFACE)
	_assert_fails(t.sim.create_subinterface("R1", "bogus"), ConfigResult.Reason.NOT_SUBINTERFACE)
	_assert_fails(t.sim.create_subinterface("R1", "g0/7.10"), ConfigResult.Reason.UNKNOWN_INTERFACE)


func test_set_dot1q_vlan() -> void:
	var t := _topo()
	t.sim.create_subinterface("R1", "g0/0.10")
	_configs.clear()
	var r: ConfigResult = t.sim.set_dot1q_vlan("R1:Gi0/0.10", 10)
	assert_bool(r.ok and r.changed).is_true()
	assert_int(t.sim.interface_at("R1:Gi0/0.10").dot1q_vlan).is_equal(10)
	assert_array(_configs).is_equal(["R1"])
	assert_bool(t.sim.set_dot1q_vlan("R1:Gi0/0.10", 10).changed).is_false()
	assert_array(_configs).has_size(1)


func test_dot1q_rejections() -> void:
	var t := _topo()
	t.sim.create_subinterface("R1", "g0/0.10")
	_configs.clear()
	_assert_fails(t.sim.set_dot1q_vlan("R1:Gi0/0", 10), ConfigResult.Reason.NOT_SUBINTERFACE)
	_assert_fails(t.sim.set_dot1q_vlan("R1:Gi0/0.10", 0), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.set_dot1q_vlan("R1:Gi0/0.10", 4095), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.set_dot1q_vlan("R1:Gi0/0.99", 10), ConfigResult.Reason.UNKNOWN_INTERFACE)
	_assert_fails(t.sim.set_dot1q_vlan("S1:Fa0/1", 10), ConfigResult.Reason.WRONG_DEVICE_TYPE)


# --- switch VLANs and ports -------------------------------------------------


func test_create_vlan_uses_the_ios_default_name() -> void:
	var t := _topo()
	var r: ConfigResult = t.sim.create_vlan("S1", 10)
	assert_bool(r.ok and r.changed).is_true()
	assert_str((t.sim.get_device("S1") as Switch).vlans[10]).is_equal("VLAN0010")
	assert_array(_configs).is_equal(["S1"])
	assert_bool(t.sim.create_vlan("S1", 10).changed).is_false()
	assert_bool(t.sim.create_vlan("S1", 1).changed).is_false()
	assert_array(_configs).has_size(1)


func test_create_vlan_keeps_an_existing_name() -> void:
	var t := _topo()
	t.sim.create_vlan("S1", 10)
	t.sim.set_vlan_name("S1", 10, "Sales")
	t.sim.create_vlan("S1", 10)
	assert_str((t.sim.get_device("S1") as Switch).vlans[10]).is_equal("Sales")


func test_create_vlan_rejections() -> void:
	var t := _topo()
	_assert_fails(t.sim.create_vlan("nope", 10), ConfigResult.Reason.UNKNOWN_DEVICE)
	_assert_fails(t.sim.create_vlan("R1", 10), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.create_vlan("S1", 0), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.create_vlan("S1", 4095), ConfigResult.Reason.INVALID_VALUE)


func test_set_vlan_name() -> void:
	var t := _topo()
	t.sim.create_vlan("S1", 10)
	_configs.clear()
	var r: ConfigResult = t.sim.set_vlan_name("S1", 10, "Sales")
	assert_bool(r.ok and r.changed).is_true()
	assert_str((t.sim.get_device("S1") as Switch).vlans[10]).is_equal("Sales")
	assert_array(_configs).is_equal(["S1"])
	assert_bool(t.sim.set_vlan_name("S1", 10, "Sales").changed).is_false()
	assert_array(_configs).has_size(1)


func test_set_vlan_name_rejections() -> void:
	var t := _topo()
	_assert_fails(t.sim.set_vlan_name("S1", 10, "Sales"), ConfigResult.Reason.INVALID_VALUE)
	t.sim.create_vlan("S1", 10)
	_configs.clear()
	_assert_fails(t.sim.set_vlan_name("S1", 10, ""), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.set_vlan_name("S1", 10, "A B"), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.set_vlan_name("R1", 10, "Sales"), ConfigResult.Reason.WRONG_DEVICE_TYPE)


func test_switchport_mode() -> void:
	var t := _topo()
	var i: Interface = t.sim.interface_at("S1:Gi0/1")
	assert_int(i.mode).is_equal(Interface.Mode.ACCESS)
	var r: ConfigResult = t.sim.set_switchport_mode("S1:g0/1", Interface.Mode.TRUNK)
	assert_bool(r.ok and r.changed).is_true()
	assert_int(i.mode).is_equal(Interface.Mode.TRUNK)
	assert_array(_configs).is_equal(["S1"])
	assert_bool(t.sim.set_switchport_mode("S1:g0/1", Interface.Mode.TRUNK).changed).is_false()
	assert_array(_configs).has_size(1)


func test_access_vlan_need_not_exist() -> void:
	var t := _topo()
	var r: ConfigResult = t.sim.set_access_vlan("S1:fa0/1", 10)
	assert_bool(r.ok and r.changed).is_true()
	assert_int(t.sim.interface_at("S1:Fa0/1").access_vlan).is_equal(10)
	assert_bool((t.sim.get_device("S1") as Switch).vlans.has(10)).is_false()
	assert_array(_configs).is_equal(["S1"])
	assert_bool(t.sim.set_access_vlan("S1:fa0/1", 10).changed).is_false()
	assert_array(_configs).has_size(1)


func test_switchport_rejections() -> void:
	var t := _topo()
	_assert_fails(t.sim.set_switchport_mode("S1:Fa0/99", Interface.Mode.TRUNK), ConfigResult.Reason.UNKNOWN_INTERFACE)
	_assert_fails(t.sim.set_switchport_mode("R1:Gi0/0", Interface.Mode.TRUNK), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.set_switchport_mode("PC-A:Eth0", Interface.Mode.TRUNK), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.set_access_vlan("R1:Gi0/0", 10), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.set_access_vlan("S1:Fa0/1", 0), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.set_access_vlan("S1:Fa0/1", 4095), ConfigResult.Reason.INVALID_VALUE)
	assert_int(t.sim.interface_at("S1:Fa0/1").access_vlan).is_equal(1)


# --- host addressing (PC shell `ipconfig /set`) -------------------------------


func _host_ip() -> String:
	return "192.168.10.10"


func test_set_host_network() -> void:
	var t := _topo()
	var r: ConfigResult = t.sim.set_host_network("PC-A", _host_ip(), "255.255.255.0", "192.168.10.1")
	assert_bool(r.ok and r.changed).is_true()
	var pc: Host = t.sim.get_device("PC-A")
	assert_str(pc.nic().ip).is_equal(_host_ip())
	assert_str(pc.nic().mask).is_equal("255.255.255.0")
	assert_str(pc.gateway).is_equal("192.168.10.1")
	assert_array(_configs).is_equal(["PC-A"])


func test_set_host_network_repeat_is_silent() -> void:
	var t := _topo()
	t.sim.set_host_network("PC-A", _host_ip(), "255.255.255.0", "192.168.10.1")
	_configs.clear()
	var r: ConfigResult = t.sim.set_host_network("PC-A", _host_ip(), "255.255.255.0", "192.168.10.1")
	assert_bool(r.ok).is_true()
	assert_bool(r.changed).is_false()
	assert_array(_configs).is_empty()
	assert_bool(t.sim.set_host_network("PC-A", _host_ip(), "255.255.255.0", "192.168.10.2").changed).is_true()
	assert_array(_configs).has_size(1)


func test_set_host_network_allows_a_gateway_off_the_hosts_subnet() -> void:
	var t := _topo()
	var r: ConfigResult = t.sim.set_host_network("PC-A", _host_ip(), "255.255.255.0", "10.9.9.9")
	assert_bool(r.ok).is_true()
	assert_str((t.sim.get_device("PC-A") as Host).gateway).is_equal("10.9.9.9")


func test_set_host_network_rejections() -> void:
	var t := _topo()
	_assert_fails(t.sim.set_host_network("nope", _host_ip(), "255.255.255.0", "192.168.10.1"), ConfigResult.Reason.UNKNOWN_DEVICE)
	_assert_fails(t.sim.set_host_network("R1", _host_ip(), "255.255.255.0", "192.168.10.1"), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.set_host_network("S1", _host_ip(), "255.255.255.0", "192.168.10.1"), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.set_host_network("PC-A", "300.1.1.1", "255.255.255.0", "192.168.10.1"), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.set_host_network("PC-A", _host_ip(), "255.0.255.0", "192.168.10.1"), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.set_host_network("PC-A", _host_ip(), "255.255.255.0", "gateway"), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.set_host_network("PC-A", _host_ip(), "255.255.255.0", ""), ConfigResult.Reason.INVALID_VALUE)
	assert_bool((t.sim.get_device("PC-A") as Host).nic().has_address()).is_false()


func test_a_locked_host_refuses_addressing_changes() -> void:
	var t := _topo()
	var pc: Host = t.sim.get_device("PC-A")
	t.set_host("PC-A", "192.168.10.10", "255.255.255.0", "192.168.10.1")
	pc.locked = true
	_assert_fails(t.sim.set_host_network("PC-A", "10.0.0.5", "255.0.0.0", "10.0.0.1"), ConfigResult.Reason.LOCKED)
	assert_str(pc.nic().ip).is_equal("192.168.10.10")
	assert_str(pc.nic().mask).is_equal("255.255.255.0")
	assert_str(pc.gateway).is_equal("192.168.10.1")


func test_a_locked_host_says_locked_before_it_checks_the_values() -> void:
	var t := _topo()
	(t.sim.get_device("PC-A") as Host).locked = true
	_assert_fails(t.sim.set_host_network("PC-A", "junk", "junk", "junk"), ConfigResult.Reason.LOCKED)


func test_no_other_config_call_can_readdress_a_host() -> void:
	var t := _topo()
	t.set_host("PC-A", "192.168.10.10", "255.255.255.0", "192.168.10.1")
	(t.sim.get_device("PC-A") as Host).locked = true
	_assert_fails(t.sim.set_ip_address("PC-A:Ethernet0", "10.0.0.5", "255.0.0.0"), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.clear_ip_address("PC-A:Ethernet0"), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.set_admin_up("PC-A:Ethernet0", false), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.set_hostname("PC-A", "Other"), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	assert_str((t.sim.get_device("PC-A") as Host).nic().ip).is_equal("192.168.10.10")
	assert_bool(t.sim.interface_at("PC-A:Ethernet0").admin_up).is_true()


# --- static routes (task 4.3) ----------------------------------------------------


func test_add_static_route() -> void:
	var t := _topo()
	var r: ConfigResult = t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.2")
	assert_bool(r.ok and r.changed).is_true()
	assert_array((t.sim.get_device("R1") as Router).static_routes).is_equal([
		{"network": "172.16.0.0", "mask": "255.255.255.0", "next_hop": "10.0.0.2"},
	])
	assert_array(_configs).is_equal(["R1"])


func test_adding_the_same_route_again_is_silent() -> void:
	var t := _topo()
	t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.2")
	_configs.clear()
	var r: ConfigResult = t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.2")
	assert_bool(r.ok).is_true()
	assert_bool(r.changed).is_false()
	assert_array(_configs).is_empty()
	assert_int((t.sim.get_device("R1") as Router).static_routes.size()).is_equal(1)


func test_a_second_next_hop_for_a_prefix_is_a_second_route() -> void:
	var t := _topo()
	t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.2")
	t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.6")
	assert_int((t.sim.get_device("R1") as Router).static_routes.size()).is_equal(2)


func test_add_static_route_rejections() -> void:
	var t := _topo()
	t.set_ip("R1:GigabitEthernet0/0", "10.0.0.1", "255.255.255.252")
	_assert_fails(t.sim.add_static_route("nope", "172.16.0.0", "255.255.255.0", "10.0.0.2"), ConfigResult.Reason.UNKNOWN_DEVICE)
	_assert_fails(t.sim.add_static_route("S1", "172.16.0.0", "255.255.255.0", "10.0.0.2"), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.add_static_route("PC-A", "172.16.0.0", "255.255.255.0", "10.0.0.2"), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.add_static_route("R1", "172.16.0", "255.255.255.0", "10.0.0.2"), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.add_static_route("R1", "172.16.0.0", "255.0.255.0", "10.0.0.2"), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", ""), ConfigResult.Reason.INVALID_VALUE)
	_assert_fails(t.sim.add_static_route("R1", "172.16.0.1", "255.255.255.0", "10.0.0.2"), ConfigResult.Reason.INCONSISTENT_MASK)
	_assert_fails(t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.1"), ConfigResult.Reason.NEXT_HOP_IS_SELF)
	assert_array((t.sim.get_device("R1") as Router).static_routes).is_empty()


func test_remove_static_route_by_next_hop() -> void:
	var t := _topo()
	t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.2")
	t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.6")
	_configs.clear()
	var r: ConfigResult = t.sim.remove_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.2")
	assert_bool(r.ok and r.changed).is_true()
	assert_array((t.sim.get_device("R1") as Router).static_routes).is_equal([
		{"network": "172.16.0.0", "mask": "255.255.255.0", "next_hop": "10.0.0.6"},
	])
	assert_array(_configs).is_equal(["R1"])


func test_remove_static_route_without_a_next_hop_drops_every_route_to_the_prefix() -> void:
	var t := _topo()
	t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.2")
	t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.6")
	t.sim.add_static_route("R1", "0.0.0.0", "0.0.0.0", "10.0.0.2")
	_configs.clear()
	assert_bool(t.sim.remove_static_route("R1", "172.16.0.0", "255.255.255.0").ok).is_true()
	assert_array((t.sim.get_device("R1") as Router).static_routes).is_equal([
		{"network": "0.0.0.0", "mask": "0.0.0.0", "next_hop": "10.0.0.2"},
	])
	assert_array(_configs).is_equal(["R1"])


func test_remove_static_route_rejections() -> void:
	var t := _topo()
	t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.2")
	_configs.clear()
	_assert_fails(t.sim.remove_static_route("S1", "172.16.0.0", "255.255.255.0"), ConfigResult.Reason.WRONG_DEVICE_TYPE)
	_assert_fails(t.sim.remove_static_route("R1", "172.16.0.0", "255.255.0.0"), ConfigResult.Reason.NO_MATCHING_ROUTE)
	_assert_fails(t.sim.remove_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.9"), ConfigResult.Reason.NO_MATCHING_ROUTE)
	_assert_fails(t.sim.remove_static_route("R1", "172.16.0.5", "255.255.255.0"), ConfigResult.Reason.INCONSISTENT_MASK)
	_assert_fails(t.sim.remove_static_route("R1", "172.16.0.0", "255.255.255.0", "junk"), ConfigResult.Reason.INVALID_VALUE)
	assert_int((t.sim.get_device("R1") as Router).static_routes.size()).is_equal(1)


func test_a_route_loaded_from_a_scenario_matches_by_value() -> void:
	var t := _topo()
	(t.sim.get_device("R1") as Router).static_routes.append({"network": "172.16.0.0", "mask": "255.255.255.0", "next_hop": "10.0.0.2"})
	assert_bool(t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.2").changed).is_false()
	assert_bool(t.sim.remove_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.2").ok).is_true()
