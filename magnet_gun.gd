extends Node2D

@export var sprite: Sprite2D

var dir: float = 0.0

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	pass # Replace with function body.


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	# The visual aspect
	dir = global_position.angle_to_point(get_global_mouse_position())
	global_rotation = dir
	sprite.flip_v = dir > PI/2 or dir < -PI/2
	
	
	pass
