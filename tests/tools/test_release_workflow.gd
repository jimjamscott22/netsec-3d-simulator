class_name TestReleaseWorkflow
extends GdUnitTestSuite
## Task R.3: a version tag builds the three exports and attaches them to a
## GitHub release. The workflow only runs on GitHub, so this pins the parts that
## break silently: what triggers it, that the tests gate it, that only a tag
## makes a release, that the pinned Godot matches the engine the tests run on,
## and what tools/package_release.sh writes. Task R.4 adds the GitHub Pages
## deploy of the web demo: only a stable tag or a manual run that asks for it
## deploys, and only the web build that passed the smoke test.

const RELEASE: String = "res://.github/workflows/release.yml"
const CI: String = "res://.github/workflows/ci.yml"
const SETUP: String = "res://.github/actions/setup-godot/action.yml"
const PACKAGE: String = "res://tools/package_release.sh"
const SCRATCH: String = "user://test_release_workflow"


func _text(path: String) -> String:
	var text: String = FileAccess.get_file_as_string(path)
	assert_str(text).override_failure_message("%s is missing or empty" % path).is_not_empty()
	return text


## The lines of one top-level job (from "  <name>:" to the next job).
func _job(text: String, job_name: String) -> String:
	var start: int = text.find("\n  %s:\n" % job_name)
	assert_int(start).override_failure_message("no job %s" % job_name).is_greater_equal(0)
	var rest: String = text.substr(start + 1)
	var regex := RegEx.create_from_string("\\n  [a-z_-]+:\\n")
	var next: RegExMatch = regex.search(rest, 1)
	return rest if next == null else rest.substr(0, next.get_start())


func test_a_version_tag_starts_a_release() -> void:
	var text: String = _text(RELEASE)
	assert_str(text).contains('tags: ["v[0-9]+.[0-9]+.[0-9]+*"]')
	assert_str(text).contains("workflow_dispatch:")


func test_a_pull_request_that_changes_the_build_runs_it() -> void:
	var text: String = _text(RELEASE)
	var on: String = text.substr(text.find("\non:\n"), text.find("\npermissions:") - text.find("\non:\n"))
	assert_str(on).contains("pull_request:")
	for path: String in ["release.yml", "setup-godot/**", "export_presets.cfg", "tools/export_all.sh",
			"tools/package_release.sh", "tools/web_smoke.js"]:
		assert_str(on).contains(path)


func test_the_tests_gate_the_build_and_the_build_gates_the_release() -> void:
	var text: String = _text(RELEASE)
	assert_str(_job(text, "test")).contains("uses: ./.github/workflows/ci.yml")
	assert_str(_job(text, "build")).contains("needs: test")
	assert_str(_job(text, "release")).contains("needs: build")


func test_ci_can_be_called_and_does_not_also_run_on_tags() -> void:
	var text: String = _text(CI)
	assert_str(text).contains("workflow_call:")
	# A bare "push:" also fires on tags, which would run the tests twice.
	assert_str(text).contains('push:\n    branches: ["**"]')


func test_only_a_tag_push_makes_a_release() -> void:
	var release: String = _job(_text(RELEASE), "release")
	assert_str(release).contains("if: github.event_name == 'push' && github.ref_type == 'tag'")
	assert_str(release).contains("contents: write")
	assert_str(release).contains("gh release create")
	# Write access is granted to the release job alone.
	assert_str(_text(RELEASE)).contains("permissions:\n  contents: read")


func test_the_build_exports_smoke_tests_and_packages() -> void:
	var build: String = _job(_text(RELEASE), "build")
	assert_str(build).contains("export-templates: \"true\"")
	assert_str(build).contains("tools/export_all.sh")
	assert_str(build).contains("node tools/web_smoke.js")
	assert_str(build).contains("RELEASE_VERSION: ${{ steps.version.outputs.version }}")
	assert_str(build).contains('run: tools/package_release.sh "$RELEASE_VERSION"')
	assert_int(build.find("web_smoke.js")).is_less(build.find("tools/package_release.sh \""))


# --- R.4: the web demo on GitHub Pages ---

func test_only_a_stable_tag_or_a_manual_request_deploys_the_demo() -> void:
	var text: String = _text(RELEASE)
	assert_str(text).contains("deploy-pages:\n        description: Deploy the web demo to GitHub Pages\n        type: boolean\n        default: false")
	var build: String = _job(text, "build")
	assert_str(build).contains("pages: ${{ steps.version.outputs.pages }}")
	assert_str(build).contains("DEPLOY_PAGES: ${{ inputs.deploy-pages }}")
	# A pre-release tag matches the first pattern and stays off the demo.
	var prerelease: int = build.find("push:tag:*-*) ;;")
	var stable: int = build.find("push:tag:*) pages=true ;;")
	assert_int(prerelease).is_greater_equal(0)
	assert_int(stable).is_greater(prerelease)
	assert_str(build).contains('workflow_dispatch:*) if [ "$DEPLOY_PAGES" = "true" ]; then pages=true; fi ;;')


func test_the_demo_is_the_web_build_that_passed_the_smoke_test() -> void:
	var build: String = _job(_text(RELEASE), "build")
	var upload: int = build.find("uses: actions/upload-pages-artifact@v4")
	assert_int(upload).is_greater(build.find("node tools/web_smoke.js"))
	var step: String = build.substr(build.rfind("- name:", upload))
	assert_str(step).contains("if: steps.version.outputs.pages == 'true'")
	assert_str(step).contains("path: build/web\n")


func test_the_pages_job_deploys_with_only_the_rights_it_needs() -> void:
	var pages: String = _job(_text(RELEASE), "pages")
	assert_str(pages).contains("needs: build")
	assert_str(pages).contains("if: needs.build.outputs.pages == 'true'")
	assert_str(pages).contains("permissions:\n      pages: write\n      id-token: write\n    environment:")
	assert_str(pages).contains("name: github-pages")
	assert_str(pages).contains("uses: actions/deploy-pages@v4")
	# Two deploys never race: the second waits rather than cancelling the first.
	assert_str(pages).contains("group: pages\n      cancel-in-progress: false")


func test_the_pinned_godot_is_the_engine_the_tests_run_on() -> void:
	var info: Dictionary = Engine.get_version_info()
	var version: String = "%d.%d.%d" % [info["major"], info["minor"], info["patch"]]
	var text: String = _text(SETUP)
	assert_str(text).contains('GODOT_VERSION: "%s"' % version)
	# Both downloads are checked against a full SHA-512.
	var sums := RegEx.create_from_string("(GODOT_ZIP|TEMPLATES_TPZ)_SHA512: \"[0-9a-f]{128}\"")
	assert_int(sums.search_all(text).size()).is_equal(2)


func test_setup_installs_every_template_the_presets_need() -> void:
	var text: String = _text(SETUP)
	for template: String in ["linux_release.x86_64", "windows_release_x86_64.exe", "web_nothreads_release.zip", "version.txt"]:
		assert_str(text).contains("templates/" + template)


# --- tools/package_release.sh ---

func _package(args: Array[String], with_build: bool, existing_dist: bool = false) -> Dictionary:
	var root: String = ProjectSettings.globalize_path(SCRATCH)
	OS.execute("rm", ["-rf", root])
	DirAccess.make_dir_recursive_absolute(root)
	if with_build:
		for file: String in ["windows/NetSecSim.exe", "linux/NetSecSim.x86_64", "web/index.html", "web/index.pck"]:
			var path: String = root.path_join("build").path_join(file)
			DirAccess.make_dir_recursive_absolute(path.get_base_dir())
			var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
			f.store_string("fake " + file)
			f.close()
	if existing_dist:
		var dist: String = root.path_join("dist")
		DirAccess.make_dir_recursive_absolute(dist)
		var sentinel: FileAccess = FileAccess.open(dist.path_join("keep.txt"), FileAccess.WRITE)
		sentinel.store_string("keep this file")
		sentinel.close()
	var output: Array = []
	# Godot runs a command through sh when it reads the output, and the user data
	# folder's name has spaces, so hand the folders over in the environment.
	OS.set_environment("BUILD_DIR", root.path_join("build"))
	OS.set_environment("DIST_DIR", root.path_join("dist"))
	var code: int = OS.execute(ProjectSettings.globalize_path(PACKAGE), args, output, true)
	OS.unset_environment("BUILD_DIR")
	OS.unset_environment("DIST_DIR")
	return {"code": code, "output": "".join(output), "dist": root.path_join("dist")}


func after() -> void:
	OS.execute("rm", ["-rf", ProjectSettings.globalize_path(SCRATCH)])


func test_package_writes_three_archives_and_their_checksums() -> void:
	var result: Dictionary = _package(["v1.2.3"], true)
	assert_int(result["code"]).override_failure_message(result["output"]).is_equal(0)
	var dist: String = result["dist"]
	var names: Array[String] = ["NetSecSim-v1.2.3-windows.zip", "NetSecSim-v1.2.3-linux.tar.gz", "NetSecSim-v1.2.3-web.zip"]
	for file_name: String in names:
		assert_bool(FileAccess.file_exists(dist.path_join(file_name))).override_failure_message(file_name).is_true()
	var sums: String = FileAccess.get_file_as_string(dist.path_join("SHA256SUMS.txt"))
	for file_name: String in names:
		assert_str(sums).contains("  " + file_name)
	for file_name: String in names:
		var sha: String = FileAccess.get_sha256(dist.path_join(file_name))
		assert_str(sums).contains("%s  %s" % [sha, file_name])


func test_package_keeps_the_linux_build_executable() -> void:
	var result: Dictionary = _package(["v1.2.3"], true)
	var listing: Array = []
	OS.execute("tar", ["-tvzf", String(result["dist"]).path_join("NetSecSim-v1.2.3-linux.tar.gz")], listing)
	assert_str("".join(listing)).starts_with("-rwx")


func test_package_accepts_a_prerelease_tag() -> void:
	var result: Dictionary = _package(["v1.0.0-rc.1"], true)
	assert_int(result["code"]).override_failure_message(result["output"]).is_equal(0)
	assert_bool(FileAccess.file_exists(String(result["dist"]).path_join("NetSecSim-v1.0.0-rc.1-web.zip"))).is_true()


func test_package_rejects_a_version_that_is_not_a_tag() -> void:
	for bad: String in ["", "1.0.0", "v1.0", "release"]:
		var args: Array[String] = []
		if not bad.is_empty():
			args.append(bad)
		assert_int(_package(args, true)["code"]).override_failure_message("accepted '%s'" % bad).is_equal(2)


func test_package_fails_without_the_exports() -> void:
	var result: Dictionary = _package(["v1.2.3"], false)
	assert_int(result["code"]).is_equal(1)
	assert_str(result["output"]).contains("run tools/export_all.sh first")


func test_package_preserves_an_existing_output_directory() -> void:
	var result: Dictionary = _package(["v1.2.3"], true, true)
	assert_int(result["code"]).is_equal(1)
	assert_str(result["output"]).contains("Choose a new path with DIST_DIR")
	var dist: String = result["dist"]
	assert_str(FileAccess.get_file_as_string(dist.path_join("keep.txt"))).is_equal("keep this file")
	assert_array(Array(DirAccess.get_files_at(dist))).is_equal(["keep.txt"])
