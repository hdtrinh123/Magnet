class_name Level
extends Node2D
## Put this on the root node of every level scene (levelpreset.tscn already
## has it). Levels don't contain the player: the World loads them and places
## the player at a spawn point.
##
## Press F6 with a level open to play it: it starts the World with this level.

const WORLD_SCENE := "res://world.tscn"

## Where the player appears when entering this level without a named spawn.
## If empty, a child node called "Spawn" is used.
@export var default_spawn: Marker2D
## Falling below this height (px) respawns the player.
@export var kill_y := 1000.0


func _ready() -> void:
	# Run on its own (F6)? Start the World around this level instead.
	if get_tree().current_scene == self:
		_run_inside_world.call_deferred()


## Position of the Marker2D named `spawn_name` anywhere in this level, or the
## default spawn when the name is empty or not found.
func get_spawn_position(spawn_name := "") -> Vector2:
	if spawn_name != "":
		var named := find_child(spawn_name, true, false) as Node2D
		if named:
			return named.global_position
		push_warning("Level '%s': no spawn named '%s', using the default." % [name, spawn_name])
	var spawn: Node2D = default_spawn if default_spawn else find_child("Spawn", true, false) as Node2D
	if spawn:
		return spawn.global_position
	push_warning("Level '%s': no spawn point; add a Marker2D called Spawn." % name)
	return global_position


func _run_inside_world() -> void:
	var world := (load(WORLD_SCENE) as PackedScene).instantiate() as World
	world.start_level = scene_file_path
	var tree := get_tree()
	tree.root.remove_child(self)
	tree.root.add_child(world)
	tree.current_scene = world
	queue_free()
