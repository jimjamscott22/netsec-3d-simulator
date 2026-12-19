class_name TestMissionCard
extends GdUnitTestSuite

const CARD_SCENE: PackedScene = preload("res://ui/mission_card.tscn")
const MAIN_SCENE: PackedScene = preload("res://game/main.tscn")
const MISSION: String = "m1_vlan_ping"
const S1_FIX: Array[String] = [
	"enable", "configure terminal", "vlan 20", "name SALES", "exit",
	"interface fa0/2", "switchport mode access", "switchport access vlan 20", "exit",
	"interface gi0/1", "switchport mode trunk", "end",
]
const R1_FIX: Array[String] = [
	"enable", "configure terminal", "interface gi0/0", "no shutdown", "exit",
	"interface gi0/0.10", "encapsulation dot1Q 10", "ip address 192.168.10.1 255.255.255.0", "exit",
	"interface gi0/0.20", "encapsulation dot1Q 20", "ip address 192.168.20.1 255.255.255.0", "end",
]


func before_test() -> void:
	assert_bool(Sim.load_scenario_id(MISSION).ok).is_true()


func after_test() -> void:
	Sim.load_scenario_id(MISSION)


func _card() -> MissionCard:
	var card: MissionCard = auto_free(CARD_SCENE.instantiate()) as MissionCard
	add_child(card)
	return card


func _run(device_id: String, commands: Array[String]) -> void:
	var session: CliSession = Sim.open_session(device_id)
	for line in commands:
		assert_bool(session.submit(line).ok).override_failure_message(line).is_true()


## Everything but R1's commands, which the caller types.
func _solve_all_but_r1() -> void:
	assert_bool(Sim.connect_link("S1:Fa0/2", "PC-B:Eth0").ok).is_true()
	_run("S1", S1_FIX)


func _key(code: Key) -> InputEventKey:
	var k := InputEventKey.new()
	k.pressed = true
	k.keycode = code
	return k


# --- briefing -----------------------------------------------------------------------


func test_starts_hidden() -> void:
	var card: MissionCard = _card()
	assert_bool(card.visible).is_false()
	assert_bool(card.is_open()).is_false()
	assert_int(card.kind()).is_equal(MissionCard.Kind.NONE)


func test_briefing_shows_the_ticket() -> void:
	var card: MissionCard = _card()
	assert_bool(card.show_briefing()).is_true()
	assert_bool(card.visible).is_true()
	assert_int(card.kind()).is_equal(MissionCard.Kind.BRIEFING)
	assert_str(card.label_text()).is_equal("NEW TICKET")
	assert_str(card.heading_text()).is_equal("Day One: Get Them Talking")
	assert_str(card.body_text()).is_equal(Sim.scenario_view().briefing())
	assert_str(card.results_text()).is_empty()
	assert_str(card.button_text()).is_equal("Start")


# --- debrief ------------------------------------------------------------------------


func test_no_debrief_during_play() -> void:
	var card: MissionCard = _card()
	assert_bool(card.show_debrief()).is_false()
	assert_bool(card.visible).is_false()
	_solve_all_but_r1()
	assert_bool(card.show_debrief()).is_false()


func test_debrief_after_the_mission_is_completed() -> void:
	var card: MissionCard = _card()
	_solve_all_but_r1()
	_run("R1", R1_FIX)
	assert_bool(card.show_debrief()).is_true()
	assert_int(card.kind()).is_equal(MissionCard.Kind.DEBRIEF)
	assert_str(card.label_text()).is_equal("TICKET RESOLVED")
	assert_str(card.heading_text()).is_equal("Day One: Get Them Talking")
	assert_str(card.results_text()).is_equal("\n".join([
		"[x] PC-A can ping PC-B through the router",
		"[x] S1 Gi0/1 is a trunk",
		"[x] Gi0/0.10 is VLAN 10's gateway (192.168.10.1/24)",
		"[x] Gi0/0.20 is VLAN 20's gateway (192.168.20.1/24)",
		"[x] Gi0/0 itself has no IP address",
	]))
	assert_str(card.body_text()).is_equal(Sim.debrief_view().text())
	assert_str(card.body_text()).contains("switchport mode trunk")
	assert_str(card.button_text()).is_equal("Continue")


# --- closing ------------------------------------------------------------------------


func test_enter_escape_and_the_button_close_it() -> void:
	var card: MissionCard = _card()
	var closed: Array[MissionCard.Kind] = []
	card.closed.connect(func(k: MissionCard.Kind) -> void: closed.append(k))

	for close_with: Callable in [
		func() -> void: card._input(_key(KEY_ENTER)),
		func() -> void: card._input(_key(KEY_ESCAPE)),
		func() -> void: (card.find_children("*", "Button", true, false)[0] as Button).pressed.emit(),
	]:
		card.show_briefing()
		close_with.call()
		assert_bool(card.visible).is_false()
		assert_bool(card.is_open()).is_false()
	assert_array(closed).is_equal([
		MissionCard.Kind.BRIEFING, MissionCard.Kind.BRIEFING, MissionCard.Kind.BRIEFING,
	])


func test_closing_that_removes_the_card_from_the_tree_raises_no_error() -> void:
	# Closing the debrief switches scenes, so the card leaves the tree inside the
	# `closed` signal. The key handler must not touch the viewport afterwards
	# (playtest finding 2).
	var card: MissionCard = _card()
	card.closed.connect(func(_k: MissionCard.Kind) -> void: remove_child(card))
	card.show_briefing()
	await assert_error(func() -> void: card._input(_key(KEY_ENTER))).is_success()
	assert_bool(card.is_inside_tree()).is_false()


func test_other_keys_leave_it_open() -> void:
	var card: MissionCard = _card()
	card.show_briefing()
	card._input(_key(KEY_H))
	card._input(_key(KEY_TAB))
	assert_bool(card.is_open()).is_true()


func test_close_when_closed_does_nothing() -> void:
	var card: MissionCard = _card()
	var closed: Array[MissionCard.Kind] = []
	card.closed.connect(func(k: MissionCard.Kind) -> void: closed.append(k))
	card.close()
	assert_array(closed).is_empty()


# --- in the main scene --------------------------------------------------------------


func _main() -> Node:
	var main: Node = auto_free(MAIN_SCENE.instantiate())
	add_child(main)
	return main


func test_main_opens_with_the_briefing_and_reloads_show_it_again() -> void:
	var main: Node = _main()
	var card: MissionCard = main.get_node("MissionCard") as MissionCard
	assert_int(card.kind()).is_equal(MissionCard.Kind.BRIEFING)
	card.close()
	assert_bool(Sim.load_scenario_id(MISSION).ok).is_true()
	assert_int(card.kind()).is_equal(MissionCard.Kind.BRIEFING)


func test_debrief_waits_for_the_terminal_to_close() -> void:
	var main: Node = _main()
	var card: MissionCard = main.get_node("MissionCard") as MissionCard
	var term: Terminal = main.get_node("Terminal") as Terminal
	term.reveal_enabled = false
	card.close()
	_solve_all_but_r1()

	assert_bool(term.open("R1")).is_true()
	for line in R1_FIX:
		term.submit_line(line)
	assert_object(Sim.debrief_view()).is_not_null()
	assert_bool(card.is_open()).is_false()

	term.close()
	assert_int(card.kind()).is_equal(MissionCard.Kind.DEBRIEF)


func test_debrief_shows_at_once_when_no_terminal_is_open() -> void:
	var main: Node = _main()
	var card: MissionCard = main.get_node("MissionCard") as MissionCard
	card.close()
	_run("R1", R1_FIX)
	_run("S1", S1_FIX)
	assert_bool(card.is_open()).is_false()
	# Plugging in PC-B is the last fix.
	assert_bool(Sim.connect_link("S1:Fa0/2", "PC-B:Eth0").ok).is_true()
	assert_int(card.kind()).is_equal(MissionCard.Kind.DEBRIEF)


func test_continue_on_the_debrief_asks_for_the_menu_but_start_does_not() -> void:
	var main: Node = _main()
	var card: MissionCard = main.get_node("MissionCard") as MissionCard
	var asked: Array[int] = [0]
	main.menu_requested.connect(func() -> void: asked[0] += 1)
	card.close()
	assert_int(asked[0]).is_equal(0)

	_run("R1", R1_FIX)
	_run("S1", S1_FIX)
	assert_bool(Sim.connect_link("S1:Fa0/2", "PC-B:Eth0").ok).is_true()
	assert_int(card.kind()).is_equal(MissionCard.Kind.DEBRIEF)
	card.close()
	assert_int(asked[0]).is_equal(1)


# --- the M3 patch debrief (task 3.9) ---------------------------------------------------

const M3: String = "m3_web_patch"
const SQLI_FIX: String = "  $res = $db->prepare(\"SELECT * FROM users WHERE name = ?\");\n  $res->execute([$user]);"
const XSS_FIX: String = "  echo \"<p>Results for \" . htmlspecialchars($q) . \"</p>\";"


func _solve_m3() -> void:
	assert_bool(Sim.load_scenario_id(M3).ok).is_true()
	var pc: CliSession = Sim.open_session("PC-1")
	var sqli: String = "curl \"http://10.0.10.5/login.php?user=' OR '1'='1\""
	var xss: String = "curl \"http://10.0.10.5/search.php?q=<script>alert(1)</script>\""
	pc.submit(sqli)
	Sim.write_patch("WEB1", "sqli_login", SQLI_FIX)
	pc.submit(sqli)
	pc.submit(xss)
	Sim.write_patch("WEB1", "xss_search", XSS_FIX)
	pc.submit(xss)
	assert_object(Sim.debrief_view()).is_not_null()


func test_m3_debrief_shows_each_fix_as_a_diff() -> void:
	_solve_m3()
	var card: MissionCard = _card()
	assert_bool(card.show_debrief()).is_true()
	var text: String = card.report_block_text()
	assert_str(text).contains("SQL injection in /var/www/login.php on WEB1: fixed")
	assert_str(text).contains("Cross-site scripting (XSS) in /var/www/search.php on WEB1: fixed")
	assert_str(text).contains("  -   $res = $db->query($q);")
	assert_str(text).contains("  +   $res->execute([$user]);")
	assert_str(text).contains("  +   echo \"<p>Results for \" . htmlspecialchars($q) . \"</p>\";")
	assert_str(text).contains("prepared statement")


func test_m3_debrief_links_to_owasp() -> void:
	_solve_m3()
	var card: MissionCard = _card()
	card.show_debrief()
	var urls: Array = card.link_items().map(func(l: Dictionary) -> String: return l["url"])
	assert_array(urls).has_size(4)
	assert_array(urls).contains(["https://owasp.org/www-community/attacks/SQL_Injection",
		"https://owasp.org/www-community/attacks/xss/"])


func test_a_debrief_without_vulns_has_no_links_or_patch_block() -> void:
	_solve_m3()
	var card: MissionCard = _card()
	card.show_debrief()
	# Back to M1: its debrief must not keep M3's links.
	Sim.load_scenario_id(MISSION)
	card.close()
	assert_bool(card.show_briefing()).is_true()
	assert_array(card.link_items()).is_empty()
	assert_str(card.report_block_text()).is_empty()


func test_patch_text_golden() -> void:
	var patches: Array[Dictionary] = [
		{"device": "WEB1", "vuln": "sqli_login", "kind": "sqli", "file": "/a.php", "explain": "Why.",
			"learn_more": [], "before": "x", "after": "y", "fixed": true, "diff": ["- x", "+ y"]},
		{"device": "WEB1", "vuln": "other", "kind": "csrf", "file": "/b.php", "explain": "",
			"learn_more": [], "before": "z", "after": "z", "fixed": false, "diff": ["  z"]},
	]
	assert_str(MissionCard.patch_text(patches)).is_equal(
		"SQL injection in /a.php on WEB1: fixed\nWhy.\nYour change:\n  - x\n  + y\n\n"
		+ "csrf in /b.php on WEB1: not fixed\nYour change:\n  (you did not change this code)\n    z")
	assert_str(MissionCard.patch_text([])).is_empty()


func test_patch_links_drop_repeats() -> void:
	var link: Dictionary = {"label": "A", "url": "https://a.org/"}
	var patches: Array[Dictionary] = [
		{"learn_more": [link, {"label": "B", "url": "https://b.org/"}]},
		{"learn_more": [link]},
	]
	assert_array(MissionCard.patch_links(patches)).is_equal([link, {"label": "B", "url": "https://b.org/"}])


# --- keyboard access to the links (Codex review on task 3.9) ------------------------


func test_a_card_with_links_lets_focus_keys_through() -> void:
	for code: Key in MissionCard.FOCUS_KEYS:
		assert_bool(MissionCard.blocks_key(MissionCard.Kind.DEBRIEF, code, true)).is_false()
	for code: Key in [KEY_W, KEY_ENTER, KEY_ESCAPE, KEY_SPACE, KEY_E]:
		assert_bool(MissionCard.blocks_key(MissionCard.Kind.DEBRIEF, code, true)).is_true()


func test_every_link_can_take_keyboard_focus() -> void:
	_solve_m3()
	var card: MissionCard = _card()
	card.show_debrief()
	assert_bool(card.has_links()).is_true()
	var links: Array[Node] = card.find_children("*", "LinkButton", true, false)
	assert_int(links.size()).is_equal(4)
	for link: Node in links:
		assert_int((link as LinkButton).focus_mode).is_equal(Control.FOCUS_ALL)


func test_enter_on_a_focused_link_leaves_the_card_open() -> void:
	_solve_m3()
	var card: MissionCard = _card()
	card.show_debrief()
	var link: LinkButton = card.find_children("*", "LinkButton", true, false)[0] as LinkButton
	link.grab_focus()
	assert_object(card.focused_link()).is_same(link)
	# Left for the GUI, which opens the link; the card does not close.
	card._input(_key(KEY_ENTER))
	card._input(_key(KEY_SPACE))
	assert_bool(card.is_open()).is_true()
	# Esc still closes it.
	card._input(_key(KEY_ESCAPE))
	assert_bool(card.is_open()).is_false()


func test_enter_on_continue_still_closes_a_card_with_links() -> void:
	_solve_m3()
	var card: MissionCard = _card()
	card.show_debrief()
	assert_object(card.focused_link()).is_null()
	card._input(_key(KEY_ENTER))
	assert_bool(card.is_open()).is_false()


func test_tab_through_the_viewport_reaches_a_link() -> void:
	_solve_m3()
	var card: MissionCard = _card()
	card.show_debrief()
	await get_tree().process_frame
	var reached: bool = false
	for i: int in 6:
		var down := _key(KEY_TAB)
		get_viewport().push_input(down)
		var up := _key(KEY_TAB)
		up.pressed = false
		get_viewport().push_input(up)
		if card.focused_link() != null:
			reached = true
			break
	assert_bool(reached).is_true()
	assert_bool(card.is_open()).is_true()


# --- fits the smallest screen -------------------------------------------------------

## The card has no scroll bar of its own, so a long briefing or debrief pushes
## Continue off a 1280x720 screen (the M4 scripted playtest found this).
const SMALLEST_SCREEN_HEIGHT: float = 720.0


func _card_height(card: MissionCard) -> float:
	var panel: PanelContainer = card.find_children("*", "PanelContainer", true, false)[0]
	return panel.get_combined_minimum_size().y


func test_every_briefing_and_debrief_fits_a_720p_screen() -> void:
	for file_name: String in ScenarioRunner.scenario_files():
		var id: String = ScenarioRunner.file_id(file_name)
		assert_bool(Sim.load_scenario_id(id).ok).override_failure_message(id).is_true()
		var card: MissionCard = _card()
		card.show_briefing()
		await await_idle_frame()
		assert_float(_card_height(card)).override_failure_message(
			"%s briefing is %d px tall" % [id, _card_height(card)]).is_less_equal(SMALLEST_SCREEN_HEIGHT)
		card.close()
		var data: Dictionary = ScenarioRunner.read(ScenarioRunner.SCENARIO_DIR + "/" + file_name)
		assert_array(ScenarioRunner.apply_solution(Sim._net, data)).override_failure_message(id).is_empty()
		assert_bool(card.show_debrief()).override_failure_message(id).is_true()
		await await_idle_frame()
		assert_float(_card_height(card)).override_failure_message(
			"%s debrief is %d px tall" % [id, _card_height(card)]).is_less_equal(SMALLEST_SCREEN_HEIGHT)


func test_results_mark_a_bonus_line_and_a_lost_bonus_never_ends_the_mission() -> void:
	var objectives: Array[Dictionary] = [
		{"id": "a", "description": "Report the IP", "passed": true, "failed": false, "bonus": false},
		{"id": "b", "description": "Block the attacker", "passed": false, "failed": true, "bonus": true},
		{"id": "c", "description": "Report the user", "passed": false, "failed": true, "bonus": false},
	]
	assert_str(MissionCard.results_lines(objectives)).is_equal(
		"[x] Report the IP\n[!] Bonus: Block the attacker\n[!] Report the user"
	)
	assert_str(MissionCard.failed_note(objectives)).starts_with("Failed: Report the user\n")
