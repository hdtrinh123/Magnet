class_name CinemaZone
extends Area2D

# Where the camera wants to look (e.g., upper center of a statue)
@export var focus_point: Node2D
# Where the player triggers 100% effect (e.g., base of the statue)
@export var trigger_center: Node2D

@export var zoom: float = 0.7

@onready var target_zoom = Vector2(zoom,zoom)
# Distance in pixels from trigger_center where blending starts
@export var blend_radius: float = 400.0
# How strongly it pulls toward focus_point (0.85 = 85% statue, 15% player)
@export_range(0.0, 1.0) var max_influence: float = 0.85

@export var min_for_desired: float = 0.0

func get_influence_weight(player_pos: Vector2) -> float:
	var center: Vector2 = trigger_center.global_position if trigger_center else global_position
	var dist: float = player_pos.distance_to(center)

	if dist <= min_for_desired:
		return max_influence

	var span: float = blend_radius - min_for_desired
	if span <= 0.0:
		return 0.0

	var t: float = clamp((dist - min_for_desired) / span, 0.0, 1.0)
	var raw_weight: float = 1.0 - t
	return smoothstep(0.0, 1.0, raw_weight) * max_influence
