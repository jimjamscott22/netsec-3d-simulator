class_name TestSshCommand
extends GdUnitTestSuite
## `ssh -l <user> <ip>` on IOS (PRIV_EXEC) and on the PC shell (task 4.4): the
## password prompt, the far end's CLI nested in the terminal, and the messages a
## real client prints. Router-on-a-stick plus R2 on 10.0.0.0/30 from R1:Gi0/1.

const INVALID: String = "% Invalid input detected at '^' marker."
const R1_IP: String = "192.168.10.1"
const R2_IP: String = "10.0.0.2"

var _t: TopoBuilder
var _r1: CliSession
var _pc: CliSession


func before_test() -> void:
	_t = TopoBuilder.stick()
	_t.add("router_2port", "R2")
	_t.cable("R1:GigabitEthernet0/1", "R2:GigabitEthernet0/0")
	_t.up("R1:GigabitEthernet0/1")
	_t.up("R2:GigabitEthernet0/0")
	_t.set_ip("R1:GigabitEthernet0/1", "10.0.0.1", "255.255.255.252")
	_t.set_ip("R2:GigabitEthernet0/0", "10.0.0.2", "255.255.255.252")
	_prepare("R1")
	_prepare("R2")
	_r1 = _t.sim.open_session("R1")
	_all(_r1, ["enable"])
	_pc = _t.sim.open_session("PC-A")


## Every SSH precondition on `id`: user admin / secret s3cret.
func _prepare(id: String) -> void:
	_t.sim.set_domain_name(id, "lab.local")
	_t.sim.generate_rsa_key(id)
	_t.sim.set_vty_option(id, 0, 15, VtyLine.Option.TRANSPORT_SSH, true)
	_t.sim.set_vty_option(id, 0, 15, VtyLine.Option.LOGIN_LOCAL, true)
	_t.sim.set_user_secret(id, "admin", "s3cret")


func _all(session: CliSession, lines: Array) -> void:
	for line: String in lines:
		var res: CliResult = session.submit(line)
		assert_bool(res.ok).override_failure_message("'%s' failed: %s" % [line, res.output]).is_true()


func _fails(session: CliSession, line: String, output: String) -> void:
	var res: CliResult = session.submit(line)
	assert_bool(res.ok).override_failure_message(line).is_false()
	assert_str(res.output).is_equal(output)


# --- IOS client -------------------------------------------------------------------


func test_ios_login_runs_the_far_end_cli() -> void:
	var res: CliResult = _r1.submit("ssh -l admin 10.0.0.2")
	assert_bool(res.ok).is_true()
	assert_str(res.output).is_empty()
	assert_bool(_r1.is_password_prompt()).is_true()
	assert_str(_r1.prompt()).is_equal("Password:")
	_all(_r1, ["s3cret"])
	assert_bool(_r1.in_ssh()).is_true()
	assert_bool(_r1.is_password_prompt()).is_false()
	assert_str(_r1.prompt()).is_equal("R2>")
	# Commands now run on R2, in user EXEC, where the running config is off limits.
	_fails(_r1, "show running-config", " ".repeat("R2>show ".length()) + "^\n" + INVALID)


func test_ios_ssh_abbreviations_and_help() -> void:
	_all(_r1, ["ss -l admin 10.0.0.2", "s3cret"])
	assert_str(_r1.prompt()).is_equal("R2>")
	var other: CliSession = _t.sim.open_session("R1")
	_all(other, ["enable"])
	assert_str(other.help("")).contains("ssh")
	assert_str(other.help("ssh ")).contains("-l")
	assert_str(other.help("ssh -l admin ")).contains("A.B.C.D")


func test_ios_ssh_needs_privileged_exec() -> void:
	var user: CliSession = _t.sim.open_session("R1")
	assert_bool(user.submit("ssh -l admin 10.0.0.2").ok).is_false()
	assert_bool(user.is_password_prompt()).is_false()


func test_ios_wrong_password_three_times() -> void:
	_all(_r1, ["ssh -l admin 10.0.0.2"])
	var first: CliResult = _r1.submit("nope")
	assert_bool(first.ok).is_true()
	assert_str(first.output).is_empty()
	assert_str(_r1.prompt()).is_equal("Password:")
	_all(_r1, ["still-no"])
	_fails(_r1, "wrong", "% Authentication failed.")
	assert_bool(_r1.is_password_prompt()).is_false()
	assert_bool(_r1.in_ssh()).is_false()
	assert_str(_r1.prompt()).is_equal("R1#")


func test_ios_an_unknown_user_is_asked_for_a_password_and_then_refused() -> void:
	_all(_r1, ["ssh -l root 10.0.0.2"])
	assert_str(_r1.prompt()).is_equal("Password:")
	_all(_r1, ["s3cret", "s3cret"])
	_fails(_r1, "s3cret", "% Authentication failed.")


func test_ios_refused_and_timed_out() -> void:
	_t.sim.set_vty_option("R2", 0, 15, VtyLine.Option.TRANSPORT_SSH, false)
	_fails(_r1, "ssh -l admin 10.0.0.2", "% Connection refused by remote host")
	assert_bool(_r1.is_password_prompt()).is_false()
	_fails(_r1, "ssh -l admin 10.9.9.9", "% Connection timed out; remote host not responding")
	_t.sim.set_hostname("R2", "Router")
	_fails(_r1, "ssh -l admin 10.0.0.2", "% Connection refused by remote host")


func test_ios_exit_closes_the_connection_not_the_terminal() -> void:
	_all(_r1, ["ssh -l admin 10.0.0.2", "s3cret"])
	var res: CliResult = _r1.submit("exit")
	assert_bool(res.ok).is_true()
	assert_int(res.action).is_equal(CliResult.ShellAction.NONE)
	assert_str(res.output).is_equal("[Connection to 10.0.0.2 closed by foreign host]")
	assert_bool(_r1.in_ssh()).is_false()
	assert_str(_r1.prompt()).is_equal("R1#")
	# And the next exit closes the terminal as usual.
	assert_int(_r1.submit("exit").action).is_equal(CliResult.ShellAction.CLOSE_SESSION)


func test_enable_over_ssh_needs_an_enable_secret() -> void:
	_all(_r1, ["ssh -l admin 10.0.0.2", "s3cret"])
	_fails(_r1, "enable", "% No password set")
	assert_str(_r1.prompt()).is_equal("R2>")
	_t.sim.set_enable_secret("R2", "class")
	_all(_r1, ["enable"])
	assert_str(_r1.prompt()).is_equal("Password:")
	assert_bool(_r1.is_password_prompt()).is_true()
	_all(_r1, ["class"])
	assert_str(_r1.prompt()).is_equal("R2#")


func test_config_over_ssh_changes_the_far_end() -> void:
	_t.sim.set_enable_secret("R2", "class")
	_all(_r1, ["ssh -l admin 10.0.0.2", "s3cret", "enable", "class", "configure terminal", "hostname CORE"])
	assert_str(_r1.prompt()).is_equal("CORE(config)#")
	assert_str(_t.sim.get_device("R2").hostname).is_equal("CORE")
	assert_str(_t.sim.get_device("R1").hostname).is_equal("R1")
	# Ctrl+Z and exit belong to the far end too.
	_r1.ctrl_z()
	assert_str(_r1.prompt()).is_equal("CORE#")
	assert_str(_r1.submit("exit").output).is_equal("[Connection to 10.0.0.2 closed by foreign host]")


func test_help_and_tab_over_ssh_are_the_far_ends() -> void:
	_t.sim.set_enable_secret("R2", "class")
	_all(_r1, ["ssh -l admin 10.0.0.2", "s3cret", "enable", "class", "configure terminal"])
	assert_str(_r1.help("")).contains("hostname")
	assert_str(_r1.complete("hostn")).is_equal("hostname ")
	assert_bool(_r1.question_mark_is_literal("x")).is_false()


func test_history_keeps_commands_but_not_passwords() -> void:
	_t.sim.set_enable_secret("R2", "class")
	_all(_r1, ["ssh -l admin 10.0.0.2", "s3cret", "enable", "class", "show running-config"])
	assert_array(_r1.history()).is_equal(["enable", "ssh -l admin 10.0.0.2", "enable", "show running-config"])


# --- PC client --------------------------------------------------------------------


func test_pc_login_and_exit() -> void:
	var res: CliResult = _pc.submit("ssh -l admin 192.168.10.1")
	assert_bool(res.ok).is_true()
	assert_str(_pc.prompt()).is_equal("admin@192.168.10.1's password:")
	assert_bool(_pc.is_password_prompt()).is_true()
	_all(_pc, ["s3cret"])
	assert_str(_pc.prompt()).is_equal("R1>")
	# IOS rules over the connection: `?` is help again, not a literal character.
	assert_bool(_pc.question_mark_is_literal("show ip/")).is_false()
	var bye: CliResult = _pc.submit("exit")
	assert_str(bye.output).is_equal("Connection to 192.168.10.1 closed.")
	assert_int(bye.action).is_equal(CliResult.ShellAction.NONE)
	assert_str(_pc.prompt()).is_equal("C:\\>")


func test_pc_reaches_a_router_two_hops_away() -> void:
	_t.sim.add_static_route("R2", "192.168.10.0", "255.255.255.0", "10.0.0.1")
	_all(_pc, ["ssh -l admin 10.0.0.2", "s3cret"])
	assert_str(_pc.prompt()).is_equal("R2>")


func test_pc_wrong_passwords() -> void:
	_all(_pc, ["ssh -l admin 192.168.10.1"])
	var retry: CliResult = _pc.submit("x")
	assert_bool(retry.ok).is_true()
	assert_str(retry.output).is_equal("Permission denied, please try again.")
	_all(_pc, ["y"])
	_fails(_pc, "z", "admin@192.168.10.1: Permission denied (password).")
	assert_str(_pc.prompt()).is_equal("C:\\>")


func test_pc_refused_timed_out_and_bad_addresses() -> void:
	# R2 has no route back to PC-A's subnet.
	_fails(_pc, "ssh -l admin 10.0.0.2", "ssh: connect to host 10.0.0.2 port 22: Connection timed out")
	_fails(_pc, "ssh -l admin 192.168.20.10", "ssh: connect to host 192.168.20.10 port 22: Connection refused")
	_fails(_pc, "ssh -l admin web1", "ssh: Could not resolve hostname web1: No such host is known.")
	_fails(_pc, "ssh admin@192.168.10.1", "Usage: ssh -l <user> <ip address>")
	assert_bool(_pc.is_password_prompt()).is_false()


func test_pc_help_lists_ssh() -> void:
	assert_str(_pc.submit("help ssh").output).is_equal("Opens a secure shell to a router or switch.\n\nssh -l <user> <ip address>")
