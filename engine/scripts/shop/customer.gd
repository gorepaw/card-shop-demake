class_name Customer
extends Node2D
## A walking shopper. The shop controller owns decisions; this node walks
## waypoints, animates, shows speech bubbles, and calls back on arrival.

const SPEED := 44.0

var plan: Dictionary = {}       # Economy.decide result (+ controller state)
var patience := 0.0             # game minutes left while waiting in line
var _path: Array[Vector2] = []
var _on_arrive: Callable
var _sprite: AnimatedSprite2D
var _bubble: PanelContainer
var _bubble_label: Label
var _bubble_time := 0.0


func _init(rng: RandomNumberGenerator, variant := -1) -> void:
	_sprite = AnimatedSprite2D.new()
	if variant < 0:
		variant = rng.randi_range(0, SpriteSheets.CUSTOMER_VARIANTS - 1)
	_sprite.sprite_frames = SpriteSheets.character_frames("res://assets/sprites/customers.png", variant)
	_sprite.centered = false
	_sprite.offset = Vector2(-8, -24)
	_sprite.play("idle_up")
	add_child(_sprite)

	_bubble = PanelContainer.new()
	var style := StyleBoxTexture.new()
	style.texture = load(UITheme.UI_SHEET)
	style.region_rect = UITheme.ui_region("bubble")
	style.set_texture_margin_all(5)
	style.set_content_margin_all(2)
	_bubble.add_theme_stylebox_override("panel", style)
	_bubble_label = Label.new()
	_bubble_label.add_theme_font_override("font", UITheme.font())
	_bubble_label.add_theme_font_size_override("font_size", UITheme.FONT_SIZE)
	_bubble_label.add_theme_color_override("font_color", Color("201828"))
	_bubble.add_child(_bubble_label)
	_bubble.hide()
	_bubble.z_index = 10
	add_child(_bubble)


func walk(points: Array, on_arrive: Callable) -> void:
	_path.assign(points)
	_on_arrive = on_arrive


func is_walking() -> bool:
	return not _path.is_empty()


func say(text: String, seconds := 1.4) -> void:
	_bubble_label.text = text
	_bubble.reset_size()
	_bubble.position = Vector2(-_bubble.size.x / 2.0, -26.0 - _bubble.size.y)
	_bubble.show()
	_bubble_time = seconds


func face(dir: String) -> void:
	_sprite.play("idle_" + dir)


func _process(delta: float) -> void:
	if _bubble_time > 0.0:
		_bubble_time -= delta
		if _bubble_time <= 0.0:
			_bubble.hide()
	if _path.is_empty():
		return
	var to := _path[0] - position
	var anim := "walk_" + SpriteSheets.dir_name(to)
	if _sprite.animation != anim:
		_sprite.play(anim)
	position = position.move_toward(_path[0], SPEED * delta)
	if position.is_equal_approx(_path[0]):
		_path.pop_front()
		if _path.is_empty():
			_sprite.play("idle_" + SpriteSheets.dir_name(to))
			if _on_arrive.is_valid():
				var cb := _on_arrive
				_on_arrive = Callable()
				cb.call(self)
