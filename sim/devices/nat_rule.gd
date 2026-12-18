class_name NatRule
extends RefCounted
## One `ip nat inside source static <local> <global>` mapping (task 5.2,
## references/ios-cli.md): a one-to-one translation between an inside host's
## own address (inside local) and the address the outside sees (inside global).

## An interface's side of the translation (`ip nat inside` / `ip nat outside`).
enum Role { NONE, INSIDE, OUTSIDE }

var inside_local: String = ""
var inside_global: String = ""


## Null when either address is not a dotted quad.
static func make(local: String, global: String) -> NatRule:
	var l: int = IPv4.parse(local)
	var g: int = IPv4.parse(global)
	if l == IPv4.INVALID or g == IPv4.INVALID:
		return null
	var rule := NatRule.new()
	rule.inside_local = IPv4.format(l)
	rule.inside_global = IPv4.format(g)
	return rule


func local_addr() -> int:
	return IPv4.parse(inside_local)


func global_addr() -> int:
	return IPv4.parse(inside_global)


func same_as(other: NatRule) -> bool:
	return other != null and local_addr() == other.local_addr() and global_addr() == other.global_addr()


func config_text() -> String:
	return "ip nat inside source static %s %s" % [inside_local, inside_global]


## The rule translating inside-local `addr`, or null.
static func by_local(rules: Array, addr: int) -> NatRule:
	for rule: NatRule in rules:
		if rule.local_addr() == addr:
			return rule
	return null


## The rule translating to inside-global `addr`, or null.
static func by_global(rules: Array, addr: int) -> NatRule:
	for rule: NatRule in rules:
		if rule.global_addr() == addr:
			return rule
	return null
