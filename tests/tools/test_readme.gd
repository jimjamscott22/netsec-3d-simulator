class_name TestReadme
extends GdUnitTestSuite
## Task R.5: the README shows the mission 1 GIF and credits the free assets.
## These pin the parts that go stale without anyone noticing: the GIF it embeds
## exists and stays small enough for a README, and every asset source in
## assets/CREDITS.md is credited there too.

const README: String = "res://README.md"
const CREDITS: String = "res://assets/CREDITS.md"
const GIF: String = "res://docs/media/m1_cabling_ping.gif"
const GIF_LIMIT_BYTES: int = 5 * 1024 * 1024


func _readme() -> String:
	var text: String = FileAccess.get_file_as_string(README)
	assert_str(text).is_not_empty()
	return text


func test_the_readme_embeds_the_mission_1_gif() -> void:
	assert_str(_readme()).contains("](docs/media/m1_cabling_ping.gif)")
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(GIF)
	assert_int(bytes.size()).override_failure_message("%s is missing; run tools/capture/make_readme_gif.sh" % GIF).is_greater(0)
	assert_str(bytes.slice(0, 6).get_string_from_ascii()).is_equal("GIF89a")
	assert_int(bytes.size()).is_less(GIF_LIMIT_BYTES)


func test_the_readme_credits_every_asset_source() -> void:
	var readme: String = _readme()
	var credits_start: int = readme.find("\n## Credits\n")
	assert_int(credits_start).is_greater_equal(0)
	var section: String = readme.substr(credits_start, readme.find("\n## License\n") - credits_start)
	var links := RegEx.create_from_string("\\]\\((https?://[^/)]+)")
	var hosts: Array[String] = []
	for found: RegExMatch in links.search_all(FileAccess.get_file_as_string(CREDITS)):
		if not hosts.has(found.get_string(1)):
			hosts.append(found.get_string(1))
	assert_array(hosts).is_not_empty()
	for host: String in hosts:
		assert_str(section).override_failure_message("README Credits lacks %s" % host).contains(host)
	assert_str(section).contains("CC0 1.0")
