extends RefCounted
## Blender rig in degrees. Jaw opening is the fifth, independently actuated axis.
const RecoveryPayload := preload("res://scripts/physics/recovery_payload.gd")
const HOME := Vector4(0, 20, -24, 0)
const SPEED := Vector4(60, 46, 68, 95)
const LOWER := Vector4(-78, -60, -118, -165)
const UPPER := Vector4(78, 72, 48, 165)

var active := false
var centering := false
var blocked := false
var command := Vector4.ZERO
var angles := HOME
var joints: Array[Node3D] = []

func bind(root: Node3D, player: AnimationPlayer) -> bool:
	if not joints.is_empty():
		return true
	for prefix in ["Joint1_BaseYaw", "Joint2_ShoulderPitch", "Joint3_ElbowPitch", "Joint4_WristRoll"]:
		var pivot := ROVAssetLoader.find_prefix(root, prefix)
		if pivot == null:
			joints.clear()
			return false
		joints.append(pivot)
	# Keep the actual deployed pose. NLA jaw clips also key all four pivots.
	if is_instance_valid(player):
		player.stop(true)
	angles = Vector4(joints[0].rotation_degrees.y, joints[1].rotation_degrees.x,
		joints[2].rotation_degrees.x, joints[3].rotation_degrees.z)
	return true

func leave() -> void:
	active = false
	command = Vector4.ZERO
	centering = false
	blocked = false

func apply_pose(pose: Vector4) -> void:
	angles = pose
	joints[0].rotation_degrees.y = pose.x
	joints[1].rotation_degrees.x = pose.y
	joints[2].rotation_degrees.x = pose.z
	joints[3].rotation_degrees.z = pose.w

func path_clear(space: PhysicsDirectSpaceState3D, tip: Vector3, exclude: Array[RID]) -> bool:
	var query := PhysicsRayQueryParameters3D.create(joints[0].global_position, tip, 1, exclude)
	query.hit_from_inside = true
	for point in [joints[1].global_position, joints[2].global_position, joints[3].global_position, tip]:
		query.to = point
		if not space.intersect_ray(query).is_empty():
			return false
		query.from = point
	return true

func step(dt: float, body: PhysicsBody3D, anchor: Node3D, load_item: RecoveryPayload) -> void:
	if not active or (not centering and command == Vector4.ZERO):
		return
	var prev := angles
	var target := angles + command * SPEED * dt
	if centering:
		for i in 4:
			target[i] = move_toward(angles[i], HOME[i], SPEED[i] * dt)
	for i in 4:
		target[i] = clampf(target[i], LOWER[i], UPPER[i])
	# Keep the forearm clear of the chassis when folding it under the mount.
	target.z = clampf(target.z, -106.0 - target.y, 89.0 - target.y)
	var old_tip := anchor.global_position
	var space := body.get_world_3d().direct_space_state
	var exclude: Array[RID] = [body.get_rid()]
	if is_instance_valid(load_item):
		exclude.append(load_item.get_rid())
	apply_pose(target)
	var tip := anchor.global_position
	blocked = not path_clear(space, tip, exclude)
	if not blocked and old_tip.distance_squared_to(tip) > 1.0e-10:
		blocked = not space.intersect_ray(PhysicsRayQueryParameters3D.create(old_tip, tip, 1, exclude)).is_empty()
	if not blocked and is_instance_valid(load_item) and not is_equal_approx(prev.w, angles.w):
		blocked = not load_item.try_roll(anchor.global_basis.z.normalized(), deg_to_rad(angles.w - prev.w))
	if blocked:
		apply_pose(prev)
	if blocked or angles.is_equal_approx(HOME):
		centering = false
