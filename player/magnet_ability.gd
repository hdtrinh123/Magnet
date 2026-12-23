class_name MagnetAbility
extends Area2D
## Player magnet gun. The pull/push acts on the gun's muzzle (not the player's
## center) and only on magnets roughly in front of the gun, so aiming picks what
## you're pulled toward. When the muzzle reaches an attracting magnet it latches.
## While latched, aiming swings the player around the magnet, and letting go
## (switching off or reversing) keeps the swing speed, like a slingshot.

signal state_changed

## Latch when the muzzle is within this distance (px) of the magnet's surface.
@export var capture_distance := 8.0
## How strongly sideways motion is damped while being pulled (per second, at
## full strength). Higher = straighter pulls, lower = more swinging/orbiting.
@export var steer_damping := 12.0

@export var state: GunState = GunState.NONE:
	set(value):
		if state == value:
			return
		state = value
		_update_gun_state()
		gun_type_changed.emit(state)
		state_changed.emit()

@export_group("Aim")
## Distance (px) from the player's center to the gun's muzzle.
@export var gun_length := 11
## Half-angle (degrees) of the cone in front of the gun that magnets act within.
@export_range(0.0, 180.0) var aim_cone := 45.0
## Inner part of the cone (as a fraction of it) at full strength; the force
## fades to 0 from there to the cone's edge.
@export_range(0.0, 1.0) var aim_cone_full := 0.5

@export_group("Swing")
## Distance (px) from a magnet's center to its surface, where the muzzle rests.
@export var magnet_radius := 4.0
## Fastest the player can swing around a magnet (radians/s).
@export var max_swing_speed := 16.0
## How hard the swing chases the aim direction (1/s). Higher = snappier.
@export var swing_stiffness := 18.0
## How fast the swing can speed up / slow down (radians/s²). Lower = heavier.
@export var swing_accel := 90.0
## Multiplies the swing speed you keep when letting go.
@export var fling_scale := 1.0

@export_group("Gun Colors")
@export var gun_red := MagnetObject.color_for(MagnetObject.Polarity.NORTH)
@export var gun_blue := MagnetObject.color_for(MagnetObject.Polarity.SOUTH)

@onready var player: CharacterBody2D = get_parent()

var player_polarity := MagnetObject.Polarity.NORTH
var magnet_on := false
var latched_to: MagnetObject = null
## Where the gun points. Follows the mouse in the air; while latched it points
## from the player at the magnet (the swing direction).
var aim_dir := Vector2.RIGHT
## While latched: angle of aim_dir, and how fast it is turning (radians/s).
var swing_angle := 0.0
var swing_speed := 0.0

@onready var gunsprite: Sprite2D = $"(visual)arms+gun/frame/polarity2"
signal gun_type_changed(new_state: GunState)

enum GunState {
	NONE,
	SINGLE,
	DUAL
}

func _ready() -> void:
	_update_gun_state()
	state_changed.connect(_on_state_change)
	
func _on_state_change() -> void:
	_update_tint()

func _update_gun_state() -> void:
	# Hide and disable processing when NONE
	visible = (state != GunState.NONE)
	set_process_unhandled_input(state != GunState.NONE)
	
	# Update visuals (e.g., sprite frame, modulate, or material)
	match state:
		GunState.SINGLE:
			pass # Set single-portal indicator color
		GunState.DUAL:
			pass # Set dual-portal indicator color

func _process(_delta: float) -> void:
	if Input.is_action_just_pressed("toggle_magnet") and state != GunState.NONE:
		set_magnet_on(not magnet_on)
	if Input.is_action_just_pressed("reverse_magnet") and state == GunState.DUAL:
		reverse_polarity()

func set_magnet_on(on: bool) -> void:
	magnet_on = on
	if not on:
		_unlatch()
	state_changed.emit()
	
## Colors the gun by polarity: the larger front part shows the current one
## (north = red, south = blue), the small back part shows the opposite.
func _update_tint() -> void:
	var north: bool = player_polarity == MagnetObject.Polarity.NORTH
	var gradient: Gradient = (gunsprite.texture as GradientTexture2D).gradient
	var red := gun_red.lerp(Color.WHITE, 0 if magnet_on else 0.5)
	var blue := gun_blue.lerp(Color.WHITE, 0 if magnet_on else 0.5)
	gradient.set_color(0, blue if north else red)  # small back part
	gradient.set_color(1, red if north else blue)  # large front part


func reverse_polarity() -> void:
	player_polarity = MagnetObject.Polarity.SOUTH if player_polarity == MagnetObject.Polarity.NORTH else MagnetObject.Polarity.NORTH
	# The magnet we were stuck to now repels us.
	_unlatch()
	state_changed.emit()


## Lets go of the magnet, keeping the swing speed (slingshot).
func _unlatch() -> void:
	if is_latched():
		player.velocity = swing_velocity()
	latched_to = null


func attracts(magnet: MagnetObject) -> bool:
	return magnet.polarity != player_polarity


func is_latched() -> bool:
	if latched_to != null and not is_instance_valid(latched_to):
		latched_to = null
	return latched_to != null


func muzzle_position() -> Vector2:
	return global_position + aim_dir * gun_length


## Distance from the magnet's center to the player's center while latched.
func hold_distance() -> float:
	return gun_length + magnet_radius


func _magnets() -> Array[MagnetObject]:
	var out: Array[MagnetObject] = []
	for node in get_tree().get_nodes_in_group("magnets"):
		out.append(node as MagnetObject)
	return out


func _update_aim() -> void:
	var to_mouse := get_global_mouse_position() - global_position
	if to_mouse.length_squared() > 1.0:
		aim_dir = to_mouse.normalized()


## 1 for a magnet straight ahead of the gun, fading to 0 at the cone's edge.
func _aim_factor(to_magnet: Vector2) -> float:
	if to_magnet.length_squared() < 0.0001:
		return 1.0
	var angle := rad_to_deg(absf(aim_dir.angle_to(to_magnet)))
	return 1.0 - 1.25 * smoothstep(aim_cone * aim_cone_full, aim_cone, angle)


## Applies magnetic pull/push to `velocity` for one physics step. Returns the new
## velocity, and whether any magnet is acting on the player.
func apply_to_velocity(velocity: Vector2, delta: float) -> Array:
	_update_aim()
	if not magnet_on:
		return [velocity, false]
	var acting := false
	var muzzle := muzzle_position()
	for magnet in _magnets():
		var cone := _aim_factor(magnet.global_position - global_position)
		if is_zero_approx(cone):
			continue
		var to_magnet := magnet.global_position - muzzle
		var dist := to_magnet.length()
		if dist < 0.01:
			continue
		var pulls := attracts(magnet)
		var a := magnet.accel_at(dist, not pulls) * cone
		if is_zero_approx(a):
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


## Called by the player after it moves: latches onto the nearest attracting
## magnet in front of the gun whose surface the muzzle has reached.
func try_latch() -> void:
	if not magnet_on or is_latched():
		return
	var muzzle := muzzle_position()
	var best: MagnetObject = null
	var best_dist := magnet_radius + capture_distance
	for magnet in _magnets():
		if not attracts(magnet):
			continue
		if _aim_factor(magnet.global_position - global_position) <= 0.0:
			continue
		var dist := magnet.global_position.distance_to(muzzle)
		if dist <= best_dist:
			best = magnet
			best_dist = dist
	if best:
		_latch(best)


func _latch(magnet: MagnetObject) -> void:
	latched_to = magnet
	var to_magnet := magnet.global_position - player.global_position
	swing_angle = to_magnet.angle()
	# Carry the sideways part of our flight into the swing.
	var r := maxf(to_magnet.length(), 1.0)
	swing_speed = clampf(player.velocity.dot(_swing_tangent()) / r, -max_swing_speed, max_swing_speed)
	_move_to_swing_position()
	state_changed.emit()


## Direction the player moves when swing_angle increases.
func _swing_tangent() -> Vector2:
	return Vector2(sin(swing_angle), -cos(swing_angle))


## Called by the player every physics step while latched: swings toward the
## aim (the mouse, as seen from the magnet), stopping at walls.
func update_swing(delta: float) -> void:
	var to_mouse := get_global_mouse_position() - latched_to.global_position
	var target := to_mouse.angle() if to_mouse.length() > 2.0 else swing_angle
	var diff := wrapf(target - swing_angle, -PI, PI)
	var wanted := clampf(diff * swing_stiffness, -max_swing_speed, max_swing_speed)
	swing_speed = move_toward(swing_speed, wanted, swing_accel * delta)
	swing_angle = wrapf(swing_angle + swing_speed * delta, -PI, PI)
	_move_to_swing_position()


## Velocity to leave with if we let go right now.
func swing_velocity() -> Vector2:
	return _swing_tangent() * hold_distance() * swing_speed * fling_scale


func _move_to_swing_position() -> void:
	var center := latched_to.global_position
	var target := center - Vector2.from_angle(swing_angle) * hold_distance()
	if player.move_and_collide(target - player.global_position):
		# Hit a wall: stop swinging and stay where we actually are.
		swing_speed = 0.0
		swing_angle = (center - player.global_position).angle()
	aim_dir = Vector2.from_angle(swing_angle)
