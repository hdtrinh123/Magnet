extends RigidBody2D

## Must match HELD_BOX_LAYER in player.gd.
const PLAYER_HELD_BOX_LAYER := 3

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

var is_grabbed := false:
	set(value):
		if value and not is_grabbed:
			_grab_wait_frames = GRAB_WAIT_FRAMES
		is_grabbed = value
		_update_held_layer()
var default_gravity_scale := 1.0
## Physics frames a newly grabbed box waits before moving. The player still
## treats it as floor for a frame after it switches layers, and would get
## carried by its first movement otherwise.
const GRAB_WAIT_FRAMES := 2
var _grab_wait_frames := 0
## This body's normal collision layers (restored when let go).
var _default_layers := 0
@onready var mag_gun: MagnetAbility = get_tree().get_first_node_in_group("player").get_node_or_null("magnet ability")

var respawn_pos := Vector2(0,0)
var _pending_respawn := false

func _ready() -> void:
	var tex := $Sprite2D.texture as GradientTexture2D
	if tex != null and tex.gradient != null:
		tex = tex.duplicate() as GradientTexture2D
		tex.gradient = tex.gradient.duplicate() as Gradient
		tex.gradient.set_color(0, MagnetObject.color_for(polarity))
		$Sprite2D.texture = tex
	respawn_pos = global_position
	default_gravity_scale = gravity_scale
	_default_layers = collision_layer
	# Keep colliding with other boxes while they're being held.
	set_collision_mask_value(PLAYER_HELD_BOX_LAYER, true)

func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	if _pending_respawn:
		_pending_respawn = false
		state.transform = Transform2D(0.0, scale, 0.0, respawn_pos)
		state.linear_velocity = Vector2.ZERO
		state.angular_velocity = 0.0

func respawn() -> void:
	is_grabbed = false
	_grab_wait_frames = 0
	gravity_scale = default_gravity_scale
	lock_rotation = false
	linear_velocity = Vector2.ZERO
	angular_velocity = 0.0
	rotation = 0.0
	_update_held_layer()
	_pending_respawn = true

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

	# Like Half-Life 2: you can't hold (or push/pull) something you're standing
	# on. Otherwise you could ride a held box, or jump off it again and again.
	if _player_standing_on_me():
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
		if _grab_wait_frames > 0:
			_grab_wait_frames -= 1
			linear_velocity = Vector2.ZERO
		else:
			# Move with the player plus a correction toward the hold point, so the
			# box keeps pace when they jump or run instead of lagging into them.
			var player_velocity: Vector2 = mag_gun.player.velocity
			linear_velocity = _avoid_player(player_velocity + (target_hold_pos - global_position) * grab_stiffness, delta)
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
		linear_velocity = _avoid_player(linear_velocity, delta)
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


## Removes any part of `velocity` that would drive this box into the player,
## so a held/pulled box slides around the player instead of shoving them or
## clipping through them. Uses the two colliders' bounding boxes directly (a
## physics query would report the floor under the box first).
func _avoid_player(velocity: Vector2, delta: float) -> Vector2:
	var player_col := mag_gun.player.get_node_or_null("CollisionShape2D") as CollisionShape2D
	var my_col := get_node_or_null("CollisionShape2D") as CollisionShape2D
	if player_col == null or my_col == null:
		return velocity
	var player_rect := player_col.global_transform * player_col.shape.get_rect()
	var my_rect := my_col.global_transform * my_col.shape.get_rect()
	var to_box := my_rect.get_center() - player_rect.get_center()
	var half_sum := (player_rect.size + my_rect.size) * 0.5
	# Gap between the two boxes on each axis right now (negative = overlapping).
	var gap := Vector2(absf(to_box.x) - half_sum.x, absf(to_box.y) - half_sum.y)
	var margin := 0.5
	# Work relative to the player, who is moving too (jumping, running).
	var player_velocity: Vector2 = mag_gun.player.velocity
	velocity -= player_velocity
	for axis in 2:
		# Only block motion on an axis where we're already beside the player on
		# the other axis; otherwise the box can pass above/below.
		var other := 1 - axis
		if gap[other] >= margin:
			continue
		var side := signf(to_box[axis]) if not is_zero_approx(to_box[axis]) else 1.0
		var moving_in := -velocity[axis] * side  # > 0 when heading toward the player
		var room := maxf(gap[axis] - margin, 0.0)
		if moving_in > 0.0 and moving_in * delta > room:
			velocity[axis] = -side * room / delta
	return velocity + player_velocity


## True if the player is standing on top of this box right now.
func _player_standing_on_me() -> bool:
	var player: CharacterBody2D = mag_gun.player
	if not player.is_on_floor():
		return false
	for i in player.get_slide_collision_count():
		var hit := player.get_slide_collision(i)
		if hit.get_collider() == self and hit.get_normal().dot(Vector2.UP) > 0.7:
			return true
	return false


## While held: move to the held-box layer so the player doesn't ride the box,
## and keep the box upright so it can't tumble into the player.
func _update_held_layer() -> void:
	lock_rotation = is_grabbed
	if is_grabbed:
		angular_velocity = 0.0
	if _default_layers == 0 and not is_grabbed:
		return  # not ready yet
	collision_layer = 0 if is_grabbed else _default_layers
	set_collision_layer_value(PLAYER_HELD_BOX_LAYER, is_grabbed)
