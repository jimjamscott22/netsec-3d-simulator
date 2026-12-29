class_name Arp
extends RefCounted
## Stateless ARP over a NetworkSim (M7). There is no cache: who an address
## resolves to is worked out when asked. A device in `Host.arp_spoof`'s list is
## impersonated whenever the spoofer's reply gets through, and switches that
## inspect ARP drop what their bindings and access lists don't allow.


## The address and MAC an ARP message claims, and the device that sent it, which
## is what a switch checks against its DHCP snooping bindings.
class Sender extends RefCounted:
	var device_id: String
	var ip: String
	var mac: String

	func _init(p_device_id: String, p_ip: String, p_mac: String) -> void:
		device_id = p_device_id
		ip = p_ip
		mac = p_mac


## Who answers `asker_id` asking for `ip` on one of its own networks.
static func resolve(net: NetworkSim, asker_id: String, ip: String) -> ArpResult:
	var asker: Device = net.get_device(asker_id)
	var addr: int = IPv4.parse(ip)
	if asker == null or asker is Switch or addr == IPv4.INVALID:
		return ArpResult.failure(ArpResult.Reason.NO_ANSWER)
	var from: Interface = null
	for iface: Interface in asker.interfaces.values():
		if not iface.has_address():
			continue
		if IPv4.parse(iface.ip) == addr:
			return ArpResult.failure(ArpResult.Reason.NO_ANSWER)
		if from == null and net.is_oper_up(iface.port()) \
				and IPv4.same_subnet(IPv4.parse(iface.ip), addr, IPv4.parse_mask(iface.mask)):
			from = iface
	if from == null:
		return ArpResult.failure(ArpResult.Reason.NO_ANSWER)
	var result: ArpResult = ArpResult.failure(ArpResult.Reason.NO_ANSWER)
	for owner: Interface in Resolver.owners(net, addr):
		if owner.device_id == asker_id or not _reaches(net, from, owner):
			continue
		result = answer(net, from, owner, ip)
		if result.ok:
			return result
	return result


## Who answers `from` asking for `ip`, which `owner` really has and can be
## reached from there: a spoofer of the owner if its reply gets through,
## otherwise the owner, otherwise BLOCKED.
static func answer(net: NetworkSim, from: Interface, owner: Interface, ip: String) -> ArpResult:
	for id: String in net.device_ids():
		var spoofer: Host = net.get_device(id) as Host
		if spoofer == null or id == from.device_id or not spoofer.arp_spoof.has(owner.device_id):
			continue
		var nic: Interface = spoofer.nic()
		# It has to pass the traffic on, so it needs its own path to the owner.
		if nic == null or not nic.has_address() or not _reaches(net, nic, owner):
			continue
		if _exchange(net, from, nic, ip):
			return ArpResult.answered(id, net.host_mac(id))
	if _exchange(net, from, owner, ip):
		return ArpResult.answered(owner.device_id, net.host_mac(owner.device_id))
	return ArpResult.failure(ArpResult.Reason.BLOCKED)


## Whether the request gets from `from` to `to`, and the reply claiming `ip`
## gets back. Without any inspecting switch there is nothing to drop it.
static func _exchange(net: NetworkSim, from: Interface, to: Interface, ip: String) -> bool:
	if not _anyone_inspects(net):
		return _reaches(net, from, to)
	var request := Sender.new(from.device_id, from.ip, net.host_mac(from.device_id))
	var reply := Sender.new(to.device_id, ip, net.host_mac(to.device_id))
	return _reaches(net, from, to, request) and _reaches(net, to, from, reply)


static func _reaches(net: NetworkSim, from: Interface, to: Interface, sender: Sender = null) -> bool:
	var tag: int = from.dot1q_vlan if from.is_sub() else 0
	return L2.find(net, L2.attachment_port(net, from), tag, L2.Mode.VLAN, to, false, sender) != null


static func _anyone_inspects(net: NetworkSim) -> bool:
	for id: String in net.device_ids():
		var sw: Switch = net.get_device(id) as Switch
		if sw != null and not sw.arp_inspection_vlans.is_empty():
			return true
	return false
