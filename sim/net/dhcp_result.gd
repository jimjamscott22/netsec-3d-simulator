class_name DhcpResult
extends RefCounted
## Outcome of NetworkSim.dhcp_check, dhcp_renew and dhcp_release (task 6.1).

enum Reason {
	NONE,
	NOT_A_HOST,
	## The host's addressing is static.
	NOT_DHCP,
	## No cable, or the port at the other end is shut.
	MEDIA_DISCONNECTED,
	## No server that hears the host has an address for it.
	NO_SERVER,
	## A release with nothing to give up.
	NO_LEASE,
}

var ok: bool = false
var reason: Reason = Reason.NONE
## False when a renew brought back the lease the host already had.
var changed: bool = false
## The offer (a copy); null for a failure or a release.
var lease: DhcpLease = null


static func offered(p_lease: DhcpLease) -> DhcpResult:
	var r := DhcpResult.new()
	r.ok = true
	r.lease = p_lease
	return r


static func released() -> DhcpResult:
	var r := DhcpResult.new()
	r.ok = true
	r.changed = true
	return r


static func failure(p_reason: Reason) -> DhcpResult:
	var r := DhcpResult.new()
	r.reason = p_reason
	return r
