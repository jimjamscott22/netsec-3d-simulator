class_name TestSfx
extends GdUnitTestSuite
## Sound cues: each is built in code, and the game plays the right one for
## cabling, link state, objectives, mission end and ping replies.

const MAIN_SCENE: PackedScene = preload("res://game/main.tscn")
const MISSION: String = "m1_vlan_ping"


func before_test() -> void:
	assert_bool(Sim.load_scenario_id(MISSION).ok).is_true()


func after_test() -> void:
	Sim.load_scenario_id(MISSION)


var _heard: Array[Sfx.Cue] = []


func _build_main() -> Node:
	var main: Node = auto_free(MAIN_SCENE.instantiate())
	add_child(main)
	(main.get_node("MissionCard") as MissionCard).close()
	_heard = []
	(main.get_node("Sfx") as Sfx).played.connect(func(cue: Sfx.Cue) -> void: _heard.append(cue))
	return main


func _solve_config() -> void:
	for pair: Array in [
		["S1", ["enable", "configure terminal", "vlan 20", "name SALES", "exit",
			"interface fa0/2", "switchport mode access", "switchport access vlan 20", "exit",
			"interface gi0/1", "switchport mode trunk", "end"]],
		["R1", ["enable", "configure terminal", "interface gi0/0", "no shutdown", "exit",
			"interface gi0/0.10", "encapsulation dot1Q 10", "ip address 192.168.10.1 255.255.255.0", "exit",
			"interface gi0/0.20", "encapsulation dot1Q 20", "ip address 192.168.20.1 255.255.255.0", "end"]],
	]:
		var session: CliSession = Sim.open_session(pair[0])
		for line: String in pair[1]:
			assert_bool(session.submit(line).ok).override_failure_message(line).is_true()


func test_every_cue_is_a_short_quiet_sound() -> void:
	var seen: Array[PackedByteArray] = []
	for cue: Sfx.Cue in Sfx.Cue.values():
		var stream: AudioStreamWAV = Sfx.stream_for(cue)
		assert_int(stream.format).is_equal(AudioStreamWAV.FORMAT_16_BITS)
		assert_bool(stream.stereo).is_false()
		var seconds: float = stream.data.size() / 2.0 / stream.mix_rate
		assert_float(seconds).is_between(0.02, 1.0)
		var peak: int = 0
		for i: int in range(0, stream.data.size(), 2):
			peak = maxi(peak, absi(stream.data.decode_s16(i)))
		assert_int(peak).is_between(1000, 16000)
		assert_bool(seen.has(stream.data)).is_false()
		seen.append(stream.data)


func test_plugging_and_unplugging_a_cable() -> void:
	_build_main()
	assert_bool(Sim.connect_link("S1:FastEthernet0/2", "PC-B:Ethernet0").ok).is_true()
	assert_array(_heard).contains([Sfx.Cue.PLUG, Sfx.Cue.LINK_UP])
	_heard.clear()
	assert_bool(Sim.disconnect_link("S1:FastEthernet0/2").ok).is_true()
	assert_array(_heard).contains([Sfx.Cue.UNPLUG])
	assert_array(_heard).not_contains([Sfx.Cue.LINK_UP])


func test_picking_up_a_cable_and_being_refused() -> void:
	var main: Node = _build_main()
	var cabling: Cabling = main.get_node("CablingHUD") as Cabling
	var builder: RoomBuilder = main.get_node("Room/RoomBuilder") as RoomBuilder
	cabling.interact(builder.socket_for("R1:GigabitEthernet0/1").get_node("Target") as Area3D)
	assert_array(_heard).is_equal([Sfx.Cue.REJECTED])
	_heard.clear()
	var target: Area3D = builder.socket_for("S1:FastEthernet0/2").get_node("Target") as Area3D
	cabling.interact(target)
	assert_array(_heard).is_equal([Sfx.Cue.PICK_UP])
	_heard.clear()
	cabling.interact(target)
	assert_array(_heard).contains([Sfx.Cue.REJECTED])


func test_an_objective_passing_and_the_mission_completing() -> void:
	_build_main()
	_solve_config()
	assert_array(_heard).contains([Sfx.Cue.OBJECTIVE])
	_heard.clear()
	assert_bool(Sim.connect_link("S1:FastEthernet0/2", "PC-B:Ethernet0").ok).is_true()
	assert_array(_heard).contains([Sfx.Cue.COMPLETE])


func test_a_failed_mission() -> void:
	assert_bool(Sim.load_scenario_id("m2_log_triage").ok).is_true()
	_build_main()
	for attempt: int in 3:
		Sim.submit_report("attacker_ip", "192.0.2.%d" % attempt)
	assert_array(_heard).contains([Sfx.Cue.FAILED])


func test_ping_replies_and_timeouts_in_the_terminal() -> void:
	var main: Node = _build_main()
	var terminal: Terminal = main.get_node("Terminal") as Terminal
	terminal.reveal_enabled = false
	terminal.open("PC-A")
	terminal.submit_line("ping 192.168.10.10")
	assert_array(_heard).is_equal([Sfx.Cue.REPLY, Sfx.Cue.REPLY, Sfx.Cue.REPLY, Sfx.Cue.REPLY])
	_heard.clear()
	terminal.submit_line("ping 192.168.20.10")
	assert_array(_heard).is_equal([Sfx.Cue.TIMEOUT, Sfx.Cue.TIMEOUT, Sfx.Cue.TIMEOUT, Sfx.Cue.TIMEOUT])
	_heard.clear()
	terminal.submit_line("ipconfig")
	assert_array(_heard).is_empty()
