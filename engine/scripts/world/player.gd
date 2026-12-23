class_name Player
extends CharacterBody2D
## The shopkeeper. 4-direction movement, A interacts with what's in front.

signal interacted(point: Vector2)

const SPEED := 80.0

var facing := Vector2.DOWN
var sprite: AnimatedSprite2D


func _init() -> void:
	sprite = AnimatedSprite2D.new()
	sprite.sprite_frames = SpriteSheets.character_frames("res://assets/sprites/player.png")
	sprite.centered = false
	sprite.offset = Vector2(-8, -24)     # origin at the feet
	add_child(sprite)
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(10, 6)
	shape.shape = rect
	shape.position = Vector2(0, -3)
	add_child(shape)
	sprite.play("idle_down")


func _physics_process(_delta: float) -> void:
	var dir := Vector2(
		Input.get_axis("ui_left", "ui_right"),
		Input.get_axis("ui_up", "ui_down"))
	# 4-way: keep the dominant axis, like the handhelds did
	if absf(dir.x) > 0.0 and absf(dir.y) > 0.0:
		dir = Vector2(dir.x, 0) if absf(dir.x) >= absf(dir.y) else Vector2(0, dir.y)
	if dir != Vector2.ZERO:
		facing = dir.normalized()
	velocity = dir.normalized() * SPEED
	move_and_slide()
	var anim := ("walk_" if dir != Vector2.ZERO else "idle_") + SpriteSheets.dir_name(facing)
	if sprite.animation != anim:
		sprite.play(anim)


func facing_point() -> Vector2:
	return position + Vector2(0, -4) + facing * 12.0


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("gba_a"):
		get_viewport().set_input_as_handled()
		interacted.emit(facing_point())
