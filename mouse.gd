extends Control

func _ready():
	# Hide the default OS cursor
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN

func _process(_delta):
	# Move the node to the mouse and offset by half its size to center it
	global_position = get_global_mouse_position() - (size / 2.0)
