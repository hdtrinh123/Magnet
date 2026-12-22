class_name World
extends Node2D
## The scene that is always running. Owns the player, camera and UI, and loads
## one level at a time into the `Level` slot. Triggers in levels call into this
## (LevelExit -> change_level, Checkpoint -> set_respawn, KillZone -> respawn).
##
## Level changes and respawns happen behind a quick fade to black (like Hollow
## Knight / Celeste): the player freezes, the screen fades out, the level and
## camera are set up while it's black, then it fades back in.

## Level loaded when the game starts. Ignored if a level is already placed
## under the `Level` node in the editor (handy for testing one level).
@export_file("*.tscn") var start_level: String

@export_group("Transition")
@export var fade_color := Color.BLACK
## Seconds to fade out before a level change / respawn.
@export var fade_out_time := 0.15
## Seconds to fade back in afterwards.
@export var fade_in_time := 0.25
## Respawns (falling, KillZone, R) fade too. Turn off for instant respawns.
@export var fade_on_respawn := true

@onready var level_slot: Node2D = $Level
@onready var player: CharacterBody2D = $Player

## The level currently loaded.
var level: Level
## Where the player's feet go when respawning (falling, KillZone, R).
var respawn_position := Vector2.ZERO

var _fade: ColorRect
var _transitioning := false


## The World the given node is running in (for triggers inside levels).
static func of(node: Node) -> World:
	return node.get_tree().get_first_node_in_group("world") as World


func _ready() -> void:
	add_to_group("world")
	_make_fade_overlay()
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


## Fades out, swaps to `level_path` with the player's feet at the Marker2D
## named `spawn_name` (or the level's default spawn), and fades back in.
func change_level(level_path: String, spawn_name := "") -> void:
	if not _transitioning:
		_run_transition(_load_level.bind(level_path, spawn_name), true)


## Sends the player back to the respawn point (behind a fade if enabled).
func respawn() -> void:
	if not _transitioning:
		_run_transition(_place_player, fade_on_respawn)


func set_respawn(feet: Vector2) -> void:
	respawn_position = feet


func is_transitioning() -> bool:
	return _transitioning


## Freezes the player, fades out (if `fade_out`), runs `action` while the
## screen is covered, lets the camera settle, then fades back in.
func _run_transition(action: Callable, fade_out: bool) -> void:
	_transitioning = true
	player.set_frozen(true)
	if fade_out:
		await _fade_to(1.0, fade_out_time)
	else:
		_fade.color.a = 1.0
	action.call()
	# Give the new level a couple of physics steps (zones, floor contact)
	# before showing it.
	await get_tree().physics_frame
	await get_tree().physics_frame
	player.set_frozen(false)
	_transitioning = false
	await _fade_to(0.0, fade_in_time)


func _fade_to(alpha: float, duration: float) -> void:
	if duration <= 0.0:
		_fade.color.a = alpha
		return
	var tween := create_tween()
	tween.tween_property(_fade, "color:a", alpha, duration)
	await tween.finished


func _make_fade_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.name = "Fade"
	layer.layer = 100  # above the game and UI
	add_child(layer)
	_fade = ColorRect.new()
	_fade.color = Color(fade_color, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_fade)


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
	player.set_frozen(true)  # stay put until the transition finishes
