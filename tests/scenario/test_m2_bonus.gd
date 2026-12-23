class_name TestM2Bonus
extends GdUnitTestSuite
## M2's optional "block the attacker with an ACL" bonus (task 5.5, SPEC §10).
## EDGE (R1) sits between web1 and the provider; behind the provider, INET2 is
## the attacker (203.0.113.45, behind a locked customer router, CPE) and INET1
## another internet user (203.0.113.80, on ISP's own /26).
## These pin what keeps the bonus honest: it unlocks only once the attacker's
## IP is reported (else the tick would name the attacker), nothing the player
## can reach tells the attacker's host from any other address in the logs (the
## attacker's segment takes nothing from our side, so no round trip to it ever
## completes, whatever EDGE claims to be), and only a precise block on EDGE
## passes.

const PATH: String = "res://scenarios/m2_log_triage.json"
const ATTACKER: String = "203.0.113.45"
const VISITOR: String = "203.0.113.80"
const WEB1_IP: String = "198.18.10.10"
const ISP_SECRET: String = "Tr4nsit-Only-8823"
const ISP_CONSOLE: String = "Tr4nsit-Con-5530"


func _data() -> Dictionary:
	var data: Dictionary = ScenarioRunner.read(PATH)
	assert_bool(data.is_empty()).is_false()
	return data


func _sim() -> NetworkSim:
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(_data(), "m2_log_triage").errors).is_empty()
	return sim


func _state(sim: NetworkSim, id: String) -> ObjectiveState:
	for s: ObjectiveState in sim.objective_states():
		if s.id == id:
			return s
	return null


## Configures EDGE from privileged mode; every line must be accepted.
func _edge(sim: NetworkSim, lines: Array) -> void:
	var session: CliSession = sim.open_session("R1")
	for line: String in ["enable", "configure terminal"] + lines + ["end"]:
		var res: CliResult = session.submit(line)
		assert_bool(res.ok).override_failure_message("'%s': %s" % [line, res.output]).is_true()


func _reported(sim: NetworkSim) -> NetworkSim:
	assert_bool(sim.submit_report("attacker_ip", ATTACKER).correct).is_true()
	return sim


func _block(sim: NetworkSim, entries: Array, iface: String = "g0/1", direction: String = "in") -> void:
	var lines: Array = []
	for e: String in entries:
		lines.append("access-list 10 " + e)
	_edge(sim, lines + ["interface " + iface, "ip access-group 10 " + direction])


func _log_addresses(sim: NetworkSim) -> Array[String]:
	var seen: Array[String] = []
	for entry: Dictionary in sim.scenario_view().logs():
		for line: LogLine in sim.query_logs(entry["source"], entry["file"], null):
			if not line.src_ip().is_empty() and not seen.has(line.src_ip()):
				seen.append(line.src_ip())
	return seen


func test_the_network_starts_up_and_the_attacker_gets_through() -> void:
	var sim: NetworkSim = _sim()
	assert_bool(sim.ping("INET1", WEB1_IP).success).is_true()
	# The attacker's packets reach web1; only web1's answers die on the way
	# back, at the provider, which lets nothing from our side into the
	# attacker's segment.
	var r: PingResult = sim.ping("INET2", WEB1_IP)
	assert_bool(r.success).is_false()
	assert_bool(r.reply_failed).is_true()
	assert_str(r.fail_at).is_equal("ISP")
	assert_bool(sim.ping("WEB1", ATTACKER).success).is_false()


func test_the_bonus_is_locked_until_the_attacker_ip_is_reported() -> void:
	var sim: NetworkSim = _sim()
	for id: String in ["attacker_blocked", "others_reach_web1"]:
		var s: ObjectiveState = _state(sim, id)
		assert_bool(s.bonus).is_true()
		assert_bool(s.locked).is_true()
		assert_bool(s.passed).is_false()
	# A block made before the report changes nothing a player can see, so
	# trying addresses one by one does not reveal which is the attacker.
	_block(sim, ["deny host " + ATTACKER, "permit any"])
	var before: String = str(sim.objective_states().map(func(s: ObjectiveState) -> Array: return [s.passed, s.detail, s.hint]))
	var other := _sim()
	_block(other, ["deny host 192.0.2.88", "permit any"])
	var other_view: String = str(other.objective_states().map(func(s: ObjectiveState) -> Array: return [s.passed, s.detail, s.hint]))
	assert_str(before).is_equal(other_view)
	_reported(sim)
	assert_bool(_state(sim, "attacker_blocked").locked).is_false()
	assert_bool(_state(sim, "attacker_blocked").passed).is_true()


func test_once_reported_the_attacker_still_gets_through() -> void:
	var sim: NetworkSim = _reported(_sim())
	var s: ObjectiveState = _state(sim, "attacker_blocked")
	assert_bool(s.passed).is_false()
	# Not "blocked, but not at R1": the provider only drops web1's answers.
	assert_str(s.detail).is_equal("still gets there; only the reply is lost")
	assert_str(s.hint).is_empty()
	assert_bool(_state(sim, "others_reach_web1").passed).is_true()


func test_the_full_solution_records_the_bonus_in_the_debrief() -> void:
	var data: Dictionary = _data()
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(data, "m2_log_triage").errors).is_empty()
	assert_array(ScenarioRunner.apply_solution(sim, data)).is_empty()
	var view: DebriefView = sim.debrief_view()
	assert_bool(view.completed()).is_true()
	var bonus: Array = view.objectives().filter(func(o: Dictionary) -> bool: return o["bonus"])
	assert_int(bonus.size()).is_equal(2)
	for o: Dictionary in bonus:
		assert_bool(o["passed"]).override_failure_message(o["id"]).is_true()


func test_blocking_the_attackers_whole_network_cuts_off_others() -> void:
	var sim: NetworkSim = _reported(_sim())
	_block(sim, ["deny 203.0.113.0 0.0.0.255", "permit any"])
	assert_bool(_state(sim, "attacker_blocked").passed).is_true()
	var others: ObjectiveState = _state(sim, "others_reach_web1")
	assert_bool(others.passed).is_false()
	assert_str(PingResult.reason_name(others.fail_reason)).is_equal("ACL_DENIED")
	assert_str(others.hint).contains("deny host")


func test_forgetting_permit_any_cuts_off_others() -> void:
	var sim: NetworkSim = _reported(_sim())
	_block(sim, ["deny host " + ATTACKER])
	assert_bool(_state(sim, "attacker_blocked").passed).is_true()
	assert_bool(_state(sim, "others_reach_web1").passed).is_false()


func test_an_outbound_list_toward_web1_also_counts() -> void:
	var sim: NetworkSim = _reported(_sim())
	_block(sim, ["deny host " + ATTACKER, "permit any"], "g0/0", "out")
	assert_bool(_state(sim, "attacker_blocked").passed).is_true()
	assert_bool(_state(sim, "others_reach_web1").passed).is_true()


func test_cutting_the_line_or_misrouting_is_not_a_block() -> void:
	var sim: NetworkSim = _reported(_sim())
	_edge(sim, ["interface g0/1", "shutdown"])
	var s: ObjectiveState = _state(sim, "attacker_blocked")
	assert_bool(s.passed).is_false()
	assert_str(s.detail).is_equal("unreachable for another reason")
	assert_str(s.hint).contains("no shutdown")
	assert_bool(_state(sim, "others_reach_web1").passed).is_false()

	var routed: NetworkSim = _reported(_sim())
	_edge(routed, ["ip route 203.0.113.45 255.255.255.255 198.18.10.99"])
	assert_bool(_state(routed, "attacker_blocked").passed).is_false()


func test_edge_cannot_tell_the_attacker_from_any_other_address() -> void:
	# The provider takes traffic from our side only from web1's address, so a
	# ping (or ssh) from EDGE to the attacker looks exactly like one to any
	# address in the logs.
	var sim: NetworkSim = _sim()
	var targets: Array[String] = _log_addresses(sim)
	assert_array(targets).contains([ATTACKER, "192.0.2.88", "198.51.100.7"])
	targets.append(VISITOR)
	var session: CliSession = sim.open_session("R1")
	session.submit("enable")
	for ip: String in targets:
		var r: PingResult = sim.ping("R1", ip)
		assert_bool(r.success).override_failure_message(ip).is_false()
		assert_str(PingResult.reason_name(r.fail_reason)).override_failure_message(ip).is_equal("ACL_DENIED")
		assert_str(r.fail_at).override_failure_message(ip).is_equal("ISP")
		var out: String = session.submit("ping " + ip).output.replace(ip, "X")
		assert_str(out).is_equal(session.submit("ping 192.0.2.250").output.replace("192.0.2.250", "X"))
		var ssh: String = session.submit("ssh -l admin " + ip).output.replace(ip, "X")
		assert_str(ssh).is_equal(session.submit("ssh -l admin 192.0.2.250").output.replace("192.0.2.250", "X"))


func test_readdressing_edge_does_not_get_round_the_provider() -> void:
	# Found in review: on .3 (the /30's broadcast address, which the sim takes)
	# EDGE escaped a list that denied only .2. The provider now takes traffic
	# from our side only from web1's address, so no address EDGE can give
	# itself (in the transit /30, or a wider mask that reaches web1's block)
	# lets it tell the attacker from any other internet address.
	var sources: Array = [
		["198.18.0.3", "255.255.255.252"], ["198.18.0.1", "255.255.255.252"],
		["198.18.0.0", "255.255.255.252"], ["198.18.10.10", "255.255.240.0"],
		["198.18.10.200", "255.255.240.0"], ["198.18.0.2", "255.255.0.0"],
	]
	for src: Array in sources:
		var sim: NetworkSim = _sim()
		var session: CliSession = sim.open_session("R1")
		for line: String in ["enable", "configure terminal", "interface g0/1", "ip address %s %s" % src, "end"]:
			session.submit(line)
		for ip: String in [ATTACKER, VISITOR, "192.0.2.88"]:
			var r: PingResult = sim.ping("R1", ip)
			assert_bool(r.success).override_failure_message("%s from %s" % [ip, src[0]]).is_false()
		assert_str(session.submit("ping " + ATTACKER).output.replace(ATTACKER, "X")).override_failure_message(src[0]).is_equal(
			session.submit("ping 192.0.2.250").output.replace("192.0.2.250", "X")
		)


func test_a_nat_alias_does_not_bring_back_the_probe() -> void:
	# Found in review: Gi0/1 as web1's address with a wide mask, `ip nat
	# outside`, and a static NAT whose global is the old transit address, so
	# ISP's return route to 198.18.0.2 reached EDGE again.
	var sim: NetworkSim = _sim()
	var session: CliSession = sim.open_session("R1")
	for line: String in [
		"enable", "configure terminal", "interface g0/1",
		"ip address 198.18.10.10 255.255.240.0", "ip nat outside", "exit",
		"interface g0/0", "ip nat inside", "exit",
		"ip nat inside source static 198.18.10.10 198.18.0.2", "end",
	]:
		session.submit(line)
	# INET1 may answer now (its address is in no log); the attacker never does,
	# and nothing next to any log address does either: the attacker's gateway
	# sits behind the provider's block too, so a guess like "ping the .1 of each
	# log address's network" finds nothing.
	for ip: String in _log_addresses(sim):
		var octets: PackedStringArray = ip.split(".")
		var last: int = octets[3].to_int()
		var net: String = ".".join(octets.slice(0, 3)) + "."
		for probe: String in [ip, net + "1", net + "254", net + str(last - 1), net + str(last + 1)]:
			assert_bool(sim.ping("R1", probe).success).override_failure_message(probe).is_false()
	assert_str(session.submit("ping " + ATTACKER).output.replace(ATTACKER, "X")).is_equal(
		session.submit("ping 192.0.2.250").output.replace("192.0.2.250", "X")
	)


func test_no_other_console_can_probe_or_shows_an_address() -> void:
	var sim: NetworkSim = _sim()
	# The provider's gear asks for a console password the player never sees, so
	# not even user mode's `show ip route` (it holds the route to the attacker)
	# is in reach.
	for id: String in ["ISP", "NET-SW", "CPE"]:
		var session: CliSession = sim.open_session(id)
		assert_bool(session.is_password_prompt()).override_failure_message(id).is_true()
		for guess: String in ["cisco", "class", "admin", "enable", "show ip route", "show ip interface brief"]:
			assert_str(session.submit(guess).output).override_failure_message(id).not_contains("203.0.113")
		assert_str(session.prompt()).override_failure_message(id).is_equal("Password:")
		# Behind it, `enable` still wants its own secret.
		session.submit(ISP_CONSOLE)
		session.submit("enable")
		assert_bool(session.is_password_prompt()).override_failure_message(id).is_true()
	# Servers have no ping or ipconfig, and their names give nothing away.
	for id: String in ["INET1", "INET2"]:
		var session: CliSession = sim.open_session(id)
		for line: String in ["ping " + WEB1_IP, "ipconfig", "ifconfig"]:
			assert_str(session.submit(line).output).not_contains("203.0.113")
		assert_str(sim.device_view(id).hostname()).not_contains("45")
	var seen: String = str(sim.scenario_view().devices()) + sim.scenario_view().briefing() + str(sim.scenario_view().hints())
	assert_str(seen).not_contains(ATTACKER)
	assert_str(seen).not_contains(ISP_SECRET)
	assert_str(seen).not_contains(ISP_CONSOLE)
	assert_str(str(sim.device_view("ISP").interface_names())).not_contains(ISP_SECRET)
