extends Area2D
## Player magnet. Pulls/pushes the player toward MagnetObjects in reach, and
## latches the player in place when it gets close to a magnet it is attracted to.
## The player stays stuck until the magnet is switched off or reversed.

signal state_changed

## Within this distance (px, center to center) of an attracting magnet the
## player snaps onto it, like a real magnet clicking into place.
@export var capture_distance := 16.0
## How strongly sideways motion is damped while being pulled (per second, at
## full strength). Higher = straighter pulls, lower = more swinging/orbiting.
@export var steer_damping := 12.0

@onready var player: CharacterBody2D = get_parent()

var player_polarity := MagnetObject.Polarity.NORTH
var magnet_on := false
var latched_to: MagnetObject = null


func _process(_delta: float) -> void:
	if Input.is_action_just_pressed("toggle_magnet"):
		set_magnet_on(not magnet_on)
	if Input.is_action_just_pressed("reverse_magnet"):
		reverse_polarity()


func set_magnet_on(on: bool) -> void:
	magnet_on = on
	if not on:
		latched_to = null
	state_changed.emit()


func reverse_polarity() -> void:
	player_polarity = MagnetObject.Polarity.SOUTH if player_polarity == MagnetObject.Polarity.NORTH else MagnetObject.Polarity.NORTH
	# The magnet we were stuck to now repels us.
	latched_to = null
	state_changed.emit()


func attracts(magnet: MagnetObject) -> bool:
	return magnet.polarity != player_polarity


func is_latched() -> bool:
	if latched_to != null and not is_instance_valid(latched_to):
		latched_to = null
	return latched_to != null


func _magnets() -> Array[MagnetObject]:
	var out: Array[MagnetObject] = []
	for node in get_tree().get_nodes_in_group("magnets"):
		out.append(node as MagnetObject)
	return out


## Applies magnetic pull/push to `velocity` for one physics step. Returns the new
## velocity, and whether any magnet is acting on the player.
func apply_to_velocity(velocity: Vector2, delta: float) -> Array:
	if not magnet_on:
		return [velocity, false]
	var acting := false
	for magnet in _magnets():
		var to_magnet := magnet.global_position - global_position
		var dist := to_magnet.length()
		if dist < 0.01:
			continue
		var pulls := attracts(magnet)
		var a := magnet.accel_at(dist, not pulls)
		if a <= 0.0:
			continue
		acting = true
		var dir := to_magnet / dist
		if pulls:
			velocity += dir * a * delta
			# Bend the path toward the magnet instead of orbiting it.
			var sideways := velocity - dir * velocity.dot(dir)
			velocity -= sideways * minf(1.0, steer_damping * (a / magnet.strength) * delta)
		else:
			velocity -= dir * a * delta
	return [velocity, acting]


## Called by the player after it moves: snaps onto the nearest attracting
## magnet within capture distance.
func try_latch() -> void:
	if not magnet_on or is_latched():
		return
	var best: MagnetObject = null
	var best_dist := capture_distance
	for magnet in _magnets():
		if not attracts(magnet):
			continue
		var dist := magnet.global_position.distance_to(global_position)
		if dist <= best_dist:
			best = magnet
			best_dist = dist
	if best:
		# Slide in until we hit the magnet (or the wall it's mounted on).
		var to_magnet := best.global_position - global_position
		player.move_and_collide(to_magnet)
		latched_to = best
		state_changed.emit()
