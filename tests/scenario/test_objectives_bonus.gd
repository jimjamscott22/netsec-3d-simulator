class_name TestObjectivesBonus
extends GdUnitTestSuite
## Bonus objectives (`"bonus": true`): the mission completes without them, a lost
## one never fails the mission, and the debrief records them as bonus lines.

const M1: String = "res://tests/scenario/fixtures/valid_m1.json"
const M2: String = "res://tests/scenario/fixtures/valid_m2.json"


func _read(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _load(data: Dictionary, file_id: String) -> NetworkSim:
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(data, file_id).errors).is_empty()
	return sim


## M1 plus a bonus no_ping that its solution never satisfies (no ACL is made).
func _m1_with_bonus() -> Dictionary:
	var data: Dictionary = _read(M1)
	data["objectives"].append({
		"id": "block_gw20", "type": "no_ping", "bonus": true, "description": "Keep PC-A off R1's VLAN 20 address",
		"from": "PC-A", "to_ip": "192.168.20.1", "expect_reason": "ACL_DENIED",
	})
	return data


func _play_solution(sim: NetworkSim, data: Dictionary) -> void:
	for step: Dictionary in data["solution"]:
		if step.has("link"):
			assert_bool(sim.connect_link(step["link"]["a"], step["link"]["b"]).ok).is_true()
			continue
		var session: CliSession = sim.open_session(step["device"])
		for line: String in step["commands"]:
			session.submit(line)


func _state(sim: NetworkSim, id: String) -> ObjectiveState:
	for s: ObjectiveState in sim.objective_states():
		if s.id == id:
			return s
	return null


func test_the_state_says_which_objectives_are_a_bonus() -> void:
	var sim: NetworkSim = _load(_m1_with_bonus(), "m1_vlan_ping")
	assert_bool(_state(sim, "block_gw20").bonus).is_true()
	assert_bool(_state(sim, "ping_ab").bonus).is_false()


func test_the_mission_completes_without_its_bonus() -> void:
	var data: Dictionary = _m1_with_bonus()
	var sim: NetworkSim = _load(data, "m1_vlan_ping")
	var completed: Array[String] = []
	sim.events.mission_completed.connect(func(id: String) -> void: completed.append(id))
	_play_solution(sim, data)
	assert_bool(_state(sim, "block_gw20").passed).is_false()
	assert_array(completed).is_equal(["m1_vlan_ping"])
	var view: DebriefView = sim.debrief_view()
	assert_bool(view.completed()).is_true()
	var last: Dictionary = view.objectives()[-1]
	assert_str(last["id"]).is_equal("block_gw20")
	assert_bool(last["bonus"]).is_true()
	assert_bool(last["passed"]).is_false()
	assert_bool(view.objectives()[0]["bonus"]).is_false()


func test_a_bonus_done_before_the_end_is_recorded_as_passed() -> void:
	var data: Dictionary = _read(M1)
	data["objectives"].append({
		"id": "named", "type": "config", "bonus": true, "description": "R1 is called CORE",
		"device": "R1", "path": "hostname", "equals": "CORE",
	})
	var sim: NetworkSim = _load(data, "m1_vlan_ping")
	var r1: CliSession = sim.open_session("R1")
	for line: String in ["enable", "configure terminal", "hostname CORE", "end"]:
		assert_bool(r1.submit(line).ok).is_true()
	assert_bool(_state(sim, "named").passed).is_true()
	assert_object(sim.debrief_view()).is_null()
	_play_solution(sim, data)
	assert_bool(sim.debrief_view().completed()).is_true()
	var last: Dictionary = sim.debrief_view().objectives()[-1]
	assert_bool(last["bonus"]).is_true()
	assert_bool(last["passed"]).is_true()


func test_a_mission_of_only_open_bonus_objectives_is_not_complete() -> void:
	var a := ObjectiveState.new()
	a.bonus = true
	a.passed = true
	assert_bool(ObjectiveEvaluator.all_passed([a])).is_false()
	var b := ObjectiveState.new()
	b.passed = true
	assert_bool(ObjectiveEvaluator.all_passed([a, b])).is_true()
	a.passed = false
	assert_bool(ObjectiveEvaluator.all_passed([a, b])).is_true()
	b.passed = false
	assert_bool(ObjectiveEvaluator.all_passed([a, b])).is_false()


func test_a_lost_bonus_does_not_fail_the_mission() -> void:
	var data: Dictionary = _read(M2)
	(data["objectives"][1] as Dictionary)["bonus"] = true  # found_ip
	var sim: NetworkSim = _load(data, "m2_fixture")
	var failed: Array[String] = []
	sim.events.mission_failed.connect(func(id: String, objective: String) -> void: failed.append(objective))
	for i in 3:
		assert_bool(sim.submit_report("attacker_ip", "198.51.100.%d" % (i + 1)).ok).is_true()
	assert_bool(_state(sim, "found_ip").failed).is_true()
	assert_array(failed).is_empty()
	assert_object(sim.debrief_view()).is_null()
	# The required fields still finish the mission.
	sim.submit_report("attack_type", "Brute force")
	sim.submit_report("compromised_user", "deploy")
	assert_bool(sim.debrief_view().completed()).is_true()


func test_a_bonus_waits_for_earlier_steps_but_never_holds_one_back() -> void:
	var data: Dictionary = _read(M1)
	data["objectives"][0]["order"] = 3  # ping_ab waits for both below
	data["objectives"].append({
		"id": "named", "type": "config", "bonus": true, "order": 1, "description": "R1 is called CORE",
		"device": "R1", "path": "hostname", "equals": "CORE",
	})
	data["objectives"].append({
		"id": "trunk_bonus", "type": "config", "bonus": true, "order": 2, "description": "S1 Gi0/1 is a trunk",
		"device": "S1", "path": ["interfaces", "Gi0/1", "mode"], "equals": "trunk",
	})
	var sim: NetworkSim = _load(data, "m1_vlan_ping")
	_play_solution(sim, data)
	# The open bonus "named" holds back neither the later bonus nor ping_ab.
	assert_bool(_state(sim, "named").passed).is_false()
	assert_bool(_state(sim, "trunk_bonus").locked).is_false()
	assert_bool(_state(sim, "trunk_bonus").passed).is_true()
	assert_bool(_state(sim, "ping_ab").locked).is_false()
	assert_bool(sim.debrief_view().completed()).is_true()


func test_an_ordered_bonus_is_locked_until_the_earlier_required_step_passes() -> void:
	var data: Dictionary = _read(M2)
	data["objectives"][1]["order"] = 1  # found_ip
	data["objectives"].append({
		"id": "web1_named", "type": "config", "bonus": true, "order": 2, "description": "web1 renamed",
		"device": "WEB1", "path": "hostname", "equals": "web1",
	})
	var sim: NetworkSim = _load(data, "m2_fixture")
	# Already true in the fixture, but locked: it tells nothing before found_ip.
	assert_bool(_state(sim, "web1_named").locked).is_true()
	assert_bool(_state(sim, "web1_named").passed).is_false()
	sim.submit_report("attacker_ip", "203.0.113.45")
	assert_bool(_state(sim, "web1_named").locked).is_false()
	assert_bool(_state(sim, "web1_named").passed).is_true()
