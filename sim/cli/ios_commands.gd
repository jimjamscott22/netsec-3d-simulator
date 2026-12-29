class_name IosCommands
extends RefCounted
## The IOS config commands (SPEC §5, references/ios-cli.md): M1's, plus M4's
## `enable secret` and `username … secret` (task 4.1) and the SSH setup:
## `ip domain-name`, `crypto key generate rsa`, `line vty`, `transport input
## ssh` and `login local` (task 4.2), and the router's `ip route` with
## `show ip route` (task 4.3), and the `ssh -l` client (task 4.4), and standard
## ACLs with `ip access-group` and `show access-lists` (task 5.1), and static
## NAT with `show ip nat translations` (task 5.2), and console passwords
## (`line console 0`, `password`, `login`), and a router's
## `show ip dhcp binding` (task 6.2), and DHCP snooping on switches (task 6.3). Routers and switches get separate command tables, so a command that only exists on the
## other kind is rejected by the parser with the `^` marker, as on IOS. Context
## rules the parser can't see (a subinterface-only command on a physical port)
## are checked in the handlers. Handlers change state only through NetworkSim.

const PRIV: CliMode.Id = CliMode.Id.PRIV_EXEC
const G: CliMode.Id = CliMode.Id.GLOBAL_CONFIG
const IFACE: CliMode.Id = CliMode.Id.INTERFACE_CONFIG
const VLAN: CliMode.Id = CliMode.Id.VLAN_CONFIG
const LINE: CliMode.Id = CliMode.Id.LINE_CONFIG
const ARP_ACL: CliMode.Id = CliMode.Id.ARP_ACL_CONFIG
## `context_line()` in `line console 0`.
const CONSOLE_LINE: String = "console 0"

static var _router_registry: CommandRegistry = null
static var _switch_registry: CommandRegistry = null


## The shared command table for this device's CLI, or null for a device that has
## no IOS CLI (hosts and servers use their own shells).
static func registry_for(device: Device) -> CommandRegistry:
	if device is Router:
		if _router_registry == null:
			_router_registry = build_router_registry()
		return _router_registry
	if device is Switch:
		if _switch_registry == null:
			_switch_registry = build_switch_registry()
		return _switch_registry
	return null


static func build_router_registry() -> CommandRegistry:
	var reg := CommandRegistry.new()
	CliSession.register_core(reg)
	_register_common(reg)
	_add(reg, IFACE, "ip address <ipv4> <mask>", _h_ip_address, "Set the IP address of an interface", true)
	_add(reg, IFACE, "encapsulation dot1q <vlan-id>", _h_encapsulation, "IEEE 802.1Q Virtual LAN", false)
	reg.describe(IFACE, "ip", "Interface Internet Protocol config commands")
	reg.describe(IFACE, "ip address", "Set the IP address of an interface")
	reg.describe(IFACE, "encapsulation", "Set encapsulation type for an interface")
	reg.describe(IFACE, "encapsulation dot1q", "IEEE 802.1Q Virtual LAN")
	# `no ip route <net> <mask>` drops every route to the prefix, so the
	# two-argument form is a pattern of its own.
	_add(reg, G, "ip route <ipv4> <mask>", _h_ip_route, "Establish static routes", true)
	_add(reg, G, "ip route <ipv4> <mask> <ipv4>", _h_ip_route, "Forwarding router's address", true)
	_add_show(reg, "show ip route", _h_show_ip_route, "IP routing table")
	_register_acls(reg)
	_register_nat(reg)
	_add_show(reg, "show ip dhcp binding", _h_show_dhcp_binding, "DHCP address bindings")
	_describe_show(reg, "show ip dhcp", "Show items in the DHCP database")
	return reg


## Standard ACLs (task 5.1). Every `access-list` form is negatable because IOS
## deletes the whole list on `no access-list <n> ...`, whatever follows the number.
static func _register_acls(reg: CommandRegistry) -> void:
	_add(reg, G, "access-list <acl-std>", _h_access_list, "IP standard access list", true)
	reg.describe(G, "access-list", "Add an access list entry")
	for action: String in ["permit", "deny"]:
		var handler: Callable = _h_acl_permit if action == "permit" else _h_acl_deny
		var base: String = "access-list <acl-std> " + action
		_add(reg, G, base + " any", handler, "Any source host", true)
		_add(reg, G, base + " host <ipv4>", handler, "Host address", true)
		_add(reg, G, base + " <ipv4>", handler, "Address to match", true)
		_add(reg, G, base + " <ipv4> <ipv4>", handler, "Wildcard bits", true)
		reg.describe(G, base + " host", "A single host address")
	reg.describe(G, "access-list <acl-std> permit", "Specify packets to forward")
	reg.describe(G, "access-list <acl-std> deny", "Specify packets to reject")
	_add(reg, IFACE, "ip access-group <acl-std> in", _h_access_group_in, "inbound packets", true)
	_add(reg, IFACE, "ip access-group <acl-std> out", _h_access_group_out, "outbound packets", true)
	reg.describe(IFACE, "ip access-group", "Specify access control for packets")
	reg.describe(IFACE, "ip access-group <acl-std>", "IP standard access list")
	_add_show(reg, "show access-lists", _h_show_access_lists, "List access lists")


## Static NAT (task 5.2): the interface roles, the one-to-one mapping and
## `show ip nat translations`.
static func _register_nat(reg: CommandRegistry) -> void:
	_add(reg, IFACE, "ip nat inside", _h_nat_inside, "Inside interface for address translation", true)
	_add(reg, IFACE, "ip nat outside", _h_nat_outside, "Outside interface for address translation", true)
	reg.describe(IFACE, "ip nat", "NAT interface commands")
	_add(reg, G, "ip nat inside source static <ipv4> <ipv4>", _h_nat_static, "Inside global IP address", true)
	reg.describe(G, "ip nat", "NAT configuration commands")
	reg.describe(G, "ip nat inside", "Inside address translation")
	reg.describe(G, "ip nat inside source", "Source address translation")
	reg.describe(G, "ip nat inside source static", "Specify static local->global mapping")
	reg.describe(G, "ip nat inside source static <ipv4>", "Inside local IP address")
	_add_show(reg, "show ip nat translations", _h_show_nat_translations, "Translation entries")
	_describe_show(reg, "show ip nat", "IP NAT information")


static func build_switch_registry() -> CommandRegistry:
	var reg := CommandRegistry.new()
	CliSession.register_core(reg)
	_register_common(reg)
	_add(reg, G, "vlan <vlan-id>", _h_vlan, "ISL VLAN IDs 1-4094", false)
	reg.describe(G, "vlan", "VLAN commands")
	_add(reg, VLAN, "name <word>", _h_vlan_name, "The ASCII name for the VLAN", false)
	_add(reg, IFACE, "switchport mode access", _h_mode_access, "Set trunking mode to ACCESS unconditionally", false)
	_add(reg, IFACE, "switchport mode trunk", _h_mode_trunk, "Set trunking mode to TRUNK unconditionally", false)
	_add(reg, IFACE, "switchport access vlan <vlan-id>", _h_access_vlan, "VLAN ID of the VLAN when this port is in access mode", false)
	reg.describe(IFACE, "switchport", "Set switching mode characteristics")
	reg.describe(IFACE, "switchport mode", "Set trunking mode of the interface")
	reg.describe(IFACE, "switchport access", "Set access mode characteristics of the interface")
	reg.describe(IFACE, "switchport access vlan", "Set VLAN when interface is in access mode")
	_add_show(reg, "show vlan brief", _h_show_vlan_brief, "VTP all VLAN status in brief")
	_describe_show(reg, "show vlan", "VTP VLAN status")
	_register_snooping(reg)
	_register_arp(reg)
	return reg


## Dynamic ARP Inspection and ARP access lists (M7), switches only.
static func _register_arp(reg: CommandRegistry) -> void:
	_add(reg, G, "ip arp inspection vlan <vlan-id>", _h_arp_vlan, "Enable ARP inspection on a VLAN", true)
	_add(reg, G, "ip arp inspection filter <word> vlan <vlan-id>", _h_arp_filter, "ARP access list to check a VLAN against", true)
	reg.describe(G, "ip arp", "IP ARP global configuration commands")
	reg.describe(G, "ip arp inspection", "ARP inspection")
	reg.describe(G, "ip arp inspection vlan", "Enable ARP inspection on a VLAN")
	reg.describe(G, "ip arp inspection filter", "ARP access list to check a VLAN against")
	_add(reg, IFACE, "ip arp inspection trust", _h_arp_trust, "Trust ARP arriving on this port", true)
	reg.describe(IFACE, "ip arp", "Configure ARP features")
	reg.describe(IFACE, "ip arp inspection", "ARP inspection")
	_add(reg, G, "arp access-list <word>", _h_arp_acl, "Name of the ARP access list", true)
	reg.describe(G, "arp", "Set a static ARP entry")
	reg.describe(G, "arp access-list", "Name an ARP access list")
	reg.register(ARP_ACL, "permit ip host <ipv4> mac host <mac>", _h_arp_permit, "Sender MAC address", true)
	reg.register(ARP_ACL, "deny ip host <ipv4> mac host <mac>", _h_arp_deny, "Sender MAC address", true)
	for verb: String in ["permit", "deny"]:
		reg.describe(ARP_ACL, verb, "Specify packets to " + ("forward" if verb == "permit" else "reject"))
		reg.describe(ARP_ACL, verb + " ip", "Specify sender IP address")
		reg.describe(ARP_ACL, verb + " ip host", "Single sender host")
		reg.describe(ARP_ACL, verb + " ip host <ipv4> mac", "Specify sender MAC address")
	_add_show(reg, "show ip arp inspection", _h_show_arp_inspection, "ARP inspection")
	_add_show(reg, "show ip arp inspection log", _h_show_arp_log, "ARP messages being dropped")
	_add_show(reg, "show arp access-list", _h_show_arp_acl, "ARP access lists")
	_describe_show(reg, "show ip arp", "IP ARP table")
	_describe_show(reg, "show arp", "ARP table")


static func _h_arp_vlan(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	if args.is_empty():
		return CliResult.failure(CommandRegistry.ERR_INCOMPLETE)
	return _rejected(ctx.sim().set_arp_inspection_vlan(ctx.device_id(), args[0], not negated), _first_word(negated))


## `no` removes the filter only when it names the list that is applied.
static func _h_arp_filter(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	if args.size() < 2:
		return CliResult.failure(CommandRegistry.ERR_INCOMPLETE)
	var sw: Switch = ctx.sim().get_device(ctx.device_id()) as Switch
	if negated and sw.arp_filters.get(args[1], "") != args[0]:
		return CliResult.ok_output("")
	return _rejected(ctx.sim().set_arp_filter(ctx.device_id(), "" if negated else args[0], args[1]), _first_word(negated))


static func _h_arp_trust(ctx: CliSession, _args: Array, negated: bool) -> CliResult:
	return _rejected(ctx.sim().set_arp_trust(_port(ctx), not negated), _first_word(negated))


static func _h_arp_acl(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	if args.is_empty():
		return CliResult.failure(CommandRegistry.ERR_INCOMPLETE)
	if negated:
		return _rejected(ctx.sim().remove_arp_acl(ctx.device_id(), args[0]), 1)
	var r: ConfigResult = ctx.sim().add_arp_acl(ctx.device_id(), args[0])
	if r.ok:
		ctx.enter_arp_acl(args[0])
	return _rejected(r, 0)


static func _h_arp_permit(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	return _arp_entry(ctx, args, true, negated)


static func _h_arp_deny(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	return _arp_entry(ctx, args, false, negated)


static func _arp_entry(ctx: CliSession, args: Array, permit: bool, negated: bool) -> CliResult:
	if args.size() < 2:
		return CliResult.failure(CommandRegistry.ERR_INCOMPLETE)
	var ip: String = IPv4.format(args[0])
	var r: ConfigResult
	if negated:
		r = ctx.sim().remove_arp_acl_entry(ctx.device_id(), ctx.context_arp_acl(), permit, ip, args[1])
	else:
		r = ctx.sim().add_arp_acl_entry(ctx.device_id(), ctx.context_arp_acl(), permit, ip, args[1])
	return _rejected(r, _first_word(negated))


static func _h_show_arp_inspection(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.arp_inspection(ctx.sim().get_device(ctx.device_id()) as Switch))


static func _h_show_arp_log(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.arp_inspection_log(ctx.sim(), ctx.device_id()))


static func _h_show_arp_acl(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.arp_access_lists(ctx.sim().get_device(ctx.device_id()) as Switch))


static func _register_snooping(reg: CommandRegistry) -> void:
	_add(reg, G, "ip dhcp snooping", _h_snooping, "DHCP Snooping", true)
	_add(reg, G, "ip dhcp snooping vlan <vlan-id>", _h_snooping_vlan, "DHCP Snooping vlan", true)
	reg.describe(G, "ip dhcp", "Configure DHCP server and relay parameters")
	reg.describe(G, "ip dhcp snooping vlan", "DHCP Snooping vlan")
	_add(reg, IFACE, "ip dhcp snooping trust", _h_snooping_trust, "DHCP Snooping trust config", true)
	reg.describe(IFACE, "ip", "Interface Internet Protocol config commands")
	reg.describe(IFACE, "ip dhcp", "Configure DHCP parameters for this interface")
	reg.describe(IFACE, "ip dhcp snooping", "DHCP Snooping")
	_add_show(reg, "show ip dhcp snooping", _h_show_snooping, "DHCP snooping")
	_add_show(reg, "show ip dhcp snooping binding", _h_show_snooping_binding, "DHCP snooping bindings")
	_describe_show(reg, "show ip dhcp", "Show items in the DHCP database")


static func _register_common(reg: CommandRegistry) -> void:
	_add(reg, G, "hostname <word>", _h_hostname, "Set system's network name", false)
	_add(reg, G, "enable secret <word>", _h_enable_secret, "Assign the privileged level secret", true)
	reg.describe(G, "enable", "Modify enable password parameters")
	# `no username <name>` needs the name, so it is its own pattern; on its own
	# `username <name>` asks for the rest, like an incomplete command.
	_add(reg, G, "username <word>", _h_username, "Establish User Name Authentication", true)
	_add(reg, G, "username <word> secret <word>", _h_username, "Specify the secret for the user", false)
	_add(reg, G, "ip domain-name <word>", _h_domain_name, "Define the default domain name", true)
	reg.describe(G, "ip", "Global IP configuration subcommands")
	_add(reg, G, "crypto key generate rsa", _h_crypto_rsa, "Generate RSA keys", false)
	reg.describe(G, "crypto", "Encryption module")
	reg.describe(G, "crypto key", "Long term key operations")
	reg.describe(G, "crypto key generate", "Generate new keys")
	_add(reg, G, "line vty <line-range>", _h_line_vty, "Virtual terminal", false)
	_add(reg, G, "line console 0", _h_line_console, "First Line number", false)
	reg.describe(G, "line console", "Primary terminal line")
	_add(reg, LINE, "password <word>", _h_line_password, "The UNENCRYPTED (cleartext) line password", true)
	reg.describe(LINE, "password", "Set a password")
	_add(reg, LINE, "login", _h_login, "Enable password checking", true)
	reg.describe(G, "line", "Configure a terminal line")
	_add(reg, LINE, "transport input ssh", _h_transport_ssh, "TCP/IP SSH protocol", true)
	reg.describe(LINE, "transport", "Define transport protocols for line")
	reg.describe(LINE, "transport input", "Define which protocols to use when connecting to the terminal server")
	_add(reg, LINE, "login local", _h_login_local, "Local password checking", true)
	_add(reg, G, "interface <interface>", _h_interface, "Select an interface to configure", false)
	_add(reg, IFACE, "shutdown", _h_shutdown, "Shutdown the selected interface", true)
	_add(reg, PRIV, "show running-config", _h_show_running_config, "Current operating configuration", false)
	_add_show(reg, "show ip interface brief", _h_show_ip_interface_brief, "Brief summary of IP status and configuration")
	_add(reg, PRIV, "ping <ipv4>", _h_ping, "Target IP address", false)
	_add(reg, PRIV, "ssh -l <word> <ipv4>", _h_ssh, "IP address of a remote system", false)
	reg.describe(PRIV, "ssh", "Open a secure shell client connection")
	reg.describe(PRIV, "ssh -l", "Log in using this user name")
	reg.describe(PRIV, "ping", "Send echo messages")
	_describe_show(reg, "show", "Show running system information")
	_describe_show(reg, "show ip", "IP information")
	_describe_show(reg, "show ip interface", "IP interface status and configuration")


## Command tables are built from code, so a rejected pattern is a programming
## error. Failing loudly beats a command that silently doesn't exist.
static func _add(reg: CommandRegistry, mode: CliMode.Id, pattern: String, handler: Callable, help: String, negatable: bool) -> void:
	var registered: bool = reg.register(mode, pattern, handler, help, negatable)
	assert(registered, "IosCommands: could not register '%s'" % pattern)


## A `show` command IOS allows in both user and privileged EXEC.
static func _add_show(reg: CommandRegistry, pattern: String, handler: Callable, help: String) -> void:
	for mode: CliMode.Id in [CliMode.Id.USER_EXEC, PRIV]:
		_add(reg, mode, pattern, handler, help, false)


static func _describe_show(reg: CommandRegistry, prefix: String, help: String) -> void:
	for mode: CliMode.Id in [CliMode.Id.USER_EXEC, PRIV]:
		reg.describe(mode, prefix, help)


# --- handlers -------------------------------------------------------------------


## Index of the first command word: after `no` on a negated command.
static func _first_word(negated: bool) -> int:
	return 1 if negated else 0


static func _port(ctx: CliSession) -> String:
	return "%s:%s" % [ctx.device_id(), ctx.context_interface()]


## A sim rejection the parser should have caught: shown as invalid input on the
## command's first word.
static func _rejected(r: ConfigResult, word: int) -> CliResult:
	if r.ok:
		return CliResult.ok_output("")
	return CliResult.invalid_input(word)


static func _h_hostname(ctx: CliSession, args: Array, _negated: bool) -> CliResult:
	return _rejected(ctx.sim().set_hostname(ctx.device_id(), args[0]), 0)


static func _h_enable_secret(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	var secret: String = "" if negated else str(args[0])
	return _rejected(ctx.sim().set_enable_secret(ctx.device_id(), secret), _first_word(negated))


static func _h_username(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	if negated:
		if args.is_empty():
			return CliResult.failure(CommandRegistry.ERR_INCOMPLETE)
		return _rejected(ctx.sim().remove_user(ctx.device_id(), args[0]), 1)
	if args.size() < 2:
		return CliResult.failure(CommandRegistry.ERR_INCOMPLETE)
	return _rejected(ctx.sim().set_user_secret(ctx.device_id(), args[0], args[1]), 0)


static func _h_domain_name(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	var name: String = "" if negated else str(args[0])
	return _rejected(ctx.sim().set_domain_name(ctx.device_id(), name), _first_word(negated))


static func _h_crypto_rsa(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	var r: ConfigResult = ctx.sim().generate_rsa_key(ctx.device_id())
	var device: Device = ctx.sim().get_device(ctx.device_id())
	match r.reason:
		ConfigResult.Reason.DEFAULT_HOSTNAME:
			# Concatenated: the message's leading "% " would read as a format code.
			return CliResult.failure("% Please define a hostname other than " + device.factory_hostname() + ".")
		ConfigResult.Reason.NO_DOMAIN_NAME:
			return CliResult.failure("% Please define a domain-name first.")
	if not r.ok:
		return CliResult.invalid_input(0)
	return CliResult.ok_output(CliFormatters.rsa_key_output(device))


static func _h_line_vty(ctx: CliSession, args: Array, _negated: bool) -> CliResult:
	var lines: Vector2i = args[0]
	ctx.enter_line("vty %d %d" % [lines.x, lines.y])
	return CliResult.ok_output("")


static func _h_line_console(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	ctx.enter_line(CONSOLE_LINE)
	return CliResult.ok_output("")


static func _h_line_password(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	var password: String = "" if negated else str(args[0])
	var r: ConfigResult
	if ctx.context_line() == CONSOLE_LINE:
		r = ctx.sim().set_console_password(ctx.device_id(), password)
	else:
		var lines: Vector2i = _vty_range(ctx)
		r = ctx.sim().set_vty_password(ctx.device_id(), lines.x, lines.y, password)
	return _rejected(r, _first_word(negated))


## `login` asks for the line password. On a vty line it replaces `login local`,
## and `no login` turns either off.
static func _h_login(ctx: CliSession, _args: Array, negated: bool) -> CliResult:
	if ctx.context_line() != CONSOLE_LINE:
		if negated:
			_vty_option(ctx, VtyLine.Option.LOGIN_LOCAL, true)
		return _vty_option(ctx, VtyLine.Option.LOGIN, negated)
	var r: ConfigResult = ctx.sim().set_console_login(ctx.device_id(), not negated)
	var device: Device = ctx.sim().get_device(ctx.device_id())
	if r.ok and not negated and device.console_password.is_empty():
		return CliResult.ok_output("% Login disabled on line 0, until 'password' is set")
	return _rejected(r, _first_word(negated))


static func _h_transport_ssh(ctx: CliSession, _args: Array, negated: bool) -> CliResult:
	return _vty_option(ctx, VtyLine.Option.TRANSPORT_SSH, negated)


static func _h_login_local(ctx: CliSession, _args: Array, negated: bool) -> CliResult:
	return _vty_option(ctx, VtyLine.Option.LOGIN_LOCAL, negated)


## The line range comes from the `line vty <first> <last>` the session is in.
static func _vty_option(ctx: CliSession, option: VtyLine.Option, negated: bool) -> CliResult:
	var lines: Vector2i = _vty_range(ctx)
	var r: ConfigResult = ctx.sim().set_vty_option(ctx.device_id(), lines.x, lines.y, option, not negated)
	return _rejected(r, _first_word(negated))


## The session's `line vty <first> <last>`, or (-1, -1), which the sim rejects,
## on the console line.
static func _vty_range(ctx: CliSession) -> Vector2i:
	var words: PackedStringArray = ctx.context_line().split(" ", false)
	if words.size() != 3 or words[0] != "vty":
		return Vector2i(-1, -1)
	return Vector2i(words[1].to_int(), words[2].to_int())


static func _h_interface(ctx: CliSession, args: Array, _negated: bool) -> CliResult:
	var name: String = args[0]
	var device: Device = ctx.sim().get_device(ctx.device_id())
	if device == null or not device.interfaces.has(name):
		# Only a router can create one, and only a subinterface of a real port.
		var created: ConfigResult = ctx.sim().create_subinterface(ctx.device_id(), name)
		if not created.ok:
			return CliResult.invalid_input(1)
	ctx.enter_interface(name)
	return CliResult.ok_output("")


static func _h_shutdown(ctx: CliSession, _args: Array, negated: bool) -> CliResult:
	return _rejected(ctx.sim().set_admin_up(_port(ctx), negated), _first_word(negated))


static func _h_ip_address(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	var word: int = _first_word(negated)
	if negated:
		return _rejected(ctx.sim().clear_ip_address(_port(ctx)), word)
	return _rejected(ctx.sim().set_ip_address(_port(ctx), IPv4.format(args[0]), IPv4.format(args[1])), word)


static func _h_ip_route(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	if args.size() < 2 or (not negated and args.size() < 3):
		return CliResult.failure(CommandRegistry.ERR_INCOMPLETE)
	var network: String = IPv4.format(args[0])
	var mask: String = IPv4.format(args[1])
	var r: ConfigResult
	if negated:
		var via: String = IPv4.format(args[2]) if args.size() > 2 else ""
		r = ctx.sim().remove_static_route(ctx.device_id(), network, mask, via)
	else:
		r = ctx.sim().add_static_route(ctx.device_id(), network, mask, IPv4.format(args[2]))
	match r.reason:
		ConfigResult.Reason.INCONSISTENT_MASK:
			return CliResult.failure("%Inconsistent address and mask")
		ConfigResult.Reason.NEXT_HOP_IS_SELF:
			return CliResult.failure("%Invalid next hop address (it's this router)")
		ConfigResult.Reason.NO_MATCHING_ROUTE:
			return CliResult.failure("%No matching route to delete")
	return _rejected(r, _first_word(negated))


## `access-list <n>` alone is incomplete; `no access-list <n>` deletes the list.
static func _h_access_list(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	if not negated or args.is_empty():
		return CliResult.failure(CommandRegistry.ERR_INCOMPLETE)
	return _rejected(ctx.sim().remove_acl(ctx.device_id(), args[0]), 1)


static func _h_acl_permit(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	return _acl_entry(ctx, args, negated, true)


static func _h_acl_deny(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	return _acl_entry(ctx, args, negated, false)


## args: [n] for `any`, [n, addr] for a host (with or without `host`), or
## [n, addr, wildcard].
static func _acl_entry(ctx: CliSession, args: Array, negated: bool, permit: bool) -> CliResult:
	if args.is_empty():
		return CliResult.failure(CommandRegistry.ERR_INCOMPLETE)
	if negated:
		return _rejected(ctx.sim().remove_acl(ctx.device_id(), args[0]), 1)
	var address: String = "0.0.0.0"
	var wildcard: String = AclEntry.ANY_WILDCARD
	if args.size() >= 2:
		address = IPv4.format(args[1])
		wildcard = IPv4.format(args[2]) if args.size() >= 3 else AclEntry.HOST_WILDCARD
	return _rejected(ctx.sim().add_acl_entry(ctx.device_id(), args[0], permit, address, wildcard), 0)


static func _h_access_group_in(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	return _access_group(ctx, args, negated, AclEntry.Direction.IN)


static func _h_access_group_out(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	return _access_group(ctx, args, negated, AclEntry.Direction.OUT)


## `no ip access-group <n> in|out` clears that direction whatever the number.
static func _access_group(ctx: CliSession, args: Array, negated: bool, direction: AclEntry.Direction) -> CliResult:
	if args.is_empty():
		return CliResult.failure(CommandRegistry.ERR_INCOMPLETE)
	var number: int = 0 if negated else int(args[0])
	return _rejected(ctx.sim().set_access_group(_port(ctx), direction, number), _first_word(negated))


static func _h_show_access_lists(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.access_lists(ctx.sim().get_device(ctx.device_id()) as Router))


static func _h_nat_inside(ctx: CliSession, _args: Array, negated: bool) -> CliResult:
	return _nat_role(ctx, negated, NatRule.Role.INSIDE)


static func _h_nat_outside(ctx: CliSession, _args: Array, negated: bool) -> CliResult:
	return _nat_role(ctx, negated, NatRule.Role.OUTSIDE)


## `no ip nat inside` clears the role only if it is inside (likewise outside).
static func _nat_role(ctx: CliSession, negated: bool, role: NatRule.Role) -> CliResult:
	var port: String = _port(ctx)
	if negated:
		var iface: Interface = ctx.sim().interface_at(port)
		if iface == null or iface.nat_role != role:
			return CliResult.ok_output("")
		return _rejected(ctx.sim().set_nat_role(port, NatRule.Role.NONE), 1)
	return _rejected(ctx.sim().set_nat_role(port, role), 0)


static func _h_nat_static(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	if args.size() < 2:
		return CliResult.failure(CommandRegistry.ERR_INCOMPLETE)
	var local: String = IPv4.format(args[0])
	var global: String = IPv4.format(args[1])
	var router: Router = ctx.sim().get_device(ctx.device_id()) as Router
	if negated:
		var removed: ConfigResult = ctx.sim().remove_static_nat(ctx.device_id(), local, global)
		if removed.reason == ConfigResult.Reason.NO_MATCHING_NAT:
			return CliResult.failure("% Translation not found")
		return _rejected(removed, 1)
	var r: ConfigResult = ctx.sim().add_static_nat(ctx.device_id(), local, global)
	match r.reason:
		ConfigResult.Reason.NAT_LOCAL_IN_USE:
			var held: NatRule = NatRule.by_local(router.nat_rules, args[0])
			return CliResult.failure("% " + local + " already mapped (" + held.inside_local + " -> " + held.inside_global + ")")
		ConfigResult.Reason.NAT_GLOBAL_IN_USE:
			var taken: NatRule = NatRule.by_global(router.nat_rules, args[1])
			return CliResult.failure("% similar static entry (" + taken.inside_local + " -> " + taken.inside_global + ") already exists")
	return _rejected(r, 0)


static func _h_show_nat_translations(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.nat_translations(ctx.sim().get_device(ctx.device_id()) as Router))


static func _h_show_dhcp_binding(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.dhcp_bindings(ctx.sim(), ctx.sim().get_device(ctx.device_id()) as Router))


static func _h_snooping(ctx: CliSession, _args: Array, negated: bool) -> CliResult:
	return _rejected(ctx.sim().set_dhcp_snooping(ctx.device_id(), not negated), _first_word(negated))


static func _h_snooping_vlan(ctx: CliSession, args: Array, negated: bool) -> CliResult:
	return _rejected(ctx.sim().set_dhcp_snooping_vlan(ctx.device_id(), args[0], not negated), _first_word(negated))


static func _h_snooping_trust(ctx: CliSession, _args: Array, negated: bool) -> CliResult:
	return _rejected(ctx.sim().set_dhcp_trust(_port(ctx), not negated), _first_word(negated))


static func _h_show_snooping(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.dhcp_snooping(ctx.sim().get_device(ctx.device_id()) as Switch))


static func _h_show_snooping_binding(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.dhcp_snooping_bindings(ctx.sim(), ctx.sim().get_device(ctx.device_id()) as Switch))


static func _h_encapsulation(ctx: CliSession, args: Array, _negated: bool) -> CliResult:
	return _rejected(ctx.sim().set_dot1q_vlan(_port(ctx), args[0]), 0)


static func _h_vlan(ctx: CliSession, args: Array, _negated: bool) -> CliResult:
	var vlan_id: int = args[0]
	var r: ConfigResult = ctx.sim().create_vlan(ctx.device_id(), vlan_id)
	if not r.ok:
		return CliResult.invalid_input(0)
	ctx.enter_vlan(vlan_id)
	return CliResult.ok_output("")


static func _h_vlan_name(ctx: CliSession, args: Array, _negated: bool) -> CliResult:
	return _rejected(ctx.sim().set_vlan_name(ctx.device_id(), ctx.context_vlan(), args[0]), 0)


static func _h_mode_access(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return _rejected(ctx.sim().set_switchport_mode(_port(ctx), Interface.Mode.ACCESS), 0)


static func _h_mode_trunk(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return _rejected(ctx.sim().set_switchport_mode(_port(ctx), Interface.Mode.TRUNK), 0)


static func _h_access_vlan(ctx: CliSession, args: Array, _negated: bool) -> CliResult:
	return _rejected(ctx.sim().set_access_vlan(_port(ctx), args[0]), 0)


static func _h_show_running_config(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.running_config(ctx.sim().get_device(ctx.device_id())))


static func _h_show_ip_interface_brief(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.ip_interface_brief(ctx.sim(), ctx.device_id()))


static func _h_show_ip_route(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.ip_route(ctx.sim(), ctx.device_id()))


static func _h_show_vlan_brief(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.vlan_brief(ctx.sim().get_device(ctx.device_id())))


## `ssh -l <user> <ip>`: the session asks for the password and then runs the
## far end's CLI (CliSession.start_ssh).
static func _h_ssh(ctx: CliSession, args: Array, _negated: bool) -> CliResult:
	return ctx.start_ssh(IPv4.format(args[1]), args[0])


## Pings from the device this terminal is open on. An unreachable target is
## still a successful command: the failure shows up as dots, not an error.
static func _h_ping(ctx: CliSession, args: Array, _negated: bool) -> CliResult:
	var dst: String = IPv4.format(args[0])
	return CliResult.ok_output(CliFormatters.ping_output(dst, ctx.sim().ping(ctx.device_id(), dst)))
