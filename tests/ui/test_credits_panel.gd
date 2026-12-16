class_name TestCreditsPanel
extends GdUnitTestSuite
## The credits screen (task R.6). Its asset list lives in code because
## assets/CREDITS.md doesn't ship in an export, so these check the two agree,
## and that the Godot license is shown as an exported game must show it.

const CREDITS: String = "res://assets/CREDITS.md"


func _panel() -> CreditsPanel:
	var panel: CreditsPanel = auto_free(CreditsPanel.new()) as CreditsPanel
	add_child(panel)
	return panel


func test_links_every_source_in_the_asset_credits_file() -> void:
	var links: Array[String] = _panel().links()
	var regex := RegEx.create_from_string("\\]\\((https?://[^)]+)\\)")
	var sources: Array[RegExMatch] = regex.search_all(FileAccess.get_file_as_string(CREDITS))
	assert_int(sources.size()).is_greater(0)
	for source: RegExMatch in sources:
		assert_array(links).override_failure_message("credits screen lacks %s" % source.get_string(1)) \
			.contains([source.get_string(1)])


func test_every_asset_names_its_source_and_license() -> void:
	var text: String = _panel().plain_text()
	for asset: Dictionary in CreditsPanel.ASSETS:
		for key: String in ["what", "source", "url", "license"]:
			assert_str(str(asset.get(key, ""))).override_failure_message("asset missing %s" % key).is_not_empty()
		assert_str(text).contains("%s · %s" % [asset["source"], asset["license"]])
	assert_str(text).contains("CC0 1.0 (public domain)")


func test_shows_the_godot_license_and_its_third_party_components() -> void:
	var panel: CreditsPanel = _panel()
	var text: String = panel.plain_text()
	# The first line of Godot's MIT notice, shown as text, not swallowed as BBCode.
	var first_line: String = Engine.get_license_text().strip_edges().split("\n")[0]
	assert_str(text).contains(first_line)
	assert_str(text).contains("Permission is hereby granted")
	assert_array(panel.links()).contains([CreditsPanel.GODOT_URL])
	assert_str(text).contains("FreeType")


func test_says_the_game_is_not_affiliated_with_cisco() -> void:
	assert_str(_panel().plain_text()).contains("isn't affiliated with or endorsed by Cisco")
