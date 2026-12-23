class_name LevelExit
extends Area2D
## When the player touches this, the World switches to `target_level`.

@export_file("*.tscn") var target_level: String
## Name of a Marker2D in the target level to appear at (e.g. "FromLevel2").
## Leave empty to use that level's default spawn.
@export var target_spawn := ""
## Leave on Inherit to use World's default swipe direction.
@export var swipe_direction := World.SwipeDirection.INHERIT


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player") and target_level != "":
		World.of(self).change_level(target_level, target_spawn, swipe_direction)
