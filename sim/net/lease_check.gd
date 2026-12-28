class_name LeaseCheck
extends RefCounted
## Whether a host holds, and would get again, a lease from one particular DHCP
## server (NetworkSim.lease_check, task 6.4). The names of FailReason are also
## hint keys in a scenario.

enum FailReason {
	NONE,
	## No offer arrives, and snooping dropped one from the server.
	DHCP_BLOCKED,
	## No offer arrives for another reason: `problem` says which.
	DHCP_NO_SERVER,
	## A renew now would get the lease from the server at `offered_by` instead.
	DHCP_WRONG_SERVER,
	## A renew now would get the right server, but the host hasn't renewed.
	DHCP_STALE_LEASE,
}

var ok: bool = false
var reason: FailReason = FailReason.NONE
## DHCP_NO_SERVER only: why the host got no offer.
var problem: DhcpResult.Reason = DhcpResult.Reason.NONE
## DHCP_WRONG_SERVER only: the address of the server that would answer.
var offered_by: String = ""


static func reason_name(r: FailReason) -> String:
	return FailReason.keys()[r]


## The reasons in the order they are checked. Both halves matter: a lease alone
## would pass by shutting a rogue server's port just long enough to renew.
static func of(net: NetworkSim, host_id: String, server_id: String) -> LeaseCheck:
	var r := LeaseCheck.new()
	var now: DhcpResult = Dhcp.discover(net, host_id)
	var host: Host = net.get_device(host_id) as Host
	if not now.ok:
		if now.reason == DhcpResult.Reason.NO_SERVER and Dhcp.offer_from(net, host, server_id, false) != null:
			r.reason = FailReason.DHCP_BLOCKED
		else:
			r.reason = FailReason.DHCP_NO_SERVER
			r.problem = now.reason
	elif now.lease.server_id != server_id:
		r.reason = FailReason.DHCP_WRONG_SERVER
		r.offered_by = now.lease.server_ip
	elif host.lease == null or host.lease.server_id != server_id:
		r.reason = FailReason.DHCP_STALE_LEASE
	else:
		r.ok = true
	return r
