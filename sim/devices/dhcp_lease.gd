class_name DhcpLease
extends RefCounted
## The addressing a DHCP server gave one host (task 6.1). It never expires: the
## sim has no clock, and IOS can lease this way too (`lease infinite`).

## The device that gave it, and the address the host knows that server by.
var server_id: String = ""
var server_ip: String = ""
var ip: String = ""
var mask: String = ""
var gateway: String = ""


func copy() -> DhcpLease:
	var out := DhcpLease.new()
	out.server_id = server_id
	out.server_ip = server_ip
	out.ip = ip
	out.mask = mask
	out.gateway = gateway
	return out


func same_as(other: DhcpLease) -> bool:
	return (
		other != null and server_id == other.server_id and server_ip == other.server_ip
		and ip == other.ip and mask == other.mask and gateway == other.gateway
	)
