extends SceneTree
## Performance pass for task R.2 (SPEC §2 budget). Loads each mission in the
## real game scene, stands the player at fixed viewpoints, and records per view:
## frame time (average and 99th percentile), draw calls, visible triangles,
## objects, video memory and process memory (resident memory on Linux and
## macOS; Godot static memory elsewhere). Prints a Markdown table and writes
## it to $PERF_OUT (default user://perf.md).
##
##   godot --path . --resolution 1280x720 -s tools/perf/perf_run.gd
##   godot --path . --resolution 1920x1080 -s tools/perf/perf_run.gd
##
## Run it from a terminal on the machine being measured, not from the editor.
## V-sync is turned off so the frame rate is not capped at the refresh rate.
## The script references autoloads and game classes only at run time, because
## a -s script is compiled before the autoloads exist.

const MISSIONS: Array[String] = ["m1_vlan_ping", "m2_log_triage", "m3_web_patch", "m4_remote_access", "m5_nat_acl", "m6_rogue_dhcp", "m7_arp_spoof"]
const MAIN_SCENE: String = "res://game/main.tscn"
const WARMUP_FRAMES: int = 45
const SAMPLE_FRAMES: int = 120
## Where the player stands and which way they face. Yaw 0 faces -Z (the racks).
const VIEWS: Array[Dictionary] = [
	{"name": "spawn, racks", "pos": Vector3(-1.5, 0.05, 0.0), "yaw": 0.0},
	{"name": "spawn, desks", "pos": Vector3(-1.5, 0.05, 0.0), "yaw": 180.0},
	{"name": "spawn, east", "pos": Vector3(-1.5, 0.05, 0.0), "yaw": -90.0},
	{"name": "east wall, whole room", "pos": Vector3(3.6, 0.05, 2.6), "yaw": 55.0},
	{"name": "west wall, whole room", "pos": Vector3(-3.6, 0.05, 2.6), "yaw": -55.0},
	{"name": "at rack A", "pos": Vector3(-1.5, 0.05, -1.4), "yaw": 0.0},
]

var _rows: Array[String] = []
var _worst: Dictionary = {"draw_calls": 0, "triangles": 0, "objects": 0, "p99_ms": 0.0, "rss_mb": 0.0}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	await process_frame
	var sim: Node = root.get_node("Sim")
	var size: Vector2i = root.get_visible_rect().size
	_rows.append("Resolution %dx%d. Renderer: %s, adapter: %s." % [
		size.x, size.y, RenderingServer.get_current_rendering_driver_name(),
		RenderingServer.get_video_adapter_name()])
	_rows.append("")
	_rows.append("| Mission | View | Avg ms | Avg fps | p99 ms | Draw calls | Triangles | Objects | Video MB | RAM MB |")
	_rows.append("|---|---|---|---|---|---|---|---|---|---|")
	for mission: String in MISSIONS:
		var result: Object = sim.load_scenario_id(mission)
		if not result.ok:
			push_error("perf: could not load %s" % mission)
			continue
		change_scene_to_file(MAIN_SCENE)
		for i in 10:
			await process_frame
		var main: Node = current_scene
		main.get_node("MissionCard").close()
		var player: Node3D = main.get_node("Player")
		player.set_physics_process(false)
		player.set_process_unhandled_input(false)
		for view: Dictionary in VIEWS:
			player.global_position = view["pos"]
			player.rotation = Vector3(0.0, deg_to_rad(view["yaw"]), 0.0)
			(player.get_node("Camera3D") as Camera3D).rotation.x = 0.0
			await _measure(mission, view["name"])
		player.global_position = VIEWS[0]["pos"]
		player.rotation = Vector3.ZERO
		await _measure_ui(mission, main)
	_rows.append("")
	_rows.append("Worst view: %d draw calls, %d triangles, %d objects, p99 %.1f ms, %.0f MB RAM." % [
		_worst["draw_calls"], _worst["triangles"], _worst["objects"], _worst["p99_ms"], _worst["rss_mb"]])
	var text: String = "\n".join(_rows) + "\n"
	print(text)
	var out_path: String = OS.get_environment("PERF_OUT")
	if out_path.is_empty():
		out_path = "user://perf.md"
	var f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		print("perf: wrote %s" % ProjectSettings.globalize_path(out_path))
	quit()


## The heaviest screen of each mission, measured over the room view: the
## terminal while commands run and print, while a ping reveal plays and with a
## long scrollback; the log viewer with a filter; the code editor.
func _measure_ui(mission: String, main: Node) -> void:
	match mission:
		"m1_vlan_ping":
			var terminal: Node = main.get_node("Terminal")
			if not terminal.open("S1"):
				push_error("perf: could not open a terminal on S1")
				return
			terminal.submit_line("enable")
			# show output has no reveal delay: each command runs and prints within
			# the frame it is submitted in, so submit one on every sampled frame.
			await _measure(mission, "terminal, show run every frame", true,
				terminal.submit_line.bind("show running-config"))
			await _measure(mission, "terminal, long scrollback")
			terminal.close()
			# A failing Windows ping reveals one "Request timed out" line every
			# 0.8 s; start another whenever the last one has finished.
			if not terminal.open("PC-A"):
				push_error("perf: could not open a terminal on PC-A")
				return
			var ping: Callable = func() -> void:
				if not terminal.is_revealing():
					terminal.submit_line("ping 192.168.20.10")
			ping.call()
			if not terminal.is_revealing():
				push_error("perf: the ping on PC-A did not start a reveal")
			await _measure(mission, "terminal, ping reveal", true, ping)
			terminal.close()
		"m2_log_triage":
			var viewer: Node = main.get_node("LogViewer")
			viewer.open()
			viewer.select_file(0)
			await _measure(mission, "log viewer, largest file")
			viewer.set_filter_text("Failed")
			await _measure(mission, "log viewer, filtered")
			viewer.close()
		"m3_web_patch":
			var editor: Node = main.get_node("PatchEditor")
			editor.open("WEB1", "/var/www/login.php")
			await _measure(mission, "code editor, login.php")
			editor.close()


## `per_frame`, if given, runs before every sampled frame, and its run time
## counts toward that frame.
func _measure(mission: String, view_name: String, warm_up: bool = true, per_frame: Callable = Callable()) -> void:
	if warm_up:
		for i in WARMUP_FRAMES:
			await process_frame
	var times: Array[float] = []
	var draw_calls: int = 0
	var triangles: int = 0
	var objects: int = 0
	var last: int = Time.get_ticks_usec()
	for i in SAMPLE_FRAMES:
		if per_frame.is_valid():
			per_frame.call()
		await process_frame
		var now: int = Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		draw_calls = maxi(draw_calls, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		triangles = maxi(triangles, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		objects = maxi(objects, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
	var total: float = 0.0
	for t: float in times:
		total += t
	var avg: float = total / times.size()
	var sorted: Array[float] = times.duplicate()
	sorted.sort()
	var p99: float = sorted[int(floor(0.99 * (sorted.size() - 1)))]
	var shots: String = OS.get_environment("PERF_SHOTS")
	if not shots.is_empty():
		root.get_texture().get_image().save_png("%s/%s-%s.png" % [shots, mission, view_name.replace(",", "").replace(" ", "_")])
	var video_mb: float = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0
	var rss_mb: float = _rss_mb()
	_rows.append("| %s | %s | %.1f | %.0f | %.1f | %d | %d | %d | %.0f | %.0f |" % [
		mission, view_name, avg, 1000.0 / avg, p99, draw_calls, triangles, objects, video_mb, rss_mb])
	_worst["draw_calls"] = maxi(_worst["draw_calls"], draw_calls)
	_worst["triangles"] = maxi(_worst["triangles"], triangles)
	_worst["objects"] = maxi(_worst["objects"], objects)
	_worst["p99_ms"] = maxf(_worst["p99_ms"], p99)
	_worst["rss_mb"] = maxf(_worst["rss_mb"], rss_mb)


## Resident memory of the whole process on Linux (`ps`; Godot reads /proc files
## as empty because they report size 0). Elsewhere, Godot's own static memory,
## which leaves out driver and texture memory: check the OS task manager there.
func _rss_mb() -> float:
	if OS.get_name() in ["Linux", "FreeBSD", "macOS"]:
		var out: Array = []
		if OS.execute("ps", ["-o", "rss=", "-p", str(OS.get_process_id())], out) == 0 and not out.is_empty():
			var kb: String = str(out[0]).strip_edges()
			if kb.is_valid_int():
				return kb.to_int() / 1024.0
	return Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
