class_name ScenarioLoader
extends RefCounted
## Turns a scenario that ScenarioValidator has already passed into devices, links
## and a ScenarioView. It does no checking of its own: NetworkSim.load_scenario
## validates first and calls this only for a valid file, so a half-built network
## never exists. Pure data in, objects out; NetworkSim installs the result.


## Devices in file order, with their starting config applied. No cables yet.
static func build_devices(data: Dictionary) -> Array[Device]:
	var out: Array[Device] = []
	for entry: Dictionary in data["devices"]:
		var d: Device = DeviceModels.build(entry["model"], entry["id"])
		if entry.has("hostname"):
			d.hostname = entry["hostname"]
		_apply_config(d, entry.get("config", {}))
		out.append(d)
	return out


## Start cables as `{a, b, locked}` with canonical ports; `locked` defaults to false.
static func start_links(data: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for link: Dictionary in data["links"]:
		out.append({
			"a": _canonical_port(link["a"]),
			"b": _canonical_port(link["b"]),
			"locked": link.get("locked", false),
		})
	return out


static func reserved_ports(data: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for port: String in data.get("reserved_ports", []):
		out.append(_canonical_port(port))
	return out


## The scenario's log files in file order; empty when it declares none.
static func log_files(data: Dictionary) -> Array[LogFile]:
	var out: Array[LogFile] = []
	for entry: Dictionary in data.get("logs", []):
		out.append(LogFile.from_entries(entry["source"], entry["file"], entry["lines"]))
	return out


## Each `report` objective's `equals`, by the field it checks.
static func report_answers(data: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for obj: Dictionary in data["objectives"]:
		if obj["type"] == "report":
			out[obj["field"]] = obj["equals"]
	return out


## The player's report, or null when the scenario has none.
static func build_report(data: Dictionary) -> ReportState:
	if not data.has("report"):
		return null
	return ReportState.from_scenario(data["report"], report_answers(data))


static func spare_cables(data: Dictionary) -> int:
	return ScenarioFields.to_int(data.get("spare_cables", 0))


static func build_view(data: Dictionary) -> ScenarioView:
	var devices: Array = []
	for entry: Dictionary in data["devices"]:
		var model: String = entry["model"]
		devices.append({
			"id": entry["id"],
			"kind": DeviceModels.kind_of(model),
			"model": model,
			"hostname": entry.get("hostname", entry["id"]),
			"rack": entry.get("rack", ""),
			"slot": ScenarioFields.to_int(entry.get("slot", 0)),
			"desk": entry.get("desk", ""),
			"interfaces": DeviceModels.interface_names(model),
		})
	var hints: Array = []
	for hint: Dictionary in data.get("hints", []):
		hints.append({"reason": hint["reason"], "text": hint["text"]})
	var logs: Array = []
	for entry: Dictionary in data.get("logs", []):
		logs.append({"source": entry["source"], "file": entry["file"], "lines": (entry["lines"] as Array).size()})
	var report: Dictionary = data.get("report", {})
	var report_fields: Array = []
	for field: Dictionary in report.get("fields", []):
		var options: Array[String] = []
		options.assign(field.get("options", []))
		report_fields.append({
			"id": field["id"],
			"label": field["label"],
			"kind": ReportState.Kind[(field["kind"] as String).to_upper()],
			"options": options,
		})
	return ScenarioView.new(
		data["id"],
		data["title"],
		data["briefing"],
		spare_cables(data),
		hints,
		devices,
		start_links(data),
		reserved_ports(data),
		logs,
		report_fields,
		ScenarioFields.to_int(report.get("max_attempts", ReportState.DEFAULT_MAX_ATTEMPTS)) if report.has("fields") else 0,
	)


static func _canonical_port(port: String) -> String:
	return "%s:%s" % [IfName.port_device(port), IfName.normalize(IfName.port_iface(port))]


static func _apply_config(d: Device, cfg: Dictionary) -> void:
	if cfg.has("enable_secret"):
		d.enable_secret = cfg["enable_secret"]
	if cfg.has("console_password"):
		d.console_password = cfg["console_password"]
		d.console_login = true
	if d is Host:  # includes Server
		_apply_host(d as Host, cfg)
	elif d is Switch:
		_apply_switch(d as Switch, cfg)
	elif d is Router:
		_apply_router(d as Router, cfg)


static func _apply_host(host: Host, cfg: Dictionary) -> void:
	var nic: Interface = host.nic()
	if cfg.has("ip"):
		nic.ip = cfg["ip"]
		nic.mask = cfg["mask"]
	host.gateway = cfg.get("gateway", "")
	host.locked = cfg.get("locked", false)
	host.dhcp = cfg.get("dhcp", false)  # NetworkSim gets the lease once the links exist
	host.arp_spoof.assign(cfg.get("arp_spoof", []))
	if host is Server:
		_apply_server(host as Server, cfg)


## Services, source files, then vulns, which mark their regions in the files.
## The validator guarantees each region is inside its file and alone in it.
static func _apply_server(s: Server, cfg: Dictionary) -> void:
	for service: Dictionary in cfg.get("services", []):
		s.services.append({
			"id": service["id"],
			"port": ScenarioFields.to_int(service["port"]),
			"root": service["root"],
		})
	var files: Dictionary = cfg.get("files", {})
	for path: String in files:
		s.files[path] = SourceFile.new(path, files[path])
	for entry: Dictionary in cfg.get("vulns", []):
		var v: Vuln = Vuln.from_entry(entry)
		s.files[v.file].mark_region(v.id, v.first_line, v.last_line)
		s.vulns.append(v)


static func _apply_switch(s: Switch, cfg: Dictionary) -> void:
	var vlans: Dictionary = cfg.get("vlans", {})
	for key: String in vlans:
		s.add_vlan(ScenarioFields.parse_vlan_key(key), vlans[key])
	var interfaces: Dictionary = cfg.get("interfaces", {})
	for written: String in interfaces:
		_apply_interface(s.interface(written), interfaces[written])
	if cfg.has("dhcp_snooping"):
		var snooping: Dictionary = cfg["dhcp_snooping"]
		s.dhcp_snooping = true
		for vlan: Variant in snooping["vlans"]:
			s.snooping_vlans.append(ScenarioFields.to_int(vlan))
		s.snooping_vlans.sort()
		for port: String in snooping["trusted_ports"]:
			s.interface(port).dhcp_trusted = true


## Physical interfaces first, then subinterfaces, which need their parent to exist.
static func _apply_router(r: Router, cfg: Dictionary) -> void:
	var routes: Array = cfg.get("routes", [])
	for route: Dictionary in routes:
		r.static_routes.append({
			"network": route["network"],
			"mask": route["mask"],
			"next_hop": route["next_hop"],
		})
	var acls: Dictionary = cfg.get("acls", {})
	for key: String in acls:
		var entries: Array = []
		for e: Dictionary in acls[key]:
			var any: bool = e["source"] == "any"
			entries.append(AclEntry.make(
				e["action"] == "permit",
				"0.0.0.0" if any else e["source"],
				AclEntry.ANY_WILDCARD if any else e.get("wildcard", AclEntry.HOST_WILDCARD),
			))
		r.acls[ScenarioFields.parse_acl_key(key)] = entries
	if cfg.has("dhcp_pool"):
		r.dhcp_pool = _build_dhcp_pool(cfg["dhcp_pool"])
	var interfaces: Dictionary = cfg.get("interfaces", {})
	for written: String in interfaces:
		if not IfName.is_subinterface(IfName.normalize(written)):
			_apply_interface(r.interface(written), interfaces[written])
	for written: String in interfaces:
		if IfName.is_subinterface(IfName.normalize(written)):
			_apply_interface(r.add_subinterface(written), interfaces[written])


static func _build_dhcp_pool(entry: Dictionary) -> DhcpPool:
	var pool := DhcpPool.new()
	pool.name = entry["name"]
	pool.network = entry["network"]
	pool.mask = entry["mask"]
	pool.default_router = entry["default_router"]
	pool.answers_first = entry.get("answers_first", false)
	for r: Dictionary in entry.get("excluded", []):
		pool.exclude(r["from"], r["to"])
	return pool


## `fields` holds only keys the validator allows for this device type.
static func _apply_interface(i: Interface, fields: Dictionary) -> void:
	if fields.has("admin_up"):
		i.admin_up = fields["admin_up"]
	if fields.has("ip"):
		i.ip = fields["ip"]
		i.mask = fields["mask"]
	if fields.has("dot1q_vlan"):
		i.dot1q_vlan = ScenarioFields.to_int(fields["dot1q_vlan"])
	if fields.has("acl_in"):
		i.acl_in = ScenarioFields.to_int(fields["acl_in"])
	if fields.has("acl_out"):
		i.acl_out = ScenarioFields.to_int(fields["acl_out"])
	if fields.has("mode"):
		i.mode = Interface.Mode.TRUNK if fields["mode"] == "trunk" else Interface.Mode.ACCESS
	if fields.has("access_vlan"):
		i.access_vlan = ScenarioFields.to_int(fields["access_vlan"])
	if fields.has("trunk_allowed"):
		i.trunk_allowed_all = false
		i.trunk_allowed.clear()
		for vlan: Variant in fields["trunk_allowed"]:
			i.trunk_allowed.append(ScenarioFields.to_int(vlan))
