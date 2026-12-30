class_name TestArpCommands
extends GdUnitTestSuite
## `arp -a` on a PC and the switch commands for Dynamic ARP Inspection
## (task 7.2), on M7's layout. MACs in id order: IMPLANT 1, INTRA 2, PC-A 3,
## PC-B 4, PRINT 5; R1 is 0200.0100.0001.

const PRINT_ENTRY: String = "permit ip host 192.168.10.20 mac host 0200.0000.0005"

var _sim: NetworkSim
var _s: CliSession
var _pc: ShellSession


func before_test() -> void:
	_sim = TopoBuilder.arp_spoof().sim
	_s = _sim.open_session("S1")
	_pc = _sim.open_session("PC-A")
	_run(["enable", "configure terminal"])


func _run(lines: Array) -> void:
	for line: String in lines:
		var r: CliResult = _s.submit(line)
		assert_bool(r.ok).override_failure_message(line + "\n" + r.output).is_true()


func _g(lines: Array) -> String:
	return "\n".join(PackedStringArray(lines))


func _switch() -> Switch:
	return _sim.get_device("S1")


func _protect() -> void:
	_run(["ip arp inspection vlan 10", "interface g0/1", "ip arp inspection trust", "exit"])


func _allow_printer() -> void:
	_run(["arp access-list PRINT-ARP", PRINT_ENTRY, "exit", "ip arp inspection filter PRINT-ARP vlan 10"])


func _show(line: String) -> String:
	_s.submit("end")
	var r: CliResult = _s.submit(line)
	assert_bool(r.ok).override_failure_message(line + "\n" + r.output).is_true()
	return r.output


# --- PC shell ----------------------------------------------------------------------


func test_arp_a_shows_the_spoofed_gateway_with_the_implants_mac() -> void:
	assert_str(_pc.submit("arp -a").output).is_equal(_g([
		"",
		"Interface: 192.168.10.22 --- 0x2",
		"  Internet Address      Physical Address      Type",
		"  192.168.10.1          02-00-00-00-00-01     dynamic",
		"  192.168.10.20         02-00-00-00-00-05     dynamic",
		"  192.168.10.21         02-00-00-00-00-01     dynamic",
		"  192.168.10.23         02-00-00-00-00-01     dynamic",
	]))


func test_arp_a_after_protection_shows_the_real_gateway_and_loses_the_printer() -> void:
	_protect()
	assert_str(_pc.submit("arp -a").output).is_equal(_g([
		"",
		"Interface: 192.168.10.22 --- 0x2",
		"  Internet Address      Physical Address      Type",
		"  192.168.10.1          02-00-01-00-00-01     dynamic",
		"  192.168.10.21         02-00-00-00-00-01     dynamic",
		"  192.168.10.23         02-00-00-00-00-04     dynamic",
	]))


func test_arp_a_without_an_address_says_no_entries() -> void:
	_pc.submit("ipconfig /release")
	assert_str(_pc.submit("arp -a").output).is_equal("No ARP Entries Found.")


# --- switch: parse and state -------------------------------------------------------


func test_the_commands_and_their_no_forms_change_the_switch() -> void:
	_protect()
	_allow_printer()
	var sw: Switch = _switch()
	assert_array(sw.arp_inspection_vlans).is_equal([10])
	assert_bool(_sim.interface_at("S1:GigabitEthernet0/1").arp_trusted).is_true()
	assert_array(sw.arp_acls["PRINT-ARP"]).has_size(1)
	assert_str(sw.arp_filters[10]).is_equal("PRINT-ARP")
	_run(["no ip arp inspection filter OTHER vlan 10"])
	assert_str(sw.arp_filters[10]).is_equal("PRINT-ARP")
	_run(["no ip arp inspection filter PRINT-ARP vlan 10", "arp access-list PRINT-ARP", "no " + PRINT_ENTRY])
	assert_dict(sw.arp_filters).is_empty()
	assert_array(sw.arp_acls["PRINT-ARP"]).is_empty()
	_run(["exit", "no arp access-list PRINT-ARP", "interface g0/1", "no ip arp inspection trust", "exit", "no ip arp inspection vlan 10"])
	assert_dict(sw.arp_acls).is_empty()
	assert_array(sw.arp_inspection_vlans).is_empty()
	assert_bool(_sim.interface_at("S1:GigabitEthernet0/1").arp_trusted).is_false()


func test_abbreviations_and_the_sub_mode() -> void:
	_run(["ip arp ins vl 10", "arp access PRINT-ARP"])
	assert_str(_s.prompt()).is_equal("S1(config-arp-nacl)#")
	_run(["per ip h 192.168.10.20 mac h 0200.0000.0005", "deny ip host 192.168.10.1 mac host 0200.0000.0001", "exit"])
	assert_str(_s.prompt()).is_equal("S1(config)#")
	_run(["ip arp ins fil PRINT-ARP vl 10", "int g0/1", "ip arp ins tr", "arp access-list OTHER", "ip arp inspection vlan 20"])
	assert_str(_s.prompt()).is_equal("S1(config)#")
	assert_array(_switch().arp_inspection_vlans).is_equal([10, 20])
	assert_array(_switch().arp_acls["PRINT-ARP"]).has_size(2)


func test_end_leaves_the_sub_mode() -> void:
	_run(["arp access-list A", "end"])
	assert_str(_s.prompt()).is_equal("S1#")


func test_mac_host_rejects_the_windows_form() -> void:
	_run(["arp access-list A"])
	for mac: String in ["02-00-00-00-00-05", "02:00:00:00:00:05", "020000000005", "0200.0000", "0200.0000.000g"]:
		var r: CliResult = _s.submit("permit ip host 192.168.10.20 mac host " + mac)
		assert_bool(r.ok).override_failure_message(mac).is_false()
		assert_str(r.output).contains("% Invalid input detected")
	assert_array(_switch().arp_acls["A"]).is_empty()
	_run(["permit ip host 192.168.10.20 mac host 0200.00AB.CDEF"])
	assert_str((_switch().arp_acls["A"][0] as ArpAclEntry).mac).is_equal("020000abcdef")


func test_routers_have_none_of_these_commands() -> void:
	var r: CliSession = _sim.open_session("R1")
	r.submit("enable")
	r.submit("configure terminal")
	for line: String in ["ip arp inspection vlan 10", "arp access-list A"]:
		assert_bool(r.submit(line).ok).override_failure_message(line).is_false()


# --- switch: show ------------------------------------------------------------------


func test_show_ip_arp_inspection() -> void:
	_protect()
	_allow_printer()
	_run(["ip arp inspection vlan 20"])
	assert_str(_show("show ip arp inspection")).is_equal(_g([
		"",
		"Source Mac Validation      : Disabled",
		"Destination Mac Validation : Disabled",
		"IP Address Validation      : Disabled",
		"",
		" Vlan     Configuration    Operation   ACL Match          Static ACL",
		" ----     -------------    ---------   ---------          ----------",
		"   10     Enabled          Active      PRINT-ARP          No",
		"   20     Enabled          Inactive",
	]))


func test_show_ip_arp_inspection_log_lists_what_is_dropped_now() -> void:
	_protect()
	assert_str(_show("show ip arp inspection log")).is_equal(_g([
		"Interface   Vlan  Sender MAC      Sender IP        Reason",
		"---------   ----  --------------  ---------------  ---------",
		"Fa0/5       10    0200.0000.0001  192.168.10.1     DHCP Deny",
		"Fa0/5       10    0200.0000.0005  192.168.10.20    DHCP Deny",
		"Fa0/5       10    0200.0000.0001  192.168.10.22    DHCP Deny",
		"Fa0/5       10    0200.0000.0001  192.168.10.23    DHCP Deny",
	]))
	_run(["configure terminal", "arp access-list X", "deny ip host 192.168.10.20 mac host 0200.0000.0005", "exit", "ip arp inspection filter X vlan 10"])
	assert_str(_show("show ip arp inspection log")).contains("0200.0000.0005  192.168.10.20    ACL Deny")


func test_the_log_is_empty_without_inspection() -> void:
	assert_str(_show("show ip arp inspection log")).is_equal(_g([
		"Interface   Vlan  Sender MAC      Sender IP        Reason",
		"---------   ----  --------------  ---------------  ---------",
	]))


func test_show_arp_access_list() -> void:
	assert_str(_show("show arp access-list")).is_equal("")
	_s.submit("configure terminal")
	_allow_printer()
	_run(["arp access-list EMPTY"])
	assert_str(_show("show arp access-list")).is_equal(_g([
		"ARP access list PRINT-ARP",
		"    " + PRINT_ENTRY,
		"ARP access list EMPTY",
	]))


func test_running_config_lines_can_be_typed_back() -> void:
	_protect()
	_allow_printer()
	var config: String = _show("show running-config")
	assert_str(config).contains(_g([
		"arp access-list PRINT-ARP",
		" " + PRINT_ENTRY,
		"!",
		"ip arp inspection vlan 10",
		"ip arp inspection filter PRINT-ARP vlan 10",
		"!",
	]))
	assert_str(config).contains(" ip arp inspection trust")


func test_no_forms_without_arguments_are_incomplete() -> void:
	for line: String in ["no arp access-list", "no ip arp inspection vlan", "no ip arp inspection filter"]:
		var r: CliResult = _s.submit(line)
		assert_str(r.output).override_failure_message(line).is_equal("% Incomplete command.")
		assert_bool(r.ok).is_false()
	_run(["arp access-list X"])
	for line: String in ["no permit ip host", "no deny ip host 192.168.10.20 mac host"]:
		assert_str(_s.submit(line).output).override_failure_message(line).is_equal("% Incomplete command.")
