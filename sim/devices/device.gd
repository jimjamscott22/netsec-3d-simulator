class_name Device
extends RefCounted
## Base device. State is plain data; mutation goes through NetworkSim.

enum Kind { ROUTER, SWITCH, HOST, SERVER }

var id: String
var hostname: String
## Insertion order is socket order.
var interfaces: Dictionary[String, Interface] = {}
var enable_secret: String = ""
## `line console 0`: the password, and whether `login` asks for it. Hosts have
## no console line.
var console_password: String = ""
var console_login: bool = false
var users: Dictionary = {}
## Routers and switches have VtyLine.COUNT lines (see make_vty_lines); hosts none.
var vty_lines: Array[VtyLine] = []
var domain_name: String = ""
var has_rsa_key: bool = false


func _init(p_id: String) -> void:
	id = p_id
	hostname = p_id


## Overridden by every subclass.
func kind() -> Kind:
	return Kind.HOST


func make_vty_lines() -> void:
	vty_lines.clear()
	for n in VtyLine.COUNT:
		vty_lines.append(VtyLine.new())


## The hostname a fresh device of this kind has on IOS ("Router", "Switch"),
## which `crypto key generate rsa` refuses to name a key after.
func factory_hostname() -> String:
	return ""


## Whether opening this device's console asks for a password first. `login`
## without a password asks for nothing, so a player can't lock themselves out.
func console_locked() -> bool:
	return console_login and not console_password.is_empty()


func add_interface(i: Interface) -> void:
	interfaces[i.full_name] = i


func interface(name: String) -> Interface:
	return interfaces.get(IfName.normalize(name))
