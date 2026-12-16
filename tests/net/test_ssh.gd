class_name TestSsh
extends GdUnitTestSuite
## NetworkSim.ssh_check / ssh_login (task 4.4): each precondition, in the order
## a real login meets them, on the router-on-a-stick topology. PC-A reaches R1
## at 192.168.10.1.

const F := SshResult.FailReason
const R1_IP: String = "192.168.10.1"


func _reason(r: SshResult) -> String:
	return SshResult.reason_name(r.reason)


## R1 with every SSH precondition met: user admin / secret s3cret.
func _ready_topo() -> TopoBuilder:
	var t := TopoBuilder.stick()
	assert_bool(t.sim.set_domain_name("R1", "lab.local").ok).is_true()
	assert_bool(t.sim.generate_rsa_key("R1").ok).is_true()
	assert_bool(t.sim.set_vty_option("R1", 0, 4, VtyLine.Option.TRANSPORT_SSH, true).ok).is_true()
	assert_bool(t.sim.set_vty_option("R1", 0, 4, VtyLine.Option.LOGIN_LOCAL, true).ok).is_true()
	assert_bool(t.sim.set_user_secret("R1", "admin", "s3cret").ok).is_true()
	return t


func test_all_preconditions_met() -> void:
	var t := _ready_topo()
	var r: SshResult = t.sim.ssh_check("PC-A", R1_IP, "admin")
	assert_bool(r.ok).is_true()
	assert_str(_reason(r)).is_equal("NONE")
	assert_str(r.target_id).is_equal("R1")
	assert_bool(r.ping.success).is_true()


func test_each_missing_precondition_is_reported_in_order() -> void:
	var t := TopoBuilder.stick()
	var steps: Array = [
		["DEFAULT_HOSTNAME", func() -> void: t.sim.set_hostname("R1", "Router")],
		["NO_DOMAIN_NAME", func() -> void: t.sim.set_hostname("R1", "EDGE")],
		["NO_RSA_KEY", func() -> void: t.sim.set_domain_name("R1", "lab.local")],
		["NO_SSH_TRANSPORT", func() -> void: t.sim.generate_rsa_key("R1")],
		["NO_LOGIN_LOCAL", func() -> void: t.sim.set_vty_option("R1", 0, 4, VtyLine.Option.TRANSPORT_SSH, true)],
		["UNKNOWN_USER", func() -> void: t.sim.set_vty_option("R1", 0, 4, VtyLine.Option.LOGIN_LOCAL, true)],
		["NONE", func() -> void: t.sim.set_user_secret("R1", "admin", "s3cret")],
	]
	for step: Array in steps:
		(step[1] as Callable).call()
		var r: SshResult = t.sim.ssh_check("PC-A", R1_IP, "admin")
		assert_str(_reason(r)).is_equal(step[0])
		assert_bool(r.ok).is_equal(step[0] == "NONE")
		assert_str(r.target_id).is_equal("R1")


func test_unreachable_carries_the_ping_reason() -> void:
	var t := _ready_topo()
	t.sim.set_admin_up("R1:GigabitEthernet0/0", false)
	var r: SshResult = t.sim.ssh_check("PC-A", R1_IP, "admin")
	assert_str(_reason(r)).is_equal("UNREACHABLE")
	assert_str(r.target_id).is_empty()
	assert_bool(r.ping.success).is_false()
	assert_int(r.ping.fail_reason).is_not_equal(PingResult.FailReason.NONE)


func test_a_pc_is_not_an_ssh_server() -> void:
	var t := _ready_topo()
	var r: SshResult = t.sim.ssh_check("PC-A", "192.168.20.10", "admin")
	assert_str(_reason(r)).is_equal("NOT_SSH_SERVER")
	assert_str(r.target_id).is_equal("PC-B")


func test_only_vty_line_0_counts() -> void:
	var t := _ready_topo()
	t.sim.set_vty_option("R1", 0, 0, VtyLine.Option.TRANSPORT_SSH, false)
	assert_str(_reason(t.sim.ssh_check("PC-A", R1_IP, "admin"))).is_equal("NO_SSH_TRANSPORT")


func test_ssh_login_checks_the_password() -> void:
	var t := _ready_topo()
	assert_bool(t.sim.ssh_login("PC-A", R1_IP, "admin", "s3cret").ok).is_true()
	var bad: SshResult = t.sim.ssh_login("PC-A", R1_IP, "admin", "guess")
	assert_str(_reason(bad)).is_equal("BAD_PASSWORD")
	assert_str(bad.target_id).is_equal("R1")
	# A missing precondition wins over the password.
	assert_str(_reason(t.sim.ssh_login("PC-A", R1_IP, "root", "s3cret"))).is_equal("UNKNOWN_USER")


func test_refused_before_login() -> void:
	var refused: Array = ["UNREACHABLE", "NOT_SSH_SERVER", "DEFAULT_HOSTNAME", "NO_DOMAIN_NAME", "NO_RSA_KEY", "NO_SSH_TRANSPORT"]
	for name: String in SshResult.FailReason.keys():
		var r := SshResult.fail(SshResult.FailReason[name], "", PingResult.new())
		assert_bool(r.refused_before_login()).override_failure_message(name).is_equal(refused.has(name))


func test_ssh_check_changes_nothing() -> void:
	var t := _ready_topo()
	var configs: Array[String] = []
	t.sim.events.config_changed.connect(func(id: String) -> void: configs.append(id))
	t.sim.ssh_check("PC-A", R1_IP, "admin")
	t.sim.ssh_login("PC-A", R1_IP, "admin", "nope")
	assert_array(configs).is_empty()
