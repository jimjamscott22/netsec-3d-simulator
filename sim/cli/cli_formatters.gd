class_name CliFormatters
extends RefCounted
## All `show` output. Pure functions from sim state to text, golden-tested;
## command handlers never build IOS output themselves. Text has no trailing
## newline.

const IFACE_COL_MIN: int = 27
const IP_COL: int = 16
const METHOD_COL: int = 7
const STATUS_COL: int = 22

const VLAN_ID_COL: int = 5
const VLAN_NAME_COL: int = 33
const VLAN_STATUS_COL: int = 10
const VLAN_NAME_MAX: int = 32
const VLAN_PORTS_WIDTH: int = 31

## VLANs a real switch always lists; shown unless the switch defines the id.
const LEGACY_VLANS: Dictionary = {
	1002: "fddi-default",
	1003: "token-ring-default",
	1004: "fddinet-default",
	1005: "trnet-default",
}

const STATUS_ADMIN_DOWN: String = "administratively down"

const PING_COUNT: int = 5
const PING_SIZE: int = 100
const PING_TIMEOUT_SECONDS: int = 2

const WIN_PING_COUNT: int = 4
const WIN_PING_BYTES: int = 32
const WIN_PING_TTL: int = 128

## Column width of `show ip nat translations`.
const NAT_COLUMN: int = 19

## Column widths of `show ip dhcp binding`.
const DHCP_IP_COL: int = 20
const DHCP_COL: int = 24

## Column widths of `show ip dhcp snooping` and its `binding` table.
const SNOOP_TRUST_COLS: Array[int] = [23, 7, 16]
const SNOOP_BINDING_COLS: Array[int] = [18, 15, 10, 13, 4, 20]

## Column widths of Windows' `arp -a` and of the ARP inspection tables (M7).
const ARP_COLS: Array[int] = [22, 22, 7]
const DAI_VLAN_COLS: Array[int] = [9, 17, 12, 19, 10]
const DAI_LOG_COLS: Array[int] = [10, 4, 14, 15, 9]

## Windows-style shell. Each entry: summary for `help`, then usage lines.
const HOST_COMMAND_HELP: Dictionary = {
	"ipconfig": ["Displays the IP configuration of this computer.", ["ipconfig", "ipconfig /all", "ipconfig /release", "ipconfig /renew", "ipconfig /set <ip> <mask> <gateway>"]],
	"arp": ["Displays who each address on the local network resolves to.", ["arp -a"]],
	"ping": ["Tests the connection to another computer.", ["ping <ip address>"]],
	"curl": ["Requests a web page and prints what the server sends back.", ["curl <url>", "curl \"<url with spaces>\""]],
	"ssh": ["Opens a secure shell to a router or switch.", ["ssh -l <user> <ip address>"]],
	"help": ["Provides help information for commands.", ["help", "help <command>"]],
	"exit": ["Quits the command prompt.", ["exit"]],
}


## Physical interfaces in socket order, each followed by its subinterfaces
## (lowest tag first). This is the "canonical order" for show output.
static func ordered_interfaces(device: Device) -> Array[Interface]:
	var out: Array[Interface] = []
	for i: Interface in device.interfaces.values():
		if i.is_sub():
			continue
		out.append(i)
		var subs: Array[Interface] = []
		for other: Interface in device.interfaces.values():
			if other.parent == i.full_name:
				subs.append(other)
		subs.sort_custom(func(a: Interface, b: Interface) -> bool: return IfName.sub_id(a.full_name) < IfName.sub_id(b.full_name))
		out.append_array(subs)
	return out


# --- ping -------------------------------------------------------------------------


## IOS `ping` output. The core decides the outcome before anything is shown, so
## it is all-or-nothing: five `!` or five `.`. The reason a ping failed is never
## printed (the player works that out; mission hints read PingResult). The third
## line holds the five reply characters, which the terminal UI may reveal one at
## a time. Round-trip times are fixed multiples of the link count (1/2/4 ms per
## link), so output is deterministic.
static func ping_output(dst_ip: String, result: PingResult) -> String:
	var lines: PackedStringArray = [
		"Type escape sequence to abort.",
		"Sending %d, %d-byte ICMP Echos to %s, timeout is %d seconds:" % [PING_COUNT, PING_SIZE, dst_ip, PING_TIMEOUT_SECONDS],
	]
	if result.success:
		var links: int = maxi(result.hops.size() - 1, 1)
		lines.append("!".repeat(PING_COUNT))
		lines.append("Success rate is 100 percent (%d/%d), round-trip min/avg/max = %d/%d/%d ms" % [PING_COUNT, PING_COUNT, links, 2 * links, 4 * links])
	else:
		lines.append(".".repeat(PING_COUNT))
		lines.append("Success rate is 0 percent (0/%d)" % PING_COUNT)
	return "\n".join(lines)


# --- Windows-style host shell ---------------------------------------------------


## `ipconfig`. A NIC with no cable (or a shut switch port) reads "Media
## disconnected" and hides its addresses, as Windows does.
static func ipconfig(sim: NetworkSim, host: Host) -> String:
	var nic: Interface = host.nic()
	var lines: PackedStringArray = ["Windows IP Configuration", ""]
	lines.append("Ethernet adapter %s:" % (nic.full_name if nic != null else "Ethernet0"))
	lines.append("")
	if nic == null or not sim.is_oper_up(nic.port()):
		lines.append(_win_field("Media State . . . . . . . . . . . ", "Media disconnected"))
		lines.append(_win_field("Connection-specific DNS Suffix  . ", ""))
		return "\n".join(lines)
	lines.append(_win_field("Connection-specific DNS Suffix  . ", ""))
	lines.append(_win_field("IPv4 Address. . . . . . . . . . . ", nic.ip if nic.has_address() else ""))
	lines.append(_win_field("Subnet Mask . . . . . . . . . . . ", nic.mask if nic.has_address() else ""))
	lines.append(_win_field("Default Gateway . . . . . . . . . ", host.gateway))
	return "\n".join(lines)


## `ipconfig /all`: the host name, then the adapter with its MAC address and how
## it gets its addressing. The DHCP server line appears only with a lease.
static func ipconfig_all(sim: NetworkSim, host: Host) -> String:
	var nic: Interface = host.nic()
	var up: bool = sim.is_oper_up(nic.port())
	var lines: PackedStringArray = [
		"Windows IP Configuration", "",
		_win_field("Host Name . . . . . . . . . . . . ", host.hostname), "",
		"Ethernet adapter %s:" % nic.full_name, "",
	]
	if not up:
		lines.append(_win_field("Media State . . . . . . . . . . . ", "Media disconnected"))
	lines.append(_win_field("Connection-specific DNS Suffix  . ", ""))
	lines.append(_win_field("Physical Address. . . . . . . . . ", _grouped(sim.host_mac(host.id), 2, "-").to_upper()))
	lines.append(_win_field("DHCP Enabled. . . . . . . . . . . ", "Yes" if host.dhcp else "No"))
	if not up:
		return "\n".join(lines)
	lines.append(_win_field("IPv4 Address. . . . . . . . . . . ", (nic.ip + "(Preferred)") if nic.has_address() else ""))
	lines.append(_win_field("Subnet Mask . . . . . . . . . . . ", nic.mask if nic.has_address() else ""))
	lines.append(_win_field("Default Gateway . . . . . . . . . ", host.gateway))
	if host.lease != null:
		lines.append(_win_field("DHCP Server . . . . . . . . . . . ", host.lease.server_ip))
	return "\n".join(lines)


## What a failed `ipconfig /renew` or `/release` prints, in Windows' words.
static func dhcp_error(host: Host, reason: DhcpResult.Reason) -> String:
	var adapter: String = host.nic().full_name
	var text: String = ""
	match reason:
		DhcpResult.Reason.NO_SERVER:
			text = "An error occurred while renewing interface %s : unable to contact your DHCP server. Request has timed out." % adapter
		DhcpResult.Reason.NO_LEASE:
			text = "An error occurred while releasing interface %s : An address has not yet been associated with the network endpoint." % adapter
		DhcpResult.Reason.MEDIA_DISCONNECTED:
			text = "No operation can be performed on %s while it has its media disconnected." % adapter
		_:
			text = "The operation failed as no adapter is in the state permissible for\nthis operation."
	return "Windows IP Configuration\n\n" + text


## `text` cut into groups of `size` characters: a MAC address in the style of
## Windows (02-00-...) or IOS (0200.0000...).
static func _grouped(text: String, size: int, separator: String) -> String:
	var parts := PackedStringArray()
	for i in range(0, text.length(), size):
		parts.append(text.substr(i, size))
	return separator.join(parts)


static func _win_field(label: String, value: String) -> String:
	return "   " + label + ":" + ((" " + value) if not value.is_empty() else "")


## Windows `ping`. All or nothing, like the IOS one, and the failure reason is
## never shown. Times and TTL come from the routers crossed (hops minus the two
## end hosts): under 1 ms and TTL 128 with none, then +1 ms and -1 TTL each.
static func windows_ping(dst_ip: String, result: PingResult) -> String:
	var lines: PackedStringArray = ["Pinging %s with %d bytes of data:" % [dst_ip, WIN_PING_BYTES]]
	var routers: int = maxi(result.hops.size() - 2, 0)
	for n in WIN_PING_COUNT:
		if result.success:
			var elapsed: String = "time<1ms" if routers == 0 else "time=%dms" % routers
			lines.append("Reply from %s: bytes=%d %s TTL=%d" % [dst_ip, WIN_PING_BYTES, elapsed, WIN_PING_TTL - routers])
		else:
			lines.append("Request timed out.")
	var received: int = WIN_PING_COUNT if result.success else 0
	lines.append("")
	lines.append("Ping statistics for %s:" % dst_ip)
	lines.append("    Packets: Sent = %d, Received = %d, Lost = %d (%d%% loss)," % [
		WIN_PING_COUNT, received, WIN_PING_COUNT - received, 0 if result.success else 100
	])
	if result.success:
		lines.append("Approximate round trip times in milli-seconds:")
		lines.append("    Minimum = %dms, Maximum = %dms, Average = %dms" % [routers, routers, routers])
	return "\n".join(lines)


# --- curl ------------------------------------------------------------------------


## What `curl` prints: the body the server sent, or curl's error line.
static func curl(result: HttpResult) -> String:
	return result.body if result.ok() else result.error


## `help` with no topic: the command list.
static func host_help() -> String:
	var lines: PackedStringArray = ["For more information on a specific command, type HELP command-name"]
	for name: String in HOST_COMMAND_HELP:
		lines.append(name.to_upper().rpad(15) + str(HOST_COMMAND_HELP[name][0]))
	return "\n".join(lines)


## `help <command>`, or the Windows line for a command it doesn't know.
static func host_help_for(topic: String) -> String:
	var key: String = topic.to_lower()
	if not HOST_COMMAND_HELP.has(key):
		return 'This command is not supported by the help utility.  Try "%s /?".' % topic
	var entry: Array = HOST_COMMAND_HELP[key]
	return "%s\n\n%s" % [entry[0], "\n".join(PackedStringArray(entry[1]))]


## One-line usage shown when a command is given arguments it can't use.
static func host_usage(command: String) -> String:
	var key: String = command.to_lower()
	if not HOST_COMMAND_HELP.has(key):
		return ""
	var usage: Array = HOST_COMMAND_HELP[key][1]
	return "Usage: " + "\n       ".join(PackedStringArray(usage))


# --- show ip interface brief ------------------------------------------------------


static func ip_interface_brief(sim: NetworkSim, device_id: String) -> String:
	var device: Device = sim.get_device(device_id)
	if device == null:
		return ""
	var list: Array[Interface] = ordered_interfaces(device)
	var name_col: int = IFACE_COL_MIN
	for i in list:
		name_col = maxi(name_col, i.full_name.length() + 1)
	var lines: PackedStringArray = [
		"Interface".rpad(name_col) + "IP-Address".rpad(IP_COL) + "OK? " + "Method".rpad(METHOD_COL) + "Status".rpad(STATUS_COL) + "Protocol"
	]
	for i in list:
		var state: Array[String] = _line_state(sim, i)
		var address: String = i.ip if i.has_address() else "unassigned"
		var method: String = "manual" if i.has_address() else "unset"
		lines.append(i.full_name.rpad(name_col) + address.rpad(IP_COL) + "YES " + method.rpad(METHOD_COL) + state[0].rpad(STATUS_COL) + state[1])
	return "\n".join(lines)


## [status, protocol]. A subinterface whose parent is shut down reads
## "administratively down" too, as on IOS.
static func _line_state(sim: NetworkSim, i: Interface) -> Array[String]:
	var admin_down: bool = not i.admin_up
	if i.is_sub():
		var parent: Interface = sim.interface_at("%s:%s" % [i.device_id, i.parent])
		admin_down = admin_down or parent == null or not parent.admin_up
	if admin_down:
		return [STATUS_ADMIN_DOWN, "down"]
	if sim.is_oper_up(i.port()):
		return ["up", "up"]
	return ["down", "down"]


# --- show ip route ----------------------------------------------------------------


const ROUTE_CODES: PackedStringArray = [
	"Codes: L - local, C - connected, S - static, R - RIP, M - mobile, B - BGP",
	"       D - EIGRP, EX - EIGRP external, O - OSPF, IA - OSPF inter area",
	"       N1 - OSPF NSSA external type 1, N2 - OSPF NSSA external type 2",
	"       E1 - OSPF external type 1, E2 - OSPF external type 2",
	"       i - IS-IS, su - IS-IS summary, L1 - IS-IS level-1, L2 - IS-IS level-2",
	"       ia - IS-IS inter area, * - candidate default, U - per-user static route",
	"       o - ODR, P - periodic downloaded static route, H - NHRP, l - LISP",
	"       a - application route",
	"       + - replicated route, % - next hop override, p - overrides from PfR",
]
## Column where the destination starts: on its own line, and under a
## "is subnetted" header.
const ROUTE_COL_TOP: int = 6
const ROUTE_COL_SUBNET: int = 9


## IOS 15 `show ip route`. Connected (C) and local (L) routes come from
## interfaces that have an address and are up/up. A static route (S, or S* for
## the default route) is shown when its next hop is inside one of those
## connected subnets and no connected or local route has the same prefix. Routes are
## sorted by address, then prefix length, and grouped under their classful
## network the way IOS does ("is subnetted" / "is variably subnetted").
static func ip_route(sim: NetworkSim, device_id: String) -> String:
	var router: Router = sim.get_device(device_id) as Router
	if router == null:
		return ""
	var routes: Array[Dictionary] = _route_table(sim, router)
	var gateway: String = "Gateway of last resort is not set"
	for r: Dictionary in routes:
		if r["code"] == "S*":
			gateway = "Gateway of last resort is %s to network 0.0.0.0" % r["via"][0]
	var lines: PackedStringArray = ROUTE_CODES.duplicate()
	lines.append("")
	lines.append(gateway)
	if routes.is_empty():
		return "\n".join(lines)
	lines.append("")
	var n: int = 0
	while n < routes.size():
		var r: Dictionary = routes[n]
		var major_prefix: int = _classful_prefix(r["addr"])
		if major_prefix < 0 or r["prefix"] < major_prefix:
			lines.append_array(_route_lines(r, true, ROUTE_COL_TOP))
			n += 1
			continue
		var major: int = IPv4.network(r["addr"], IPv4.prefix_to_mask(major_prefix))
		var group: Array[Dictionary] = []
		while n < routes.size() and routes[n]["prefix"] >= major_prefix \
				and IPv4.network(routes[n]["addr"], IPv4.prefix_to_mask(major_prefix)) == major:
			group.append(routes[n])
			n += 1
		if group.size() == 1 and group[0]["prefix"] == major_prefix:
			lines.append_array(_route_lines(group[0], true, ROUTE_COL_TOP))
			continue
		var masks: Dictionary = {}
		for g: Dictionary in group:
			masks[g["prefix"]] = true
		if masks.size() == 1:
			lines.append("%s%s/%d is subnetted, %d subnets" % [" ".repeat(ROUTE_COL_TOP), IPv4.format(major), group[0]["prefix"], group.size()])
		else:
			lines.append("%s%s/%d is variably subnetted, %d subnets, %d masks" % [" ".repeat(ROUTE_COL_TOP), IPv4.format(major), major_prefix, group.size(), masks.size()])
		for g: Dictionary in group:
			lines.append_array(_route_lines(g, masks.size() > 1, ROUTE_COL_SUBNET))
	return "\n".join(lines)


## Each route: {addr, prefix, code, iface (C/L), via (S: next hops in the
## order they were added)}, sorted by address, prefix, then code.
static func _route_table(sim: NetworkSim, router: Router) -> Array[Dictionary]:
	var routes: Array[Dictionary] = []
	var connected: Array[Dictionary] = []  # {net, mask}
	var local_ips: Array[int] = []
	for i: Interface in ordered_interfaces(router):
		if not i.has_address() or not sim.is_oper_up(i.port()):
			continue
		var ip: int = IPv4.parse(i.ip)
		var mask: int = IPv4.parse_mask(i.mask)
		var prefix: int = IPv4.mask_to_prefix(mask)
		connected.append({"net": IPv4.network(ip, mask), "mask": mask})
		local_ips.append(ip)
		if prefix < 32:
			routes.append({"addr": IPv4.network(ip, mask), "prefix": prefix, "code": "C", "iface": i.full_name})
		routes.append({"addr": ip, "prefix": 32, "code": "L", "iface": i.full_name})
	var statics: Dictionary = {}  # "addr/prefix" -> route
	for entry: Dictionary in router.static_routes:
		var net: int = IPv4.parse(entry.get("network", ""))
		var mask: int = IPv4.parse_mask(entry.get("mask", ""))
		var via: int = IPv4.parse(entry.get("next_hop", ""))
		if net == IPv4.INVALID or mask == IPv4.INVALID or via == IPv4.INVALID:
			continue
		var reachable: bool = false
		# A local /32 beats a static to the router's own address, as the
		# resolver treats that address as the router's own.
		var shadowed: bool = IPv4.mask_to_prefix(mask) == 32 and local_ips.has(net)
		for c: Dictionary in connected:
			reachable = reachable or IPv4.same_subnet(c["net"], via, c["mask"])
			shadowed = shadowed or (c["net"] == net and c["mask"] == mask)
		if not reachable or shadowed:
			continue
		var prefix: int = IPv4.mask_to_prefix(mask)
		var key: String = "%d/%d" % [net, prefix]
		if not statics.has(key):
			var code: String = "S*" if prefix == 0 else "S"
			statics[key] = {"addr": net, "prefix": prefix, "code": code, "via": PackedStringArray()}
			routes.append(statics[key])
		var hops: PackedStringArray = statics[key]["via"]
		if not hops.has(IPv4.format(via)):
			hops.append(IPv4.format(via))
			statics[key]["via"] = hops
	routes.sort_custom(_route_before)
	return routes


static func _route_before(a: Dictionary, b: Dictionary) -> bool:
	if a["addr"] != b["addr"]:
		return a["addr"] < b["addr"]
	if a["prefix"] != b["prefix"]:
		return a["prefix"] < b["prefix"]
	return a["code"] < b["code"]


## The route's line, plus one continuation line per extra next hop.
static func _route_lines(r: Dictionary, with_prefix: bool, col: int) -> PackedStringArray:
	var dest: String = IPv4.format(r["addr"])
	if with_prefix:
		dest += "/%d" % r["prefix"]
	var head: String = String(r["code"]).rpad(col) + dest
	if r["code"] == "C" or r["code"] == "L":
		return PackedStringArray([head + " is directly connected, " + r["iface"]])
	var hops: PackedStringArray = r["via"]
	var out := PackedStringArray([head + " [1/0] via " + hops[0]])
	for k in range(1, hops.size()):
		out.append(" ".repeat(head.length() + 1) + "[1/0] via " + hops[k])
	return out


## The prefix of the classful network `addr` is in (A /8, B /16, C /24), or -1
## for class D and E.
static func _classful_prefix(addr: int) -> int:
	var first: int = (addr >> 24) & 0xFF
	if first < 128:
		return 8
	if first < 192:
		return 16
	if first < 224:
		return 24
	return -1


# --- show vlan brief --------------------------------------------------------------


## Access ports sit under their VLAN; trunk ports and ports assigned to a VLAN
## the switch doesn't have are listed nowhere, as on IOS.
static func vlan_brief(sw: Switch) -> String:
	var rows: Dictionary = {}  # id -> {name, status, ports}
	for id: int in sw.vlans:
		rows[id] = {"name": sw.vlans[id], "status": "active", "ports": [] as Array[String]}
	for id: int in LEGACY_VLANS:
		if not rows.has(id):
			rows[id] = {"name": LEGACY_VLANS[id], "status": "act/unsup", "ports": [] as Array[String]}
	for i in ordered_interfaces(sw):
		if i.mode == Interface.Mode.ACCESS and rows.has(i.access_vlan) and sw.vlans.has(i.access_vlan):
			(rows[i.access_vlan]["ports"] as Array[String]).append(i.short_name)
	var lines: PackedStringArray = [
		"VLAN".rpad(VLAN_ID_COL) + "Name".rpad(VLAN_NAME_COL) + "Status".rpad(VLAN_STATUS_COL) + "Ports",
		"-".repeat(VLAN_ID_COL - 1) + " " + "-".repeat(VLAN_NAME_COL - 1) + " " + "-".repeat(VLAN_STATUS_COL - 1) + " " + "-".repeat(VLAN_PORTS_WIDTH),
	]
	var ids: Array = rows.keys()
	ids.sort()
	for id: int in ids:
		var row: Dictionary = rows[id]
		var port_lines: Array[String] = _wrap_ports(row["ports"])
		var head: String = str(id).rpad(VLAN_ID_COL) + str(row["name"]).substr(0, VLAN_NAME_MAX).rpad(VLAN_NAME_COL)
		if port_lines.is_empty():
			lines.append((head + str(row["status"])).strip_edges(false, true))
			continue
		lines.append(head + str(row["status"]).rpad(VLAN_STATUS_COL) + port_lines[0])
		for n in range(1, port_lines.size()):
			lines.append(" ".repeat(VLAN_ID_COL + VLAN_NAME_COL + VLAN_STATUS_COL) + port_lines[n])
	return "\n".join(lines)


## Fills each line with as many "Fa0/1, Fa0/2" entries as fit the Ports column.
static func _wrap_ports(names: Array[String]) -> Array[String]:
	var out: Array[String] = []
	var cur: String = ""
	for n in names:
		var joined: String = n if cur.is_empty() else cur + ", " + n
		if not cur.is_empty() and joined.length() > VLAN_PORTS_WIDTH:
			out.append(cur)
			cur = n
		else:
			cur = joined
	if not cur.is_empty():
		out.append(cur)
	return out


# --- show running-config ----------------------------------------------------------


## Sections in a fixed order: hostname, enable secret (hashed), local users
## (hashed, in the order they were added), domain name, VLANs, interfaces,
## static routes, static NAT (task 5.2), ACLs (task 5.1), then the lines
## (`line con 0` and the vty lines), as on IOS.
static func running_config(device: Device) -> String:
	var body: PackedStringArray = ["!", "hostname " + device.hostname, "!"]
	if not device.enable_secret.is_empty():
		body.append_array(["enable secret 5 " + secret_hash(device.enable_secret), "!"])
	if not device.users.is_empty():
		for username: String in device.users:
			body.append("username %s secret 5 %s" % [username, secret_hash(str(device.users[username]))])
		body.append("!")
	if device is Router:
		body.append_array(_dhcp_section(device as Router))
	if not device.domain_name.is_empty():
		body.append_array(["ip domain-name " + device.domain_name, "!"])
	if device is Switch:
		body.append_array(_snooping_section(device as Switch))
		body.append_array(_arp_section(device as Switch))
		body.append_array(_vlan_section(device as Switch))
	for i in ordered_interfaces(device):
		body.append("interface " + i.full_name)
		body.append_array(_interface_lines(device, i))
		body.append("!")
	if device is Router:
		body.append_array(_route_section(device as Router))
		body.append_array(_nat_section(device as Router))
		body.append_array(_acl_section(device as Router))
	body.append_array(_line_section(device))
	body.append("end")
	var text: String = "\n".join(body)
	return "Building configuration...\n\nCurrent configuration : %d bytes\n%s" % [text.to_utf8_buffer().size(), text]


## A stand-in for IOS's type 5 hash: stable for a given secret, never the
## secret itself.
static func secret_hash(secret: String) -> String:
	var digest: String = secret.md5_text()
	return "$1$%s$%s" % [digest.substr(0, 4), digest.substr(4, 22)]


## `line con 0`, then the vty lines in runs of identical settings. Line
## passwords show as typed, as on IOS without `service password-encryption`. IOS keeps
## 0-4 and 5-15 as separate blocks even when they match, so runs never cross 4/5.
static func _line_section(device: Device) -> PackedStringArray:
	var out := PackedStringArray()
	if device.vty_lines.is_empty():
		return out
	out.append("line con 0")
	if not device.console_password.is_empty():
		out.append(" password " + device.console_password)
	if device.console_login:
		out.append(" login")
	var first: int = 0
	for n in range(1, device.vty_lines.size() + 1):
		var ends: bool = n == device.vty_lines.size() or n == 5 or not device.vty_lines[n].same_as(device.vty_lines[first])
		if not ends:
			continue
		out.append("line vty %d %d" % [first, n - 1] if n - 1 > first else "line vty %d" % first)
		var line: VtyLine = device.vty_lines[first]
		if not line.password.is_empty():
			out.append(" password " + line.password)
		if line.login_local:
			out.append(" login local")
		elif line.login:
			out.append(" login")
		if line.transport_ssh:
			out.append(" transport input ssh")
		first = n
	out.append("!")
	return out


## What `crypto key generate rsa` prints. The modulus is fixed (no prompt).
static func rsa_key_output(device: Device) -> String:
	return "\n".join(PackedStringArray([
		"The name for the keys will be: %s.%s" % [device.hostname, device.domain_name],
		"% The key modulus size is 1024 bits",
		"% Generating 1024 bit RSA keys, keys will be non-exportable...",
		"[OK]",
	]))


static func _vlan_section(sw: Switch) -> PackedStringArray:
	var out := PackedStringArray()
	var ids: Array = sw.vlans.keys()
	ids.sort()
	for id: int in ids:
		if id == 1:
			continue
		out.append("vlan %d" % id)
		if sw.vlans[id] != "VLAN%04d" % id:
			out.append(" name " + str(sw.vlans[id]))
		out.append("!")
	return out


static func _interface_lines(device: Device, i: Interface) -> PackedStringArray:
	var out := PackedStringArray()
	if device is Router:
		if i.is_sub() and i.dot1q_vlan > 0:
			out.append(" encapsulation dot1Q %d" % i.dot1q_vlan)
		out.append(" ip address %s %s" % [i.ip, i.mask] if i.has_address() else " no ip address")
		if i.acl_in != 0:
			out.append(" ip access-group %d in" % i.acl_in)
		if i.acl_out != 0:
			out.append(" ip access-group %d out" % i.acl_out)
		if i.nat_role == NatRule.Role.INSIDE:
			out.append(" ip nat inside")
		elif i.nat_role == NatRule.Role.OUTSIDE:
			out.append(" ip nat outside")
	elif i.mode == Interface.Mode.TRUNK:
		if not i.trunk_allowed_all:
			var allowed: Array[int] = i.trunk_allowed.duplicate()
			allowed.sort()
			out.append(" switchport trunk allowed vlan " + ",".join(PackedStringArray(allowed.map(func(v: int) -> String: return str(v)))))
		out.append(" switchport mode trunk")
	elif i.access_vlan != 1:
		# A default port prints nothing, as on IOS, so "mode access" is only
		# shown on a port that has been given a VLAN.
		out.append(" switchport access vlan %d" % i.access_vlan)
		out.append(" switchport mode access")
	if i.dhcp_trusted:
		out.append(" ip dhcp snooping trust")
	if i.arp_trusted:
		out.append(" ip arp inspection trust")
	if not i.admin_up:
		out.append(" shutdown")
	return out


## `ip nat inside source static` lines in the order entered, then `!`.
static func _nat_section(router: Router) -> PackedStringArray:
	var out := PackedStringArray()
	for rule: NatRule in router.nat_rules:
		out.append(rule.config_text())
	if not out.is_empty():
		out.append("!")
	return out


## `show ip dhcp binding` (task 6.2): the heading, then one line per lease in
## address order. The client id is IOS's: hardware type 01, then the MAC.
static func dhcp_bindings(sim: NetworkSim, router: Router) -> String:
	var out: PackedStringArray = [
		"Bindings from all pools not associated with VRF:",
		"IP address".rpad(DHCP_IP_COL) + "Client-ID/".rpad(DHCP_COL) + "Lease expiration".rpad(DHCP_COL) + "Type",
		" ".repeat(DHCP_IP_COL) + "Hardware address/",
		" ".repeat(DHCP_IP_COL) + "User name",
	]
	if router == null or router.dhcp_pool == null:
		return "\n".join(out)
	var bindings: Dictionary[String, String] = router.dhcp_pool.bindings
	var clients: Array[String] = bindings.keys()
	clients.sort_custom(func(a: String, b: String) -> bool: return IPv4.parse(bindings[a]) < IPv4.parse(bindings[b]))
	for id in clients:
		var client_id: String = _grouped("01" + sim.host_mac(id), 4, ".")
		out.append(bindings[id].rpad(DHCP_IP_COL) + client_id.rpad(DHCP_COL) + "Infinite".rpad(DHCP_COL) + "Automatic")
	return "\n".join(out)


## PC `arp -a` (M7): every other address on the adapter's network that answers
## now, in address order. There is no cache, so nothing stale is listed.
static func arp_table(sim: NetworkSim, host: Host) -> String:
	var nic: Interface = host.nic()
	var none: String = "No ARP Entries Found."
	if nic == null or not nic.has_address():
		return none
	var mine: int = IPv4.parse(nic.ip)
	var mask: int = IPv4.parse_mask(nic.mask)
	var addresses: Dictionary[int, bool] = {}
	for id: String in sim.device_ids():
		for i: Interface in sim.get_device(id).interfaces.values():
			if i.has_address() and IPv4.parse(i.ip) != mine and IPv4.same_subnet(mine, IPv4.parse(i.ip), mask):
				addresses[IPv4.parse(i.ip)] = true
	var sorted: Array[int] = addresses.keys()
	sorted.sort()
	var rows := PackedStringArray()
	for addr in sorted:
		var r: ArpResult = sim.arp_resolve(host.id, IPv4.format(addr))
		if r.ok:
			rows.append("  " + _row([IPv4.format(addr), _grouped(r.mac, 2, "-").to_upper(), "dynamic"], ARP_COLS, ""))
	if rows.is_empty():
		return none
	var out: PackedStringArray = [
		"", "Interface: %s --- 0x2" % nic.ip,
		"  " + _row(["Internet Address", "Physical Address", "Type"], ARP_COLS, ""),
	]
	out.append_array(rows)
	return "\n".join(out)


## `show ip arp inspection` (M7): the extra checks, which are not modelled, and
## the inspected VLANs. A VLAN is active once it exists.
static func arp_inspection(sw: Switch) -> String:
	var out: PackedStringArray = [
		"",
		"Source Mac Validation      : Disabled",
		"Destination Mac Validation : Disabled",
		"IP Address Validation      : Disabled",
		"",
		" " + _row(["Vlan", "Configuration", "Operation", "ACL Match", "Static ACL"], DAI_VLAN_COLS, ""),
		" " + _row(["----", "-------------", "---------", "---------", "----------"], DAI_VLAN_COLS, ""),
	]
	for vlan in sw.arp_inspection_vlans:
		var list_name: String = sw.arp_filters.get(vlan, "")
		out.append(" " + _row([
			str(vlan).lpad(4), "Enabled", "Active" if sw.vlans.has(vlan) else "Inactive",
			list_name, "" if list_name.is_empty() else "No",
		], DAI_VLAN_COLS, ""))
	return "\n".join(out)


## `show ip arp inspection log` (M7): what is being dropped now, not a history.
static func arp_inspection_log(sim: NetworkSim, switch_id: String) -> String:
	var out: PackedStringArray = [
		_row(["Interface", "Vlan", "Sender MAC", "Sender IP", "Reason"], DAI_LOG_COLS, "  "),
		_row(["---------", "----", "--------------", "---------------", "---------"], DAI_LOG_COLS, "  "),
	]
	for d: Dictionary in sim.arp_drops(switch_id):
		out.append(_row([
			IfName.short_name(d["port"]), str(d["vlan"]), _grouped(d["mac"], 4, "."), d["ip"],
			"ACL Deny" if d["by_list"] else "DHCP Deny",
		], DAI_LOG_COLS, "  "))
	return "\n".join(out)


static func arp_access_lists(sw: Switch) -> String:
	var out := PackedStringArray()
	for list_name: String in sw.arp_acls:
		out.append("ARP access list " + list_name)
		for e: ArpAclEntry in sw.arp_acls[list_name]:
			out.append("    " + _arp_entry_text(e))
	return "\n".join(out)


static func _arp_entry_text(e: ArpAclEntry) -> String:
	return "%s ip host %s mac host %s" % ["permit" if e.permit else "deny", e.ip, _grouped(e.mac, 4, ".")]


## The access lists, then the inspection commands, each line as typed.
static func _arp_section(sw: Switch) -> PackedStringArray:
	var out := PackedStringArray()
	for list_name: String in sw.arp_acls:
		out.append("arp access-list " + list_name)
		for e: ArpAclEntry in sw.arp_acls[list_name]:
			out.append(" " + _arp_entry_text(e))
		out.append("!")
	var commands := PackedStringArray()
	for vlan in sw.arp_inspection_vlans:
		commands.append("ip arp inspection vlan %d" % vlan)
	for vlan: int in sw.arp_filters:
		commands.append("ip arp inspection filter %s vlan %d" % [sw.arp_filters[vlan], vlan])
	if not commands.is_empty():
		out.append_array(commands)
		out.append("!")
	return out


## The snooping VLANs, one line each so that every line can be typed back in,
## then the global command, then `!`.
static func _snooping_section(sw: Switch) -> PackedStringArray:
	var out := PackedStringArray()
	for vlan in sw.snooping_vlans:
		out.append("ip dhcp snooping vlan %d" % vlan)
	if sw.dhcp_snooping:
		out.append("ip dhcp snooping")
	if not out.is_empty():
		out.append("!")
	return out


## `show ip dhcp snooping` (task 6.3): on or off, the VLANs, and the trusted
## ports. Option 82 and the rate limit are not modelled, so IOS's lines about
## them are left out. A VLAN is operational once snooping is on and it exists.
static func dhcp_snooping(sw: Switch) -> String:
	if sw == null:
		return ""
	var running: Array[int] = sw.snooping_vlans.filter(func(v: int) -> bool: return sw.snoops(v) and sw.vlans.has(v))
	var out: PackedStringArray = [
		"Switch DHCP snooping is " + ("enabled" if sw.dhcp_snooping else "disabled"),
		"DHCP snooping is configured on following VLANs:",
		_vlan_list(sw.snooping_vlans),
		"DHCP snooping is operational on following VLANs:",
		_vlan_list(running),
		"",
		"DHCP snooping trust/rate is configured on the following Interfaces:",
		"",
		_row(["Interface", "Trusted", "Rate limit (pps)"], SNOOP_TRUST_COLS, "    "),
		_rule(SNOOP_TRUST_COLS, "    "),
	]
	for i in ordered_interfaces(sw):
		if i.dhcp_trusted:
			out.append(_row([i.full_name, "yes", "unlimited"], SNOOP_TRUST_COLS, "    "))
	return "\n".join(out)


## `show ip dhcp snooping binding` (task 6.3): the leases this switch saw while
## snooping, in address order.
static func dhcp_snooping_bindings(sim: NetworkSim, sw: Switch) -> String:
	if sw == null:
		return ""
	var out: PackedStringArray = [
		_row(["MacAddress", "IpAddress", "Lease(sec)", "Type", "VLAN", "Interface"], SNOOP_BINDING_COLS, "  "),
		_rule(SNOOP_BINDING_COLS, "  "),
	]
	var bindings: Array[SnoopBinding] = sw.snooping_bindings.values()
	bindings.sort_custom(func(a: SnoopBinding, b: SnoopBinding) -> bool: return IPv4.parse(a.ip) < IPv4.parse(b.ip))
	for b in bindings:
		var mac: String = _grouped(sim.host_mac(b.host_id), 2, ":").to_upper()
		out.append(_row([mac, b.ip, "infinite", "dhcp-snooping", str(b.vlan), b.port], SNOOP_BINDING_COLS, "  "))
	out.append("Total number of bindings: %d" % bindings.size())
	return "\n".join(out)


static func _vlan_list(ids: Array[int]) -> String:
	return "none" if ids.is_empty() else ",".join(PackedStringArray(ids.map(func(v: int) -> String: return str(v))))


## `cells` padded to `widths`, with no trailing spaces.
static func _row(cells: Array[String], widths: Array[int], gap: String) -> String:
	var parts := PackedStringArray()
	for n in cells.size():
		parts.append(cells[n].rpad(widths[n]))
	return gap.join(parts).rstrip(" ")


static func _rule(widths: Array[int], gap: String) -> String:
	return gap.join(PackedStringArray(widths.map(func(w: int) -> String: return "-".repeat(w))))


## The excluded addresses, then the pool, each followed by `!`.
static func _dhcp_section(router: Router) -> PackedStringArray:
	var out := PackedStringArray()
	var pool: DhcpPool = router.dhcp_pool
	if pool == null:
		return out
	for r in pool.excluded:
		var first: String = IPv4.format(r[0])
		var last: String = IPv4.format(r[1])
		out.append("ip dhcp excluded-address " + (first if first == last else first + " " + last))
	if not out.is_empty():
		out.append("!")
	out.append_array([
		"ip dhcp pool " + pool.name,
		" network %s %s" % [pool.network, pool.mask],
		" default-router " + pool.default_router,
		" lease infinite",
		"!",
	])
	return out


## `show ip nat translations` (task 5.2): one line per static mapping, in the
## order entered. Static entries are always listed; with no outside party the
## outside columns read `---`, as IOS shows them. Empty with no mappings.
static func nat_translations(router: Router) -> String:
	if router == null or router.nat_rules.is_empty():
		return ""
	var out: PackedStringArray = [
		"Pro " + "Inside global".rpad(NAT_COLUMN) + "Inside local".rpad(NAT_COLUMN) + "Outside local".rpad(NAT_COLUMN) + "Outside global"
	]
	for rule: NatRule in router.nat_rules:
		out.append("--- " + rule.inside_global.rpad(NAT_COLUMN) + rule.inside_local.rpad(NAT_COLUMN) + "---".rpad(NAT_COLUMN) + "---")
	return "\n".join(out)


## `access-list <n> <entry>` lines, lowest list first, then `!`.
static func _acl_section(router: Router) -> PackedStringArray:
	var out := PackedStringArray()
	for number: int in _acl_numbers(router):
		for e: AclEntry in router.acls[number]:
			out.append("access-list %d %s" % [number, e.config_text()])
	if not out.is_empty():
		out.append("!")
	return out


static func _acl_numbers(router: Router) -> Array:
	var numbers: Array = router.acls.keys()
	numbers.sort()
	return numbers


## `show access-lists` (task 5.1): each list, lowest number first, with IOS's
## sequence numbers (10, 20, ...). Match counts are left out: they would need
## the pure core to count pings, and IOS shows none until a list has matched.
static func access_lists(router: Router) -> String:
	var out := PackedStringArray()
	if router == null:
		return ""
	for number: int in _acl_numbers(router):
		out.append("Standard IP access list %d" % number)
		var seq: int = 10
		for e: AclEntry in router.acls[number]:
			out.append("    %d %s" % [seq, _acl_show_text(e)])
			seq += 10
	return "\n".join(out)


static func _acl_show_text(e: AclEntry) -> String:
	var action: String = "permit" if e.permit else "deny  "
	if e.is_any():
		return action + " any"
	if e.is_host():
		return action + " " + e.address
	return "%s %s, wildcard bits %s" % [action, e.address, e.wildcard]


static func _route_section(router: Router) -> PackedStringArray:
	var out := PackedStringArray()
	for entry: Dictionary in router.static_routes:
		out.append("ip route %s %s %s" % [entry.get("network", ""), entry.get("mask", ""), entry.get("next_hop", "")])
	if not out.is_empty():
		out.append("!")
	return out
