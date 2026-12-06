class_name HttpResult
extends RefCounted
## Outcome of NetworkSim.http_request (SPEC §7.6). No real HTTP is sent: this is
## a lookup over sim state. A request that never got a response has `outcome`
## ERROR and a curl-style `error` line; one that did has status 200 and a `body`.

enum Outcome { NORMAL, VULNERABLE, PATCHED, ERROR }

const STATUS_OK: int = 200

var outcome: Outcome = Outcome.ERROR
## 200 when the server answered, else 0.
var status: int = 0
var body: String = ""
## The curl error line, such as `curl: (7) Failed to connect to 10.0.10.5 port 80:
## Connection refused`; "" when the server answered.
var error: String = ""
## The device that answered, or the one that owns the target address when the
## request failed after the URL parsed; "" when none does.
var dst_device: String = ""
## The vuln whose exploit payload the request carried, else "".
var vuln_id: String = ""
## Why the path to the server failed (ERROR only), else NONE.
var fail_reason: PingResult.FailReason = PingResult.FailReason.NONE


func ok() -> bool:
	return outcome != Outcome.ERROR


static func answered(p_outcome: Outcome, p_body: String, p_dst: String, p_vuln: String) -> HttpResult:
	var r := HttpResult.new()
	r.outcome = p_outcome
	r.status = STATUS_OK
	r.body = p_body
	r.dst_device = p_dst
	r.vuln_id = p_vuln
	return r


static func failed(p_error: String, p_dst: String = "", reason: PingResult.FailReason = PingResult.FailReason.NONE) -> HttpResult:
	var r := HttpResult.new()
	r.error = p_error
	r.dst_device = p_dst
	r.fail_reason = reason
	return r


static func outcome_name(o: Outcome) -> String:
	return Outcome.keys()[o]


## The fixed page any route answers with when no exploit applies.
static func normal_page(route: String) -> String:
	return "<html><body><h1>%s</h1><p>200 OK</p></body></html>" % route


## The curl error for a URL that did not parse.
static func url_error(url: HttpUrl) -> String:
	match url.problem:
		HttpUrl.Problem.PROTOCOL:
			return 'curl: (1) Protocol "%s" not supported' % url.scheme
		HttpUrl.Problem.NO_HOST:
			return "curl: (3) URL rejected: No host part in the URL"
		HttpUrl.Problem.BAD_PORT:
			return "curl: (3) URL rejected: Port number was not a decimal number between 0 and 65535"
		HttpUrl.Problem.UNRESOLVED:
			return "curl: (6) Could not resolve host: %s" % url.host
	return ""


## The curl error for a target the ping resolver could not reach. A fault on the
## sender's own side reads "Network is unreachable", a router with no way on (or
## an ACL) answers "No route to host", and a packet lost on the wire times out.
static func unreachable_error(reason: PingResult.FailReason, ip: String, port: int) -> String:
	match reason:
		PingResult.FailReason.NO_IP, PingResult.FailReason.NO_GATEWAY, PingResult.FailReason.WRONG_SUBNET:
			return "curl: (7) Failed to connect to %s port %d: Network is unreachable" % [ip, port]
		PingResult.FailReason.NO_ROUTE, PingResult.FailReason.ACL_DENIED:
			return "curl: (7) Failed to connect to %s port %d: No route to host" % [ip, port]
	return "curl: (28) Failed to connect to %s port %d: Connection timed out" % [ip, port]


## The curl error for a reachable address with nothing listening on the port.
static func refused_error(ip: String, port: int) -> String:
	return "curl: (7) Failed to connect to %s port %d: Connection refused" % [ip, port]
