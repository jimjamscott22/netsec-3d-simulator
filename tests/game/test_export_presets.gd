class_name TestExportPresets
extends GdUnitTestSuite
## Pins the parts of `export_presets.cfg` that a build silently breaks without:
## the scenario JSON shipped (Godot 4 loads `.json` as a resource and exports it
## anyway; the include filter makes that explicit, and no exclude may drop it),
## test and editor-only code left out, and a web build that needs no special
## server headers (task R.1).

const PRESETS_PATH: String = "res://export_presets.cfg"
const EXPECTED: Dictionary[String, String] = {
	"Windows": "Windows Desktop",
	"Linux": "Linux",
	"Web": "Web",
}
const MUST_EXCLUDE: Array[String] = ["tests/*", "addons/gdUnit4/*", "docs/*", "tools/*", "reports/*", "build/*"]


func _presets() -> Dictionary[String, String]:
	var cfg := ConfigFile.new()
	assert_int(cfg.load(PRESETS_PATH)).is_equal(OK)
	var out: Dictionary[String, String] = {}
	for section: String in cfg.get_sections():
		if section.begins_with("preset.") and not section.ends_with(".options"):
			out[cfg.get_value(section, "name")] = section
	return out


func _cfg() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(PRESETS_PATH)
	return cfg


func _filters(value: String) -> Array[String]:
	var out: Array[String] = []
	for part: String in value.split(",", false):
		out.append(part.strip_edges())
	return out


func test_there_is_one_preset_per_release_platform() -> void:
	var presets: Dictionary[String, String] = _presets()
	assert_array(presets.keys()).contains_exactly_in_any_order(EXPECTED.keys())
	var cfg: ConfigFile = _cfg()
	for name: String in EXPECTED:
		assert_str(cfg.get_value(presets[name], "platform")).override_failure_message(name).is_equal(EXPECTED[name])
		assert_bool(cfg.get_value(presets[name], "runnable")).is_true()


func test_every_preset_ships_the_scenarios() -> void:
	var presets: Dictionary[String, String] = _presets()
	var cfg: ConfigFile = _cfg()
	var scenarios: PackedStringArray = DirAccess.get_files_at("res://scenarios")
	assert_int(scenarios.size()).is_greater(0)
	for name: String in presets:
		var includes: Array[String] = _filters(cfg.get_value(presets[name], "include_filter"))
		for file_name: String in scenarios:
			if not file_name.ends_with(".json"):
				continue
			var path: String = "scenarios/" + file_name
			var shipped: bool = includes.any(func(f: String) -> bool: return path.match(f))
			assert_bool(shipped).override_failure_message("%s leaves out %s" % [name, path]).is_true()


func test_no_preset_excludes_the_scenarios() -> void:
	# Excluding them builds a game whose menu reads "No missions found".
	var presets: Dictionary[String, String] = _presets()
	var cfg: ConfigFile = _cfg()
	for name: String in presets:
		var excludes: Array[String] = _filters(cfg.get_value(presets[name], "exclude_filter"))
		for file_name: String in DirAccess.get_files_at("res://scenarios"):
			var path: String = "scenarios/" + file_name
			var dropped: bool = excludes.any(func(f: String) -> bool: return path.match(f))
			assert_bool(dropped).override_failure_message("%s drops %s" % [name, path]).is_false()


func test_every_preset_leaves_out_tests_and_tools() -> void:
	var presets: Dictionary[String, String] = _presets()
	var cfg: ConfigFile = _cfg()
	for name: String in presets:
		var excludes: Array[String] = _filters(cfg.get_value(presets[name], "exclude_filter"))
		for pattern: String in MUST_EXCLUDE:
			assert_array(excludes).override_failure_message("%s ships %s" % [name, pattern]).contains([pattern])


func test_builds_go_under_the_ignored_build_folder() -> void:
	var presets: Dictionary[String, String] = _presets()
	var cfg: ConfigFile = _cfg()
	for name: String in presets:
		assert_str(cfg.get_value(presets[name], "export_path")).starts_with("build/")
	assert_str(FileAccess.get_file_as_string("res://.gitignore")).contains("/build/")


func test_the_web_build_runs_on_any_static_host() -> void:
	# Threads need cross-origin isolation headers that GitHub Pages can't send;
	# the single-threaded build runs from any static server.
	var section: String = _presets()["Web"] + ".options"
	var cfg: ConfigFile = _cfg()
	assert_bool(cfg.get_value(section, "variant/thread_support")).is_false()
	assert_bool(cfg.get_value(section, "variant/extensions_support")).is_false()
	assert_bool(cfg.get_value(section, "vram_texture_compression/for_desktop")).is_true()


func test_desktop_builds_are_one_file() -> void:
	var presets: Dictionary[String, String] = _presets()
	var cfg: ConfigFile = _cfg()
	for name: String in ["Windows", "Linux"]:
		assert_bool(cfg.get_value(presets[name] + ".options", "binary_format/embed_pck")).override_failure_message(name).is_true()
		assert_str(cfg.get_value(presets[name] + ".options", "binary_format/architecture")).is_equal("x86_64")
