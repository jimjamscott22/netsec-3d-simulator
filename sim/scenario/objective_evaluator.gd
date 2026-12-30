class_name ObjectiveEvaluator
extends RefCounted
## Objectives are pure predicates over sim state (references/scenario-schema.md).
## This computes them from a validated scenario and remembers each one's last
## result, so NetworkSim can emit `objective_updated` only when a result changes.
## It never emits anything itself: only NetworkSim does.

const LOCKED_DETAIL: String = "locked until the earlier steps pass"
const ALREADY_FIXED_DETAIL: String = "the code is already fixed, so the exploit can't work: put the old code back to prove the hole first"

var _objectives: Array[Dictionary] = []
## PingResult or SshResult fail reason name -> hint text.
var _hints: Dictionary = {}
## objective id -> `passed` as of the last call to changes().
var _last: Dictionary = {}


func _init(data: Dictionary) -> void:
	for obj: Dictionary in data["objectives"]:
		_objectives.append(obj.duplicate(true))
	for hint: Dictionary in data.get("hints", []):
		_hints[hint["reason"]] = hint["text"]


## The reason names a scenario hint may be keyed on: every ping fail reason and
## every SSH precondition an `ssh` objective can report.
static func hint_reasons() -> Array:
	var out: Array = PingResult.FailReason.keys()
	out.erase("NONE")
	for name: String in SshResult.FailReason.keys():
		if not name in ["NONE", "UNREACHABLE", "BAD_PASSWORD"]:
			out.append(name)
	for name: String in LeaseCheck.FailReason.keys():
		if name != "NONE":
			out.append(name)
	# ARP_BLOCKED is a ping reason too, and one hint serves both.
	for r: ArpResult.Reason in ArpResult.Reason.values():
		if not ArpResult.reason_name(r) in out and r != ArpResult.Reason.NONE:
			out.append(ArpResult.reason_name(r))
	return out


## Every objective's state right now, in file order.
func evaluate(sim: NetworkSim) -> Array[ObjectiveState]:
	var states: Array[ObjectiveState] = []
	for obj in _objectives:
		states.append(_evaluate_one(sim, obj))
	_apply_locks(states)
	return states


## The states whose `passed` differs from the previous call, in file order. Also
## remembers `states`, so call it once per evaluation.
func changes(states: Array[ObjectiveState]) -> Array[ObjectiveState]:
	var out: Array[ObjectiveState] = []
	for s in states:
		if _last.get(s.id, false) != s.passed:
			out.append(s)
		_last[s.id] = s.passed
	return out


## True when every objective that is not a bonus passes (there must be at
## least one). Bonus objectives never hold a mission back.
static func all_passed(states: Array[ObjectiveState]) -> bool:
	var required: int = 0
	for s in states:
		if s.bonus:
			continue
		required += 1
		if not s.passed:
			return false
	return required > 0


# --- one objective ---------------------------------------------------------------


func _evaluate_one(sim: NetworkSim, obj: Dictionary) -> ObjectiveState:
	var s := ObjectiveState.new()
	s.id = obj["id"]
	s.description = obj["description"]
	s.order = ScenarioFields.to_int(obj.get("order", 0))
	s.bonus = obj.get("bonus", false)  # a bool: the validator saw to that
	match obj["type"]:
		"ping":
			s.type = ObjectiveState.Type.PING
			_evaluate_ping(sim, obj, s)
		"report":
			s.type = ObjectiveState.Type.REPORT
			_evaluate_report(sim, obj, s)
		"vuln_patched":
			s.type = ObjectiveState.Type.VULN_PATCHED
			_evaluate_vuln_patched(sim, obj, s)
		"exploit_test":
			s.type = ObjectiveState.Type.EXPLOIT_TEST
			_evaluate_exploit_test(sim, obj, s)
		"ssh":
			s.type = ObjectiveState.Type.SSH
			_evaluate_ssh(sim, obj, s)
		"no_ping":
			s.type = ObjectiveState.Type.NO_PING
			_evaluate_no_ping(sim, obj, s)
		"dhcp_lease":
			s.type = ObjectiveState.Type.DHCP_LEASE
			_evaluate_dhcp_lease(sim, obj, s)
		"arp_entry":
			s.type = ObjectiveState.Type.ARP_ENTRY
			_evaluate_arp_entry(sim, obj, s)
		_:
			s.type = ObjectiveState.Type.CONFIG
			s.passed = _config_matches(sim.device_view(obj["device"]), _path_keys(obj["path"]), obj["equals"])
	return s


## Passes once the player has filed the right answer, and fails for good when the
## field runs out of attempts first. Reads the public ReportView, so the answer
## never leaves the report state.
func _evaluate_report(sim: NetworkSim, obj: Dictionary, s: ObjectiveState) -> void:
	var view: ReportView = sim.report_view()
	var field: String = obj["field"]
	s.passed = view.solved(field)
	if s.passed:
		return
	var left: int = view.attempts_left(field)
	# Out of attempts means the field can never be solved: this objective is lost.
	s.failed = left <= 0
	s.detail = "out of attempts" if s.failed else "%d attempt%s left" % [left, "" if left == 1 else "s"]


## Passes while the vuln's patch region holds an accepted fix. A save that isn't
## one says so; the editor shows the vuln's hint.
func _evaluate_vuln_patched(sim: NetworkSim, obj: Dictionary, s: ObjectiveState) -> void:
	s.passed = sim.vuln_patched(obj["device"], obj["vuln"])
	if not s.passed and sim.patch_rev(obj["device"], obj["vuln"]) > 0:
		s.detail = "the saved code is not an accepted fix yet"


## Reads the HTTP log for requests from `from` that `device` answered with
## `vuln`'s exploit (SPEC §7.3). `vulnerable` passes once any of them got the
## vulnerable response. `patched` passes only while the vuln is patched and the
## latest of them got the patched response at the vuln's current `patch_rev`, so
## a test from before the latest save never counts.
func _evaluate_exploit_test(sim: NetworkSim, obj: Dictionary, s: ObjectiveState) -> void:
	var device: String = obj["device"]
	var vuln: String = obj["vuln"]
	var tries: Array[HttpLogEntry] = []
	for e: HttpLogEntry in sim.http_log():
		if e.src_id == obj["from"] and e.dst_device == device and e.vuln_id == vuln:
			tries.append(e)
	if obj["expect"] == "vulnerable":
		s.passed = tries.any(func(e: HttpLogEntry) -> bool: return e.outcome == HttpResult.Outcome.VULNERABLE)
		# Fixing first leaves nothing to prove; say how to get back, or the player is stuck.
		if not s.passed and sim.vuln_patched(device, vuln):
			s.detail = ALREADY_FIXED_DETAIL
		return
	if not sim.vuln_patched(device, vuln):
		s.detail = "patch the code first"
		return
	if tries.is_empty():
		s.detail = "run the exploit again to prove the fix"
		return
	var latest: HttpLogEntry = tries.back()
	s.passed = latest.outcome == HttpResult.Outcome.PATCHED and latest.patch_rev == sim.patch_rev(device, vuln)
	if not s.passed:
		s.detail = "run the exploit again since your last save"


func _evaluate_ping(sim: NetworkSim, obj: Dictionary, s: ObjectiveState) -> void:
	var r: PingResult = sim.ping(obj["from"], obj["to_ip"])
	if not r.success:
		s.fail_reason = r.fail_reason
		s.hint = _hints.get(PingResult.reason_name(r.fail_reason), "")
		return
	var answered_by: String = r.hops.back() if not r.hops.is_empty() else ""
	var to_device: String = obj.get("to_device", "")
	if not to_device.is_empty() and answered_by != to_device:
		s.detail = "reached, but %s answered, not %s" % [answered_by, to_device]
		return
	var via: String = obj.get("via", "")
	if not via.is_empty() and not r.hops.has(via):
		s.detail = "reached, but not through %s" % via
		return
	s.passed = true


## Passes while the ping fails with exactly `expect_reason` (M5). A ping that
## still gets through says so, as does one whose request arrives and only the
## reply is lost (the source is not cut off); one that fails another way reports
## that reason and its hint, so a pulled cable or a shut port points at itself
## instead of passing. With `at`, the drop must also happen on that device, so a block
## somewhere else (an access list on the provider's router) does not count.
func _evaluate_no_ping(sim: NetworkSim, obj: Dictionary, s: ObjectiveState) -> void:
	var r: PingResult = sim.ping(obj["from"], obj["to_ip"])
	if r.success:
		s.detail = "still reachable"
		return
	var name: String = PingResult.reason_name(r.fail_reason)
	var at: String = obj.get("at", "")
	if name == str(obj["expect_reason"]) and (at.is_empty() or r.fail_at == at):
		s.passed = true
		return
	# The request still arrives (only the reply is lost), so nothing has cut the
	# source off: neither "blocked" nor the hint for the reply's failure (which
	# would point at fixing the return path) fits.
	if r.reply_failed:
		s.fail_reason = r.fail_reason
		s.detail = "still gets there; only the reply is lost"
		return
	if name == str(obj["expect_reason"]):
		s.detail = "blocked, but not at %s" % at
		return
	s.fail_reason = r.fail_reason
	s.hint = _hints.get(name, "")
	s.detail = "unreachable for another reason"


## Passes while `user` could log in over SSH (the password aside), on
## `to_device` when the objective names one. Otherwise it
## names the first missing precondition: an unreachable target reports the ping's
## reason and hint, like a `ping` objective; a missing piece of SSH setup says
## which piece on which device.
func _evaluate_ssh(sim: NetworkSim, obj: Dictionary, s: ObjectiveState) -> void:
	var r: SshResult = sim.ssh_check(obj["from"], obj["to_ip"], obj["user"])
	# With `to_device`, only that device's SSH counts: another device answering
	# for `to_ip` (a /32 on the near router, say) is named, not judged.
	var to_device: String = obj.get("to_device", "")
	if not to_device.is_empty() and not r.target_id.is_empty() and r.target_id != to_device:
		s.detail = "reached, but %s answered, not %s" % [r.target_id, to_device]
		return
	s.passed = r.ok
	if r.ok:
		return
	s.ssh_reason = r.reason
	if r.reason == SshResult.FailReason.UNREACHABLE:
		s.fail_reason = r.ping.fail_reason
		s.hint = _hints.get(PingResult.reason_name(r.ping.fail_reason), "")
		s.detail = "%s does not answer" % obj["to_ip"]
		return
	s.hint = _hints.get(SshResult.reason_name(r.reason), "")
	s.detail = ssh_detail(r.reason, r.target_id, obj["user"])


## Passes while `from` holds a lease from `server` and a renew right now would get
## that server again.
func _evaluate_dhcp_lease(sim: NetworkSim, obj: Dictionary, s: ObjectiveState) -> void:
	var r: LeaseCheck = sim.lease_check(obj["from"], obj["server"])
	s.passed = r.ok
	if r.ok:
		return
	s.lease_reason = r.reason
	s.hint = _hints.get(LeaseCheck.reason_name(r.reason), "")
	s.detail = lease_detail(r, obj["from"], obj["server"])


## Passes while `from`, asking for `to`'s address, is answered by `to` itself.
func _evaluate_arp_entry(sim: NetworkSim, obj: Dictionary, s: ObjectiveState) -> void:
	var r: ArpResult = sim.arp_check(obj["from"], obj["to"])
	s.passed = r.ok
	if r.ok:
		return
	s.arp_reason = r.reason
	s.hint = _hints.get(ArpResult.reason_name(r.reason), "")
	s.detail = arp_detail(r.reason, obj["from"], obj["to"])


## It never names who answers instead: finding that out is the player's job.
static func arp_detail(reason: ArpResult.Reason, from: String, to: String) -> String:
	match reason:
		ArpResult.Reason.SPOOFED:
			return "%s's ARP for %s gets the wrong MAC" % [from, to]
		ArpResult.Reason.BLOCKED:
			return "a switch drops the ARP between %s and %s" % [from, to]
		ArpResult.Reason.NO_ANSWER:
			return "%s gets no ARP answer for %s" % [from, to]
	return ""


## The status line for a lease that doesn't count. It never says that
## another server answers, or which: finding that out is the player's job.
static func lease_detail(r: LeaseCheck, from: String, server: String) -> String:
	match r.reason:
		LeaseCheck.FailReason.DHCP_BLOCKED:
			return "a switch drops %s's offers" % server
		LeaseCheck.FailReason.DHCP_WRONG_SERVER:
			return "a renew now would not get it from %s" % server
		LeaseCheck.FailReason.DHCP_STALE_LEASE:
			return "%s has not renewed its address yet" % from
		LeaseCheck.FailReason.DHCP_NO_SERVER:
			match r.problem:
				DhcpResult.Reason.MEDIA_DISCONNECTED:
					return "%s is not connected" % from
				DhcpResult.Reason.NOT_DHCP:
					return "%s has a static address" % from
			return "no DHCP server answers %s" % from
	return ""


## What is missing, by name, for the objective's status line.
static func ssh_detail(reason: SshResult.FailReason, target: String, user: String) -> String:
	match reason:
		SshResult.FailReason.NOT_SSH_SERVER:
			return "%s answers, but it is not a router or switch" % target
		SshResult.FailReason.DEFAULT_HOSTNAME:
			return "%s still has its factory hostname" % target
		SshResult.FailReason.NO_DOMAIN_NAME:
			return "%s has no domain name" % target
		SshResult.FailReason.NO_RSA_KEY:
			return "%s has no RSA key" % target
		SshResult.FailReason.NO_SSH_TRANSPORT:
			return "%s's vty lines don't accept SSH" % target
		SshResult.FailReason.NO_LOGIN_LOCAL:
			return "%s's vty lines don't check local users" % target
		SshResult.FailReason.UNKNOWN_USER:
			return '%s has no user "%s"' % [target, user]
	return ""


## An ordered objective is locked while any objective with a lower `order` has
## not passed. Lower ones are settled first, so a locked objective (never passed)
## keeps everything above it locked too. Unordered objectives are never locked.
func _apply_locks(states: Array[ObjectiveState]) -> void:
	var ordered: Array[ObjectiveState] = []
	ordered.assign(states.filter(func(s: ObjectiveState) -> bool: return s.order > 0))
	ordered.sort_custom(func(a: ObjectiveState, b: ObjectiveState) -> bool: return a.order < b.order)
	for s in ordered:
		for lower in ordered:
			if lower.order >= s.order:
				break
			# A bonus may wait for earlier steps, but never holds one back: the
			# mission must be able to end without it.
			if not lower.passed and not lower.bonus:
				s.locked = true
				s.passed = false
				s.fail_reason = PingResult.FailReason.NONE
				s.ssh_reason = SshResult.FailReason.NONE
				s.lease_reason = LeaseCheck.FailReason.NONE
				s.arp_reason = ArpResult.Reason.NONE
				s.hint = ""
				s.detail = LOCKED_DETAIL
				break


# --- config objectives -----------------------------------------------------------


func _path_keys(path: Variant) -> Array[String]:
	var keys: Array[String] = []
	if path is String:
		keys.append(path)
	else:
		keys.assign(path)
	return keys


func _config_matches(view: DeviceView, keys: Array[String], equals: Variant) -> bool:
	if keys[0] == "interfaces" and keys.size() == 2:
		return _interface_matches(view.interface(keys[1]), equals)
	return _same(_read(view, keys), equals)


## `equals` null means the interface doesn't exist; an object means every key in
## it must match (each value may be null for "not set").
func _interface_matches(iface: Dictionary, equals: Variant) -> bool:
	if equals == null:
		return iface.is_empty()
	if iface.is_empty():
		return false
	var wanted: Dictionary = equals
	for field: String in wanted:
		if not _same(_field(iface, field), wanted[field]):
			return false
	return true


## The leaf a path points at, with "not set" and "doesn't exist" as null.
func _read(view: DeviceView, keys: Array[String]) -> Variant:
	match keys[0]:
		"hostname":
			return view.hostname()
		"interfaces":
			var iface: Dictionary = view.interface(keys[1])
			return null if iface.is_empty() else _field(iface, keys[2])
		"vlans":
			return view.vlans().get(ScenarioFields.parse_vlan_key(keys[1]))
		"dhcp_snooping":
			return view.dhcp_snooping()[keys[1]]
		"arp_inspection":
			return view.arp_inspection()[keys[1]]
		"gateway":
			return _blank_as_null(view.gateway())
		"locked":
			return view.locked()
		_:
			# Hosts and servers: ip and mask live on their one interface.
			var nic: Dictionary = view.interface(view.interface_names()[0])
			return _blank_as_null(nic[keys[0]])


func _field(iface: Dictionary, field: String) -> Variant:
	match field:
		"admin_up", "access_vlan":
			return iface[field]
		"ip", "mask":
			return _blank_as_null(iface[field])
		"dot1q_vlan", "acl_in", "acl_out":
			return null if int(iface[field]) == 0 else iface[field]
		"mode":
			return "trunk" if iface["mode"] == Interface.Mode.TRUNK else "access"
		"trunk_allowed":
			return null if iface["trunk_allowed_all"] else iface["trunk_allowed"]
	return null


func _blank_as_null(text: String) -> Variant:
	return null if text.is_empty() else text


## JSON numbers arrive as floats, so numbers compare as integers. Lists (of VLANs,
## or of port names in any spelling) compare as sets.
func _same(actual: Variant, expected: Variant) -> bool:
	var actual_nil: bool = typeof(actual) == TYPE_NIL
	var expected_nil: bool = typeof(expected) == TYPE_NIL
	if actual_nil or expected_nil:
		return actual_nil and expected_nil
	if expected is Array:
		return actual is Array and _as_set(actual) == _as_set(expected)
	if expected is int or expected is float:
		return (actual is int or actual is float) and ScenarioFields.to_int(actual) == ScenarioFields.to_int(expected)
	if expected is bool:
		return actual is bool and actual == expected
	return actual is String and actual == expected


func _as_set(list: Array) -> Array:
	var out: Array = []
	for v: Variant in list:
		out.append(IfName.normalize(v) if v is String else ScenarioFields.to_int(v))
	out.sort()
	return out
