class_name TestIosCommands
extends GdUnitTestSuite

const INVALID: String = "% Invalid input detected at '^' marker."
const INCOMPLETE: String = "% Incomplete command."

const PRIV: CliMode.Id = CliMode.Id.PRIV_EXEC
const GLOBAL: CliMode.Id = CliMode.Id.GLOBAL_CONFIG
const IFACE: CliMode.Id = CliMode.Id.INTERFACE_CONFIG
const VLAN: CliMode.Id = CliMode.Id.VLAN_CONFIG

var _t: TopoBuilder
var _r: CliSession
var _s: CliSession
var _configs: int = 0


func before_test() -> void:
	_t = TopoBuilder.new()
	_t.add("router_2port", "R1")
	_t.add("switch_24", "S1")
	_t.add("pc", "PC-A")
	_t.add("pc", "PC-B")
	_t.cable("PC-A:Ethernet0", "S1:FastEthernet0/1")
	_t.cable("PC-B:Ethernet0", "S1:FastEthernet0/2")
	_t.cable("S1:GigabitEthernet0/1", "R1:GigabitEthernet0/0")
	_t.set_host("PC-A", "192.168.10.10", "255.255.255.0", "192.168.10.1")
	_t.set_host("PC-B", "192.168.20.10", "255.255.255.0", "192.168.20.1")
	_r = _open("R1")
	_s = _open("S1")
	_configs = 0
	_t.sim.events.config_changed.connect(func(_id: String) -> void: _configs += 1)


func _open(device_id: String) -> CliSession:
	return CliSession.new(_t.sim, device_id, IosCommands.registry_for(_t.sim.get_device(device_id)))


## Runs each line and fails the test on the first one that is rejected.
func _all(session: CliSession, lines: Array) -> void:
	for line: String in lines:
		var res: CliResult = session.submit(line)
		assert_bool(res.ok).override_failure_message("'%s' failed: %s" % [line, res.output]).is_true()


func _config(session: CliSession, lines: Array = []) -> void:
	_all(session, ["enable", "configure terminal"])
	_all(session, lines)


func _caret(session: CliSession, col: int) -> String:
	return " ".repeat(session.prompt().length() + col) + "^\n" + INVALID


func _router() -> Router:
	return _t.sim.get_device("R1")


func _switch() -> Switch:
	return _t.sim.get_device("S1")


# --- which devices get a CLI ------------------------------------------------


func test_registry_is_per_device_kind_and_shared() -> void:
	var router_reg: CommandRegistry = IosCommands.registry_for(_router())
	var switch_reg: CommandRegistry = IosCommands.registry_for(_switch())
	assert_object(router_reg).is_not_null()
	assert_object(switch_reg).is_not_null()
	assert_bool(router_reg == switch_reg).is_false()
	assert_bool(IosCommands.registry_for(_router()) == router_reg).is_true()


func test_hosts_have_no_ios_cli() -> void:
	assert_object(IosCommands.registry_for(_t.sim.get_device("PC-A"))).is_null()


# --- hostname ---------------------------------------------------------------


func test_hostname_changes_state_and_prompt() -> void:
	_config(_r, ["hostname EDGE"])
	assert_str(_router().hostname).is_equal("EDGE")
	assert_str(_r.prompt()).is_equal("EDGE(config)#")
	assert_int(_configs).is_equal(1)


func test_hostname_abbreviation_and_missing_argument() -> void:
	_config(_s, ["host SW1"])
	assert_str(_switch().hostname).is_equal("SW1")
	var res: CliResult = _s.submit("hostname")
	assert_bool(res.ok).is_false()
	assert_str(res.output).is_equal(INCOMPLETE)


# --- enable secret and username (task 4.1) -------------------------------------


func test_enable_secret_sets_the_secret_on_routers_and_switches() -> void:
	_config(_r, ["enable secret cisco123"])
	_config(_s, ["ena sec class"])
	assert_str(_router().enable_secret).is_equal("cisco123")
	assert_str(_switch().enable_secret).is_equal("class")
	assert_int(_configs).is_equal(2)


func test_no_enable_secret_clears_it() -> void:
	_config(_r, ["enable secret cisco123", "no enable secret"])
	assert_str(_router().enable_secret).is_empty()
	_all(_r, ["no ena sec cisco123"])  # IOS also takes the old secret after no
	assert_int(_configs).is_equal(2)


## In config mode `en` could be `end` or `enable`, as on IOS.
func test_en_is_ambiguous_in_config_mode() -> void:
	_config(_r)
	assert_str(_r.submit("en sec x").output).starts_with("% Ambiguous command")
	assert_str(_router().enable_secret).is_empty()


func test_enable_secret_needs_a_word() -> void:
	_config(_r)
	assert_str(_r.submit("enable secret").output).is_equal(INCOMPLETE)
	assert_str(_r.submit("enable").output).is_equal(INCOMPLETE)
	assert_str(_router().enable_secret).is_empty()


func test_a_secret_set_from_the_cli_guards_enable() -> void:
	_config(_r, ["enable secret cisco123", "end", "disable"])
	assert_bool(_r.submit("enable").ok).is_true()
	assert_bool(_r.is_password_prompt()).is_true()
	_all(_r, ["cisco123"])
	assert_int(_r.mode()).is_equal(PRIV)


func test_username_secret_adds_a_local_user() -> void:
	_config(_r, ["username admin secret s3cret", "user ops sec two"])
	assert_array(_router().users.keys()).is_equal(["admin", "ops"])
	assert_str(_router().users["admin"]).is_equal("s3cret")
	_all(_r, ["username admin secret changed"])
	assert_str(_router().users["admin"]).is_equal("changed")
	assert_int(_configs).is_equal(3)


func test_no_username_removes_the_user() -> void:
	_config(_s, ["username admin secret x", "no username admin"])
	assert_bool(_switch().users.is_empty()).is_true()
	_all(_s, ["no username ghost"])
	assert_int(_configs).is_equal(2)


func test_incomplete_username_commands_change_nothing() -> void:
	_config(_r)
	for line: String in ["username", "username admin", "username admin secret", "no username"]:
		var res: CliResult = _r.submit(line)
		assert_bool(res.ok).override_failure_message(line).is_false()
		assert_str(res.output).override_failure_message(line).is_equal(INCOMPLETE)
	assert_bool(_router().users.is_empty()).is_true()
	assert_int(_configs).is_equal(0)


func test_enable_secret_and_username_are_global_config_commands() -> void:
	_all(_r, ["enable"])
	assert_str(_r.submit("username admin secret x").output).is_equal(_caret(_r, 0))
	_config(_r, ["interface g0/0"])
	# A sub-mode falls back to global config commands.
	_all(_r, ["username admin secret x"])
	assert_bool(_router().users.has("admin")).is_true()


func test_help_lists_the_secret_commands() -> void:
	_config(_r)
	assert_str(_r.help("")).contains("enable").contains("username")
	assert_str(_r.help("enable ")).contains("secret")
	assert_str(_r.help("username admin ")).contains("secret")
	assert_str(_r.complete("username admin s")).is_equal("username admin secret ")


# --- SSH setup: domain name, RSA key, vty lines (task 4.2) ------------------------


const RSA_OK: String = "The name for the keys will be: EDGE.lab.local\n% The key modulus size is 1024 bits\n% Generating 1024 bit RSA keys, keys will be non-exportable...\n[OK]"


func test_ip_domain_name_on_routers_and_switches() -> void:
	_config(_r, ["ip domain-name lab.local"])
	_config(_s, ["ip domain-n corp.example"])
	assert_str(_router().domain_name).is_equal("lab.local")
	assert_str(_switch().domain_name).is_equal("corp.example")
	_all(_r, ["no ip domain-name"])
	assert_str(_router().domain_name).is_empty()
	assert_int(_configs).is_equal(3)
	assert_str(_r.submit("ip domain-name").output).is_equal(INCOMPLETE)


func test_crypto_key_refuses_the_factory_hostname_then_a_missing_domain() -> void:
	_config(_r, ["hostname Router"])
	var res: CliResult = _r.submit("crypto key generate rsa")
	assert_bool(res.ok).is_false()
	assert_str(res.output).is_equal("% Please define a hostname other than Router.")
	_all(_r, ["hostname EDGE"])
	res = _r.submit("crypto key generate rsa")
	assert_bool(res.ok).is_false()
	assert_str(res.output).is_equal("% Please define a domain-name first.")
	assert_bool(_router().has_rsa_key).is_false()


func test_crypto_key_on_a_switch_names_the_switch_default() -> void:
	_config(_s, ["hostname Switch"])
	assert_str(_s.submit("cry key gen rsa").output).is_equal("% Please define a hostname other than Switch.")


func test_crypto_key_generates_a_key_named_after_host_and_domain() -> void:
	_config(_r, ["hostname EDGE", "ip domain-name lab.local"])
	var res: CliResult = _r.submit("cry k g r")
	assert_bool(res.ok).is_true()
	assert_str(res.output).is_equal(RSA_OK)
	assert_bool(_router().has_rsa_key).is_true()
	# Again: the same text, and the key is kept.
	_configs = 0
	assert_str(_r.submit("crypto key generate rsa").output).is_equal(RSA_OK)
	assert_int(_configs).is_equal(0)


func test_line_vty_enters_line_config() -> void:
	_config(_r, ["line vty 0 4"])
	assert_int(_r.mode()).is_equal(CliMode.Id.LINE_CONFIG)
	assert_str(_r.prompt()).is_equal("R1(config-line)#")
	assert_str(_r.context_line()).is_equal("vty 0 4")
	_all(_r, ["exit"])
	assert_int(_r.mode()).is_equal(GLOBAL)


func test_line_vty_range_is_checked() -> void:
	_config(_r)
	for line: String in ["line vty 4 0", "line vty 0 16"]:
		assert_bool(_r.submit(line).ok).override_failure_message(line).is_false()
	assert_str(_r.submit("line vty 0").output).is_equal(INCOMPLETE)


func test_transport_input_ssh_and_login_local_set_the_lines_in_range() -> void:
	_config(_r, ["line vty 0 4", "transport input ssh", "login local"])
	_config(_s, ["li vty 0 15", "trans in ssh", "logi lo"])
	for n in 16:
		assert_bool(_router().vty_lines[n].transport_ssh).is_equal(n <= 4)
		assert_bool(_router().vty_lines[n].login_local).is_equal(n <= 4)
		assert_bool(_switch().vty_lines[n].transport_ssh and _switch().vty_lines[n].login_local).is_true()
	assert_int(_configs).is_equal(4)


func test_no_forms_turn_the_line_options_off() -> void:
	_config(_r, ["line vty 0 4", "transport input ssh", "login local", "no transport input ssh", "no login local"])
	assert_bool(_router().vty_lines[0].transport_ssh or _router().vty_lines[0].login_local).is_false()
	assert_int(_configs).is_equal(4)


func test_line_commands_only_work_in_line_config() -> void:
	_config(_r)
	assert_str(_r.submit("login local").output).is_equal(_caret(_r, 0))
	assert_str(_r.submit("transport input ssh").output).is_equal(_caret(_r, 0))


func test_help_lists_the_ssh_setup_commands() -> void:
	_config(_r)
	assert_str(_r.help("")).contains("crypto").contains("line")
	assert_str(_r.help("ip ")).contains("domain-name")
	assert_str(_r.help("line ")).contains("vty")
	_all(_r, ["line vty 0 4"])
	assert_str(_r.help("")).contains("transport").contains("login")
	assert_str(_r.help("transport input ")).contains("ssh")


# --- interface --------------------------------------------------------------


func test_interface_enters_interface_config_with_any_alias() -> void:
	_config(_r)
	for alias: String in ["interface g0/0", "int gi0/0", "interface GigabitEthernet0/0", "int gig0/0"]:
		_all(_r, [alias])
		assert_int(_r.mode()).is_equal(IFACE)
		assert_str(_r.context_interface()).is_equal("GigabitEthernet0/0")
		assert_str(_r.prompt()).is_equal("R1(config-if)#")
		_all(_r, ["exit"])


func test_interface_on_a_router_creates_the_subinterface() -> void:
	_config(_r, ["interface g0/0.10"])
	assert_int(_r.mode()).is_equal(IFACE)
	assert_str(_r.context_interface()).is_equal("GigabitEthernet0/0.10")
	assert_str(_r.prompt()).is_equal("R1(config-subif)#")
	var sub: Interface = _router().interface("Gi0/0.10")
	assert_object(sub).is_not_null()
	assert_str(sub.parent).is_equal("GigabitEthernet0/0")
	assert_bool(sub.admin_up).is_true()
	assert_int(_configs).is_equal(1)


func test_entering_an_existing_subinterface_changes_nothing() -> void:
	_config(_r, ["interface g0/0.10", "exit"])
	_configs = 0
	_all(_r, ["interface g0/0.10"])
	assert_int(_r.mode()).is_equal(IFACE)
	assert_int(_configs).is_equal(0)


func test_interface_that_does_not_exist_is_invalid_at_the_name() -> void:
	_config(_r)
	for bad: String in ["interface g0/5", "interface g0/5.10", "interface f0/0"]:
		var res: CliResult = _r.submit(bad)
		assert_bool(res.ok).is_false()
		assert_str(res.output).is_equal(_caret(_r, "interface ".length()))
		assert_int(_r.mode()).is_equal(GLOBAL)
	assert_int(_configs).is_equal(0)


func test_a_switch_has_no_subinterfaces() -> void:
	_config(_s)
	var res: CliResult = _s.submit("interface g0/1.10")
	assert_bool(res.ok).is_false()
	assert_str(res.output).is_equal(_caret(_s, "interface ".length()))
	assert_object(_switch().interface("Gi0/1.10")).is_null()
	assert_int(_s.mode()).is_equal(GLOBAL)


func test_interface_from_inside_interface_config_switches_context() -> void:
	_config(_r, ["interface g0/0.10", "interface g0/1"])
	assert_str(_r.context_interface()).is_equal("GigabitEthernet0/1")
	assert_str(_r.prompt()).is_equal("R1(config-if)#")
	_all(_r, ["exit"])
	assert_int(_r.mode()).is_equal(GLOBAL)


# --- shutdown ---------------------------------------------------------------


func test_no_shutdown_and_shutdown_change_admin_state() -> void:
	_config(_r, ["interface g0/1"])
	assert_bool(_router().interface("Gi0/1").admin_up).is_false()
	_all(_r, ["no shutdown"])
	assert_bool(_router().interface("Gi0/1").admin_up).is_true()
	_all(_r, ["shutdown"])
	assert_bool(_router().interface("Gi0/1").admin_up).is_false()


func test_shutdown_abbreviations() -> void:
	_config(_r, ["interface g0/1", "no shut"])
	assert_bool(_router().interface("Gi0/1").admin_up).is_true()
	_all(_r, ["shut"])
	assert_bool(_router().interface("Gi0/1").admin_up).is_false()


func test_no_shutdown_brings_the_cabled_link_up() -> void:
	assert_bool(_t.sim.is_oper_up("R1:Gi0/0")).is_false()
	_config(_r, ["interface g0/0", "no shutdown"])
	assert_bool(_t.sim.is_oper_up("R1:Gi0/0")).is_true()
	assert_bool(_t.sim.is_oper_up("S1:Gi0/1")).is_true()


func test_shutdown_on_a_switch_port() -> void:
	_config(_s, ["interface fa0/1", "shutdown"])
	assert_bool(_switch().interface("Fa0/1").admin_up).is_false()
	assert_bool(_t.sim.is_oper_up("PC-A:Eth0")).is_false()
	_all(_s, ["no shutdown"])
	assert_bool(_t.sim.is_oper_up("PC-A:Eth0")).is_true()


func test_repeating_shutdown_emits_no_config_change() -> void:
	_config(_r, ["interface g0/1", "shutdown"])
	assert_int(_configs).is_equal(0)


func test_shutdown_is_only_valid_in_interface_config() -> void:
	_config(_r)
	assert_str(_r.submit("shutdown").output).is_equal(_caret(_r, 0))


# --- ip address -------------------------------------------------------------


func test_ip_address_sets_address_and_mask() -> void:
	_config(_r, ["interface g0/1", "ip address 10.0.0.1 255.255.255.252"])
	var i: Interface = _router().interface("Gi0/1")
	assert_str(i.ip).is_equal("10.0.0.1")
	assert_str(i.mask).is_equal("255.255.255.252")
	assert_int(_configs).is_equal(1)


func test_ip_address_abbreviations_and_overwrite() -> void:
	_config(_r, ["int g0/1", "ip add 10.0.0.1 255.255.255.0", "ip addr 10.0.0.2 255.255.0.0"])
	var i: Interface = _router().interface("Gi0/1")
	assert_str(i.ip).is_equal("10.0.0.2")
	assert_str(i.mask).is_equal("255.255.0.0")


func test_no_ip_address_clears_it() -> void:
	_config(_r, ["interface g0/1", "ip address 10.0.0.1 255.255.255.0", "no ip address"])
	assert_bool(_router().interface("Gi0/1").has_address()).is_false()
	_all(_r, ["ip address 10.0.0.1 255.255.255.0", "no ip address 10.0.0.1 255.255.255.0"])
	assert_bool(_router().interface("Gi0/1").has_address()).is_false()


func test_ip_address_on_a_subinterface() -> void:
	_config(_r, ["interface g0/0.10", "ip address 192.168.10.1 255.255.255.0"])
	assert_str(_router().interface("Gi0/0.10").ip).is_equal("192.168.10.1")


func test_ip_address_bad_arguments() -> void:
	_config(_r, ["interface g0/1"])
	var res: CliResult = _r.submit("ip address 10.0.0.300 255.255.255.0")
	assert_str(res.output).is_equal(_caret(_r, "ip address ".length()))
	res = _r.submit("ip address 10.0.0.1 255.0.255.0")
	assert_str(res.output).is_equal(_caret(_r, "ip address 10.0.0.1 ".length()))
	assert_str(_r.submit("ip address 10.0.0.1").output).is_equal(INCOMPLETE)
	assert_bool(_router().interface("Gi0/1").has_address()).is_false()


func test_ip_address_is_not_a_switch_command() -> void:
	_config(_s, ["interface fa0/1"])
	var res: CliResult = _s.submit("ip address 10.0.0.1 255.255.255.0")
	assert_bool(res.ok).is_false()
	# Switches know `ip` (ip domain-name, task 4.2) but not `ip address`, as on a Catalyst.
	assert_str(res.output).is_equal(_caret(_s, 3))
	assert_bool(_switch().interface("Fa0/1").has_address()).is_false()
	assert_int(_configs).is_equal(0)


# --- encapsulation ----------------------------------------------------------


func test_encapsulation_dot1q_tags_the_subinterface() -> void:
	_config(_r, ["interface g0/0.10", "encapsulation dot1Q 10"])
	assert_int(_router().interface("Gi0/0.10").dot1q_vlan).is_equal(10)
	assert_int(_configs).is_equal(2)


func test_encapsulation_abbreviations_and_case() -> void:
	_config(_r, ["interface g0/0.20", "enc dot1q 20"])
	assert_int(_router().interface("Gi0/0.20").dot1q_vlan).is_equal(20)
	_all(_r, ["encapsulation DOT1Q 30"])
	assert_int(_router().interface("Gi0/0.20").dot1q_vlan).is_equal(30)


func test_encapsulation_is_rejected_on_a_physical_interface() -> void:
	_config(_r, ["interface g0/0"])
	var res: CliResult = _r.submit("encapsulation dot1Q 10")
	assert_bool(res.ok).is_false()
	assert_str(res.output).is_equal(_caret(_r, 0))
	assert_int(_configs).is_equal(0)


func test_encapsulation_bad_vlan_ids() -> void:
	_config(_r, ["interface g0/0.10"])
	assert_str(_r.submit("encapsulation dot1Q 0").output).is_equal(_caret(_r, "encapsulation dot1Q ".length()))
	assert_str(_r.submit("encapsulation dot1Q 4095").output).is_equal(_caret(_r, "encapsulation dot1Q ".length()))
	assert_str(_r.submit("encapsulation dot1Q").output).is_equal(INCOMPLETE)
	assert_int(_router().interface("Gi0/0.10").dot1q_vlan).is_equal(0)


func test_encapsulation_is_not_a_switch_command() -> void:
	_config(_s, ["interface g0/1"])
	assert_str(_s.submit("encapsulation dot1Q 10").output).is_equal(_caret(_s, 0))


# --- vlan and name ----------------------------------------------------------


func test_vlan_creates_and_enters_vlan_config() -> void:
	_config(_s, ["vlan 10"])
	assert_int(_s.mode()).is_equal(VLAN)
	assert_int(_s.context_vlan()).is_equal(10)
	assert_str(_s.prompt()).is_equal("S1(config-vlan)#")
	assert_str(_switch().vlans[10]).is_equal("VLAN0010")
	assert_int(_configs).is_equal(1)


func test_name_names_the_vlan() -> void:
	_config(_s, ["vlan 10", "name Sales"])
	assert_str(_switch().vlans[10]).is_equal("Sales")
	_all(_s, ["exit", "vlan 20", "na Engineering"])
	assert_str(_switch().vlans[20]).is_equal("Engineering")
	assert_str(_switch().vlans[10]).is_equal("Sales")


func test_reentering_a_vlan_keeps_its_name() -> void:
	_config(_s, ["vlan 10", "name Sales", "exit", "vlan 10"])
	assert_str(_switch().vlans[10]).is_equal("Sales")
	assert_int(_s.context_vlan()).is_equal(10)


func test_vlan_one_exists_and_can_be_entered() -> void:
	_config(_s, ["vlan 1"])
	assert_int(_s.mode()).is_equal(VLAN)
	assert_int(_configs).is_equal(0)


func test_vlan_from_another_vlan_replaces_it() -> void:
	_config(_s, ["vlan 10", "vlan 20"])
	assert_int(_s.context_vlan()).is_equal(20)
	_all(_s, ["exit"])
	assert_int(_s.mode()).is_equal(GLOBAL)


func test_vlan_bad_ids() -> void:
	_config(_s)
	assert_str(_s.submit("vlan 0").output).is_equal(_caret(_s, "vlan ".length()))
	assert_str(_s.submit("vlan 4095").output).is_equal(_caret(_s, "vlan ".length()))
	assert_str(_s.submit("vlan abc").output).is_equal(_caret(_s, "vlan ".length()))
	assert_str(_s.submit("vlan").output).is_equal(INCOMPLETE)
	assert_int(_switch().vlans.size()).is_equal(1)


func test_vlan_and_name_are_not_router_commands() -> void:
	_config(_r)
	assert_str(_r.submit("vlan 10").output).is_equal(_caret(_r, 0))
	assert_int(_r.mode()).is_equal(GLOBAL)


func test_name_is_only_valid_in_vlan_config() -> void:
	_config(_s)
	assert_str(_s.submit("name Sales").output).is_equal(_caret(_s, 0))
	_all(_s, ["interface fa0/1"])
	assert_str(_s.submit("name Sales").output).is_equal(_caret(_s, 0))


# --- switchport -------------------------------------------------------------


func test_switchport_mode_trunk_and_access() -> void:
	_config(_s, ["interface g0/1", "switchport mode trunk"])
	assert_int(_switch().interface("Gi0/1").mode).is_equal(Interface.Mode.TRUNK)
	_all(_s, ["switchport mode access"])
	assert_int(_switch().interface("Gi0/1").mode).is_equal(Interface.Mode.ACCESS)


func test_switchport_abbreviations() -> void:
	_config(_s, ["int g0/1", "sw mo tr"])
	assert_int(_switch().interface("Gi0/1").mode).is_equal(Interface.Mode.TRUNK)
	_all(_s, ["switchport mode acc"])
	assert_int(_switch().interface("Gi0/1").mode).is_equal(Interface.Mode.ACCESS)


func test_switchport_access_vlan() -> void:
	_config(_s, ["interface fa0/1", "switchport access vlan 10"])
	assert_int(_switch().interface("Fa0/1").access_vlan).is_equal(10)
	_all(_s, ["sw acc vl 20"])
	assert_int(_switch().interface("Fa0/1").access_vlan).is_equal(20)


func test_switchport_access_vlan_does_not_create_the_vlan() -> void:
	_config(_s, ["interface fa0/1", "switchport access vlan 10"])
	assert_bool(_switch().vlans.has(10)).is_false()


func test_switchport_incomplete_and_invalid() -> void:
	_config(_s, ["interface fa0/1"])
	assert_str(_s.submit("switchport mode").output).is_equal(INCOMPLETE)
	assert_str(_s.submit("switchport access vlan").output).is_equal(INCOMPLETE)
	assert_str(_s.submit("switchport mode dynamic").output).is_equal(_caret(_s, "switchport mode ".length()))
	assert_str(_s.submit("switchport access vlan 5000").output).is_equal(_caret(_s, "switchport access vlan ".length()))
	assert_int(_switch().interface("Fa0/1").access_vlan).is_equal(1)
	assert_int(_switch().interface("Fa0/1").mode).is_equal(Interface.Mode.ACCESS)


func test_switchport_is_not_a_router_command() -> void:
	_config(_r, ["interface g0/0"])
	for line: String in ["switchport mode trunk", "switchport access vlan 10"]:
		var res: CliResult = _r.submit(line)
		assert_bool(res.ok).is_false()
		assert_str(res.output).is_equal(_caret(_r, 0))
	assert_int(_configs).is_equal(0)


# --- wrong mode -------------------------------------------------------------


func test_config_commands_are_invalid_outside_config_mode() -> void:
	_all(_r, ["enable"])
	for line: String in ["hostname X", "interface g0/0", "ip address 10.0.0.1 255.255.255.0"]:
		var res: CliResult = _r.submit(line)
		assert_bool(res.ok).is_false()
		assert_str(res.output).is_equal(_caret(_r, 0))
	assert_str(_router().hostname).is_equal("R1")


func test_interface_commands_are_invalid_in_global_config() -> void:
	_config(_s)
	for line: String in ["shutdown", "switchport mode trunk", "switchport access vlan 10"]:
		assert_str(_s.submit(line).output).is_equal(_caret(_s, 0))


# --- help and completion ----------------------------------------------------


func test_switch_help_lists_switchport_options() -> void:
	_config(_s, ["interface fa0/1"])
	assert_str(_s.help("switchport ")).contains("access").contains("mode")
	assert_str(_s.help("switchport mode ")).contains("access").contains("trunk").not_contains("dynamic")
	assert_str(_s.help("switchport access vlan ")).contains("<1-4094>")


func test_router_help_lists_router_only_commands() -> void:
	_config(_r, ["interface g0/0.10"])
	var top: String = _r.help("")
	assert_str(top).contains("encapsulation").contains("ip").contains("shutdown").not_contains("switchport")
	assert_str(_r.help("encapsulation ")).contains("dot1q")
	assert_str(_r.help("ip address ")).contains("A.B.C.D")


func test_tab_completes_the_new_keywords() -> void:
	_config(_s, ["interface fa0/1"])
	assert_str(_s.complete("switchp")).is_equal("switchport ")
	assert_str(_s.complete("switchport m")).is_equal("switchport mode ")
	assert_str(_s.complete("switchport mode t")).is_equal("switchport mode trunk ")
	assert_str(_s.complete("s")).is_equal("s")  # shutdown and switchport


# --- the M1 mission, built entirely through the CLI --------------------------


func test_router_on_a_stick_configured_by_cli_lets_the_pcs_ping() -> void:
	var before: PingResult = _t.sim.ping("PC-A", "192.168.20.10")
	assert_bool(before.success).is_false()

	_config(_s, [
		"vlan 10", "name Sales", "exit",
		"vlan 20", "name Engineering", "exit",
		"interface fa0/1", "switchport mode access", "switchport access vlan 10", "exit",
		"interface fa0/2", "switchport mode access", "switchport access vlan 20", "exit",
		"interface g0/1", "switchport mode trunk", "end",
	])
	_config(_r, [
		"interface g0/0", "no shutdown", "exit",
		"interface g0/0.10", "encapsulation dot1Q 10", "ip address 192.168.10.1 255.255.255.0", "exit",
		"interface g0/0.20", "encapsulation dot1Q 20", "ip address 192.168.20.1 255.255.255.0", "end",
	])

	var after: PingResult = _t.sim.ping("PC-A", "192.168.20.10")
	assert_bool(after.success).override_failure_message(
		"ping failed: %s" % PingResult.FailReason.keys()[after.fail_reason]
	).is_true()
	assert_array(after.hops).is_equal(["PC-A", "R1", "PC-B"])


# --- ip route (task 4.3) ----------------------------------------------------------


func test_ip_route_and_its_abbreviations() -> void:
	_config(_r, ["ip route 172.16.0.0 255.255.255.0 10.0.0.2", "ip ro 172.17.0.0 255.255.0.0 10.0.0.2", "ip rou 0.0.0.0 0.0.0.0 10.0.0.2"])
	assert_array(_router().static_routes).is_equal([
		{"network": "172.16.0.0", "mask": "255.255.255.0", "next_hop": "10.0.0.2"},
		{"network": "172.17.0.0", "mask": "255.255.0.0", "next_hop": "10.0.0.2"},
		{"network": "0.0.0.0", "mask": "0.0.0.0", "next_hop": "10.0.0.2"},
	])
	assert_int(_configs).is_equal(3)


func test_ip_route_shows_in_running_config() -> void:
	_config(_r, ["ip route 172.16.0.0 255.255.255.0 10.0.0.2"])
	assert_str(CliFormatters.running_config(_router())).contains("ip route 172.16.0.0 255.255.255.0 10.0.0.2\n!")


func test_ip_route_errors() -> void:
	_config(_r, ["interface g0/0", "ip address 10.0.0.1 255.255.255.252", "exit"])
	_configs = 0
	var res: CliResult = _r.submit("ip route 172.16.0.1 255.255.255.0 10.0.0.2")
	assert_bool(res.ok).is_false()
	assert_str(res.output).is_equal("%Inconsistent address and mask")
	res = _r.submit("ip route 172.16.0.0 255.255.255.0 10.0.0.1")
	assert_bool(res.ok).is_false()
	assert_str(res.output).is_equal("%Invalid next hop address (it's this router)")
	res = _r.submit("ip route 172.16.0.0 255.255.255.0")
	assert_bool(res.ok).is_false()
	assert_str(res.output).is_equal(INCOMPLETE)
	res = _r.submit("ip route 172.16.0.0 255.0.255.0 10.0.0.2")
	assert_bool(res.ok).is_false()
	assert_str(res.output).is_equal(_caret(_r, "ip route 172.16.0.0 ".length()))
	assert_array(_router().static_routes).is_empty()
	assert_int(_configs).is_equal(0)


func test_no_ip_route() -> void:
	_config(_r, [
		"ip route 172.16.0.0 255.255.255.0 10.0.0.2",
		"ip route 172.16.0.0 255.255.255.0 10.0.0.6",
		"ip route 0.0.0.0 0.0.0.0 10.0.0.2",
		"no ip route 172.16.0.0 255.255.255.0 10.0.0.2",
	])
	assert_int(_router().static_routes.size()).is_equal(2)
	_all(_r, ["no ip ro 0.0.0.0 0.0.0.0"])
	assert_array(_router().static_routes).is_equal([
		{"network": "172.16.0.0", "mask": "255.255.255.0", "next_hop": "10.0.0.6"},
	])
	var res: CliResult = _r.submit("no ip route 172.16.0.0 255.255.255.0 10.0.0.2")
	assert_bool(res.ok).is_false()
	assert_str(res.output).is_equal("%No matching route to delete")
	res = _r.submit("no ip route")
	assert_bool(res.ok).is_false()
	assert_str(res.output).is_equal(INCOMPLETE)
	assert_int(_router().static_routes.size()).is_equal(1)


func test_ip_route_is_not_a_switch_command() -> void:
	_config(_s)
	var res: CliResult = _s.submit("ip route 172.16.0.0 255.255.255.0 10.0.0.2")
	assert_bool(res.ok).is_false()
	assert_str(res.output).is_equal(_caret(_s, 3))


func test_ip_route_needs_global_config() -> void:
	_all(_r, ["enable"])
	var res: CliResult = _r.submit("ip route 172.16.0.0 255.255.255.0 10.0.0.2")
	assert_bool(res.ok).is_false()
	assert_array(_router().static_routes).is_empty()


func test_ip_route_help() -> void:
	_config(_r)
	assert_str(_r.help("ip ")).contains("route").contains("domain-name")
	assert_str(_r.help("ip route 172.16.0.0 255.255.255.0 ")).contains("A.B.C.D")
	_config(_s)
	assert_str(_s.help("ip ")).contains("domain-name").not_contains("route")
	assert_str(_r.complete("ip ro")).is_equal("ip route ")


# --- standard ACLs (task 5.1) -----------------------------------------------------


func _acl_texts(number: int) -> Array:
	return (_router().acls.get(number, []) as Array).map(func(e: AclEntry) -> String: return e.config_text())


func test_access_list_forms_and_abbreviations() -> void:
	_config(_r, [
		"access-list 10 deny 192.168.10.5",
		"access-list 10 deny host 192.168.10.6",
		"access-l 10 d h 192.168.10.7",
		"access 10 deny 192.168.20.0 0.0.0.255",
		"acc 10 perm any",
	])
	assert_array(_acl_texts(10)).is_equal([
		"deny   192.168.10.5", "deny   192.168.10.6", "deny   192.168.10.7",
		"deny   192.168.20.0 0.0.0.255", "permit any",
	])
	assert_int(_configs).is_equal(5)


func test_access_list_clears_the_host_bits_and_ignores_a_repeat() -> void:
	_config(_r, ["access-list 1 permit 172.16.4.9 0.0.255.255", "access-list 1 permit 172.16.0.0 0.0.255.255"])
	assert_array(_acl_texts(1)).is_equal(["permit 172.16.0.0 0.0.255.255"])
	assert_int(_configs).is_equal(1)


func test_access_list_errors() -> void:
	_config(_r)
	for line: String in ["access-list 10", "access-list 10 permit", "access-list 10 deny host"]:
		var res: CliResult = _r.submit(line)
		assert_bool(res.ok).override_failure_message(line).is_false()
		assert_str(res.output).override_failure_message(line).is_equal(INCOMPLETE)
	var bad: CliResult = _r.submit("access-list 100 permit any")
	assert_str(bad.output).is_equal(_caret(_r, "access-list ".length()))
	bad = _r.submit("access-list 1 allow any")
	assert_str(bad.output).is_equal(_caret(_r, "access-list 1 ".length()))
	bad = _r.submit("access-list 1 permit 10.0.0")
	assert_str(bad.output).is_equal(_caret(_r, "access-list 1 permit ".length()))
	assert_bool(_router().acls.is_empty()).is_true()
	assert_int(_configs).is_equal(0)


func test_no_access_list_deletes_the_whole_list() -> void:
	_config(_r, ["access-list 1 deny host 10.0.0.1", "access-list 1 permit any", "access-list 2 permit any"])
	# As on IOS, naming one entry still deletes list 1 entirely.
	_all(_r, ["no access-list 1 permit any"])
	assert_bool(_router().acls.has(1)).is_false()
	_all(_r, ["no access-l 2"])
	assert_bool(_router().acls.is_empty()).is_true()
	_all(_r, ["no access-list 3"])
	var res: CliResult = _r.submit("no access-list")
	assert_str(res.output).is_equal(INCOMPLETE)


func test_ip_access_group_in_and_out() -> void:
	_config(_r, ["interface g0/0", "ip access-group 1 in", "ip acc 2 o", "exit", "interface g0/0.10", "ip access-g 3 in"])
	assert_int(_t.sim.interface_at("R1:GigabitEthernet0/0").acl_in).is_equal(1)
	assert_int(_t.sim.interface_at("R1:GigabitEthernet0/0").acl_out).is_equal(2)
	assert_int(_t.sim.interface_at("R1:GigabitEthernet0/0.10").acl_in).is_equal(3)
	_all(_r, ["interface g0/0", "no ip access-group 9 in"])
	assert_int(_t.sim.interface_at("R1:GigabitEthernet0/0").acl_in).is_equal(0)
	assert_int(_t.sim.interface_at("R1:GigabitEthernet0/0").acl_out).is_equal(2)
	assert_int(_configs).is_equal(5)
	for line: String in ["ip access-group 1", "no ip access-group"]:
		assert_str(_r.submit(line).output).override_failure_message(line).is_equal(INCOMPLETE)
	assert_str(_r.submit("ip access-group 1 both").output).is_equal(_caret(_r, "ip access-group 1 ".length()))


func test_acls_are_router_only() -> void:
	_config(_s, [])
	var res: CliResult = _s.submit("access-list 1 permit any")
	assert_str(res.output).is_equal(_caret(_s, 0))
	_all(_s, ["interface fa0/1"])
	res = _s.submit("ip access-group 1 in")
	assert_bool(res.ok).is_false()
	_all(_s, ["end"])
	assert_str(_s.submit("show access-lists").output).is_equal(_caret(_s, "show ".length()))


func test_help_for_access_lists() -> void:
	_config(_r)
	assert_str(_r.help("")).contains("access-list")
	assert_str(_r.help("access-list ")).contains("<1-99>").contains("IP standard access list")
	var actions: String = _r.help("access-list 1 ")
	assert_str(actions).contains("permit").contains("Specify packets to forward").contains("deny").contains("Specify packets to reject")
	var match_help: String = _r.help("access-list 1 permit ")
	assert_str(match_help).contains("any").contains("host").contains("A.B.C.D").contains("Address to match")
	assert_str(_r.help("access-list 1 permit 10.0.0.0 ")).contains("Wildcard bits").contains("<cr>")
	_all(_r, ["interface g0/0"])
	assert_str(_r.help("ip ")).contains("access-group")
	assert_str(_r.help("ip access-group 1 ")).contains("in").contains("out")


func test_an_acl_typed_at_the_cli_blocks_the_ping() -> void:
	_t.access("S1:FastEthernet0/1", 10)
	_t.access("S1:FastEthernet0/2", 20)
	(_switch()).add_vlan(10, "V10")
	(_switch()).add_vlan(20, "V20")
	_t.trunk("S1:GigabitEthernet0/1")
	_config(_r, [
		"interface g0/0", "no shutdown",
		"interface g0/0.10", "encapsulation dot1q 10", "ip address 192.168.10.1 255.255.255.0",
		"interface g0/0.20", "encapsulation dot1q 20", "ip address 192.168.20.1 255.255.255.0",
	])
	assert_bool(_t.sim.ping("PC-A", "192.168.20.10").success).is_true()
	_all(_r, ["access-list 1 deny host 192.168.10.10", "access-list 1 permit any", "interface g0/0.20", "ip access-group 1 out"])
	var r: PingResult = _t.sim.ping("PC-A", "192.168.20.10")
	assert_str(PingResult.reason_name(r.fail_reason)).is_equal("ACL_DENIED")
	_all(_r, ["no ip access-group 1 out"])
	assert_bool(_t.sim.ping("PC-A", "192.168.20.10").success).is_true()


# --- static NAT (task 5.2) --------------------------------------------------------


func _nat_texts() -> Array:
	return _router().nat_rules.map(func(r: NatRule) -> String: return r.config_text())


func test_ip_nat_inside_source_static_and_abbreviations() -> void:
	_config(_r, [
		"ip nat inside source static 192.168.10.10 203.0.113.10",
		"ip nat in so st 192.168.10.11 203.0.113.11",
		"ip nat inside source static 192.168.10.10 203.0.113.10",
	])
	assert_array(_nat_texts()).is_equal([
		"ip nat inside source static 192.168.10.10 203.0.113.10",
		"ip nat inside source static 192.168.10.11 203.0.113.11",
	])
	assert_int(_configs).is_equal(2)


func test_ip_nat_static_errors() -> void:
	_config(_r, ["ip nat inside source static 192.168.10.10 203.0.113.10"])
	var res: CliResult = _r.submit("ip nat inside source static 192.168.10.10 203.0.113.99")
	assert_bool(res.ok).is_false()
	assert_str(res.output).is_equal("% 192.168.10.10 already mapped (192.168.10.10 -> 203.0.113.10)")
	res = _r.submit("ip nat inside source static 192.168.10.99 203.0.113.10")
	assert_str(res.output).is_equal("% similar static entry (192.168.10.10 -> 203.0.113.10) already exists")
	for line: String in ["ip nat inside source static", "ip nat inside source static 192.168.10.12", "ip nat inside source", "ip nat"]:
		res = _r.submit(line)
		assert_bool(res.ok).override_failure_message(line).is_false()
		assert_str(res.output).override_failure_message(line).is_equal(INCOMPLETE)
	res = _r.submit("ip nat inside source static 192.168.10 203.0.113.12")
	assert_str(res.output).is_equal(_caret(_r, "ip nat inside source static ".length()))
	assert_str(_r.submit("ip nat outside source static 1.1.1.1 2.2.2.2").output).is_equal(_caret(_r, "ip nat ".length()))
	assert_int(_router().nat_rules.size()).is_equal(1)
	assert_int(_configs).is_equal(1)


func test_no_ip_nat_inside_source_static() -> void:
	_config(_r, ["ip nat inside source static 192.168.10.10 203.0.113.10"])
	var res: CliResult = _r.submit("no ip nat inside source static 192.168.10.10 203.0.113.11")
	assert_bool(res.ok).is_false()
	assert_str(res.output).is_equal("% Translation not found")
	_all(_r, ["no ip nat in so st 192.168.10.10 203.0.113.10"])
	assert_bool(_router().nat_rules.is_empty()).is_true()
	assert_str(_r.submit("no ip nat inside source static").output).is_equal(INCOMPLETE)


func test_ip_nat_inside_and_outside_on_interfaces() -> void:
	_config(_r, ["interface g0/0", "ip nat inside", "exit", "interface g0/1", "ip nat out", "exit", "interface g0/0.10", "ip n i"])
	assert_int(_t.sim.interface_at("R1:GigabitEthernet0/0").nat_role).is_equal(NatRule.Role.INSIDE)
	assert_int(_t.sim.interface_at("R1:GigabitEthernet0/1").nat_role).is_equal(NatRule.Role.OUTSIDE)
	assert_int(_t.sim.interface_at("R1:GigabitEthernet0/0.10").nat_role).is_equal(NatRule.Role.INSIDE)
	# `no ip nat outside` on an inside port leaves it alone; the matching `no` clears it.
	_all(_r, ["no ip nat outside"])
	assert_int(_t.sim.interface_at("R1:GigabitEthernet0/0.10").nat_role).is_equal(NatRule.Role.INSIDE)
	_all(_r, ["no ip nat inside"])
	assert_int(_t.sim.interface_at("R1:GigabitEthernet0/0.10").nat_role).is_equal(NatRule.Role.NONE)
	# A new role replaces the old one.
	_all(_r, ["interface g0/0", "ip nat outside"])
	assert_int(_t.sim.interface_at("R1:GigabitEthernet0/0").nat_role).is_equal(NatRule.Role.OUTSIDE)
	# Five role changes, plus creating the subinterface.
	assert_int(_configs).is_equal(6)
	assert_str(_r.submit("ip nat").output).is_equal(INCOMPLETE)
	assert_str(_r.submit("ip nat sideways").output).is_equal(_caret(_r, "ip nat ".length()))


func test_nat_is_router_only() -> void:
	_config(_s, [])
	assert_str(_s.submit("ip nat inside source static 1.1.1.1 2.2.2.2").output).is_equal(_caret(_s, "ip ".length()))
	_all(_s, ["interface fa0/1"])
	assert_bool(_s.submit("ip nat inside").ok).is_false()
	_all(_s, ["end"])
	assert_bool(_s.submit("show ip nat translations").ok).is_false()


func test_help_for_nat() -> void:
	_config(_r)
	assert_str(_r.help("ip ")).contains("nat").contains("NAT configuration commands")
	assert_str(_r.help("ip nat ")).contains("inside").contains("Inside address translation")
	assert_str(_r.help("ip nat inside source ")).contains("static").contains("Specify static local->global mapping")
	assert_str(_r.help("ip nat inside source static ")).contains("A.B.C.D").contains("Inside local IP address")
	assert_str(_r.help("ip nat inside source static 192.168.10.10 ")).contains("Inside global IP address")
	_all(_r, ["interface g0/0"])
	assert_str(_r.help("ip nat ")).contains("inside").contains("outside").contains("Outside interface for address translation")
	_all(_r, ["end"])
	assert_str(_r.help("show ip ")).contains("nat")
	assert_str(_r.help("show ip nat ")).contains("translations").contains("Translation entries")


func test_nat_typed_at_the_cli_lets_the_outside_answer() -> void:
	_t.add("pc", "EXT")
	_t.cable("EXT:Ethernet0", "R1:GigabitEthernet0/1")
	_t.set_host("EXT", "203.0.113.50", "255.255.255.0")
	_t.set_host("PC-A", "192.168.10.10", "255.255.255.0", "192.168.10.1")
	_config(_r, [
		"interface g0/0", "no shutdown", "ip address 192.168.10.1 255.255.255.0",
		"interface g0/1", "no shutdown", "ip address 203.0.113.1 255.255.255.0",
	])
	assert_bool(_t.sim.ping("PC-A", "203.0.113.50").success).is_false()
	_all(_r, [
		"interface g0/0", "ip nat inside", "interface g0/1", "ip nat outside", "exit",
		"ip nat inside source static 192.168.10.10 203.0.113.10",
	])
	assert_bool(_t.sim.ping("PC-A", "203.0.113.50").success).is_true()
	assert_bool(_t.sim.ping("EXT", "203.0.113.10").success).is_true()


# --- global commands typed in a sub-mode ----------------------------------------


func test_a_global_command_in_config_if_drops_back_to_config() -> void:
	# Found in task 4.1: IOS leaves config-if for a command only (config) knows.
	_config(_r, ["interface g0/1", "ip address 10.0.0.1 255.255.255.252"])
	assert_int(_r.mode()).is_equal(IFACE)  # `ip address` belongs to config-if
	_all(_r, ["ip route 0.0.0.0 0.0.0.0 10.0.0.2"])  # same first word, global
	assert_int(_r.mode()).is_equal(GLOBAL)
	assert_str(_r.prompt()).is_equal("R1(config)#")
	assert_int(_router().static_routes.size()).is_equal(1)
	_all(_r, ["interface g0/1", "username admin secret Pa55word"])
	assert_str(_r.prompt()).is_equal("R1(config)#")
	_all(_r, ["line vty 0 4", "login local", "hostname EDGE"])
	assert_str(_r.prompt()).is_equal("EDGE(config)#")
	# The line typed after the global one is a (config) command again.
	assert_str(_r.submit("shutdown").output).is_equal(_caret(_r, 0))


func test_a_global_command_in_config_vlan_drops_back_to_config() -> void:
	_config(_s, ["vlan 20", "name SALES", "interface fa0/2"])
	assert_int(_s.mode()).is_equal(IFACE)
	_all(_s, ["vlan 30", "hostname CORE-SW"])
	assert_str(_s.prompt()).is_equal("CORE-SW(config)#")
	assert_str(_switch().vlans.get(20, "")).is_equal("SALES")


func test_each_sub_mode_lists_its_own_exit() -> void:
	_config(_r, ["interface g0/1"])
	assert_str(_r.help("")).contains("Exit from interface configuration mode")
	_all(_r, ["exit"])
	assert_int(_r.mode()).is_equal(GLOBAL)
	_all(_r, ["line vty 0 4"])
	assert_str(_r.help("")).contains("Exit from line configuration mode")
	_all(_r, ["end"])
	assert_int(_r.mode()).is_equal(PRIV)
