class_name TestValidatorBonus
extends GdUnitTestSuite
## Validation of the optional `bonus` flag on objectives (the M2 "block the
## attacker" bonus, SPEC §10), on the known-good M1 fixture.

const FIXTURE: String = "res://tests/scenario/fixtures/valid_m1.json"
const FILE_ID: String = "m1_vlan_ping"
const PAIRING: String = 'a no_ping needs a ping objective with the same "from" or "to_ip" that must keep working'


func _data() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))


## The fixture's objectives with `changes` merged into objective `index`.
func _errors(index: int, changes: Dictionary) -> Array[String]:
	var d: Dictionary = _data()
	(d["objectives"][index] as Dictionary).merge(changes, true)
	return ScenarioValidator.validate(d, FILE_ID)


func _no_ping(changes: Dictionary = {}) -> Dictionary:
	var obj: Dictionary = {
		"id": "block_gw20", "type": "no_ping", "description": "PC-A can't reach R1's VLAN 20 address",
		"from": "PC-A", "to_ip": "192.168.20.1", "expect_reason": "ACL_DENIED",
	}
	obj.merge(changes, true)
	return obj


func test_bonus_is_true_or_false() -> void:
	assert_array(_errors(0, {"bonus": true})).is_empty()
	assert_array(_errors(0, {"bonus": false})).is_empty()
	for bad: Variant in ["yes", 1, null]:
		assert_array(_errors(0, {"bonus": bad})).override_failure_message(str(bad)).is_equal(
			["objectives[0].bonus: must be true or false"]
		)


func test_a_bonus_objective_may_have_an_order() -> void:
	assert_array(_errors(0, {"bonus": true, "order": 2})).is_empty()


func test_at_least_one_objective_is_not_a_bonus() -> void:
	var d: Dictionary = _data()
	for obj: Dictionary in d["objectives"]:
		obj["bonus"] = true
	assert_array(ScenarioValidator.validate(d, FILE_ID)).is_equal(
		["objectives: needs at least one objective that is not a bonus"]
	)


func test_a_bonus_no_ping_may_pair_with_a_bonus_ping() -> void:
	var d: Dictionary = _data()
	(d["objectives"][0] as Dictionary)["bonus"] = true
	d["objectives"].append(_no_ping({"to_ip": d["objectives"][0]["to_ip"], "from": "PC-B", "bonus": true}))
	assert_array(ScenarioValidator.validate(d, FILE_ID)).is_empty()


func test_a_required_no_ping_needs_a_required_ping() -> void:
	var d: Dictionary = _data()
	(d["objectives"][0] as Dictionary)["bonus"] = true
	d["objectives"].append(_no_ping({"to_ip": d["objectives"][0]["to_ip"], "from": "PC-B"}))
	var index: int = d["objectives"].size() - 1
	assert_array(ScenarioValidator.validate(d, FILE_ID)).is_equal(
		["objectives[%d]: %s; only a bonus ping matches, and the mission can end without it" % [index, PAIRING]]
	)


func test_a_bonus_no_ping_still_needs_some_ping() -> void:
	var d: Dictionary = _data()
	d["objectives"].append(_no_ping({"from": "PC-B", "bonus": true}))
	var index: int = d["objectives"].size() - 1
	assert_array(ScenarioValidator.validate(d, FILE_ID)).is_equal(["objectives[%d]: %s" % [index, PAIRING]])
