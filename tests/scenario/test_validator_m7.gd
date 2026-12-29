class_name TestValidatorM7
extends GdUnitTestSuite
## Validation of M7's scenario keys and the `arp_entry` objective (task 7.3).
## Device order in the fixture: R1, S1, SW2, IMPLANT, PRINT, PC-A.

const FIXTURE: String = "res://tests/scenario/fixtures/valid_m7.json"
const R1: int = 0
const S1: int = 1
const IMPLANT: int = 3


func _errors(path: Array, value: Variant) -> Array[String]:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	var at: Variant = data
	for i in path.size() - 1:
		at = at[path[i]]
	at[path[-1]] = value
	return NetworkSim.new().load_scenario(data, "m7_arp_spoof").errors


func _is(path: Array, value: Variant, expected: Array) -> void:
	var got: Array[String] = _errors(path, value)
	assert_array(got).override_failure_message(str(value) + " -> " + str(got)).is_equal(expected)


func test_the_fixture_is_valid() -> void:
	_is(["title"], "Again", [])


func test_snooping_needs_vlans_and_trusted_ports_that_fit() -> void:
	var at: Array = ["devices", S1, "config", "dhcp_snooping"]
	var p: String = "devices[1].config.dhcp_snooping"
	_is(at, "on", [p + ": must be an object"])
	_is(at, {"vlans": [10]}, [p + ".trusted_ports: required"])
	_is(at, {"vlans": [0], "trusted_ports": []}, [p + ".vlans[0]: must be a VLAN id from 1 to 4094"])
	_is(at, {"vlans": [10], "trusted_ports": ["Gi0/9"]}, [p + ".trusted_ports[0]: unknown interface \"GigabitEthernet0/9\" for model switch_24"])
	_is(at, {"vlans": [], "trusted_ports": [], "x": 1}, [p + ".x: unknown key"])


func test_arp_spoof_names_other_devices_with_addresses() -> void:
	var at: Array = ["devices", IMPLANT, "config", "arp_spoof"]
	var p: String = "devices[3].config.arp_spoof"
	_is(at, "R1", [p + ": must be an array"])
	_is(at, ["NOPE"], [p + '[0]: unknown device "NOPE"'])
	_is(at, ["S1"], [p + "[0]: must be a host, server or router"])
	_is(at, ["IMPLANT"], [p + "[0]: must be another device"])


func test_a_router_cannot_spoof() -> void:
	_is(["devices", R1, "config", "arp_spoof"], [], ["devices[0].config.arp_spoof: unknown key"])


func test_arp_entry_needs_two_different_devices_with_addresses() -> void:
	_is(["objectives", 0, "from"], "S1", ["objectives[0].from: must be a host, server or router"])
	_is(["objectives", 0, "to"], "NOPE", ['objectives[0].to: unknown device "NOPE"'])
	_is(["objectives", 0, "to"], "PC-A", ["objectives[0].to: must be another device"])


func test_arp_inspection_paths() -> void:
	_is(["objectives", 3, "path"], ["arp_inspection", "acls"], ["objectives[3].path: arp_inspection needs one of vlans, trusted_ports"])
	_is(["objectives", 4, "equals"], 10, ["objectives[4].equals: must be an array"])
