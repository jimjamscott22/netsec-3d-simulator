class_name TestPortLabels
extends GdUnitTestSuite
## Link state on a port is shown in words in the crosshair prompt, and a cabled
## port that is down blinks, so amber and green don't differ by colour alone.

const MAIN_SCENE: PackedScene = preload("res://game/main.tscn")
const MISSION: String = "m1_vlan_ping"


func before_test() -> void:
	assert_bool(Sim.load_scenario_id(MISSION).ok).is_true()


func after_test() -> void:
	Sim.load_scenario_id(MISSION)


func _build_room() -> RoomBuilder:
	var main: Node = auto_free(MAIN_SCENE.instantiate())
	add_child(main)
	return main.get_node("Room/RoomBuilder") as RoomBuilder


func _label(socket: PortSocket) -> String:
	return str(socket.get_node("Target").get_meta("interact_label"))


func _led(socket: PortSocket) -> StandardMaterial3D:
	return (socket.get_node("LED") as MeshInstance3D).material_override as StandardMaterial3D


func test_the_prompt_names_each_ports_state() -> void:
	var builder: RoomBuilder = _build_room()
	assert_str(_label(builder.socket_for("PC-A:Ethernet0"))).is_equal("Eth0 — PC-A · up")
	assert_str(_label(builder.socket_for("R1:GigabitEthernet0/0"))).is_equal("Gi0/0 — R1 · down")
	assert_str(_label(builder.socket_for("S1:FastEthernet0/2"))).is_equal("Fa0/2 — S1 · no cable")
	assert_str(_label(builder.socket_for("R1:GigabitEthernet0/1"))).is_equal("Gi0/1 — R1 · reserved")


func test_the_prompt_follows_cabling_and_shutdown() -> void:
	var builder: RoomBuilder = _build_room()
	var free_port: PortSocket = builder.socket_for("S1:FastEthernet0/2")
	assert_bool(Sim.connect_link("S1:FastEthernet0/2", "PC-B:Ethernet0").ok).is_true()
	assert_str(_label(free_port)).is_equal("Fa0/2 — S1 · up")
	assert_bool(Sim.disconnect_link("S1:FastEthernet0/2").ok).is_true()
	assert_str(_label(free_port)).is_equal("Fa0/2 — S1 · no cable")


func test_only_a_cabled_port_that_is_down_blinks() -> void:
	var builder: RoomBuilder = _build_room()
	var down: PortSocket = builder.socket_for("R1:GigabitEthernet0/0")
	var up: PortSocket = builder.socket_for("PC-A:Ethernet0")
	down.apply_blink(0)
	up.apply_blink(0)
	assert_bool(_led(down).emission_enabled).is_true()
	down.apply_blink(PortSocket.BLINK_MSEC)
	up.apply_blink(PortSocket.BLINK_MSEC)
	# The dim half must be plain to see: an unlit, dark light, not a weaker amber.
	assert_bool(_led(down).emission_enabled).is_false()
	assert_float(_led(down).albedo_color.get_luminance()).is_less(PortSocket.LED_AMBER.get_luminance() * 0.3)
	assert_bool(_led(up).emission_enabled).is_true()
	down.apply_blink(PortSocket.BLINK_MSEC * 2)
	assert_bool(_led(down).emission_enabled).is_true()
	assert_that(_led(down).albedo_color).is_equal(PortSocket.LED_AMBER)


func test_a_port_that_comes_up_mid_blink_is_fully_lit() -> void:
	var builder: RoomBuilder = _build_room()
	var port: PortSocket = builder.socket_for("R1:GigabitEthernet0/0")
	port.apply_blink(PortSocket.BLINK_MSEC)
	port.set_link_state(true, true)
	assert_bool(_led(port).emission_enabled).is_true()
	assert_that(_led(port).albedo_color).is_equal(PortSocket.LED_GREEN)
	assert_bool(port.is_processing()).is_false()


func test_the_held_cable_prompt_leaves_the_state_out() -> void:
	var builder: RoomBuilder = _build_room()
	var main: Node = builder.get_parent().get_parent()
	var cabling: Cabling = main.get_node("CablingHUD") as Cabling
	cabling.interact(builder.socket_for("S1:FastEthernet0/2").get_node("Target") as Area3D)
	var status: Label = cabling.get_node("Status") as Label
	assert_str(status.text).contains("Cable from Fa0/2 — S1 ·")
	assert_str(status.text).not_contains("no cable")
