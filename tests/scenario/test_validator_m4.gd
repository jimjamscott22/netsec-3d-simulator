class_name TestValidatorM4
extends GdUnitTestSuite
## Validation of the `ssh` objective (task 4.4) on the known-good M1 fixture.

const FIXTURE: String = "res://tests/scenario/fixtures/valid_m1.json"
const FILE_ID: String = "m1_vlan_ping"


func _errors(changes: Dictionary, drop: Array = []) -> Array[String]:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	var obj: Dictionary = {"id": "ssh_r1", "type": "ssh", "description": "SSH to R1", "from": "PC-A", "to_ip": "192.168.10.1", "user": "admin"}
	obj.merge(changes, true)
	for key: String in drop:
		obj.erase(key)
	d["objectives"] = [obj]
	return ScenarioValidator.validate(d, FILE_ID)


func test_a_good_ssh_objective_is_valid() -> void:
	assert_array(_errors({})).is_empty()
	assert_array(_errors({"from": "R1", "order": 1})).is_empty()
	assert_array(_errors({"to_device": "R1"})).is_empty()
	assert_array(_errors({"to_device": "S1"})).is_empty()


func test_required_params() -> void:
	for key: String in ["from", "to_ip", "user"]:
		assert_array(_errors({}, [key])).override_failure_message(key).is_equal(["objectives[0].%s: required" % key])


func test_bad_params() -> void:
	assert_array(_errors({"from": "PC-Z"})).is_equal(['objectives[0].from: unknown device "PC-Z"'])
	assert_array(_errors({"from": "S1"})).is_equal(["objectives[0].from: a switch has no address to connect from"])
	assert_array(_errors({"to_ip": "10.0.0"})).is_equal(["objectives[0].to_ip: must be an IPv4 address such as 192.168.10.1"])
	assert_array(_errors({"user": "two words"})).is_equal(["objectives[0].user: must be a single word with no spaces"])
	assert_array(_errors({"user": 5})).is_equal(["objectives[0].user: must be a single word with no spaces"])
	assert_array(_errors({"password": "x"})).is_equal(["objectives[0].password: unknown key"])
	assert_array(_errors({"to_device": "R9"})).is_equal(['objectives[0].to_device: unknown device "R9"'])
	assert_array(_errors({"to_device": "PC-B"})).is_equal(["objectives[0].to_device: must be a router or switch: only they run SSH"])
