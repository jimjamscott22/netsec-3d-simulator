class_name TestCliFormatters
extends GdUnitTestSuite
## Golden tests: these strings are the contract for what the player sees.
## Change a formatter on purpose, update the golden on purpose.


func _g(lines: Array) -> String:
	return "\n".join(PackedStringArray(lines))


func _lines(text: String) -> PackedStringArray:
	return text.split("\n")


# --- ping -------------------------------------------------------------------


func test_ping_success_golden() -> void:
	assert_str(CliFormatters.ping_output("192.168.10.10", PingResult.ok(["R1", "PC-A"]))).is_equal(_g([
		"Type escape sequence to abort.",
		"Sending 5, 100-byte ICMP Echos to 192.168.10.10, timeout is 2 seconds:",
		"!!!!!",
		"Success rate is 100 percent (5/5), round-trip min/avg/max = 1/2/4 ms",
	]))


func test_ping_round_trip_scales_with_the_link_count() -> void:
	var two: String = CliFormatters.ping_output("10.0.0.9", PingResult.ok(["R1", "R2", "PC-B"]))
	assert_str(two).ends_with("round-trip min/avg/max = 2/4/8 ms")
	var three: String = CliFormatters.ping_output("10.0.0.9", PingResult.ok(["R1", "R2", "R3", "PC-B"]))
	assert_str(three).ends_with("round-trip min/avg/max = 3/6/12 ms")


func test_ping_to_the_device_itself_still_reports_one_link_of_time() -> void:
	assert_str(CliFormatters.ping_output("10.0.0.1", PingResult.ok(["R1"]))).ends_with("min/avg/max = 1/2/4 ms")


func test_ping_failure_golden() -> void:
	assert_str(CliFormatters.ping_output("10.9.9.9", PingResult.fail(PingResult.FailReason.NO_ROUTE, "R1", ["R1"]))).is_equal(_g([
		"Type escape sequence to abort.",
		"Sending 5, 100-byte ICMP Echos to 10.9.9.9, timeout is 2 seconds:",
		".....",
		"Success rate is 0 percent (0/5)",
	]))


func test_ping_failure_text_never_reveals_the_reason() -> void:
	var want: String = CliFormatters.ping_output("10.9.9.9", PingResult.fail(PingResult.FailReason.NO_ROUTE, "R1"))
	for reason in PingResult.FailReason.values():
		if reason == PingResult.FailReason.NONE:
			continue
		var got: String = CliFormatters.ping_output("10.9.9.9", PingResult.fail(reason, "R1", ["R1"]))
		assert_str(got).override_failure_message(PingResult.reason_name(reason)).is_equal(want)


# --- ipconfig ---------------------------------------------------------------


func test_ipconfig_golden() -> void:
	var t := TopoBuilder.stick()
	assert_str(CliFormatters.ipconfig(t.sim, t.sim.get_device("PC-A"))).is_equal(_g([
		"Windows IP Configuration",
		"",
		"Ethernet adapter Ethernet0:",
		"",
		"   Connection-specific DNS Suffix  . :",
		"   IPv4 Address. . . . . . . . . . . : 192.168.10.10",
		"   Subnet Mask . . . . . . . . . . . : 255.255.255.0",
		"   Default Gateway . . . . . . . . . : 192.168.10.1",
	]))


func test_ipconfig_after_the_addressing_changes() -> void:
	var t := TopoBuilder.stick()
	t.set_host("PC-A", "10.1.2.3", "255.255.0.0", "10.1.0.1")
	var rows: PackedStringArray = _lines(CliFormatters.ipconfig(t.sim, t.sim.get_device("PC-A")))
	assert_array(rows.slice(5)).is_equal([
		"   IPv4 Address. . . . . . . . . . . : 10.1.2.3",
		"   Subnet Mask . . . . . . . . . . . : 255.255.0.0",
		"   Default Gateway . . . . . . . . . : 10.1.0.1",
	])


func test_ipconfig_without_a_gateway_or_address_leaves_the_fields_blank() -> void:
	var t := TopoBuilder.stick()
	t.set_host("PC-A", "192.168.10.10", "255.255.255.0", "")
	assert_str(_lines(CliFormatters.ipconfig(t.sim, t.sim.get_device("PC-A")))[7]).is_equal("   Default Gateway . . . . . . . . . :")
	t.set_host("PC-A", "", "", "")
	assert_array(_lines(CliFormatters.ipconfig(t.sim, t.sim.get_device("PC-A"))).slice(5)).is_equal([
		"   IPv4 Address. . . . . . . . . . . :",
		"   Subnet Mask . . . . . . . . . . . :",
		"   Default Gateway . . . . . . . . . :",
	])


func test_ipconfig_media_disconnected_golden() -> void:
	var t := TopoBuilder.stick()
	t.sim.disconnect_link("PC-A:Ethernet0")
	assert_str(CliFormatters.ipconfig(t.sim, t.sim.get_device("PC-A"))).is_equal(_g([
		"Windows IP Configuration",
		"",
		"Ethernet adapter Ethernet0:",
		"",
		"   Media State . . . . . . . . . . . : Media disconnected",
		"   Connection-specific DNS Suffix  . :",
	]))


func test_ipconfig_reads_disconnected_when_the_switch_port_is_shut() -> void:
	var t := TopoBuilder.stick()
	t.sim.set_admin_up("S1:Fa0/1", false)
	assert_str(CliFormatters.ipconfig(t.sim, t.sim.get_device("PC-A"))).contains("Media disconnected").not_contains("192.168.10.10")


# --- Windows ping -------------------------------------------------------------


func test_windows_ping_direct_golden() -> void:
	assert_str(CliFormatters.windows_ping("192.168.10.20", PingResult.ok(["PC-A", "PC-B"]))).is_equal(_g([
		"Pinging 192.168.10.20 with 32 bytes of data:",
		"Reply from 192.168.10.20: bytes=32 time<1ms TTL=128",
		"Reply from 192.168.10.20: bytes=32 time<1ms TTL=128",
		"Reply from 192.168.10.20: bytes=32 time<1ms TTL=128",
		"Reply from 192.168.10.20: bytes=32 time<1ms TTL=128",
		"",
		"Ping statistics for 192.168.10.20:",
		"    Packets: Sent = 4, Received = 4, Lost = 0 (0% loss),",
		"Approximate round trip times in milli-seconds:",
		"    Minimum = 0ms, Maximum = 0ms, Average = 0ms",
	]))


func test_windows_ping_through_a_router_golden() -> void:
	assert_str(CliFormatters.windows_ping("192.168.20.10", PingResult.ok(["PC-A", "R1", "PC-B"]))).is_equal(_g([
		"Pinging 192.168.20.10 with 32 bytes of data:",
		"Reply from 192.168.20.10: bytes=32 time=1ms TTL=127",
		"Reply from 192.168.20.10: bytes=32 time=1ms TTL=127",
		"Reply from 192.168.20.10: bytes=32 time=1ms TTL=127",
		"Reply from 192.168.20.10: bytes=32 time=1ms TTL=127",
		"",
		"Ping statistics for 192.168.20.10:",
		"    Packets: Sent = 4, Received = 4, Lost = 0 (0% loss),",
		"Approximate round trip times in milli-seconds:",
		"    Minimum = 1ms, Maximum = 1ms, Average = 1ms",
	]))


func test_windows_ping_time_and_ttl_follow_the_routers_crossed() -> void:
	var text: String = CliFormatters.windows_ping("10.0.0.9", PingResult.ok(["PC-A", "R1", "R2", "PC-B"]))
	assert_str(text).contains("time=2ms TTL=126").ends_with("Minimum = 2ms, Maximum = 2ms, Average = 2ms")


func test_windows_ping_to_itself_reads_like_a_local_reply() -> void:
	assert_str(CliFormatters.windows_ping("10.0.0.1", PingResult.ok(["PC-A"]))).contains("time<1ms TTL=128").contains("Received = 4")


func test_windows_ping_failure_golden() -> void:
	assert_str(CliFormatters.windows_ping("10.9.9.9", PingResult.fail(PingResult.FailReason.NO_GATEWAY, "PC-A", ["PC-A"]))).is_equal(_g([
		"Pinging 10.9.9.9 with 32 bytes of data:",
		"Request timed out.",
		"Request timed out.",
		"Request timed out.",
		"Request timed out.",
		"",
		"Ping statistics for 10.9.9.9:",
		"    Packets: Sent = 4, Received = 0, Lost = 4 (100% loss),",
	]))


func test_windows_ping_failure_text_never_reveals_the_reason() -> void:
	var want: String = CliFormatters.windows_ping("10.9.9.9", PingResult.fail(PingResult.FailReason.NO_ROUTE, "PC-A"))
	for reason in PingResult.FailReason.values():
		if reason == PingResult.FailReason.NONE:
			continue
		var got: String = CliFormatters.windows_ping("10.9.9.9", PingResult.fail(reason, "PC-A", ["PC-A"]))
		assert_str(got).override_failure_message(PingResult.reason_name(reason)).is_equal(want)


# --- host help ----------------------------------------------------------------


func test_host_help_golden() -> void:
	assert_str(CliFormatters.host_help()).is_equal(_g([
		"For more information on a specific command, type HELP command-name",
		"IPCONFIG       Displays the IP configuration of this computer.",
		"ARP            Displays who each address on the local network resolves to.",
		"PING           Tests the connection to another computer.",
		"CURL           Requests a web page and prints what the server sends back.",
		"SSH            Opens a secure shell to a router or switch.",
		"HELP           Provides help information for commands.",
		"EXIT           Quits the command prompt.",
	]))


func test_host_help_for_a_command_and_for_an_unknown_one() -> void:
	assert_str(CliFormatters.host_help_for("IPCONFIG")).is_equal(_g([
		"Displays the IP configuration of this computer.",
		"",
		"ipconfig",
		"ipconfig /all",
		"ipconfig /release",
		"ipconfig /renew",
		"ipconfig /set <ip> <mask> <gateway>",
	]))
	assert_str(CliFormatters.host_help_for("dir")).is_equal('This command is not supported by the help utility.  Try "dir /?".')


func test_host_usage_lines() -> void:
	assert_str(CliFormatters.host_usage("ping")).is_equal("Usage: ping <ip address>")
	assert_str(CliFormatters.host_usage("IPCONFIG")).is_equal("Usage: ipconfig\n       ipconfig /all\n       ipconfig /release\n       ipconfig /renew\n       ipconfig /set <ip> <mask> <gateway>")
	assert_str(CliFormatters.host_usage("dir")).is_empty()


# --- show ip interface brief ------------------------------------------------


func test_ip_brief_router_golden() -> void:
	var t := TopoBuilder.stick()
	assert_str(CliFormatters.ip_interface_brief(t.sim, "R1")).is_equal(_g([
		"Interface                  IP-Address      OK? Method Status                Protocol",
		"GigabitEthernet0/0         unassigned      YES unset  up                    up",
		"GigabitEthernet0/0.10      192.168.10.1    YES manual up                    up",
		"GigabitEthernet0/0.20      192.168.20.1    YES manual up                    up",
		"GigabitEthernet0/1         unassigned      YES unset  administratively down down",
	]))


func test_ip_brief_shutting_the_parent_takes_the_subinterfaces_with_it() -> void:
	var t := TopoBuilder.stick()
	t.sim.set_admin_up("R1:Gi0/0", false)
	assert_str(CliFormatters.ip_interface_brief(t.sim, "R1")).is_equal(_g([
		"Interface                  IP-Address      OK? Method Status                Protocol",
		"GigabitEthernet0/0         unassigned      YES unset  administratively down down",
		"GigabitEthernet0/0.10      192.168.10.1    YES manual administratively down down",
		"GigabitEthernet0/0.20      192.168.20.1    YES manual administratively down down",
		"GigabitEthernet0/1         unassigned      YES unset  administratively down down",
	]))


func test_ip_brief_unplugged_cable_reads_down_down() -> void:
	var t := TopoBuilder.stick()
	t.sim.disconnect_link("R1:Gi0/0")
	assert_str(CliFormatters.ip_interface_brief(t.sim, "R1")).is_equal(_g([
		"Interface                  IP-Address      OK? Method Status                Protocol",
		"GigabitEthernet0/0         unassigned      YES unset  down                  down",
		"GigabitEthernet0/0.10      192.168.10.1    YES manual down                  down",
		"GigabitEthernet0/0.20      192.168.20.1    YES manual down                  down",
		"GigabitEthernet0/1         unassigned      YES unset  administratively down down",
	]))


func test_ip_brief_peer_shut_down_reads_down_down() -> void:
	var t := TopoBuilder.stick()
	t.sim.set_admin_up("S1:Gi0/1", false)
	var rows: PackedStringArray = _lines(CliFormatters.ip_interface_brief(t.sim, "R1"))
	assert_str(rows[1]).is_equal("GigabitEthernet0/0         unassigned      YES unset  down                  down")


func test_ip_brief_after_ip_address_changes() -> void:
	var t := TopoBuilder.stick()
	t.sim.set_ip_address("R1:Gi0/1", "10.0.0.1", "255.255.255.252")
	t.sim.clear_ip_address("R1:Gi0/0.20")
	var rows: PackedStringArray = _lines(CliFormatters.ip_interface_brief(t.sim, "R1"))
	assert_str(rows[3]).is_equal("GigabitEthernet0/0.20      unassigned      YES unset  up                    up")
	assert_str(rows[4]).is_equal("GigabitEthernet0/1         10.0.0.1        YES manual administratively down down")


func test_ip_brief_switch_lists_every_port_in_socket_order() -> void:
	var t := TopoBuilder.stick()
	t.sim.set_admin_up("S1:Fa0/2", false)
	var rows: PackedStringArray = _lines(CliFormatters.ip_interface_brief(t.sim, "S1"))
	assert_int(rows.size()).is_equal(27)
	assert_array(rows.slice(0, 4)).is_equal([
		"Interface                  IP-Address      OK? Method Status                Protocol",
		"FastEthernet0/1            unassigned      YES unset  up                    up",
		"FastEthernet0/2            unassigned      YES unset  administratively down down",
		"FastEthernet0/3            unassigned      YES unset  down                  down",
	])
	assert_array(rows.slice(-2)).is_equal([
		"GigabitEthernet0/1         unassigned      YES unset  up                    up",
		"GigabitEthernet0/2         unassigned      YES unset  down                  down",
	])


func test_ip_brief_columns_stay_aligned() -> void:
	var t := TopoBuilder.stick()
	for row in _lines(CliFormatters.ip_interface_brief(t.sim, "R1")):
		assert_str(row.substr(27, 15).strip_edges()).is_not_empty()
		assert_str(row.substr(26, 1)).is_equal(" ")


func test_ip_brief_unknown_device_is_empty() -> void:
	assert_str(CliFormatters.ip_interface_brief(TopoBuilder.stick().sim, "nope")).is_empty()


# --- show ip route (task 4.3) --------------------------------------------------------


## stick() plus R2 on a 10.0.0.0/30 link from R1:Gi0/1.
func _routed() -> TopoBuilder:
	var t := TopoBuilder.stick()
	t.add("router_2port", "R2")
	t.cable("R1:GigabitEthernet0/1", "R2:GigabitEthernet0/0")
	t.up("R1:GigabitEthernet0/1")
	t.up("R2:GigabitEthernet0/0")
	t.set_ip("R1:GigabitEthernet0/1", "10.0.0.1", "255.255.255.252")
	t.set_ip("R2:GigabitEthernet0/0", "10.0.0.2", "255.255.255.252")
	return t


func _route_body(text: String) -> PackedStringArray:
	# The codes block is 9 lines, then a blank line, the gateway line and a blank line.
	return _lines(text).slice(CliFormatters.ROUTE_CODES.size() + 3)


func test_ip_route_golden() -> void:
	var t := _routed()
	t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.2")
	t.sim.add_static_route("R1", "0.0.0.0", "0.0.0.0", "10.0.0.2")
	assert_str(CliFormatters.ip_route(t.sim, "R1")).is_equal(_g([
		"Codes: L - local, C - connected, S - static, R - RIP, M - mobile, B - BGP",
		"       D - EIGRP, EX - EIGRP external, O - OSPF, IA - OSPF inter area",
		"       N1 - OSPF NSSA external type 1, N2 - OSPF NSSA external type 2",
		"       E1 - OSPF external type 1, E2 - OSPF external type 2",
		"       i - IS-IS, su - IS-IS summary, L1 - IS-IS level-1, L2 - IS-IS level-2",
		"       ia - IS-IS inter area, * - candidate default, U - per-user static route",
		"       o - ODR, P - periodic downloaded static route, H - NHRP, l - LISP",
		"       a - application route",
		"       + - replicated route, % - next hop override, p - overrides from PfR",
		"",
		"Gateway of last resort is 10.0.0.2 to network 0.0.0.0",
		"",
		"S*    0.0.0.0/0 [1/0] via 10.0.0.2",
		"      10.0.0.0/8 is variably subnetted, 2 subnets, 2 masks",
		"C        10.0.0.0/30 is directly connected, GigabitEthernet0/1",
		"L        10.0.0.1/32 is directly connected, GigabitEthernet0/1",
		"      172.16.0.0/24 is subnetted, 1 subnets",
		"S        172.16.0.0 [1/0] via 10.0.0.2",
		"      192.168.10.0/24 is variably subnetted, 2 subnets, 2 masks",
		"C        192.168.10.0/24 is directly connected, GigabitEthernet0/0.10",
		"L        192.168.10.1/32 is directly connected, GigabitEthernet0/0.10",
		"      192.168.20.0/24 is variably subnetted, 2 subnets, 2 masks",
		"C        192.168.20.0/24 is directly connected, GigabitEthernet0/0.20",
		"L        192.168.20.1/32 is directly connected, GigabitEthernet0/0.20",
	]))


func test_ip_route_without_a_default_route() -> void:
	var t := _routed()
	var text: String = CliFormatters.ip_route(t.sim, "R1")
	assert_str(_lines(text)[CliFormatters.ROUTE_CODES.size() + 1]).is_equal("Gateway of last resort is not set")
	assert_str(_route_body(text)[0]).is_equal("      10.0.0.0/8 is variably subnetted, 2 subnets, 2 masks")


func test_ip_route_with_no_routes_ends_at_the_gateway_line() -> void:
	var t := TopoBuilder.new()
	t.add("router_2port", "R1")
	var lines: PackedStringArray = _lines(CliFormatters.ip_route(t.sim, "R1"))
	assert_int(lines.size()).is_equal(CliFormatters.ROUTE_CODES.size() + 2)
	assert_str(lines[-1]).is_equal("Gateway of last resort is not set")


func test_ip_route_second_next_hop_is_a_continuation_line() -> void:
	var t := _routed()
	t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.2")
	t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "192.168.10.254")
	var body: PackedStringArray = _route_body(CliFormatters.ip_route(t.sim, "R1"))
	assert_array(Array(body.slice(3, 6))).is_equal([
		"      172.16.0.0/24 is subnetted, 1 subnets",
		"S        172.16.0.0 [1/0] via 10.0.0.2",
		"                    [1/0] via 192.168.10.254",
	])


func test_ip_route_classful_route_stands_alone_and_mixed_masks_show_prefixes() -> void:
	var t := _routed()
	t.sim.add_static_route("R1", "172.16.0.0", "255.255.0.0", "10.0.0.2")
	t.sim.add_static_route("R1", "172.20.0.0", "255.255.255.0", "10.0.0.2")
	t.sim.add_static_route("R1", "172.20.1.0", "255.255.255.128", "10.0.0.2")
	var body: PackedStringArray = _route_body(CliFormatters.ip_route(t.sim, "R1"))
	assert_array(Array(body.slice(3, 7))).is_equal([
		"S     172.16.0.0/16 [1/0] via 10.0.0.2",
		"      172.20.0.0/16 is variably subnetted, 2 subnets, 2 masks",
		"S        172.20.0.0/24 [1/0] via 10.0.0.2",
		"S        172.20.1.0/25 [1/0] via 10.0.0.2",
	])


func test_ip_route_hides_down_interfaces_and_the_statics_that_need_them() -> void:
	var t := _routed()
	t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.0.0.2")
	t.sim.add_static_route("R1", "0.0.0.0", "0.0.0.0", "10.0.0.2")
	t.sim.set_admin_up("R1:GigabitEthernet0/1", false)
	var text: String = CliFormatters.ip_route(t.sim, "R1")
	assert_str(text).not_contains("10.0.0.")
	assert_str(text).not_contains("172.16.")
	assert_str(text).contains("Gateway of last resort is not set")
	assert_str(_route_body(text)[0]).is_equal("      192.168.10.0/24 is variably subnetted, 2 subnets, 2 masks")


func test_ip_route_hides_statics_with_an_unreachable_next_hop_or_a_connected_prefix() -> void:
	var t := _routed()
	t.sim.add_static_route("R1", "172.16.0.0", "255.255.255.0", "10.9.9.9")
	t.sim.add_static_route("R1", "192.168.10.0", "255.255.255.0", "10.0.0.2")
	var text: String = CliFormatters.ip_route(t.sim, "R1")
	assert_str(text).not_contains("172.16.")
	for line: String in _route_body(text):
		assert_bool(line.begins_with("S")).override_failure_message(line).is_false()


func test_ip_route_hides_a_static_to_the_routers_own_address() -> void:
	var t := _routed()
	t.sim.add_static_route("R1", "10.0.0.1", "255.255.255.255", "10.0.0.2")
	var body: PackedStringArray = _route_body(CliFormatters.ip_route(t.sim, "R1"))
	assert_array(Array(body.slice(0, 3))).is_equal([
		"      10.0.0.0/8 is variably subnetted, 2 subnets, 2 masks",
		"C        10.0.0.0/30 is directly connected, GigabitEthernet0/1",
		"L        10.0.0.1/32 is directly connected, GigabitEthernet0/1",
	])
	for line: String in body:
		assert_bool(line.begins_with("S")).override_failure_message(line).is_false()


func test_ip_route_is_empty_for_a_switch_or_an_unknown_device() -> void:
	var t := _routed()
	assert_str(CliFormatters.ip_route(t.sim, "S1")).is_empty()
	assert_str(CliFormatters.ip_route(t.sim, "nope")).is_empty()


# --- show vlan brief --------------------------------------------------------


func test_vlan_brief_golden() -> void:
	var t := TopoBuilder.stick()
	assert_str(CliFormatters.vlan_brief(t.sim.get_device("S1"))).is_equal(_g([
		"VLAN Name                             Status    Ports",
		"---- -------------------------------- --------- -------------------------------",
		"1    default                          active    Fa0/3, Fa0/4, Fa0/5, Fa0/6",
		"                                                Fa0/7, Fa0/8, Fa0/9, Fa0/10",
		"                                                Fa0/11, Fa0/12, Fa0/13, Fa0/14",
		"                                                Fa0/15, Fa0/16, Fa0/17, Fa0/18",
		"                                                Fa0/19, Fa0/20, Fa0/21, Fa0/22",
		"                                                Fa0/23, Fa0/24, Gi0/2",
		"10   V10                              active    Fa0/1",
		"20   V20                              active    Fa0/2",
		"1002 fddi-default                     act/unsup",
		"1003 token-ring-default               act/unsup",
		"1004 fddinet-default                  act/unsup",
		"1005 trnet-default                    act/unsup",
	]))


func test_vlan_brief_follows_port_and_vlan_changes() -> void:
	var t := TopoBuilder.stick()
	t.sim.set_access_vlan("S1:Fa0/3", 10)
	t.sim.create_vlan("S1", 30)
	t.sim.set_vlan_name("S1", 30, "Guests")
	var rows: PackedStringArray = _lines(CliFormatters.vlan_brief(t.sim.get_device("S1")))
	assert_str(rows[2]).is_equal("1    default                          active    Fa0/4, Fa0/5, Fa0/6, Fa0/7")
	assert_str(rows[8]).is_equal("10   V10                              active    Fa0/1, Fa0/3")
	assert_str(rows[10]).is_equal("30   Guests                           active")


func test_vlan_brief_trunk_ports_are_not_listed() -> void:
	var t := TopoBuilder.stick()
	assert_str(CliFormatters.vlan_brief(t.sim.get_device("S1"))).not_contains("Gi0/1")
	t.sim.set_switchport_mode("S1:Fa0/1", Interface.Mode.TRUNK)
	assert_str(CliFormatters.vlan_brief(t.sim.get_device("S1"))).not_contains("Fa0/1,")


func test_vlan_brief_port_in_a_missing_vlan_is_listed_nowhere() -> void:
	var t := TopoBuilder.stick()
	t.sim.set_access_vlan("S1:Fa0/3", 99)
	var text: String = CliFormatters.vlan_brief(t.sim.get_device("S1"))
	assert_str(text).not_contains("Fa0/3,").not_contains("99")
	assert_str(_lines(text)[2]).is_equal("1    default                          active    Fa0/4, Fa0/5, Fa0/6, Fa0/7")


func test_vlan_brief_shut_down_port_is_still_listed() -> void:
	var t := TopoBuilder.stick()
	t.sim.set_admin_up("S1:Fa0/1", false)
	assert_str(CliFormatters.vlan_brief(t.sim.get_device("S1"))).contains("10   V10                              active    Fa0/1")


func test_vlan_brief_long_name_is_cut_at_32_characters() -> void:
	var t := TopoBuilder.stick()
	t.sim.create_vlan("S1", 40)
	t.sim.set_vlan_name("S1", 40, "A".repeat(40))
	assert_str(CliFormatters.vlan_brief(t.sim.get_device("S1"))).contains("40   " + "A".repeat(32) + " active")


func test_vlan_brief_a_switch_vlan_replaces_the_legacy_row() -> void:
	var t := TopoBuilder.stick()
	t.sim.create_vlan("S1", 1003)
	t.sim.set_vlan_name("S1", 1003, "Mine")
	var rows: PackedStringArray = _lines(CliFormatters.vlan_brief(t.sim.get_device("S1")))
	assert_str(rows[11]).is_equal("1003 Mine                             active")
	assert_int(rows.size()).is_equal(14)


# --- show running-config ----------------------------------------------------


func test_running_config_router_golden() -> void:
	var t := TopoBuilder.stick()
	assert_str(CliFormatters.running_config(t.sim.get_device("R1"))).is_equal(_g([
		"Building configuration...",
		"",
		"Current configuration : 355 bytes",
		"!",
		"hostname R1",
		"!",
		"interface GigabitEthernet0/0",
		" no ip address",
		"!",
		"interface GigabitEthernet0/0.10",
		" encapsulation dot1Q 10",
		" ip address 192.168.10.1 255.255.255.0",
		"!",
		"interface GigabitEthernet0/0.20",
		" encapsulation dot1Q 20",
		" ip address 192.168.20.1 255.255.255.0",
		"!",
		"interface GigabitEthernet0/1",
		" no ip address",
		" shutdown",
		"!",
		"line con 0",
		"line vty 0 4",
		"line vty 5 15",
		"!",
		"end",
	]))


func test_running_config_router_after_config_changes() -> void:
	var t := TopoBuilder.stick()
	t.sim.set_hostname("R1", "EDGE")
	t.sim.set_admin_up("R1:Gi0/1", true)
	t.sim.set_admin_up("R1:Gi0/0", false)
	t.sim.set_ip_address("R1:Gi0/1", "10.0.0.1", "255.255.255.252")
	t.sim.clear_ip_address("R1:Gi0/0.20")
	t.sim.set_dot1q_vlan("R1:Gi0/0.20", 25)
	var rows: PackedStringArray = _lines(CliFormatters.running_config(t.sim.get_device("R1")))
	assert_array(rows.slice(3)).is_equal([
		"!",
		"hostname EDGE",
		"!",
		"interface GigabitEthernet0/0",
		" no ip address",
		" shutdown",
		"!",
		"interface GigabitEthernet0/0.10",
		" encapsulation dot1Q 10",
		" ip address 192.168.10.1 255.255.255.0",
		"!",
		"interface GigabitEthernet0/0.20",
		" encapsulation dot1Q 25",
		" no ip address",
		"!",
		"interface GigabitEthernet0/1",
		" ip address 10.0.0.1 255.255.255.252",
		"!",
		"line con 0",
		"line vty 0 4",
		"line vty 5 15",
		"!",
		"end",
	])


func test_running_config_subinterface_without_a_tag_prints_no_encapsulation() -> void:
	var t := TopoBuilder.stick()
	t.sim.create_subinterface("R1", "g0/1.5")
	assert_array(_lines(CliFormatters.running_config(t.sim.get_device("R1"))).slice(-10)).is_equal([
		" shutdown",
		"!",
		"interface GigabitEthernet0/1.5",
		" no ip address",
		"!",
		"line con 0",
		"line vty 0 4",
		"line vty 5 15",
		"!",
		"end",
	])


func test_running_config_switch_head_and_tail() -> void:
	var t := TopoBuilder.stick()
	var rows: PackedStringArray = _lines(CliFormatters.running_config(t.sim.get_device("S1")))
	assert_array(rows.slice(3, 20)).is_equal([
		"!",
		"hostname S1",
		"!",
		"vlan 10",
		" name V10",
		"!",
		"vlan 20",
		" name V20",
		"!",
		"interface FastEthernet0/1",
		" switchport access vlan 10",
		" switchport mode access",
		"!",
		"interface FastEthernet0/2",
		" switchport access vlan 20",
		" switchport mode access",
		"!",
	])
	assert_array(rows.slice(-12)).is_equal([
		"interface FastEthernet0/24",
		"!",
		"interface GigabitEthernet0/1",
		" switchport mode trunk",
		"!",
		"interface GigabitEthernet0/2",
		"!",
		"line con 0",
		"line vty 0 4",
		"line vty 5 15",
		"!",
		"end",
	])


func test_running_config_switch_after_config_changes() -> void:
	var t := TopoBuilder.stick()
	t.sim.set_access_vlan("S1:Fa0/3", 30)
	t.sim.set_admin_up("S1:Fa0/4", false)
	t.sim.set_switchport_mode("S1:Fa0/2", Interface.Mode.TRUNK)
	t.sim.create_vlan("S1", 30)
	var text: String = CliFormatters.running_config(t.sim.get_device("S1"))
	assert_str(text).contains(_g(["vlan 30", "!", "interface FastEthernet0/1"]))
	assert_str(text).contains(_g(["interface FastEthernet0/2", " switchport mode trunk", "!"]))
	assert_str(text).contains(_g(["interface FastEthernet0/3", " switchport access vlan 30", " switchport mode access", "!"]))
	assert_str(text).contains(_g(["interface FastEthernet0/4", " shutdown", "!"]))


func test_running_config_default_vlan_name_is_not_printed() -> void:
	var t := TopoBuilder.stick()
	t.sim.create_vlan("S1", 30)
	assert_str(CliFormatters.running_config(t.sim.get_device("S1"))).contains(_g(["vlan 30", "!", "interface"]))


func test_running_config_trunk_allowed_list() -> void:
	var t := TopoBuilder.stick()
	t.trunk("S1:Gi0/1", [20, 10] as Array[int])
	assert_str(CliFormatters.running_config(t.sim.get_device("S1"))).contains(
		_g(["interface GigabitEthernet0/1", " switchport trunk allowed vlan 10,20", " switchport mode trunk", "!"])
	)


func test_running_config_static_routes() -> void:
	var t := TopoBuilder.stick()
	(t.sim.get_device("R1") as Router).static_routes.append({"network": "10.9.0.0", "mask": "255.255.0.0", "next_hop": "192.168.10.2"})
	assert_array(_lines(CliFormatters.running_config(t.sim.get_device("R1"))).slice(-8)).is_equal([
		"!",
		"ip route 10.9.0.0 255.255.0.0 192.168.10.2",
		"!",
		"line con 0",
		"line vty 0 4",
		"line vty 5 15",
		"!",
		"end",
	])


func test_running_config_enable_secret_is_hashed_never_plain() -> void:
	var t := TopoBuilder.stick()
	t.sim.get_device("R1").enable_secret = "cisco123"
	var text: String = CliFormatters.running_config(t.sim.get_device("R1"))
	assert_str(text).not_contains("cisco123")
	var rows: PackedStringArray = _lines(text)
	assert_str(rows[6]).is_equal("enable secret 5 " + CliFormatters.secret_hash("cisco123"))
	assert_str(rows[7]).is_equal("!")
	assert_str(CliFormatters.secret_hash("cisco123")).is_equal(CliFormatters.secret_hash("cisco123"))
	assert_str(CliFormatters.secret_hash("cisco123")).is_not_equal(CliFormatters.secret_hash("cisco124"))


func test_running_config_lists_users_hashed_after_the_enable_secret() -> void:
	var t := TopoBuilder.stick()
	t.sim.set_enable_secret("R1", "cisco123")
	t.sim.set_user_secret("R1", "ops", "two")
	t.sim.set_user_secret("R1", "admin", "one")
	var text: String = CliFormatters.running_config(t.sim.get_device("R1"))
	assert_str(text).not_contains(" two").not_contains(" one\n")
	assert_array(_lines(text).slice(3, 11)).is_equal([
		"!",
		"hostname R1",
		"!",
		"enable secret 5 " + CliFormatters.secret_hash("cisco123"),
		"!",
		"username ops secret 5 " + CliFormatters.secret_hash("two"),
		"username admin secret 5 " + CliFormatters.secret_hash("one"),
		"!",
	])


func test_running_config_switch_golden_with_users() -> void:
	var t := TopoBuilder.stick()
	t.sim.set_user_secret("S1", "admin", "x")
	var rows: PackedStringArray = _lines(CliFormatters.running_config(t.sim.get_device("S1")))
	assert_array(rows.slice(3, 8)).is_equal([
		"!", "hostname S1", "!", "username admin secret 5 " + CliFormatters.secret_hash("x"), "!",
	])


func test_running_config_has_no_users_section_without_users() -> void:
	var t := TopoBuilder.stick()
	assert_str(CliFormatters.running_config(t.sim.get_device("R1"))).not_contains("username")


func test_running_config_domain_name_follows_the_users() -> void:
	var t := TopoBuilder.stick()
	t.sim.set_user_secret("R1", "admin", "x")
	t.sim.set_domain_name("R1", "lab.local")
	assert_array(_lines(CliFormatters.running_config(t.sim.get_device("R1"))).slice(6, 10)).is_equal([
		"username admin secret 5 " + CliFormatters.secret_hash("x"), "!", "ip domain-name lab.local", "!",
	])


func test_running_config_vty_lines_in_runs_of_matching_settings() -> void:
	var t := TopoBuilder.stick()
	t.sim.set_vty_option("R1", 0, 15, VtyLine.Option.LOGIN_LOCAL, true)
	t.sim.set_vty_option("R1", 0, 2, VtyLine.Option.TRANSPORT_SSH, true)
	t.sim.set_vty_option("R1", 4, 4, VtyLine.Option.TRANSPORT_SSH, true)
	assert_array(_lines(CliFormatters.running_config(t.sim.get_device("R1"))).slice(-13)).is_equal([
		"line con 0",
		"line vty 0 2",
		" login local",
		" transport input ssh",
		"line vty 3",
		" login local",
		"line vty 4",
		" login local",
		" transport input ssh",
		# Lines 5 to 15 match each other but never join 0-4's block, as on IOS.
		"line vty 5 15",
		" login local",
		"!",
		"end",
	])


func test_running_config_never_shows_the_rsa_key() -> void:
	var t := TopoBuilder.stick()
	t.sim.set_hostname("R1", "EDGE")
	t.sim.set_domain_name("R1", "lab.local")
	t.sim.generate_rsa_key("R1")
	assert_str(CliFormatters.running_config(t.sim.get_device("R1"))).not_contains("crypto").not_contains("rsa")


func test_secret_hash_looks_like_a_type_5_hash() -> void:
	var h: String = CliFormatters.secret_hash("x")
	assert_bool(h.begins_with("$1$")).is_true()
	assert_int(h.length()).is_equal(3 + 4 + 1 + 22)
	assert_str(h.substr(7, 1)).is_equal("$")


func test_running_config_has_no_enable_secret_line_when_unset() -> void:
	var t := TopoBuilder.stick()
	assert_str(CliFormatters.running_config(t.sim.get_device("R1"))).not_contains("enable secret")


func test_running_config_byte_count_matches_the_text() -> void:
	var t := TopoBuilder.stick()
	for id in ["R1", "S1"]:
		var text: String = CliFormatters.running_config(t.sim.get_device(id))
		var header_end: int = text.find("\n!")
		var declared: int = text.get_slice("\n", 2).trim_prefix("Current configuration : ").trim_suffix(" bytes").to_int()
		assert_int(declared).is_equal(text.substr(header_end + 1).to_utf8_buffer().size())


func test_ordered_interfaces_put_subinterfaces_after_their_parent_by_tag() -> void:
	var t := TopoBuilder.stick()
	t.sim.create_subinterface("R1", "g0/0.5")
	var names: Array[String] = []
	for i in CliFormatters.ordered_interfaces(t.sim.get_device("R1")):
		names.append(i.full_name)
	assert_array(names).is_equal([
		"GigabitEthernet0/0",
		"GigabitEthernet0/0.5",
		"GigabitEthernet0/0.10",
		"GigabitEthernet0/0.20",
		"GigabitEthernet0/1",
	])
