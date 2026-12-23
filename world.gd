class_name World extends Node2D
## The scene that is always running. Owns the player, camera and UI, and loads
## one level at a time into the `Level` slot. Triggers in levels call into this
## (LevelExit -> change_level, Checkpoint -> set_respawn, KillZone -> respawn).
##
## Level changes and respawns happen behind a quick screen swipe: the player
## freezes, a solid panel wipes across the screen, the level and camera are
## set up while covered, then it wipes away.

enum SwipeDirection {
	INHERIT, ## Uses World's default `swipe_direction`
	RIGHT_TO_LEFT,
	LEFT_TO_RIGHT,
	TOP_TO_BOTTOM,
	BOTTOM_TO_TOP,
	TOP_RIGHT_TO_BOTTOM_LEFT,
	TOP_LEFT_TO_BOTTOM_RIGHT,
	BOTTOM_RIGHT_TO_TOP_LEFT,
	BOTTOM_LEFT_TO_TOP_RIGHT,
}

## Level loaded when the game starts. Ignored if a level is already placed
## under the `Level` node in the editor (handy for testing one level).
@export_file("*.tscn") var start_level: String

@export_group("Transition")
@export var swipe_color := Color.BLACK
## Default direction used when an exit is set to Inherit, or on respawn.
@export var swipe_direction := SwipeDirection.TOP_RIGHT_TO_BOTTOM_LEFT
## Seconds to swipe across before a level change / respawn.
@export var swipe_in_time := 0.12
## Seconds to swipe away afterwards.
@export var swipe_out_time := 0.15
## Respawns (falling, KillZone, R) swipe too. Turn off for instant respawns.
@export var swipe_on_respawn := true

@onready var level_slot: Node2D = $Level
@onready var player: CharacterBody2D = $Player

## The level currently loaded.
var level: Level
## Where the player's feet go when respawning (falling, KillZone, R).
var respawn_position := Vector2.ZERO

var _swipe: ColorRect
var _transitioning := false


## The World the given node is running in (for triggers inside levels).
static func of(node: Node) -> World:
	return node.get_tree().get_first_node_in_group("world") as World


func _ready() -> void:
	add_to_group("world")
	_make_swipe_overlay()

	var placed := level_slot.get_child(0) as Level if level_slot.get_child_count() > 0 else null
	if placed:
		_run_transition(_enter_level.bind(placed, ""), false)
	elif start_level != "":
		_run_transition(_load_level.bind(start_level, ""), false)
	else:
		push_warning("World: set Start Level in the inspector.")


func _physics_process(_delta: float) -> void:
	if level == null or _transitioning:
		return
	if Input.is_physical_key_pressed(KEY_R) or player.global_position.y > level.kill_y:
		respawn()


## Swipes in, swaps to `level_path` with the player's feet at the Marker2D
## named `spawn_name` (or the level's default spawn), and swipes out.
func change_level(
	level_path: String,
	spawn_name := "",
	direction := SwipeDirection.INHERIT
) -> void:
	if not _transitioning:
		_run_transition(_load_level.bind(level_path, spawn_name), true, direction)


## Sends the player back to the respawn point (behind a swipe if enabled).
func respawn() -> void:
	if not _transitioning:
		_run_transition(_place_player, swipe_on_respawn)


func set_respawn(feet: Vector2) -> void:
	respawn_position = feet


func is_transitioning() -> bool:
	return _transitioning


## Freezes the player, swipes in (if `swipe_in`), runs `action` while the
## screen is covered, lets the camera settle, then swipes out.
func _run_transition(
	action: Callable,
	swipe_in: bool,
	direction_override := SwipeDirection.INHERIT
) -> void:
	_transitioning = true
	player.set_frozen(true)

	var active_dir := swipe_direction if direction_override == SwipeDirection.INHERIT else direction_override
	var view_size := get_viewport_rect().size
	var dir_vec := _get_direction_vector(active_dir)

	# Size the panel to the viewport's diagonal length so its flat edge spans
	# corner-to-corner at any rotation angle without exposing corners.
	var span := view_size.length()
	_swipe.size = Vector2(span, span)
	_swipe.pivot_offset = _swipe.size * 0.5
	_swipe.rotation = dir_vec.angle()

	# Center position when covering the entire screen.
	var covered_pos := (view_size - _swipe.size) * 0.5
	# Distance needed to move completely off-screen along the swipe angle.
	var travel_dist := (absf(dir_vec.x) * view_size.x + absf(dir_vec.y) * view_size.y + span) * 0.5
	var travel := dir_vec * travel_dist

	if swipe_in:
		_swipe.position = covered_pos - travel
		await _swipe_to(covered_pos, swipe_in_time, Tween.EASE_IN)
	else:
		_swipe.position = covered_pos

	action.call()

	# Give the new level a couple of physics steps (zones, floor contact)
	# before showing it.
	await get_tree().physics_frame
	await get_tree().physics_frame

	player.set_frozen(false)
	_transitioning = false

	await _swipe_to(covered_pos + travel, swipe_out_time, Tween.EASE_OUT)


func _swipe_to(target_pos: Vector2, duration: float, ease_type: Tween.EaseType) -> void:
	if duration <= 0.0:
		_swipe.position = target_pos
		return
	var tween := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(ease_type)
	tween.tween_property(_swipe, "position", target_pos, duration)
	await tween.finished


func _get_direction_vector(dir: SwipeDirection) -> Vector2:
	match dir:
		SwipeDirection.RIGHT_TO_LEFT:
			return Vector2(-1, 0)
		SwipeDirection.LEFT_TO_RIGHT:
			return Vector2(1, 0)
		SwipeDirection.TOP_TO_BOTTOM:
			return Vector2(0, 1)
		SwipeDirection.BOTTOM_TO_TOP:
			return Vector2(0, -1)
		SwipeDirection.TOP_RIGHT_TO_BOTTOM_LEFT:
			return Vector2(-1, 1).normalized()
		SwipeDirection.TOP_LEFT_TO_BOTTOM_RIGHT:
			return Vector2(1, 1).normalized()
		SwipeDirection.BOTTOM_RIGHT_TO_TOP_LEFT:
			return Vector2(-1, -1).normalized()
		SwipeDirection.BOTTOM_LEFT_TO_TOP_RIGHT:
			return Vector2(1, -1).normalized()
	return Vector2(-1, 1).normalized()


func _make_swipe_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.name = "Swipe"
	layer.layer = 100 # above the game and UI
	add_child(layer)

	_swipe = ColorRect.new()
	_swipe.color = swipe_color
	_swipe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var span := get_viewport_rect().size.length()
	_swipe.size = Vector2(span, span)
	_swipe.position = Vector2(span * 2.0, span * 2.0) # Start off-screen
	layer.add_child(_swipe)


func _load_level(level_path: String, spawn_name: String) -> void:
	var scene := load(level_path) as PackedScene
	if scene == null:
		push_error("World: can't load level '%s'." % level_path)
		return
	var new_level := scene.instantiate() as Level
	if new_level == null:
		push_error("World: '%s' needs level.gd on its root node." % level_path)
		return

	if level:
		level_slot.remove_child(level)
		level.queue_free()
	level_slot.add_child(new_level)
	_enter_level(new_level, spawn_name)


func _enter_level(new_level: Level, spawn_name: String) -> void:
	level = new_level
	respawn_position = level.get_spawn_position(spawn_name)
	_place_player()


func _place_player() -> void:
	player.reset(respawn_position)
	player.set_frozen(true) # stay put until the transition finishes
