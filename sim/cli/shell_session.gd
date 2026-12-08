@abstract
class_name ShellSession
extends CliSession
## Base of the PC and server terminals. They are CliSessions (so the UI binds to
## one session type and gets history, `?` help and Tab for free) with a fixed
## prompt and their own error style instead of the IOS `^` marker. Commands run
## by full name; how a bad line is reported is each shell's `_error`.


func submit(line: String) -> CliResult:
	_record(line)
	var m: CliMatch = _registry.lookup(mode(), line)
	if m.status == CliMatch.Status.EMPTY:
		return CliResult.ok_output("")
	if m.status != CliMatch.Status.OK:
		return _error(line, m)
	var res: Variant = m.handler.call(self, m.args, m.negated)
	if res is CliResult:
		return res
	return CliResult.ok_output("")


## In a shell, `?` is typed as a character inside an open double quote, and in a
## word that already holds a `/` after its first character: a URL query
## (`http://10.0.10.5/login.php?user=x`) or a path. Elsewhere it still asks for
## help, so `?` on an empty line, after a space, after a partial command or as
## Windows' `/?` lists the choices as before.
func question_mark_is_literal(before: String) -> bool:
	if _registry.allow_quotes and before.count('"') % 2 == 1:
		return true
	var start: int = maxi(before.rfind(" "), before.rfind("\t")) + 1
	return before.substr(start).find("/", 1) != -1


## The failure for a line that did not parse (`m.status` is not OK or EMPTY).
@abstract func _error(line: String, m: CliMatch) -> CliResult
