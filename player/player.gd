extends CharacterBody2D

@export var speed: float = 80.0
@export var acceleration: float = 800.0
@export var friction: float = 1000.0

@export var jump_height: float = 48.0          # Exact max height in pixels when held
@export var min_jump_cut: float = 0.45         # Multiplier when tap-released
@export var jump_buffer_time: float = 0.15
@export var fall_gravity_multiplier: float = 1.5
@export var max_coyote_time: float = 0.15

@export_group("Momentum")
## Slowdown (px/s²) in the air when moving faster than `speed`. Low = keeps swing speed.
@export var air_overspeed_drag: float = 60.0
## Slowdown (px/s²) on the ground when moving faster than `speed`. Gives a short
## window to jump with the extra speed after landing.
@export var ground_overspeed_drag: float = 200.0
@export var max_velocity: float = 420.0

@onready var magnet: Node = $"magnet ability"
@onready var sprite: Sprite2D = $Sprite2D


var gun_level: int = 1
var jump_buffer: float = 0.0
var is_jumping: bool = false
var coyote_time: float = 0.0


## Physics layer that held magnetic boxes move to (see mag_body.gd). The
## player collides with it but never rides it as a moving platform, so a box
## you're holding can't carry or launch you.
const HELD_BOX_LAYER := 3


func _ready() -> void:
	add_to_group("player")
	set_collision_mask_value(HELD_BOX_LAYER, true)
	platform_floor_layers &= ~(1 << (HELD_BOX_LAYER - 1))


## Freezes the player in place (no movement or physics), e.g. while the
## screen fades during a level change.
func set_frozen(frozen: bool) -> void:
	set_physics_process(not frozen)
	if frozen:
		velocity = Vector2.ZERO


## Distance from the player's origin down to the bottom of its collider.
func feet_offset() -> float:
	var col := $CollisionShape2D as CollisionShape2D
	return col.position.y + col.shape.get_rect().end.y


## Puts the player back to a clean state standing at `feet` (respawn / level
## change): no speed, magnet off and unlatched, camera jumped to the player.
func reset(feet: Vector2) -> void:
	magnet.player_polarity = MagnetObject.Polarity.NORTH
	magnet.set_magnet_on(false)
	global_position = feet - Vector2(0, feet_offset())
	velocity = Vector2.ZERO
	jump_buffer = 0.0
	is_jumping = false
	coyote_time = 0.0
	$Camera2D.snap()


## Where the camera should center: the magnet while latched (it doesn't move,
## so swinging doesn't shake the view or the aim), otherwise the player.
func camera_anchor() -> Vector2:
	return magnet.latched_to.global_position if magnet.is_latched() else global_position


func _physics_process(delta: float) -> void:
	var gravity: float = get_gravity().y

	# 1. Refill buffer on fresh button press
	if Input.is_action_just_pressed("jump"):
		jump_buffer = jump_buffer_time
	else:
		jump_buffer = max(0.0, jump_buffer - delta)
		
	# Latched: aiming swings us around the magnet, no gravity. Velocity stays 0
	# (so the camera doesn't chase the swing); letting go sets the fling speed.
	if magnet.is_latched():
		magnet.update_swing(delta)
		velocity = Vector2.ZERO
		is_jumping = false
		coyote_time = 0.0
		return

	if is_on_floor():
		coyote_time = max_coyote_time
	else:
		coyote_time = max(0, coyote_time - delta)

	# 2. Trigger jump at exact velocity needed for jump_height
	if coyote_time > 0.0 and jump_buffer > 0.0:
		velocity.y = -sqrt(2.0 * gravity * jump_height)
		jump_buffer = 0.0
		coyote_time = 0.0
		is_jumping = true

	# 3. Cut jump height once if released early
	if is_jumping and velocity.y < 0.0 and not Input.is_action_pressed("jump"):
		velocity.y *= min_jump_cut
		is_jumping = false

	# Reset jump state once falling or grounded
	if velocity.y >= 0.0:
		is_jumping = false

	# 4. Apply gravity (stronger when falling)
	if not is_on_floor():
		if velocity.y > 0.0:
			velocity.y += gravity * fall_gravity_multiplier * delta
		else:
			velocity.y += gravity * delta

	# 5. Magnetic pull / push
	var result: Array = magnet.apply_to_velocity(velocity, delta)
	velocity = result[0]
	var magnet_acting: bool = result[1]

	# 6. Horizontal movement (keeps momentum above walking speed)
	var direction: float = Input.get_axis("move_left", "move_right")
	var overspeed: bool = absf(velocity.x) > speed
	var same_dir: bool = direction != 0.0 and signf(direction) == signf(velocity.x)
	if direction != 0.0 and not (overspeed and same_dir):
		# Normal steering / braking. Never used to cut speed we're carrying in the input direction.
		velocity.x = move_toward(velocity.x, direction * speed, acceleration * delta)
	elif overspeed:
		var drag := ground_overspeed_drag if is_on_floor() else air_overspeed_drag
		velocity.x = move_toward(velocity.x, signf(velocity.x) * speed, drag * delta)
	elif not magnet_acting or is_on_floor():
		# No input: stop. Skipped while a magnet is pulling us through the air,
		# otherwise friction would cancel the sideways pull.
		velocity.x = move_toward(velocity.x, 0.0, friction * delta)

	velocity = velocity.limit_length(max_velocity)

	move_and_slide()

	magnet.try_latch()
