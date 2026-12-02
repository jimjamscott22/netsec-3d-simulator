class_name PatchMatcher
extends RefCounted
## Decides whether a patch region holds an accepted fix (SPEC §7.5). The region
## text is normalized first: comments (`//`, `#`, `/* */`) and all whitespace
## are dropped outside string literals, while string literals, quotes included,
## are kept exactly as written. The result must then match one `accept` regex in
## full, anchored at both ends, so extra statements, split keywords, deleted code
## and an empty region all fail.

enum _State { CODE, SINGLE, DOUBLE, LINE_COMMENT, BLOCK_COMMENT }


## `code` with comments and whitespace removed outside string literals. A
## backslash inside a string escapes the next character, so an escaped quote
## does not end the string. An unterminated string runs to the end and is kept;
## an unterminated block comment runs to the end and is dropped.
static func normalize(code: String) -> String:
	var out: PackedStringArray = PackedStringArray()
	var state: _State = _State.CODE
	var i: int = 0
	var n: int = code.length()
	while i < n:
		var c: String = code[i]
		var next: String = code[i + 1] if i + 1 < n else ""
		match state:
			_State.CODE:
				if c == "'":
					state = _State.SINGLE
					out.append(c)
				elif c == "\"":
					state = _State.DOUBLE
					out.append(c)
				elif c == "#" or (c == "/" and next == "/"):
					state = _State.LINE_COMMENT
				elif c == "/" and next == "*":
					state = _State.BLOCK_COMMENT
					i += 1
				elif not _is_space(c):
					out.append(c)
			_State.SINGLE, _State.DOUBLE:
				out.append(c)
				if c == "\\" and next != "":
					out.append(next)
					i += 1
				elif c == ("'" if state == _State.SINGLE else "\""):
					state = _State.CODE
			_State.LINE_COMMENT:
				if c == "\n":
					state = _State.CODE
			_State.BLOCK_COMMENT:
				if c == "*" and next == "/":
					state = _State.CODE
					i += 1
		i += 1
	return "".join(out)


## True when the normalized `region_text` fully matches at least one pattern in
## `accept`. A pattern that does not compile never matches (the scenario
## validator rejects such patterns before a scenario loads).
static func is_accepted(region_text: String, accept: Array[String]) -> bool:
	var normalized: String = normalize(region_text)
	for pattern in accept:
		var re: RegEx = compile(pattern)
		if re != null and re.search(normalized) != null:
			return true
	return false


## `pattern` compiled with full-match anchors (`\A(?:pattern)\z`), or null when
## it does not compile. Compile errors are not printed; the validator reports
## them with their JSON path instead. The bare pattern must compile on its own
## too, so one like `a)|(b` cannot close the group early and escape the anchors.
static func compile(pattern: String) -> RegEx:
	var re := RegEx.new()
	if re.compile(pattern, false) != OK:
		return null
	if re.compile("\\A(?:%s)\\z" % pattern, false) != OK:
		return null
	return re


static func _is_space(c: String) -> bool:
	return c == " " or c == "\t" or c == "\n" or c == "\r" or c == "\f" or c == "\v"
