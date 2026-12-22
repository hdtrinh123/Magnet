@tool
class_name Block
extends StaticBody2D
## Solid rectangle for quickly blocking out levels. Position is the center;
## set `size` in the inspector. Collision is created when the game runs.

@export var size := Vector2(32, 16):
	set(value):
		size = value
		queue_redraw()
@export var color := Color(0.78, 0.78, 0.82):
	set(value):
		color = value
		queue_redraw()


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	var shape := RectangleShape2D.new()
	shape.size = size
	var col := CollisionShape2D.new()
	col.shape = shape
	add_child(col)


func _draw() -> void:
	draw_rect(Rect2(-size / 2.0, size), color)
