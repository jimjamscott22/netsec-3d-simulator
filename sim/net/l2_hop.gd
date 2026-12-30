class_name L2Hop
extends RefCounted
## One switch a frame crossed on its way to an L2Endpoint: the VLAN it was in
## there (0 outside VLAN mode) and the port it left by.

var switch_id: String
var vlan: int
## Canonical interface name on that switch.
var out_port: String


func _init(p_switch_id: String, p_vlan: int, p_out_port: String) -> void:
	switch_id = p_switch_id
	vlan = p_vlan
	out_port = p_out_port
