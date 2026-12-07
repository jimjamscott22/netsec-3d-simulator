class_name TestHttpUrl
extends GdUnitTestSuite
## HttpUrl: curl-style URL parsing and percent-decoding (task 3.4).


func test_a_full_url() -> void:
	var u: HttpUrl = HttpUrl.parse("http://10.0.10.5:8080/login.php?user=bob&x=1#top")
	assert_bool(u.ok()).is_true()
	assert_str(u.host).is_equal("10.0.10.5")
	assert_int(u.port).is_equal(8080)
	assert_str(u.route).is_equal("/login.php")
	assert_dict(u.query).is_equal({"user": "bob", "x": "1"})


func test_scheme_port_route_and_query_are_optional() -> void:
	var u: HttpUrl = HttpUrl.parse("  10.0.10.5  ")
	assert_bool(u.ok()).is_true()
	assert_int(u.port).is_equal(80)
	assert_str(u.route).is_equal("/")
	assert_dict(u.query).is_empty()
	assert_bool(HttpUrl.parse("HTTP://10.0.10.5/").ok()).is_true()


func test_raw_and_percent_encoded_payloads_decode_the_same() -> void:
	var raw: HttpUrl = HttpUrl.parse("http://10.0.10.5/login.php?user=' OR '1'='1")
	var encoded: HttpUrl = HttpUrl.parse("http://10.0.10.5/login.php?user=%27%20OR%20%271%27%3D%271")
	var plus: HttpUrl = HttpUrl.parse("http://10.0.10.5/login.php?user=%27+OR+%271%27%3d%271")
	assert_str(raw.query["user"]).is_equal("' OR '1'='1")
	assert_str(encoded.query["user"]).is_equal("' OR '1'='1")
	assert_str(plus.query["user"]).is_equal("' OR '1'='1")


func test_a_value_splits_at_its_first_equals_sign_only() -> void:
	assert_str(HttpUrl.parse("10.0.10.5/?a=b=c").query["a"]).is_equal("b=c")
	assert_str(HttpUrl.parse("10.0.10.5/?flag").query["flag"]).is_equal("")


func test_a_repeated_key_keeps_its_last_value() -> void:
	assert_str(HttpUrl.parse("10.0.10.5/?q=1&q=2").query["q"]).is_equal("2")


func test_decode() -> void:
	assert_str(HttpUrl.decode("%3Cscript%3E", false)).is_equal("<script>")
	assert_str(HttpUrl.decode("a+b", false)).is_equal("a+b")
	assert_str(HttpUrl.decode("a+b", true)).is_equal("a b")
	# A stray % is kept as written.
	assert_str(HttpUrl.decode("100%", true)).is_equal("100%")
	assert_str(HttpUrl.decode("%zz", true)).is_equal("%zz")
	# Multi-byte UTF-8.
	assert_str(HttpUrl.decode("caf%C3%A9", true)).is_equal("café")


func test_the_route_is_decoded_but_keeps_plus_signs() -> void:
	assert_str(HttpUrl.parse("10.0.10.5/a%20b+c.php").route).is_equal("/a b+c.php")


func test_a_url_in_the_query_or_path_is_not_a_scheme() -> void:
	var u: HttpUrl = HttpUrl.parse("10.0.10.5/search.php?q=http://example.test")
	assert_bool(u.ok()).is_true()
	assert_str(u.host).is_equal("10.0.10.5")
	assert_str(u.route).is_equal("/search.php")
	assert_str(u.query["q"]).is_equal("http://example.test")
	var nested: HttpUrl = HttpUrl.parse("http://10.0.10.5/go.php?to=ftp://x")
	assert_bool(nested.ok()).is_true()
	assert_str(nested.query["to"]).is_equal("ftp://x")
	var in_path: HttpUrl = HttpUrl.parse("10.0.10.5/a://b")
	assert_bool(in_path.ok()).is_true()
	assert_str(in_path.route).is_equal("/a://b")


func test_errors() -> void:
	var https: HttpUrl = HttpUrl.parse("https://10.0.10.5/")
	assert_int(https.problem).is_equal(HttpUrl.Problem.PROTOCOL)
	assert_str(https.scheme).is_equal("https")
	assert_int(HttpUrl.parse("").problem).is_equal(HttpUrl.Problem.NO_HOST)
	assert_int(HttpUrl.parse("http:///login.php").problem).is_equal(HttpUrl.Problem.NO_HOST)
	assert_int(HttpUrl.parse("10.0.10.5:0/").problem).is_equal(HttpUrl.Problem.BAD_PORT)
	assert_int(HttpUrl.parse("10.0.10.5:70000/").problem).is_equal(HttpUrl.Problem.BAD_PORT)
	assert_int(HttpUrl.parse("10.0.10.5:http/").problem).is_equal(HttpUrl.Problem.BAD_PORT)
	var named: HttpUrl = HttpUrl.parse("http://web1/login.php")
	assert_int(named.problem).is_equal(HttpUrl.Problem.UNRESOLVED)
	assert_str(named.host).is_equal("web1")
	assert_int(HttpUrl.parse("10.0.10.256/").problem).is_equal(HttpUrl.Problem.UNRESOLVED)
