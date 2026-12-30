class_name TestValidatorM5
extends GdUnitTestSuite
## Validation of the `no_ping` objective (task 5.3) on the known-good M1
## fixture: a required `expect_reason`, and a `ping` objective it is paired with.

const FIXTURE: String = "res://tests/scenario/fixtures/valid_m1.json"
const FILE_ID: String = "m1_vlan_ping"
const REASONS: String = "NO_IP, NO_LINK, ADMIN_DOWN, VLAN_MISMATCH, WRONG_SUBNET, NO_GATEWAY, NO_ROUTE, HOST_UNREACHABLE, ACL_DENIED, ARP_BLOCKED"
const PAIRING: String = 'a no_ping needs a ping objective with the same "from" or "to_ip" that must keep working'


## The fixture's `ping_ab` (PC-A to 192.168.20.10) plus one `no_ping` at index 1.
func _errors(changes: Dictionary, drop: Array = [], keep_ping: bool = true) -> Array[String]:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	var ping: Dictionary = d["objectives"][0]
	var obj: Dictionary = {
		"id": "block_r1", "type": "no_ping", "description": "PC-A can't reach R1's VLAN 20 address",
		"from": "PC-A", "to_ip": "192.168.20.1", "expect_reason": "ACL_DENIED",
	}
	obj.merge(changes, true)
	for key: String in drop:
		obj.erase(key)
	d["objectives"] = [ping, obj] if keep_ping else [obj]
	return ScenarioValidator.validate(d, FILE_ID)


func test_a_good_no_ping_objective_is_valid() -> void:
	assert_array(_errors({})).is_empty()
	assert_array(_errors({"expect_reason": "NO_ROUTE", "order": 2})).is_empty()


func test_required_params() -> void:
	for key: String in ["from", "to_ip", "expect_reason"]:
		assert_array(_errors({}, [key])).override_failure_message(key).is_equal(["objectives[1].%s: required" % key])


func test_bad_params() -> void:
	# These share ping_ab's target, so only the bad source is reported.
	assert_array(_errors({"from": "PC-Z", "to_ip": "192.168.20.10"})).is_equal(['objectives[1].from: unknown device "PC-Z"'])
	assert_array(_errors({"from": "S1", "to_ip": "192.168.20.10"})).is_equal(["objectives[1].from: a switch has no address to ping from"])
	assert_array(_errors({"to_ip": "10.0.0"})).is_equal(["objectives[1].to_ip: must be an IPv4 address such as 192.168.10.1"])
	assert_array(_errors({"via": "R1"})).is_equal(["objectives[1].via: unknown key"])


func test_expect_reason_must_name_a_ping_failure() -> void:
	for bad: Variant in ["NONE", "acl_denied", "BLOCKED", "NO_RSA_KEY", 9]:
		assert_array(_errors({"expect_reason": bad})).override_failure_message(str(bad)).is_equal(
			["objectives[1].expect_reason: must be one of " + REASONS]
		)


func test_a_no_ping_needs_a_ping_objective() -> void:
	assert_array(_errors({}, [], false)).is_equal(["objectives[0]: " + PAIRING])


func test_the_paired_ping_shares_the_source_or_the_target() -> void:
	# Same target as ping_ab, another source: paired.
	assert_array(_errors({"from": "PC-B", "to_ip": "192.168.20.10"})).is_empty()
	# Neither the source nor the target of ping_ab: not paired.
	assert_array(_errors({"from": "PC-B", "to_ip": "192.168.10.1"})).is_equal(["objectives[1]: " + PAIRING])


func test_at_names_a_device() -> void:
	assert_array(_errors({"at": "R1"})).is_empty()
	assert_array(_errors({"at": "R9"})).is_equal(['objectives[1].at: unknown device "R9"'])
	assert_array(_errors({"at": 1})).is_equal(["objectives[1].at: must be a device id"])
