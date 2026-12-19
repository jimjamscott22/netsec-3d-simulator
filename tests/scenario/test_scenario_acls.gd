class_name TestScenarioAcls
extends GdUnitTestSuite
## A router's starting access lists: the `acls` config and the `acl_in` /
## `acl_out` interface fields (added with the M2 bonus, whose provider router
## starts with a list in place). Validated, loaded, and read by the resolver
## and by `config` objectives exactly as lists typed at the CLI.

const FIXTURE: String = "res://tests/scenario/fixtures/valid_m1.json"
const FILE_ID: String = "m1_vlan_ping"


func _data() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))


## The fixture with `cfg` as R1's starting config.
func _with_r1(cfg: Dictionary) -> Dictionary:
	var d: Dictionary = _data()
	d["devices"][0]["config"] = cfg
	return d


func _errors(cfg: Dictionary) -> Array[String]:
	return ScenarioValidator.validate(_with_r1(cfg), FILE_ID)


func _deny_host_then_permit_any() -> Array:
	return [{"action": "deny", "source": "192.168.10.10"}, {"action": "permit", "source": "any"}]


func test_a_good_acl_config_is_valid() -> void:
	assert_array(_errors({
		"acls": {
			"10": _deny_host_then_permit_any(),
			"99": [{"action": "permit", "source": "192.168.10.0", "wildcard": "0.0.0.255"}],
		},
		"interfaces": {"Gi0/0": {"acl_in": 10}, "Gi0/0.10": {"dot1q_vlan": 10, "acl_out": 99}},
	})).is_empty()


func test_list_numbers_are_standard() -> void:
	for bad: String in ["0", "100", "010", "-1"]:
		assert_array(_errors({"acls": {bad: _deny_host_then_permit_any()}})).is_equal(
			['devices[0].config.acls["%s"]: standard access lists are numbered 1 to 99' % bad]
		)
	assert_array(_errors({"acls": {"ten": _deny_host_then_permit_any()}})).is_equal(
		["devices[0].config.acls.ten: standard access lists are numbered 1 to 99"]
	)


func test_a_list_is_a_non_empty_array() -> void:
	assert_array(_errors({"acls": {"10": []}})).is_equal(['devices[0].config.acls["10"]: needs at least one entry'])
	assert_array(_errors({"acls": {"10": "deny any"}})).is_equal(['devices[0].config.acls["10"]: must be an array'])
	assert_array(_errors({"acls": []})).is_equal(["devices[0].config.acls: must be an object"])


func test_entry_fields() -> void:
	var p: String = 'devices[0].config.acls["10"][0]'
	assert_array(_errors({"acls": {"10": [{"source": "any"}]}})).is_equal([p + ".action: required"])
	assert_array(_errors({"acls": {"10": [{"action": "deny"}]}})).is_equal([p + ".source: required"])
	assert_array(_errors({"acls": {"10": [{"action": "block", "source": "any"}]}})).is_equal(
		[p + '.action: must be "permit" or "deny"']
	)
	assert_array(_errors({"acls": {"10": [{"action": "deny", "source": "10.0.0"}]}})).is_equal(
		[p + '.source: must be "any" or an IPv4 address such as 192.168.10.1']
	)
	assert_array(_errors({"acls": {"10": [{"action": "deny", "source": "any", "wildcard": "0.0.0.255"}]}})).is_equal(
		[p + '.wildcard: not used with "any"']
	)
	assert_array(_errors({"acls": {"10": [{"action": "deny", "source": "10.0.0.0", "wildcard": "x"}]}})).is_equal(
		[p + ".wildcard: must be a wildcard mask such as 0.0.0.255"]
	)
	assert_array(_errors({"acls": {"10": [{"action": "deny", "source": "any", "log": true}]}})).is_equal(
		[p + ".log: unknown key"]
	)


func test_an_access_group_names_a_list_the_router_has() -> void:
	assert_array(_errors({"interfaces": {"Gi0/0": {"acl_in": 10}}})).is_equal(
		['devices[0].config.interfaces["Gi0/0"].acl_in: access list 10 is not in "acls"']
	)
	assert_array(_errors({"acls": {"10": _deny_host_then_permit_any()}, "interfaces": {"Gi0/0": {"acl_out": 100}}})).is_equal(
		['devices[0].config.interfaces["Gi0/0"].acl_out: must be a standard access list number from 1 to 99']
	)


func test_only_routers_have_acls() -> void:
	var d: Dictionary = _data()
	d["devices"][1]["config"]["acls"] = {"10": _deny_host_then_permit_any()}
	d["devices"][1]["config"]["interfaces"]["Fa0/2"] = {"acl_in": 10}
	assert_array(ScenarioValidator.validate(d, FILE_ID)).is_equal([
		"devices[1].config.acls: only routers have acls",
		'devices[1].config.interfaces["Fa0/2"].acl_in: not valid on a switch interface',
	])


func test_the_loader_builds_the_lists_and_access_groups() -> void:
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(_with_r1({
		"acls": {
			"10": _deny_host_then_permit_any(),
			"20": [{"action": "permit", "source": "192.168.10.77", "wildcard": "0.0.0.255"}],
		},
		"interfaces": {"Gi0/0": {"acl_in": 10, "acl_out": 20}},
	}), FILE_ID).errors).is_empty()
	var view: DeviceView = sim.device_view("R1")
	assert_int(view.interface("Gi0/0")["acl_in"]).is_equal(10)
	assert_int(view.interface("Gi0/0")["acl_out"]).is_equal(20)
	assert_int(view.interface("Gi0/1")["acl_in"]).is_equal(0)
	# Shown exactly as lists typed at the CLI would be (the address loses its
	# wildcard bits, as on IOS).
	var session: CliSession = sim.open_session("R1")
	session.submit("enable")
	assert_str(session.submit("show access-lists").output).is_equal(
		"Standard IP access list 10\n    10 deny   192.168.10.10\n    20 permit any\n"
		+ "Standard IP access list 20\n    10 permit 192.168.10.0, wildcard bits 0.0.0.255"
	)


func test_a_loaded_list_filters_traffic() -> void:
	var d: Dictionary = _with_r1({
		"acls": {"10": _deny_host_then_permit_any()},
		"interfaces": {
			"Gi0/0": {"admin_up": true},
			"Gi0/0.10": {"dot1q_vlan": 10, "ip": "192.168.10.1", "mask": "255.255.255.0", "acl_in": 10},
		},
	})
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(d, FILE_ID).errors).is_empty()
	var session: CliSession = sim.open_session("S1")
	for line: String in ["enable", "configure terminal", "interface gi0/1", "switchport mode trunk", "end"]:
		session.submit(line)
	var r: PingResult = sim.ping("PC-A", "192.168.10.1")
	assert_str(PingResult.reason_name(r.fail_reason)).is_equal("ACL_DENIED")
	assert_str(r.fail_at).is_equal("R1")


func test_a_config_objective_reads_an_access_group() -> void:
	var d: Dictionary = _with_r1({"acls": {"10": _deny_host_then_permit_any()}, "interfaces": {"Gi0/0": {"acl_in": 10}}})
	d["objectives"].append({
		"id": "group_in", "type": "config", "description": "Gi0/0 filters inbound with list 10",
		"device": "R1", "path": ["interfaces", "Gi0/0", "acl_in"], "equals": 10,
	})
	d["objectives"].append({
		"id": "no_out", "type": "config", "description": "Gi0/0 has no outbound list",
		"device": "R1", "path": ["interfaces", "Gi0/0", "acl_out"], "equals": null,
	})
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(d, FILE_ID).errors).is_empty()
	var states: Array[ObjectiveState] = sim.objective_states()
	assert_bool(states[-2].passed).is_true()
	assert_bool(states[-1].passed).is_true()
	var session: CliSession = sim.open_session("R1")
	for line: String in ["enable", "configure terminal", "interface gi0/0", "no ip access-group 10 in", "end"]:
		session.submit(line)
	assert_bool(sim.objective_states()[-2].passed).is_false()
