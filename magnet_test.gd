extends Node2D
## Test level helper: R restarts, falling into the pit respawns you.

@export var player: CharacterBody2D
@export var spawn: Marker2D
@export var kill_y := 320.0


func _ready() -> void:
	_respawn()


func _physics_process(_delta: float) -> void:
	if Input.is_physical_key_pressed(KEY_R) or player.global_position.y > kill_y:
		_respawn()


func _respawn() -> void:
	player.global_position = spawn.global_position
	player.velocity = Vector2.ZERO
	var magnet := player.get_node("magnet ability")
	magnet.player_polarity = MagnetObject.Polarity.NORTH
	magnet.set_magnet_on(false)
