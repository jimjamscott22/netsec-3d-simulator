class_name TestConsolePassword
extends GdUnitTestSuite
## `line console 0`, `password` and `login`, the login a protected console asks
## for, and the `show` commands user EXEC allows.

const INVALID: String = "% Invalid input detected at '^' marker."
const INCOMPLETE: String = "% Incomplete command."

var _t: TopoBuilder
var _configs: int = 0


func before_test() -> void:
	_t = TopoBuilder.stick()
	_configs = 0
	_t.sim.events.config_changed.connect(func(_id: String) -> void: _configs += 1)


func _all(session: CliSession, lines: Array) -> void:
	for line: String in lines:
		var res: CliResult = session.submit(line)
		assert_bool(res.ok).override_failure_message("'%s' failed: %s" % [line, res.output]).is_true()


## A console on `id`, in global config, after `lines`.
func _config(id: String, lines: Array = []) -> CliSession:
	var session: CliSession = _t.sim.open_session(id)
	_all(session, ["enable", "configure terminal"] + lines)
	return session


func _caret(session: CliSession, col: int) -> String:
	return " ".repeat(session.prompt().length() + col) + "^\n" + INVALID


func _running(id: String) -> PackedStringArray:
	return CliFormatters.running_config(_t.sim.get_device(id)).split("\n")


# --- commands ---------------------------------------------------------------------


func test_line_console_enters_line_config() -> void:
	var s: CliSession = _config("R1", ["line console 0"])
	assert_int(s.mode()).is_equal(CliMode.Id.LINE_CONFIG)
	assert_str(s.prompt()).is_equal("R1(config-line)#")
	assert_str(s.context_line()).is_equal("console 0")
	_all(s, ["line vty 0 4", "li c 0"])
	assert_str(s.context_line()).is_equal("console 0")


func test_there_is_only_console_0() -> void:
	var s: CliSession = _config("R1")
	assert_str(s.submit("line console 1").output).is_equal(_caret(s, 13))
	assert_str(s.submit("line console").output).is_equal(INCOMPLETE)


func test_password_and_login_set_the_console_on_routers_and_switches() -> void:
	_config("R1", ["line console 0", "password Cisco1", "login"])
	_config("S1", ["lin con 0", "pass class", "logi"])
	assert_str(_t.sim.get_device("R1").console_password).is_equal("Cisco1")
	assert_bool(_t.sim.get_device("R1").console_login).is_true()
	assert_str(_t.sim.get_device("S1").console_password).is_equal("class")
	assert_bool(_t.sim.get_device("S1").console_login).is_true()
	assert_int(_configs).is_equal(4)


func test_repeating_the_commands_changes_nothing() -> void:
	var s: CliSession = _config("R1", ["line console 0", "password cisco", "login"])
	_configs = 0
	_all(s, ["password cisco", "login"])
	assert_int(_configs).is_equal(0)


func test_no_forms_clear_them() -> void:
	_config("R1", ["line console 0", "password cisco", "login", "no password", "no login"])
	assert_str(_t.sim.get_device("R1").console_password).is_empty()
	assert_bool(_t.sim.get_device("R1").console_login).is_false()


func test_login_without_a_password_warns_and_locks_nobody_out() -> void:
	var s: CliSession = _config("R1", ["line console 0"])
	var r: CliResult = s.submit("login")
	assert_bool(r.ok).is_true()
	assert_str(r.output).is_equal("% Login disabled on line 0, until 'password' is set")
	assert_str(_t.sim.open_session("R1").prompt()).is_equal("R1>")


func test_password_needs_a_word_and_line_config() -> void:
	var s: CliSession = _config("R1")
	assert_str(s.submit("password cisco").output).is_equal(_caret(s, 0))
	_all(s, ["line console 0"])
	assert_str(s.submit("password").output).is_equal(INCOMPLETE)


func test_vty_only_commands_are_rejected_on_the_console() -> void:
	var s: CliSession = _config("R1", ["line console 0"])
	for line: String in ["login local", "transport input ssh"]:
		assert_str(s.submit(line).output).override_failure_message(line).is_equal(_caret(s, 0))


func test_help_lists_the_console_commands() -> void:
	var s: CliSession = _config("R1")
	assert_str(s.help("line ")).contains("console").contains("vty")
	_all(s, ["line console 0"])
	assert_str(s.help("")).contains("password").contains("login")


func test_sim_calls_reject_bad_targets_and_values() -> void:
	var sim: NetworkSim = _t.sim
	assert_int(sim.set_console_password("nope", "x").reason).is_equal(ConfigResult.Reason.UNKNOWN_DEVICE)
	assert_int(sim.set_console_password("PC-A", "x").reason).is_equal(ConfigResult.Reason.WRONG_DEVICE_TYPE)
	assert_int(sim.set_console_password("R1", "a b").reason).is_equal(ConfigResult.Reason.INVALID_VALUE)
	assert_int(sim.set_console_login("PC-A", true).reason).is_equal(ConfigResult.Reason.WRONG_DEVICE_TYPE)
	assert_int(sim.set_vty_password("R1", 0, 16, "x").reason).is_equal(ConfigResult.Reason.INVALID_VALUE)


# --- vty lines ----------------------------------------------------------------------


func test_password_and_login_on_vty_lines_leave_the_console_alone() -> void:
	_config("R1", ["line vty 0 4", "password cisco", "login"])
	var r1: Device = _t.sim.get_device("R1")
	assert_str(r1.vty_lines[4].password).is_equal("cisco")
	assert_bool(r1.vty_lines[4].login).is_true()
	assert_str(r1.vty_lines[5].password).is_empty()
	assert_str(r1.console_password).is_empty()
	assert_bool(r1.console_login).is_false()


func test_login_and_login_local_replace_each_other() -> void:
	var s: CliSession = _config("R1", ["line vty 0 4", "login local", "login"])
	var line: VtyLine = _t.sim.get_device("R1").vty_lines[0]
	assert_bool(line.login and not line.login_local).is_true()
	_all(s, ["login local"])
	assert_bool(line.login_local and not line.login).is_true()
	_all(s, ["no login"])
	assert_bool(line.login_local or line.login).is_false()


# --- show running-config ------------------------------------------------------------


func test_running_config_line_section_golden() -> void:
	_config("R1", [
		"line console 0", "password cisco", "login", "line vty 0 4", "password class", "login",
		"line vty 5 15", "login local", "transport input ssh",
	])
	assert_array(_running("R1").slice(-11)).is_equal(PackedStringArray([
		"line con 0", " password cisco", " login",
		"line vty 0 4", " password class", " login",
		"line vty 5 15", " login local", " transport input ssh",
		"!", "end",
	]))


# --- logging in ---------------------------------------------------------------------


func _protect(id: String) -> void:
	_t.sim.set_console_password(id, "cisco")
	_t.sim.set_console_login(id, true)


func test_a_protected_console_asks_before_user_exec() -> void:
	_protect("R1")
	var s: CliSession = _t.sim.open_session("R1")
	assert_str(s.greeting()).is_equal("User Access Verification\n")
	assert_str(s.prompt()).is_equal("Password:")
	assert_bool(s.is_password_prompt()).is_true()
	assert_str(s.help("")).is_empty()
	assert_str(s.complete("en")).is_equal("en")
	_all(s, ["cisco"])
	assert_str(s.prompt()).is_equal("R1>")
	assert_bool(s.is_password_prompt()).is_false()
	assert_str(s.greeting()).is_empty()
	assert_array(s.history()).is_empty()


func test_three_wrong_passwords_start_the_login_over() -> void:
	_protect("R1")
	var s: CliSession = _t.sim.open_session("R1")
	for attempt: int in 2:
		for guess: String in ["enable", ""]:
			assert_str(s.submit(guess).output).is_empty()
		var r: CliResult = s.submit("CISCO")
		assert_bool(r.ok).is_false()
		assert_str(r.output).is_equal("% Bad passwords\n\nUser Access Verification\n")
		assert_str(s.prompt()).is_equal("Password:")
	s.ctrl_z()
	assert_str(s.prompt()).is_equal("Password:")
	_all(s, ["cisco"])
	assert_str(s.prompt()).is_equal("R1>")


func test_enable_still_asks_for_its_own_secret() -> void:
	_protect("R1")
	_t.sim.set_enable_secret("R1", "class")
	var s: CliSession = _t.sim.open_session("R1")
	_all(s, ["cisco", "enable"])
	assert_str(s.prompt()).is_equal("Password:")
	_all(s, ["class"])
	assert_str(s.prompt()).is_equal("R1#")


func test_a_password_without_login_is_not_asked_for() -> void:
	_t.sim.set_console_password("R1", "cisco")
	var s: CliSession = _t.sim.open_session("R1")
	assert_str(s.prompt()).is_equal("R1>")
	assert_str(s.greeting()).is_empty()


func test_ssh_does_not_ask_for_the_console_password() -> void:
	_protect("R1")
	_t.sim.set_domain_name("R1", "lab.local")
	_t.sim.generate_rsa_key("R1")
	_t.sim.set_vty_option("R1", 0, 15, VtyLine.Option.TRANSPORT_SSH, true)
	_t.sim.set_vty_option("R1", 0, 15, VtyLine.Option.LOGIN_LOCAL, true)
	_t.sim.set_user_secret("R1", "admin", "s3cret")
	var pc: CliSession = _t.sim.open_session("PC-A")
	_all(pc, ["ssh -l admin 192.168.10.1", "s3cret"])
	assert_str(pc.prompt()).is_equal("R1>")


# --- show in user EXEC ----------------------------------------------------------------


func test_user_exec_runs_the_same_show_commands() -> void:
	var by_device: Dictionary = {
		"R1": ["show ip interface brief", "sh ip ro", "show access-lists", "show ip nat translations"],
		"S1": ["show ip interface brief", "sh vl br"],
	}
	for id: String in by_device:
		var user: CliSession = _t.sim.open_session(id)
		var priv: CliSession = _t.sim.open_session(id)
		_all(priv, ["enable"])
		for line: String in by_device[id]:
			var r: CliResult = user.submit(line)
			assert_bool(r.ok).override_failure_message("%s: %s" % [line, r.output]).is_true()
			assert_str(r.output).is_equal(priv.submit(line).output)
		assert_str(user.help("show ")).contains("ip").not_contains("running-config")


func test_running_config_stays_privileged() -> void:
	var s: CliSession = _t.sim.open_session("R1")
	assert_str(s.submit("show running-config").output).is_equal(_caret(s, 5))
