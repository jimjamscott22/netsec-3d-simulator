class_name HttpUrl
extends RefCounted
## A URL as `curl` takes it (SPEC §7.6): `[http://]<ipv4>[:port]/<route>?<query>`.
## The route and every query key and value are percent-decoded (`%27` → `'`,
## `+` → space in the query), so a quoted raw payload and a percent-encoded one
## compare the same. A fragment (`#...`) is dropped, as curl never sends it.

enum Problem {
	NONE,
	## Not `http://` (curl: (1) Protocol "<scheme>" not supported).
	PROTOCOL,
	## No host (curl: (3) URL rejected: No host part in the URL).
	NO_HOST,
	## A port that is not a number from 1 to 65535 (curl: (3)).
	BAD_PORT,
	## A host that is not an IPv4 address: the sim has no DNS (curl: (6)).
	UNRESOLVED,
}

const DEFAULT_PORT: int = 80

## RFC 3986 scheme: a letter, then letters, digits, `+`, `-` or `.`.
static var _scheme_re: RegEx = RegEx.create_from_string("^([A-Za-z][A-Za-z0-9+.-]*)://")

var problem: Problem = Problem.NONE
## The scheme when `problem` is PROTOCOL, else "http".
var scheme: String = "http"
## The host as written (an IPv4 address unless `problem` is set).
var host: String = ""
var port: int = DEFAULT_PORT
## Decoded path, always starting with "/".
var route: String = "/"
## Decoded key -> decoded value. A key given twice keeps its last value, as PHP does.
var query: Dictionary[String, String] = {}


static func parse(text: String) -> HttpUrl:
	var u := HttpUrl.new()
	var rest: String = text.strip_edges()
	# Only a scheme at the very start counts, so a `://` inside the path or a
	# query value (`?q=http://x`) never changes how the URL itself is read.
	var m: RegExMatch = _scheme_re.search(rest)
	if m != null:
		var scheme_text: String = m.get_string(1)
		if scheme_text.to_lower() != "http":
			u.problem = Problem.PROTOCOL
			u.scheme = scheme_text
			return u
		rest = rest.substr(m.get_end())
	var hash: int = rest.find("#")
	if hash != -1:
		rest = rest.substr(0, hash)
	var query_text: String = ""
	var q: int = rest.find("?")
	if q != -1:
		query_text = rest.substr(q + 1)
		rest = rest.substr(0, q)
	var slash: int = rest.find("/")
	var authority: String = rest if slash == -1 else rest.substr(0, slash)
	if slash != -1:
		u.route = decode(rest.substr(slash), false)
	if not u._parse_authority(authority):
		return u
	for pair: String in query_text.split("&", false):
		var eq: int = pair.find("=")
		var key: String = decode(pair if eq == -1 else pair.substr(0, eq), true)
		u.query[key] = "" if eq == -1 else decode(pair.substr(eq + 1), true)
	return u


func ok() -> bool:
	return problem == Problem.NONE


## Percent-decodes `text` as UTF-8. With `plus_is_space` (query strings), `+`
## becomes a space. A `%` not followed by two hex digits is kept as written.
static func decode(text: String, plus_is_space: bool) -> String:
	var bytes := PackedByteArray()
	var src: PackedByteArray = text.to_utf8_buffer()
	var i: int = 0
	while i < src.size():
		var b: int = src[i]
		if b == 0x25 and i + 2 < src.size() and _is_hex(src[i + 1]) and _is_hex(src[i + 2]):
			bytes.append(_hex_value(src[i + 1]) * 16 + _hex_value(src[i + 2]))
			i += 3
			continue
		bytes.append(0x20 if plus_is_space and b == 0x2B else b)
		i += 1
	return bytes.get_string_from_utf8()


func _parse_authority(authority: String) -> bool:
	var host_text: String = authority
	var colon: int = authority.rfind(":")
	if colon != -1:
		host_text = authority.substr(0, colon)
		var port_text: String = authority.substr(colon + 1)
		if not port_text.is_valid_int() or port_text.to_int() < 1 or port_text.to_int() > 65535:
			problem = Problem.BAD_PORT
			host = host_text
			return false
		port = port_text.to_int()
	host = host_text
	if host.is_empty():
		problem = Problem.NO_HOST
		return false
	if not IPv4.is_valid(host):
		problem = Problem.UNRESOLVED
		return false
	return true


static func _is_hex(b: int) -> bool:
	return (b >= 0x30 and b <= 0x39) or (b >= 0x41 and b <= 0x46) or (b >= 0x61 and b <= 0x66)


static func _hex_value(b: int) -> int:
	if b <= 0x39:
		return b - 0x30
	if b <= 0x46:
		return b - 0x41 + 10
	return b - 0x61 + 10
