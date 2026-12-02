class_name TestPatchMatcher
extends GdUnitTestSuite
## PatchMatcher: normalization and anchored full-match (task 3.2).

## The `sqli_login` vuln from SPEC §7.5, copied verbatim from its JSON example.
const SPEC_VULN: String = "res://tests/web/fixtures/spec_sqli_login_vuln.json"
## Lines 4 and 5 of the SPEC's login.php: the region as the scenario starts it.
const SPEC_START_REGION: String = "  $q = \"SELECT * FROM users WHERE name = '\" . $user . \"'\";\n  $res = $db->query($q);"


func _spec_vuln() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(SPEC_VULN))


func _accept(vuln: Dictionary) -> Array[String]:
	var out: Array[String] = []
	out.assign(vuln["accept"])
	return out


# --- normalize ----------------------------------------------------------------


func test_whitespace_outside_strings_is_removed() -> void:
	assert_str(PatchMatcher.normalize("  $a = foo( $b ,\t$c );\r\n\n$d=1;")).is_equal("$a=foo($b,$c);$d=1;")
	# Even between words: `return $x` and `return$x` normalize the same.
	assert_str(PatchMatcher.normalize("return $x;")).is_equal("return$x;")


func test_string_contents_keep_their_whitespace() -> void:
	assert_str(PatchMatcher.normalize("echo \"a  b\\tc\" . ' x y ';")).is_equal("echo\"a  b\\tc\".' x y ';")


func test_comments_are_removed() -> void:
	assert_str(PatchMatcher.normalize("$a = 1; // one\n$b = 2; # two\n$c = /* three\n */ 3;")).is_equal("$a=1;$b=2;$c=3;")


func test_comment_markers_inside_strings_are_kept() -> void:
	assert_str(PatchMatcher.normalize("$u = \"http://x/#a\"; $v = '/* not */ // no';")).is_equal("$u=\"http://x/#a\";$v='/* not */ // no';")


func test_an_escaped_quote_does_not_end_a_string() -> void:
	assert_str(PatchMatcher.normalize("$a = \"say \\\"hi // there\\\" \"; // c")).is_equal("$a=\"say \\\"hi // there\\\" \";")
	assert_str(PatchMatcher.normalize("$b = 'it\\'s # ok'; # c")).is_equal("$b='it\\'s # ok';")


func test_one_quote_kind_inside_the_other_is_plain_text() -> void:
	assert_str(PatchMatcher.normalize("$q = \"name = '$user' \" ; # c")).is_equal("$q=\"name = '$user' \";")
	assert_str(PatchMatcher.normalize("$q = 'say \"hi\" ' ; # c")).is_equal("$q='say \"hi\" ';")


func test_unterminated_string_and_comment_run_to_the_end() -> void:
	assert_str(PatchMatcher.normalize("$a = 'open  // x")).is_equal("$a='open  // x")
	assert_str(PatchMatcher.normalize("$a = 1; /* open\n$b = 2;")).is_equal("$a=1;")
	assert_str(PatchMatcher.normalize("")).is_empty()


func test_a_line_comment_ends_at_the_newline() -> void:
	assert_str(PatchMatcher.normalize("// a\n$b;")).is_equal("$b;")
	assert_str(PatchMatcher.normalize("$a; // no newline")).is_equal("$a;")


# --- is_accepted --------------------------------------------------------------


func test_the_match_is_anchored_at_both_ends() -> void:
	# Whitespace goes even between words, so patterns are written without it.
	var accept: Array[String] = ["echohtmlspecialchars\\(\\$q\\);"]
	assert_bool(PatchMatcher.is_accepted("echo htmlspecialchars( $q ); // fixed", accept)).is_true()
	# Extra statements before or after fail.
	assert_bool(PatchMatcher.is_accepted("echo htmlspecialchars($q);\necho $q;", accept)).is_false()
	assert_bool(PatchMatcher.is_accepted("echo $q;\necho htmlspecialchars($q);", accept)).is_false()
	assert_bool(PatchMatcher.is_accepted("", accept)).is_false()


func test_any_one_pattern_is_enough() -> void:
	var accept: Array[String] = ["a;", "b;"]
	assert_bool(PatchMatcher.is_accepted("b ;", accept)).is_true()
	assert_bool(PatchMatcher.is_accepted("c;", accept)).is_false()
	assert_bool(PatchMatcher.is_accepted("a;", [] as Array[String])).is_false()


func test_a_top_level_alternation_is_anchored_as_a_whole() -> void:
	var accept: Array[String] = ["a;|b;"]
	assert_bool(PatchMatcher.is_accepted("a;", accept)).is_true()
	assert_bool(PatchMatcher.is_accepted("a;evil();", accept)).is_false()
	assert_bool(PatchMatcher.is_accepted("evil();b;", accept)).is_false()


func test_a_pattern_cannot_escape_the_anchors() -> void:
	# Bare, `a)|(b` is unbalanced; wrapped, it would compile with `b` unanchored.
	assert_object(PatchMatcher.compile("a)|(b")).is_null()
	assert_bool(PatchMatcher.is_accepted("xxb", ["a)|(b"] as Array[String])).is_false()


func test_a_pattern_that_does_not_compile_never_matches() -> void:
	assert_object(PatchMatcher.compile("(oops")).is_null()
	assert_bool(PatchMatcher.is_accepted("(oops", ["(oops"] as Array[String])).is_false()
	assert_bool(PatchMatcher.is_accepted("a;", ["(oops", "a;"] as Array[String])).is_true()


# --- the SPEC §7.5 example -----------------------------------------------------


func test_every_spec_accept_fixture_is_accepted() -> void:
	var vuln: Dictionary = _spec_vuln()
	assert_int((vuln["accept_fixtures"] as Array).size()).is_equal(2)
	for fixture: String in vuln["accept_fixtures"]:
		assert_bool(PatchMatcher.is_accepted(fixture, _accept(vuln))) \
			.override_failure_message("should accept: %s" % fixture).is_true()


func test_every_spec_reject_fixture_is_rejected() -> void:
	var vuln: Dictionary = _spec_vuln()
	assert_int((vuln["reject_fixtures"] as Array).size()).is_equal(3)
	for fixture: String in vuln["reject_fixtures"]:
		assert_bool(PatchMatcher.is_accepted(fixture, _accept(vuln))) \
			.override_failure_message("should reject: %s" % fixture).is_false()


func test_the_spec_starting_region_is_not_accepted() -> void:
	assert_bool(PatchMatcher.is_accepted(SPEC_START_REGION, _accept(_spec_vuln()))).is_false()


func test_spec_fix_variants() -> void:
	var accept: Array[String] = _accept(_spec_vuln())
	# Quotes must pair up, and only the two execute() forms count.
	assert_bool(PatchMatcher.is_accepted("$res = $db->prepare(\"SELECT * FROM users WHERE name = ?');\n$res->execute([$user]);", accept)).is_false()
	assert_bool(PatchMatcher.is_accepted("$res = $db->prepare('SELECT * FROM users WHERE name = ?');\n$res->execute($user);", accept)).is_false()
	# Whitespace inside the SQL string is significant.
	assert_bool(PatchMatcher.is_accepted("$res = $db->prepare('SELECT * FROM users WHERE name=?');\n$res->execute([$user]);", accept)).is_false()
	# A `#` comment and a block comment are both fine.
	assert_bool(PatchMatcher.is_accepted("# fixed\n$res = $db->prepare(/* safe */'SELECT * FROM users WHERE name = ?');\n$res->execute( [ $user ] );", accept)).is_true()
