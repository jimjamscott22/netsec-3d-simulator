class_name ScenarioValidator
extends RefCounted
## Checks a parsed scenario against the schema (references/scenario-schema.md)
## before anything is built. Pure data in, a list of "<json path>: <problem>"
## strings out: empty means valid. Every problem is reported, not just the
## first, and a mistake is reported once: if a device's model is bad, its
## interfaces are not also flagged. Keys and objective types that belong to a
## later milestone are named as such instead of being called unknown.

const SCHEMA_VERSION: int = 1

const TOP_LEVEL_KEYS: Array[String] = [
	"schema_version", "id", "sequence", "title", "briefing", "devices", "links",
	"spare_cables", "reserved_ports", "logs", "report", "objectives", "hints", "debrief",
	"solution",
]

const DEVICE_KEYS: Array[String] = ["id", "type", "model", "hostname", "rack", "slot", "desk", "config"]
const TYPE_KINDS: Dictionary = {
	"router": Device.Kind.ROUTER,
	"switch": Device.Kind.SWITCH,
	"host": Device.Kind.HOST,
	"server": Device.Kind.SERVER,
}
const FUTURE_NET_CONFIG: Dictionary = {"users": "M4", "domain_name": "M4", "lines": "M4"}
const SERVER_KEYS: Array[String] = ["files", "services", "vulns"]
const SERVICE_KEYS: Array[String] = ["id", "port", "root"]
const VULN_KEYS: Array[String] = [
	"id", "kind", "service", "route", "region", "accept", "accept_fixtures", "reject_fixtures",
	"hint", "exploit", "explain", "learn_more",
]
const VULN_OPTIONAL_KEYS: Array[String] = ["reject_fixtures", "explain", "learn_more"]
const LEARN_MORE_KEYS: Array[String] = ["label", "url"]
const VULN_KINDS: Array[String] = ["sqli", "xss"]
const REGION_KEYS: Array[String] = ["file", "first_line", "last_line"]
const EXPLOIT_KEYS: Array[String] = ["param", "payload", "vulnerable_body", "patched_body"]

const LINK_KEYS: Array[String] = ["a", "b", "locked"]
const OBJECTIVE_COMMON_KEYS: Array[String] = ["id", "type", "description", "order", "bonus"]
const OBJECTIVE_PARAMS: Dictionary = {
	"ping": ["from", "to_ip", "to_device", "via"],
	"config": ["device", "path", "equals"],
	"report": ["field", "equals"],
	"vuln_patched": ["device", "vuln"],
	"exploit_test": ["from", "device", "vuln", "expect"],
	"ssh": ["from", "to_ip", "user", "to_device"],
	"no_ping": ["from", "to_ip", "expect_reason", "at"],
	"dhcp_lease": ["from", "server"],
	"arp_entry": ["from", "to"],
}
## Objective types a later milestone brings, with that milestone (none now).
const FUTURE_OBJECTIVES: Dictionary = {}
const EXPLOIT_EXPECTS: Array[String] = ["vulnerable", "patched"]
const LOG_KEYS: Array[String] = ["source", "file", "lines"]
const LOG_LINE_KEYS: Array[String] = ["t", "text", "src_ip", "geo"]
const REPORT_KEYS: Array[String] = ["fields", "max_attempts"]
const REPORT_FIELD_KEYS: Array[String] = ["id", "label", "kind", "options", "evidence"]
const REPORT_KINDS: Array[String] = ["ipv4", "choice", "text"]
const EVIDENCE_KEYS: Array[String] = ["source", "file", "line"]
const ROUTE_KEYS: Array[String] = ["network", "mask", "next_hop"]
const DHCP_POOL_FIELDS: Dictionary = {
	"name": ScenarioFields.Kind.NAME,
	"network": ScenarioFields.Kind.IPV4,
	"mask": ScenarioFields.Kind.MASK,
	"default_router": ScenarioFields.Kind.IPV4,
	"answers_first": ScenarioFields.Kind.BOOL,
}
const DHCP_RANGE_KEYS: Array[String] = ["from", "to"]
const ACL_ENTRY_KEYS: Array[String] = ["action", "source", "wildcard"]
const ACL_ACTIONS: Array[String] = ["permit", "deny"]
## `config` paths under a switch's `dhcp_snooping`.
const SNOOPING_PATHS: Array[String] = ["enabled", "vlans", "trusted_ports"]
## `config` paths under a switch's `arp_inspection`, and the keys of its
## starting `dhcp_snooping`.
const ARP_PATHS: Array[String] = ["vlans", "trusted_ports"]
const SNOOPING_CONFIG_KEYS: Array[String] = ["vlans", "trusted_ports"]
const HOST_CONFIG_PATHS: Array[String] = ["hostname", "ip", "mask", "gateway", "locked"]
const STEP_KINDS: String = 'a step has either "device" with one of "commands", "patch" or "http", "link", or "report"'
const DEVICE_STEP_ACTIONS: Array[String] = ["commands", "patch", "http"]

static var _plain_key: RegEx = _compile("^[A-Za-z_][A-Za-z0-9_]*$")
static var _scenario_id: RegEx = _compile("^[a-z][a-z0-9_]*$")
static var _device_id: RegEx = _compile("^[A-Za-z0-9][A-Za-z0-9_-]*$")
# \z, not $: PCRE's $ also matches before a trailing newline.
static var _log_path: RegEx = _compile("^(/[^\\s/]+)+\\z")
static var _geo_code: RegEx = _compile("^[A-Z]{2}\\z")
static var _route: RegEx = _compile("^/[^\\s?#]*\\z")

var _errors: Array[String] = []
## device id -> {type, model}; either is "" when that field was itself invalid.
var _devices: Dictionary = {}
var _reserved: Dictionary = {}  # canonical port -> true
var _start_ports: Dictionary = {}  # canonical port -> index of the link using it
## "<source>:<file>" -> line count (-1 when that log's `lines` is itself invalid),
## for every declared log. The first of a repeated pair defines it.
var _log_lines: Dictionary = {}
## source device id -> {file path -> index of the log entry}, for the server
## shell's file tree: a path can't be both a file and a directory.
var _log_paths: Dictionary = {}
## server device id -> {source file path -> its JSON path}, for every valid
## path, so a source file can be checked against that server's logs.
var _source_paths: Dictionary = {}
## server device id -> {vuln id -> true}, for `vuln_patched` and `exploit_test`
## objectives. A server whose `vulns` list is malformed (or has an entry whose
## id is invalid) is in `_server_vulns_broken`, so a vuln an objective names is
## then not flagged as unknown: it may be the broken one.
var _server_vulns: Dictionary = {}
var _server_vulns_broken: Dictionary = {}
## True once a log entry's own `source` or `file` is invalid. Evidence that then
## matches no log may have meant that one, so it is not flagged on top of it.
var _log_identity_broken: bool = false
## report field id -> {kind, options, path} for every well-formed field.
var _report_fields: Dictionary = {}
## False once anything about the report's field list is malformed. A `report`
## objective naming a field that is not in the list is then not flagged, since
## the field may be the malformed one.
var _report_fields_ok: bool = true
## report field id -> path of the `report` objective that checks it.
var _report_objective_at: Dictionary = {}
## False once a `report` objective's `field` could not be matched to a field. The
## field it meant is then not also reported as unchecked.
var _report_objectives_ok: bool = true


static func _compile(pattern: String) -> RegEx:
	var re := RegEx.new()
	re.compile(pattern)
	return re


## `file_id` is the file's base name; when given, `id` must equal it.
static func validate(data: Variant, file_id: String = "") -> Array[String]:
	var v := ScenarioValidator.new()
	v._check_root(data, file_id)
	return v._errors


# --- helpers ---------------------------------------------------------------------


func _err(path: String, message: String) -> void:
	_errors.append("%s: %s" % [path, message])


func _key(path: String, key: String) -> String:
	var part: String = ".%s" % key if _plain_key.search(key) != null else '["%s"]' % key
	return part.trim_prefix(".") if path.is_empty() else path + part


func _type_name(value: Variant) -> String:
	return type_string(typeof(value))


## Reports and returns false unless `value` is a JSON object.
func _expect_dict(value: Variant, path: String) -> bool:
	if value is Dictionary:
		return true
	_err(path, "must be an object")
	return false


func _expect_array(value: Variant, path: String) -> bool:
	if value is Array:
		return true
	_err(path, "must be an array")
	return false


func _expect_string(value: Variant, path: String) -> bool:
	if value is String and not (value as String).is_empty():
		return true
	_err(path, "must be a non-empty string")
	return false


func _expect_int(value: Variant, path: String, minimum: int) -> bool:
	if ScenarioFields.is_int(value) and ScenarioFields.to_int(value) >= minimum:
		return true
	_err(path, "must be an integer of at least %d" % minimum)
	return false


## Flags every key not in `allowed`; `future` keys are named by milestone.
func _check_keys(obj: Dictionary, path: String, allowed: Array, future: Dictionary = {}) -> void:
	for k: Variant in obj:
		var name: String = str(k)
		if allowed.has(name):
			continue
		if future.has(name):
			_err(_key(path, name), "is not supported yet (arrives in %s)" % future[name])
		else:
			_err(_key(path, name), "unknown key")


## Checks a required field exists; reports "required" if not.
func _need(obj: Dictionary, key: String, path: String) -> bool:
	if obj.has(key):
		return true
	_err(_key(path, key), "required")
	return false


# --- top level -------------------------------------------------------------------


func _check_root(data: Variant, file_id: String) -> void:
	if not data is Dictionary:
		_err("$", "a scenario must be a JSON object")
		return
	var d: Dictionary = data
	_check_schema_version(d)
	_check_id(d, file_id)
	if _need(d, "sequence", ""):
		_expect_int(d["sequence"], "sequence", 1)
	for key in ["title", "briefing"]:
		if _need(d, key, ""):
			_expect_string(d[key], key)
	_check_devices(d)
	_check_reserved_ports(d)
	_check_links(d)
	if d.has("spare_cables"):
		_expect_int(d["spare_cables"], "spare_cables", 0)
	_check_logs(d)
	_check_source_paths_against_logs()
	_check_report(d)
	_check_objectives(d)
	_check_every_report_field_is_checked()
	_check_hints(d)
	if d.has("debrief"):
		_expect_string(d["debrief"], "debrief")
	_check_solution(d)
	_check_keys(d, "", TOP_LEVEL_KEYS)


func _check_schema_version(d: Dictionary) -> void:
	if not _need(d, "schema_version", ""):
		return
	var v: Variant = d["schema_version"]
	if not ScenarioFields.is_int(v) or ScenarioFields.to_int(v) != SCHEMA_VERSION:
		_err("schema_version", "must be %d" % SCHEMA_VERSION)


func _check_id(d: Dictionary, file_id: String) -> void:
	if not _need(d, "id", ""):
		return
	var v: Variant = d["id"]
	if not v is String or _scenario_id.search(v) == null:
		_err("id", "must be snake_case (lowercase letters, digits and underscores, starting with a letter)")
	elif not file_id.is_empty() and v != file_id:
		_err("id", 'must match the file name "%s"' % file_id)


# --- devices ---------------------------------------------------------------------


func _check_devices(d: Dictionary) -> void:
	if not _need(d, "devices", ""):
		return
	if not _expect_array(d["devices"], "devices"):
		return
	var list: Array = d["devices"]
	if list.is_empty():
		_err("devices", "needs at least one device")
		return
	var placements: Dictionary = {}  # "rack_a/3" or "desk_1" -> device id
	for i in list.size():
		_check_device(list[i], "devices[%d]" % i, placements)
	# Once every device is known.
	for i in list.size():
		_check_arp_spoof(list[i], "devices[%d]" % i)


func _check_device(entry: Variant, path: String, placements: Dictionary) -> void:
	if not _expect_dict(entry, path):
		return
	var dev: Dictionary = entry
	_check_keys(dev, path, DEVICE_KEYS)
	var id: String = _check_device_id(dev, path)
	var type: String = _check_device_type(dev, path)
	var model: String = _check_device_model(dev, path, type)
	if not id.is_empty():
		var cfg: Variant = dev.get("config")
		_devices[id] = {
			"type": type, "model": model,
			"dhcp": cfg is Dictionary and cfg.get("dhcp") is bool and cfg["dhcp"],
			"dhcp_pool": cfg is Dictionary and cfg.has("dhcp_pool"),
		}
	if dev.has("hostname"):
		var hn: String = _hostname_problem(dev["hostname"])
		if not hn.is_empty():
			_err(_key(path, "hostname"), "must " + hn)
	_check_placement(dev, path, type, id, placements)
	if dev.has("config"):
		_check_device_config(dev["config"], _key(path, "config"), type, model, id)


func _hostname_problem(value: Variant) -> String:
	return ScenarioFields.check_value(ScenarioFields.Kind.NAME, value)


## Returns the id if it is valid and not a repeat, else "".
func _check_device_id(dev: Dictionary, path: String) -> String:
	if not _need(dev, "id", path):
		return ""
	var v: Variant = dev["id"]
	var p: String = _key(path, "id")
	if not v is String or _device_id.search(v) == null:
		_err(p, "must be letters, digits, '-' or '_' (no spaces or ':')")
		return ""
	if _devices.has(v):
		_err(p, 'duplicate device id "%s"' % v)
		return ""
	return v


func _check_device_type(dev: Dictionary, path: String) -> String:
	if not _need(dev, "type", path):
		return ""
	var v: Variant = dev["type"]
	if not v is String or not TYPE_KINDS.has(v):
		_err(_key(path, "type"), "must be one of router, switch, host, server")
		return ""
	return v


func _check_device_model(dev: Dictionary, path: String, type: String) -> String:
	if not _need(dev, "model", path):
		return ""
	var v: Variant = dev["model"]
	var p: String = _key(path, "model")
	if not v is String or not DeviceModels.has_model(v):
		_err(p, "unknown model %s" % (('"%s"' % v) if v is String else _type_name(v)))
		return ""
	if not type.is_empty() and DeviceModels.kind_of(v) != TYPE_KINDS[type]:
		_err(p, 'model "%s" is not a %s' % [v, type])
		return ""
	return v


## Hosts sit at a desk; everything else is racked.
func _check_placement(dev: Dictionary, path: String, type: String, id: String, placements: Dictionary) -> void:
	var racked: bool = type != "host"
	if type.is_empty():
		return
	var spot: String = ""
	if racked:
		if dev.has("desk"):
			_err(_key(path, "desk"), "only hosts use desk; racked devices use rack and slot")
		var rack_ok: bool = _need(dev, "rack", path) and _expect_string(dev["rack"], _key(path, "rack"))
		var slot_ok: bool = _need(dev, "slot", path) and _expect_int(dev["slot"], _key(path, "slot"), 1)
		if rack_ok and slot_ok:
			spot = "%s/%d" % [dev["rack"], ScenarioFields.to_int(dev["slot"])]
	else:
		for key in ["rack", "slot"]:
			if dev.has(key):
				_err(_key(path, key), "hosts use desk, not rack and slot")
		if _need(dev, "desk", path) and _expect_string(dev["desk"], _key(path, "desk")):
			spot = str(dev["desk"])
	if spot.is_empty() or id.is_empty():
		return
	if placements.has(spot):
		_err(path, 'same spot as "%s" (%s)' % [placements[spot], spot])
	else:
		placements[spot] = id


# --- device config ---------------------------------------------------------------


## `id` is "" when the device's own id is invalid.
func _check_device_config(value: Variant, path: String, type: String, model: String, id: String) -> void:
	if not _expect_dict(value, path):
		if type == "server":
			_server_vulns_broken[id] = true
		return
	var cfg: Dictionary = value
	match type:
		"router", "switch":
			_check_net_config(cfg, path, type, model)
		"host", "server":
			_check_host_config(cfg, path, type)
			if type == "server":
				_check_server_config(cfg, path, id)


func _check_net_config(cfg: Dictionary, path: String, type: String, model: String) -> void:
	_check_keys(cfg, path, ["interfaces", "enable_secret", "console_password", "vlans", "routes", "acls", "dhcp_pool", "dhcp_snooping"], FUTURE_NET_CONFIG)
	for key: String in (["routes", "acls", "dhcp_pool"] if type == "switch" else ["vlans", "dhcp_snooping"]):
		if cfg.has(key):
			_err(_key(path, key), "only %s have %s" % [("switches" if key in ["vlans", "dhcp_snooping"] else "routers"), key])
	if cfg.has("enable_secret"):
		var bad: String = ScenarioFields.check_value(ScenarioFields.Kind.STRING, cfg["enable_secret"])
		if not bad.is_empty():
			_err(_key(path, "enable_secret"), "must " + bad)
	if cfg.has("console_password"):
		var bad: String = ScenarioFields.check_value(ScenarioFields.Kind.NAME, cfg["console_password"])
		if not bad.is_empty():
			_err(_key(path, "console_password"), "must " + bad)
	if cfg.has("interfaces"):
		_check_interfaces(cfg["interfaces"], _key(path, "interfaces"), type, model)
	if type == "switch" and cfg.has("dhcp_snooping"):
		_check_snooping_config(cfg["dhcp_snooping"], _key(path, "dhcp_snooping"), model)
	if type == "switch" and cfg.has("vlans"):
		_check_vlans(cfg["vlans"], _key(path, "vlans"))
	if type == "router" and cfg.has("routes"):
		_check_routes(cfg["routes"], _key(path, "routes"))
	if type == "router" and cfg.has("dhcp_pool"):
		_check_dhcp_pool(cfg["dhcp_pool"], _key(path, "dhcp_pool"), cfg.get("interfaces", {}))
	if type == "router":
		var lists: Dictionary = {}
		if cfg.has("acls"):
			lists = _check_acls(cfg["acls"], _key(path, "acls"))
		if cfg.get("interfaces") is Dictionary:
			_check_access_groups(cfg["interfaces"], _key(path, "interfaces"), lists)


## Standard ACLs a router starts with: `{"<1-99>": [entry, ...]}`, each entry
## `{action: "permit"|"deny", source: "<ipv4>"|"any", wildcard?: "<ipv4>"}`
## (no wildcard means one host). Returns the numbers seen, valid or not.
func _check_acls(value: Variant, path: String) -> Dictionary:
	var numbers: Dictionary = {}
	if not _expect_dict(value, path):
		return numbers
	for k: Variant in value:
		var p: String = _key(path, str(k))
		var n: int = ScenarioFields.parse_acl_key(str(k))
		if n == -1:
			_err(p, "standard access lists are numbered 1 to 99")
			continue
		numbers[n] = true
		if not _expect_array(value[k], p):
			continue
		var entries: Array = value[k]
		if entries.is_empty():
			_err(p, "needs at least one entry")
		for i in entries.size():
			_check_acl_entry(entries[i], "%s[%d]" % [p, i])
	return numbers


func _check_acl_entry(value: Variant, path: String) -> void:
	if not _expect_dict(value, path):
		return
	var entry: Dictionary = value
	_check_keys(entry, path, ACL_ENTRY_KEYS)
	if _need(entry, "action", path):
		var action: Variant = entry["action"]
		if not action is String or not ACL_ACTIONS.has(action):
			_err(_key(path, "action"), 'must be "permit" or "deny"')
	var any: bool = false
	if _need(entry, "source", path):
		var source: Variant = entry["source"]
		any = source is String and source == "any"
		if not any:
			var bad: String = ScenarioFields.check_value(ScenarioFields.Kind.IPV4, source)
			if not bad.is_empty():
				_err(_key(path, "source"), 'must be "any" or ' + bad.trim_prefix("be "))
	if entry.has("wildcard"):
		if any:
			_err(_key(path, "wildcard"), 'not used with "any"')
		else:
			var bad: String = ScenarioFields.check_value(ScenarioFields.Kind.IPV4, entry["wildcard"])
			if not bad.is_empty():
				_err(_key(path, "wildcard"), "must be a wildcard mask such as 0.0.0.255")


## An interface's `acl_in`/`acl_out` must name one of the router's `acls`.
func _check_access_groups(interfaces: Dictionary, path: String, lists: Dictionary) -> void:
	for k: Variant in interfaces:
		var fields: Variant = interfaces[k]
		if not fields is Dictionary:
			continue
		for key: String in ["acl_in", "acl_out"]:
			var v: Variant = (fields as Dictionary).get(key)
			if v == null or not ScenarioFields.check_value(ScenarioFields.Kind.ACL_NUMBER, v).is_empty():
				continue  # absent, or already reported as a bad number
			if not lists.has(ScenarioFields.to_int(v)):
				_err(_key(_key(path, str(k)), key), 'access list %d is not in "acls"' % ScenarioFields.to_int(v))


func _check_interfaces(value: Variant, path: String, type: String, model: String) -> void:
	if not _expect_dict(value, path):
		return
	var seen: Dictionary = {}  # canonical name -> the key as written
	for k: Variant in value:
		var written: String = str(k)
		var p: String = _key(path, written)
		var canonical: String = IfName.normalize(written)
		if canonical.is_empty():
			_err(p, 'invalid interface name "%s"' % written)
			continue
		if seen.has(canonical):
			_err(p, 'same interface as "%s"' % seen[canonical])
			continue
		seen[canonical] = written
		var problem: String = _interface_problem(canonical, type, model)
		if not problem.is_empty():
			_err(p, problem)
			continue
		var fields: Variant = value[k]
		if _expect_dict(fields, p):
			_check_interface_fields(fields, p, type, IfName.is_subinterface(canonical))


## "" when `canonical` can exist on this device (a router may also have
## subinterfaces of its real ports); otherwise why not. A device with an
## unknown model is not checked.
func _interface_problem(canonical: String, type: String, model: String) -> String:
	var sub: bool = IfName.is_subinterface(canonical)
	if sub and type != "router":
		return "subinterfaces exist only on routers"
	if model.is_empty():
		return ""
	var real: String = IfName.parent_of(canonical) if sub else canonical
	if DeviceModels.interface_names(model).has(real):
		return ""
	return 'unknown interface "%s" for model %s' % [canonical, model]


func _check_interface_fields(fields: Dictionary, path: String, type: String, is_sub: bool) -> void:
	var table: Dictionary = ScenarioFields.ROUTER_INTERFACE_FIELDS if type == "router" else ScenarioFields.SWITCH_INTERFACE_FIELDS
	for k: Variant in fields:
		var name: String = str(k)
		var p: String = _key(path, name)
		if not table.has(name):
			_err(p, "unknown key" if not _field_of_other_type(name, type) else "not valid on a %s interface" % type)
		elif name == "dot1q_vlan" and not is_sub:
			_err(p, "only subinterfaces have dot1q_vlan")
		else:
			var bad: String = ScenarioFields.check_value(table[name], fields[k])
			if not bad.is_empty():
				_err(p, "must " + bad)
	if type == "router" and fields.has("ip") != fields.has("mask"):
		_err(path, "ip and mask must be given together")


func _field_of_other_type(name: String, type: String) -> bool:
	var other: Dictionary = ScenarioFields.SWITCH_INTERFACE_FIELDS if type == "router" else ScenarioFields.ROUTER_INTERFACE_FIELDS
	return other.has(name)


## A switch that starts with DHCP snooping on: `{vlans, trusted_ports}` (M7),
## checked like the `config` paths of the same names.
func _check_snooping_config(value: Variant, path: String, model: String) -> void:
	if not _expect_dict(value, path):
		return
	var entry: Dictionary = value
	_check_keys(entry, path, SNOOPING_CONFIG_KEYS)
	for key in SNOOPING_CONFIG_KEYS:
		if _need(entry, key, path):
			_check_snooping_equals(entry[key], _key(path, key), {"kind": "snooping_" + key, "model": model})


func _check_vlans(value: Variant, path: String) -> void:
	if not _expect_dict(value, path):
		return
	for k: Variant in value:
		var p: String = _key(path, str(k))
		if ScenarioFields.parse_vlan_key(str(k)) == -1:
			_err(p, "VLAN ids are numbers from 1 to 4094")
			continue
		var bad: String = ScenarioFields.check_value(ScenarioFields.Kind.NAME, value[k])
		if not bad.is_empty():
			_err(p, "name must " + bad)


func _check_routes(value: Variant, path: String) -> void:
	if not _expect_array(value, path):
		return
	var routes: Array = value
	for i in routes.size():
		var p: String = "%s[%d]" % [path, i]
		if not _expect_dict(routes[i], p):
			continue
		var route: Dictionary = routes[i]
		_check_keys(route, p, ROUTE_KEYS)
		var good: Dictionary = {}
		for key in ROUTE_KEYS:
			if not _need(route, key, p):
				continue
			var kind: ScenarioFields.Kind = ScenarioFields.Kind.MASK if key == "mask" else ScenarioFields.Kind.IPV4
			var bad: String = ScenarioFields.check_value(kind, route[key])
			if bad.is_empty():
				good[key] = route[key]
			else:
				_err(_key(p, key), "must " + bad)
		if good.has("network") and good.has("mask"):
			var net: int = IPv4.parse(good["network"])
			var mask: int = IPv4.parse_mask(good["mask"])
			if IPv4.network(net, mask) != net:
				_err(_key(p, "network"), "%s is not a network address for mask %s" % [good["network"], good["mask"]])


## A router's DHCP pool: `{name, network, mask, default_router, excluded?:
## [{from, to}], answers_first?}`. One of its `interfaces` must be on that network.
func _check_dhcp_pool(value: Variant, path: String, interfaces: Variant) -> void:
	if not _expect_dict(value, path):
		return
	var pool: Dictionary = value
	_check_keys(pool, path, DHCP_POOL_FIELDS.keys() + ["excluded"])
	var good: Dictionary = {}
	for key: String in DHCP_POOL_FIELDS:
		if not pool.has(key) and key == "answers_first":
			continue
		if not _need(pool, key, path):
			continue
		var bad: String = ScenarioFields.check_value(DHCP_POOL_FIELDS[key], pool[key])
		if bad.is_empty():
			good[key] = pool[key]
		else:
			_err(_key(path, key), "must " + bad)
	var net: int = IPv4.INVALID  # INVALID while the network itself is wrong
	var mask: int = IPv4.INVALID
	if good.has("network") and good.has("mask"):
		net = IPv4.parse(good["network"])
		mask = IPv4.parse_mask(good["mask"])
		if IPv4.network(net, mask) != net:
			_err(_key(path, "network"), "%s is not a network address for mask %s" % [good["network"], good["mask"]])
			net = IPv4.INVALID
		elif IPv4.mask_to_prefix(mask) > 30:
			_err(_key(path, "mask"), "leaves no addresses for hosts")
			net = IPv4.INVALID
	if net != IPv4.INVALID:
		if good.has("default_router") and not IPv4.same_subnet(IPv4.parse(good["default_router"]), net, mask):
			_err(_key(path, "default_router"), "must be inside the pool's network")
		if interfaces is Dictionary and not _has_interface_in(interfaces, net, mask):
			_err(path, "no interface of this router has an address in %s %s" % [good["network"], good["mask"]])
	if pool.has("excluded") and _expect_array(pool["excluded"], _key(path, "excluded")):
		var ranges: Array = pool["excluded"]
		for i in ranges.size():
			_check_dhcp_range(ranges[i], "%s[%d]" % [_key(path, "excluded"), i], net, mask)


func _check_dhcp_range(value: Variant, path: String, net: int, mask: int) -> void:
	if not _expect_dict(value, path):
		return
	var entry: Dictionary = value
	_check_keys(entry, path, DHCP_RANGE_KEYS)
	var ends: Array[int] = []
	for key in DHCP_RANGE_KEYS:
		if not _need(entry, key, path):
			continue
		var bad: String = ScenarioFields.check_value(ScenarioFields.Kind.IPV4, entry[key])
		if not bad.is_empty():
			_err(_key(path, key), "must " + bad)
			continue
		var addr: int = IPv4.parse(entry[key])
		if net != IPv4.INVALID and not IPv4.same_subnet(addr, net, mask):
			_err(_key(path, key), "must be inside the pool's network")
			continue
		ends.append(addr)
	if ends.size() == 2 and ends[0] > ends[1]:
		_err(path, "from must not be after to")


func _has_interface_in(interfaces: Dictionary, net: int, mask: int) -> bool:
	for fields: Variant in interfaces.values():
		if not fields is Dictionary or not fields.get("ip") is String or not fields.get("mask") is String:
			continue
		if IPv4.parse_mask(fields["mask"]) == mask and IPv4.is_valid(fields["ip"]) \
				and IPv4.same_subnet(IPv4.parse(fields["ip"]), net, mask):
			return true
	return false


func _check_host_config(cfg: Dictionary, path: String, type: String) -> void:
	_check_keys(cfg, path, ScenarioFields.HOST_FIELDS.keys() + SERVER_KEYS + ["arp_spoof"])
	if type != "server":
		for key in SERVER_KEYS:
			if cfg.has(key):
				_err(_key(path, key), "only servers have %s" % key)
	for k: Variant in cfg:
		var name: String = str(k)
		if ScenarioFields.HOST_FIELDS.has(name):
			var bad: String = ScenarioFields.check_value(ScenarioFields.HOST_FIELDS[name], cfg[k])
			if not bad.is_empty():
				_err(_key(path, name), "must " + bad)
	if cfg.has("ip") != cfg.has("mask"):
		_err(path, "ip and mask must be given together")
	if cfg.get("dhcp") is bool and cfg["dhcp"]:
		for key: String in ["ip", "mask", "gateway"]:
			if cfg.has(key):
				_err(_key(path, key), "a dhcp host gets this from its lease")


# --- server files, services and vulns (M3) ---------------------------------------


func _check_server_config(cfg: Dictionary, path: String, id: String) -> void:
	var files: Variant = _check_source_files(cfg, path, id)
	var services: Variant = _check_services(cfg, path)
	if not id.is_empty():
		_server_vulns[id] = {}
	if cfg.has("vulns"):
		_check_vulns(cfg["vulns"], _key(path, "vulns"), files, services, id)


## Each valid path -> its text, or null when the text itself is invalid. Returns
## null when `files` is not an object, so a vuln's region file is then not checked.
func _check_source_files(cfg: Dictionary, path: String, id: String) -> Variant:
	if not cfg.has("files"):
		return {}
	var fp: String = _key(path, "files")
	if not _expect_dict(cfg["files"], fp):
		return null
	var files: Dictionary = cfg["files"]
	var out: Dictionary = {}
	for k: Variant in files:
		var name: String = str(k)
		var p: String = _key(fp, name)
		if not k is String or _log_path.search(name) == null:
			_err(p, "must be an absolute file path such as /var/www/login.php (no spaces)")
			continue
		if files[k] is String:
			out[name] = files[k]
		else:
			_err(p, "must be the file's text (a string)")
			out[name] = null
		for other: String in out:
			if other.begins_with(name + "/") or name.begins_with(other + "/"):
				_err(p, 'clashes with "%s": a path cannot be both a file and a directory' % other)
				break
		if not id.is_empty():
			_source_paths.get_or_add(id, {})[name] = p
	return out


## A server's source files and logs share one tree, as the shell lists them.
func _check_source_paths_against_logs() -> void:
	for id: String in _source_paths:
		var logs: Dictionary = _log_paths.get(id, {})
		var files: Dictionary = _source_paths[id]
		for file: String in files:
			for log: String in logs:
				if log == file:
					_err(files[file], 'same path as log "%s" (logs[%d])' % [log, logs[log]])
					break
				if log.begins_with(file + "/") or file.begins_with(log + "/"):
					_err(files[file], 'clashes with log "%s" (logs[%d]): a path cannot be both a file and a directory' % [log, logs[log]])
					break


## The set of service ids, or null when the list is malformed or any service's
## own id is invalid, so a vuln's `service` is then not checked.
func _check_services(cfg: Dictionary, path: String) -> Variant:
	if not cfg.has("services"):
		return {}
	var sp: String = _key(path, "services")
	if not _expect_array(cfg["services"], sp):
		return null
	var list: Array = cfg["services"]
	var ids: Dictionary = {}
	var ports: Dictionary = {}  # port -> id of the service that has it
	var ok: bool = true
	for i in list.size():
		var p: String = "%s[%d]" % [sp, i]
		if not _expect_dict(list[i], p):
			ok = false
			continue
		var svc: Dictionary = list[i]
		_check_keys(svc, p, SERVICE_KEYS)
		var id: String = ""
		if _need(svc, "id", p):
			var v: Variant = svc["id"]
			if not v is String or _scenario_id.search(v) == null:
				_err(_key(p, "id"), "must be snake_case (lowercase letters, digits and underscores, starting with a letter)")
				ok = false
			elif ids.has(v):
				_err(_key(p, "id"), 'duplicate service id "%s"' % v)
			else:
				ids[v] = true
				id = v
		else:
			ok = false
		if _need(svc, "port", p):
			var port: Variant = svc["port"]
			if not ScenarioFields.is_int(port) or ScenarioFields.to_int(port) < 1 or ScenarioFields.to_int(port) > 65535:
				_err(_key(p, "port"), "must be a port number from 1 to 65535")
			elif ports.has(ScenarioFields.to_int(port)):
				_err(_key(p, "port"), 'port %d is already used by service "%s"' % [ScenarioFields.to_int(port), ports[ScenarioFields.to_int(port)]])
			else:
				ports[ScenarioFields.to_int(port)] = id
		if _need(svc, "root", p):
			var root: Variant = svc["root"]
			if not root is String or _log_path.search(root) == null:
				_err(_key(p, "root"), "must be an absolute directory path such as /var/www (no spaces)")
	return ids if ok else null


## `files` and `services` are what _check_source_files and _check_services
## returned (null: malformed, so references to them are not checked).
## `server_id` is "" when the server's own id is invalid.
func _check_vulns(value: Variant, path: String, files: Variant, services: Variant, server_id: String) -> void:
	if not _expect_array(value, path):
		_server_vulns_broken[server_id] = true
		return
	var list: Array = value
	var ids: Dictionary = {}
	var regions: Dictionary = {}  # file path -> {id, first, last} of its one region
	for i in list.size():
		_check_vuln(list[i], "%s[%d]" % [path, i], files, services, ids, regions)
	if not server_id.is_empty():
		_server_vulns[server_id] = ids
	# Every entry must have given a usable id, repeats included.
	for entry: Variant in list:
		if not entry is Dictionary or not (entry as Dictionary).get("id") is String \
				or _scenario_id.search((entry as Dictionary)["id"]) == null:
			_server_vulns_broken[server_id] = true


func _check_vuln(entry: Variant, path: String, files: Variant, services: Variant, ids: Dictionary, regions: Dictionary) -> void:
	if not _expect_dict(entry, path):
		return
	var vuln: Dictionary = entry
	_check_keys(vuln, path, VULN_KEYS)
	for key in VULN_KEYS:
		if not VULN_OPTIONAL_KEYS.has(key):
			_need(vuln, key, path)
	var id: String = _check_vuln_id(vuln, path, ids)
	if vuln.has("kind") and not (vuln["kind"] is String and VULN_KINDS.has(vuln["kind"])):
		_err(_key(path, "kind"), "must be one of %s" % ", ".join(VULN_KINDS))
	if vuln.has("service") and _expect_string(vuln["service"], _key(path, "service")):
		if services != null and not (services as Dictionary).has(vuln["service"]):
			_err(_key(path, "service"), 'unknown service "%s" on this server' % vuln["service"])
	if vuln.has("route") and not (vuln["route"] is String and _route.search(vuln["route"]) != null):
		_err(_key(path, "route"), "must be a path such as /login.php (no spaces, query or fragment)")
	if vuln.has("hint"):
		_expect_string(vuln["hint"], _key(path, "hint"))
	if vuln.has("exploit"):
		_check_exploit(vuln["exploit"], _key(path, "exploit"))
	if vuln.has("explain"):
		_expect_string(vuln["explain"], _key(path, "explain"))
	if vuln.has("learn_more"):
		_check_learn_more(vuln["learn_more"], _key(path, "learn_more"))
	var accept: Variant = _check_accept(vuln, path)
	_check_fixtures(vuln, path, "accept_fixtures", accept)
	_check_fixtures(vuln, path, "reject_fixtures", accept)
	var region: Dictionary = _check_region(vuln, path, files)
	if region.is_empty() or _region_clashes(id, region, regions):
		return
	if accept != null and PatchMatcher.is_accepted(region["text"], accept):
		_err(_key(path, "region"), "the starting code is already accepted as a fix")


## `learn_more`: a non-empty list of `{label, url}` links for the debrief. Only
## https URLs, since the debrief opens them in the player's browser.
func _check_learn_more(value: Variant, path: String) -> void:
	if not _expect_array(value, path):
		return
	var list: Array = value
	if list.is_empty():
		_err(path, "needs at least one link")
	for i in list.size():
		var p: String = "%s[%d]" % [path, i]
		if not _expect_dict(list[i], p):
			continue
		var link: Dictionary = list[i]
		_check_keys(link, p, LEARN_MORE_KEYS)
		if _need(link, "label", p):
			_expect_string(link["label"], _key(p, "label"))
		if _need(link, "url", p):
			var url: Variant = link["url"]
			if not url is String or not (url as String).begins_with("https://") or (url as String).contains(" ") \
					or (url as String).length() <= "https://".length():
				_err(_key(p, "url"), "must be an https:// URL")


## The id if it is valid and not a repeat on this server, else "".
func _check_vuln_id(vuln: Dictionary, path: String, ids: Dictionary) -> String:
	if not vuln.has("id"):
		return ""
	var v: Variant = vuln["id"]
	var p: String = _key(path, "id")
	if not v is String or _scenario_id.search(v) == null:
		_err(p, "must be snake_case (lowercase letters, digits and underscores, starting with a letter)")
		return ""
	if ids.has(v):
		_err(p, 'duplicate vuln id "%s"' % v)
		return ""
	ids[v] = true
	return v


func _check_exploit(value: Variant, path: String) -> void:
	if not _expect_dict(value, path):
		return
	var exploit: Dictionary = value
	_check_keys(exploit, path, EXPLOIT_KEYS)
	var good: Dictionary = {}
	for key in EXPLOIT_KEYS:
		var p: String = _key(path, key)
		if not _need(exploit, key, path) or not _expect_string(exploit[key], p):
			continue
		if key == "payload" and (exploit[key] as String).strip_edges().is_empty():
			_err(p, "must not be blank")
			continue
		good[key] = exploit[key]
	if good.has("vulnerable_body") and good.get("patched_body") == good["vulnerable_body"]:
		_err(_key(path, "patched_body"), "must differ from vulnerable_body")


## The patterns when every one is a non-empty string that compiles, else null,
## so the fixtures and the starting region are then not judged.
func _check_accept(vuln: Dictionary, path: String) -> Variant:
	if not vuln.has("accept"):
		return null
	var p: String = _key(path, "accept")
	if not _expect_array(vuln["accept"], p):
		return null
	var list: Array = vuln["accept"]
	if list.is_empty():
		_err(p, "needs at least one pattern")
		return null
	var out: Array[String] = []
	var ok: bool = true
	for i in list.size():
		var ip: String = "%s[%d]" % [p, i]
		if not _expect_string(list[i], ip):
			ok = false
		elif PatchMatcher.compile(list[i]) == null:
			_err(ip, "does not compile as a regular expression")
			ok = false
		else:
			out.append(list[i])
	return out if ok else null


## Every `accept_fixtures` entry must be accepted and every `reject_fixtures`
## entry rejected. `accept` is null when the patterns are unusable.
func _check_fixtures(vuln: Dictionary, path: String, key: String, accept: Variant) -> void:
	if not vuln.has(key):
		return
	var p: String = _key(path, key)
	if not _expect_array(vuln[key], p):
		return
	var list: Array = vuln[key]
	var must_accept: bool = key == "accept_fixtures"
	if must_accept and list.is_empty():
		_err(p, "needs at least one fixture")
	for i in list.size():
		var ip: String = "%s[%d]" % [p, i]
		if not list[i] is String:
			_err(ip, "must be a string")
			continue
		if accept == null:
			continue
		var accepted: bool = PatchMatcher.is_accepted(list[i], accept)
		if must_accept and not accepted:
			_err(ip, "is not accepted by any accept pattern")
		elif not must_accept and accepted:
			_err(ip, "is accepted, but should be rejected")


## `{file, first, last, text}` for a valid region whose file is known, else {}.
func _check_region(vuln: Dictionary, path: String, files: Variant) -> Dictionary:
	if not vuln.has("region"):
		return {}
	var p: String = _key(path, "region")
	if not _expect_dict(vuln["region"], p):
		return {}
	var region: Dictionary = vuln["region"]
	_check_keys(region, p, REGION_KEYS)
	var file: String = ""
	if _need(region, "file", p) and _expect_string(region["file"], _key(p, "file")):
		var f: String = region["file"]
		if files == null:
			pass  # files itself is malformed; already reported
		elif not (files as Dictionary).has(f):
			_err(_key(p, "file"), 'no file "%s" on this server' % f)
		elif files[f] != null:
			file = f
	var first_ok: bool = _need(region, "first_line", p) and _expect_int(region["first_line"], _key(p, "first_line"), 1)
	var last_ok: bool = _need(region, "last_line", p) and _expect_int(region["last_line"], _key(p, "last_line"), 1)
	if not (first_ok and last_ok):
		return {}
	var first: int = ScenarioFields.to_int(region["first_line"])
	var last: int = ScenarioFields.to_int(region["last_line"])
	if last < first:
		_err(_key(p, "last_line"), "line %d is before first_line %d" % [last, first])
		return {}
	if file.is_empty():
		return {}
	var source := SourceFile.new(file, files[file])
	if last > source.line_count():
		_err(_key(p, "last_line"), "%s has only %d lines" % [file, source.line_count()])
		return {}
	source.mark_region("region", first, last)
	return {"file": file, "first": first, "last": last, "text": source.region_text(), "path": p}


## A file has at most one patch region (SPEC §7.5). Reports a second region in
## the same file, naming both vulns, and returns true; otherwise records this
## one. A vuln whose id is invalid is not recorded.
func _region_clashes(id: String, region: Dictionary, regions: Dictionary) -> bool:
	if id.is_empty():
		return false
	var file: String = region["file"]
	if not regions.has(file):
		regions[file] = {"id": id, "first": region["first"], "last": region["last"]}
		return false
	var other: Dictionary = regions[file]
	var first: int = region["first"]
	var last: int = region["last"]
	if first == other["first"] and last == other["last"]:
		_err(region["path"], 'vulns "%s" and "%s" have the same patch region in %s (lines %d-%d)' % [other["id"], id, file, first, last])
	elif first <= other["last"] and other["first"] <= last:
		_err(region["path"], 'vulns "%s" (lines %d-%d) and "%s" (lines %d-%d) have overlapping patch regions in %s' % [other["id"], other["first"], other["last"], id, first, last, file])
	else:
		_err(region["path"], 'vulns "%s" and "%s" both have a patch region in %s; a file has at most one' % [other["id"], id, file])
	return true


# --- logs and report (M2) --------------------------------------------------------


func _check_logs(d: Dictionary) -> void:
	if not d.has("logs") or not _expect_array(d["logs"], "logs"):
		return
	var list: Array = d["logs"]
	var first_at: Dictionary = {}  # "<source>:<file>" -> index of its first entry
	for i in list.size():
		_check_log(list[i], "logs[%d]" % i, i, first_at)


func _check_log(entry: Variant, path: String, index: int, first_at: Dictionary) -> void:
	if not _expect_dict(entry, path):
		return
	var log: Dictionary = entry
	_check_keys(log, path, LOG_KEYS)
	var source: String = _device_ref(log, "source", path, true)
	var file: String = _check_log_file(log, path)
	var lines_ok: bool = _need(log, "lines", path) and _expect_array(log["lines"], _key(path, "lines"))
	if lines_ok:
		var lines: Array = log["lines"]
		for j in lines.size():
			_check_log_line(lines[j], "%s.lines[%d]" % [path, j])
	if source.is_empty() or file.is_empty():
		_log_identity_broken = true
		return
	var pair: String = "%s:%s" % [source, file]
	if first_at.has(pair):
		_err(_key(path, "file"), 'duplicate log "%s" (same as logs[%d])' % [pair, first_at[pair]])
		return
	first_at[pair] = index
	_log_lines[pair] = (log["lines"] as Array).size() if lines_ok else -1
	_check_log_path_tree(source, file, index, path)


## The shell lists the files of a device as one tree, so no log path may sit
## inside another log path: `/var/log` can't be a file when `/var/log/auth.log`
## exists. Reported on the later entry, against the first it clashes with.
func _check_log_path_tree(source: String, file: String, index: int, path: String) -> void:
	var seen: Dictionary = _log_paths.get_or_add(source, {})
	for other: String in seen:
		if other.begins_with(file + "/") or file.begins_with(other + "/"):
			_err(_key(path, "file"), 'clashes with "%s" (logs[%d]): a path cannot be both a file and a directory' % [other, seen[other]])
			break
	seen[file] = index


## The path if it is valid, else "".
func _check_log_file(log: Dictionary, path: String) -> String:
	if not _need(log, "file", path):
		return ""
	var v: Variant = log["file"]
	if not v is String or _log_path.search(v) == null:
		_err(_key(path, "file"), "must be an absolute file path such as /var/log/auth.log (no spaces)")
		return ""
	return v


func _check_log_line(entry: Variant, path: String) -> void:
	if not _expect_dict(entry, path):
		return
	var line: Dictionary = entry
	_check_keys(line, path, LOG_LINE_KEYS)
	if _need(line, "text", path):
		_expect_one_line(line["text"], _key(path, "text"))
	if line.has("t"):
		_expect_one_line(line["t"], _key(path, "t"))
	if line.has("src_ip"):
		var bad: String = ScenarioFields.check_value(ScenarioFields.Kind.IPV4, line["src_ip"])
		if not bad.is_empty():
			_err(_key(path, "src_ip"), "must " + bad)
	if line.has("geo") and not (line["geo"] is String and _geo_code.search(line["geo"]) != null):
		_err(_key(path, "geo"), "must be a two-letter country code such as NL")


## A non-empty string with no line breaks: one log line is one line.
func _expect_one_line(value: Variant, path: String) -> void:
	if not _expect_string(value, path):
		return
	var text: String = value
	if text.contains("\n") or text.contains("\r"):
		_err(path, "must be one line (no line breaks)")


func _check_report(d: Dictionary) -> void:
	if not d.has("report"):
		return
	if not _expect_dict(d["report"], "report"):
		_report_fields_ok = false
		return
	var rep: Dictionary = d["report"]
	_check_keys(rep, "report", REPORT_KEYS)
	if _need(rep, "fields", "report") and _expect_array(rep["fields"], "report.fields"):
		var list: Array = rep["fields"]
		if list.is_empty():
			_err("report.fields", "needs at least one field")
			_report_fields_ok = false
		var ids: Dictionary = {}
		for i in list.size():
			_check_report_field(list[i], "report.fields[%d]" % i, ids)
	else:
		_report_fields_ok = false
	if rep.has("max_attempts"):
		_expect_int(rep["max_attempts"], "report.max_attempts", 1)


func _check_report_field(entry: Variant, path: String, ids: Dictionary) -> void:
	if not _expect_dict(entry, path):
		_report_fields_ok = false
		return
	var field: Dictionary = entry
	_check_keys(field, path, REPORT_FIELD_KEYS)
	var id: String = _check_report_field_id(field, path, ids)
	if _need(field, "label", path):
		_expect_string(field["label"], _key(path, "label"))
	var kind: String = _check_report_kind(field, path)
	var options_ok: bool = _check_report_options(field, path, kind)
	if field.has("evidence"):
		_check_evidence(field["evidence"], _key(path, "evidence"))
	if id.is_empty() or kind.is_empty() or not options_ok:
		_report_fields_ok = false
		return
	var options: Array[String] = []
	options.assign(field.get("options", []))
	_report_fields[id] = {"kind": kind, "options": options, "path": path}


## The id if it is valid and not a repeat, else "".
func _check_report_field_id(field: Dictionary, path: String, ids: Dictionary) -> String:
	if not _need(field, "id", path):
		return ""
	var v: Variant = field["id"]
	var p: String = _key(path, "id")
	if not v is String or _scenario_id.search(v) == null:
		_err(p, "must be snake_case (lowercase letters, digits and underscores, starting with a letter)")
		return ""
	if ids.has(v):
		_err(p, 'duplicate report field id "%s"' % v)
		return ""
	ids[v] = true
	return v


## The kind if it is valid, else "".
func _check_report_kind(field: Dictionary, path: String) -> String:
	if not _need(field, "kind", path):
		return ""
	var v: Variant = field["kind"]
	if not v is String or not REPORT_KINDS.has(v):
		_err(_key(path, "kind"), "must be one of %s" % ", ".join(REPORT_KINDS))
		return ""
	return v


## Only a choice field has options, and it must have them. True when the options
## are right for the kind. Skipped (false) when the kind is itself invalid, so
## that mistake is reported once.
func _check_report_options(field: Dictionary, path: String, kind: String) -> bool:
	if kind.is_empty():
		return false
	var p: String = _key(path, "options")
	if kind != "choice":
		if field.has("options"):
			_err(p, "only choice fields have options")
			return false
		return true
	if not field.has("options"):
		_err(p, "required for a choice field")
		return false
	var v: Variant = field["options"]
	var ok: bool = v is Array and (v as Array).size() >= 2
	if ok:
		var seen: Dictionary = {}
		for option: Variant in v:
			if not option is String or (option as String).is_empty() or seen.has(option):
				ok = false
				break
			seen[option] = true
	if not ok:
		_err(p, "must be an array of at least 2 different non-empty strings")
	return ok


func _check_evidence(value: Variant, path: String) -> void:
	if not _expect_array(value, path):
		return
	var list: Array = value
	for i in list.size():
		_check_evidence_ref(list[i], "%s[%d]" % [path, i])


## A reference must name a declared log and a line inside it. A bad `line` and an
## unknown log are independent mistakes, so both are reported.
func _check_evidence_ref(entry: Variant, path: String) -> void:
	if not _expect_dict(entry, path):
		return
	var ref: Dictionary = entry
	_check_keys(ref, path, EVIDENCE_KEYS)
	var source_ok: bool = _need(ref, "source", path) and _expect_string(ref["source"], _key(path, "source"))
	var file_ok: bool = _need(ref, "file", path) and _expect_string(ref["file"], _key(path, "file"))
	var line_ok: bool = _need(ref, "line", path) and _expect_int(ref["line"], _key(path, "line"), 1)
	if not source_ok or not file_ok:
		return
	var pair: String = "%s:%s" % [ref["source"], ref["file"]]
	if not _log_lines.has(pair):
		if not _log_identity_broken:
			_err(path, 'no log "%s" is declared' % pair)
		return
	var count: int = _log_lines[pair]
	if line_ok and count >= 0 and ScenarioFields.to_int(ref["line"]) > count:
		_err(_key(path, "line"), "must be at most %d (%s has %d line%s)" % [count, pair, count, "" if count == 1 else "s"])


# --- ports, reserved ports, links ------------------------------------------------


## The canonical "<device>:<Interface>" for a valid socket, or "" after
## reporting why not. Only physical interfaces have sockets.
func _check_port(value: Variant, path: String) -> String:
	if not value is String or not (value as String).contains(":"):
		_err(path, 'must be a port such as "S1:Fa0/1"')
		return ""
	var text: String = value
	var dev_id: String = IfName.port_device(text)
	var raw: String = IfName.port_iface(text)
	if not _devices.has(dev_id):
		_err(path, 'unknown device "%s"' % dev_id)
		return ""
	var canonical: String = IfName.normalize(raw)
	if canonical.is_empty():
		_err(path, 'invalid interface name "%s"' % raw)
		return ""
	if IfName.is_subinterface(canonical):
		_err(path, "a subinterface has no socket; cables use physical ports")
		return ""
	var model: String = _devices[dev_id]["model"]
	if not model.is_empty() and not DeviceModels.interface_names(model).has(canonical):
		_err(path, 'unknown interface "%s" for model %s' % [canonical, model])
		return ""
	return "%s:%s" % [dev_id, canonical]


func _check_reserved_ports(d: Dictionary) -> void:
	if not d.has("reserved_ports"):
		return
	if not _expect_array(d["reserved_ports"], "reserved_ports"):
		return
	var list: Array = d["reserved_ports"]
	for i in list.size():
		var p: String = "reserved_ports[%d]" % i
		var port: String = _check_port(list[i], p)
		if port.is_empty():
			continue
		if _reserved.has(port):
			_err(p, "%s is already reserved" % port)
		_reserved[port] = true


func _check_links(d: Dictionary) -> void:
	if not _need(d, "links", ""):
		return
	if not _expect_array(d["links"], "links"):
		return
	var list: Array = d["links"]
	for i in list.size():
		var p: String = "links[%d]" % i
		if not _expect_dict(list[i], p):
			continue
		var link: Dictionary = list[i]
		_check_keys(link, p, LINK_KEYS)
		var ends: Array[String] = []
		for end in ["a", "b"]:
			var port: String = ""
			if _need(link, end, p):
				port = _check_port(link[end], _key(p, end))
			ends.append(port)
			if not port.is_empty():
				_check_start_port(port, _key(p, end), i)
		if not ends[0].is_empty() and not ends[1].is_empty() and IfName.port_device(ends[0]) == IfName.port_device(ends[1]):
			_err(p, "a cable needs two different devices")
		if link.has("locked") and not link["locked"] is bool:
			_err(_key(p, "locked"), "must be true or false")


## A start link may not use a reserved port or a port another link has.
func _check_start_port(port: String, path: String, link_index: int) -> void:
	if _reserved.has(port):
		_err(path, "%s is reserved; no cable may use it" % port)
	if _start_ports.has(port):
		_err(path, "%s is already used by links[%d]" % [port, _start_ports[port]])
	else:
		_start_ports[port] = link_index


# --- objectives ------------------------------------------------------------------


func _check_objectives(d: Dictionary) -> void:
	if not _need(d, "objectives", ""):
		return
	if not _expect_array(d["objectives"], "objectives"):
		return
	var list: Array = d["objectives"]
	if list.is_empty():
		_err("objectives", "needs at least one objective")
		return
	var ids: Dictionary = {}
	for i in list.size():
		_check_objective(list[i], "objectives[%d]" % i, ids)
	if list.all(func(entry: Variant) -> bool: return _is_bonus(entry)):
		_err("objectives", "needs at least one objective that is not a bonus")
	_check_no_ping_pairing(list)


## True for an objective with `"bonus": true`.
static func _is_bonus(entry: Variant) -> bool:
	if not entry is Dictionary:
		return false
	var v: Variant = entry.get("bonus", false)
	return v is bool and v


func _check_objective(entry: Variant, path: String, ids: Dictionary) -> void:
	if not _expect_dict(entry, path):
		return
	var obj: Dictionary = entry
	_check_objective_id(obj, path, ids)
	if _need(obj, "description", path):
		_expect_string(obj["description"], _key(path, "description"))
	if obj.has("order"):
		_expect_int(obj["order"], _key(path, "order"), 1)
	if obj.has("bonus") and not obj["bonus"] is bool:
		_err(_key(path, "bonus"), "must be true or false")
	var type: String = ""
	if _need(obj, "type", path):
		var v: Variant = obj["type"]
		if v is String and OBJECTIVE_PARAMS.has(v):
			type = v
		elif v is String and FUTURE_OBJECTIVES.has(v):
			_err(_key(path, "type"), '"%s" is not supported yet (arrives in %s)' % [v, FUTURE_OBJECTIVES[v]])
		else:
			_err(_key(path, "type"), "unknown objective type" if v is String else "must be a string")
	if type.is_empty():
		return
	var allowed: Array = OBJECTIVE_COMMON_KEYS.duplicate()
	allowed.append_array(OBJECTIVE_PARAMS[type])
	_check_keys(obj, path, allowed)
	match type:
		"ping":
			_check_ping_objective(obj, path)
		"report":
			_check_report_objective(obj, path)
		"vuln_patched":
			_check_vuln_ref(obj, path)
		"exploit_test":
			_check_exploit_test_objective(obj, path)
		"ssh":
			_check_ssh_objective(obj, path)
		"no_ping":
			_check_no_ping_objective(obj, path)
		"dhcp_lease":
			_check_dhcp_lease_objective(obj, path)
		"arp_entry":
			_check_arp_entry_objective(obj, path)
		_:
			_check_config_objective(obj, path)


func _check_objective_id(obj: Dictionary, path: String, ids: Dictionary) -> void:
	if not _need(obj, "id", path):
		return
	var v: Variant = obj["id"]
	var p: String = _key(path, "id")
	if not v is String or _scenario_id.search(v) == null:
		_err(p, "must be snake_case (lowercase letters, digits and underscores, starting with a letter)")
	elif ids.has(v):
		_err(p, 'duplicate objective id "%s"' % v)
	else:
		ids[v] = true


## The device id in obj[key] if it names a scenario device, else "".
func _device_ref(obj: Dictionary, key: String, path: String, required: bool) -> String:
	if not obj.has(key):
		if required:
			_err(_key(path, key), "required")
		return ""
	var v: Variant = obj[key]
	var p: String = _key(path, key)
	if not v is String:
		_err(p, "must be a device id")
		return ""
	if not _devices.has(v):
		_err(p, 'unknown device "%s"' % v)
		return ""
	return v


func _check_ping_objective(obj: Dictionary, path: String) -> void:
	var from: String = _device_ref(obj, "from", path, true)
	if not from.is_empty() and _devices[from]["type"] == "switch":
		_err(_key(path, "from"), "a switch has no address to ping from")
	if _need(obj, "to_ip", path):
		var bad: String = ScenarioFields.check_value(ScenarioFields.Kind.IPV4, obj["to_ip"])
		if not bad.is_empty():
			_err(_key(path, "to_ip"), "must " + bad)
	_device_ref(obj, "to_device", path, false)
	var via: String = _device_ref(obj, "via", path, false)
	if not via.is_empty() and not _devices[via]["type"].is_empty() and _devices[via]["type"] != "router":
		_err(_key(path, "via"), "must be a router (only routers forward packets)")


## `from` sends (not a switch), `to_ip` is an address, and `expect_reason` names
## the ping failure the mission teaches (M5): a bare "ping fails" would pass by
## unplugging a cable.
func _check_no_ping_objective(obj: Dictionary, path: String) -> void:
	var from: String = _device_ref(obj, "from", path, true)
	if not from.is_empty() and _devices[from]["type"] == "switch":
		_err(_key(path, "from"), "a switch has no address to ping from")
	if _need(obj, "to_ip", path):
		var bad: String = ScenarioFields.check_value(ScenarioFields.Kind.IPV4, obj["to_ip"])
		if not bad.is_empty():
			_err(_key(path, "to_ip"), "must " + bad)
	if _need(obj, "expect_reason", path):
		var reasons: Array = PingResult.FailReason.keys()
		reasons.erase("NONE")
		var v: Variant = obj["expect_reason"]
		if not v is String or not reasons.has(v):
			_err(_key(path, "expect_reason"), "must be one of " + ", ".join(PackedStringArray(reasons)))
	_device_ref(obj, "at", path, false)


## Each `no_ping` needs a `ping` objective that must keep working and shares its
## `from` or its `to_ip`, so cutting the network wholesale doesn't pass it. A
## required `no_ping` needs a required `ping`: a bonus one can be left undone.
func _check_no_ping_pairing(list: Array) -> void:
	# Keyed by `from` / `to_ip`: true when some required ping has it, false when
	# only bonus pings do.
	var froms: Dictionary = {}
	var targets: Dictionary = {}
	for entry: Variant in list:
		if entry is Dictionary and str(entry.get("type", "")) == "ping":
			var required: bool = not _is_bonus(entry)
			var from: String = str(entry.get("from", ""))
			var to_ip: String = str(entry.get("to_ip", ""))
			froms[from] = froms.get(from, false) or required
			targets[to_ip] = targets.get(to_ip, false) or required
	for i in list.size():
		var entry: Variant = list[i]
		if not entry is Dictionary or str(entry.get("type", "")) != "no_ping":
			continue
		# A missing `from` or `to_ip` is already reported; pairing waits for both.
		if not entry.has("from") or not entry.has("to_ip"):
			continue
		var from: String = str(entry["from"])
		var to_ip: String = str(entry["to_ip"])
		var paired: bool = froms.has(from) or targets.has(to_ip)
		if paired and (_is_bonus(entry) or froms.get(from, false) or targets.get(to_ip, false)):
			continue
		var message: String = 'a no_ping needs a ping objective with the same "from" or "to_ip" that must keep working'
		if paired:
			message += "; only a bonus ping matches, and the mission can end without it"
		_err("objectives[%d]" % i, message)


## `from` sends (not a switch), `to_ip` is an address, `user` one word (M4).
func _check_ssh_objective(obj: Dictionary, path: String) -> void:
	var from: String = _device_ref(obj, "from", path, true)
	if not from.is_empty() and _devices[from]["type"] == "switch":
		_err(_key(path, "from"), "a switch has no address to connect from")
	if _need(obj, "to_ip", path):
		var bad: String = ScenarioFields.check_value(ScenarioFields.Kind.IPV4, obj["to_ip"])
		if not bad.is_empty():
			_err(_key(path, "to_ip"), "must " + bad)
	var to_device: String = _device_ref(obj, "to_device", path, false)
	if not to_device.is_empty() and not _devices[to_device]["type"] in ["router", "switch"]:
		_err(_key(path, "to_device"), "must be a router or switch: only they run SSH")
	if _need(obj, "user", path):
		var bad_user: String = ScenarioFields.check_value(ScenarioFields.Kind.NAME, obj["user"])
		if not bad_user.is_empty():
			_err(_key(path, "user"), "must " + bad_user)


## Ids of other devices with addresses, whose ARP this host answers (M7).
func _check_arp_spoof(entry: Variant, path: String) -> void:
	if not entry is Dictionary or not entry.get("config") is Dictionary or not entry["config"].has("arp_spoof"):
		return
	if not entry.get("type") in ["host", "server"]:
		return  # already an unknown key
	var p: String = _key(_key(path, "config"), "arp_spoof")
	if not _expect_array(entry["config"]["arp_spoof"], p):
		return
	var list: Array = entry["config"]["arp_spoof"]
	for i in list.size():
		var at: String = "%s[%d]" % [p, i]
		var id: Variant = list[i]
		if not id is String or not _devices.has(id):
			_err(at, 'unknown device "%s"' % str(id))
		elif _devices[id]["type"] == "switch":
			_err(at, "must be a host, server or router")
		elif id == entry.get("id"):
			_err(at, "must be another device")


## Both ends have addresses, and they differ (M7).
func _check_arp_entry_objective(obj: Dictionary, path: String) -> void:
	var from: String = _device_ref(obj, "from", path, true)
	var to: String = _device_ref(obj, "to", path, true)
	for end: Array in [["from", from], ["to", to]]:
		if not end[1].is_empty() and _devices[end[1]]["type"] == "switch":
			_err(_key(path, end[0]), "must be a host, server or router")
	if not to.is_empty() and to == from:
		_err(_key(path, "to"), "must be another device")


## `from` starts on DHCP (no command turns it on) and `server` has a pool (M6).
func _check_dhcp_lease_objective(obj: Dictionary, path: String) -> void:
	var from: String = _device_ref(obj, "from", path, true)
	if not from.is_empty() and not _devices[from]["type"].is_empty() and not _devices[from]["dhcp"]:
		_err(_key(path, "from"), 'must be a host with "dhcp": true')
	var server: String = _device_ref(obj, "server", path, true)
	if not server.is_empty() and not _devices[server]["type"].is_empty() and not _devices[server]["dhcp_pool"]:
		_err(_key(path, "server"), "must be a router with a dhcp_pool")


# --- vuln_patched and exploit_test objectives (M3) ----------------------------------


## `device` must be a server and `vuln` one of that server's vulns.
func _check_vuln_ref(obj: Dictionary, path: String) -> void:
	var dev: String = _device_ref(obj, "device", path, true)
	var server_ok: bool = _expect_server(dev, path)
	if _need(obj, "vuln", path):
		_check_vuln_on(obj["vuln"], _key(path, "vuln"), dev, server_ok)


## True when `dev` is a server. Reports `<path>.device` when it is a known device of
## another type; an unknown or missing device is already reported.
func _expect_server(dev: String, path: String, key: String = "device") -> bool:
	var type: String = _devices[dev]["type"] if not dev.is_empty() else ""
	if not type.is_empty() and type != "server":
		_err(_key(path, key), "must be a server (only servers have vulns)")
	return type == "server"


## Reports `<path>.<key>` when `dev` is a known device that is not a PC.
func _expect_host(dev: String, path: String, key: String = "device") -> void:
	if not dev.is_empty() and not _devices[dev]["type"].is_empty() and _devices[dev]["type"] != "host":
		_err(_key(path, key), "must be a PC (curl runs on the PC shell)")


## A reference to one of `dev`'s vulns; checked against its list only when `dev`
## is a server whose vulns all parsed.
func _check_vuln_on(v: Variant, path: String, dev: String, server_ok: bool) -> void:
	if not v is String or (v as String).is_empty():
		_err(path, "must be a vuln id")
	elif server_ok and not _server_vulns_broken.has(dev) and not (_server_vulns.get(dev, {}) as Dictionary).has(v):
		_err(path, 'unknown vuln "%s" on server "%s"' % [v, dev])


## `from` is the PC that runs curl; `expect` is `vulnerable` or `patched`.
func _check_exploit_test_objective(obj: Dictionary, path: String) -> void:
	var from: String = _device_ref(obj, "from", path, true)
	_expect_host(from, path, "from")
	_check_vuln_ref(obj, path)
	if _need(obj, "expect", path):
		var e: Variant = obj["expect"]
		if not e is String or not EXPLOIT_EXPECTS.has(e):
			_err(_key(path, "expect"), "must be one of %s" % ", ".join(EXPLOIT_EXPECTS))


# --- report objectives ---------------------------------------------------------------


func _check_report_objective(obj: Dictionary, path: String) -> void:
	var field_id: String = ""
	if _need(obj, "field", path):
		var v: Variant = obj["field"]
		var p: String = _key(path, "field")
		if not v is String:
			_err(p, "must be a report field id")
			_report_objectives_ok = false
		elif _report_fields.has(v):
			field_id = v
			if _report_objective_at.has(v):
				_err(p, 'a second objective for report field "%s" (same as %s)' % [v, _report_objective_at[v]])
			else:
				_report_objective_at[v] = path
		else:
			_report_objectives_ok = false
			if _report_fields_ok:
				_err(p, 'unknown report field "%s"' % v)
	else:
		_report_objectives_ok = false
	if _need(obj, "equals", path) and not field_id.is_empty():
		_check_report_answer(obj["equals"], _key(path, "equals"), _report_fields[field_id])


## `equals` must be an answer the field could take: an IPv4 address, one of a
## choice's options exactly as written, or some text.
func _check_report_answer(value: Variant, path: String, field: Dictionary) -> void:
	match field["kind"]:
		"ipv4":
			var bad: String = ScenarioFields.check_value(ScenarioFields.Kind.IPV4, value)
			if not bad.is_empty():
				_err(path, "must " + bad)
		"choice":
			var options: Array[String] = field["options"]
			if not value is String or not options.has(value):
				_err(path, "must be one of the field's options (%s)" % ", ".join(options))
		_:
			if not value is String or (value as String).strip_edges().is_empty():
				_err(path, "must be a non-empty string")


## A field with no `report` objective has no expected answer, so nothing could
## ever file it correctly.
func _check_every_report_field_is_checked() -> void:
	if not _report_objectives_ok:
		return
	for id: String in _report_fields:
		if not _report_objective_at.has(id):
			_err(_report_fields[id]["path"], 'no "report" objective checks field "%s"' % id)


# --- config objectives ---------------------------------------------------------------


func _check_config_objective(obj: Dictionary, path: String) -> void:
	var dev: String = _device_ref(obj, "device", path, true)
	var has_equals: bool = _need(obj, "equals", path)
	if not obj.has("path"):
		_err(_key(path, "path"), "required")
		return
	var keys: Array[String] = _path_keys(obj["path"], _key(path, "path"))
	# A device whose type was itself invalid can't be checked further.
	if keys.is_empty() or dev.is_empty() or _devices[dev]["type"].is_empty():
		return
	var leaf: Variant = _check_config_path(keys, _key(path, "path"), _devices[dev]["type"], _devices[dev]["model"])
	if leaf != null and has_equals:
		_check_equals(obj["equals"], _key(path, "equals"), leaf)


## A path is a key or an array of keys; both become a list of keys.
func _path_keys(value: Variant, path: String) -> Array[String]:
	var out: Array[String] = []
	if value is String and not (value as String).is_empty():
		out.append(value)
		return out
	if not value is Array or (value as Array).is_empty():
		_err(path, "must be a key or a non-empty array of keys")
		return out
	for part: Variant in value:
		if not part is String or (part as String).is_empty():
			_err(path, "every key must be a non-empty string")
			out.clear()
			return out
		out.append(part)
	return out


## Validates the path against the device's config and returns what `equals`
## must look like, as {kind, fields?}; null (after reporting) if the path is bad.
## Valid paths: hostname; interfaces/<name>[/<field>]; vlans/<id> and
## dhcp_snooping/<enabled|vlans|trusted_ports> (switch);
## ip, mask, gateway, locked (host or server).
func _check_config_path(keys: Array[String], path: String, type: String, model: String) -> Variant:
	var head: String = keys[0]
	if type == "host" or type == "server":
		if keys.size() == 1 and HOST_CONFIG_PATHS.has(head):
			return {"kind": "hostname"} if head == "hostname" else {"kind": ScenarioFields.HOST_FIELDS[head]}
		_err(path, 'unknown config path for a %s (use one of %s)' % [type, ", ".join(HOST_CONFIG_PATHS)])
		return null
	if head == "hostname" and keys.size() == 1:
		return {"kind": "hostname"}
	if head == "vlans" and type == "switch" and keys.size() == 2:
		if ScenarioFields.parse_vlan_key(keys[1]) == -1:
			_err(path, "VLAN ids are numbers from 1 to 4094")
			return null
		return {"kind": "vlan_name"}
	if head == "arp_inspection" and type == "switch":
		if keys.size() != 2 or not keys[1] in ARP_PATHS:
			_err(path, "arp_inspection needs one of " + ", ".join(ARP_PATHS))
			return null
		# The same lists as snooping's, so the same checks.
		return {"kind": "snooping_" + keys[1], "model": model}
	if head == "dhcp_snooping" and type == "switch":
		if keys.size() != 2 or not keys[1] in SNOOPING_PATHS:
			_err(path, "dhcp_snooping needs one of " + ", ".join(SNOOPING_PATHS))
			return null
		return {"kind": "snooping_" + keys[1], "model": model}
	if head == "interfaces" and keys.size() >= 2 and keys.size() <= 3:
		return _check_interface_path(keys, path, type, model)
	var options: String = "hostname, interfaces" + (", vlans, dhcp_snooping, arp_inspection" if type == "switch" else "")
	_err(path, "unknown config path for a %s (start with one of %s)" % [type, options])
	return null


func _check_interface_path(keys: Array[String], path: String, type: String, model: String) -> Variant:
	var canonical: String = IfName.normalize(keys[1])
	if canonical.is_empty():
		_err(path, 'invalid interface name "%s"' % keys[1])
		return null
	var problem: String = _interface_problem(canonical, type, model)
	if not problem.is_empty():
		_err(path, problem)
		return null
	var table: Dictionary = ScenarioFields.ROUTER_INTERFACE_FIELDS if type == "router" else ScenarioFields.SWITCH_INTERFACE_FIELDS
	if keys.size() == 2:
		return {"kind": "interface", "fields": table, "sub": IfName.is_subinterface(canonical)}
	if not table.has(keys[2]):
		_err(path, 'unknown interface field "%s" (use one of %s)' % [keys[2], ", ".join(table.keys())])
		return null
	if keys[2] == "dot1q_vlan" and not IfName.is_subinterface(canonical):
		_err(path, "only subinterfaces have dot1q_vlan")
		return null
	return {"kind": table[keys[2]]}


## `equals` must fit the leaf the path points at. null is allowed except under
## dhcp_snooping, which is never unset: it means "not set" (or, for an interface
## or VLAN, "doesn't exist").
func _check_equals(value: Variant, path: String, leaf: Dictionary) -> void:
	if value == null and not str(leaf["kind"]).begins_with("snooping_"):
		return
	var kind: Variant = leaf["kind"]
	if kind is String and kind == "interface":
		_check_interface_equals(value, path, leaf)
		return
	if kind is String and (kind as String).begins_with("snooping_"):
		_check_snooping_equals(value, path, leaf)
		return
	var bad: String
	if kind is String:
		bad = ScenarioFields.check_value(ScenarioFields.Kind.NAME, value)
	else:
		bad = ScenarioFields.check_value(kind, value)
	if not bad.is_empty():
		_err(path, "must " + bad + " (or null)")


## A bool, a list of VLAN ids, or a list of the switch's ports; [] is "none".
func _check_snooping_equals(value: Variant, path: String, leaf: Dictionary) -> void:
	if leaf["kind"] == "snooping_enabled":
		if not value is bool:
			_err(path, "must be true or false")
		return
	if not _expect_array(value, path):
		return
	var seen: Dictionary = {}
	for i in (value as Array).size():
		var v: Variant = value[i]
		var p: String = "%s[%d]" % [path, i]
		var id: Variant = null
		if leaf["kind"] == "snooping_vlans":
			var bad: String = ScenarioFields.check_value(ScenarioFields.Kind.VLAN_ID, v)
			if not bad.is_empty():
				_err(p, "must " + bad)
				continue
			id = ScenarioFields.to_int(v)
		else:
			var name: String = IfName.normalize(v) if v is String else ""
			var problem: String = "invalid interface name" if name.is_empty() else _interface_problem(name, "switch", leaf["model"])
			if not problem.is_empty():
				_err(p, problem)
				continue
			id = name
		if seen.has(id):
			_err(p, "listed twice")
		seen[id] = true


func _check_interface_equals(value: Variant, path: String, leaf: Dictionary) -> void:
	if not value is Dictionary:
		_err(path, "must be an object of interface fields (or null)")
		return
	var table: Dictionary = leaf["fields"]
	for k: Variant in value:
		var name: String = str(k)
		var p: String = _key(path, name)
		if not table.has(name):
			_err(p, 'unknown interface field (use one of %s)' % ", ".join(table.keys()))
		elif name == "dot1q_vlan" and not leaf["sub"]:
			_err(p, "only subinterfaces have dot1q_vlan")
		elif value[k] != null:
			var bad: String = ScenarioFields.check_value(table[name], value[k])
			if not bad.is_empty():
				_err(p, "must " + bad + " (or null)")


# --- hints and solution ----------------------------------------------------------


func _check_hints(d: Dictionary) -> void:
	if not d.has("hints"):
		return
	if not _expect_array(d["hints"], "hints"):
		return
	var reasons: Array = ObjectiveEvaluator.hint_reasons()
	var seen: Dictionary = {}
	var list: Array = d["hints"]
	for i in list.size():
		var p: String = "hints[%d]" % i
		if not _expect_dict(list[i], p):
			continue
		var hint: Dictionary = list[i]
		_check_keys(hint, p, ["reason", "text"])
		if _need(hint, "reason", p):
			var r: Variant = hint["reason"]
			if not r is String or not reasons.has(r):
				_err(_key(p, "reason"), "must be a ping, SSH, DHCP or ARP fail reason (%s)" % ", ".join(reasons))
			elif seen.has(r):
				_err(_key(p, "reason"), 'a second hint for "%s"' % r)
			else:
				seen[r] = true
		if _need(hint, "text", p):
			_expect_string(hint["text"], _key(p, "text"))


func _check_solution(d: Dictionary) -> void:
	if not _need(d, "solution", ""):
		return
	if not _expect_array(d["solution"], "solution"):
		return
	var list: Array = d["solution"]
	if list.is_empty():
		_err("solution", "needs at least one step")
		return
	var used: Dictionary = _start_ports.duplicate()
	var cables: int = 0
	for i in list.size():
		cables += _check_solution_step(list[i], "solution[%d]" % i, used)
	# An invalid spare_cables is already reported; don't pile a second error on it.
	var spare: int = 0
	if d.has("spare_cables"):
		var v: Variant = d["spare_cables"]
		spare = ScenarioFields.to_int(v) if ScenarioFields.is_int(v) and ScenarioFields.to_int(v) >= 0 else -1
	if spare >= 0 and cables > spare:
		_err("solution", "plugs in %d cable(s) but spare_cables is %d" % [cables, spare])


## Returns how many cables the step plugs in.
func _check_solution_step(entry: Variant, path: String, used: Dictionary) -> int:
	if not _expect_dict(entry, path):
		return 0
	var step: Dictionary = entry
	var kinds: int = int(step.has("link")) + int(step.has("device")) + int(step.has("report"))
	if kinds != 1:
		_err(path, STEP_KINDS)
		return 0
	if step.has("report"):
		_check_keys(step, path, ["report"])
		_check_solution_report(step["report"], _key(path, "report"))
		return 0
	if step.has("link"):
		_check_keys(step, path, ["link"])
		return _check_solution_link(step["link"], _key(path, "link"), used)
	var actions: Array[String] = DEVICE_STEP_ACTIONS.filter(func(k: String) -> bool: return step.has(k))
	if actions.size() > 1:
		_err(path, STEP_KINDS)
		return 0
	# With no action at all, report the classic missing "commands".
	var action: String = "commands" if actions.is_empty() else actions[0]
	_check_keys(step, path, ["device", action])
	var dev: String = _device_ref(step, "device", path, true)
	if not _need(step, action, path):
		return 0
	var p: String = _key(path, action)
	match action:
		"commands":
			_check_commands(step["commands"], p)
		"patch":
			_check_solution_patch(step["patch"], p, dev, path)
		"http":
			_check_solution_http(step["http"], p, dev, path)
	return 0


## `{ "device": <server>, "patch": { "vuln": <its vuln>, "text": "..." } }`
func _check_solution_patch(value: Variant, path: String, dev: String, step_path: String) -> void:
	var server_ok: bool = _expect_server(dev, step_path)
	if not _expect_dict(value, path):
		return
	var patch: Dictionary = value
	_check_keys(patch, path, ["vuln", "text"])
	if _need(patch, "vuln", path):
		_check_vuln_on(patch["vuln"], _key(path, "vuln"), dev, server_ok)
	if _need(patch, "text", path):
		_expect_string(patch["text"], _key(path, "text"))


## `{ "device": <PC>, "http": "<url>" }`: the URL must be one curl can send.
func _check_solution_http(value: Variant, path: String, dev: String, step_path: String) -> void:
	_expect_host(dev, step_path)
	if not _expect_string(value, path):
		return
	var url: HttpUrl = HttpUrl.parse(value)
	if not url.ok():
		_err(path, "must be a URL curl can use (%s)" % HttpResult.url_error(url))


## A `report` step files `value` for report field `field`.
func _check_solution_report(value: Variant, path: String) -> void:
	if not _expect_dict(value, path):
		return
	var step: Dictionary = value
	_check_keys(step, path, ["field", "value"])
	if _need(step, "field", path):
		var v: Variant = step["field"]
		var p: String = _key(path, "field")
		if not v is String:
			_err(p, "must be a report field id")
		elif not _report_fields.has(v) and _report_fields_ok:
			_err(p, 'unknown report field "%s"' % v)
	if _need(step, "value", path):
		_expect_string(step["value"], _key(path, "value"))


func _check_commands(value: Variant, path: String) -> void:
	if not _expect_array(value, path):
		return
	var list: Array = value
	if list.is_empty():
		_err(path, "needs at least one command")
	for i in list.size():
		if not list[i] is String or (list[i] as String).strip_edges().is_empty():
			_err("%s[%d]" % [path, i], "must be a non-empty command")


func _check_solution_link(value: Variant, path: String, used: Dictionary) -> int:
	if not _expect_dict(value, path):
		return 0
	var link: Dictionary = value
	_check_keys(link, path, ["a", "b"])
	var ends: Array[String] = []
	for end in ["a", "b"]:
		var port: String = ""
		if _need(link, end, path):
			port = _check_port(link[end], _key(path, end))
		ends.append(port)
	for i in ends.size():
		var port: String = ends[i]
		if port.is_empty():
			continue
		var p: String = _key(path, "a" if i == 0 else "b")
		if _reserved.has(port):
			_err(p, "%s is reserved; the player cannot cable it" % port)
		elif used.has(port):
			_err(p, "%s is already cabled" % port)
		used[port] = true
	return 1
