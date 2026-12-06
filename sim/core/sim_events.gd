class_name SimEvents
extends RefCounted
## Past-tense signals. Only NetworkSim emits them.

@warning_ignore("unused_signal")
signal link_changed(a_port: String, b_port: String, connected: bool)
@warning_ignore("unused_signal")
signal interface_state_changed(port: String, oper_up: bool)
@warning_ignore("unused_signal")
signal config_changed(device_id: String)
@warning_ignore("unused_signal")
signal patch_applied(device_id: String, vuln_id: String)
## `outcome` is an HttpResult.Outcome; `vuln_id` is "" for a request that
## carried no exploit payload.
@warning_ignore("unused_signal")
signal http_requested(src_id: String, vuln_id: String, outcome: int)
@warning_ignore("unused_signal")
signal report_submitted(field: String, correct: bool)
@warning_ignore("unused_signal")
signal objective_updated(objective_id: String, passed: bool)
@warning_ignore("unused_signal")
signal mission_completed(scenario_id: String)
@warning_ignore("unused_signal")
signal mission_failed(scenario_id: String, objective_id: String)
