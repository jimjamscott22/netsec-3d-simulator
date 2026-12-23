class_name TestM5NatAcl
extends GdUnitTestSuite
## The real `scenarios/m5_nat_acl.json` (task 5.5): static NAT gives staff
## PC-A a public address, and a standard ACL keeps the guest kiosk off the
## internet. Each test checks one step of the intended path or one known
## shortcut.

const PATH: String = "res://scenarios/m5_nat_acl.json"
const FILE_ID: String = "m5_nat_acl"

const NAT: Array[String] = [
	"interface g0/0", "ip nat inside", "interface g0/1", "ip nat outside", "exit",
	"ip nat inside source static 192.168.10.10 203.0.113.10",
]
const ACL_IN: Array[String] = [
	"access-list 10 deny host 192.168.10.50", "access-list 10 permit any", "interface g0/0", "ip access-group 10 in",
]


# --- helpers ----------------------------------------------------------------


const ISP_SECRET: String = "Upstr3am-Only-4417"
const ISP_CONSOLE: String = "Upstr3am-Con-9061"


func _data() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	assert_bool(parsed is Dictionary).override_failure_message("scenario did not parse").is_true()
	return parsed


func _sim() -> NetworkSim:
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(_data(), FILE_ID).errors).is_empty()
	return sim


func _config(sim: NetworkSim, device: String, lines: Array[String]) -> void:
	var session: CliSession = sim.open_session(device)
	var start: Array[String] = ["enable", "configure terminal"]
	if device == "ISP":
		# The player doesn't know them; these tests use it to show that what
		# they could not type anyway would not count either.
		start = [ISP_CONSOLE, "enable", ISP_SECRET, "configure terminal"]
	for line: String in start + lines:
		var r: CliResult = session.submit(line)
		assert_bool(r.ok).override_failure_message("%s: '%s' -> %s" % [device, line, r.output]).is_true()


func _state(sim: NetworkSim, id: String) -> ObjectiveState:
	for s: ObjectiveState in sim.objective_states():
		if s.id == id:
			return s
	fail("no objective %s" % id)
	return ObjectiveState.new()


func _reason(sim: NetworkSim, id: String) -> String:
	return PingResult.reason_name(_state(sim, id).fail_reason)


func _mission_done(sim: NetworkSim) -> bool:
	return ObjectiveEvaluator.all_passed(sim.objective_states())


# --- shape ------------------------------------------------------------------


func test_shape() -> void:
	var data: Dictionary = _data()
	assert_str(data["id"]).is_equal(FILE_ID)
	assert_int(int(data["sequence"])).is_equal(5)
	assert_int(int(data["spare_cables"])).is_equal(0)
	for link: Dictionary in data["links"]:
		assert_bool(link.get("locked", false)).override_failure_message(str(link)).is_true()
	for dev: Dictionary in data["devices"]:
		if dev["type"] in ["host", "server"]:
			assert_bool(dev["config"].get("locked", false)).override_failure_message(dev["id"]).is_true()
	var hints: Array = data["hints"].map(func(h: Dictionary) -> String: return h["reason"])
	assert_array(hints).contains(["NO_ROUTE", "HOST_UNREACHABLE", "ACL_DENIED"])


# --- the intended path ---------------------------------------------------------


func test_at_the_start_nothing_passes_and_each_hint_fits() -> void:
	var sim := _sim()
	# The echo gets to WEB; the reply to a private address dies at ISP.
	assert_str(_reason(sim, "staff_out")).is_equal("NO_ROUTE")
	assert_str(_reason(sim, "staff_in")).is_equal("HOST_UNREACHABLE")
	# The guest fails too, but not because of an access list.
	assert_bool(_state(sim, "guest_blocked").passed).is_false()
	assert_str(_reason(sim, "guest_blocked")).is_equal("NO_ROUTE")
	# Its echo still reaches WEB, so it is not cut off; no hint (the return-path
	# hint is about NAT for staff, which the guest must not get).
	assert_str(_state(sim, "guest_blocked").detail).is_equal("still gets there; only the reply is lost")
	assert_str(_state(sim, "guest_blocked").hint).is_empty()
	assert_str(_state(sim, "staff_out").hint).contains("ip nat inside source static")


func test_nat_alone_lets_staff_through_both_ways() -> void:
	var sim := _sim()
	_config(sim, "R1", NAT)
	assert_bool(_state(sim, "staff_out").passed).is_true()
	assert_bool(_state(sim, "staff_in").passed).is_true()
	assert_bool(_state(sim, "guest_blocked").passed).is_false()
	assert_bool(_mission_done(sim)).is_false()


func test_the_acl_finishes_the_mission() -> void:
	var sim := _sim()
	_config(sim, "R1", NAT)
	_config(sim, "R1", ACL_IN)
	assert_bool(_state(sim, "guest_blocked").passed).is_true()
	assert_bool(_mission_done(sim)).is_true()


func test_an_outbound_acl_on_the_outside_also_works() -> void:
	# On Gi0/1 out the list sees PC-A after NAT (203.0.113.10) and the guest
	# untranslated, so denying the guest there is just as good.
	var sim := _sim()
	_config(sim, "R1", NAT)
	_config(sim, "R1", ["access-list 20 deny host 192.168.10.50", "access-list 20 permit any", "interface g0/1", "ip access-group 20 out"])
	assert_bool(_mission_done(sim)).is_true()


# --- shortcuts ----------------------------------------------------------------


func test_a_list_with_no_permit_cuts_staff_off_too() -> void:
	var sim := _sim()
	_config(sim, "R1", NAT)
	_config(sim, "R1", ["access-list 10 deny host 192.168.10.50", "interface g0/0", "ip access-group 10 in"])
	assert_bool(_state(sim, "guest_blocked").passed).is_true()
	assert_str(_reason(sim, "staff_out")).is_equal("ACL_DENIED")
	assert_bool(_mission_done(sim)).is_false()


func test_denying_the_whole_lan_fails_the_staff_objective() -> void:
	var sim := _sim()
	_config(sim, "R1", NAT)
	_config(sim, "R1", ["access-list 10 deny 192.168.10.0 0.0.0.255", "access-list 10 permit any", "interface g0/0", "ip access-group 10 in"])
	assert_bool(_state(sim, "guest_blocked").passed).is_true()
	assert_bool(_state(sim, "staff_out").passed).is_false()
	assert_bool(_mission_done(sim)).is_false()


func test_shutting_the_outside_port_is_not_a_block() -> void:
	var sim := _sim()
	_config(sim, "R1", NAT)
	_config(sim, "R1", ["interface g0/1", "shutdown"])
	assert_bool(_state(sim, "guest_blocked").passed).is_false()
	assert_str(_state(sim, "guest_blocked").detail).is_equal("unreachable for another reason")
	assert_bool(_mission_done(sim)).is_false()


func test_a_provider_route_back_does_not_replace_nat() -> void:
	# A route on ISP back to the private LAN lets PC-A's ping out, but WEB
	# still can't reach PC-A at its public address without the mapping.
	var sim := _sim()
	_config(sim, "ISP", ["ip route 192.168.10.0 255.255.255.0 203.0.113.1"])
	assert_bool(_state(sim, "staff_out").passed).is_true()
	assert_str(_reason(sim, "staff_in")).is_equal("HOST_UNREACHABLE")
	assert_bool(_mission_done(sim)).is_false()


func test_giving_the_public_address_to_the_router_does_not_count() -> void:
	# 203.0.113.10 on an R1 subinterface answers WEB, but it is not PC-A.
	var sim := _sim()
	_config(sim, "R1", ["interface g0/1.10", "encapsulation dot1q 10", "ip address 203.0.113.10 255.255.255.255"])
	assert_bool(_state(sim, "staff_in").passed).is_false()


func test_half_a_nat_setup_does_not_count() -> void:
	# The mapping and the outside role, but no inside role: WEB's ping is
	# translated in, and PC-A's reply leaves untranslated, so WEB drops it.
	var sim := _sim()
	_config(sim, "R1", ["interface g0/1", "ip nat outside", "exit", "ip nat inside source static 192.168.10.10 203.0.113.10"])
	assert_bool(_state(sim, "staff_in").passed).is_false()
	assert_bool(_state(sim, "staff_out").passed).is_false()


func test_mapping_the_guest_too_still_needs_the_acl() -> void:
	var sim := _sim()
	_config(sim, "R1", NAT)
	_config(sim, "R1", ["ip nat inside source static 192.168.10.50 203.0.113.50"])
	assert_str(_state(sim, "guest_blocked").detail).is_equal("still reachable")
	_config(sim, "R1", ACL_IN)
	assert_bool(_mission_done(sim)).is_true()


func test_an_acl_on_the_provider_router_does_not_count() -> void:
	# Out of the player's reach (ISP keeps its enable secret), but should a
	# block on ISP ever be possible, it would not count: the objective's `at`
	# is R1.
	var sim := _sim()
	_config(sim, "R1", NAT)
	_config(sim, "ISP", ["access-list 10 deny host 192.168.10.50", "access-list 10 permit any", "interface g0/0", "ip access-group 10 in"])
	assert_bool(_state(sim, "staff_out").passed).is_true()
	assert_bool(_state(sim, "guest_blocked").passed).is_false()
	assert_str(_state(sim, "guest_blocked").detail).is_equal("blocked, but not at R1")
	assert_bool(_mission_done(sim)).is_false()


func test_nat_on_the_provider_router_is_out_of_reach() -> void:
	# A route back plus the static mapping on ISP would carry both pings
	# through R1 with no NAT on R1. The player can't type it: ISP's
	# console wants a password, so every line is just another wrong guess.
	var sim := _sim()
	var session: CliSession = sim.open_session("ISP")
	for line: String in ["enable", "cisco", "class", "Upstream", "configure terminal",
			"ip route 192.168.10.0 255.255.255.0 203.0.113.1", "interface g0/0", "ip nat inside",
			"interface g0/1", "ip nat outside", "exit", "ip nat inside source static 192.168.10.10 203.0.113.10"]:
		session.submit(line)
	assert_str(session.prompt()).is_equal("Password:")
	assert_array(sim.device_view("ISP").nat_rules()).is_empty()
	_config(sim, "R1", ACL_IN)
	assert_bool(_state(sim, "staff_out").passed).is_false()
	assert_bool(_state(sim, "staff_in").passed).is_false()
	assert_bool(_mission_done(sim)).is_false()


func test_the_provider_router_cannot_be_configured() -> void:
	# ISP's console wants a password first; past that (these tests know it) the
	# enable secret still keeps it in user mode, so nothing on ISP can stand in
	# for the work on R1.
	var sim := _sim()
	var session: CliSession = sim.open_session("ISP")
	assert_str(session.prompt()).is_equal("Password:")
	assert_bool(session.submit(ISP_SECRET).ok).is_true()
	assert_str(session.prompt()).is_equal("Password:")
	session.submit(ISP_CONSOLE)
	assert_str(session.submit("enable").output).is_equal("")
	assert_str(session.prompt()).is_equal("Password:")
	session.submit("cisco")
	session.submit("class")
	var r: CliResult = session.submit("Upstream")
	assert_str(r.output).contains("% Bad secrets")
	assert_str(session.prompt()).is_equal("ISP>")
	assert_bool(session.submit("configure terminal").ok).is_false()
