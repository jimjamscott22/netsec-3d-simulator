class_name TestDhcpCommands
extends GdUnitTestSuite
## The DHCP commands (task 6.2): `ipconfig /all`, `/release` and `/renew` on a
## PC, `show ip dhcp binding` and the pool in `show running-config` on a router.

const MASK: String = "255.255.255.0"
const HEADER: String = "Windows IP Configuration\n\n"
const NO_SERVER: String = HEADER + "An error occurred while renewing interface Ethernet0 : unable to contact your DHCP server. Request has timed out."
const NO_LEASE: String = HEADER + "An error occurred while releasing interface Ethernet0 : An address has not yet been associated with the network endpoint."
const DISCONNECTED: String = HEADER + "No operation can be performed on Ethernet0 while it has its media disconnected."
const STATIC: String = HEADER + "The operation failed as no adapter is in the state permissible for\nthis operation."
const BINDING_HEAD: Array[String] = [
	"Bindings from all pools not associated with VRF:",
	"IP address          Client-ID/              Lease expiration        Type",
	"                    Hardware address/",
	"                    User name",
]

var _t: TopoBuilder
var _a: CliSession
var _r: CliSession
var _changed: Array[String] = []


## R1 serves PC-A and PC-B across S1; both PCs are on DHCP with no lease yet.
func before_test() -> void:
	_t = TopoBuilder.flat()
	_t.add("router_2port", "R1")
	_t.cable("R1:GigabitEthernet0/0", "S1:GigabitEthernet0/1")
	_t.up("R1:GigabitEthernet0/0")
	_t.set_ip("R1:GigabitEthernet0/0", "192.168.10.1", MASK)
	var pool := DhcpPool.new()
	pool.name = "STAFF"
	pool.network = "192.168.10.0"
	pool.mask = MASK
	pool.default_router = "192.168.10.1"
	pool.exclude("192.168.10.1", "192.168.10.9")
	_router().dhcp_pool = pool
	for id: String in ["PC-A", "PC-B"]:
		_t.set_host(id, "", "")
		_pc(id).dhcp = true
	_a = _t.sim.open_session("PC-A")
	_r = _t.sim.open_session("R1")
	_changed.clear()
	_t.sim.events.config_changed.connect(func(id: String) -> void: _changed.append(id))


func _router() -> Router:
	return _t.sim.get_device("R1")


func _pc(id: String = "PC-A") -> Host:
	return _t.sim.get_device(id)


func _g(lines: Array) -> String:
	return "\n".join(PackedStringArray(lines))


func _fails(line: String, text: String) -> void:
	var r: CliResult = _a.submit(line)
	assert_bool(r.ok).override_failure_message(line).is_false()
	assert_str(r.output).is_equal(text)


# --- ipconfig /renew and /release ------------------------------------------------


func test_renew_takes_a_lease_and_prints_the_adapter() -> void:
	var r: CliResult = _a.submit("ipconfig /renew")
	assert_bool(r.ok).is_true()
	assert_str(r.output).is_equal(_g([
		"Windows IP Configuration",
		"",
		"Ethernet adapter Ethernet0:",
		"",
		"   Connection-specific DNS Suffix  . :",
		"   IPv4 Address. . . . . . . . . . . : 192.168.10.10",
		"   Subnet Mask . . . . . . . . . . . : 255.255.255.0",
		"   Default Gateway . . . . . . . . . : 192.168.10.1",
	]))
	assert_str(r.output).is_equal(_a.submit("ipconfig").output)
	assert_str(_pc().nic().ip).is_equal("192.168.10.10")
	assert_array(_changed).is_equal(["PC-A"])


func test_release_clears_the_addresses() -> void:
	_a.submit("ipconfig /renew")
	var r: CliResult = _a.submit("ipconfig /release")
	assert_bool(r.ok).is_true()
	assert_str(r.output).contains("   IPv4 Address. . . . . . . . . . . :\n").ends_with("   Default Gateway . . . . . . . . . :")
	assert_str(_pc().nic().ip).is_empty()
	_fails("ipconfig /release", NO_LEASE)


func test_the_options_are_not_case_sensitive_but_are_never_shortened() -> void:
	assert_bool(_a.submit("IPCONFIG /RENEW").ok).is_true()
	assert_bool(_a.submit("ipconfig /All").ok).is_true()
	assert_bool(_a.submit("IpConfig /Release").ok).is_true()
	_changed.clear()
	for line: String in ["ipconfig /re", "ipconfig /ren", "ipconfig /a", "ipconfig /renew now", "ipconfig renew"]:
		_fails(line, CliFormatters.host_usage("ipconfig"))
	assert_array(_changed).is_empty()


func test_no_server_answers() -> void:
	_a.submit("ipconfig /renew")
	_t.sim.set_admin_up("S1:GigabitEthernet0/1", false)
	_fails("ipconfig /renew", NO_SERVER)
	assert_str(_a.submit("ipconfig").output).contains("192.168.10.10")


func test_a_disconnected_adapter_does_neither() -> void:
	_a.submit("ipconfig /renew")
	_t.sim.set_admin_up("S1:FastEthernet0/1", false)
	_fails("ipconfig /renew", DISCONNECTED)
	_fails("ipconfig /release", DISCONNECTED)


func test_a_static_adapter_does_neither() -> void:
	_a.submit("ipconfig /set 192.168.10.50 255.255.255.0 192.168.10.1")
	_fails("ipconfig /renew", STATIC)
	_fails("ipconfig /release", STATIC)
	assert_str(_pc().nic().ip).is_equal("192.168.10.50")


func test_a_locked_pc_renews_and_releases() -> void:
	_pc().locked = true
	assert_bool(_a.submit("ipconfig /renew").ok).is_true()
	assert_bool(_a.submit("ipconfig /release").ok).is_true()
	assert_bool(_a.submit("ipconfig /set 192.168.10.50 255.255.255.0 192.168.10.1").ok).is_false()


func test_help_and_tab_offer_the_options() -> void:
	for option: String in ["/all", "/release", "/renew", "/set"]:
		assert_str(_a.help("ipconfig ")).contains(option)
	assert_str(_a.complete("ipconfig /a")).is_equal("ipconfig /all ")
	assert_str(_a.submit("help ipconfig").output).contains("ipconfig /renew")


# --- ipconfig /all ---------------------------------------------------------------


func test_all_golden_with_a_lease() -> void:
	_a.submit("ipconfig /renew")
	assert_str(_a.submit("ipconfig /all").output).is_equal(_g([
		"Windows IP Configuration",
		"",
		"   Host Name . . . . . . . . . . . . : PC-A",
		"",
		"Ethernet adapter Ethernet0:",
		"",
		"   Connection-specific DNS Suffix  . :",
		"   Physical Address. . . . . . . . . : 02-00-00-00-00-01",
		"   DHCP Enabled. . . . . . . . . . . : Yes",
		"   IPv4 Address. . . . . . . . . . . : 192.168.10.10(Preferred)",
		"   Subnet Mask . . . . . . . . . . . : 255.255.255.0",
		"   Default Gateway . . . . . . . . . : 192.168.10.1",
		"   DHCP Server . . . . . . . . . . . : 192.168.10.1",
	]))


func test_all_without_a_lease_leaves_blanks_and_names_no_server() -> void:
	var text: String = _a.submit("ipconfig /all").output
	assert_str(text).contains("   DHCP Enabled. . . . . . . . . . . : Yes")
	assert_str(text).contains("   IPv4 Address. . . . . . . . . . . :\n").not_contains("Preferred").not_contains("DHCP Server")


func test_all_on_a_static_adapter() -> void:
	_t.sim.set_host_network("PC-B", "192.168.10.50", MASK, "192.168.10.1")
	var text: String = _t.sim.open_session("PC-B").submit("ipconfig /all").output
	assert_str(text).contains("02-00-00-00-00-02").contains(": No\n").contains("192.168.10.50(Preferred)").not_contains("DHCP Server")


func test_all_golden_with_the_media_disconnected() -> void:
	_a.submit("ipconfig /renew")
	_t.sim.set_admin_up("S1:FastEthernet0/1", false)
	assert_str(_a.submit("ipconfig /all").output).is_equal(_g([
		"Windows IP Configuration",
		"",
		"   Host Name . . . . . . . . . . . . : PC-A",
		"",
		"Ethernet adapter Ethernet0:",
		"",
		"   Media State . . . . . . . . . . . : Media disconnected",
		"   Connection-specific DNS Suffix  . :",
		"   Physical Address. . . . . . . . . : 02-00-00-00-00-01",
		"   DHCP Enabled. . . . . . . . . . . : Yes",
	]))


func test_all_is_read_only() -> void:
	_a.submit("ipconfig /all")
	assert_array(_changed).is_empty()


# --- show ip dhcp binding ----------------------------------------------------------


func test_show_binding_lists_leases_in_address_order() -> void:
	_t.sim.dhcp_renew("PC-B")
	_t.sim.dhcp_renew("PC-A")
	assert_str(_r.submit("show ip dhcp binding").output).is_equal(_g(BINDING_HEAD + [
		"192.168.10.10       0102.0000.0000.02       Infinite                Automatic",
		"192.168.10.11       0102.0000.0000.01       Infinite                Automatic",
	]))


func test_show_binding_sorts_addresses_as_numbers() -> void:
	_router().dhcp_pool.bindings.assign({"PC-A": "192.168.10.100", "PC-B": "192.168.10.20"})
	var lines: PackedStringArray = _r.submit("show ip dhcp binding").output.split("\n")
	assert_str(lines[4]).starts_with("192.168.10.20 ")
	assert_str(lines[5]).starts_with("192.168.10.100 ")


func test_show_binding_with_no_leases_is_only_the_head() -> void:
	assert_str(_r.submit("show ip dhcp binding").output).is_equal(_g(BINDING_HEAD))
	_router().dhcp_pool = null
	assert_str(_r.submit("show ip dhcp binding").output).is_equal(_g(BINDING_HEAD))


func test_show_binding_parses_in_both_exec_modes_on_routers_only() -> void:
	for line: String in ["sh ip dhcp bind", "sh ip d b", "SHOW IP DHCP BINDING"]:
		assert_bool(_r.submit(line).ok).override_failure_message(line).is_true()
	_r.submit("enable")
	assert_bool(_r.submit("show ip dhcp binding").ok).is_true()
	assert_str(_r.submit("show ip dhcp").output).is_equal("% Incomplete command.")
	assert_bool(_t.sim.open_session("S1").submit("show ip dhcp binding").ok).is_false()


# --- show running-config -------------------------------------------------------------


func test_running_config_shows_the_pool_before_the_interfaces() -> void:
	_router().dhcp_pool.exclude("192.168.10.254", "192.168.10.254")
	assert_str(CliFormatters.running_config(_router())).contains(_g([
		"!",
		"ip dhcp excluded-address 192.168.10.1 192.168.10.9",
		"ip dhcp excluded-address 192.168.10.254",
		"!",
		"ip dhcp pool STAFF",
		" network 192.168.10.0 255.255.255.0",
		" default-router 192.168.10.1",
		" lease infinite",
		"!",
		"interface GigabitEthernet0/0",
	]))


func test_running_config_without_exclusions_or_a_pool() -> void:
	_router().dhcp_pool.excluded.clear()
	assert_str(CliFormatters.running_config(_router())).contains("hostname R1\n!\nip dhcp pool STAFF\n").not_contains("excluded")
	_router().dhcp_pool = null
	assert_str(CliFormatters.running_config(_router())).not_contains("dhcp")
