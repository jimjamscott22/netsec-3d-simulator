class_name SshResult
extends RefCounted
## The outcome of an SSH attempt (NetworkSim.ssh_check / ssh_login). There is
## no protocol: the check walks the preconditions in the order a real login
## meets them and stops at the first one missing, so a mission hint can name
## exactly what is wrong. The terminals never print `reason`: like ping, they
## show what a real client would, and the objective carries the reason.

enum FailReason {
	NONE,
	## The ping to the address fails; `ping` holds why.
	UNREACHABLE,
	## The address belongs to a PC or server, which runs no SSH server here.
	NOT_SSH_SERVER,
	## The target still has its factory hostname (`Router`, `Switch`).
	DEFAULT_HOSTNAME,
	NO_DOMAIN_NAME,
	NO_RSA_KEY,
	## Vty line 0 lacks `transport input ssh`.
	NO_SSH_TRANSPORT,
	## Vty line 0 lacks `login local`.
	NO_LOGIN_LOCAL,
	## No `username` with this name on the target.
	UNKNOWN_USER,
	## ssh_login only: the secret doesn't match.
	BAD_PASSWORD,
}

var ok: bool = false
var reason: FailReason = FailReason.NONE
## The device that owns the address, "" when unreachable.
var target_id: String = ""
## The reachability check behind this result (always set).
var ping: PingResult


static func success(p_target: String, p_ping: PingResult) -> SshResult:
	var r := SshResult.new()
	r.ok = true
	r.target_id = p_target
	r.ping = p_ping
	return r


static func fail(p_reason: FailReason, p_target: String, p_ping: PingResult) -> SshResult:
	var r := SshResult.new()
	r.reason = p_reason
	r.target_id = p_target
	r.ping = p_ping
	return r


static func reason_name(r: FailReason) -> String:
	return FailReason.keys()[r]


## Whether a real client is turned away before it is asked for a password:
## the address doesn't answer, or nothing accepts SSH there.
func refused_before_login() -> bool:
	return reason in [
		FailReason.UNREACHABLE, FailReason.NOT_SSH_SERVER, FailReason.DEFAULT_HOSTNAME,
		FailReason.NO_DOMAIN_NAME, FailReason.NO_RSA_KEY, FailReason.NO_SSH_TRANSPORT,
	]
