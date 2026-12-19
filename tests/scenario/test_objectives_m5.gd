class_name TestObjectivesM5
extends GdUnitTestSuite
## The `no_ping` objective (task 5.3) on the M1 fixture: once its solution is
## applied, PC-A reaches 192.168.20.0/24 through R1. The objective passes only
## while the ping fails with exactly its `expect_reason`.

const FIXTURE: String = "res://tests/scenario/fixtures/valid_m1.json"
const FILE_ID: String = "m1_vlan_ping"
const HINTS: Array = [
	{"reason": "NO_LINK", "text": "Cable PC-B first."},
	{"reason": "ADMIN_DOWN", "text": "A port is shut down."},
	{"reason": "ACL_DENIED", "text": "An access list drops it."},
]


## ping_ab, then a no_ping from PC-A to R1's VLAN 20 gateway address.
func _data() -> Dictionary:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	data["objectives"] = [
		data["objectives"][0],
		{
			"id": "block_gw20", "type": "no_ping", "description": "PC-A is kept off R1's VLAN 20 address",
			"from": "PC-A", "to_ip": "192.168.20.1", "expect_reason": "ACL_DENIED",
		},
	]
	data["hints"] = HINTS
	return data


func _load(data: Dictionary) -> NetworkSim:
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(data, FILE_ID).errors).is_empty()
	return sim


func _solved() -> NetworkSim:
	var data: Dictionary = _data()
	var sim := _load(data)
	for step: Dictionary in data["solution"]:
		if step.has("link"):
			sim.connect_link(step["link"]["a"], step["link"]["b"])
			continue
		var session: CliSession = sim.open_session(step["device"])
		for line: String in step["commands"]:
			session.submit(line)
	return sim


func _no_ping(sim: NetworkSim) -> ObjectiveState:
	return sim.objective_states()[1]


func _r1(sim: NetworkSim, lines: Array) -> void:
	var session: CliSession = sim.open_session("R1")
	for line: String in ["enable", "configure terminal"] + lines:
		var res: CliResult = session.submit(line)
		assert_bool(res.ok).override_failure_message("'%s': %s" % [line, res.output]).is_true()


func test_a_failure_for_another_reason_does_not_pass() -> void:
	# At the start the ping fails, but not because of an ACL.
	var s: ObjectiveState = _no_ping(_load(_data()))
	assert_int(s.type).is_equal(ObjectiveState.Type.NO_PING)
	assert_bool(s.passed).is_false()
	assert_str(PingResult.reason_name(s.fail_reason)).is_not_equal("NONE")
	assert_str(PingResult.reason_name(s.fail_reason)).is_not_equal("ACL_DENIED")
	assert_str(s.detail).is_equal("unreachable for another reason")


func test_a_ping_that_gets_through_does_not_pass() -> void:
	var s: ObjectiveState = _no_ping(_solved())
	assert_bool(s.passed).is_false()
	assert_str(PingResult.reason_name(s.fail_reason)).is_equal("NONE")
	assert_str(s.hint).is_empty()
	assert_str(s.detail).is_equal("still reachable")


func test_the_expected_failure_passes() -> void:
	var sim := _solved()
	# A standard list matches the source only, so it goes where PC-A's packets
	# come in: Gi0/0.10, inbound.
	_r1(sim, ["access-list 1 deny host 192.168.10.10", "access-list 1 permit any", "interface g0/0.10", "ip access-group 1 in"])
	var s: ObjectiveState = _no_ping(sim)
	assert_bool(s.passed).override_failure_message(s.detail).is_true()
	assert_str(s.detail).is_empty()
	assert_str(s.hint).is_empty()
	assert_str(PingResult.reason_name(s.fail_reason)).is_equal("NONE")
	_r1(sim, ["interface g0/0.10", "no ip access-group 1 in"])
	assert_str(_no_ping(sim).detail).is_equal("still reachable")


func test_a_lost_reply_is_not_a_block_and_gets_no_hint() -> void:
	# PC-B answers toward a gateway that isn't there: PC-A's echo still
	# arrives, so PC-A is not kept off PC-B, even though the ping fails.
	var data: Dictionary = _data()
	data["objectives"][1]["to_ip"] = "192.168.20.10"
	data["devices"][3]["config"]["gateway"] = "192.168.20.99"
	assert_str(data["devices"][3]["id"]).is_equal("PC-B")
	var sim := _load(data)
	for step: Dictionary in data["solution"]:
		if step.has("link"):
			sim.connect_link(step["link"]["a"], step["link"]["b"])
		else:
			var session: CliSession = sim.open_session(step["device"])
			for line: String in step["commands"]:
				session.submit(line)
	var s: ObjectiveState = _no_ping(sim)
	assert_bool(s.passed).is_false()
	assert_str(s.detail).is_equal("still gets there; only the reply is lost")
	assert_str(PingResult.reason_name(s.fail_reason)).is_equal("HOST_UNREACHABLE")
	assert_str(s.hint).is_empty()
	# A drop of the expected kind on the reply still counts, as before.
	data["objectives"][1]["expect_reason"] = "HOST_UNREACHABLE"
	data["hints"] = HINTS
	var by_reason := _load(data)
	for step: Dictionary in data["solution"]:
		if step.has("link"):
			by_reason.connect_link(step["link"]["a"], step["link"]["b"])
		else:
			var session: CliSession = by_reason.open_session(step["device"])
			for line: String in step["commands"]:
				session.submit(line)
	assert_bool(_no_ping(by_reason).passed).is_true()


func test_breaking_the_network_instead_reports_what_broke() -> void:
	var sim := _solved()
	_r1(sim, ["interface g0/0", "shutdown"])
	var s: ObjectiveState = _no_ping(sim)
	assert_bool(s.passed).is_false()
	assert_str(PingResult.reason_name(s.fail_reason)).is_equal("ADMIN_DOWN")
	assert_str(s.hint).is_equal("A port is shut down.")
	assert_str(s.detail).is_equal("unreachable for another reason")
	# And the paired ping fails too.
	assert_bool(sim.objective_states()[0].passed).is_false()


func test_at_requires_the_drop_on_that_device() -> void:
	var data: Dictionary = _data()
	data["objectives"][1]["at"] = "R1"
	var sim := _load(data)
	for step: Dictionary in data["solution"]:
		if step.has("link"):
			sim.connect_link(step["link"]["a"], step["link"]["b"])
			continue
		var session: CliSession = sim.open_session(step["device"])
		for line: String in step["commands"]:
			session.submit(line)
	_r1(sim, ["access-list 1 deny host 192.168.10.10", "access-list 1 permit any", "interface g0/0.10", "ip access-group 1 in"])
	assert_bool(_no_ping(sim).passed).override_failure_message(_no_ping(sim).detail).is_true()
	# The same block named on another device does not count.
	data["objectives"][1]["at"] = "S1"
	sim = _load(data)
	for step: Dictionary in data["solution"]:
		if step.has("link"):
			sim.connect_link(step["link"]["a"], step["link"]["b"])
			continue
		var session: CliSession = sim.open_session(step["device"])
		for line: String in step["commands"]:
			session.submit(line)
	_r1(sim, ["access-list 1 deny host 192.168.10.10", "access-list 1 permit any", "interface g0/0.10", "ip access-group 1 in"])
	var s: ObjectiveState = _no_ping(sim)
	assert_bool(s.passed).is_false()
	assert_str(s.detail).is_equal("blocked, but not at S1")
	assert_str(s.hint).is_empty()
