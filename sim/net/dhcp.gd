class_name Dhcp
extends RefCounted
## Stateless DHCP over a NetworkSim (task 6.1): which server answers a host's
## request, and with what. NetworkSim applies the result. No packets and no
## clock: a server is a router whose pool matches the interface it hears the
## host on, and the order they answer in is fixed.


## The offer `host_id` would take now: from a pool that `answers_first` if one
## can be heard, then by device id. A server with no free address stays silent.
static func discover(net: NetworkSim, host_id: String) -> DhcpResult:
	var problem: DhcpResult.Reason = client_problem(net, host_id)
	if problem != DhcpResult.Reason.NONE:
		return DhcpResult.failure(problem)
	var host: Host = net.get_device(host_id)
	var best: DhcpLease = null
	for id: String in net.device_ids():
		var iface: Interface = _serving_interface(net, host, id)
		if iface == null:
			continue
		var pool: DhcpPool = (net.get_device(id) as Router).dhcp_pool
		if best != null and not pool.answers_first:
			continue
		var ip: String = pool.offer(host.id, _addresses_in_use(net, iface, host.id))
		if ip.is_empty():
			continue
		best = DhcpLease.new()
		best.server_id = id
		best.server_ip = iface.ip
		best.ip = ip
		best.mask = pool.mask
		best.gateway = pool.default_router
		if pool.answers_first:
			break
	return DhcpResult.offered(best) if best != null else DhcpResult.failure(DhcpResult.Reason.NO_SERVER)


## Why this device can't use DHCP right now, or NONE.
static func client_problem(net: NetworkSim, host_id: String) -> DhcpResult.Reason:
	var host: Host = net.get_device(host_id) as Host
	if host == null or host.nic() == null:
		return DhcpResult.Reason.NOT_A_HOST
	if not host.dhcp:
		return DhcpResult.Reason.NOT_DHCP
	if not net.is_oper_up(host.nic().port()):
		return DhcpResult.Reason.MEDIA_DISCONNECTED
	return DhcpResult.Reason.NONE


## Whether DHCP server `server_id` and the host can talk.
static func hears(net: NetworkSim, host: Host, server_id: String) -> bool:
	return _serving_interface(net, host, server_id) != null


## The router's interface on its pool's network that can get an offer to
## the host over L2; null if there is none.
static func _serving_interface(net: NetworkSim, host: Host, router_id: String) -> Interface:
	var router: Router = net.get_device(router_id) as Router
	if router == null or router.dhcp_pool == null:
		return null
	for iface: Interface in router.interfaces.values():
		if not iface.has_address() or not router.dhcp_pool.serves(iface.ip, iface.mask):
			continue
		if not net.is_oper_up(iface.port()):
			continue
		if L2.reaches(net, L2.attachment_port(net, iface), iface.dot1q_vlan, L2.Mode.VLAN, host.nic()):
			return iface
	return null


## The server's own address and every one that answers it on that network, apart
## from the client's: a server pings an address before it offers it.
static func _addresses_in_use(net: NetworkSim, iface: Interface, client_id: String) -> Dictionary[int, bool]:
	var used: Dictionary[int, bool] = {IPv4.parse(iface.ip): true}
	for e: L2Endpoint in L2.reach(net, L2.attachment_port(net, iface), iface.dot1q_vlan, L2.Mode.VLAN):
		var device: Device = net.get_device(IfName.port_device(e.port))
		if device.id == client_id:
			continue
		for other: Interface in device.interfaces.values():
			if not other.has_address() or L2.attachment_port(net, other) != e.port:
				continue
			if (other.dot1q_vlan if other.is_sub() else 0) == e.tag:
				used[IPv4.parse(other.ip)] = true
	return used
