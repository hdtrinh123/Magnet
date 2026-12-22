class_name World
extends Node2D
## The scene that is always running. Owns the player, camera and UI, and loads
## one level at a time into the `Level` slot. Triggers in levels call into this
## (LevelExit -> change_level, Checkpoint -> set_respawn, KillZone -> respawn).

## Level loaded when the game starts. Ignored if a level is already placed
## under the `Level` node in the editor (handy for testing one level).
@export_file("*.tscn") var start_level: String

@onready var level_slot: Node2D = $Level
@onready var player: CharacterBody2D = $Player

## The level currently loaded.
var level: Level
## Where the player comes back after falling, a KillZone, or pressing R.
var respawn_position := Vector2.ZERO


## The World the given node is running in (for triggers inside levels).
static func of(node: Node) -> World:
	return node.get_tree().get_first_node_in_group("world") as World


func _ready() -> void:
	add_to_group("world")
	var placed := level_slot.get_child(0) as Level if level_slot.get_child_count() > 0 else null
	if placed:
		_enter_level(placed, "")
	elif start_level != "":
		_load_level(start_level, "")
	else:
		push_warning("World: set Start Level in the inspector.")


func _physics_process(_delta: float) -> void:
	if level == null:
		return
	if Input.is_physical_key_pressed(KEY_R) or player.global_position.y > level.kill_y:
		respawn()


## Unloads the current level and loads `level_path`, placing the player at the
## Marker2D named `spawn_name` in it (or the level's default spawn if empty).
func change_level(level_path: String, spawn_name := "") -> void:
	# Deferred: this is usually called from a physics callback (a trigger),
	# where freeing physics objects isn't allowed.
	_load_level.call_deferred(level_path, spawn_name)


func respawn() -> void:
	player.reset(respawn_position)


func set_respawn(at: Vector2) -> void:
	respawn_position = at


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
	respawn()
