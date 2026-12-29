class_name DeviceView
extends RefCounted
## Read-only snapshot of a device, deep-copied at creation. Accessors return
## fresh copies, so callers can never reach sim state through a view.

var _hostname: String
var _kind: Device.Kind
var _names: Array[String] = []
var _interfaces: Dictionary = {}
var _gateway: String = ""
var _locked: bool = false
var _vlans: Dictionary = {}
var _static_routes: Array = []
var _acls: Dictionary = {}
var _nat_rules: Array[Dictionary] = []
var _services: Array[Dictionary] = []
var _dhcp_snooping: Dictionary = {}
var _arp_inspection: Dictionary = {}


func _init(d: Device, oper: Dictionary[String, bool]) -> void:
	_hostname = d.hostname
	_kind = d.kind()
	for name: String in d.interfaces:
		var i: Interface = d.interfaces[name]
		_names.append(name)
		_interfaces[name] = {
			"name": i.full_name,
			"short_name": i.short_name,
			"admin_up": i.admin_up,
			"oper_up": oper.get(name, false),
			"ip": i.ip,
			"mask": i.mask,
			"peer": null if i.peer_port == "" else i.peer_port,
			"mode": i.mode,
			"access_vlan": i.access_vlan,
			"trunk_allowed_all": i.trunk_allowed_all,
			"trunk_allowed": i.trunk_allowed.duplicate(),
			"parent": i.parent,
			"dot1q_vlan": i.dot1q_vlan,
			"acl_in": i.acl_in,
			"acl_out": i.acl_out,
			"nat_role": i.nat_role,
		}
	if d is Host:
		_gateway = (d as Host).gateway
		_locked = (d as Host).locked
	if d is Server:
		# Only the listed keys, so nothing hidden can ride along in a service entry.
		for service: Variant in (d as Server).services:
			if service is Dictionary:
				_services.append({
					"id": str(service.get("id", "")),
					"port": ScenarioFields.to_int(service.get("port", 0)),
					"root": str(service.get("root", "")),
				})
	if d is Switch:
		_vlans = (d as Switch).vlans.duplicate()
		var trusted: Array[String] = []
		for name: String in _names:
			if (d.interfaces[name] as Interface).dhcp_trusted:
				trusted.append(name)
		_dhcp_snooping = {
			"enabled": (d as Switch).dhcp_snooping,
			"vlans": (d as Switch).snooping_vlans.duplicate(),
			"trusted_ports": trusted,
		}
		var arp_trusted: Array[String] = []
		for name: String in _names:
			if (d.interfaces[name] as Interface).arp_trusted:
				arp_trusted.append(name)
		_arp_inspection = {
			"vlans": (d as Switch).arp_inspection_vlans.duplicate(),
			"trusted_ports": arp_trusted,
		}
	if d is Router:
		_static_routes = (d as Router).static_routes.duplicate(true)
		var acls: Dictionary = (d as Router).acls
		for number: int in acls:
			var entries: Array[Dictionary] = []
			for e: AclEntry in acls[number]:
				entries.append({"permit": e.permit, "address": e.address, "wildcard": e.wildcard})
			_acls[number] = entries
		for rule: NatRule in (d as Router).nat_rules:
			_nat_rules.append({"inside_local": rule.inside_local, "inside_global": rule.inside_global})


func hostname() -> String:
	return _hostname


func kind() -> Device.Kind:
	return _kind


func interface_names() -> Array[String]:
	return _names.duplicate()


## A fresh copy per call; {} if the interface does not exist.
func interface(name: String) -> Dictionary:
	var key: String = IfName.normalize(name)
	if not _interfaces.has(key):
		return {}
	return (_interfaces[key] as Dictionary).duplicate(true)


func gateway() -> String:
	return _gateway


func locked() -> bool:
	return _locked


func vlans() -> Dictionary:
	return _vlans.duplicate()


## A switch's DHCP snooping: `{enabled: bool, vlans: Array[int] (ascending),
## trusted_ports: Array[String] (full names, in port order)}`. {} for other devices.
func dhcp_snooping() -> Dictionary:
	return _dhcp_snooping.duplicate(true)


## A switch's ARP inspection: `{vlans: Array[int] (ascending), trusted_ports:
## Array[String]}`. {} for other devices.
func arp_inspection() -> Dictionary:
	return _arp_inspection.duplicate(true)


func static_routes() -> Array:
	return _static_routes.duplicate(true)


## A router's standard ACLs: list number -> entries in order, each
## `{permit: bool, address: String, wildcard: String}`. Empty for other devices.
func acls() -> Dictionary:
	return _acls.duplicate(true)


## A router's static NAT mappings in order, each
## `{inside_local: String, inside_global: String}`. Empty for other devices.
func nat_rules() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for rule in _nat_rules:
		out.append(rule.duplicate())
	return out


## A server's services, each `{id: String, port: int, root: String}`, in
## declaration order; empty for any other device. Source files, vulns, accepted
## fixes, fixtures and exploits are never in a view.
func services() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for service in _services:
		out.append(service.duplicate())
	return out
