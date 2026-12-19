extends SceneTree
## Scripted playtest driver. Loads a mission into the real game scene, closes
## the briefing, and plays a step file through the terminal's `submit_line`
## (the same path as pressing Enter), saving screenshots and printing objective
## states on the way. It does not walk the player or use the crosshair.
##
##   godot --path . --resolution 1280x720 -s tools/playtest/drive_mission.gd -- \
##       <mission_id> <steps file> [screenshot dir]
##
## Without a display (CI, a cloud container), wrap it in
## `xvfb-run -a -s "-screen 0 1280x720x24"`, and set XDG_DATA_HOME to a scratch
## folder so the run doesn't touch your saved progress.
##
## Step file: one step per line. Blank lines and lines starting with `#` are
## skipped. Lines starting with `@` are driver commands; anything else is typed
## into the open terminal.
##
##   @open <device>   open the terminal on a device (a new session each time,
##                    so an IOS device starts in user mode: type `enable`)
##   @close           close the terminal
##   @shot <name>     save <screenshot dir>/<name>.png
##   @states          print every objective: id, passed, detail
##   @transcript      print the open terminal's text
##   @wait <frames>   let frames pass (cards and HUD settle)
##   @report <field> <value>   file a report answer, as the report form's
##                    Submit does, and print whether it was right
##   @key <name>      press and release a key through the viewport, as a
##                    player would (`@key Escape` opens the pause menu)
##
## At the end it prints the objective states again and exits 0 if every
## objective passed (bonus ones included), 1 otherwise. See
## tools/playtest/m4_remote_access.txt and tools/playtest/m2_log_triage.txt.
## The script references autoloads and game classes only at run time, because
## a -s script is compiled before the autoloads exist.

const MAIN_SCENE: String = "res://game/main.tscn"
const REVEAL_FRAME_LIMIT: int = 5000

var _sim: Node
var _main: Node
var _term: CanvasLayer
var _shot_dir: String = ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("usage: -s tools/playtest/drive_mission.gd -- <mission_id> <steps file> [screenshot dir]")
		quit(2)
		return
	var steps: String = FileAccess.get_file_as_string(args[1])
	if steps.is_empty():
		push_error("drive: can't read steps file %s" % args[1])
		quit(2)
		return
	_shot_dir = args[2] if args.size() > 2 else OS.get_user_data_dir()
	DirAccess.make_dir_recursive_absolute(_shot_dir)
	await process_frame
	_sim = root.get_node("Sim")
	var result: Object = _sim.load_scenario_id(args[0])
	if not result.ok:
		push_error("drive: could not load %s" % args[0])
		quit(2)
		return
	change_scene_to_file(MAIN_SCENE)
	for i in 10:
		await process_frame
	_main = current_scene
	await _shot("00_briefing")
	_main.get_node("MissionCard").close()
	_term = _main.get_node("Terminal")
	for raw: String in steps.split("\n"):
		var line: String = raw.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		await _step(line)
	var all_passed: bool = _print_states("end")
	for i in 10:
		await process_frame
	await _shot("99_end")
	quit(0 if all_passed else 1)


func _step(line: String) -> void:
	if not line.begins_with("@"):
		await _type(line)
		return
	var parts: PackedStringArray = line.substr(1).split(" ", false, 1)
	var arg: String = parts[1] if parts.size() > 1 else ""
	match parts[0]:
		"open":
			_term.call("open", arg)
		"close":
			_term.call("close")
		"shot":
			await _shot(arg)
		"states":
			_print_states(arg)
		"transcript":
			print(_term.call("transcript"))
		"wait":
			for i in maxi(1, arg.to_int()):
				await process_frame
		"report":
			var field_value: PackedStringArray = arg.split(" ", false, 1)
			var value: String = field_value[1] if field_value.size() > 1 else ""
			var r: Object = _sim.call("submit_report", field_value[0], value)
			print("report %s=%s ok=%s correct=%s" % [field_value[0], value, r.ok, r.correct])
			for i in 5:
				await process_frame
		"key":
			await _press(arg)
		_:
			push_error("drive: unknown step %s" % line)


func _press(key_name: String) -> void:
	var code: Key = OS.find_keycode_from_string(key_name)
	if code == KEY_NONE:
		push_error("drive: unknown key %s" % key_name)
		return
	for pressed: bool in [true, false]:
		var k := InputEventKey.new()
		k.keycode = code
		k.physical_keycode = code
		k.pressed = pressed
		root.push_input(k)
	for i in 5:
		await process_frame


func _type(line: String) -> void:
	_term.call("submit_line", line)
	for i in REVEAL_FRAME_LIMIT:
		if not _term.call("is_revealing"):
			break
		await process_frame


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var path: String = _shot_dir.path_join(name + ".png")
	root.get_viewport().get_texture().get_image().save_png(path)
	print("shot: ", path)


func _print_states(tag: String) -> bool:
	print("--- objectives ", tag)
	var all_passed: bool = true
	for s: Object in _sim.call("objective_states"):
		print("%s passed=%s %s" % [s.id, s.passed, s.detail])
		all_passed = all_passed and s.passed
	return all_passed
