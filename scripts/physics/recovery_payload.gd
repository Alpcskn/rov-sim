extends CharacterBody3D
## A sample stays in world coordinates. Both jaw travel and sinking sweep the actual load.
const CLOSE_SECONDS := 0.32
const MAX_GRIP_GAP := 0.135
var handle := Vector3.ZERO
var _holder: PhysicsBody3D
var _sinking := false
var _closing := 0.0
var _initial_gap := Vector3.ZERO

func grip_point() -> Vector3:
	return global_transform * handle

func begin_grasp(rov: PhysicsBody3D, tip: Vector3) -> void:
	_clear_holder()
	_holder = rov
	add_collision_exception_with(rov)
	rov.add_collision_exception_with(self)
	_sinking = false
	velocity = Vector3.ZERO
	_initial_gap = grip_point() - tip
	_closing = 0.0

func _clear_holder() -> void:
	if is_instance_valid(_holder):
		remove_collision_exception_with(_holder)
		_holder.remove_collision_exception_with(self)
	_holder = null

func reset_load() -> void:
	_clear_holder()
	_sinking = false
	velocity = Vector3.ZERO

# Rotate about the actual handle, testing the whole box before moving it.
func try_roll(axis: Vector3, angle: float) -> bool:
	var cs := get_meta("col_shape", null) as CollisionShape3D
	if not is_instance_valid(cs) or not is_instance_valid(_holder):
		return false
	var rotated := Basis(axis, angle) * global_basis
	var pose := Transform3D(rotated, grip_point() - rotated * handle)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = cs.shape
	query.transform = pose * cs.transform
	query.exclude = [get_rid(), _holder.get_rid()]
	query.collision_mask = collision_mask
	if not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
		return false
	global_transform = pose
	return true

func follow_jaws(tip: Vector3, dt: float) -> bool:
	_closing = minf(1.0, _closing + dt / CLOSE_SECONDS)
	var desired := tip + _initial_gap * (1.0 - smoothstep(0.0, 1.0, _closing))
	var motion := desired - grip_point()
	if motion.length_squared() > 1.0e-10:
		move_and_collide(motion.limit_length(3.5 * dt), false, 0.001)
	# If the vehicle pulls a held item against a solid wall, let the grip slip.
	return grip_point().distance_to(desired) < 0.095

func release_load(v: Vector3, delivered: bool = false) -> void:
	_clear_holder()
	_sinking = not delivered
	velocity = Vector3.ZERO if delivered else v.limit_length(2.5)

func _physics_process(dt: float) -> void:
	if not _sinking or not is_inside_tree():
		return
	# Added water mass and quadratic vertical drag. Light samples settle more slowly.
	var mass_kg := maxf(0.05, float(get_meta("submerged_mass_kg", 0.5)))
	var accel := 9.81 * mass_kg / (mass_kg + 1.1)
	var terminal := clampf(sqrt(mass_kg * 1.55), 0.48, 1.5)
	velocity.x *= exp(-2.6 * dt)
	velocity.z *= exp(-2.6 * dt)
	velocity.y -= accel * (1.0 + velocity.y * absf(velocity.y) / (terminal * terminal)) * dt
	var hit := move_and_collide(velocity * dt, false, 0.001)
	if hit != null:
		var normal := hit.get_normal()
		velocity = velocity.slide(normal)
		if normal.y > 0.6:
			velocity *= exp(-11.0 * dt)
		var slide := hit.get_remainder().slide(normal)
		if slide.length_squared() > 1.0e-9:
			move_and_collide(slide, false, 0.001)
