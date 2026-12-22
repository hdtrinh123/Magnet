extends Node2D
## Gun visual. Points wherever the magnet ability aims (the mouse in the air,
## the magnet while latched).

@export var sprite: Sprite2D

@onready var ability: Node = get_parent()

var dir: float = 0.0


func _process(_delta: float) -> void:
	dir = ability.aim_dir.angle()
	global_rotation = dir
	scale = Vector2(1, -1 if dir > PI / 2 or dir < -PI / 2 else 1)
