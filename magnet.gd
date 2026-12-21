@tool
class_name MagnetObject
extends StaticBody2D

enum Polarity { NORTH, SOUTH }

const COLORS := {
	Polarity.NORTH: Color(1.0, 0.22, 0.25),  # red
	Polarity.SOUTH: Color(0.45, 0.82, 1.0),  # blue
}

## Opposite polarities attract, matching ones repel.
@export var polarity := Polarity.SOUTH:
	set(value):
		polarity = value
		_update_visuals()
## Pull/push acceleration (px/s²) right at the magnet. Gravity is 320, so
## anything above that can lift the player.
@export var strength := 1800.0
## How far (px, center to center) the magnet pulls. The force fades to 0 here.
@export var reach := 96.0:
	set(value):
		reach = value
		queue_redraw()
## Pushing reaches only this fraction of `reach`, so reversing gives a short
## kick off a magnet and the magnet you're heading for takes over.
@export_range(0.0, 1.0) var repel_reach_scale := 0.5:
	set(value):
		repel_reach_scale = value
		queue_redraw()
## Shape of the fade: 1 = linear, <1 = stays strong longer, >1 = drops off fast.
@export var falloff := 0.5


static func color_for(p: Polarity) -> Color:
	return COLORS[p]


func _ready() -> void:
	_update_visuals()
	if not Engine.is_editor_hint():
		add_to_group("magnets")


## Acceleration magnitude this magnet applies at distance `dist` (0 if out of reach).
func accel_at(dist: float, repelling: bool) -> float:
	var r := reach * (repel_reach_scale if repelling else 1.0)
	if dist >= r:
		return 0.0
	return strength * pow(1.0 - dist / r, falloff)


func _update_visuals() -> void:
	var sprite := get_node_or_null("Sprite2D") as Sprite2D
	if sprite:
		sprite.modulate = color_for(polarity)
	queue_redraw()


func _draw() -> void:
	# Show pull reach (solid) and push reach (faint) in the editor for level layout.
	if Engine.is_editor_hint():
		var c := color_for(polarity)
		c.a = 0.4
		draw_arc(Vector2.ZERO, reach, 0.0, TAU, 48, c, 1.0)
		c.a = 0.15
		draw_arc(Vector2.ZERO, reach * repel_reach_scale, 0.0, TAU, 32, c, 1.0)
