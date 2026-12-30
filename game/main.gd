extends Node

## The player closed the debrief and wants the main menu. When this is the
## running scene it then switches to the menu itself.
signal menu_requested

const MENU_SCENE: String = "res://ui/main_menu.tscn"

@onready var _sfx: Sfx = $Sfx
@onready var _cabling: Cabling = $CablingHUD
@onready var _terminal: Terminal = $Terminal
@onready var _log_viewer: LogViewer = $LogViewer
@onready var _report_form: ReportForm = $ReportForm
@onready var _editor: PatchEditor = $PatchEditor
@onready var _hud: MissionHud = $MissionHUD
@onready var _card: MissionCard = $MissionCard
@onready var _player: Player = $Player
@onready var _pause: PauseMenu = $PauseMenu

## The mission ended while the terminal was open; the debrief waits for it to close.
var _debrief_pending: bool = false


func _ready() -> void:
	_player.interacted.connect(_on_interacted)
	_player.cancel_action = _cabling.cancel
	_cabling.picked_up.connect(_sfx.play.bind(Sfx.Cue.PICK_UP))
	_cabling.rejected.connect(_sfx.play.bind(Sfx.Cue.REJECTED))
	_terminal.ping_heard.connect(_on_ping_heard)
	_player.pause_requested.connect(_on_pause_requested)
	_pause.menu_requested.connect(_go_to_menu)
	_apply_settings()
	Progress.settings_changed.connect(_apply_settings)
	_card.closed.connect(_on_card_closed)
	_card.retry_requested.connect(_on_retry_requested)
	_card.menu_requested.connect(_go_to_menu)
	# The terminal covers the screen and owns Tab, so the HUD steps aside.
	_terminal.opened.connect(_hud.hide.unbind(1))
	_terminal.closed.connect(_on_terminal_closed)
	_terminal.editor_requested.connect(_on_editor_requested)
	_editor.closed.connect(_on_editor_closed)
	_log_viewer.opened.connect(_hud.hide)
	_log_viewer.closed.connect(_on_log_viewer_closed)
	_log_viewer.report_requested.connect(_on_report_requested)
	_report_form.opened.connect(_hud.hide)
	_report_form.closed.connect(_on_report_form_closed)
	# A full-screen window hides the room, so the room stops rendering (R.2).
	_terminal.opened.connect(_sync_world_rendering.unbind(1))
	_editor.opened.connect(_sync_world_rendering.unbind(2))
	_log_viewer.opened.connect(_sync_world_rendering)
	_report_form.opened.connect(_sync_world_rendering)
	for window: Node in [_terminal, _editor, _log_viewer, _report_form]:
		window.connect("closed", _sync_world_rendering)
	Sim.scenario_loaded.connect(_on_scenario_loaded)
	Sim.mission_completed.connect(_on_mission_completed)
	Sim.mission_failed.connect(_on_mission_failed)

	# The main menu loads the mission before switching here. Running this scene
	# on its own (from the editor, or in tests) falls back to M1.
	if Sim.scenario_view() != null:
		_card.show_briefing()
		return
	var result: LoadResult = Sim.load_scenario_id("m1_vlan_ping")
	if not result.ok:
		push_error("Could not start M1: %s" % "\n".join(result.errors))


func _on_ping_heard(replied: bool) -> void:
	_sfx.play(Sfx.Cue.REPLY if replied else Sfx.Cue.TIMEOUT)


## A console port or PC screen opens the terminal, the SOC monitor opens the log
## viewer; everything else is cabling.
func _on_interacted(target: CollisionObject3D) -> void:
	if target.has_meta("console_device"):
		_terminal.open(str(target.get_meta("console_device")))
	elif target.has_meta("soc_monitor"):
		_log_viewer.open()
	else:
		_cabling.interact(target)


## Esc in the room with no cable in hand. Every window and card takes Esc
## itself, so this only comes from the room; the guard is for safety.
func _on_pause_requested() -> void:
	if world_hidden() or _card.is_open():
		return
	_pause.open()


func _on_scenario_loaded(_scenario_id: String) -> void:
	_debrief_pending = false
	_card.show_briefing()


## The last fix is usually typed in the terminal, so the debrief lets the player
## see that command's output first and appears once the terminal closes.
func _on_mission_completed(_scenario_id: String) -> void:
	if _terminal.is_open() or _editor.is_open() or _log_viewer.is_open() or _report_form.is_open():
		_debrief_pending = true
	else:
		_card.show_debrief()


## Failing stops play: whatever window is open closes and the failed card shows
## the answers. (The failing answer comes from the report form, mid-submit.)
func _on_mission_failed(_scenario_id: String, _objective_id: String) -> void:
	_debrief_pending = false
	if _editor.is_open():
		_editor.close()
	if _terminal.is_open():
		_terminal.close()
	if _log_viewer.is_open():
		_log_viewer.close()
	if _report_form.is_open():
		_report_form.close()
	_card.show_debrief()


## Retry reloads the mission from its start; loading shows the briefing again.
func _on_retry_requested() -> void:
	var view: ScenarioView = Sim.scenario_view()
	if view == null:
		return
	var result: LoadResult = Sim.load_scenario_id(view.scenario_id())
	if not result.ok:
		push_error("Could not restart %s: %s" % [view.scenario_id(), "\n".join(result.errors)])


## `edit <file>` in a server terminal: the editor covers the terminal, which
## comes back as it was when the editor closes.
func _on_editor_requested(device_id: String, path: String) -> void:
	if _editor.open(device_id, path):
		_terminal.suspend()


func _on_editor_closed() -> void:
	_terminal.resume()
	_show_pending_debrief()


func _on_terminal_closed() -> void:
	_hud.show()
	_show_pending_debrief()


func _on_log_viewer_closed() -> void:
	_hud.show()
	_show_pending_debrief()


## The report form is opened from the log viewer, which steps aside for it.
func _on_report_requested() -> void:
	_log_viewer.close()
	_report_form.open()


func _on_report_form_closed() -> void:
	_hud.show()
	_show_pending_debrief()


func _show_pending_debrief() -> void:
	if _debrief_pending:
		_debrief_pending = false
		_card.show_debrief()


func _on_card_closed(kind: MissionCard.Kind) -> void:
	if kind == MissionCard.Kind.DEBRIEF:
		_go_to_menu()


func _go_to_menu() -> void:
	menu_requested.emit()
	if get_tree().current_scene == self:
		get_tree().change_scene_to_file(MENU_SCENE)


## True while a full-screen window (terminal, editor, log viewer, report form)
## covers the room. Those windows are nearly opaque, so the 3D world is not
## drawn behind them: on a low-end GPU that is most of the frame.
func world_hidden() -> bool:
	return _terminal.is_open() or _editor.is_open() or _log_viewer.is_open() or _report_form.is_open()


func _sync_world_rendering() -> void:
	# Windows close as the scene leaves the tree; _exit_tree has handled that.
	if is_inside_tree():
		get_viewport().disable_3d = world_hidden()


func _exit_tree() -> void:
	# The viewport outlives this scene (the menu comes next).
	get_viewport().disable_3d = false


func _apply_settings() -> void:
	_player.look_sensitivity = Player.BASE_LOOK_SENSITIVITY * Progress.look_sensitivity()
	_player.invert_look = Progress.invert_look()
