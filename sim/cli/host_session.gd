class_name HostSession
extends ShellSession
## A terminal on a PC: a fixed Windows-style prompt and Windows-style errors.

const PROMPT: String = "C:\\>"
const ERR_NOT_RECOGNIZED: String = "'%s' is not recognized as an internal or external command,\noperable program or batch file."


func _local_prompt() -> String:
	return PROMPT


## An unknown first word is "not recognized"; a known command given the wrong
## arguments gets its usage line.
func _error(line: String, m: CliMatch) -> CliResult:
	var tokens: Array[CliToken] = CliTokenizer.tokenize(line, _registry.allow_quotes)
	var first: String = tokens[0].text
	var usage: String = CliFormatters.host_usage(first)
	var first_is_bad: bool = m.status == CliMatch.Status.INVALID and m.error_col == tokens[0].start
	if usage.is_empty() or first_is_bad:
		return CliResult.failure(ERR_NOT_RECOGNIZED % first)
	return CliResult.failure(usage)


## OpenSSH for Windows' wording.
func _ssh_text(kind: SshText, ip: String, user: String) -> String:
	match kind:
		SshText.TIMED_OUT:
			return "ssh: connect to host %s port 22: Connection timed out" % ip
		SshText.REFUSED:
			return "ssh: connect to host %s port 22: Connection refused" % ip
		SshText.RETRY:
			return "Permission denied, please try again."
		SshText.AUTH_FAILED:
			return "%s@%s: Permission denied (password)." % [user, ip]
		SshText.CLOSED:
			return "Connection to %s closed." % ip
	return ""


func _ssh_password_prompt(user: String, ip: String) -> String:
	return "%s@%s's password:" % [user, ip]
