class_name AclEntry
extends RefCounted
## One line of a numbered standard ACL (1-99): permit or deny by source
## address only (task 5.1, references/ios-cli.md). The address is stored with
## its wildcard bits cleared, as IOS does, so `deny 192.168.10.5 0.0.0.255`
## reads back as `deny 192.168.10.0 0.0.0.255`.

## Which way an `ip access-group` filters traffic on an interface.
enum Direction { IN, OUT }

const STD_MIN: int = 1
const STD_MAX: int = 99
const ANY_WILDCARD: String = "255.255.255.255"
const HOST_WILDCARD: String = "0.0.0.0"

var permit: bool = true
var address: String = ""
var wildcard: String = HOST_WILDCARD


## Null when `addr` or `wild` is not a dotted-quad address.
static func make(p_permit: bool, addr: String, wild: String) -> AclEntry:
	var a: int = IPv4.parse(addr)
	var w: int = IPv4.parse(wild)
	if a == IPv4.INVALID or w == IPv4.INVALID:
		return null
	var e := AclEntry.new()
	e.permit = p_permit
	e.address = IPv4.format(a & (~w & IPv4.MAX_ADDR))
	e.wildcard = IPv4.format(w)
	return e


static func is_standard_number(n: int) -> bool:
	return n >= STD_MIN and n <= STD_MAX


## True when `src` matches: the bits the wildcard leaves at 0 must be equal.
func matches(src: int) -> bool:
	var care: int = ~IPv4.parse(wildcard) & IPv4.MAX_ADDR
	return (src & care) == (IPv4.parse(address) & care)


func is_any() -> bool:
	return wildcard == ANY_WILDCARD


func is_host() -> bool:
	return wildcard == HOST_WILDCARD


func same_as(other: AclEntry) -> bool:
	return permit == other.permit and address == other.address and wildcard == other.wildcard


## The entry as `show running-config` writes it after `access-list <n> `:
## `deny   192.168.10.0 0.0.0.255`, `permit any`, `permit 10.0.0.5`.
func config_text() -> String:
	var action: String = "permit" if permit else "deny  "
	if is_any():
		return action + " any"
	if is_host():
		return action + " " + address
	return "%s %s %s" % [action, address, wildcard]


## Whether a packet from `src` passes the list. Entries are checked top down and
## the first match decides; a list with entries ends in an implicit deny. An
## empty or missing list permits everything, as on IOS.
static func permits(entries: Array, src: int) -> bool:
	if entries.is_empty():
		return true
	for e: AclEntry in entries:
		if e.matches(src):
			return e.permit
	return false
