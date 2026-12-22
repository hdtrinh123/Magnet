@tool
class_name Level
extends Node2D
## Put this on the root node of every level scene (levelpreset.tscn already
## has it). Levels don't contain the player: the World loads them and places
## the player at a spawn point.
##
## Spawn points are Marker2D nodes anywhere in the level. A marker is where the
## player's FEET go, so place it on the ground (or in the air to drop in). In
## the editor every marker shows an outline of the player's collider:
## green = default spawn, yellow = other spawns (LevelExit "Target Spawn"),
## blue = checkpoints.
##
## Press F6 with a level open to play it: it starts the World with this level.

const WORLD_SCENE := "res://world.tscn"
const PLAYER_SCENE := "res://player/player.tscn"

## Where the player appears when entering this level without a named spawn.
## If empty, a Marker2D called "Spawn" is used.
@export var default_spawn: Marker2D
## Falling below this height (px) respawns the player.
@export var kill_y := 1000.0


func _ready() -> void:
	if Engine.is_editor_hint():
		var overlay := SpawnOverlay.new()
		overlay.level = self
		add_child(overlay, false, Node.INTERNAL_MODE_BACK)
		return
	# Run on its own (F6)? Start the World around this level instead.
	if get_tree().current_scene == self:
		_run_inside_world.call_deferred()


## Feet position of the Marker2D named `spawn_name` anywhere in this level, or
## of the default spawn when the name is empty or not found.
func get_spawn_position(spawn_name := "") -> Vector2:
	if spawn_name != "":
		var named := find_child(spawn_name, true, false) as Node2D
		if named:
			return named.global_position
		push_warning("Level '%s': no spawn named '%s', using the default." % [name, spawn_name])
	var spawn := _default_spawn_node()
	if spawn:
		return spawn.global_position
	push_warning("Level '%s': no spawn point; add a Marker2D called Spawn." % name)
	return global_position


func _default_spawn_node() -> Node2D:
	return default_spawn if default_spawn else find_child("Spawn", true, false) as Node2D


func _run_inside_world() -> void:
	var world := (load(WORLD_SCENE) as PackedScene).instantiate() as World
	world.start_level = scene_file_path
	var tree := get_tree()
	tree.root.remove_child(self)
	tree.root.add_child(world)
	tree.current_scene = world
	queue_free()


## The player's collider as a rectangle relative to its feet, read from the
## player scene so the outline matches if the collider changes.
static var _player_box_cache := Rect2()

static func player_box() -> Rect2:
	if _player_box_cache.has_area():
		return _player_box_cache
	var box := Rect2(-3, -11, 6, 11)  # fallback
	var scene := load(PLAYER_SCENE) as PackedScene
	if scene:
		var state := scene.get_state()
		for i in state.get_node_count():
			if state.get_node_name(i) != "CollisionShape2D" or str(state.get_node_path(i, true)) != ".":
				continue
			var pos := Vector2.ZERO
			var shape: Shape2D = null
			for p in state.get_node_property_count(i):
				match state.get_node_property_name(i, p):
					"position": pos = state.get_node_property_value(i, p)
					"shape": shape = state.get_node_property_value(i, p)
			if shape:
				var r := shape.get_rect()
				r.position += pos
				r.position.y -= r.end.y  # make the bottom edge sit at y = 0 (the feet)
				box = r
			break
	_player_box_cache = box
	return box


## Editor-only overlay drawn on top of the level showing where the player will
## stand at each spawn point and checkpoint. Not saved into the scene.
class SpawnOverlay extends Node2D:
	var level: Level

	func _ready() -> void:
		z_index = RenderingServer.CANVAS_ITEM_Z_MAX
		z_as_relative = false

	func _process(_delta: float) -> void:
		queue_redraw()

	func _draw() -> void:
		var box := Level.player_box()
		var default_node := level._default_spawn_node()
		for marker in level.find_children("*", "Marker2D", true, false):
			var color := Color(0.3, 1, 0.4) if marker == default_node else Color(1, 0.85, 0.2)
			_draw_player_at(to_local(marker.global_position), box, color, marker.name)
		for node in level.find_children("*", "Area2D", true, false):
			if node is Checkpoint:
				_draw_player_at(to_local(node.global_position), box, Color(0.35, 0.65, 1), node.name)

	func _draw_player_at(feet: Vector2, box: Rect2, color: Color, label: String) -> void:
		var r := Rect2(feet + box.position, box.size)
		var fill := color
		fill.a = 0.2
		draw_rect(r, fill)
		draw_rect(r, color, false, 0.5)
		draw_line(feet + Vector2(-4, 0), feet + Vector2(4, 0), color, 0.5)
		draw_string(ThemeDB.fallback_font, r.position + Vector2(0, -1.5), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 5, color)
