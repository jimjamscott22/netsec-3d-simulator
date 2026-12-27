class_name TestScenarioDhcp
extends GdUnitTestSuite
## A router's `dhcp_pool` and a host's `dhcp` in a scenario (task 6.1):
## validated, loaded, and the DHCP hosts' first leases.

const FIXTURE: String = "res://tests/scenario/fixtures/valid_m1.json"
const FILE_ID: String = "m1_vlan_ping"
const POOL: String = "devices[0].config.dhcp_pool"


## The fixture with R1 serving PC-A's VLAN 10 from Gi0/0, both up and access.
func _data(pool_changes: Dictionary = {}, drop: Array = []) -> Dictionary:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	var pool: Dictionary = {
		"name": "STAFF", "network": "192.168.10.0", "mask": "255.255.255.0", "default_router": "192.168.10.1",
		"excluded": [{"from": "192.168.10.1", "to": "192.168.10.20"}],
	}
	pool.merge(pool_changes, true)
	for key: String in drop:
		pool.erase(key)
	d["devices"][0]["config"] = {
		"dhcp_pool": pool,
		"interfaces": {"Gi0/0": {"admin_up": true, "ip": "192.168.10.1", "mask": "255.255.255.0"}},
	}
	d["devices"][1]["config"]["interfaces"]["Gi0/1"] = {"mode": "access", "access_vlan": 10}
	d["devices"][2]["config"] = {"dhcp": true, "locked": true}
	return d


func _errors(pool_changes: Dictionary = {}, drop: Array = []) -> Array[String]:
	return ScenarioValidator.validate(_data(pool_changes, drop), FILE_ID)


func _host_errors(cfg: Dictionary) -> Array[String]:
	var d: Dictionary = _data()
	d["devices"][2]["config"] = cfg
	return ScenarioValidator.validate(d, FILE_ID)


func _loaded() -> NetworkSim:
	var sim := NetworkSim.new()
	assert_array(sim.load_scenario(_data(), FILE_ID).errors).is_empty()
	return sim


# --- validation ------------------------------------------------------------------


func test_a_good_pool_is_valid() -> void:
	assert_array(_errors()).is_empty()
	assert_array(_errors({"answers_first": true}, ["excluded"])).is_empty()


func test_required_and_unknown_keys() -> void:
	for key: String in ["name", "network", "mask", "default_router"]:
		assert_array(_errors({}, [key])).is_equal(["%s.%s: required" % [POOL, key]])
	assert_array(_errors({"lease": 1})).is_equal([POOL + ".lease: unknown key"])


func test_bad_values() -> void:
	assert_array(_errors({"name": "TWO WORDS"})).is_equal([POOL + ".name: must be a single word with no spaces"])
	assert_array(_errors({"answers_first": 1})).is_equal([POOL + ".answers_first: must be true or false"])
	assert_array(_errors({"mask": "255.0.255.0"})).is_equal([POOL + ".mask: must be a subnet mask such as 255.255.255.0"])
	assert_array(_errors({"network": "192.168.10.5"})).is_equal(
		[POOL + ".network: 192.168.10.5 is not a network address for mask 255.255.255.0"]
	)
	assert_array(_errors({"default_router": "10.0.0.1"})).is_equal([POOL + ".default_router: must be inside the pool's network"])


func test_a_pool_needs_room_for_hosts() -> void:
	assert_array(_errors({"mask": "255.255.255.254"}, ["excluded"])).contains([POOL + ".mask: leaves no addresses for hosts"])


func test_bad_exclusions() -> void:
	assert_array(_errors({"excluded": {}})).is_equal([POOL + ".excluded: must be an array"])
	assert_array(_errors({"excluded": [{"from": "192.168.10.1"}]})).is_equal([POOL + ".excluded[0].to: required"])
	assert_array(_errors({"excluded": [{"from": "x", "to": "192.168.10.9"}]})).is_equal(
		[POOL + ".excluded[0].from: must be an IPv4 address such as 192.168.10.1"]
	)
	assert_array(_errors({"excluded": [{"from": "192.168.10.9", "to": "192.168.10.1"}]})).is_equal(
		[POOL + ".excluded[0]: from must not be after to"]
	)
	assert_array(_errors({"excluded": [{"from": "192.168.10.9", "to": "192.168.11.1"}]})).is_equal(
		[POOL + ".excluded[0].to: must be inside the pool's network"]
	)


func test_an_interface_must_serve_the_pool() -> void:
	var expected: String = POOL + ": no interface of this router has an address in 192.168.10.0 255.255.255.0"
	var d: Dictionary = _data()
	d["devices"][0]["config"]["interfaces"]["Gi0/0"]["mask"] = "255.255.0.0"
	assert_array(ScenarioValidator.validate(d, FILE_ID)).is_equal([expected])
	d["devices"][0]["config"].erase("interfaces")
	assert_array(ScenarioValidator.validate(d, FILE_ID)).is_equal([expected])


func test_only_routers_have_a_pool() -> void:
	var d: Dictionary = _data()
	d["devices"][1]["config"]["dhcp_pool"] = {}
	assert_array(ScenarioValidator.validate(d, FILE_ID)).is_equal(["devices[1].config.dhcp_pool: only routers have dhcp_pool"])


func test_a_dhcp_host_has_no_typed_address() -> void:
	assert_array(_host_errors({"dhcp": "yes"})).is_equal(["devices[2].config.dhcp: must be true or false"])
	assert_array(_host_errors({"dhcp": true, "gateway": "192.168.10.1"})).is_equal(
		["devices[2].config.gateway: a dhcp host gets this from its lease"]
	)
	assert_array(_host_errors({"dhcp": false, "ip": "192.168.10.10", "mask": "255.255.255.0"})).is_empty()


# --- loading ---------------------------------------------------------------------


func test_loading_gives_a_dhcp_host_its_first_lease_silently() -> void:
	var sim := NetworkSim.new()
	var fired: Array[String] = []
	sim.events.config_changed.connect(func(id: String) -> void: fired.append(id))
	assert_bool(sim.load_scenario(_data(), FILE_ID).ok).is_true()
	var pc: Host = sim.get_device("PC-A")
	assert_str(pc.nic().ip).is_equal("192.168.10.21")
	assert_str(pc.gateway).is_equal("192.168.10.1")
	assert_str(pc.lease.server_id).is_equal("R1")
	assert_bool(pc.locked).is_true()
	assert_bool((sim.get_device("PC-B") as Host).dhcp).is_false()
	assert_array(fired).is_empty()


func test_loading_twice_gives_the_same_lease() -> void:
	var sim: NetworkSim = _loaded()
	sim.dhcp_release("PC-A")
	assert_bool(sim.load_scenario(_data(), FILE_ID).ok).is_true()
	assert_str((sim.get_device("PC-A") as Host).nic().ip).is_equal("192.168.10.21")
	assert_dict((sim.get_device("R1") as Router).dhcp_pool.bindings).is_equal({"PC-A": "192.168.10.21"})


func test_a_host_no_server_answers_starts_without_an_address() -> void:
	var d: Dictionary = _data()
	d["devices"][0]["config"]["interfaces"]["Gi0/0"]["admin_up"] = false
	var sim := NetworkSim.new()
	assert_bool(sim.load_scenario(d, FILE_ID).ok).is_true()
	assert_str((sim.get_device("PC-A") as Host).nic().ip).is_empty()
	assert_object((sim.get_device("PC-A") as Host).lease).is_null()
