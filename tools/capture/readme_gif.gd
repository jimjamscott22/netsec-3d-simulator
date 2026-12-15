extends SceneTree
## Records the README's mission 1 clip (task R.5): the player cables PC-B into
## the switch, configures router-on-a-stick on R1 from its console, pings PC-B
## and gets the debrief. The switch's VLAN setup is applied before the clip
## starts, to keep it short. Run it in Movie Maker mode, which writes one PNG per
## frame at a fixed frame rate however slowly the machine renders:
##
##   tools/capture/make_readme_gif.sh            # frames + docs/media/m1_cabling_ping.gif
##
## or by hand:
##
##   godot --path . --resolution 1280x720 --fixed-fps 20 \
##     --write-movie /tmp/frames/frame.png -s tools/capture/readme_gif.gd
##
## Every player action goes through the game itself: interact presses are input
## events read by the player's crosshair ray, and terminal lines go through the
## same Terminal the player types into. Only the camera is placed by the script.
## Like tools/perf/perf_run.gd, it uses autoloads and game classes at run time
## only, because a -s script is compiled before the autoloads exist.

const MAIN_SCENE: String = "res://game/main.tscn"
const MISSION: String = "m1_vlan_ping"
## How far from a port or console the player stands, in metres.
const REACH: float = 0.75
## Characters typed per frame (two at 20 fps is a brisk 40 per second).
const TYPE_SPEED: int = 2

## The switch half of the solution, applied off camera before the clip.
const S1_SETUP: Array[String] = [
	"enable", "configure terminal", "vlan 20", "name SALES", "exit",
	"interface fa0/2", "switchport mode access", "switchport access vlan 20", "exit",
	"interface gi0/1", "switchport mode trunk", "end",
]
## The router half, typed on camera the way an admin would, abbreviations and all.
const R1_LINES: Array[String] = [
	"en", "conf t", "int g0/0", "no shut",
	"int g0/0.10", "encap dot1q 10", "ip add 192.168.10.1 255.255.255.0",
	"int g0/0.20", "encap dot1q 20", "ip add 192.168.20.1 255.255.255.0",
	"end", "ping 192.168.20.10",
]

var _main: Node
var _player: CharacterBody3D
var _camera: Camera3D
var _builder: Node3D
var _terminal: CanvasLayer


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var sim: Node = root.get_node("Sim")
	var result: Object = sim.load_scenario_id(MISSION)
	if not result.ok:
		_fail("could not load %s" % MISSION)
		return
	var s1: Object = sim.open_session("S1")
	for line: String in S1_SETUP:
		s1.submit(line)

	change_scene_to_file(MAIN_SCENE)
	await _frames(5)
	_main = current_scene
	_player = _main.get_node("Player")
	_camera = _player.get_node("Camera3D")
	_builder = _main.get_node("Room/RoomBuilder")
	_terminal = _main.get_node("Terminal")
	_main.get_node("MissionCard").close()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	var pc_b: Node3D = _builder.socket_for("PC-B:Ethernet0")
	var s1_port: Node3D = _builder.socket_for("S1:FastEthernet0/2")
	var r1_console: Node3D = _console("R1")
	if pc_b == null or s1_port == null or r1_console == null:
		_fail("missing a port or console in the room")
		return

	# The room, the HUD and the spare cable count.
	await _frames(20)
	# Pick up the spare cable at PC-B, then plug it into the switch.
	await _glide_to(pc_b, 34)
	await _interact()
	await _frames(16)
	await _glide_to(s1_port, 34)
	await _interact()
	await _frames(28)
	# Open R1's console and configure router-on-a-stick.
	await _glide_to(r1_console, 26)
	await _interact()
	await _frames(8)
	if not _terminal.call("is_open"):
		_fail("R1's console did not open")
		return
	for line: String in R1_LINES:
		await _type(line)
	while _terminal.call("is_revealing"):
		await process_frame
	await _frames(36)
	# Closing the terminal shows the debrief the completed mission was holding.
	_press_key(KEY_ESCAPE)
	await _frames(60)
	if not sim.call("objective_states").all(func(s: Object) -> bool: return s.passed):
		_fail("the mission did not complete")
		return
	print("readme_gif: done")
	quit(0)


func _fail(message: String) -> void:
	push_error("readme_gif: " + message)
	quit(1)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _console(device_id: String) -> Node3D:
	for node: Node in _builder.find_children("*", "Area3D", true, false):
		if node.get_meta("console_device", "") == device_id:
			return node as Node3D
	return null


## Walks the player to stand REACH metres in front of `target` (on the side the
## player starts from) while turning to look at it, easing in and out.
func _glide_to(target: Node3D, frames: int) -> void:
	var aim: Vector3 = target.global_position
	var away: Vector3 = Vector3(-1.5, 0.0, 0.0) - aim
	away.y = 0.0
	var stand: Vector3 = aim + away.normalized() * REACH
	stand.y = _player.global_position.y
	var from_pos: Vector3 = _player.global_position
	var from_yaw: float = _player.rotation.y
	var from_pitch: float = _camera.rotation.x
	var eye_height: float = _camera.global_position.y - _player.global_position.y
	var dir: Vector3 = aim - (stand + Vector3.UP * eye_height)
	var to_yaw: float = atan2(-dir.x, -dir.z)
	var to_pitch: float = atan2(dir.y, Vector2(dir.x, dir.z).length())
	for i in range(1, frames + 1):
		var t: float = smoothstep(0.0, 1.0, float(i) / frames)
		_player.global_position = from_pos.lerp(stand, t)
		_player.velocity = Vector3.ZERO
		_player.rotation.y = lerp_angle(from_yaw, to_yaw, t)
		_camera.rotation.x = lerpf(from_pitch, to_pitch, t)
		await process_frame


func _interact() -> void:
	var press := InputEventAction.new()
	press.action = "interact"
	press.pressed = true
	Input.parse_input_event(press)
	await _frames(2)
	var release := InputEventAction.new()
	release.action = "interact"
	Input.parse_input_event(release)


func _press_key(keycode: Key) -> void:
	var key := InputEventKey.new()
	key.keycode = keycode
	key.physical_keycode = keycode
	key.pressed = true
	Input.parse_input_event(key)


## Types `line` into the terminal a few characters a frame, then presses Enter.
func _type(line: String) -> void:
	while _terminal.call("is_revealing"):
		await process_frame
	var shown: int = 0
	while shown < line.length():
		shown = mini(shown + TYPE_SPEED, line.length())
		_terminal.call("set_input_text", line.substr(0, shown))
		await process_frame
	await _frames(3)
	_press_key(KEY_ENTER)
	await _frames(3)
