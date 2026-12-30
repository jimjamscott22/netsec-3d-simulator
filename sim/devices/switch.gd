class_name Switch
extends Device

## VLAN 1 always exists.
var vlans: Dictionary[int, String] = {1: "default"}
## `ip dhcp snooping` (task 6.3) and the VLANs it is set for. It takes both.
var dhcp_snooping: bool = false
var snooping_vlans: Array[int] = []
## The binding table: host id -> the lease seen for it.
var snooping_bindings: Dictionary[String, SnoopBinding] = {}
## `ip arp inspection vlan` (M7), the ARP access lists by name, and the list
## `ip arp inspection filter` applies to a VLAN.
var arp_inspection_vlans: Array[int] = []
var arp_acls: Dictionary[String, Array] = {}
var arp_filters: Dictionary[int, String] = {}


func _init(p_id: String) -> void:
	super(p_id)
	make_vty_lines()


func kind() -> Kind:
	return Kind.SWITCH


func factory_hostname() -> String:
	return "Switch"


func add_vlan(vlan_id: int, vlan_name: String) -> bool:
	if vlan_id < 1 or vlan_id > 4094:
		return false
	vlans[vlan_id] = vlan_name
	return true


func remove_vlan(vlan_id: int) -> bool:
	if vlan_id == 1 or not vlans.has(vlan_id):
		return false
	vlans.erase(vlan_id)
	return true


## Whether DHCP snooping acts in this VLAN.
func snoops(vlan_id: int) -> bool:
	return dhcp_snooping and snooping_vlans.has(vlan_id)


func inspects(vlan_id: int) -> bool:
	return arp_inspection_vlans.has(vlan_id)


## Whether inspection lets this ARP message in on an untrusted port: the VLAN's
## access list decides if an entry matches, otherwise the snooping bindings.
func arp_allows(vlan_id: int, sender: Arp.Sender) -> bool:
	for entry: ArpAclEntry in arp_acls.get(arp_filters.get(vlan_id, ""), []):
		if entry.matches(sender.ip, sender.mac):
			return entry.permit
	var b: SnoopBinding = snooping_bindings.get(sender.device_id)
	return b != null and b.vlan == vlan_id and b.ip == sender.ip


## Forgets the bindings of VLANs that are no longer snooped.
func prune_snooping_bindings() -> void:
	for host_id: String in snooping_bindings.keys():
		if not snoops(snooping_bindings[host_id].vlan):
			snooping_bindings.erase(host_id)
