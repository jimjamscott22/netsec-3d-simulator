class_name TestObjectivesM4
extends GdUnitTestSuite
## The `ssh` objective (task 4.4) on the M1 fixture: once its solution is
## applied, PC-A reaches R1 at 192.168.10.1. The objective passes when admin
## could log in (the password aside) and otherwise names what is missing.

const FIXTURE: String = "res://tests/scenario/fixtures/valid_m1.json"
const FILE_ID: String = "m1_vlan_ping"


func _data(hints: Array = []) -> Dictionary:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	data["objectives"] = [
		{"id": "ssh_r1", "type": "ssh", "description": "SSH to R1 as admin", "from": "PC-A", "to_ip": "192.168.10.1", "user": "admin"},
	]
	data["hints"] = hints
	return data


func _load(data: Dictionary) -> NetworkSim:
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(data, FILE_ID).errors).is_empty()
	return sim


## Loads the fixture and applies its whole solution, so R1 answers PC-A.
func _solved(data: Dictionary) -> NetworkSim:
	var sim := _load(data)
	for step: Dictionary in data["solution"]:
		if step.has("link"):
			sim.connect_link(step["link"]["a"], step["link"]["b"])
			continue
		var session: CliSession = sim.open_session(step["device"])
		for line: String in step["commands"]:
			session.submit(line)
	return sim


func _state(sim: NetworkSim) -> ObjectiveState:
	return sim.objective_states()[0]


func _r1(sim: NetworkSim, lines: Array) -> void:
	var session: CliSession = sim.open_session("R1")
	for line: String in ["enable", "configure terminal"] + lines:
		var res: CliResult = session.submit(line)
		assert_bool(res.ok).override_failure_message("'%s': %s" % [line, res.output]).is_true()


func test_type_and_unreachable_start() -> void:
	var sim := _load(_data([{"reason": "NO_LINK", "text": "Cable PC-B first."}]))
	var s: ObjectiveState = _state(sim)
	assert_int(s.type).is_equal(ObjectiveState.Type.SSH)
	assert_bool(s.passed).is_false()
	assert_str(SshResult.reason_name(s.ssh_reason)).is_equal("UNREACHABLE")
	# Unreachable reports the ping's reason and its hint, like a ping objective.
	assert_int(s.fail_reason).is_not_equal(PingResult.FailReason.NONE)
	assert_str(s.detail).is_equal("192.168.10.1 does not answer")


func test_each_missing_precondition_is_named_until_it_passes() -> void:
	var sim := _solved(_data())
	var steps: Array = [
		# The fixture's R1 still has the factory hostname.
		["DEFAULT_HOSTNAME", "R1 still has its factory hostname", []],
		["NO_DOMAIN_NAME", "R1 has no domain name", ["hostname EDGE"]],
		["NO_RSA_KEY", "R1 has no RSA key", ["ip domain-name lab.local"]],
		["NO_SSH_TRANSPORT", "R1's vty lines don't accept SSH", ["crypto key generate rsa"]],
		["NO_LOGIN_LOCAL", "R1's vty lines don't check local users", ["line vty 0 4", "transport input ssh"]],
		["UNKNOWN_USER", 'R1 has no user "admin"', ["line vty 0 4", "login local"]],
	]
	for step: Array in steps:
		_r1(sim, step[2])
		var s: ObjectiveState = _state(sim)
		assert_str(SshResult.reason_name(s.ssh_reason)).is_equal(step[0])
		assert_str(PingResult.reason_name(s.fail_reason)).is_equal("NONE")
		assert_str(s.detail).is_equal(step[1])
		assert_bool(s.passed).is_false()
	_r1(sim, ["username admin secret s3cret"])
	var done: ObjectiveState = _state(sim)
	assert_bool(done.passed).is_true()
	assert_str(SshResult.reason_name(done.ssh_reason)).is_equal("NONE")
	assert_str(done.detail).is_empty()


func test_a_pc_at_the_address_is_named() -> void:
	var data: Dictionary = _data()
	data["objectives"][0]["to_ip"] = "192.168.20.10"
	var sim := _solved(data)
	assert_str(SshResult.reason_name(_state(sim).ssh_reason)).is_equal("NOT_SSH_SERVER")
	assert_str(_state(sim).detail).is_equal("PC-B answers, but it is not a router or switch")


func test_ssh_hints_are_keyed_by_ssh_reason() -> void:
	var sim := _solved(_data([{"reason": "NO_DOMAIN_NAME", "text": "SSH keys are named after host.domain."}]))
	_r1(sim, ["hostname EDGE"])
	assert_str(_state(sim).hint).is_equal("SSH keys are named after host.domain.")
	_r1(sim, ["ip domain-name lab.local"])
	assert_str(_state(sim).hint).is_empty()


func test_passing_and_failing_emit_objective_updated() -> void:
	var sim := _solved(_data())
	var seen: Array[String] = []
	sim.events.objective_updated.connect(func(id: String, passed: bool) -> void: seen.append("%s:%s" % [id, passed]))
	_r1(sim, ["hostname EDGE", "ip domain-name lab.local", "crypto key generate rsa", "username admin secret s3cret", "line vty 0 4", "transport input ssh", "login local"])
	assert_array(seen).is_equal(["ssh_r1:true"])
	_r1(sim, ["no username admin"])
	assert_array(seen).is_equal(["ssh_r1:true", "ssh_r1:false"])


func test_a_locked_ssh_objective_shows_no_reason() -> void:
	var data: Dictionary = _data()
	data["objectives"][0]["order"] = 2
	data["objectives"].append({"id": "first", "type": "config", "description": "x", "device": "R1", "path": "hostname", "equals": "EDGE", "order": 1})
	var s: ObjectiveState = _state(_solved(data))
	assert_bool(s.locked).is_true()
	assert_str(SshResult.reason_name(s.ssh_reason)).is_equal("NONE")
	assert_str(PingResult.reason_name(s.fail_reason)).is_equal("NONE")
