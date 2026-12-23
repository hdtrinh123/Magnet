extends Area2D

enum AxisMode { UP_AND_DOWN, LEFT_AND_RIGHT }

@export var axis_mode: AxisMode = AxisMode.UP_AND_DOWN
@export var particle_speed: float = 120.0
## 1.0 stops dead-center; 1.25 goes 25% past the center
@export var center_overshoot: float = 1.25

@onready var collider: CollisionShape2D = $CollisionShape2D
@onready var particles_a: GPUParticles2D = $GPUParticles2D
var particles_b: GPUParticles2D

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	# Create a second emitter for the opposite edge
	particles_b = particles_a.duplicate()
	add_child(particles_b)
	
	configure_dual_edge_particles()
	
func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("mag_body"):
		# Deferred: moving the body inside a physics callback is unreliable.
		body.call_deferred("respawn")

func configure_dual_edge_particles() -> void:
	var rect := collider.shape as RectangleShape2D
	if not rect:
		push_warning("Collider does not use a RectangleShape2D.")
		return

	# 1. Counteract weird parent scaling so particles aren't stretched
	for p in [particles_a, particles_b]:
		p.global_scale = Vector2.ONE
		p.global_position = collider.global_position
		p.global_rotation = collider.global_rotation

	# 2. Get true half-extents in world space
	var true_half_size: Vector2 = (rect.size * 0.5) * collider.global_scale.abs()

	# 3. Grab and duplicate your existing material so all gradients & curves stay intact
	var base_mat := particles_a.process_material as ParticleProcessMaterial
	if not base_mat:
		base_mat = ParticleProcessMaterial.new()

	var mat_a := base_mat.duplicate() as ParticleProcessMaterial
	mat_a.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	mat_a.gravity = Vector3.ZERO
	mat_a.spread = 0.0
	mat_a.initial_velocity_min = particle_speed
	mat_a.initial_velocity_max = particle_speed

	var travel_distance: float = 0.0

	match axis_mode:
		AxisMode.UP_AND_DOWN:
			# Edge A = Top edge shooting Down
			mat_a.emission_shape_offset = Vector3(0.0, -true_half_size.y, 0.0)
			mat_a.emission_box_extents = Vector3(true_half_size.x, 0.0, 0.0)
			mat_a.direction = Vector3(0.0, 1.0, 0.0)
			travel_distance = true_half_size.y
			
		AxisMode.LEFT_AND_RIGHT:
			# Edge A = Left edge shooting Right
			mat_a.emission_shape_offset = Vector3(-true_half_size.x, 0.0, 0.0)
			mat_a.emission_box_extents = Vector3(0.0, true_half_size.y, 0.0)
			mat_a.direction = Vector3(1.0, 0.0, 0.0)
			travel_distance = true_half_size.x

	# 4. Duplicate material for Edge B and flip the offset & direction
	var mat_b := mat_a.duplicate() as ParticleProcessMaterial
	mat_b.emission_shape_offset = -mat_a.emission_shape_offset
	mat_b.direction = -mat_a.direction

	particles_a.process_material = mat_a
	particles_b.process_material = mat_b

	# 5. Set lifetime with center overshoot & automatic turbulence compensation
	if particle_speed > 0.0:
		var turbulence_factor: float = 1.0
		if mat_a.turbulence_enabled:
			var avg_influence: float = (mat_a.turbulence_influence_min + mat_a.turbulence_influence_max) * 0.5
			turbulence_factor += avg_influence * 0.5

		var exact_lifetime: float = (travel_distance * center_overshoot * turbulence_factor ) / particle_speed
		particles_a.lifetime = max(exact_lifetime, 0.05)
		particles_b.lifetime = max(exact_lifetime, 0.05)
