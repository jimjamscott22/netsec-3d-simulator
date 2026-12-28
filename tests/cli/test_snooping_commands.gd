class_name TestSnoopingCommands
extends GdUnitTestSuite
## `ip dhcp snooping`, its `vlan` and `trust` forms, and the two `show`
## commands on a switch (task 6.3).

var _sim: NetworkSim
var _s: CliSession


func before_test() -> void:
	_sim = TopoBuilder.rogue_dhcp().sim
	_s = _sim.open_session("S1")
	_run(["enable", "configure terminal"])


func _run(lines: Array) -> void:
	for line: String in lines:
		var r: CliResult = _s.submit(line)
		assert_bool(r.ok).override_failure_message(line + "\n" + r.output).is_true()


func _g(lines: Array) -> String:
	return "\n".join(PackedStringArray(lines))


func _view() -> Dictionary:
	return _sim.device_view("S1").dhcp_snooping()


# --- parse and state ---------------------------------------------------------------


func test_the_commands_and_their_no_forms_change_the_switch() -> void:
	_run(["ip dhcp snooping", "ip dhcp snooping vlan 10", "interface g0/1", "ip dhcp snooping trust"])
	assert_dict(_view()).is_equal({"enabled": true, "vlans": [10], "trusted_ports": ["GigabitEthernet0/1"]})
	_run(["no ip dhcp snooping trust", "exit", "no ip dhcp snooping vlan 10"])
	assert_dict(_view()).is_equal({"enabled": true, "vlans": [], "trusted_ports": []})
	_run(["no ip dhcp snooping"])
	assert_bool(_view()["enabled"]).is_false()


func test_abbreviations() -> void:
	_run(["ip dh sn", "ip dhc snoop vl 10", "int g0/1", "ip dh sn tr"])
	assert_dict(_view()).is_equal({"enabled": true, "vlans": [10], "trusted_ports": ["GigabitEthernet0/1"]})


func test_the_vlan_form_works_from_interface_mode() -> void:
	_run(["interface fa0/5", "ip dhcp snooping vlan 10"])
	assert_array(_view()["vlans"]).is_equal([10])
	assert_str(_s.prompt()).is_equal("S1(config)#")


func test_bad_forms_change_nothing() -> void:
	assert_str(_s.submit("ip dhcp").output).is_equal(CommandRegistry.ERR_INCOMPLETE)
	assert_str(_s.submit("ip dhcp snooping vlan").output).is_equal(CommandRegistry.ERR_INCOMPLETE)
	for line: String in ["ip dhcp snooping vlan 0", "ip dhcp snooping vlan 4095", "ip dhcp snooping vlan ten", "ip dhcp snooping trust"]:
		var r: CliResult = _s.submit(line)
		assert_bool(r.ok).override_failure_message(line).is_false()
		assert_str(r.output).contains("% Invalid input detected")
	assert_dict(_view()).is_equal({"enabled": false, "vlans": [], "trusted_ports": []})


func test_routers_have_none_of_it() -> void:
	var r1: CliSession = _sim.open_session("R1")
	for line: String in ["enable", "configure terminal"]:
		r1.submit(line)
	assert_bool(r1.submit("ip dhcp snooping").ok).is_false()
	assert_bool(r1.submit("do show ip dhcp snooping").ok).is_false()


func test_help_lists_the_words() -> void:
	assert_str(_s.help("ip dhcp ")).contains("snooping")
	assert_str(_s.help("ip dhcp snooping ")).contains("vlan").contains("<cr>")
	_run(["interface g0/1"])
	assert_str(_s.help("ip dhcp snooping ")).contains("trust")


# --- show ip dhcp snooping -----------------------------------------------------------


func test_show_golden_when_set_up() -> void:
	_run(["ip dhcp snooping", "ip dhcp snooping vlan 30", "ip dhcp snooping vlan 10", "interface g0/1", "ip dhcp snooping trust"])
	assert_str(_s.submit("do show ip dhcp snooping").output).is_equal(_g([
		"Switch DHCP snooping is enabled",
		"DHCP snooping is configured on following VLANs:",
		"10,30",
		"DHCP snooping is operational on following VLANs:",
		"10",
		"",
		"DHCP snooping trust/rate is configured on the following Interfaces:",
		"",
		"Interface                  Trusted    Rate limit (pps)",
		"-----------------------    -------    ----------------",
		"GigabitEthernet0/1         yes        unlimited",
	]))


func test_show_with_only_the_vlan_command_says_it_is_not_running() -> void:
	_run(["ip dhcp snooping vlan 10"])
	assert_str(_s.submit("do sh ip dh sn").output).starts_with(_g([
		"Switch DHCP snooping is disabled",
		"DHCP snooping is configured on following VLANs:",
		"10",
		"DHCP snooping is operational on following VLANs:",
		"none",
	]))


# --- show ip dhcp snooping binding ------------------------------------------------------


func test_show_binding_golden() -> void:
	_run(["ip dhcp snooping", "ip dhcp snooping vlan 10", "interface g0/1", "ip dhcp snooping trust"])
	_sim.dhcp_renew("PC-B")
	_sim.dhcp_renew("PC-A")
	assert_str(_s.submit("do show ip dhcp snooping binding").output).is_equal(_g([
		"MacAddress          IpAddress        Lease(sec)  Type           VLAN  Interface",
		"------------------  ---------------  ----------  -------------  ----  --------------------",
		"02:00:00:00:00:02   192.168.10.21    infinite    dhcp-snooping  10    FastEthernet0/2",
		"02:00:00:00:00:01   192.168.10.22    infinite    dhcp-snooping  10    FastEthernet0/1",
		"Total number of bindings: 2",
	]))


func test_the_shows_work_in_user_exec() -> void:
	var user: CliSession = _sim.open_session("S1")
	assert_bool(user.submit("show ip dhcp snooping").ok).is_true()
	assert_str(user.submit("sh ip dhcp snoop bind").output).ends_with("\nTotal number of bindings: 0")


# --- show running-config ------------------------------------------------------------------


func test_running_config_lines_can_be_typed_back_in() -> void:
	_run(["ip dhcp snooping", "ip dhcp snooping vlan 10", "ip dhcp snooping vlan 20", "interface g0/1", "ip dhcp snooping trust"])
	var text: String = CliFormatters.running_config(_sim.get_device("S1"))
	assert_str(text).contains(_g([
		"!",
		"ip dhcp snooping vlan 10",
		"ip dhcp snooping vlan 20",
		"ip dhcp snooping",
		"!",
		"vlan 10",
	]))
	assert_str(text).contains("interface GigabitEthernet0/1\n switchport access vlan 10\n switchport mode access\n ip dhcp snooping trust\n!")


func test_running_config_says_nothing_by_default() -> void:
	assert_str(CliFormatters.running_config(_sim.get_device("S1"))).not_contains("snooping")
