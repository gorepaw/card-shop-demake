class_name CardView
extends PanelContainer
## Browses a list of pulled printings: art, name, rarity, printing details.
## Left/Right flips, A/B closes.

signal closed

const ART_SIZE := Vector2(80, 80)

var _pulls: Array = []
var _index := 0
var _art: TextureRect
var _title: Label
var _name: Label
var _meta: Label
var _text: Label
static var _art_cache := {}


func _init() -> void:
	custom_minimum_size = Vector2(300, 150)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	add_child(row)
	_art = TextureRect.new()
	_art.custom_minimum_size = ART_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_art.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(_art)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 1)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	_title = Label.new()
	_title.add_theme_color_override("font_color", UITheme.C_DIM)
	col.add_child(_title)
	_name = Label.new()
	_name.autowrap_mode = TextServer.AUTOWRAP_WORD
	col.add_child(_name)
	_meta = Label.new()
	_meta.add_theme_color_override("font_color", UITheme.C_DIM)
	col.add_child(_meta)
	_text = Label.new()
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD
	_text.custom_minimum_size = Vector2(196, 0)
	_text.max_lines_visible = 7
	col.add_child(_text)


func show_pulls(title: String, pulls: Array) -> void:
	_pulls = pulls
	_index = 0
	_title.set_meta("base", title)
	_refresh()
	show()


func _refresh() -> void:
	if _pulls.is_empty():
		return
	var p: Dictionary = _pulls[_index]
	var card: Dictionary = p["card"]
	_title.text = "%s  %d/%d  </>" % [_title.get_meta("base"), _index + 1, _pulls.size()]
	_name.text = card.get("name", "?")
	_name.add_theme_color_override("font_color", UITheme.RARITY_COLORS.get(p["rarity"], UITheme.C_TEXT))
	var bits := PackedStringArray([str(p["rarity"]).replace("_", " ").to_upper()])
	if str(p.get("number", "")) != "":
		bits.append(p["number"])
	if p.has("edition"):
		bits.append("1st Ed." if p["edition"] == "1st" else "Unlimited")
	if p.has("condition"):
		bits.append(str(p["condition"]).to_upper())
	_meta.text = "  ".join(bits)
	var body := ""
	if card.get("kind") == "monster":
		body = "Lv%d %s/%s  %d/%d\n" % [int(card.get("level", 0)), str(card.get("attribute", "")).to_upper(),
			str(card.get("race", "")).replace("_", " ").capitalize(), int(card.get("atk", 0)), int(card.get("def", 0))]
	else:
		var sub := str(card.get("spell_type", card.get("trap_type", "")))
		body = "%s %s\n" % [sub.capitalize(), str(card.get("kind", "")).capitalize()]
	_text.text = body + str(card.get("text", ""))
	_art.texture = art_for(card)


static func art_for(card: Dictionary) -> Texture2D:
	var paths: Array = card.get("art_paths", [])
	if paths.is_empty():
		return null
	var path: String = paths[0]
	if not _art_cache.has(path):
		var img := Image.load_from_file(path)
		_art_cache[path] = ImageTexture.create_from_image(img) if img else null
	return _art_cache[path]


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_left"):
		_index = wrapi(_index - 1, 0, _pulls.size())
		_refresh()
		if _pulls.size() > 1:
			Audio.play("sfx_card_flip")
	elif event.is_action_pressed("ui_right"):
		_index = wrapi(_index + 1, 0, _pulls.size())
		_refresh()
		if _pulls.size() > 1:
			Audio.play("sfx_card_flip")
	elif event.is_action_pressed("gba_a") or event.is_action_pressed("gba_b"):
		hide()
		closed.emit()
	else:
		return
	get_viewport().set_input_as_handled()
