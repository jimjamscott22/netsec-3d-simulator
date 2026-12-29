class_name Host
extends Device

var gateway: String = ""
var locked: bool = false
## The NIC gets its addressing from DHCP. `lease` is null until a server answers
## and after a release; the NIC and `gateway` always hold the lease's values.
var dhcp: bool = false
var lease: DhcpLease = null
## Ids of the devices whose addresses this one answers ARP for, passing the
## traffic on (M7). Scenario data, hidden from views.
var arp_spoof: Array[String] = []


func kind() -> Kind:
	return Kind.HOST


## The first interface, or null if none has been added.
func nic() -> Interface:
	if interfaces.is_empty():
		return null
	return interfaces.values()[0]
