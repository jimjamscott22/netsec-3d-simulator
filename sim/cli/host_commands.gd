class_name HostCommands
extends RefCounted
## The PC's Windows-style command set (SPEC §5.1): `ipconfig`, with `/all`,
## `/release`, `/renew` and `/set`, `ping`, `curl`, `ssh`, `help` and `exit`. Commands run by their full name only. Handlers
## change state through NetworkSim; the text comes from CliFormatters.

const USER: CliMode.Id = CliMode.Id.USER_EXEC
const MSG_LOCKED: String = "Access is denied. Network settings are managed by IT."
const MSG_OK: String = "Ok."
const MSG_NO_HOST: String = "Ping request could not find host %s. Please check the name and try again."

static var _registry: CommandRegistry = null


## The shared command table for a PC, or null for any other device. (A server
## has its own Linux-style shell, ServerCommands.)
static func registry_for(device: Device) -> CommandRegistry:
	if device == null or device.kind() != Device.Kind.HOST:
		return null
	if _registry == null:
		_registry = build_registry()
	return _registry


static func build_registry() -> CommandRegistry:
	var reg := CommandRegistry.new()
	reg.allow_quotes = true
	reg.allow_abbreviations = false
	_add(reg, "ipconfig", _h_ipconfig, "Display the IP configuration")
	_add(reg, "ipconfig /all", _h_ipconfig_all, "Display the full configuration")
	_add(reg, "ipconfig /release", _h_ipconfig_release, "Give up the address leased from DHCP")
	_add(reg, "ipconfig /renew", _h_ipconfig_renew, "Ask a DHCP server for an address")
	_add(reg, "ipconfig /set <ipv4> <mask> <ipv4>", _h_ipconfig_set, "Set the address, mask and gateway")
	_add(reg, "arp -a", _h_arp, "Show who each address on the network resolves to")
	_add(reg, "ping <word>", _h_ping, "Target IP address")
	_add(reg, "curl <word>", _h_curl, "URL, such as http://10.0.10.5/login.php?user=bob")
	_add(reg, "ssh -l <word> <word>", _h_ssh, "Address of the router or switch")
	_add(reg, "help", _h_help, "List the commands")
	_add(reg, "help <word>", _h_help_topic, "Command to explain")
	_add(reg, "exit", _h_exit, "Close the command prompt")
	reg.describe(USER, "ipconfig", "Display or set the IP configuration")
	reg.describe(USER, "ipconfig /set", "Set the address, mask and default gateway")
	reg.describe(USER, "arp", "Display the ARP table")
	reg.describe(USER, "ping", "Send echo requests")
	reg.describe(USER, "curl", "Request a web page")
	reg.describe(USER, "ssh", "Open a secure shell to a router or switch")
	reg.describe(USER, "ssh -l", "User name to log in as")
	reg.describe(USER, "help", "Show help for commands")
	return reg


static func _add(reg: CommandRegistry, pattern: String, handler: Callable, help: String) -> void:
	var registered: bool = reg.register(USER, pattern, handler, help)
	assert(registered, "HostCommands: could not register '%s'" % pattern)


static func _host(ctx: CliSession) -> Host:
	return ctx.sim().get_device(ctx.device_id()) as Host


static func _h_ipconfig(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.ipconfig(ctx.sim(), _host(ctx)))


static func _h_ipconfig_all(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.ipconfig_all(ctx.sim(), _host(ctx)))


static func _h_arp(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.arp_table(ctx.sim(), _host(ctx)))


static func _h_ipconfig_release(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return _dhcp_output(ctx, ctx.sim().dhcp_release(ctx.device_id()))


static func _h_ipconfig_renew(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return _dhcp_output(ctx, ctx.sim().dhcp_renew(ctx.device_id()))


## The adapter as it now stands, or Windows' error.
static func _dhcp_output(ctx: CliSession, r: DhcpResult) -> CliResult:
	if r.ok:
		return CliResult.ok_output(CliFormatters.ipconfig(ctx.sim(), _host(ctx)))
	return CliResult.failure(CliFormatters.dhcp_error(_host(ctx), r.reason))


static func _h_ipconfig_set(ctx: CliSession, args: Array, _negated: bool) -> CliResult:
	var r: ConfigResult = ctx.sim().set_host_network(
		ctx.device_id(), IPv4.format(args[0]), IPv4.format(args[1]), IPv4.format(args[2])
	)
	if r.ok:
		return CliResult.ok_output(MSG_OK)
	if r.reason == ConfigResult.Reason.LOCKED:
		return CliResult.failure(MSG_LOCKED)
	return CliResult.failure(CliFormatters.host_usage("ipconfig"))


## A target that isn't a dotted quad is treated as a name, which nothing
## resolves, as on a Windows machine with no DNS.
## `ssh -l <user> <ip>`: asks for the password, then the terminal runs the
## router's or switch's CLI until `exit` (CliSession.start_ssh).
static func _h_ssh(ctx: CliSession, args: Array, _negated: bool) -> CliResult:
	var target: String = args[1]
	if not IPv4.is_valid(target):
		return CliResult.failure("ssh: Could not resolve hostname %s: No such host is known." % target)
	return ctx.start_ssh(IPv4.format(IPv4.parse(target)), args[0])


static func _h_ping(ctx: CliSession, args: Array, _negated: bool) -> CliResult:
	var target: String = args[0]
	var addr: int = IPv4.parse(target)
	if addr == IPv4.INVALID:
		return CliResult.failure(MSG_NO_HOST % target)
	var dst: String = IPv4.format(addr)
	return CliResult.ok_output(CliFormatters.windows_ping(dst, ctx.sim().ping(ctx.device_id(), dst)))


## `curl <url>`: the page body, or curl's error line (SPEC §7.6). Quote a URL
## that holds spaces. An option (`-i`) isn't supported and prints the usage.
static func _h_curl(ctx: CliSession, args: Array, _negated: bool) -> CliResult:
	var url: String = args[0]
	if url.begins_with("-"):
		return CliResult.failure(CliFormatters.host_usage("curl"))
	var r: HttpResult = ctx.sim().http_request(ctx.device_id(), url)
	var text: String = CliFormatters.curl(r)
	return CliResult.ok_output(text) if r.ok() else CliResult.failure(text)


static func _h_help(_ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.host_help())


static func _h_help_topic(_ctx: CliSession, args: Array, _negated: bool) -> CliResult:
	return CliResult.ok_output(CliFormatters.host_help_for(args[0]))


static func _h_exit(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return ctx.exit_mode()
