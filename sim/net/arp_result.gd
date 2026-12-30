class_name ArpResult
extends RefCounted
## Who answers when a device asks for an address (M7).

enum Reason {
	NONE,
	## An answer exists, but a switch inspecting ARP drops it or the request.
	BLOCKED,
	## Nothing on a shared network has the address.
	NO_ANSWER,
	## `arp_check` only: something else answers for the device asked about.
	SPOOFED,
}

var ok: bool = false
var reason: Reason = Reason.NONE
## The device that answered, which is not the owner when it spoofs.
var answerer_id: String = ""
## The answerer's MAC, 12 hex digits.
var mac: String = ""


## The name hints are keyed on: `ARP_SPOOFED`, `ARP_BLOCKED` and so on.
static func reason_name(r: Reason) -> String:
	return "ARP_" + Reason.keys()[r]


static func answered(p_id: String, p_mac: String) -> ArpResult:
	var r := ArpResult.new()
	r.ok = true
	r.answerer_id = p_id
	r.mac = p_mac
	return r


static func failure(p_reason: Reason) -> ArpResult:
	var r := ArpResult.new()
	r.reason = p_reason
	return r
