class_name DhcpPool
extends RefCounted
## A router's DHCP pool and the addresses it has given out (task 6.1). Pools
## come from the scenario; no command builds one.

var name: String = ""
var network: String = ""
var mask: String = ""
var default_router: String = ""
## Whether this server beats others that hear the same request. A home router
## does: IOS pings an address twice to see that it is free before offering it.
var answers_first: bool = false
## Excluded ranges as [first, last] address ints, in the order given.
var excluded: Array[Array] = []
## Client device id -> the address it holds here.
var bindings: Dictionary[String, String] = {}


func exclude(first: String, last: String) -> void:
	excluded.append([IPv4.parse(first), IPv4.parse(last)])


## Whether an interface with this address and mask is on the pool's network.
func serves(ip: String, ip_mask: String) -> bool:
	var m: int = IPv4.parse_mask(mask)
	return IPv4.parse_mask(ip_mask) == m and IPv4.same_subnet(IPv4.parse(ip), IPv4.parse(network), m)


## The address `client_id` would get: the one it holds, else the lowest that is
## not excluded, bound to another client or in `in_use` (address int -> true).
## "" when none is left.
func offer(client_id: String, in_use: Dictionary[int, bool]) -> String:
	var held: int = IPv4.parse(bindings.get(client_id, ""))
	if held != IPv4.INVALID and not in_use.has(held):
		return IPv4.format(held)
	var taken: Dictionary[int, bool] = in_use.duplicate()
	for ip: String in bindings.values():
		taken[IPv4.parse(ip)] = true
	var base: int = IPv4.parse(network)
	var broadcast: int = base | (IPv4.MAX_ADDR ^ IPv4.parse_mask(mask))
	var addr: int = base + 1
	while addr < broadcast:
		var past: int = _past_exclusion(addr)
		if past > addr:
			addr = past
		elif taken.has(addr):
			addr += 1
		else:
			return IPv4.format(addr)
	return ""


## The address after the excluded range holding `addr`, or `addr` itself.
func _past_exclusion(addr: int) -> int:
	for r in excluded:
		var last: int = r[1]
		if addr >= r[0] and addr <= last:
			return last + 1
	return addr
