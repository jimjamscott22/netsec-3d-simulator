class_name NetworkSim
extends RefCounted
## The only entry point for state changes. Owns the device registry, the
## cables and the spare-cable count, and emits SimEvents signals.

var events: SimEvents = SimEvents.new()

var _devices: Dictionary[String, Device] = {}
var _spare_cables: int
var _reserved: Dictionary[String, bool] = {}
var _locked: Dictionary[String, bool] = {}
var _scenario_view: ScenarioView
var _evaluator: ObjectiveEvaluator
var _mission_completed: bool = false
var _mission_failed: bool = false
var _debrief_text: String = ""
var _debrief: DebriefView
## source device id -> file path -> LogFile.
var _logs: Dictionary = {}
## The player's incident report; null when the scenario has none.
var _report: ReportState
## Every curl request so far, oldest first (SPEC §7.6).
var _http_log: Array[HttpLogEntry] = []


func _init(spare_cables: int = 0) -> void:
	_spare_cables = spare_cables


## Validates `data` and, only if it is clean, replaces the whole state with the
## scenario's devices, start cables, reserved ports and spare cables. A bad file
## returns every error and changes nothing. Loading emits no signals: the world
## reads `scenario_view()` and `device_view()` once afterwards. `file_id`, when
## given, must equal the scenario's `id`.
func load_scenario(data: Dictionary, file_id: String = "") -> LoadResult:
	var errors: Array[String] = ScenarioValidator.validate(data, file_id)
	if not errors.is_empty():
		return LoadResult.failure(errors)
	_devices.clear()
	_reserved.clear()
	_locked.clear()
	_logs.clear()
	_http_log.clear()
	for d: Device in ScenarioLoader.build_devices(data):
		add_device(d)
	for f: LogFile in ScenarioLoader.log_files(data):
		add_log_file(f)
	for port: String in ScenarioLoader.reserved_ports(data):
		reserve_port(port)
	# The validator already guarantees every start link joins two free, real ports.
	for link: Dictionary in ScenarioLoader.start_links(data):
		add_fixed_link(link["a"], link["b"], link["locked"])
	# DHCP hosts booted before the player came in: whoever answers, configured them.
	for id: String in device_ids():
		var host: Host = _devices[id] as Host
		if host != null and host.dhcp:
			_take_offer(host)
	_spare_cables = ScenarioLoader.spare_cables(data)
	_report = ScenarioLoader.build_report(data)
	_scenario_view = ScenarioLoader.build_view(data)
	_evaluator = ObjectiveEvaluator.new(data)
	_mission_completed = false
	_mission_failed = false
	_debrief_text = data.get("debrief", "")
	_debrief = null
	# Record where every objective starts, silently: loading signals nothing.
	_evaluator.changes(_evaluator.evaluate(self))
	return LoadResult.success()


## What mission select needs to know about one scenario file: its id, title,
## sequence and whether it has a bonus, or the validation errors when the file is not valid. Checks the
## whole file exactly as `load_scenario` does, but changes nothing. `file_id`, when
## given, must equal the scenario's `id`.
static func summarize_scenario(data: Dictionary, file_id: String = "") -> ScenarioSummary:
	var errors: Array[String] = ScenarioValidator.validate(data, file_id)
	if not errors.is_empty():
		return ScenarioSummary.invalid(file_id, errors)
	var has_bonus: bool = data["objectives"].any(
		func(o: Dictionary) -> bool: return o.get("bonus", false)
	)
	return ScenarioSummary.valid(
		file_id, data["id"], data["title"], ScenarioFields.to_int(data["sequence"]), has_bonus
	)


## Static scenario data, or null until a scenario has loaded.
func scenario_view() -> ScenarioView:
	return _scenario_view


## Every objective's live status, in file order; empty until a scenario has
## loaded. Fresh copies on every call.
func objective_states() -> Array[ObjectiveState]:
	if _evaluator == null:
		return []
	return _evaluator.evaluate(self)


## The end-of-mission record, or null until the mission has ended. Taken once,
## as `mission_completed` or `mission_failed` fires; later changes don't alter it.
func debrief_view() -> DebriefView:
	return _debrief


## Re-checks every objective after a state change. Emits `objective_updated` for
## each one whose result changed, then `mission_completed` the first time every
## objective but the bonus ones passes, or `mission_failed` the first time one
## (not a bonus) can no longer pass. The
## mission ends either way and neither fires again until the next load. Called by the mutating methods below rather than by connecting to
## our own signals, which would make a reference cycle with `events`.
func _reevaluate() -> void:
	if _evaluator == null:
		return
	var states: Array[ObjectiveState] = _evaluator.evaluate(self)
	for s in _evaluator.changes(states):
		events.objective_updated.emit(s.id, s.passed)
	if _mission_completed or _mission_failed:
		return
	if ObjectiveEvaluator.all_passed(states):
		_mission_completed = true
		_debrief = DebriefView.new(
			_scenario_view.scenario_id(), _scenario_view.title(), true, _debrief_text, states,
			_report_debrief(), _patch_debrief()
		)
		events.mission_completed.emit(_scenario_view.scenario_id())
		return
	# An objective that can no longer pass ends the mission, once, on the first
	# such objective in file order. A lost bonus only stays unticked.
	for s in states:
		if s.failed and not s.bonus:
			_mission_failed = true
			_debrief = DebriefView.new(
				_scenario_view.scenario_id(), _scenario_view.title(), false, _debrief_text, states,
				_report_debrief(), _patch_debrief()
			)
			events.mission_failed.emit(_scenario_view.scenario_id(), s.id)
			return


## The report's answers with the cited log lines looked up, for the debrief.
func _report_debrief() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if _report == null:
		return rows
	for row: Dictionary in _report.debrief_rows():
		var evidence: Array[Dictionary] = []
		for ref: Dictionary in row["evidence"]:
			var files: Dictionary = _logs.get(ref["source"], {})
			var file: LogFile = files.get(ref["file"])
			var line: LogLine = file.line(ref["line"]) if file != null else null
			evidence.append({
				"source": ref["source"],
				"file": ref["file"],
				"line": ref["line"],
				"text": line.full_text() if line != null else "",
			})
		row["evidence"] = evidence
		rows.append(row)
	return rows


## Each vuln's starting and saved region, for the debrief (DebriefView.patches).
func _patch_debrief() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for id: String in device_ids():
		var server: Server = _devices[id] as Server
		if server == null:
			continue
		for v: Vuln in server.vulns:
			var file: SourceFile = server.files.get(v.file)
			if file == null:
				continue
			var before: String = file.start_region_text()
			var after: String = file.region_text()
			rows.append({
				"device": id,
				"vuln": v.id,
				"kind": v.kind,
				"file": v.file,
				"explain": v.explain,
				"learn_more": v.learn_more.duplicate(true),
				"before": before,
				"after": after,
				"fixed": vuln_patched(id, v.id),
				"diff": LineDiff.lines(before, after),
			})
	return rows


## Every `config_changed` goes through here so objectives are re-checked after it.
func _emit_config_changed(device_id: String) -> void:
	events.config_changed.emit(device_id)
	_reevaluate()


## Registers a log file on its source device. False, and nothing changes, when
## that device does not exist or already has a log or source file at that path.
func add_log_file(f: LogFile) -> bool:
	if not _devices.has(f.source()) or source_paths(f.source()).has(f.file()):
		return false
	var files: Dictionary = _logs.get_or_add(f.source(), {})
	if files.has(f.file()):
		return false
	files[f.file()] = f
	return true


## The paths of the log files on `source_id`, in declaration order.
func log_paths(source_id: String) -> Array[String]:
	var out: Array[String] = []
	out.assign((_logs.get(source_id, {}) as Dictionary).keys())
	return out


## The lines of `file` on `source_id` that pass `filter`, in file order, in a
## fresh array. A null filter keeps every line. An unknown device or file gives
## an empty array.
func query_logs(source_id: String, file: String, filter: LogFilter) -> Array[LogLine]:
	var out: Array[LogLine] = []
	var files: Dictionary = _logs.get(source_id, {})
	var f: LogFile = files.get(file)
	if f == null:
		return out
	for line: LogLine in f.lines():
		if filter == null or filter.matches(line):
			out.append(line)
	return out


## Files `value` as the answer for report field `field`. A refusal (unknown field,
## already solved, out of attempts, a value that cannot be an answer, or a mission
## that has already ended) changes nothing. Otherwise a right answer solves the field and a wrong one costs an
## attempt; either way `report_submitted` fires and the objectives are re-checked.
func submit_report(field: String, value: String) -> ReportResult:
	if _report == null:
		return ReportResult.refused(ReportResult.Reason.UNKNOWN_FIELD)
	if _mission_completed or _mission_failed:
		return ReportResult.refused(ReportResult.Reason.MISSION_OVER)
	var result: ReportResult = _report.submit(field, value)
	if result.ok:
		events.report_submitted.emit(field, result.correct)
		_reevaluate()
	return result


## Live report progress, with no answers. Has no fields until a scenario with a
## report has loaded. Fresh copy on every call.
func report_view() -> ReportView:
	if _report == null:
		return ReportView.new()
	return _report.view()


## Puts a source file on server `device_id`. False, and nothing changes, when
## that device is not a server or already has a source or log file at `path`.
func add_source_file(device_id: String, path: String, text: String) -> bool:
	var server: Server = get_device(device_id) as Server
	if server == null or server.files.has(path) or log_paths(device_id).has(path):
		return false
	server.files[path] = SourceFile.new(path, text)
	return true


## Adds `vuln` to server `device_id` and marks its patch region in its file.
## False, and nothing changes, when the device is not a server, the server
## already has a vuln with that id, the file is missing, the file already has a
## region, or the range is not inside the file.
func add_vuln(device_id: String, vuln: Vuln) -> bool:
	var server: Server = get_device(device_id) as Server
	if server == null or vuln.id == "" or server.vuln(vuln.id) != null:
		return false
	var file: SourceFile = server.files.get(vuln.file)
	if file == null or not file.mark_region(vuln.id, vuln.first_line, vuln.last_line):
		return false
	server.vulns.append(vuln)
	return true


## The paths of the source files on `device_id`, in declaration order; empty for
## anything that is not a server.
func source_paths(device_id: String) -> Array[String]:
	var out: Array[String] = []
	var server: Server = get_device(device_id) as Server
	if server != null:
		out.assign(server.files.keys())
	return out


## A source file's whole current text, or null when the device or file does not
## exist.
func read_file(device_id: String, path: String) -> Variant:
	var file: SourceFile = _source_file(device_id, path)
	return file.text() if file != null else null


## The patch regions in one source file (at most one), as fresh read-only views;
## empty when the device or file does not exist or the file has no region.
func patch_views(device_id: String, path: String) -> Array[PatchView]:
	var out: Array[PatchView] = []
	var file: SourceFile = _source_file(device_id, path)
	if file == null or not file.has_region():
		return out
	var vuln: Vuln = (get_device(device_id) as Server).vuln(file.vuln_id())
	out.append(PatchView.new(vuln.id, file.region_first_line(), file.region_last_line(), vuln.hint))
	return out


## Saves `text` as the patch region of `vuln_id` on `device_id`. Only the region
## changes. Every save bumps the vuln's `patch_rev`, even one that leaves the
## text as it was, then `patch_applied` fires and the objectives are re-checked.
## False, and nothing changes, for an unknown device or vuln.
func write_patch(device_id: String, vuln_id: String, text: String) -> bool:
	var server: Server = get_device(device_id) as Server
	var vuln: Vuln = server.vuln(vuln_id) if server != null else null
	if vuln == null:
		return false
	server.files[vuln.file].replace_region(text)
	vuln.patch_rev += 1
	events.patch_applied.emit(device_id, vuln_id)
	_reevaluate()
	return true


## How many times `vuln_id`'s region has been saved, or -1 for an unknown device
## or vuln.
func patch_rev(device_id: String, vuln_id: String) -> int:
	var server: Server = get_device(device_id) as Server
	var vuln: Vuln = server.vuln(vuln_id) if server != null else null
	return vuln.patch_rev if vuln != null else -1


## True when `vuln_id`'s patch region on `device_id` fully matches one of its
## `accept` patterns (SPEC §7.5). False for an unknown device or vuln.
func vuln_patched(device_id: String, vuln_id: String) -> bool:
	var server: Server = get_device(device_id) as Server
	var vuln: Vuln = server.vuln(vuln_id) if server != null else null
	if vuln == null:
		return false
	return PatchMatcher.is_accepted(server.files[vuln.file].region_text(), vuln.accept)


# --- simulated HTTP (M3) -----------------------------------------------------------


## `curl <url>` from `src_id` (SPEC §7.6). Parses the URL, checks the path with
## the ping resolver, finds the service on the port, then answers with the
## exploit's vulnerable or patched body when the route belongs to a vuln and the
## decoded `param` equals its payload (both trimmed), else a plain page. Every
## request from a host or server is logged, then `http_requested` fires and the
## objectives are re-checked. A source that is not a host or server can't run
## curl: the request is refused and nothing is logged.
func http_request(src_id: String, url_text: String) -> HttpResult:
	if not get_device(src_id) is Host:
		return HttpResult.failed("curl: (7) Couldn't connect to server")
	var url: HttpUrl = HttpUrl.parse(url_text)
	var result: HttpResult = _http_answer(src_id, url) if url.ok() else HttpResult.failed(HttpResult.url_error(url))
	var rev: int = patch_rev(result.dst_device, result.vuln_id) if result.vuln_id != "" else -1
	_http_log.append(HttpLogEntry.new(src_id, result.dst_device, result.vuln_id, rev, result.outcome))
	events.http_requested.emit(src_id, result.vuln_id, result.outcome)
	_reevaluate()
	return result


## The HTTP log, oldest first, as fresh copies.
func http_log() -> Array[HttpLogEntry]:
	var out: Array[HttpLogEntry] = []
	for entry in _http_log:
		out.append(entry.copy())
	return out


func _http_answer(src_id: String, url: HttpUrl) -> HttpResult:
	var path: PingResult = ping(src_id, url.host)
	if not path.success:
		return HttpResult.failed(
			HttpResult.unreachable_error(path.fail_reason, url.host, url.port), _owner_of(url.host), path.fail_reason
		)
	var dst_id: String = path.hops.back()
	var server: Server = get_device(dst_id) as Server
	var service_id: String = _service_on(server, url.port)
	if service_id.is_empty():
		return HttpResult.failed(HttpResult.refused_error(url.host, url.port), dst_id)
	for vuln: Vuln in server.vulns:
		if vuln.service != service_id or vuln.route != url.route:
			continue
		var param: String = str(vuln.exploit.get("param", ""))
		var payload: String = str(vuln.exploit.get("payload", "")).strip_edges()
		if not url.query.has(param) or url.query[param].strip_edges() != payload:
			continue
		if vuln_patched(dst_id, vuln.id):
			return HttpResult.answered(HttpResult.Outcome.PATCHED, str(vuln.exploit.get("patched_body", "")), dst_id, vuln.id)
		return HttpResult.answered(HttpResult.Outcome.VULNERABLE, str(vuln.exploit.get("vulnerable_body", "")), dst_id, vuln.id)
	return HttpResult.answered(HttpResult.Outcome.NORMAL, HttpResult.normal_page(url.route), dst_id, "")


## The id of the service listening on `port`, or "" (also for a non-server).
func _service_on(server: Server, port: int) -> String:
	if server == null:
		return ""
	for svc: Dictionary in server.services:
		if ScenarioFields.to_int(svc.get("port", 0)) == port:
			return str(svc.get("id", ""))
	return ""


## The first device, by id, with an interface that has `ip`; "" when none has.
func _owner_of(ip: String) -> String:
	for id in device_ids():
		for i: Interface in _devices[id].interfaces.values():
			if i.ip == ip:
				return id
	return ""


func _source_file(device_id: String, path: String) -> SourceFile:
	var server: Server = get_device(device_id) as Server
	return server.files.get(path) if server != null else null


func add_device(d: Device) -> bool:
	if _devices.has(d.id):
		return false
	_devices[d.id] = d
	return true


func get_device(id: String) -> Device:
	return _devices.get(id)


func device_ids() -> Array[String]:
	var ids: Array[String] = []
	ids.assign(_devices.keys())
	ids.sort()
	return ids


## Accepts un-normalized interface names; null if the port does not exist.
func interface_at(port: String) -> Interface:
	var device: Device = get_device(IfName.port_device(port))
	if device == null:
		return null
	return device.interface(IfName.port_iface(port))


func spare_cables() -> int:
	return _spare_cables


func reserve_port(port: String) -> void:
	var i: Interface = interface_at(port)
	if i != null:
		_reserved[i.port()] = true


## Pre-existing scenario cabling: uses no spare cable, ignores reservations and
## emits no signals. Locked links cannot be unplugged by the player.
func add_fixed_link(a: String, b: String, locked: bool = true) -> LinkResult:
	var check: LinkResult = _check_endpoints(a, b)
	if not check.ok:
		return check
	var ia: Interface = interface_at(a)
	var ib: Interface = interface_at(b)
	if ia.peer_port != "" or ib.peer_port != "":
		return LinkResult.failure(LinkResult.Reason.PORT_IN_USE)
	_join(ia, ib)
	if locked:
		_locked[ia.port()] = true
		_locked[ib.port()] = true
	return LinkResult.success()


func connect_link(a: String, b: String) -> LinkResult:
	var check: LinkResult = _check_endpoints(a, b)
	if not check.ok:
		return check
	var ia: Interface = interface_at(a)
	var ib: Interface = interface_at(b)
	if _reserved.has(ia.port()) or _reserved.has(ib.port()):
		return LinkResult.failure(LinkResult.Reason.PORT_RESERVED)
	if ia.peer_port != "" or ib.peer_port != "":
		return LinkResult.failure(LinkResult.Reason.PORT_IN_USE)
	if _spare_cables <= 0:
		return LinkResult.failure(LinkResult.Reason.NO_SPARE_CABLE)
	var affected: Array[Interface] = _with_subinterfaces(ia) + _with_subinterfaces(ib)
	var before: Array[bool] = _oper_states(affected)
	_spare_cables -= 1
	_join(ia, ib)
	events.link_changed.emit(ia.port(), ib.port(), true)
	_emit_state_changes(affected, before)
	_reevaluate()
	return LinkResult.success()


func disconnect_link(port: String) -> LinkResult:
	var ia: Interface = interface_at(port)
	if ia == null:
		return LinkResult.failure(LinkResult.Reason.UNKNOWN_PORT)
	if ia.peer_port == "":
		return LinkResult.failure(LinkResult.Reason.NOT_CONNECTED)
	if _locked.has(ia.port()):
		return LinkResult.failure(LinkResult.Reason.LOCKED)
	var ib: Interface = interface_at(ia.peer_port)
	var affected: Array[Interface] = _with_subinterfaces(ia) + _with_subinterfaces(ib)
	var before: Array[bool] = _oper_states(affected)
	var a_port: String = ia.port()
	var b_port: String = ib.port()
	ia.peer_port = ""
	ib.peer_port = ""
	_spare_cables += 1
	events.link_changed.emit(a_port, b_port, false)
	_emit_state_changes(affected, before)
	_reevaluate()
	return LinkResult.success()


## The only place the oper-up rule lives. Physical: a cable and both ends
## admin up. Subinterface: parent oper-up and itself admin up.
func is_oper_up(port: String) -> bool:
	var i: Interface = interface_at(port)
	if i == null or not i.admin_up:
		return false
	if i.is_sub():
		return is_oper_up("%s:%s" % [i.device_id, i.parent])
	if i.peer_port == "":
		return false
	var peer: Interface = interface_at(i.peer_port)
	return peer != null and peer.admin_up


func device_view(id: String) -> DeviceView:
	var d: Device = get_device(id)
	if d == null:
		return null
	var oper: Dictionary[String, bool] = {}
	for name: String in d.interfaces:
		oper[name] = is_oper_up(d.interfaces[name].port())
	return DeviceView.new(d, oper)


func _check_endpoints(a: String, b: String) -> LinkResult:
	var ia: Interface = interface_at(a)
	var ib: Interface = interface_at(b)
	if ia == null or ib == null:
		return LinkResult.failure(LinkResult.Reason.UNKNOWN_PORT)
	if ia.is_sub() or ib.is_sub():
		return LinkResult.failure(LinkResult.Reason.NOT_PHYSICAL)
	if ia.device_id == ib.device_id:
		return LinkResult.failure(LinkResult.Reason.SAME_DEVICE)
	return LinkResult.success()


func _join(ia: Interface, ib: Interface) -> void:
	ia.peer_port = ib.port()
	ib.peer_port = ia.port()


## The interface followed by its subinterfaces, in insertion order.
func _with_subinterfaces(i: Interface) -> Array[Interface]:
	var out: Array[Interface] = [i]
	var device: Device = get_device(i.device_id)
	for other: Interface in device.interfaces.values():
		if other.parent == i.full_name:
			out.append(other)
	return out


func _oper_states(list: Array[Interface]) -> Array[bool]:
	var out: Array[bool] = []
	for i in list:
		out.append(is_oper_up(i.port()))
	return out


func _emit_state_changes(list: Array[Interface], before: Array[bool]) -> void:
	for n in list.size():
		var now: bool = is_oper_up(list[n].port())
		if now != before[n]:
			events.interface_state_changed.emit(list[n].port(), now)


func ping(src_id: String, dst_ip: String) -> PingResult:
	return Resolver.ping(self, src_id, dst_ip)


## Whether `user` could log in over SSH from `src_id` to `dst_ip`, ignoring the
## password: the first missing precondition, in the order a real login meets
## them (SPEC §7.3, the `ssh` objective). Reachability is the ping from
## `src_id`; the device that answers it is the target. Vty line 0 is the one
## checked, as the first SSH session takes it. Changes nothing.
func ssh_check(src_id: String, dst_ip: String, user: String) -> SshResult:
	var p: PingResult = ping(src_id, dst_ip)
	if not p.success:
		return SshResult.fail(SshResult.FailReason.UNREACHABLE, "", p)
	var target_id: String = p.hops.back() if not p.hops.is_empty() else ""
	var d: Device = _ios_device(target_id)
	var fail := func(reason: SshResult.FailReason) -> SshResult:
		return SshResult.fail(reason, target_id, p)
	if d == null:
		return fail.call(SshResult.FailReason.NOT_SSH_SERVER)
	if d.hostname == d.factory_hostname():
		return fail.call(SshResult.FailReason.DEFAULT_HOSTNAME)
	if d.domain_name.is_empty():
		return fail.call(SshResult.FailReason.NO_DOMAIN_NAME)
	if not d.has_rsa_key:
		return fail.call(SshResult.FailReason.NO_RSA_KEY)
	var line: VtyLine = d.vty_lines[0] if not d.vty_lines.is_empty() else VtyLine.new()
	if not line.transport_ssh:
		return fail.call(SshResult.FailReason.NO_SSH_TRANSPORT)
	if not line.login_local:
		return fail.call(SshResult.FailReason.NO_LOGIN_LOCAL)
	if not d.users.has(user):
		return fail.call(SshResult.FailReason.UNKNOWN_USER)
	return SshResult.success(target_id, p)


## ssh_check, then the password: `BAD_PASSWORD` when it isn't the user's secret.
func ssh_login(src_id: String, dst_ip: String, user: String, password: String) -> SshResult:
	var r: SshResult = ssh_check(src_id, dst_ip, user)
	if r.ok and str(get_device(r.target_id).users[user]) != password:
		return SshResult.fail(SshResult.FailReason.BAD_PASSWORD, r.target_id, r.ping)
	return r


## A terminal on a device: the IOS CLI for a router or switch, the Windows-style
## shell for a PC, the Linux-style shell for a server. Null for an unknown id.
## A router or switch with a console password asks for it first, unless the
## session comes in on a vty line (`over_vty`), which SSH has checked already.
func open_session(device_id: String, over_vty: bool = false) -> CliSession:
	var d: Device = get_device(device_id)
	if d == null:
		return null
	var ios: CommandRegistry = IosCommands.registry_for(d)
	if ios != null:
		var session := CliSession.new(self, device_id, ios)
		if not over_vty:
			session.start_console_login()
		return session
	var host: CommandRegistry = HostCommands.registry_for(d)
	if host != null:
		return HostSession.new(self, device_id, host)
	var server: CommandRegistry = ServerCommands.registry_for(d)
	if server != null:
		return ServerSession.new(self, device_id, server)
	return null


# --- configuration (the CLI's only way to change a device) ---------------------
# Each call validates, changes state, then emits `config_changed` once; a valid
# request that changes nothing emits nothing and returns `changed = false`.


func set_hostname(device_id: String, hostname: String) -> ConfigResult:
	var d: Device = get_device(device_id)
	if d == null:
		return ConfigResult.failure(ConfigResult.Reason.UNKNOWN_DEVICE)
	if hostname.is_empty() or hostname.contains(" "):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if d is Host:
		return ConfigResult.failure(ConfigResult.Reason.WRONG_DEVICE_TYPE)
	if d.hostname == hostname:
		return ConfigResult.success(false)
	d.hostname = hostname
	_emit_config_changed(d.id)
	return ConfigResult.success(true)


## `enable secret <word>`; an empty `secret` is `no enable secret`. The secret
## is kept as typed (the sim checks `enable` against it) and only ever shown as
## a hash.
func set_enable_secret(device_id: String, secret: String) -> ConfigResult:
	var d: Device = _ios_device(device_id)
	if d == null:
		return _ios_device_failure(device_id)
	if secret.contains(" "):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if d.enable_secret == secret:
		return ConfigResult.success(false)
	d.enable_secret = secret
	_emit_config_changed(d.id)
	return ConfigResult.success(true)


## `password <word>` under `line console 0`; an empty `password` is `no password`.
func set_console_password(device_id: String, password: String) -> ConfigResult:
	var d: Device = _ios_device(device_id)
	if d == null:
		return _ios_device_failure(device_id)
	if password.contains(" "):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if d.console_password == password:
		return ConfigResult.success(false)
	d.console_password = password
	_emit_config_changed(d.id)
	return ConfigResult.success(true)


## `login` / `no login` under `line console 0`.
func set_console_login(device_id: String, on: bool) -> ConfigResult:
	var d: Device = _ios_device(device_id)
	if d == null:
		return _ios_device_failure(device_id)
	if d.console_login == on:
		return ConfigResult.success(false)
	d.console_login = on
	_emit_config_changed(d.id)
	return ConfigResult.success(true)


## `username <name> secret <word>`: adds a local user, or changes an existing
## user's secret (keeping its place in the list).
func set_user_secret(device_id: String, username: String, secret: String) -> ConfigResult:
	var d: Device = _ios_device(device_id)
	if d == null:
		return _ios_device_failure(device_id)
	if username.is_empty() or username.contains(" ") or secret.is_empty() or secret.contains(" "):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if d.users.get(username, null) == secret:
		return ConfigResult.success(false)
	d.users[username] = secret
	_emit_config_changed(d.id)
	return ConfigResult.success(true)


## `no username <name>`. Removing a user that doesn't exist changes nothing.
func remove_user(device_id: String, username: String) -> ConfigResult:
	var d: Device = _ios_device(device_id)
	if d == null:
		return _ios_device_failure(device_id)
	if not d.users.has(username):
		return ConfigResult.success(false)
	d.users.erase(username)
	_emit_config_changed(d.id)
	return ConfigResult.success(true)


## `ip domain-name <name>`; an empty `name` is `no ip domain-name`.
func set_domain_name(device_id: String, name: String) -> ConfigResult:
	var d: Device = _ios_device(device_id)
	if d == null:
		return _ios_device_failure(device_id)
	if name.contains(" "):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if d.domain_name == name:
		return ConfigResult.success(false)
	d.domain_name = name
	_emit_config_changed(d.id)
	return ConfigResult.success(true)


## `crypto key generate rsa`. As on IOS, the key is named
## `<hostname>.<domain>`, so the device needs a hostname of its own and a domain
## name first. Generating again keeps the key (changed = false).
func generate_rsa_key(device_id: String) -> ConfigResult:
	var d: Device = _ios_device(device_id)
	if d == null:
		return _ios_device_failure(device_id)
	if d.hostname == d.factory_hostname():
		return ConfigResult.failure(ConfigResult.Reason.DEFAULT_HOSTNAME)
	if d.domain_name.is_empty():
		return ConfigResult.failure(ConfigResult.Reason.NO_DOMAIN_NAME)
	if d.has_rsa_key:
		return ConfigResult.success(false)
	d.has_rsa_key = true
	_emit_config_changed(d.id)
	return ConfigResult.success(true)


## `password <word>` under `line vty <first> <last>`; empty is `no password`.
func set_vty_password(device_id: String, first: int, last: int, password: String) -> ConfigResult:
	var d: Device = _ios_device(device_id)
	if d == null:
		return _ios_device_failure(device_id)
	if first < 0 or last < first or last >= d.vty_lines.size() or password.contains(" "):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	var changed: bool = false
	for n in range(first, last + 1):
		if d.vty_lines[n].password != password:
			d.vty_lines[n].password = password
			changed = true
	if changed:
		_emit_config_changed(d.id)
	return ConfigResult.success(changed)


## `transport input ssh`, `login local` and `login` under `line vty <first> <last>`
## (and their `no` forms, with `on` false).
func set_vty_option(device_id: String, first: int, last: int, option: VtyLine.Option, on: bool) -> ConfigResult:
	var d: Device = _ios_device(device_id)
	if d == null:
		return _ios_device_failure(device_id)
	if first < 0 or last < first or last >= d.vty_lines.size():
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	var changed: bool = false
	for n in range(first, last + 1):
		if d.vty_lines[n].get_option(option) != on:
			d.vty_lines[n].set_option(option, on)
			changed = true
	if changed:
		_emit_config_changed(d.id)
	return ConfigResult.success(changed)


## `ip route <network> <mask> <next_hop>` (routers only). The network must be
## the mask's network address (`INCONSISTENT_MASK` otherwise) and the next hop
## must not be one of this router's own addresses (`NEXT_HOP_IS_SELF`). Adding a
## route that exists changes nothing. Routes keep the order they were added in.
func add_static_route(device_id: String, network: String, mask: String, next_hop: String) -> ConfigResult:
	var r: Router = _router(device_id)
	if r == null:
		return _ios_device_failure(device_id)
	var net: int = IPv4.parse(network)
	var m: int = IPv4.parse_mask(mask)
	var via: int = IPv4.parse(next_hop)
	if net == IPv4.INVALID or m == IPv4.INVALID or via == IPv4.INVALID:
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if IPv4.network(net, m) != net:
		return ConfigResult.failure(ConfigResult.Reason.INCONSISTENT_MASK)
	for iface: Interface in r.interfaces.values():
		if iface.has_address() and IPv4.parse(iface.ip) == via:
			return ConfigResult.failure(ConfigResult.Reason.NEXT_HOP_IS_SELF)
	var entry: Dictionary = {"network": IPv4.format(net), "mask": IPv4.format(m), "next_hop": IPv4.format(via)}
	for existing: Dictionary in r.static_routes:
		if _route_key(existing) == _route_key(entry):
			return ConfigResult.success(false)
	r.static_routes.append(entry)
	_emit_config_changed(r.id)
	return ConfigResult.success(true)


## `no ip route <network> <mask> [<next_hop>]`. Without a next hop it removes
## every route to that prefix. `NO_MATCHING_ROUTE` when nothing matches.
func remove_static_route(device_id: String, network: String, mask: String, next_hop: String = "") -> ConfigResult:
	var r: Router = _router(device_id)
	if r == null:
		return _ios_device_failure(device_id)
	var net: int = IPv4.parse(network)
	var m: int = IPv4.parse_mask(mask)
	var any_hop: bool = next_hop.is_empty()
	var via: int = 0 if any_hop else IPv4.parse(next_hop)
	if net == IPv4.INVALID or m == IPv4.INVALID or via == IPv4.INVALID:
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if IPv4.network(net, m) != net:
		return ConfigResult.failure(ConfigResult.Reason.INCONSISTENT_MASK)
	var kept: Array[Dictionary] = []
	for entry: Dictionary in r.static_routes:
		var same_prefix: bool = IPv4.parse(entry.get("network", "")) == net and IPv4.parse_mask(entry.get("mask", "")) == m
		if same_prefix and (any_hop or IPv4.parse(entry.get("next_hop", "")) == via):
			continue
		kept.append(entry)
	if kept.size() == r.static_routes.size():
		return ConfigResult.failure(ConfigResult.Reason.NO_MATCHING_ROUTE)
	r.static_routes = kept
	_emit_config_changed(r.id)
	return ConfigResult.success(true)


## `access-list <n> {permit|deny} <address> <wildcard>` (task 5.1): appends an
## entry to standard ACL `number` (1-99), creating the list. The address is
## stored with its wildcard bits cleared. An entry the list already has changes
## nothing.
func add_acl_entry(device_id: String, number: int, permit: bool, address: String, wildcard: String) -> ConfigResult:
	var r: Router = _router(device_id)
	if r == null:
		return _ios_device_failure(device_id)
	var entry: AclEntry = AclEntry.make(permit, address, wildcard)
	if entry == null or not AclEntry.is_standard_number(number):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	var entries: Array = r.acls.get(number, [])
	for existing: AclEntry in entries:
		if existing.same_as(entry):
			return ConfigResult.success(false)
	entries.append(entry)
	r.acls[number] = entries
	_emit_config_changed(r.id)
	return ConfigResult.success(true)


## `no access-list <n>`: deletes the whole list, as IOS does even when the
## command names one entry. Interfaces keep their `ip access-group`, which then
## filters nothing. Deleting a list that doesn't exist changes nothing.
func remove_acl(device_id: String, number: int) -> ConfigResult:
	var r: Router = _router(device_id)
	if r == null:
		return _ios_device_failure(device_id)
	if not AclEntry.is_standard_number(number):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if not r.acls.has(number):
		return ConfigResult.success(false)
	r.acls.erase(number)
	_emit_config_changed(r.id)
	return ConfigResult.success(true)


## `ip access-group <n> in|out` on a router interface or subinterface; a
## `number` of 0 is `no ip access-group`. One list per direction: a new one
## replaces the old. The list need not exist yet (until it does, it permits
## everything).
func set_access_group(port: String, direction: AclEntry.Direction, number: int) -> ConfigResult:
	var i: Interface = _router_interface(port)
	if i == null:
		return _router_interface_failure(port)
	if number != 0 and not AclEntry.is_standard_number(number):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	var current: int = i.acl_in if direction == AclEntry.Direction.IN else i.acl_out
	if current == number:
		return ConfigResult.success(false)
	if direction == AclEntry.Direction.IN:
		i.acl_in = number
	else:
		i.acl_out = number
	_emit_config_changed(i.device_id)
	return ConfigResult.success(true)


## `ip nat inside source static <local> <global>` (task 5.2, routers only).
## One-to-one: a local address already mapped elsewhere is `NAT_LOCAL_IN_USE`,
## a global address another mapping uses is `NAT_GLOBAL_IN_USE`. Adding a
## mapping that exists changes nothing. Mappings keep the order they were added.
func add_static_nat(device_id: String, inside_local: String, inside_global: String) -> ConfigResult:
	var r: Router = _router(device_id)
	if r == null:
		return _ios_device_failure(device_id)
	var rule: NatRule = NatRule.make(inside_local, inside_global)
	if rule == null:
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	for existing: NatRule in r.nat_rules:
		if existing.same_as(rule):
			return ConfigResult.success(false)
	if NatRule.by_local(r.nat_rules, rule.local_addr()) != null:
		return ConfigResult.failure(ConfigResult.Reason.NAT_LOCAL_IN_USE)
	if NatRule.by_global(r.nat_rules, rule.global_addr()) != null:
		return ConfigResult.failure(ConfigResult.Reason.NAT_GLOBAL_IN_USE)
	r.nat_rules.append(rule)
	_emit_config_changed(r.id)
	return ConfigResult.success(true)


## `no ip nat inside source static <local> <global>`: removes that exact
## mapping, or `NO_MATCHING_NAT`.
func remove_static_nat(device_id: String, inside_local: String, inside_global: String) -> ConfigResult:
	var r: Router = _router(device_id)
	if r == null:
		return _ios_device_failure(device_id)
	var rule: NatRule = NatRule.make(inside_local, inside_global)
	if rule == null:
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	for n in r.nat_rules.size():
		if (r.nat_rules[n] as NatRule).same_as(rule):
			r.nat_rules.remove_at(n)
			_emit_config_changed(r.id)
			return ConfigResult.success(true)
	return ConfigResult.failure(ConfigResult.Reason.NO_MATCHING_NAT)


## `ip nat inside` / `ip nat outside` on a router interface or subinterface
## (task 5.2); `NatRule.Role.NONE` is the `no` form. A new role replaces the old.
func set_nat_role(port: String, role: NatRule.Role) -> ConfigResult:
	var i: Interface = _router_interface(port)
	if i == null:
		return _router_interface_failure(port)
	if i.nat_role == role:
		return ConfigResult.success(false)
	i.nat_role = role
	_emit_config_changed(i.device_id)
	return ConfigResult.success(true)


## A route as numbers, so "10.0.0.0" written two ways still compares equal.
static func _route_key(entry: Dictionary) -> Array[int]:
	return [IPv4.parse(entry.get("network", "")), IPv4.parse_mask(entry.get("mask", "")), IPv4.parse(entry.get("next_hop", ""))]


func _router(device_id: String) -> Router:
	var d: Device = get_device(device_id)
	return d as Router if d is Router else null

## The router or switch `device_id` names, or null (see _ios_device_failure).
func _ios_device(device_id: String) -> Device:
	var d: Device = get_device(device_id)
	return null if d == null or d is Host else d


func _ios_device_failure(device_id: String) -> ConfigResult:
	if get_device(device_id) == null:
		return ConfigResult.failure(ConfigResult.Reason.UNKNOWN_DEVICE)
	return ConfigResult.failure(ConfigResult.Reason.WRONG_DEVICE_TYPE)


## `shutdown` / `no shutdown`. Also emits `interface_state_changed` for every
## interface (and subinterface) whose oper state flips.
func set_admin_up(port: String, up: bool) -> ConfigResult:
	var i: Interface = interface_at(port)
	if i == null:
		return ConfigResult.failure(ConfigResult.Reason.UNKNOWN_INTERFACE)
	if get_device(i.device_id) is Host:
		return ConfigResult.failure(ConfigResult.Reason.WRONG_DEVICE_TYPE)
	if i.admin_up == up:
		return ConfigResult.success(false)
	var affected: Array[Interface] = _with_subinterfaces(i)
	var peer: Interface = interface_at(i.peer_port) if i.peer_port != "" else null
	if peer != null:
		affected += _with_subinterfaces(peer)
	var before: Array[bool] = _oper_states(affected)
	i.admin_up = up
	_emit_state_changes(affected, before)
	_emit_config_changed(i.device_id)
	return ConfigResult.success(true)


## Router `ip address`. Hosts have their own address call (the PC shell).
func set_ip_address(port: String, ip: String, mask: String) -> ConfigResult:
	var i: Interface = _router_interface(port)
	if i == null:
		return _router_interface_failure(port)
	if not IPv4.is_valid(ip) or IPv4.parse_mask(mask) == IPv4.INVALID:
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if i.ip == ip and i.mask == mask:
		return ConfigResult.success(false)
	i.ip = ip
	i.mask = mask
	_emit_config_changed(i.device_id)
	return ConfigResult.success(true)


## Router `no ip address`.
func clear_ip_address(port: String) -> ConfigResult:
	var i: Interface = _router_interface(port)
	if i == null:
		return _router_interface_failure(port)
	if i.ip.is_empty() and i.mask.is_empty():
		return ConfigResult.success(false)
	i.ip = ""
	i.mask = ""
	_emit_config_changed(i.device_id)
	return ConfigResult.success(true)


## Router `interface <name>.<sub>`: creates the subinterface (admin up, as on
## IOS) unless it exists. The parent must be an existing physical interface.
func create_subinterface(device_id: String, name: String) -> ConfigResult:
	var d: Device = get_device(device_id)
	if d == null:
		return ConfigResult.failure(ConfigResult.Reason.UNKNOWN_DEVICE)
	if not d is Router:
		return ConfigResult.failure(ConfigResult.Reason.WRONG_DEVICE_TYPE)
	var full: String = IfName.normalize(name)
	if not IfName.is_subinterface(full):
		return ConfigResult.failure(ConfigResult.Reason.NOT_SUBINTERFACE)
	if d.interfaces.has(full):
		return ConfigResult.success(false)
	if (d as Router).add_subinterface(full) == null:
		return ConfigResult.failure(ConfigResult.Reason.UNKNOWN_INTERFACE)
	_emit_config_changed(d.id)
	return ConfigResult.success(true)


## Router `encapsulation dot1Q <id>`; subinterfaces only.
func set_dot1q_vlan(port: String, vlan_id: int) -> ConfigResult:
	var i: Interface = _router_interface(port)
	if i == null:
		return _router_interface_failure(port)
	if not i.is_sub():
		return ConfigResult.failure(ConfigResult.Reason.NOT_SUBINTERFACE)
	if not _valid_vlan(vlan_id):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if i.dot1q_vlan == vlan_id:
		return ConfigResult.success(false)
	i.dot1q_vlan = vlan_id
	_emit_config_changed(i.device_id)
	return ConfigResult.success(true)


## Switch `vlan <id>`: creates the VLAN with IOS's default name (`VLAN0010`)
## unless it exists.
func create_vlan(device_id: String, vlan_id: int) -> ConfigResult:
	var s: Switch = _switch(device_id)
	if s == null:
		return _switch_failure(device_id)
	if not _valid_vlan(vlan_id):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if s.vlans.has(vlan_id):
		return ConfigResult.success(false)
	s.add_vlan(vlan_id, "VLAN%04d" % vlan_id)
	_emit_config_changed(s.id)
	return ConfigResult.success(true)


## Switch VLAN `name <word>`. The VLAN must exist.
func set_vlan_name(device_id: String, vlan_id: int, vlan_name: String) -> ConfigResult:
	var s: Switch = _switch(device_id)
	if s == null:
		return _switch_failure(device_id)
	if not s.vlans.has(vlan_id) or vlan_name.is_empty() or vlan_name.contains(" "):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if s.vlans[vlan_id] == vlan_name:
		return ConfigResult.success(false)
	s.vlans[vlan_id] = vlan_name
	_emit_config_changed(s.id)
	return ConfigResult.success(true)


func set_switchport_mode(port: String, mode: Interface.Mode) -> ConfigResult:
	var i: Interface = _switch_interface(port)
	if i == null:
		return _switch_interface_failure(port)
	if i.mode == mode:
		return ConfigResult.success(false)
	i.mode = mode
	_emit_config_changed(i.device_id)
	return ConfigResult.success(true)


## Switch `switchport access vlan <id>`. The VLAN need not exist yet; the port
## carries nothing until it does.
func set_access_vlan(port: String, vlan_id: int) -> ConfigResult:
	var i: Interface = _switch_interface(port)
	if i == null:
		return _switch_interface_failure(port)
	if not _valid_vlan(vlan_id):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if i.access_vlan == vlan_id:
		return ConfigResult.success(false)
	i.access_vlan = vlan_id
	_emit_config_changed(i.device_id)
	return ConfigResult.success(true)


## PC shell `ipconfig /set`. A host the scenario locked refuses every change
## (checked first, so a refusal says nothing about the values). The gateway need
## not be on the host's subnet: WRONG_SUBNET is a fault the player can make. A
## DHCP host becomes static and its lease ends.
func set_host_network(device_id: String, ip: String, mask: String, gateway: String) -> ConfigResult:
	var d: Device = get_device(device_id)
	if d == null:
		return ConfigResult.failure(ConfigResult.Reason.UNKNOWN_DEVICE)
	if not d is Host:
		return ConfigResult.failure(ConfigResult.Reason.WRONG_DEVICE_TYPE)
	var host: Host = d
	if host.locked:
		return ConfigResult.failure(ConfigResult.Reason.LOCKED)
	var nic: Interface = host.nic()
	if nic == null:
		return ConfigResult.failure(ConfigResult.Reason.UNKNOWN_INTERFACE)
	if not IPv4.is_valid(ip) or IPv4.parse_mask(mask) == IPv4.INVALID or not IPv4.is_valid(gateway):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if not host.dhcp and nic.ip == ip and nic.mask == mask and host.gateway == gateway:
		return ConfigResult.success(false)
	nic.ip = ip
	nic.mask = mask
	host.gateway = gateway
	host.dhcp = false
	host.lease = null
	_emit_config_changed(host.id)
	return ConfigResult.success(true)


## What `ipconfig /renew` on this host would get right now. Changes nothing.
func dhcp_check(host_id: String) -> DhcpResult:
	return Dhcp.discover(self, host_id)


## Whether the host has a lease from `server_id` and a renew right now would get
## that server again (the `dhcp_lease` objective). Changes nothing.
func lease_check(host_id: String, server_id: String) -> LeaseCheck:
	return LeaseCheck.of(self, host_id, server_id)


## PC shell `ipconfig /renew`: asks every server that can hear the host and takes
## the first answer. With no answer the host keeps the lease it had. Works on a
## `locked` host, whose addressing is still its server's to give.
func dhcp_renew(host_id: String) -> DhcpResult:
	var host: Host = get_device(host_id) as Host
	if host == null:
		return DhcpResult.failure(DhcpResult.Reason.NOT_A_HOST)
	var r: DhcpResult = _take_offer(host)
	if r.changed:
		_emit_config_changed(host.id)
	return r


## Applies the best offer to `host` without signalling (loading is silent).
func _take_offer(host: Host) -> DhcpResult:
	var r: DhcpResult = Dhcp.discover(self, host.id)
	if not r.ok:
		return r
	(_devices[r.lease.server_id] as Router).dhcp_pool.bindings[host.id] = r.lease.ip
	r.changed = not r.lease.same_as(host.lease)
	host.lease = r.lease.copy()
	var nic: Interface = host.nic()
	nic.ip = r.lease.ip
	nic.mask = r.lease.mask
	host.gateway = r.lease.gateway
	for hop: L2Hop in Dhcp.trail(self, host, r.lease.server_id, true):
		var sw: Switch = _devices[hop.switch_id]
		var before: SnoopBinding = sw.snooping_bindings.get(host.id)
		sw.snooping_bindings.erase(host.id)
		if sw.snoops(hop.vlan) and not sw.interface(hop.out_port).dhcp_trusted:
			sw.snooping_bindings[host.id] = SnoopBinding.new(host.id, r.lease.ip, hop.vlan, hop.out_port)
		# Inspection reads the bindings, so restoring one is a change to re-check.
		if _binding_text(before) != _binding_text(sw.snooping_bindings.get(host.id)):
			r.changed = true
	return r


static func _binding_text(b: SnoopBinding) -> String:
	return "" if b == null else "%s %d %s" % [b.ip, b.vlan, b.port]


## PC shell `ipconfig /release`: the host gives its lease up. The server frees
## the address only if it can hear the host, and the switches the message crosses
## drop their snooping bindings for it.
func dhcp_release(host_id: String) -> DhcpResult:
	var problem: DhcpResult.Reason = Dhcp.client_problem(self, host_id)
	if problem != DhcpResult.Reason.NONE:
		return DhcpResult.failure(problem)
	var host: Host = get_device(host_id)
	if host.lease == null:
		return DhcpResult.failure(DhcpResult.Reason.NO_LEASE)
	if Dhcp.hears(self, host, host.lease.server_id):
		(_devices[host.lease.server_id] as Router).dhcp_pool.bindings.erase(host.id)
		for hop: L2Hop in Dhcp.trail(self, host, host.lease.server_id, false):
			(_devices[hop.switch_id] as Switch).snooping_bindings.erase(host.id)
	host.lease = null
	host.gateway = ""
	host.nic().ip = ""
	host.nic().mask = ""
	_emit_config_changed(host.id)
	return DhcpResult.released()


## Switch `[no] ip dhcp snooping`. It acts only in the VLANs set with
## `set_dhcp_snooping_vlan`. Leases already given out are left alone.
func set_dhcp_snooping(device_id: String, enabled: bool) -> ConfigResult:
	var sw: Switch = _switch(device_id)
	if sw == null:
		return _switch_failure(device_id)
	if sw.dhcp_snooping == enabled:
		return ConfigResult.success(false)
	sw.dhcp_snooping = enabled
	sw.prune_snooping_bindings()
	_emit_config_changed(device_id)
	return ConfigResult.success(true)


## Switch `[no] ip dhcp snooping vlan <id>`. The VLAN need not exist yet.
func set_dhcp_snooping_vlan(device_id: String, vlan_id: int, enabled: bool) -> ConfigResult:
	var sw: Switch = _switch(device_id)
	if sw == null:
		return _switch_failure(device_id)
	if not _valid_vlan(vlan_id):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if sw.snooping_vlans.has(vlan_id) == enabled:
		return ConfigResult.success(false)
	if enabled:
		sw.snooping_vlans.append(vlan_id)
		sw.snooping_vlans.sort()
	else:
		sw.snooping_vlans.erase(vlan_id)
	sw.prune_snooping_bindings()
	_emit_config_changed(device_id)
	return ConfigResult.success(true)


## Switch port `[no] ip dhcp snooping trust`.
func set_dhcp_trust(port: String, trusted: bool) -> ConfigResult:
	var i: Interface = _switch_interface(port)
	if i == null:
		return _switch_interface_failure(port)
	if i.dhcp_trusted == trusted:
		return ConfigResult.success(false)
	i.dhcp_trusted = trusted
	_emit_config_changed(i.device_id)
	return ConfigResult.success(true)


## A host's, server's or router's MAC address as 12 hex digits, or "" for
## anything else: locally administered, numbered in device id order, routers in
## their own range. Frames are not addressed by MAC in this sim; ARP reports it.
func host_mac(device_id: String) -> String:
	var hosts: int = 0
	var routers: int = 0
	for id: String in device_ids():
		if _devices[id] is Host:
			hosts += 1
			if id == device_id:
				return "02%010x" % hosts
		elif _devices[id] is Router:
			routers += 1
			if id == device_id:
				return "020001%06x" % routers
	return ""


## Who answers `asker_id` asking for `ip` on one of its networks (M7). Changes
## nothing.
func arp_resolve(asker_id: String, ip: String) -> ArpResult:
	return Arp.resolve(self, asker_id, ip)


## Whether `from_id` asking for `to_id`'s address gets `to_id` (the `arp_entry`
## objective). Changes nothing.
func arp_check(from_id: String, to_id: String) -> ArpResult:
	return Arp.check(self, from_id, to_id)


## The ARP messages switch `switch_id` is dropping now (Arp.drops). Changes
## nothing.
func arp_drops(switch_id: String) -> Array[Dictionary]:
	return Arp.drops(self, switch_id)


## Switch `[no] ip arp inspection vlan <id>`.
func set_arp_inspection_vlan(device_id: String, vlan_id: int, enabled: bool) -> ConfigResult:
	var sw: Switch = _switch(device_id)
	if sw == null:
		return _switch_failure(device_id)
	if not _valid_vlan(vlan_id):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if sw.inspects(vlan_id) == enabled:
		return ConfigResult.success(false)
	if enabled:
		sw.arp_inspection_vlans.append(vlan_id)
		sw.arp_inspection_vlans.sort()
	else:
		sw.arp_inspection_vlans.erase(vlan_id)
	_emit_config_changed(device_id)
	return ConfigResult.success(true)


## Switch port `[no] ip arp inspection trust`.
func set_arp_trust(port: String, trusted: bool) -> ConfigResult:
	var i: Interface = _switch_interface(port)
	if i == null:
		return _switch_interface_failure(port)
	if i.arp_trusted == trusted:
		return ConfigResult.success(false)
	i.arp_trusted = trusted
	_emit_config_changed(i.device_id)
	return ConfigResult.success(true)


## `arp access-list <name>`: creates the list if it is not there.
func add_arp_acl(device_id: String, name: String) -> ConfigResult:
	var sw: Switch = _switch(device_id)
	if sw == null:
		return _switch_failure(device_id)
	if not _one_word(name):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if sw.arp_acls.has(name):
		return ConfigResult.success(false)
	sw.arp_acls[name] = []
	_emit_config_changed(device_id)
	return ConfigResult.success(true)


## `no arp access-list <name>`. A filter that names it stays and matches nothing.
func remove_arp_acl(device_id: String, name: String) -> ConfigResult:
	var sw: Switch = _switch(device_id)
	if sw == null:
		return _switch_failure(device_id)
	if not sw.arp_acls.erase(name):
		return ConfigResult.success(false)
	_emit_config_changed(device_id)
	return ConfigResult.success(true)


## `permit|deny ip host <ip> mac host <mac>`, creating the list if needed. `mac`
## is 12 hex digits. An entry already there is not added again.
func add_arp_acl_entry(device_id: String, name: String, permit: bool, ip: String, mac: String) -> ConfigResult:
	var sw: Switch = _switch(device_id)
	if sw == null:
		return _switch_failure(device_id)
	if not _one_word(name) or not IPv4.is_valid(ip) or not _valid_mac(mac):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if _arp_acl_index(sw, name, permit, ip, mac.to_lower()) >= 0:
		return ConfigResult.success(false)
	if not sw.arp_acls.has(name):
		sw.arp_acls[name] = []
	sw.arp_acls[name].append(ArpAclEntry.new(permit, ip, mac.to_lower()))
	_emit_config_changed(device_id)
	return ConfigResult.success(true)


## The `no` form of an entry. A missing entry changes nothing.
func remove_arp_acl_entry(device_id: String, name: String, permit: bool, ip: String, mac: String) -> ConfigResult:
	var sw: Switch = _switch(device_id)
	if sw == null:
		return _switch_failure(device_id)
	var at: int = _arp_acl_index(sw, name, permit, ip, mac.to_lower())
	if at < 0:
		return ConfigResult.success(false)
	sw.arp_acls[name].remove_at(at)
	_emit_config_changed(device_id)
	return ConfigResult.success(true)


## `ip arp inspection filter <name> vlan <id>`; an empty name removes it. The
## list need not exist yet.
func set_arp_filter(device_id: String, name: String, vlan_id: int) -> ConfigResult:
	var sw: Switch = _switch(device_id)
	if sw == null:
		return _switch_failure(device_id)
	if not _valid_vlan(vlan_id) or (not name.is_empty() and not _one_word(name)):
		return ConfigResult.failure(ConfigResult.Reason.INVALID_VALUE)
	if sw.arp_filters.get(vlan_id, "") == name:
		return ConfigResult.success(false)
	if name.is_empty():
		sw.arp_filters.erase(vlan_id)
	else:
		sw.arp_filters[vlan_id] = name
	_emit_config_changed(device_id)
	return ConfigResult.success(true)


func _arp_acl_index(sw: Switch, name: String, permit: bool, ip: String, mac: String) -> int:
	var entries: Array = sw.arp_acls.get(name, [])
	for i in entries.size():
		var e: ArpAclEntry = entries[i]
		if e.permit == permit and e.matches(ip, mac):
			return i
	return -1


func _one_word(text: String) -> bool:
	return not text.is_empty() and not text.contains(" ")


func _valid_mac(mac: String) -> bool:
	return mac.length() == 12 and mac.is_valid_hex_number()


func _valid_vlan(vlan_id: int) -> bool:
	return vlan_id >= 1 and vlan_id <= 4094


func _switch(device_id: String) -> Switch:
	return get_device(device_id) as Switch


func _switch_failure(device_id: String) -> ConfigResult:
	if get_device(device_id) == null:
		return ConfigResult.failure(ConfigResult.Reason.UNKNOWN_DEVICE)
	return ConfigResult.failure(ConfigResult.Reason.WRONG_DEVICE_TYPE)


func _switch_interface(port: String) -> Interface:
	var i: Interface = interface_at(port)
	if i != null and get_device(i.device_id) is Switch:
		return i
	return null


func _switch_interface_failure(port: String) -> ConfigResult:
	if interface_at(port) == null:
		return ConfigResult.failure(ConfigResult.Reason.UNKNOWN_INTERFACE)
	return ConfigResult.failure(ConfigResult.Reason.WRONG_DEVICE_TYPE)


func _router_interface(port: String) -> Interface:
	var i: Interface = interface_at(port)
	if i != null and get_device(i.device_id) is Router:
		return i
	return null


func _router_interface_failure(port: String) -> ConfigResult:
	if interface_at(port) == null:
		return ConfigResult.failure(ConfigResult.Reason.UNKNOWN_INTERFACE)
	return ConfigResult.failure(ConfigResult.Reason.WRONG_DEVICE_TYPE)
