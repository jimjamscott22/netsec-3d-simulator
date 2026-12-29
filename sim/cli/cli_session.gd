class_name CliSession
extends RefCounted
## One open terminal on one device: the mode stack, the current
## interface/VLAN/line context, the console and `enable` password prompts and
## command history. An SSH login (`ssh -l`, task 4.4) first asks for the password, then
## runs a session on the target nested in this one: every line goes to it until
## it exits, and the prompt, help and Tab are its own. The UI feeds it lines and shows `prompt()`; commands live in a
## CommandRegistry that is shared between sessions and receives this session
## as its `ctx`.

const HISTORY_MAX: int = 100
const MAX_PASSWORD_TRIES: int = 3
const CONFIG_BANNER: String = "Enter configuration commands, one per line.  End with CNTL/Z."
const PASSWORD_PROMPT: String = "Password:"
const ERR_BAD_SECRETS: String = "% Bad secrets"
const ERR_BAD_PASSWORDS: String = "% Bad passwords"
const CONSOLE_BANNER: String = "User Access Verification\n"
## `enable` over SSH on a device with no enable secret, as on IOS.
const ERR_NO_ENABLE_PASSWORD: String = "% No password set"
const SSH_MAX_TRIES: int = 3

## What a terminal prints at each step of an SSH login. Each shell words them
## its own way (`_ssh_text`); none of them says which precondition failed.
enum SshText { TIMED_OUT, REFUSED, RETRY, AUTH_FAILED, CLOSED }


## One level of the mode stack. Only the context field for its mode is set.
class _Frame:
	extends RefCounted
	var mode: CliMode.Id = CliMode.Id.USER_EXEC
	var iface: String = ""
	var vlan: int = 0
	var line: String = ""
	var arp_acl: String = ""

	static func make(p_mode: CliMode.Id) -> _Frame:
		var f := _Frame.new()
		f.mode = p_mode
		return f


var _sim: NetworkSim
var _device_id: String
var _registry: CommandRegistry
## [exec mode] while at the exec level; config modes stack on top of PRIV_EXEC.
var _stack: Array[_Frame] = [_Frame.make(CliMode.Id.USER_EXEC)]
var _history: Array[String] = []
var _history_pos: int = 0
var _awaiting_password: bool = false
## Asking for the console password (`line console 0`), before user EXEC.
var _awaiting_console: bool = false
var _password_tries: int = 0
## While asking the SSH password: {ip, user, tries}.
var _ssh: Dictionary = {}
## The session on the far end of an open SSH connection.
var _remote: CliSession = null
var _remote_ip: String = ""
## This session is the far end of an SSH connection (a vty line).
var _vty: bool = false


func _init(sim: NetworkSim, device_id: String, registry: CommandRegistry) -> void:
	_sim = sim
	_device_id = device_id
	_registry = registry


## Adds the mode-navigation commands (`enable`, `disable`, `configure
## terminal`, `exit`, `end`) and makes the config sub-modes fall back to
## GLOBAL_CONFIG commands; a fallback command leaves the sub-mode first
## (`leave_sub_mode`). Commands that enter a sub-mode register themselves
## and call enter_interface / enter_vlan / enter_line.
static func register_core(reg: CommandRegistry) -> void:
	reg.register(CliMode.Id.USER_EXEC, "enable", _h_enable, "Turn on privileged commands")
	reg.register(CliMode.Id.USER_EXEC, "exit", _h_exit, "Exit from the EXEC")
	reg.register(CliMode.Id.PRIV_EXEC, "enable", _h_enable, "Turn on privileged commands")
	reg.register(CliMode.Id.PRIV_EXEC, "disable", _h_disable, "Turn off privileged commands")
	reg.register(CliMode.Id.PRIV_EXEC, "configure terminal", _h_configure_terminal, "Configure from the terminal")
	reg.describe(CliMode.Id.PRIV_EXEC, "configure", "Enter configuration mode")
	reg.register(CliMode.Id.PRIV_EXEC, "exit", _h_exit, "Exit from the EXEC")
	reg.register(CliMode.Id.GLOBAL_CONFIG, "exit", _h_exit, "Exit from configure mode")
	reg.register(CliMode.Id.GLOBAL_CONFIG, "end", _h_end, "Exit from configure mode")
	# Each sub-mode owns its `exit` and `end`, so they are not global commands
	# reached by fallback (which would first drop the sub-mode).
	var subs: Dictionary = {
		CliMode.Id.INTERFACE_CONFIG: "interface", CliMode.Id.VLAN_CONFIG: "vlan", CliMode.Id.LINE_CONFIG: "line",
		CliMode.Id.ARP_ACL_CONFIG: "ARP access-list",
	}
	for sub: CliMode.Id in subs:
		reg.register(sub, "exit", _h_exit, "Exit from %s configuration mode" % subs[sub])
		reg.register(sub, "end", _h_end, "Exit from configure mode")
		reg.set_fallback(sub, CliMode.Id.GLOBAL_CONFIG)


static func _h_enable(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return ctx.enable()


static func _h_disable(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return ctx.disable()


static func _h_configure_terminal(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return ctx.configure_terminal()


static func _h_exit(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return ctx.exit_mode()


static func _h_end(ctx: CliSession, _args: Array, _negated: bool) -> CliResult:
	return ctx.end_config()


# --- state ----------------------------------------------------------------------


## For command handlers: the sim to change state through, and the device this
## terminal is open on.
func sim() -> NetworkSim:
	return _sim


func device_id() -> String:
	return _device_id


func mode() -> CliMode.Id:
	return _stack[_stack.size() - 1].mode


func mode_stack() -> Array[CliMode.Id]:
	var out: Array[CliMode.Id] = []
	for f in _stack:
		out.append(f.mode)
	return out


## Canonical name of the interface being configured, "" outside INTERFACE_CONFIG.
func context_interface() -> String:
	return _stack[_stack.size() - 1].iface


## VLAN being configured, 0 outside VLAN_CONFIG.
func context_vlan() -> int:
	return _stack[_stack.size() - 1].vlan


func context_line() -> String:
	return _stack[_stack.size() - 1].line


## ARP access list being edited, "" outside ARP_ACL_CONFIG.
func context_arp_acl() -> String:
	return _stack[_stack.size() - 1].arp_acl


func is_password_prompt() -> bool:
	if _remote != null:
		return _remote.is_password_prompt()
	return _asking_locally()


## Whether this session's own next line is a password, not a command.
func _asking_locally() -> bool:
	return _awaiting_console or _awaiting_password or not _ssh.is_empty()


## What the terminal shows before the first prompt ("" for most sessions).
func greeting() -> String:
	return CONSOLE_BANNER if _awaiting_console else ""


## Whether an SSH connection from this terminal is open.
func in_ssh() -> bool:
	return _remote != null


## The text before the cursor: `R1(config-if)#`, or `Password:` while the
## console or enable password is being asked for. Uses the device's current hostname.
## Over SSH it is the far end's prompt.
func prompt() -> String:
	if _remote != null:
		return _remote.prompt()
	if not _ssh.is_empty():
		return _ssh_password_prompt(_ssh["user"], _ssh["ip"])
	if _awaiting_console or _awaiting_password:
		return PASSWORD_PROMPT
	return _local_prompt()


## The prompt at this session's own command line.
func _local_prompt() -> String:
	return _hostname() + _suffix()


func _hostname() -> String:
	var d: Device = _sim.get_device(_device_id)
	return d.hostname if d != null else _device_id


func _suffix() -> String:
	match mode():
		CliMode.Id.USER_EXEC:
			return ">"
		CliMode.Id.PRIV_EXEC:
			return "#"
		CliMode.Id.GLOBAL_CONFIG:
			return "(config)#"
		CliMode.Id.INTERFACE_CONFIG:
			return "(config-subif)#" if IfName.is_subinterface(context_interface()) else "(config-if)#"
		CliMode.Id.VLAN_CONFIG:
			return "(config-vlan)#"
		CliMode.Id.ARP_ACL_CONFIG:
			return "(config-arp-nacl)#"
		_:
			return "(config-line)#"


# --- input ----------------------------------------------------------------------


## Runs one line of input. While the password prompt is up the line is the
## password, not a command, and is kept out of the history.
func submit(line: String) -> CliResult:
	if _remote != null:
		return _submit_remote(line)
	if not _ssh.is_empty():
		return _submit_ssh_password(line)
	if _awaiting_console:
		return _submit_console_password(line)
	if _awaiting_password:
		return _submit_password(line)
	_record(line)
	return _run(line)


## Runs a command line typed at this session's own prompt.
func _run(line: String) -> CliResult:
	return _registry.execute(mode(), line, self, prompt().length())


func ctrl_z() -> CliResult:
	if _remote != null:
		return _remote.ctrl_z()
	if not _awaiting_password and CliMode.is_config(mode()):
		return end_config()
	return CliResult.ok_output("")


## Whether a `?` typed after `before` (the text left of the cursor) is a plain
## character rather than a help request. IOS always treats `?` as help, as a real
## router does; the PC and server shells override this.
func question_mark_is_literal(before: String) -> bool:
	if _remote != null:
		return _remote.question_mark_is_literal(before)
	return _literal_question_mark(before)


func _literal_question_mark(_before: String) -> bool:
	return false


## `?` output for the text typed so far.
func help(line: String) -> String:
	if _remote != null:
		return _remote.help(line)
	if _asking_locally():
		return ""
	return _registry.help(mode(), line)


## Tab completion for the text typed so far.
func complete(line: String) -> String:
	if _remote != null:
		return _remote.complete(line)
	if _asking_locally():
		return line
	return _registry.complete(mode(), line)


func history() -> Array[String]:
	return _history.duplicate()


## Starts this session with `lines` as its command history (the oldest first,
## keeping the last HISTORY_MAX), so a console reopened on the same device can
## recall what was typed before. Blank lines are dropped. Up then starts from
## the newest line.
func restore_history(lines: Array[String]) -> void:
	_history.clear()
	for line in lines:
		var text: String = line.strip_edges()
		if not text.is_empty():
			_history.append(text)
	while _history.size() > HISTORY_MAX:
		_history.pop_front()
	_history_pos = _history.size()


## Up arrow: the previous command, staying on the oldest one.
func history_prev() -> String:
	if _history.is_empty():
		return ""
	_history_pos = maxi(_history_pos - 1, 0)
	return _history[_history_pos]


## Down arrow: the next command, then "" past the newest.
func history_next() -> String:
	if _history_pos >= _history.size():
		return ""
	_history_pos += 1
	return _history[_history_pos] if _history_pos < _history.size() else ""


func _record(line: String) -> void:
	var text: String = line.strip_edges()
	if not text.is_empty() and (_history.is_empty() or _history[_history.size() - 1] != text):
		_history.append(text)
		if _history.size() > HISTORY_MAX:
			_history.pop_front()
	_history_pos = _history.size()


## Asks for the console password when the device wants one. NetworkSim calls this
## on a session opened at the console, not on one that came in over SSH.
func start_console_login() -> void:
	var d: Device = _sim.get_device(_device_id)
	_awaiting_console = d != null and d.console_locked()
	_password_tries = 0


## There is no user EXEC to fall back to, so after the third wrong password the
## line starts over, as an IOS console does.
func _submit_console_password(line: String) -> CliResult:
	var d: Device = _sim.get_device(_device_id)
	if d != null and line == d.console_password:
		_awaiting_console = false
		return CliResult.ok_output("")
	_password_tries += 1
	if _password_tries >= MAX_PASSWORD_TRIES:
		_password_tries = 0
		return CliResult.failure(ERR_BAD_PASSWORDS + "\n\n" + CONSOLE_BANNER)
	return CliResult.ok_output("")


func _submit_password(line: String) -> CliResult:
	var d: Device = _sim.get_device(_device_id)
	if d != null and line == d.enable_secret:
		_awaiting_password = false
		_stack[0].mode = CliMode.Id.PRIV_EXEC
		return CliResult.ok_output("")
	_password_tries += 1
	if _password_tries >= MAX_PASSWORD_TRIES:
		_awaiting_password = false
		return CliResult.failure(ERR_BAD_SECRETS)
	return CliResult.ok_output("")


# --- SSH ----------------------------------------------------------------------------


## `ssh -l <user> <ip>`: an address that doesn't answer or that takes no SSH
## turns the client away at once; otherwise the password is asked for, even for
## a user the target doesn't have, as a real server does.
func start_ssh(ip: String, user: String) -> CliResult:
	var r: SshResult = _sim.ssh_check(_device_id, ip, user)
	if r.refused_before_login():
		return CliResult.failure(_ssh_failure_text(r, ip, user))
	_ssh = {"ip": ip, "user": user, "tries": 0}
	return CliResult.ok_output("")


func _submit_ssh_password(line: String) -> CliResult:
	var ip: String = _ssh["ip"]
	var user: String = _ssh["user"]
	var r: SshResult = _sim.ssh_login(_device_id, ip, user, line)
	if r.ok:
		_ssh.clear()
		_remote = _sim.open_session(r.target_id, true)
		_remote._vty = true
		_remote_ip = ip
		return CliResult.ok_output("")
	if r.refused_before_login():
		_ssh.clear()
		return CliResult.failure(_ssh_failure_text(r, ip, user))
	_ssh["tries"] = int(_ssh["tries"]) + 1
	if int(_ssh["tries"]) >= SSH_MAX_TRIES:
		_ssh.clear()
		return CliResult.failure(_ssh_text(SshText.AUTH_FAILED, ip, user))
	return CliResult.ok_output(_ssh_text(SshText.RETRY, ip, user))


## A line typed while connected goes to the far end. Its `exit` from the exec
## level closes the connection, not this terminal.
func _submit_remote(line: String) -> CliResult:
	if not _remote.is_password_prompt():
		_record(line)
	var res: CliResult = _remote.submit(line)
	if res.action != CliResult.ShellAction.CLOSE_SESSION:
		return res
	var closed: String = _ssh_text(SshText.CLOSED, _remote_ip, "")
	_remote = null
	_remote_ip = ""
	var out := CliResult.ok_output(closed if res.output.is_empty() else res.output + "\n" + closed)
	out.ok = res.ok
	return out


func _ssh_failure_text(r: SshResult, ip: String, user: String) -> String:
	var kind: SshText = SshText.TIMED_OUT if r.reason == SshResult.FailReason.UNREACHABLE else SshText.REFUSED
	return _ssh_text(kind, ip, user)


## The SSH client's messages, IOS style. The PC shell overrides this.
func _ssh_text(kind: SshText, ip: String, _user: String) -> String:
	match kind:
		SshText.TIMED_OUT:
			return "% Connection timed out; remote host not responding"
		SshText.REFUSED:
			return "% Connection refused by remote host"
		SshText.AUTH_FAILED:
			return "% Authentication failed."
		SshText.CLOSED:
			return "[Connection to %s closed by foreign host]" % ip
	return ""


func _ssh_password_prompt(_user: String, _ip: String) -> String:
	return PASSWORD_PROMPT


# --- mode transitions (called by command handlers) ----------------------------


## `enable`: asks for the password when the device has an enable secret.
func enable() -> CliResult:
	if _stack[0].mode == CliMode.Id.PRIV_EXEC:
		return CliResult.ok_output("")
	var d: Device = _sim.get_device(_device_id)
	if _vty and (d == null or d.enable_secret.is_empty()):
		return CliResult.failure(ERR_NO_ENABLE_PASSWORD)
	if d == null or d.enable_secret.is_empty():
		_stack[0].mode = CliMode.Id.PRIV_EXEC
	else:
		_awaiting_password = true
		_password_tries = 0
	return CliResult.ok_output("")


func disable() -> CliResult:
	if _stack.size() == 1:
		_stack[0].mode = CliMode.Id.USER_EXEC
	return CliResult.ok_output("")


func configure_terminal() -> CliResult:
	if mode() == CliMode.Id.PRIV_EXEC:
		_stack.append(_Frame.make(CliMode.Id.GLOBAL_CONFIG))
	return CliResult.ok_output(CONFIG_BANNER)


## `exit`: up one level; from an exec mode it asks the UI to close the terminal.
func exit_mode() -> CliResult:
	var r := CliResult.ok_output("")
	if _stack.size() == 1:
		r.action = CliResult.ShellAction.CLOSE_SESSION
	else:
		_stack.pop_back()
	return r


## `end` / Ctrl+Z: straight back to PRIV_EXEC.
func end_config() -> CliResult:
	while _stack.size() > 1:
		_stack.pop_back()
	return CliResult.ok_output("")


## A global command typed in a sub-mode: back to (config) before it runs, as
## on IOS. Called by CommandRegistry.execute.
func leave_sub_mode() -> void:
	while _stack.size() > 2:
		_stack.pop_back()


## Entering a sub-mode is a global command: from another sub-mode it replaces
## that sub-mode instead of nesting inside it.
func enter_interface(full_name: String) -> void:
	var f: _Frame = _push_from_global(CliMode.Id.INTERFACE_CONFIG)
	if f != null:
		f.iface = IfName.normalize(full_name)


func enter_vlan(vlan_id: int) -> void:
	var f: _Frame = _push_from_global(CliMode.Id.VLAN_CONFIG)
	if f != null:
		f.vlan = vlan_id


## `label` is the text after `line`, for example "vty 0 4".
func enter_line(label: String) -> void:
	var f: _Frame = _push_from_global(CliMode.Id.LINE_CONFIG)
	if f != null:
		f.line = label


func enter_arp_acl(list_name: String) -> void:
	var f: _Frame = _push_from_global(CliMode.Id.ARP_ACL_CONFIG)
	if f != null:
		f.arp_acl = list_name


## Returns the new frame, or null when not in a config mode.
func _push_from_global(sub_mode: CliMode.Id) -> _Frame:
	if _stack.size() < 2:
		return null
	while _stack.size() > 2:
		_stack.pop_back()
	var f: _Frame = _Frame.make(sub_mode)
	_stack.append(f)
	return f
