extends RigidBody2D

@export var steer_damping := 12.0
@export var polarity := MagnetObject.Polarity.NORTH
@export var non_player_magnet_dampening := 0.5
@export var friction := 0.5

@export_group("Player Gun Interaction")
## Pull (attraction) acceleration from the player's gun at close range
@export var player_pull_accel := 1800.0
## Falloff curve for pulling (1.0 = linear, > 1.0 = stronger up close, < 1.0 = stronger far away)
@export var player_pull_falloff := 1.0
## Push (repulsion) acceleration from the player's gun at close range
@export var player_push_accel := 900.0
## Falloff curve for pushing (1.0 = linear, > 1.0 = stronger up close, < 1.0 = stronger far away)
@export var player_push_falloff := 2.0
## How strongly pushing aligns the box's velocity with the gun's aim direction at close range
@export var push_aim_assist := 18.0
## Counters gravity during close-range pushes so the box accelerates cleanly along the aim line (0 = none, 1 = full)
@export_range(0.0, 1.5) var push_gravity_counter := 1.0
## Max distance the player's gun can affect this object
@export var player_magnet_range := 350.0
## Extra distance added to hold_distance() so the box doesn't overlap the player
@export var hold_padding := 16.0
## How snappily the object tracks the hold point (higher = tighter grab)
@export var grab_stiffness := 20.0
## Extra buffer before breaking out of the grab state (prevents jitter)
@export var release_buffer := 14.0

var is_grabbed := false
var default_gravity_scale := 1.0
@onready var mag_gun: MagnetAbility = get_tree().get_first_node_in_group("player").get_node_or_null("magnet ability")

func _ready() -> void:
	default_gravity_scale = gravity_scale
	var north: bool = polarity == MagnetObject.Polarity.NORTH
	var gradient: Gradient = ($Sprite2D.texture as GradientTexture2D).gradient
	gradient.set_color(0, MagnetObject.COLORS[0] if north else MagnetObject.COLORS[1])

func attracts(magnet: MagnetObject) -> bool:
	return magnet.polarity != polarity

func _magnets() -> Array[MagnetObject]:
	var out: Array[MagnetObject] = []
	for node in get_tree().get_nodes_in_group("magnets"):
		if node is MagnetObject:
			out.append(node)
	return out

func _physics_process(delta: float) -> void:
	var player_acting := apply_player_effect(delta)
	
	# Ignore static world magnets while firmly grabbed by the player
	var world_acting := false
	if not is_grabbed:
		world_acting = apply_world_magnets(delta)

	# Toggle gravity off while grabbed so the box doesn't sag below the aim line
	if is_grabbed:
		gravity_scale = 0.0
	elif not player_acting:
		gravity_scale = default_gravity_scale

	if not (player_acting or world_acting):
		linear_velocity.x = move_toward(linear_velocity.x, 0.0, friction * delta)

func apply_player_effect(delta: float) -> bool:
	# Stop grabbing if gun is missing, turned off, or player latched onto a wall magnet
	if not is_instance_valid(mag_gun) or not mag_gun.magnet_on or mag_gun.is_latched():
		is_grabbed = false
		return false

	var pulls: bool = mag_gun.player_polarity != polarity
	if not pulls:
		is_grabbed = false

	var muzzle := mag_gun.muzzle_position()
	var hold_dist := mag_gun.gun_length + hold_padding
	var target_hold_pos := mag_gun.global_position + (mag_gun.aim_dir * hold_dist)

	# --- STATE 1: PORTAL 2 STYLE GRAB ---
	var dist_to_muzzle := global_position.distance_to(muzzle)
	var dist_to_hold := global_position.distance_to(target_hold_pos)
	var active_threshold := hold_dist + (release_buffer if is_grabbed else 0.0)

	if pulls and (dist_to_muzzle <= active_threshold or (is_grabbed and dist_to_hold <= active_threshold)):
		is_grabbed = true
		# Smoothly drive velocity to the target point; physics engine still handles wall collisions
		linear_velocity = (target_hold_pos - global_position) * grab_stiffness
		angular_velocity = move_toward(angular_velocity, 0.0, 15.0 * delta)
		return true

	# --- STATE 2: MAGNETIC PULL / PUSH ---
	is_grabbed = false
	var to_muzzle := muzzle - global_position
	var dist := to_muzzle.length()
	if dist < 0.01 or dist > player_magnet_range:
		return false

	# Respect the gun's aim cone just like MagnetAbility does
	var cone := mag_gun._aim_factor(global_position - mag_gun.global_position)
	if is_zero_approx(cone):
		return false

	# Calculate separate falloff curves for pull vs push
	var linear_falloff := clampf(1.0 - (dist / player_magnet_range), 0.0, 1.0)
	var falloff_exp := player_pull_falloff if pulls else player_push_falloff
	var falloff := pow(linear_falloff, falloff_exp)
	
	var base_accel := player_pull_accel if pulls else player_push_accel
	var a := base_accel * falloff * cone

	if pulls:
		gravity_scale = default_gravity_scale
		var dir := to_muzzle / dist
		linear_velocity += dir * a * delta
		var sideways := linear_velocity - dir * linear_velocity.dot(dir)
		linear_velocity -= sideways * minf(1.0, steer_damping * falloff * delta)
	else:
		# Push along the gun's aim direction rather than radial center-to-center
		var push_dir := mag_gun.aim_dir
		
		# Reduce gravity scale proportional to push strength so it launches cleanly out of the barrel
		gravity_scale = default_gravity_scale * maxf(0.0, 1.0 - (push_gravity_counter * falloff * cone))
		
		# Dampen sideways/falling motion at close range so the initial trajectory matches the gun
		var forward_speed := linear_velocity.dot(push_dir)
		if forward_speed < 0.0:
			# Cancel motion moving toward the gun immediately
			linear_velocity -= push_dir * forward_speed * minf(1.0, push_aim_assist * falloff * delta)
		var sideways := linear_velocity - push_dir * linear_velocity.dot(push_dir)
		linear_velocity -= sideways * minf(1.0, push_aim_assist * falloff * delta)
		
		linear_velocity += push_dir * a * delta

	return true

func apply_world_magnets(delta: float) -> bool:
	var acting := false
	for magnet in _magnets():
		var to_magnet := magnet.global_position - global_position
		var dist := to_magnet.length()
		if dist < 0.01:
			continue

		var pulls := attracts(magnet)
		var a := magnet.accel_at(dist, not pulls)
		if is_zero_approx(a):
			continue

		acting = true
		var dir := to_magnet / dist
		if pulls:
			linear_velocity += dir * a * delta
			var sideways := linear_velocity - dir * linear_velocity.dot(dir)
			linear_velocity -= sideways * minf(1.0, steer_damping * (a / (magnet.strength * non_player_magnet_dampening)) * delta)
		else:
			linear_velocity -= dir * a * delta

	return acting
