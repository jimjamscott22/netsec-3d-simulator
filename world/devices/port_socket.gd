class_name PortSocket
extends Marker3D

const LED_OFF: Color = Color(0.09, 0.10, 0.11)
const LED_AMBER: Color = Color(1.0, 0.56, 0.08)
const LED_GREEN: Color = Color(0.18, 1.0, 0.34)
## A cabled port that is down blinks, so it differs from a green one by more
## than colour. Half a period, and the emission energy of the dim half.
const BLINK_MSEC: int = 500
const BLINK_DIM: float = 0.15

## Assigned by the room builder from the scenario view's socket order.
var device_id: String
var interface_name: String
var reserved: bool = false:
	set(value):
		reserved = value
		_refresh_label()

var _short_name: String = ""
var _connected: bool = false
var _oper_up: bool = false


func _ready() -> void:
	set_process(_is_down())


func _process(_delta: float) -> void:
	apply_blink(Time.get_ticks_msec())


func port_id() -> String:
	return "%s:%s" % [device_id, interface_name]


## "Fa0/2 — S1", without the link state.
func name_label() -> String:
	return "%s — %s" % [_short_name, device_id]


func set_interact_label(short_name: String) -> void:
	_short_name = short_name
	_refresh_label()


## The caller supplies the current link state from Sim; the model only renders it.
func set_link_state(connected: bool, oper_up: bool) -> void:
	_connected = connected
	_oper_up = oper_up
	var material: StandardMaterial3D = _led_material()
	var color: Color = LED_GREEN if oper_up else LED_AMBER
	material.albedo_color = color if connected else LED_OFF
	material.emission = color if connected else Color.BLACK
	material.emission_enabled = connected
	material.emission_energy_multiplier = 1.0
	set_process(_is_down())
	_refresh_label()


## Lights or dims a blinking LED for the time `msec`. Every port uses the same
## clock, so they blink together. Does nothing on a port that is up or unused.
func apply_blink(msec: int) -> void:
	if _is_down():
		var lit: bool = int(msec / float(BLINK_MSEC)) % 2 == 0
		_led_material().emission_energy_multiplier = 1.0 if lit else BLINK_DIM


func _is_down() -> bool:
	return _connected and not _oper_up


func _state_text() -> String:
	if reserved:
		return "reserved"
	if not _connected:
		return "no cable"
	return "up" if _oper_up else "down"


## The crosshair prompt for this port. Unnamed until the room builder binds it.
func _refresh_label() -> void:
	if not _short_name.is_empty():
		$Target.set_meta("interact_label", "%s · %s" % [name_label(), _state_text()])


func _led_material() -> StandardMaterial3D:
	return $LED.material_override as StandardMaterial3D
