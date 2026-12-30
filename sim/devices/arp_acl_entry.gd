class_name ArpAclEntry
extends RefCounted
## `permit|deny ip host <ip> mac host <mac>` in an ARP access list (M7).

var permit: bool
var ip: String
## 12 lower-case hex digits, as `NetworkSim.host_mac` gives them.
var mac: String


func _init(p_permit: bool, p_ip: String, p_mac: String) -> void:
	permit = p_permit
	ip = p_ip
	mac = p_mac


func matches(p_ip: String, p_mac: String) -> bool:
	return ip == p_ip and mac == p_mac
