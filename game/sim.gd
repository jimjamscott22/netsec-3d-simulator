extends Node
## The `Sim` autoload (SPEC §3.2): owns the one `NetworkSim`, is the only code
## that reads `res://scenarios/*.json`, re-emits the core's signals, and is the
## only path from `world/` and `ui/` into the core.
##
## No `class_name`: the global name `Sim` comes from the autoload entry in
## `project.godot`, and a class of the same name would clash with it. Tests
## instantiate it through `preload("res://game/sim.gd")`.
##
## What it exposes is deliberately narrow. Reads come back as read-only views
## (`scenario_view`, `device_view`, `objective_states`, `report_view`,
## `debrief_view`) or as log lines, never as `NetworkSim`
## internals. Device configuration changes only through a `CliSession` from
## `open_session`, so the `set_*` methods are not forwarded.

const SCENARIO_DIR: String = "res://scenarios"

## A scenario finished loading and `scenario_view()` / `device_view()` are ready.
## Loading itself emits no core signals (the world builds from the views once),
## so this is the cue to do that.
signal scenario_loaded(scenario_id: String)

# The core's signals, re-emitted unchanged. See SimEvents.
signal link_changed(a_port: String, b_port: String, connected: bool)
signal interface_state_changed(port: String, oper_up: bool)
signal config_changed(device_id: String)
signal patch_applied(device_id: String, vuln_id: String)
signal http_requested(src_id: String, vuln_id: String, outcome: int)
signal report_submitted(field: String, correct: bool)
signal objective_updated(objective_id: String, passed: bool)
signal mission_completed(scenario_id: String)
signal mission_failed(scenario_id: String, objective_id: String)

## Where scenario files are read from. Tests point it at a temp folder to feed
## in broken files; nothing else should change it.
var scenario_dir: String = SCENARIO_DIR

var _net: NetworkSim = NetworkSim.new()
var _catalog_problems: Array[String] = []


func _init() -> void:
	# One NetworkSim for the life of the autoload. A later load replaces its
	# state in place, so these connections never need redoing.
	var events: SimEvents = _net.events
	events.link_changed.connect(link_changed.emit)
	events.interface_state_changed.connect(interface_state_changed.emit)
	events.config_changed.connect(config_changed.emit)
	events.patch_applied.connect(patch_applied.emit)
	events.http_requested.connect(http_requested.emit)
	events.report_submitted.connect(report_submitted.emit)
	events.objective_updated.connect(objective_updated.emit)
	events.mission_completed.connect(mission_completed.emit)
	events.mission_failed.connect(mission_failed.emit)


## Loads `res://scenarios/<scenario_id>.json`, replacing all sim state. A missing
## file, bad JSON or an invalid scenario returns every problem and leaves the
## current state untouched. Emits `scenario_loaded` on success only.
func load_scenario_id(scenario_id: String) -> LoadResult:
	if not _is_valid_id(scenario_id):
		return LoadResult.failure(["scenario id '%s': must be snake_case (a-z, 0-9, _)" % scenario_id])
	var path: String = "%s/%s.json" % [scenario_dir, scenario_id]
	if not FileAccess.file_exists(path):
		return LoadResult.failure(["%s: no such scenario file" % path])
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return LoadResult.failure(["%s: line %d: %s" % [path, json.get_error_line(), json.get_error_message()]])
	if not json.data is Dictionary:
		return LoadResult.failure(["%s: the top level must be a JSON object" % path])
	var result: LoadResult = _net.load_scenario(json.data, scenario_id)
	if result.ok:
		scenario_loaded.emit(scenario_id)
	return result


## The missions mission select lists: every valid scenario file in the scenario
## folder, sorted by `sequence`. A file that is not valid, and every file that
## shares a `sequence` with another, is left out and logged (see
## `catalog_problems`). Reads files; changes no sim state.
func scenario_catalog() -> Array[ScenarioSummary]:
	var summaries: Array[ScenarioSummary] = []
	for file_name: String in DirAccess.get_files_at(scenario_dir):
		if file_name.get_extension() != "json":
			continue
		summaries.append(_summarize_file(file_name.get_basename()))
	var catalog: ScenarioCatalog = ScenarioCatalog.build(summaries)
	_catalog_problems = catalog.problems
	for problem: String in _catalog_problems:
		push_warning("Scenario catalog: %s" % problem)
	return catalog.missions


## True when mission `index` of `missions` (from `scenario_catalog()`) is locked,
## given the ids of the missions already `completed`: every mission but the first
## waits for the one before it. Mission select asks here, so it never touches the
## core's catalog rules itself.
func is_mission_locked(missions: Array[ScenarioSummary], index: int, completed: Array[String]) -> bool:
	return ScenarioCatalog.is_locked(missions, index, completed)


## Why files were left out of the last `scenario_catalog()`, one line each.
func catalog_problems() -> Array[String]:
	return _catalog_problems.duplicate()


## Static scenario data, or null until a scenario has loaded.
func scenario_view() -> ScenarioView:
	return _net.scenario_view()


## A read-only snapshot of one device, or null if there is no such device.
func device_view(id: String) -> DeviceView:
	return _net.device_view(id)


func objective_states() -> Array[ObjectiveState]:
	return _net.objective_states()


## The end-of-mission record (completed or failed), or null until the mission
## has ended.
func debrief_view() -> DebriefView:
	return _net.debrief_view()


## Live incident-report progress (attempts left, last value, solved), with no
## answers. Has no fields when the scenario has no report.
func report_view() -> ReportView:
	return _net.report_view()


## Files `value` as the answer for report field `field`; see
## `NetworkSim.submit_report`.
func submit_report(field: String, value: String) -> ReportResult:
	return _net.submit_report(field, value)


## The lines of one log file that pass `filter` (null keeps every line), in file
## order. The log viewer reads through this.
func query_logs(source_id: String, file: String, filter: LogFilter) -> Array[LogLine]:
	return _net.query_logs(source_id, file, filter)


## A server source file's whole current text, or null if there is no such file.
## The code editor reads through this.
func read_file(device_id: String, path: String) -> Variant:
	return _net.read_file(device_id, path)


## The patch regions in one source file (vuln id, current line range, hint).
func patch_views(device_id: String, path: String) -> Array[PatchView]:
	return _net.patch_views(device_id, path)


## Saves a vuln's patch region; see `NetworkSim.write_patch`.
func write_patch(device_id: String, vuln_id: String, text: String) -> bool:
	return _net.write_patch(device_id, vuln_id, text)


## Whether the vuln's region now holds an accepted fix. Only the yes/no, never
## the accepted patterns: the code editor shows the hint when it is no.
func vuln_patched(device_id: String, vuln_id: String) -> bool:
	return _net.vuln_patched(device_id, vuln_id)


func spare_cables() -> int:
	return _net.spare_cables()


func connect_link(a: String, b: String) -> LinkResult:
	return _net.connect_link(a, b)


func disconnect_link(port: String) -> LinkResult:
	return _net.disconnect_link(port)


func ping(src_id: String, dst_ip: String) -> PingResult:
	return _net.ping(src_id, dst_ip)


## A terminal session on a device, or null if there is no such device.
func open_session(device_id: String) -> CliSession:
	return _net.open_session(device_id)


func _summarize_file(scenario_id: String) -> ScenarioSummary:
	var path: String = "%s/%s.json" % [scenario_dir, scenario_id]
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		var message: String = "line %d: %s" % [json.get_error_line(), json.get_error_message()]
		return ScenarioSummary.invalid(scenario_id, [message])
	if not json.data is Dictionary:
		return ScenarioSummary.invalid(scenario_id, ["the top level must be a JSON object"])
	return NetworkSim.summarize_scenario(json.data, scenario_id)


## Only a bare file stem: nothing that could walk out of the scenarios folder.
static func _is_valid_id(scenario_id: String) -> bool:
	if scenario_id.is_empty():
		return false
	for i in scenario_id.length():
		var c: String = scenario_id[i]
		if not ((c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_"):
			return false
	return true
