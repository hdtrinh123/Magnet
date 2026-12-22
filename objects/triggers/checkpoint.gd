class_name Checkpoint
extends Area2D
## When the player touches this, respawns happen here until the next
## checkpoint or level change. The player respawns at this node's position.


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		World.of(self).set_respawn(global_position)
