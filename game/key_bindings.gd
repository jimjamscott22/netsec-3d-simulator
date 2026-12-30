class_name KeyBindings
extends RefCounted
## The keys a player can rebind, and how they reach the InputMap. Each action
## keeps its project default unless `Progress` passes an override. Only the
## keyboard is rebound: a mouse button on an action (left click to interact)
## stays. Esc (`cancel`) is not rebindable, so there is always a way out.

## In the order the settings list them.
const ACTIONS: Array[StringName] = [
	&"move_forward", &"move_back", &"move_left", &"move_right",
	&"crouch", &"interact", &"hint", &"toggle_objectives",
]
const TITLES: Dictionary[StringName, String] = {
	&"move_forward": "Forward",
	&"move_back": "Back",
	&"move_left": "Left",
	&"move_right": "Right",
	&"crouch": "Crouch",
	&"interact": "Interact",
	&"hint": "Hint",
	&"toggle_objectives": "Objectives",
}


## The physical keycode `project.godot` gives `action`.
static func default_key(action: StringName) -> Key:
	var setting: Dictionary = ProjectSettings.get_setting("input/%s" % action, {})
	for event: InputEvent in setting.get("events", []):
		var key: InputEventKey = event as InputEventKey
		if key != null:
			return key.physical_keycode
	return KEY_NONE


## Whether `code` may be bound to an action.
static func is_bindable(code: Key) -> bool:
	return code != KEY_NONE and code != KEY_ESCAPE


## Puts each action's key into the InputMap: `overrides[action]` or the default.
static func apply(overrides: Dictionary[StringName, Key]) -> void:
	for action: StringName in ACTIONS:
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey:
				InputMap.action_erase_event(action, event)
		var key := InputEventKey.new()
		key.physical_keycode = overrides.get(action, default_key(action))
		InputMap.action_add_event(action, key)


## What to call a physical key, in the player's keyboard layout where the
## platform can tell (not the browser or the headless test driver).
static func key_name(code: Key) -> String:
	var shown: Key = code
	if not OS.has_feature("web") and DisplayServer.get_name() != "headless":
		shown = DisplayServer.keyboard_get_keycode_from_physical(code)
	return OS.get_keycode_string(shown)
