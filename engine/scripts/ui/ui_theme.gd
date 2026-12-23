class_name UITheme
extends RefCounted
## Shared look: pixel font, 9-slice window frame, colors. Built once, cached.

const FONT_PATH := "res://assets/fonts/pixel5x7.fnt"
const UI_SHEET := "res://assets/ui/ui.png"
const FONT_SIZE := 10
# Text inside cream window frames (dark on light)
const C_TEXT := Color("201828")
const C_DIM := Color("706070")
const C_GOLD := Color("a05010")
# Text on the dark HUD/footer bars and floating world text (light on dark)
const C_HUD := Color("f8f0d8")
const C_HUD_GOLD := Color("f8d870")
const C_GOOD := Color("98e878")
const C_BAD := Color("f87858")
# Rarity colors readable on the cream frame
const RARITY_COLORS := {
	"common": Color("403848"), "short_print": Color("403848"), "super_short_print": Color("403848"),
	"rare": Color("2850c0"), "super": Color("208838"), "parallel": Color("208888"),
	"ultra": Color("b07000"), "gold": Color("a05800"), "secret": Color("b02890"),
	"ultimate": Color("806000"), "ghost": Color("5878a0"),
}

static var _theme: Theme
static var _ui_atlas: Dictionary = {}


static func font() -> Font:
	return load(FONT_PATH)


static func get_theme() -> Theme:
	if _theme:
		return _theme
	_theme = Theme.new()
	_theme.default_font = font()
	_theme.default_font_size = FONT_SIZE
	_theme.set_color("font_color", "Label", C_TEXT)
	_theme.set_constant("line_spacing", "Label", 0)
	_theme.set_stylebox("panel", "PanelContainer", window_style())
	_theme.set_stylebox("panel", "Panel", window_style())
	return _theme


static func ui_region(name: String) -> Rect2:
	if _ui_atlas.is_empty():
		_ui_atlas = JSON.parse_string(FileAccess.get_file_as_string("res://assets/ui/ui.json"))
	var r: Array = _ui_atlas[name]
	return Rect2(r[0], r[1], r[2], r[3])


static func ui_texture(name: String) -> AtlasTexture:
	var t := AtlasTexture.new()
	t.atlas = load(UI_SHEET)
	t.region = ui_region(name)
	return t


static func window_style() -> StyleBoxTexture:
	var s := StyleBoxTexture.new()
	s.texture = load(UI_SHEET)
	s.region_rect = ui_region("window")
	s.set_texture_margin_all(8)
	s.set_content_margin_all(6)
	return s


static func money(cents: int) -> String:
	return GameDate.money(cents)
