class_name SnoopBinding
extends RefCounted
## A lease a switch saw pass while snooping (task 6.3): which address a host was
## given, and the untrusted port and VLAN it was given it on.

var host_id: String
var ip: String
var vlan: int
## Canonical interface name on the switch.
var port: String


func _init(p_host_id: String, p_ip: String, p_vlan: int, p_port: String) -> void:
	host_id = p_host_id
	ip = p_ip
	vlan = p_vlan
	port = p_port
