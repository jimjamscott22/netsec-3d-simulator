class_name TestM4RemoteAccess
extends GdUnitTestSuite
## The real `scenarios/m4_remote_access.json` (task 4.5): static routes both
## ways between HQ and the branch, then SSH to the branch router. Each test
## checks one step of the intended path or one known shortcut.

const PATH: String = "res://scenarios/m4_remote_access.json"
const FILE_ID: String = "m4_remote_access"

const R1_ROUTE: Array[String] = ["enable", "configure terminal", "ip route 172.16.20.0 255.255.255.0 10.0.0.2", "end"]
const R2_ROUTE: Array[String] = ["enable", "configure terminal", "ip route 192.168.10.0 255.255.255.0 10.0.0.1", "end"]


# --- helpers ----------------------------------------------------------------


func _data() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	assert_bool(parsed is Dictionary).override_failure_message("scenario did not parse").is_true()
	return parsed


func _sim() -> NetworkSim:
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(_data(), FILE_ID).errors).is_empty()
	return sim


func _cli(sim: NetworkSim, device: String, lines: Array[String]) -> void:
	var session: CliSession = sim.open_session(device)
	for line: String in lines:
		var r: CliResult = session.submit(line)
		assert_bool(r.ok).override_failure_message("%s: '%s' -> %s" % [device, line, r.output]).is_true()


func _config(sim: NetworkSim, device: String, lines: Array[String]) -> void:
	_cli(sim, device, (["enable", "configure terminal"] as Array[String]) + lines)


func _state(sim: NetworkSim, id: String) -> ObjectiveState:
	for s: ObjectiveState in sim.objective_states():
		if s.id == id:
			return s
	fail("no objective %s" % id)
	return ObjectiveState.new()


func _mission_done(sim: NetworkSim) -> bool:
	return ObjectiveEvaluator.all_passed(sim.objective_states())


func _routes(sim: NetworkSim) -> void:
	_cli(sim, "R1", R1_ROUTE)
	_cli(sim, "R2", R2_ROUTE)


## The SSH half of the solution on R2, one line at a time.
## The user comes last so every reason shows up in turn: the vty lines are
## checked before the user list.
const R2_SSH: Array[String] = [
	"hostname BRANCH", "ip domain-name corp.local", "crypto key generate rsa",
	"line vty 0 4", "transport input ssh", "login local", "username netadmin secret Br4nch-2026",
]


# --- shape ------------------------------------------------------------------


func test_shape() -> void:
	var data: Dictionary = _data()
	var ids: Array = data["objectives"].map(func(o: Dictionary) -> String: return o["id"])
	assert_array(ids).is_equal(["ping_branch", "r2_name", "ssh_branch"])
	assert_int(int(data["spare_cables"])).is_equal(0)
	for link: Dictionary in data["links"]:
		assert_bool(link["locked"]).override_failure_message(str(link)).is_true()
	var sim := _sim()
	for pc: String in ["PC-A", "PC-B"]:
		assert_bool(sim.device_view(pc).locked()).override_failure_message(pc).is_true()


func test_the_mission_starts_incomplete_with_the_routing_hint() -> void:
	var sim := _sim()
	assert_bool(_mission_done(sim)).is_false()
	var ping: ObjectiveState = _state(sim, "ping_branch")
	assert_bool(ping.passed).is_false()
	assert_int(ping.fail_reason).is_equal(PingResult.FailReason.NO_ROUTE)
	assert_str(ping.hint).contains("172.16.20.0/24")
	var ssh: ObjectiveState = _state(sim, "ssh_branch")
	assert_str(SshResult.reason_name(ssh.ssh_reason)).is_equal("UNREACHABLE")
	assert_str(ssh.hint).is_equal(ping.hint)


func test_the_reply_needs_a_route_back() -> void:
	var sim := _sim()
	_cli(sim, "R1", R1_ROUTE)
	var r: PingResult = sim.ping("PC-A", "172.16.20.10")
	assert_bool(r.success).is_false()
	assert_int(r.fail_reason).is_equal(PingResult.FailReason.NO_ROUTE)
	assert_str(r.fail_at).is_equal("R2")
	_cli(sim, "R2", R2_ROUTE)
	assert_bool(_state(sim, "ping_branch").passed).is_true()


func test_each_ssh_step_is_named_until_the_mission_is_done() -> void:
	var sim := _sim()
	_routes(sim)
	var expected: Array[String] = [
		"DEFAULT_HOSTNAME", "NO_DOMAIN_NAME", "NO_RSA_KEY", "NO_SSH_TRANSPORT", "NO_SSH_TRANSPORT", "NO_LOGIN_LOCAL", "UNKNOWN_USER",
	]
	# Before each line of R2_SSH, the objective names what is still missing
	# (`line vty 0 4` alone only enters the line, so it fixes nothing).
	var session: CliSession = sim.open_session("R2")
	_cli_on(session, ["enable", "configure terminal"])
	for i in R2_SSH.size():
		var s: ObjectiveState = _state(sim, "ssh_branch")
		assert_str(SshResult.reason_name(s.ssh_reason)).override_failure_message("before '%s'" % R2_SSH[i]).is_equal(expected[i])
		assert_str(s.hint).override_failure_message("before '%s'" % R2_SSH[i]).is_not_empty()
		assert_bool(_mission_done(sim)).is_false()
		_cli_on(session, [R2_SSH[i]])
	assert_bool(_state(sim, "ssh_branch").passed).is_true()
	assert_bool(_state(sim, "r2_name").passed).is_true()
	assert_bool(_mission_done(sim)).is_true()


func _cli_on(session: CliSession, lines: Array[String]) -> void:
	for line: String in lines:
		var r: CliResult = session.submit(line)
		assert_bool(r.ok).override_failure_message("'%s' -> %s" % [line, r.output]).is_true()


func test_default_routes_are_an_accepted_answer() -> void:
	var sim := _sim()
	_config(sim, "R1", ["ip route 0.0.0.0 0.0.0.0 10.0.0.2"])
	_config(sim, "R2", ["ip route 0.0.0.0 0.0.0.0 10.0.0.1"])
	_config(sim, "R2", R2_SSH)
	assert_bool(_mission_done(sim)).is_true()


func test_netadmin_really_logs_in_from_pc_a() -> void:
	var sim := _sim()
	_routes(sim)
	_config(sim, "R2", R2_SSH)
	var pc: CliSession = sim.open_session("PC-A")
	_cli_on(pc, ["ssh -l netadmin 172.16.20.1"])
	assert_str(pc.prompt()).is_equal("netadmin@172.16.20.1's password:")
	_cli_on(pc, ["Br4nch-2026"])
	assert_str(pc.prompt()).is_equal("BRANCH>")
	_cli_on(pc, ["exit"])
	assert_str(pc.prompt()).is_equal("C:\\>")


# --- shortcuts ----------------------------------------------------------------


func test_ssh_set_up_on_r1_instead_does_not_count() -> void:
	var sim := _sim()
	_routes(sim)
	# Everything SSH needs, but on HQ's router; the objective targets 172.16.20.1.
	_config(sim, "R1", ["ip domain-name corp.local", "crypto key generate rsa",
		"username netadmin secret x", "line vty 0 4", "transport input ssh", "login local"])
	_config(sim, "R2", ["hostname BRANCH"])
	assert_str(SshResult.reason_name(_state(sim, "ssh_branch").ssh_reason)).is_equal("NO_DOMAIN_NAME")
	assert_bool(_mission_done(sim)).is_false()


func test_moving_the_branch_gateway_onto_r1_breaks_the_ping() -> void:
	var sim := _sim()
	# R1 claims 172.16.20.1 on a subinterface and runs SSH itself: the ssh
	# objective would see R1 answer, but PC-B is then unreachable.
	_config(sim, "R1", ["interface gi0/1.5", "encapsulation dot1q 5", "ip address 172.16.20.1 255.255.255.0", "exit",
		"ip domain-name corp.local", "crypto key generate rsa", "username netadmin secret x",
		"line vty 0 4", "transport input ssh", "login local"])
	_config(sim, "R2", ["hostname BRANCH", "ip route 192.168.10.0 255.255.255.0 10.0.0.1"])
	assert_bool(_state(sim, "ping_branch").passed).is_false()
	assert_bool(_mission_done(sim)).is_false()


func test_renaming_r1_branch_does_not_count() -> void:
	var sim := _sim()
	_config(sim, "R1", ["hostname BRANCH"])
	assert_bool(_state(sim, "r2_name").passed).is_false()


func test_a_slash_32_for_the_branch_address_on_r1_does_not_count() -> void:
	var sim := _sim()
	_routes(sim)
	# A /32 on R1 answers for 172.16.20.1 without stealing traffic to PC-B, so the
	# ping still goes through R2; SSH then reaches R1, not the branch router.
	_config(sim, "R1", ["interface gi0/1.5", "encapsulation dot1q 5", "ip address 172.16.20.1 255.255.255.255", "exit",
		"hostname EDGE", "ip domain-name corp.local", "crypto key generate rsa", "username netadmin secret x",
		"line vty 0 4", "transport input ssh", "login local"])
	_config(sim, "R2", ["hostname BRANCH"])
	assert_bool(_state(sim, "ping_branch").passed).is_true()
	assert_bool(_state(sim, "ssh_branch").passed).is_false()
	assert_str(_state(sim, "ssh_branch").detail).is_equal("reached, but R1 answered, not R2")
	assert_bool(_mission_done(sim)).is_false()
