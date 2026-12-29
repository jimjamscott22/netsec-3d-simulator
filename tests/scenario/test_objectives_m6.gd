class_name TestObjectivesM6
extends GdUnitTestSuite
## The `dhcp_lease` objective and `config` paths under `dhcp_snooping` (task
## 6.4). In the fixture R1 is the real server on S1 Gi0/1, and HOME, the rogue on
## S1 Fa0/5, answers first.

const FIXTURE: String = "res://tests/scenario/fixtures/valid_m6.json"
const FILE_ID: String = "m6_rogue_dhcp"
const UPLINK: String = "S1:GigabitEthernet0/1"
const ROGUE: String = "S1:FastEthernet0/5"

var _sim: NetworkSim


func before_test() -> void:
	_sim = _load(_data())


func _data() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))


func _load(data: Dictionary) -> NetworkSim:
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(data, FILE_ID).errors).is_empty()
	return sim


func _snoop(trust: Array = []) -> void:
	_sim.set_dhcp_snooping("S1", true)
	_sim.set_dhcp_snooping_vlan("S1", 10, true)
	for port: String in trust:
		_sim.set_dhcp_trust(port, true)


func _assert_lease(reason: String, hint: String, detail: String) -> void:
	var s: ObjectiveState = _sim.objective_states()[0]
	assert_int(s.type).is_equal(ObjectiveState.Type.DHCP_LEASE)
	assert_str(LeaseCheck.reason_name(s.lease_reason)).is_equal(reason)
	assert_bool(s.passed).is_equal(reason == "NONE")
	assert_str(s.hint).is_equal(hint)
	assert_str(s.detail).is_equal(detail)


# --- each reason ---------------------------------------------------------------


func test_wrong_server_at_the_start() -> void:
	_assert_lease("DHCP_WRONG_SERVER", "wrong server hint", "a renew now would not get it from R1")


func test_blocked_when_snooping_trusts_nothing() -> void:
	_snoop()
	_assert_lease("DHCP_BLOCKED", "blocked hint", "a switch drops R1's offers")


func test_stale_until_the_renew_then_passes() -> void:
	_snoop([UPLINK])
	_assert_lease("DHCP_STALE_LEASE", "stale hint", "PC-A has not renewed its address yet")
	_sim.dhcp_release("PC-A")
	_assert_lease("DHCP_STALE_LEASE", "stale hint", "PC-A has not renewed its address yet")
	_sim.dhcp_renew("PC-A")
	_assert_lease("NONE", "", "")


func test_no_server_when_the_real_one_is_out_of_reach() -> void:
	_snoop([UPLINK])
	_sim.set_admin_up(UPLINK, false)
	_assert_lease("DHCP_NO_SERVER", "no server hint", "no DHCP server answers PC-A")


func test_no_server_when_the_pc_is_cut_off() -> void:
	_sim.set_admin_up("S1:FastEthernet0/1", false)
	_assert_lease("DHCP_NO_SERVER", "no server hint", "PC-A is not connected")


func test_no_server_when_the_pc_went_static() -> void:
	var data: Dictionary = _data()
	data["devices"][3]["config"] = {"dhcp": true}
	_sim = _load(data)
	_sim.set_host_network("PC-A", "192.168.10.50", "255.255.255.0", "192.168.10.1")
	_assert_lease("DHCP_NO_SERVER", "no server hint", "PC-A has a static address")


func test_a_blocked_server_with_no_address_left_is_not_called_blocked() -> void:
	var data: Dictionary = _data()
	data["devices"][0]["config"]["dhcp_pool"]["excluded"] = [{"from": "192.168.10.1", "to": "192.168.10.254"}]
	_sim = _load(data)
	_snoop()
	_assert_lease("DHCP_NO_SERVER", "no server hint", "no DHCP server answers PC-A")


# --- the shortcut ------------------------------------------------------------------


func test_shut_renew_and_open_again_does_not_pass() -> void:
	_sim.set_admin_up(ROGUE, false)
	_sim.dhcp_renew("PC-A")
	_assert_lease("NONE", "", "")
	_sim.set_admin_up(ROGUE, true)
	_assert_lease("DHCP_WRONG_SERVER", "wrong server hint", "a renew now would not get it from R1")


func test_trusting_the_rogue_as_well_does_not_pass() -> void:
	_snoop([UPLINK, ROGUE])
	_sim.dhcp_renew("PC-A")
	_assert_lease("DHCP_WRONG_SERVER", "wrong server hint", "a renew now would not get it from R1")


func test_checking_changes_nothing() -> void:
	_snoop([UPLINK])
	var before: String = (_sim.get_device("PC-A") as Host).lease.server_id
	assert_bool(_sim.lease_check("PC-A", "R1").ok).is_false()
	assert_str((_sim.get_device("PC-A") as Host).lease.server_id).is_equal(before)


func test_the_solution_completes_the_mission() -> void:
	var done: Array[String] = []
	_sim.events.mission_completed.connect(func(id: String) -> void: done.append(id))
	for step: Dictionary in _data()["solution"]:
		var session: CliSession = _sim.open_session(step["device"])
		for line: String in step["commands"]:
			assert_bool(session.submit(line).ok).override_failure_message(line).is_true()
	assert_array(done).is_equal([FILE_ID])


# --- config paths under dhcp_snooping --------------------------------------------------


func _passes(leaf: String, equals: Variant) -> bool:
	var data: Dictionary = _data()
	data["objectives"][1]["path"] = ["dhcp_snooping", leaf]
	data["objectives"][1]["equals"] = equals
	var sim: NetworkSim = _load(data)
	sim.set_dhcp_snooping("S1", true)
	sim.set_dhcp_snooping_vlan("S1", 20, true)
	sim.set_dhcp_snooping_vlan("S1", 10, true)
	sim.set_dhcp_trust(UPLINK, true)
	sim.set_dhcp_trust(ROGUE, true)
	return sim.objective_states()[1].passed


func test_config_paths_compare_lists_as_sets() -> void:
	assert_bool(_passes("enabled", true)).is_true()
	assert_bool(_passes("enabled", false)).is_false()
	assert_bool(_passes("vlans", [20.0, 10.0])).is_true()
	assert_bool(_passes("vlans", [10.0])).is_false()
	assert_bool(_passes("trusted_ports", ["gi0/1", "FastEthernet0/5"])).is_true()
	assert_bool(_passes("trusted_ports", ["Gi0/1"])).is_false()
	assert_bool(_passes("trusted_ports", [])).is_false()


# --- validation ----------------------------------------------------------------------------


func _errors(index: int, changes: Dictionary, drop: Array = []) -> Array[String]:
	var data: Dictionary = _data()
	var obj: Dictionary = data["objectives"][index]
	obj.merge(changes, true)
	for key: String in drop:
		obj.erase(key)
	return ScenarioValidator.validate(data, FILE_ID)


func test_dhcp_lease_needs_a_dhcp_host_and_a_server_with_a_pool() -> void:
	assert_array(_errors(0, {})).is_empty()
	assert_array(_errors(0, {}, ["from", "server"])).is_equal(["objectives[0].from: required", "objectives[0].server: required"])
	assert_array(_errors(0, {"from": "R1", "server": "S1"})).is_equal([
		'objectives[0].from: must be a host with "dhcp": true',
		"objectives[0].server: must be a router with a dhcp_pool",
	])
	assert_array(_errors(0, {"server": "R9"})).is_equal(['objectives[0].server: unknown device "R9"'])
	assert_array(_errors(0, {"to_ip": "1.1.1.1"})).is_equal(["objectives[0].to_ip: unknown key"])


func test_snooping_paths_are_checked() -> void:
	var needs: String = "objectives[1].path: dhcp_snooping needs one of enabled, vlans, trusted_ports"
	assert_array(_errors(1, {"path": "dhcp_snooping"})).is_equal([needs])
	assert_array(_errors(1, {"path": ["dhcp_snooping", "bindings"]})).is_equal([needs])
	assert_array(_errors(1, {"device": "R1"})).is_equal([
		"objectives[1].path: unknown config path for a router (start with one of hostname, interfaces)"
	])


func test_snooping_values_are_checked() -> void:
	var p: String = "objectives[1].equals"
	assert_array(_errors(1, {"path": ["dhcp_snooping", "enabled"], "equals": null})).is_equal([p + ": must be true or false"])
	assert_array(_errors(1, {"equals": []})).is_empty()
	assert_int(_errors(1, {"equals": null}).size()).is_equal(1)
	assert_int(_errors(1, {"equals": "Gi0/1"}).size()).is_equal(1)
	assert_array(_errors(1, {"equals": ["Gi0/1", "Gi0/9", "x", 5, "gi0/1"]})).is_equal([
		p + '[1]: unknown interface "GigabitEthernet0/9" for model switch_24',
		p + "[2]: invalid interface name",
		p + "[3]: invalid interface name",
		p + "[4]: listed twice",
	])
	var bad: Array[String] = _errors(1, {"path": ["dhcp_snooping", "vlans"], "equals": [10, 5000]})
	assert_int(bad.size()).is_equal(1)
	assert_str(bad[0]).starts_with(p + "[1]: must be")
