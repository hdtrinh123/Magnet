class_name KillZone
extends Area2D
## When the player touches this (spikes, pits, lasers...), they respawn.


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		# Deferred: moving the player inside a physics callback is unreliable.
		World.of(self).respawn.call_deferred()
