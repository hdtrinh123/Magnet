extends Area2D

@onready var gunsprite: Sprite2D= $"frame"
@onready var prompt_label: Label = $Label
@export var grants_state := MagnetAbility.GunState.NONE

var player_in_range: bool = false

func _ready() -> void:
	# Hide the prompt when the game starts
	prompt_label.visible = false
	var events = InputMap.action_get_events("interact")
	if events.size() > 0:
		# Gets the key name (e.g., "E") and strips out "(Physical)" if present
		var key_name = events[0].as_text().replace(" - Physical", "")
		prompt_label.text = key_name

	
	# Already have this gun (e.g. came back to this level)? Show an empty pedestal.
	var gun := _player_gun()
	if gun and gun.state >= grants_state:
		_take_gun_off_pedestal()
		return

	# Connect the Area2D signals via code
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _unhandled_input(event: InputEvent) -> void:
	# Check if the player is inside and pressed the interact button
	if player_in_range and event.is_action_pressed("interact"):
		pickup_item()
		get_viewport().set_input_as_handled()

func _on_body_entered(body: Node2D) -> void:
	# Ensure only the player triggers this (make sure your player is in the "player" group)
	if body.is_in_group("player"):
		player_in_range = true
		prompt_label.visible = true

func _on_body_exited(body: Node2D) -> void:
	if body.is_in_group("player"):
		player_in_range = false
		prompt_label.visible = false

func pickup_item() -> void:
	# --- PUT YOUR CUSTOM LOGIC HERE ---
	print("Item picked up!")
	
	_take_gun_off_pedestal()
	var gun := _player_gun()
	if gun and gun.state < grants_state:
		gun.state = grants_state


## The player's gun (the "magnet ability" node), or null if there's no player.
func _player_gun() -> MagnetAbility:
	var player := get_tree().get_first_node_in_group("player")
	return player.magnet as MagnetAbility if player else null


## Removes the gun from the pedestal and stops the pickup from reacting.
func _take_gun_off_pedestal() -> void:
	gunsprite.queue_free()
	prompt_label.visible = false
	process_mode = Node.PROCESS_MODE_DISABLED
