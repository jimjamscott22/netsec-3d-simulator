class_name TestVersioning
extends GdUnitTestSuite
## Version tracking: CHANGELOG.md holds a section per release, the release
## workflow refuses a tag without one and uses it as the release notes, and
## tools/set_version.sh stamps the tag into project.godot so the main menu can
## show which build is running.

const CHANGELOG: String = "res://CHANGELOG.md"
const RELEASE: String = "res://.github/workflows/release.yml"
const NOTES: String = "res://tools/changelog_notes.sh"
const STAMP: String = "res://tools/set_version.sh"
const SCRATCH: String = "user://test_versioning"

const SAMPLE: String = """# Changelog

## [Unreleased]

- Something new.

## [1.0.0] - 2027-01-02

### Added

- Five missions.

## [1.0.0-rc.1] - 2026-12-13

- Three missions.

[Unreleased]: https://example.com
"""


func before_test() -> void:
	DirAccess.make_dir_recursive_absolute(SCRATCH)


func after() -> void:
	OS.execute("rm", ["-rf", ProjectSettings.globalize_path(SCRATCH)])


func _write(file_name: String, text: String) -> String:
	var path: String = ProjectSettings.globalize_path(SCRATCH.path_join(file_name))
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	return path


## Runs a tool with `env_name` pointing at `path`. Godot runs it through sh when it
## reads the output, and the user data folder's name has spaces, so the file goes
## over in the environment.
func _run(tool: String, args: Array[String], env_name: String, path: String) -> Dictionary:
	var output: Array = []
	OS.set_environment(env_name, path)
	var code: int = OS.execute(ProjectSettings.globalize_path(tool), args, output, true)
	OS.unset_environment(env_name)
	return {"code": code, "output": "".join(output)}


# --- tools/changelog_notes.sh ---


func test_notes_print_the_section_for_a_tag() -> void:
	var result: Dictionary = _run(NOTES, ["v1.0.0"], "CHANGELOG", _write("CHANGELOG.md", SAMPLE))
	assert_int(result["code"]).override_failure_message(result["output"]).is_equal(0)
	assert_str(result["output"]).is_equal("### Added\n\n- Five missions.\n")


func test_notes_tell_a_release_from_its_candidates() -> void:
	var result: Dictionary = _run(NOTES, ["v1.0.0-rc.1"], "CHANGELOG", _write("CHANGELOG.md", SAMPLE))
	assert_str(result["output"]).is_equal("- Three missions.\n")


func test_notes_refuse_a_tag_with_no_section() -> void:
	var result: Dictionary = _run(NOTES, ["v1.0.0-rc.2"], "CHANGELOG", _write("CHANGELOG.md", SAMPLE))
	assert_int(result["code"]).is_equal(1)
	assert_str(result["output"]).contains("no section for 1.0.0-rc.2")
	assert_str(result["output"]).contains("Rename \"## [Unreleased]\"")


func test_notes_reject_a_version_that_is_not_a_tag() -> void:
	var path: String = _write("CHANGELOG.md", SAMPLE)
	for bad: String in ["1.0.0", "v1.0", "Unreleased"]:
		assert_int(_run(NOTES, [bad], "CHANGELOG", path)["code"]).override_failure_message(bad).is_equal(2)


# --- tools/set_version.sh ---


func _project() -> String:
	return _write("project.godot", "config_version=5\n\n[application]\n\nconfig/name=\"NetSec 3D Simulator\"\nrun/main_scene=\"res://ui/main_menu.tscn\"\n")


func test_stamp_adds_the_version_under_the_name() -> void:
	var path: String = _project()
	var result: Dictionary = _run(STAMP, ["v1.0.0-rc.2"], "PROJECT_FILE", path)
	assert_int(result["code"]).override_failure_message(result["output"]).is_equal(0)
	assert_str(FileAccess.get_file_as_string(path)).contains(
		"config/name=\"NetSec 3D Simulator\"\nconfig/version=\"1.0.0-rc.2\"\nrun/main_scene="
	)


func test_stamp_replaces_a_version_already_there() -> void:
	var path: String = _project()
	_run(STAMP, ["v1.0.0-rc.2"], "PROJECT_FILE", path)
	_run(STAMP, ["v1.0.0"], "PROJECT_FILE", path)
	var text: String = FileAccess.get_file_as_string(path)
	assert_str(text).contains("config/version=\"1.0.0\"\n")
	assert_int(text.count("config/version=")).is_equal(1)


func test_stamp_rejects_a_version_that_is_not_a_tag() -> void:
	var path: String = _project()
	for bad: String in ["1.0.0", "v1.0", "release"]:
		assert_int(_run(STAMP, [bad], "PROJECT_FILE", path)["code"]).override_failure_message(bad).is_equal(2)
	assert_str(FileAccess.get_file_as_string(path)).not_contains("config/version")


func test_the_committed_project_is_a_development_build() -> void:
	# Only the release workflow's own checkout gets a version.
	assert_str(FileAccess.get_file_as_string("res://project.godot")).not_contains("config/version=")


# --- the real changelog and the workflow ---


func test_the_changelog_has_an_unreleased_section_on_top() -> void:
	var text: String = FileAccess.get_file_as_string(CHANGELOG)
	var first: int = text.find("\n## [")
	assert_int(first).is_greater(0)
	assert_str(text.substr(first + 1, 15)).is_equal("## [Unreleased]")


func test_every_release_tag_in_the_changelog_has_a_dated_heading_and_a_link() -> void:
	var text: String = FileAccess.get_file_as_string(CHANGELOG)
	var headings := RegEx.create_from_string("(?m)^## \\[(\\d+\\.\\d+\\.\\d+(-[0-9A-Za-z.-]+)?)\\] - \\d{4}-\\d{2}-\\d{2}$")
	var found: Array[RegExMatch] = headings.search_all(text)
	assert_int(found.size()).is_greater(0)
	for heading: RegExMatch in found:
		assert_str(text).contains("\n[%s]: https://" % heading.get_string(1))


func test_the_workflow_checks_the_changelog_before_building() -> void:
	var text: String = FileAccess.get_file_as_string(RELEASE)
	var check: int = text.find('tools/changelog_notes.sh "$version" > /dev/null')
	assert_int(check).is_greater(0)
	assert_int(check).is_less(text.find('GODOT="$HOME/godot/godot" tools/export_all.sh'))


func test_the_workflow_stamps_the_version_before_exporting() -> void:
	var text: String = FileAccess.get_file_as_string(RELEASE)
	var stamp: int = text.find('run: tools/set_version.sh "$RELEASE_VERSION"')
	assert_int(stamp).is_greater(0)
	assert_int(stamp).is_less(text.find('GODOT="$HOME/godot/godot" tools/export_all.sh'))


func test_the_release_notes_start_with_the_changelog_section() -> void:
	var text: String = FileAccess.get_file_as_string(RELEASE)
	var release: String = text.substr(text.find("\n  release:\n"))
	assert_str(release).contains("- uses: actions/checkout@v4")
	assert_str(release).contains('tools/changelog_notes.sh "$TAG" > release-notes.md')
	assert_str(release).contains("--notes-file release-notes.md --generate-notes")
