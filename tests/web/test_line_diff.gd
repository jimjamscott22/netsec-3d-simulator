class_name TestLineDiff
extends GdUnitTestSuite
## LineDiff (task 3.9): the before/after diff of a patch region on the M3 debrief.


func test_identical_texts_are_all_unchanged() -> void:
	assert_array(LineDiff.lines("a\nb", "a\nb")).is_equal(["  a", "  b"])
	assert_bool(LineDiff.changed("a\nb", "a\nb\n")).is_false()


func test_a_replaced_line_is_removed_then_added() -> void:
	assert_array(LineDiff.lines("a\nb\nc", "a\nB\nc")).is_equal(["  a", "- b", "+ B", "  c"])
	assert_bool(LineDiff.changed("a\nb\nc", "a\nB\nc")).is_true()


func test_a_two_line_region_rewritten_into_two_new_lines() -> void:
	var before: String = "  $q = \"SELECT ...\" . $user;\n  $res = $db->query($q);"
	var after: String = "  $res = $db->prepare(\"SELECT ... ?\");\n  $res->execute([$user]);"
	assert_array(LineDiff.lines(before, after)).is_equal([
		"-   $q = \"SELECT ...\" . $user;",
		"-   $res = $db->query($q);",
		"+   $res = $db->prepare(\"SELECT ... ?\");",
		"+   $res->execute([$user]);",
	])


func test_added_and_removed_lines_keep_the_common_ones() -> void:
	assert_array(LineDiff.lines("a\nc", "a\nb\nc")).is_equal(["  a", "+ b", "  c"])
	assert_array(LineDiff.lines("a\nb\nc", "a\nc")).is_equal(["  a", "- b", "  c"])
	assert_array(LineDiff.lines("x\na", "a\ny")).is_equal(["- x", "  a", "+ y"])


func test_indentation_counts_as_a_change() -> void:
	assert_array(LineDiff.lines("  a", "a")).is_equal(["-   a", "+ a"])


func test_empty_texts() -> void:
	assert_array(LineDiff.lines("", "")).is_empty()
	assert_array(LineDiff.lines("", "a")).is_equal(["+ a"])
	assert_array(LineDiff.lines("a\n", "")).is_equal(["- a"])
