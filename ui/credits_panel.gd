class_name CreditsPanel
extends VBoxContainer
## The credits screen (task R.6): every third-party asset with its source and
## license, then the Godot Engine license and the third-party parts Godot ships
## with, as Godot's "Complying with licenses" guide asks of an exported game.
## Built in code, like the other UI screens.
##
## The asset list is here rather than read from assets/CREDITS.md because that
## file doesn't ship in an export. tests/ui/test_credits_panel.gd checks the two
## name the same sources.

const TEXT: Color = Color(0.85, 0.88, 0.90)
const MUTED: Color = Color(0.55, 0.58, 0.62)
const HEIGHT: float = 380.0

## One entry per asset source: what it is, who made it, where it is, its license.
const ASSETS: Array[Dictionary] = [
	{
		"what": "Desks, chairs, monitors, keyboards and lamps",
		"source": "Kenney, Furniture Kit 2.0",
		"url": "https://kenney.nl/assets/furniture-kit",
		"license": "CC0 1.0",
	},
	{
		"what": "Walls, floor and roof tiles, props",
		"source": "Quaternius, Ultimate Modular Sci-Fi",
		"url": "https://opengameart.org/content/lowpoly-modular-sci-fi-environments",
		"license": "CC0 1.0",
	},
	{
		"what": "Concrete floor texture",
		"source": "Poly Haven, concrete_floor_02",
		"url": "https://polyhaven.com/a/concrete_floor_02",
		"license": "CC0 1.0",
	},
	{
		"what": "Concrete wall texture",
		"source": "Poly Haven, concrete_wall_008",
		"url": "https://polyhaven.com/a/concrete_wall_008",
		"license": "CC0 1.0",
	},
	{
		"what": "Metal plate texture (on the racks)",
		"source": "Poly Haven, metal_plate",
		"url": "https://polyhaven.com/a/metal_plate",
		"license": "CC0 1.0",
	},
	{
		"what": "Rack, 24-port switch and router models",
		"source": "Made for this game in Blender",
		"url": "https://github.com/jimjamscott22/netsec-3d-simulator",
		"license": "MIT",
	},
]
const GODOT_URL: String = "https://godotengine.org/license"
const DISCLAIMER: String = (
	"Device names and command syntax are styled after Cisco IOS for teaching. "
	+ "This game isn't affiliated with or endorsed by Cisco."
)

var _text: RichTextLabel


func _ready() -> void:
	add_theme_constant_override("separation", 14)
	_build()


## Everything the panel shows, as plain text (links as their visible text).
func plain_text() -> String:
	return _text.get_parsed_text()


## The URLs the panel links to, in order.
func links() -> Array[String]:
	var found: Array[String] = []
	var regex := RegEx.create_from_string("\\[url=([^\\]]+)\\]")
	for match_: RegExMatch in regex.search_all(_text.text):
		found.append(match_.get_string(1))
	return found


## The BBCode the panel renders. Static so tests can check it without a tree.
static func bbcode() -> String:
	var lines: PackedStringArray = []
	lines.append("[b]Art assets[/b]")
	lines.append("[color=#%s]Every third-party asset is CC0 1.0 (public domain); no attribution is required, but here is where they came from.[/color]" % MUTED.to_html(false))
	lines.append("")
	for asset: Dictionary in ASSETS:
		lines.append("%s\n  [url=%s]%s[/url] · %s" % [asset["what"], asset["url"], asset["source"], asset["license"]])
	lines.append("")
	lines.append("[b]Godot Engine[/b]")
	lines.append("Made with Godot Engine ([url=%s]godotengine.org/license[/url]):" % GODOT_URL)
	lines.append("")
	lines.append(_escape(Engine.get_license_text().strip_edges()))
	lines.append("")
	lines.append("Godot includes these third-party components, each under its own license:")
	lines.append(_escape(", ".join(_component_names())) + ".")
	lines.append("")
	lines.append("[color=#%s]%s[/color]" % [MUTED.to_html(false), DISCLAIMER])
	return "\n".join(lines)


static func _component_names() -> PackedStringArray:
	var names: PackedStringArray = []
	for info: Dictionary in Engine.get_copyright_info():
		var component: String = str(info["name"])
		if component != "Godot Engine" and not names.has(component):
			names.append(component)
	return names


## Keeps license text from being read as BBCode.
static func _escape(text: String) -> String:
	return text.replace("[", "[lb]")


func _build() -> void:
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.scroll_active = true
	_text.custom_minimum_size = Vector2(0.0, HEIGHT)
	_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text.add_theme_color_override("default_color", TEXT)
	_text.add_theme_font_size_override("normal_font_size", 14)
	_text.add_theme_font_size_override("bold_font_size", 16)
	_text.text = bbcode()
	_text.meta_clicked.connect(_on_meta_clicked)
	add_child(_text)


func _on_meta_clicked(meta: Variant) -> void:
	OS.shell_open(str(meta))
