class_name TetherSim
extends Node3D

## Hybrid XPBD + FTL Free-Roaming Subsea Umbilical Tether Simulator (v6):
##   - 3 selectable physics modes: REALISTIC (full collision & wrap), SIMPLIFIED (current & length), OFF (AUV)
##   - Split physics stepping (step_physics at fixed 60 Hz) from render mesh update (rebuild_mesh in _process)
##   - Hybrid XPBD (2 iters) + O(N) single-pass Forward/Backward FTL inextensibility clamping (stretch <= 1.01x)
##   - Explicit velocity buffer (_vel) decoupled from collision depenetration (zero phantom whip bursts)
##   - Friction-limited payout and unilateral load along the contact route.
##   - Strength and overload failure for a coupled vehicle in realistic mode.
##   - Anti-tunneling swept-midpoint ray + CapsuleShape3D segment rest-info with symmetric (1-t, t) push
##   - Adaptive segment lengths (_seg_lens, MAX_NODES = 220): 0.35 m near ROV/contacts, 0.85..1.20+ m open drop
##   - Preallocated ArrayMesh tube rendering (fast, zero per-vertex ImmediateMesh calls)

const TETHER_SUSPENDED: bool = false

enum PhysicsMode {
	REALISTIC = 0,
	SIMPLIFIED = 1,
	OFF = 2,
}

const TARGET_SEG_LEN_M: float = 0.35
const FIRST_SEG_MIN_M: float = 0.10
const ABYSS_SEG_TARGET_M: float = 1.05
const ABYSS_SEG_MAX_M: float = 1.20
const NEAR_ROV_HIGH_RES_M: float = 60.0
const MIN_NODES: int = 12
const MAX_NODES: int = 220
const TUBE_SIDES: int = 6

const CABLE_RADIUS_M: float = 0.014
const CABLE_DIAMETER_M: float = 0.012
const PUSH_OFFSET_M: float = 0.020
const MAX_SINGLE_PUSH_M: float = 0.22
const CABLE_MASS_PER_M: float = 0.16
const MAX_NODE_VEL: float = 3.2

const CD_TANGENTIAL: float = 0.04
const CD_NORMAL: float = 1.20
const SURFACE_FRICTION: float = 0.45
# Gameplay ratings in newtons. A neutral aramid line has the same trim as standard.
const CABLES := {
	"neutral": ["Standart", 1050.0, "Nötr"],
	"floating_yellow": ["Yüzer", 800.0, "+8 g/m"],
	"armored_heavy": ["Zırhlı", 2000.0, "−18 g/m"],
	"aramid": ["Aramid Pro", 6000.0, "Nötr"],
}
const LINE_STIFFNESS := 6200.0
const LOCK_ANGLE := 1.55
const RELEASE_ANGLE := 0.65
var drum_locked := false
var broken := false
var load_n := 0.0
var _release_timer := 0.0

static func cable_label(kind: String) -> String:
	var spec: Array = CABLES.get(kind, CABLES.neutral)
	return "%s  ·  %d N  ·  %s" % spec

const SUBSTEPS: int = 3
const XPBD_ITERS: int = 2
const DIST_COMPLIANCE: float = 1.5e-5
const BEND_COMPLIANCE: float = 0.055

const PAYOUT_MAX_SPEED_MPS: float = 6.0
const MANUAL_REEL_SPEED_MPS: float = 2.4
const BROADPHASE_GROUP_SIZE: int = 10
const WRAP_ALERT_ANGLE_RAD: float = 0.55

var physics_mode: int = PhysicsMode.REALISTIC
var anchor_world: Vector3 = Vector3(0.0, -1.66, 1.82)
var max_tether_length: float = 68.0
var slack_length: float = 4.0
var seg_len: float = TARGET_SEG_LEN_M
var tether_enabled: bool = true
var auto_payout_enabled: bool = true

# Faz 5: Moving-anchor (Kemi USV Mothership) & Two-Way Coupled Towing
var moving_anchor_enabled: bool = false
var last_anchor_pull_force: Vector3 = Vector3.ZERO
var is_dragging_anchor: bool = false
var anchor_velocity: Vector3 = Vector3.ZERO

# Exposed telemetry / backward-compatibility properties
var snag_node_idx: int = -1
var snag_world_pos: Vector3 = Vector3.ZERO
var wrap_active: bool = false
var last_tension_ratio: float = 0.0
var last_contact_count: int = 0
var last_poly_length_m: float = 0.0
var last_wrap_angle_rad: float = 0.0
var last_wrap_pos: Vector3 = Vector3.ZERO
var last_reeling_in: bool = false
var last_force: Vector3 = Vector3.ZERO
var last_drag_force: Vector3 = Vector3.ZERO

var _points: PackedVector3Array = PackedVector3Array()
var _substep_start: PackedVector3Array = PackedVector3Array()
var _post_constraint: PackedVector3Array = PackedVector3Array()
var _vel: PackedVector3Array = PackedVector3Array()
var _seg_lens: PackedFloat32Array = PackedFloat32Array()
var _contact_frames: PackedInt32Array = PackedInt32Array()
var _contact_normals: PackedVector3Array = PackedVector3Array()
var _hit_flags: PackedByteArray = PackedByteArray()
var _lambda_dist: PackedFloat32Array = PackedFloat32Array()
var _lambda_bend: PackedFloat32Array = PackedFloat32Array()

var _probe_sphere: SphereShape3D
var _probe_capsule: CapsuleShape3D
var _broadphase_box: BoxShape3D
var _mesh_instance: MeshInstance3D
var _array_mesh: ArrayMesh
var _mat: StandardMaterial3D
var _float_nodes: Array[MeshInstance3D] = []
var _snag_marker: MeshInstance3D

# Preallocated ArrayMesh buffers (resized only when node count changes)
var _verts: PackedVector3Array = PackedVector3Array()
var _normals: PackedVector3Array = PackedVector3Array()
var _indices: PackedInt32Array = PackedInt32Array()
var _cached_index_n: int = 0
var _last_tether_type: String = "neutral"
var _last_rov_lug: Vector3 = Vector3.ZERO


func _ready() -> void:
	_probe_sphere = SphereShape3D.new()
	_probe_sphere.radius = CABLE_RADIUS_M
	_probe_capsule = CapsuleShape3D.new()
	_probe_capsule.radius = CABLE_RADIUS_M
	_probe_capsule.height = 0.10
	_broadphase_box = BoxShape3D.new()

	_array_mesh = ArrayMesh.new()
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(0.22, 0.24, 0.26, 1.0)
	_mat.roughness = 0.42
	_mat.metallic = 0.22

	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.mesh = _array_mesh
	_mesh_instance.material_override = _mat
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh_instance)

	# Compact crimson-red & charcoal buoyancy float sleeves
	var fl_mat := PBRMaterials.get_hazard_stripe(Color(0.78, 0.16, 0.20), Color(0.22, 0.24, 0.26), 3.0)
	var fl_mesh := CylinderMesh.new()
	fl_mesh.top_radius = 0.012
	fl_mesh.bottom_radius = 0.012
	fl_mesh.height = 0.038
	fl_mesh.radial_segments = 10
	for _i in range(6):
		var fm := MeshInstance3D.new()
		fm.mesh = fl_mesh
		fm.material_override = fl_mat
		fm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(fm)
		_float_nodes.append(fm)

	# Subtle high-tension / tight-wrap indicator ring at the sharpest obstacle bend
	_snag_marker = MeshInstance3D.new()
	var smesh := TorusMesh.new()
	smesh.inner_radius = 0.024
	smesh.outer_radius = 0.044
	_snag_marker.mesh = smesh
	_snag_marker.material_override = PBRMaterials.get_emissive_led(Color(0.98, 0.24, 0.18), 2.2)
	_snag_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_snag_marker.visible = false
	add_child(_snag_marker)

	reset_chain(anchor_world, anchor_world + Vector3(0.0, -1.0, -1.0))

	if TETHER_SUSPENDED:
		tether_enabled = false
		_set_visuals_visible(false)


func get_node_count() -> int:
	return _points.size()


func get_node_positions() -> PackedVector3Array:
	return _points


func get_segment_lengths() -> PackedFloat32Array:
	return _seg_lens


func get_last_tension_force() -> Vector3:
	return last_force


func get_polyline_length() -> float:
	var n: int = _points.size()
	var total: float = 0.0
	for i in range(n - 1):
		total += _points[i].distance_to(_points[i + 1])
	return total


func get_rest_length_sum() -> float:
	var total: float = 0.0
	for i in range(_seg_lens.size()):
		total += _seg_lens[i]
	return total


func configure_for_site(surface_pt: Vector3, max_len_m: float, rov_lug_pt: Vector3 = Vector3.INF) -> void:
	max_tether_length = maxf(2.0, max_len_m)
	var target_lug: Vector3 = rov_lug_pt if rov_lug_pt.is_finite() else (surface_pt + Vector3(0.0, -1.0, -1.0))
	reset_chain(surface_pt, target_lug)


func reset_tether(surface_pt: Vector3, rov_lug_pt: Vector3) -> void:
	reset_chain(surface_pt, rov_lug_pt)


func shift_all_points(delta_shift: Vector3) -> void:
	## Floating-origin support for infinite open sea: shifts all chain coordinates by -delta_shift cleanly.
	if delta_shift.length_squared() < 1e-12:
		return
	anchor_world -= delta_shift
	_last_rov_lug -= delta_shift
	for i in range(_points.size()):
		_points[i] -= delta_shift
	for i in range(_substep_start.size()):
		_substep_start[i] -= delta_shift
	for i in range(_post_constraint.size()):
		_post_constraint[i] -= delta_shift
	if wrap_active:
		snag_world_pos -= delta_shift
	if last_contact_count > 0:
		last_wrap_pos -= delta_shift


func set_dynamic_anchor(new_anchor_world: Vector3, anchor_vel: Vector3 = Vector3.ZERO) -> void:
	## Smoothly updates the moving surface winch anchor without resetting the chain on moderate motion.
	anchor_world = new_anchor_world
	anchor_velocity = anchor_vel
	if not _points.is_empty():
		if _points[0].distance_to(new_anchor_world) <= 6.0:
			_points[0] = new_anchor_world
			if not _vel.is_empty():
				_vel[0] = anchor_vel


func _set_visuals_visible(vis: bool) -> void:
	if _mesh_instance != null:
		_mesh_instance.visible = vis
	for fm in _float_nodes:
		if fm != null:
			fm.visible = vis
	if not vis and _snag_marker != null:
		_snag_marker.visible = false


func _resize_buffers(n: int) -> void:
	_points.resize(n)
	_substep_start.resize(n)
	_post_constraint.resize(n)
	_vel.resize(n)
	_seg_lens.resize(maxi(1, n - 1))
	_contact_frames.resize(n)
	_contact_normals.resize(n)
	_hit_flags.resize(n)
	_lambda_dist.resize(maxi(1, n - 1))
	_lambda_bend.resize(maxi(1, n - 2))


func _sync_aux_arrays(n: int) -> void:
	_substep_start.resize(n)
	_post_constraint.resize(n)
	_hit_flags.resize(n)
	_hit_flags.fill(0)
	_lambda_dist.resize(maxi(1, n - 1))
	_lambda_bend.resize(maxi(1, n - 2))


func _insert_node_at(idx: int, pos: Vector3, vel: Vector3, len_before: float, len_after: float) -> void:
	_points.insert(idx, pos)
	_vel.insert(idx, vel)
	_contact_frames.insert(idx, 0)
	_contact_normals.insert(idx, Vector3.UP)
	_seg_lens[idx - 1] = len_before
	_seg_lens.insert(idx, len_after)


func _remove_node_at(idx: int) -> void:
	if _points.size() <= MIN_NODES or idx <= 0 or idx >= _points.size() - 1:
		return
	var merged_len: float = _seg_lens[idx - 1] + _seg_lens[idx]
	_points.remove_at(idx)
	_vel.remove_at(idx)
	_contact_frames.remove_at(idx)
	_contact_normals.remove_at(idx)
	_seg_lens.remove_at(idx)
	_seg_lens[idx - 1] = merged_len


func _coarsen_far_open_segment_if_needed(target_total_len: float) -> bool:
	var n: int = _points.size()
	if n <= MIN_NODES + 4:
		return false
	var rov_pos: Vector3 = _points[n - 1]
	# Compute upper cap for open-water drop segments so even 390 m fits cleanly inside MAX_NODES=220
	var high_res_budget_m: float = minf(NEAR_ROV_HIGH_RES_M, target_total_len * 0.45)
	var est_open_m: float = maxf(0.0, target_total_len - high_res_budget_m)
	var dynamic_open_cap: float = maxf(ABYSS_SEG_MAX_M, est_open_m / float(maxi(1, MAX_NODES - 80)))
	dynamic_open_cap = minf(dynamic_open_cap, 3.2)

	var best_idx: int = -1
	var best_pair_len: float = dynamic_open_cap + 1e-4
	var dist_from_rov: float = 0.0
	for i in range(n - 2, 1, -1):
		dist_from_rov += _seg_lens[i]
		if dist_from_rov < minf(NEAR_ROV_HIGH_RES_M, target_total_len * 0.35):
			continue
		if _contact_frames[i] > 0 or _contact_frames[i - 1] > 0 or _contact_frames[i + 1] > 0:
			continue
		if _points[i].distance_to(rov_pos) < 18.0:
			continue
		var pair_len: float = _seg_lens[i - 1] + _seg_lens[i]
		if pair_len <= dynamic_open_cap and pair_len < best_pair_len:
			best_pair_len = pair_len
			best_idx = i
	if best_idx > 0:
		_remove_node_at(best_idx)
		return true
	return false


func _apply_drum_delta_len(delta_m: float) -> void:
	# Strictly mutates first_seg_len at the winch drum (index 0) and spawns/removes nodes locally.
	# Never scales or disturbs downstream underwater segment rest lengths!
	if _seg_lens.is_empty() or absf(delta_m) < 1e-7:
		return

	if delta_m > 0.0:
		_seg_lens[0] += delta_m
		var safety: int = 0
		while _seg_lens[0] > TARGET_SEG_LEN_M + FIRST_SEG_MIN_M and safety < 24:
			safety += 1
			if _points.size() >= MAX_NODES:
				if not _coarsen_far_open_segment_if_needed(get_rest_length_sum()):
					# Fallback when all slots exhausted: grow first segment slightly so sum matches slack
					break
			var old_l0: float = _seg_lens[0]
			var rem_l0: float = old_l0 - TARGET_SEG_LEN_M
			var frac: float = clampf(rem_l0 / maxf(1e-5, old_l0), 0.05, 0.95)
			var np: Vector3 = _points[0].lerp(_points[1], frac)
			var nv: Vector3 = _vel[0].lerp(_vel[1], frac)
			_insert_node_at(1, np, nv, rem_l0, TARGET_SEG_LEN_M)
		# Guarantee exact conservation of rest length sum == slack_length
		if _seg_lens[0] > TARGET_SEG_LEN_M and _points.size() < MAX_NODES:
			# Allow first_seg_len to stay in [FIRST_SEG_MIN_M, TARGET_SEG_LEN_M + FIRST_SEG_MIN_M]
			pass
	else:
		var remain_to_cut: float = -delta_m
		var safety_r: int = 0
		while remain_to_cut > 1e-6 and safety_r < 24:
			safety_r += 1
			if _seg_lens[0] - remain_to_cut >= FIRST_SEG_MIN_M:
				_seg_lens[0] -= remain_to_cut
				break
			if _points.size() <= MIN_NODES:
				# Keep the minimum sampling resolution even for a very short line.
				_seg_lens.fill(slack_length / float(_seg_lens.size()))
				break
			remain_to_cut -= (_seg_lens[0] - FIRST_SEG_MIN_M)
			_seg_lens[0] = FIRST_SEG_MIN_M
			_remove_node_at(1)

	var n: int = _points.size()
	_sync_aux_arrays(n)
	# Report near-ROV segment resolution for telemetry
	seg_len = _compute_near_rov_seg_len()


func _compute_near_rov_seg_len() -> float:
	if _seg_lens.is_empty():
		return TARGET_SEG_LEN_M
	var cnt: int = mini(5, _seg_lens.size())
	var s: float = 0.0
	for k in range(cnt):
		s += _seg_lens[_seg_lens.size() - 1 - k]
	return s / float(cnt)


func _build_adaptive_segment_lengths(total_len: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if total_len <= float(MAX_NODES - 1) * TARGET_SEG_LEN_M:
		var n_segs: int = clampi(int(ceilf(total_len / TARGET_SEG_LEN_M)), MIN_NODES - 1, MAX_NODES - 1)
		var uniform_l: float = total_len / float(n_segs)
		out.resize(n_segs)
		out.fill(uniform_l)
		return out

	# Deep abyssal adaptive layout: high-res near ROV (0.35 m), coarser open-water upper drop (0.85..1.20+ m)
	var max_segs: int = MAX_NODES - 1
	var near_m: float = minf(NEAR_ROV_HIGH_RES_M, total_len * 0.40)
	var near_segs: int = int(floorf(near_m / TARGET_SEG_LEN_M))
	# Ensure open-water upper section fits comfortably inside remaining budget
	while near_segs > 20:
		var rem_m: float = total_len - float(near_segs) * TARGET_SEG_LEN_M
		var rem_segs: int = max_segs - near_segs
		if rem_segs > 0 and (rem_m / float(rem_segs)) <= ABYSS_SEG_MAX_M:
			break
		near_segs -= 5
		if float(near_segs) * TARGET_SEG_LEN_M < 22.0:
			break

	var far_segs: int = maxi(4, max_segs - near_segs)
	var actual_near_m: float = float(near_segs) * TARGET_SEG_LEN_M
	var far_m: float = maxf(1.0, total_len - actual_near_m)
	var far_ds: float = far_m / float(far_segs)

	out.resize(far_segs + near_segs)
	for i in range(far_segs):
		out[i] = far_ds
	for i in range(near_segs):
		out[far_segs + i] = TARGET_SEG_LEN_M
	return out


func reset_chain(surface_pt: Vector3, rov_lug_pt: Vector3, arena: UnderwaterWorld = null) -> void:
	broken = false
	drum_locked = false
	load_n = 0.0
	_release_timer = 0.0
	anchor_world = surface_pt
	var init_dist: float = surface_pt.distance_to(rov_lug_pt)
	var guide := PackedVector3Array()
	if arena != null and physics_mode == PhysicsMode.REALISTIC:
		guide = arena.initial_line_guide(surface_pt, rov_lug_pt)
	if not guide.is_empty():
		init_dist = surface_pt.distance_to(guide[0]) + guide[0].distance_to(guide[1]) + guide[1].distance_to(rov_lug_pt)
	slack_length = minf(max_tether_length, maxf(0.65, init_dist * 1.04 + 0.25))
	var built_lens: PackedFloat32Array = _build_adaptive_segment_lengths(slack_length)
	var n: int = built_lens.size() + 1
	_resize_buffers(n)
	_seg_lens = built_lens
	_vel.fill(Vector3.ZERO)
	_contact_frames.fill(0)
	_hit_flags.fill(0)
	_lambda_dist.fill(0.0)
	_lambda_bend.fill(0.0)

	var sag_amp: float = clampf((slack_length - init_dist) * 0.50, 0.03, 0.30)
	var lift_arch: float = clampf(init_dist * 0.12, 1.2, 4.2) if init_dist > 8.0 else 0.0
	var cum_len: float = 0.0
	var inv_total: float = 1.0 / maxf(0.001, slack_length)
	for i in range(n):
		if i > 0:
			cum_len += _seg_lens[i - 1]
		var t: float = clampf(cum_len * inv_total, 0.0, 1.0)
		var p: Vector3 = surface_pt.lerp(rov_lug_pt, t)
		if not guide.is_empty():
			var along := t * init_dist
			var first := surface_pt.distance_to(guide[0])
			var second := first + guide[0].distance_to(guide[1])
			if along < first:
				p = surface_pt.move_toward(guide[0], along)
			elif along < second:
				p = guide[0].move_toward(guide[1], along - first)
			else:
				p = guide[1].move_toward(rov_lug_pt, along - second)
		elif lift_arch > 0.05:
			p.y += sin(t * PI) * lift_arch
			p.y = minf(p.y, -0.35)
			p.y = maxf(p.y, UnderwaterWorld.get_seabed_height(p.x, p.z) + 0.65)
		else:
			p.y -= sin(t * PI) * sag_amp
		_points[i] = p
		_substep_start[i] = p
		_post_constraint[i] = p
		_contact_normals[i] = Vector3.UP

	seg_len = _compute_near_rov_seg_len()
	snag_node_idx = -1
	snag_world_pos = Vector3.ZERO
	wrap_active = false
	last_tension_ratio = 0.0
	last_contact_count = 0
	last_poly_length_m = get_polyline_length()
	last_wrap_angle_rad = 0.0
	last_wrap_pos = Vector3.ZERO
	last_reeling_in = false
	last_force = Vector3.ZERO
	last_drag_force = Vector3.ZERO
	last_anchor_pull_force = Vector3.ZERO
	is_dragging_anchor = false
	_last_rov_lug = rov_lug_pt
	if _snag_marker != null:
		_snag_marker.visible = false


# Straight free spans between supports. Sag, local XPBD stretch and waves
# cannot load the vehicle. Keep each pass around the same obstacle in order.
func _contact_route(lug: Vector3) -> Dictionary:
	var support := anchor_world
	var incoming := Vector3.ZERO
	var length := 0.0
	var angle := 0.0
	var sharpest := 0.0
	var peak := Vector3.ZERO
	var contacts := 0
	var last_support := 0
	var end := _points.size() - 1
	for i in range(1, end + 1):
		if i < end and _contact_frames[i] == 0:
			continue
		var pt := lug if i == end else _points[i]
		var span := pt - support
		var ds := span.length()
		if ds < 0.04:
			continue
		var direction := span / ds
		if contacts > 0:
			var bend := incoming.angle_to(direction)
			if bend > 0.025:
				angle += bend
			if bend > sharpest:
				sharpest = bend
				peak = support
		length += ds
		incoming = direction
		if i != end:
			contacts += 1
			last_support = i
			support = pt
	# Friction around a tight bend isolates the free end from any spare line
	# piled up on the drum side. Use the actual remaining material length.
	var tail_excess := lug.distance_to(support)
	for i in range(last_support,end):
		tail_excess -= _seg_lens[i]
	return {"tail_excess": tail_excess, "distance": length, "angle": angle, "peak": peak, "contacts": contacts, "outward": incoming}


func _broken_state(limit: float) -> Dictionary:
	_set_visuals_visible(false)
	wrap_active = false
	last_force = Vector3.ZERO
	last_drag_force = Vector3.ZERO
	last_anchor_pull_force = Vector3.ZERO
	is_dragging_anchor = false
	last_tension_ratio = 0.0
	return {"enabled": true, "broken": true, "break_load_n": load_n, "strength_n": limit,
		"physics_mode": physics_mode, "deployed_m": slack_length, "poly_length_m": last_poly_length_m,
		"tension_force": Vector3.ZERO, "drag_force": Vector3.ZERO, "tension_ratio": 0.0,
		"wrap_active": false, "snag_active": false, "reeling_in": false, "contact_count": 0,
		"anchor_pull_force": Vector3.ZERO, "is_dragging_anchor": false, "max_length_m": max_tether_length}


func step_physics(
	fixed_dt: float,
	rov_lug_world: Vector3,
	water_current: Vector3,
	enabled: bool,
	world_3d: World3D = null,
	exclude_rids: Array[RID] = [],
	world_arena: UnderwaterWorld = null,
	tether_type: String = "neutral",
	manual_reel_in: bool = false,
	vehicle_mass_kg: float = 0.0,
	thrust_world: Vector3 = Vector3.ZERO
) -> Dictionary:
	_last_tether_type = tether_type
	_last_rov_lug = rov_lug_world
	var active: bool = enabled and (physics_mode != PhysicsMode.OFF) and (not TETHER_SUSPENDED)
	tether_enabled = active
	if not active:
		snag_node_idx = -1
		wrap_active = false
		last_tension_ratio = 0.0
		last_contact_count = 0
		last_wrap_angle_rad = 0.0
		last_reeling_in = false
		last_force = Vector3.ZERO
		last_drag_force = Vector3.ZERO
		last_anchor_pull_force = Vector3.ZERO
		is_dragging_anchor = false
		_set_visuals_visible(false)
		return {
			"enabled": false,
			"physics_mode": physics_mode,
			"deployed_m": 0.0,
			"poly_length_m": 0.0,
			"node_count": 0,
			"seg_len_m": TARGET_SEG_LEN_M,
			"tension_force": Vector3.ZERO,
			"drag_force": Vector3.ZERO,
			"tension_ratio": 0.0,
			"wrap_active": false,
			"wrap_angle_rad": 0.0,
			"snag_active": false,
			"snag_world_pos": Vector3.ZERO,
			"contact_count": 0,
			"reeling_in": false,
			"anchor_pull_force": Vector3.ZERO,
			"is_dragging_anchor": false,
			"max_length_m": max_tether_length,
		}

	var strength: float = CABLES.get(tether_type, CABLES.neutral)[1]
	if broken:
		return _broken_state(strength)
	var dt_c: float = clampf(fixed_dt, 0.001, 0.04)
	var needs_reset: bool = _points.size() < MIN_NODES or _seg_lens.size() != _points.size() - 1 or _points[_points.size() - 1].distance_to(rov_lug_world) > 1.70
	if moving_anchor_enabled and not _points.is_empty() and _points[0].distance_to(anchor_world) > 6.0:
		needs_reset = true
	if needs_reset:
		reset_chain(anchor_world, rov_lug_world, world_arena)

	var n_pre: int = _points.size()
	var dist: float = anchor_world.distance_to(rov_lug_world)
	var prev_rov_lug: Vector3 = _points[n_pre - 1]
	var lug_velocity := (rov_lug_world - prev_rov_lug) / dt_c
	var before := _contact_route(rov_lug_world)
	var required: float = maxf(dist, before.distance)
	var separating := lug_velocity.dot(before.outward)
	var old_slack: float = slack_length
	last_reeling_in = manual_reel_in
	if manual_reel_in:
		# Reel free line only, never feed or pull through a support.
		var floor_m := maxf(0.60, required + 0.04)
		slack_length = minf(slack_length, maxf(floor_m, slack_length - MANUAL_REEL_SPEED_MPS * dt_c))
	elif auto_payout_enabled and slack_length < max_tether_length and not drum_locked:
		var needed := required + 0.18 - slack_length
		if needed > 0.0 and (separating > 0.01 or dist > slack_length):
			var rate := PAYOUT_MAX_SPEED_MPS * exp(-SURFACE_FRICTION * maxf(0.0, before.angle - 0.35))
			slack_length = minf(max_tether_length, slack_length + minf(needed, rate * dt_c))

	var delta_slack: float = slack_length - old_slack
	if absf(delta_slack) > 1e-7:
		_apply_drum_delta_len(delta_slack)

	var n: int = _points.size()
	var is_realistic: bool = (physics_mode == PhysicsMode.REALISTIC)

	# Cable buoyancy / material properties
	var buoy_y_acc: float = 0.015
	if tether_type == "floating_yellow":
		buoy_y_acc = 0.46
	elif tether_type == "armored_heavy":
		buoy_y_acc = -0.92

	var rho: float = world_arena.get_water_density_kg_m3() if world_arena != null else 1025.0
	var cur_stations: Array[Vector3] = []
	cur_stations.resize(5)
	for s_i in range(5):
		var s_idx: int = clampi(int(roundf(float(s_i) * 0.25 * float(n - 1))), 0, n - 1)
		cur_stations[s_i] = world_arena.sample_fluid_velocity(_points[s_idx], water_current) if world_arena != null else water_current

	var space: PhysicsDirectSpaceState3D = world_3d.direct_space_state if (is_realistic and world_3d != null) else null
	# Only the short section leaving the fairlead may ignore launch hardware.
	# Further along, the same cable must be able to wrap the cage legs and pier.
	var fairlead_exclude: Array[RID] = exclude_rids
	if space != null and world_arena != null and not world_arena.launch_rig_rids.is_empty():
		fairlead_exclude = exclude_rids.duplicate()
		fairlead_exclude.append_array(world_arena.get_launch_rig_rids())
	var sdt: float = dt_c / float(SUBSTEPS)
	var sdt2: float = sdt * sdt
	var alpha_d: float = DIST_COMPLIANCE / maxf(1e-7, sdt2)
	var alpha_b: float = BEND_COMPLIANCE / maxf(1e-7, sdt2)

	var total_morison_drag := Vector3.ZERO
	_hit_flags.fill(0)

	# 2) Substepped Hybrid XPBD (2 iters) + O(N) Forward/Backward FTL Inextensibility + Explicit _vel
	for sub_i in range(SUBSTEPS):
		var lug_t: float = float(sub_i + 1) / float(SUBSTEPS)
		var sub_lug: Vector3 = prev_rov_lug.lerp(rov_lug_world, lug_t)

		# 2a) Integrate explicit velocity buffer (_vel) with buoyancy & anisotropic Morison drag
		for i in range(1, n - 1):
			var p: Vector3 = _points[i]
			_substep_start[i] = p
			var v_cur: Vector3 = _vel[i]

			var seg_l_avg: float = 0.5 * (_seg_lens[i - 1] + _seg_lens[i])
			var node_mass: float = maxf(0.04, CABLE_MASS_PER_M * seg_l_avg)
			var inv_m_node: float = 1.0 / node_mass
			var area_seg: float = 0.5 * rho * CABLE_DIAMETER_M * seg_l_avg

			var tang: Vector3 = _points[i + 1] - _points[i - 1]
			tang = tang.normalized() if tang.length_squared() > 1e-6 else Vector3.DOWN

			var f_u: float = (float(i) / float(n - 1)) * 4.0
			var st_i: int = mini(3, int(floorf(f_u)))
			var local_cur: Vector3 = cur_stations[st_i].lerp(cur_stations[st_i + 1], f_u - float(st_i))

			var v_rel: Vector3 = local_cur - v_cur
			var v_rel_t: Vector3 = tang * v_rel.dot(tang)
			var v_rel_n: Vector3 = v_rel - v_rel_t
			var k_t: float = area_seg * CD_TANGENTIAL * v_rel_t.length() * inv_m_node
			var k_n: float = area_seg * CD_NORMAL * v_rel_n.length() * inv_m_node
			var dv_t: Vector3 = v_rel_t * (1.0 - exp(-k_t * sdt))
			var dv_n: Vector3 = v_rel_n * (1.0 - exp(-k_n * sdt))

			var v_next: Vector3 = (v_cur * exp(-1.8 * sdt)) + dv_t + dv_n
			var acc_y: float = -4.2 if p.y > 0.0 else buoy_y_acc
			v_next.y += acc_y * sdt
			v_next = v_next.limit_length(MAX_NODE_VEL)

			_vel[i] = v_next
			_points[i] = p + v_next * sdt

			if sub_i == SUBSTEPS - 1:
				var f_cur_only: Vector3 = local_cur * local_cur.length() * (area_seg * 0.85)
				total_morison_drag += f_cur_only.limit_length(1.4)

		_substep_start[0] = anchor_world
		_substep_start[n - 1] = prev_rov_lug if sub_i == 0 else _points[n - 1]
		_points[0] = anchor_world
		_points[n - 1] = sub_lug
		_vel[0] = Vector3.ZERO
		_vel[n - 1] = Vector3.ZERO

		_lambda_dist.fill(0.0)
		_lambda_bend.fill(0.0)

		# 2b) XPBD Soft Bending + 2-Iteration Distance
		for iter_i in range(XPBD_ITERS):
			if iter_i == 0:
				for i in range(2, n - 2):
					if _hit_flags[i] == 0 and _contact_frames[i] == 0:
						var bend_rest: float = _seg_lens[i - 1] + _seg_lens[i]
						var inv_m_b: float = 1.0 / maxf(0.04, CABLE_MASS_PER_M * bend_rest * 0.5)
						_solve_bend_triplet(i, bend_rest, alpha_b, inv_m_b)

			if iter_i % 2 == 0:
				for i in range(n - 1):
					_solve_distance_pair(i, alpha_d)
			else:
				for i in range(n - 2, -1, -1):
					_solve_distance_pair(i, alpha_d)
			_points[0] = anchor_world
			_points[n - 1] = sub_lug

		# 2c) Single-pass Forward (0 -> n-1) & Backward (n-1 -> 0) FTL Inextensibility Clamping (O(N), stretch <= 1.01x!)
		# The long-range clamp assumes a straight path. Let distance constraints
		# distribute tension locally while a support divides the line into spans.
		if last_contact_count == 0 and _hit_flags.find(1) < 0:
			_solve_ftl_inextensibility(anchor_world, sub_lug)
		# Constrain the velocity of existing contact points, not just their free
		# motion. A long taut tail must not pull a corner through the support.
		if space != null:
			for i in range(1, n - 1):
				var shift := _points[i] - _substep_start[i]
				if _hit_flags[i] or _contact_frames[i] > 0:
					var normal := _contact_normals[i]
					shift -= normal * minf(0.0, normal.dot(shift))
				# Even on the first free frame after contact, a distance correction
				# must not jump to the opposite side of a post.
				_points[i] = _substep_start[i] + shift.limit_length(PAYOUT_MAX_SPEED_MPS * sdt)

		# Snapshot post-constraint (pre-collision!) positions so collision depenetration NEVER feeds _vel!
		for i in range(1, n - 1):
			_post_constraint[i] = _points[i]

		# Update _vel gently from constraint displacement ONLY (excludes collision jumps!)
		var inv_sdt: float = 0.35 / maxf(1e-4, sdt)
		for i in range(1, n - 1):
			var p_pred: Vector3 = _substep_start[i] + _vel[i] * sdt
			var corr_v: Vector3 = (_post_constraint[i] - p_pred) * inv_sdt
			_vel[i] = (_vel[i] + corr_v.limit_length(MAX_NODE_VEL)).limit_length(MAX_NODE_VEL)

		# 2d) Water Surface & Seabed Analytical Safety Clamp + Anti-Tunneling Collision Projection
		for i in range(1, n - 1):
			if _points[i].y > 0.08:
				_points[i].y = 0.08
				if _vel[i].y > 0.0:
					_vel[i].y = 0.0
			var floor_y: float = UnderwaterWorld.get_seabed_height(_points[i].x, _points[i].z) + 0.035
			if _points[i].y < floor_y:
				_points[i].y = floor_y
				if _vel[i].y < 0.0:
					_vel[i].y = 0.0
				_vel[i].x *= (1.0 - SURFACE_FRICTION * 0.25)
				_vel[i].z *= (1.0 - SURFACE_FRICTION * 0.25)

		if space != null:
			# End on contact projection. A final distance-only solve used to pull
			# corrected links straight back through narrow beams.
			_project_obstacle_collisions_broadphase(space, exclude_rids, fairlead_exclude, sub_i == SUBSTEPS - 1)

	_points[0] = anchor_world
	_points[n - 1] = rov_lug_world

	# 3) Keep contacts across small alternating projection gaps, never freeze nodes.
	for i in range(1, n - 1):
		if is_realistic and _hit_flags[i] == 1:
			_contact_frames[i] = 5
		elif _contact_frames[i] == 1 and space != null:
			# Projection leaves a gap slightly larger than the physical radius.
			# Verify the old support before dropping a whole arc in one frame.
			var skip := fairlead_exclude if i <= 3 and _points[i].distance_to(anchor_world) < 0.36 else exclude_rids
			var probe := PhysicsRayQueryParameters3D.create(_points[i], _points[i] - _contact_normals[i]*0.055, 1, skip)
			_contact_frames[i] = 4 if not space.intersect_ray(probe).is_empty() else 0
		else:
			_contact_frames[i] = maxi(0, _contact_frames[i] - 1) if is_realistic else 0
	var route := _contact_route(rov_lug_world)
	var contact_cnt: int = route.contacts
	var wrap_angle_sum: float = route.angle
	var routed_m: float = maxf(route.distance, dist)
	last_contact_count = contact_cnt
	last_wrap_angle_rad = wrap_angle_sum
	last_wrap_pos = route.peak
	var poly_len := get_polyline_length()
	last_poly_length_m = poly_len
	# A tight turn isolates the vehicle from the drum. Hysteresis allows the
	# line to slip again after a reverse manoeuvre, without ratcheting out.
	if is_realistic and wrap_angle_sum >= LOCK_ANGLE and routed_m - dist > 0.09:
		drum_locked = true
		_release_timer = 0.14
	elif wrap_angle_sum < RELEASE_ANGLE or routed_m - dist < 0.035:
		_release_timer = maxf(0.0, _release_timer - dt_c)
		if _release_timer <= 0.0 or not is_realistic:
			drum_locked = false

	# 4) One-sided spring and damper. Only a tightening span can cause an
	# impact. Limit unloading velocity to keep the line from slingshotting
	# the ROV back when the pilot lets go of the controls.
	var outward: Vector3 = route.outward
	var speed := lug_velocity.dot(outward)
	var excess := routed_m - slack_length
	if drum_locked and contact_cnt > 0:
		excess = maxf(excess,route.tail_excess - 0.025)
	var hard_stop := drum_locked or not auto_payout_enabled or manual_reel_in or slack_length >= max_tether_length - 0.001
	var bearing := is_realistic and wrap_angle_sum > WRAP_ALERT_ANGLE_RAD
	load_n = 0.0
	if excess > 0.0 and (hard_stop or bearing):
		# With a prescribed endpoint (no body), report reaction without failure.
		var mass := vehicle_mass_kg if vehicle_mass_kg > 0.0 else 15.0
		var impedance := sqrt(LINE_STIFFNESS * mass)
		var elastic := LINE_STIFFNESS * minf(excess, 0.10)
		var shock := elastic + impedance * maxf(0.0, speed)
		if is_realistic and vehicle_mass_kg > 0.0 and shock > strength:
			load_n = shock
			broken = true
			return _broken_state(strength)
		var reaction := shock if speed >= 0.0 else maxf(0.0, elastic + 1.6 * impedance * speed)
		var outward_thrust := maxf(0.0, thrust_world.dot(outward))
		load_n = minf(reaction, maxf(0.0, outward_thrust + (speed + minf(0.045, excess * 2.0)) * mass / dt_c))
		load_n = minf(load_n, strength)
	var tension_force := -outward * load_n
	var tension_ratio := load_n / strength

	# 4b) Faz 5 Moving-Anchor Two-Way Coupled Towing (ROV <-> Kemi USV Mothership)
	last_anchor_pull_force = Vector3.ZERO
	is_dragging_anchor = false
	if moving_anchor_enabled and (dist >= max_tether_length * 0.94 or poly_len >= max_tether_length * 0.98):
		var anchor_to_rov: Vector3 = rov_lug_world - anchor_world
		if anchor_to_rov.length_squared() > 1e-6:
			var dir_anchor_to_rov: Vector3 = anchor_to_rov.normalized()
			var overshoot_m: float = maxf(0.0, maxf(dist - max_tether_length * 0.95, poly_len - max_tether_length * 0.98))
			var v_rel_out: float = maxf(0.0, (lug_velocity - anchor_velocity).dot(dir_anchor_to_rov))
			if overshoot_m > 0.02 or (dist >= max_tether_length * 0.97 and v_rel_out > 0.05):
				is_dragging_anchor = true
				var tow_n: float = clampf(overshoot_m * 68.0 + v_rel_out * 28.0, 12.0, 95.0)
				last_anchor_pull_force = Vector3(
					dir_anchor_to_rov.x * tow_n,
					clampf(dir_anchor_to_rov.y * tow_n * 0.15, -18.0, 4.0),
					dir_anchor_to_rov.z * tow_n
				)
				tension_force = -dir_anchor_to_rov * minf(tow_n * 0.42, 34.0)
				tension_ratio = clampf(0.85 + overshoot_m * 0.25, 0.85, 1.35)

	last_tension_ratio = tension_ratio
	wrap_active = bearing and (drum_locked or excess > -0.06)
	snag_node_idx = -1
	snag_world_pos = last_wrap_pos if wrap_active else Vector3.ZERO

	var current_pull: Vector3 = (total_morison_drag * 0.24).limit_length(14.0)
	last_drag_force = current_pull
	last_force = tension_force + current_pull

	return {
		"enabled": true,
		"physics_mode": physics_mode,
		"deployed_m": slack_length,
		"poly_length_m": poly_len,
		"routed_m": routed_m,
		"broken": false,
		"drum_locked": drum_locked,
		"load_n": load_n,
		"strength_n": strength,
		"node_count": n,
		"seg_len_m": seg_len,
		"tension_force": last_force,
		"drag_force": current_pull,
		"tension_ratio": tension_ratio,
		"wrap_active": wrap_active,
		"wrap_angle_rad": wrap_angle_sum,
		"snag_active": wrap_active,
		"snag_world_pos": snag_world_pos,
		"contact_count": contact_cnt,
		"reeling_in": manual_reel_in,
		"anchor_pull_force": last_anchor_pull_force,
		"is_dragging_anchor": is_dragging_anchor,
		"max_length_m": max_tether_length,
	}


func step_and_draw(
	dt: float,
	rov_lug_world: Vector3,
	water_current: Vector3,
	enabled: bool,
	world_3d: World3D = null,
	exclude_rids: Array[RID] = [],
	world_arena: UnderwaterWorld = null,
	tether_type: String = "neutral",
	manual_reel_in: bool = false
) -> Dictionary:
	# Backward-compatible wrapper calling split physics + render steps
	var res: Dictionary = step_physics(
		dt, rov_lug_world, water_current, enabled,
		world_3d, exclude_rids, world_arena, tether_type, manual_reel_in
	)
	rebuild_mesh()
	return res


func _solve_distance_pair(i: int, alpha: float) -> void:
	var n: int = _points.size()
	var p0: Vector3 = _points[i]
	var p1: Vector3 = _points[i + 1]
	var delta: Vector3 = p1 - p0
	var d: float = delta.length()
	if d < 1e-5:
		return
	var rest_l: float = _seg_lens[i]
	var node_m: float = maxf(0.04, CABLE_MASS_PER_M * rest_l)
	var inv_m: float = 1.0 / node_m
	var w0: float = 0.0 if i == 0 else (inv_m * 0.55 if _hit_flags[i] == 1 else inv_m)
	var w1: float = 0.0 if (i + 1 == n - 1) else (inv_m * 0.55 if _hit_flags[i + 1] == 1 else inv_m)
	var wsum: float = w0 + w1
	if wsum < 1e-9:
		return
	var c_val: float = d - rest_l
	var d_lam: float = (-c_val - alpha * _lambda_dist[i]) / (wsum + alpha)
	_lambda_dist[i] += d_lam
	var corr: Vector3 = (delta / d) * d_lam
	_points[i] -= corr * w0
	_points[i + 1] += corr * w1


func _solve_bend_triplet(i: int, rest_len: float, alpha: float, inv_m: float) -> void:
	var n: int = _points.size()
	var p0: Vector3 = _points[i - 1]
	var p2: Vector3 = _points[i + 1]
	var delta: Vector3 = p2 - p0
	var d: float = delta.length()
	if d < 1e-5 or d >= rest_len * 0.999:
		return
	var w0: float = 0.0 if (i - 1 == 0) else inv_m
	var w2: float = 0.0 if (i + 1 == n - 1) else inv_m
	var wsum: float = w0 + w2
	if wsum < 1e-9:
		return
	var b_idx: int = i - 1
	var c_val: float = d - rest_len
	var d_lam: float = (-c_val - alpha * _lambda_bend[b_idx]) / (wsum + alpha)
	_lambda_bend[b_idx] += d_lam
	var corr: Vector3 = (delta / d) * d_lam
	_points[i - 1] -= corr * w0
	_points[i + 1] += corr * w2


func _solve_ftl_inextensibility(pin_start: Vector3, pin_end: Vector3) -> void:
	# Single-pass Forward (0 -> n-1) + Backward (n-1 -> 0) FTL clamping in O(N).
	# Guarantees stretch <= 1.01x whenever anchor-to-lug distance <= paid-out slack_length!
	var n: int = _points.size()
	if n < 2:
		return

	# Forward pass from anchor (0) toward ROV (n-1)
	_points[0] = pin_start
	for i in range(n - 1):
		var p0: Vector3 = _points[i]
		var p1: Vector3 = _points[i + 1]
		var delta: Vector3 = p1 - p0
		var d: float = delta.length()
		var max_l: float = _seg_lens[i]
		if d > max_l and d > 1e-6:
			_points[i + 1] = p0 + delta * (max_l / d)

	# Backward pass from ROV (n-1) toward anchor (0)
	_points[n - 1] = pin_end
	for i in range(n - 2, -1, -1):
		var p_next: Vector3 = _points[i + 1]
		var p_cur: Vector3 = _points[i]
		var delta: Vector3 = p_cur - p_next
		var d: float = delta.length()
		var max_l: float = _seg_lens[i]
		if d > max_l and d > 1e-6:
			_points[i] = p_next + delta * (max_l / d)

	# Re-pin both ends cleanly
	_points[0] = pin_start
	_points[n - 1] = pin_end


func _apply_collision_to_node(idx: int, nrm: Vector3, apply_friction: bool) -> void:
	if idx <= 0 or idx >= _points.size() - 1:
		return
	# Top faces of pipes and rails are solid too. Suppress only resting seabed contacts.
	var pos := _points[idx]
	if nrm.y < 0.62 or pos.y > UnderwaterWorld.get_seabed_height(pos.x, pos.z) + 0.09:
		_hit_flags[idx] = 1
		_contact_normals[idx] = nrm
	# Cancel inward normal velocity ONLY — never inject depenetration position jump into _vel!
	var vn: float = _vel[idx].dot(nrm)
	if vn < 0.0:
		_vel[idx] -= nrm * vn
	if apply_friction:
		var vt: Vector3 = _vel[idx] - nrm * _vel[idx].dot(nrm)
		_vel[idx] = (vt * (1.0 - SURFACE_FRICTION) + nrm * _vel[idx].dot(nrm)).limit_length(MAX_NODE_VEL)


func _push_segment_endpoints(i: int, t: float, push_vec: Vector3, nrm: Vector3, apply_friction: bool) -> void:
	var clamped_push: Vector3 = push_vec.limit_length(MAX_SINGLE_PUSH_M)
	var n: int = _points.size()
	var can0: bool = i > 0
	var can1: bool = (i + 1) < (n - 1)
	if can0 and can1:
		var w0: float = 1.0 - t
		var w1: float = t
		var inv_w: float = 1.0 / maxf(1e-4, w0 * w0 + w1 * w1)
		_points[i] += clamped_push * (w0 * inv_w)
		_points[i + 1] += clamped_push * (w1 * inv_w)
		_apply_collision_to_node(i, nrm, apply_friction)
		_apply_collision_to_node(i + 1, nrm, apply_friction)
	elif can0:
		_points[i] += (clamped_push / maxf(0.15, 1.0 - t)).limit_length(MAX_SINGLE_PUSH_M)
		_apply_collision_to_node(i, nrm, apply_friction)
	elif can1:
		_points[i + 1] += (clamped_push / maxf(0.15, t)).limit_length(MAX_SINGLE_PUSH_M)
		_apply_collision_to_node(i + 1, nrm, apply_friction)


func _orient_probe(query: PhysicsShapeQueryParameters3D, a: Vector3, b: Vector3) -> void:
	var direction := b - a
	var axis := direction.normalized()
	var ref := Vector3.RIGHT if absf(axis.y) > 0.9 else Vector3.UP
	var x := ref.cross(axis).normalized()
	# Godot height includes both hemispheres. Their centres must lie on the two nodes.
	_probe_capsule.height = direction.length() + 2.0 * CABLE_RADIUS_M
	query.transform = Transform3D(Basis(x, axis, x.cross(axis)), (a + b) * 0.5)


func _project_obstacle_collisions_broadphase(
	space: PhysicsDirectSpaceState3D,
	exclude_rids: Array[RID],
	fairlead_exclude: Array[RID],
	apply_friction: bool
) -> void:
	var n: int = _points.size()
	var bp_q := PhysicsShapeQueryParameters3D.new()
	bp_q.shape = _broadphase_box
	bp_q.collision_mask = 1
	bp_q.exclude = exclude_rids

	var shape_q := PhysicsShapeQueryParameters3D.new()
	shape_q.shape = _probe_sphere
	shape_q.collision_mask = 1
	shape_q.exclude = exclude_rids

	var cap_q := PhysicsShapeQueryParameters3D.new()
	cap_q.shape = _probe_capsule
	cap_q.collision_mask = 1
	cap_q.exclude = exclude_rids

	var i_start: int = 1
	while i_start < n - 1:
		var i_end: int = mini(n - 1, i_start + BROADPHASE_GROUP_SIZE)

		# Hierarchical AABB Broadphase: skip entire chunk in 1 query if open water
		var p_min: Vector3 = _points[i_start]
		var p_max: Vector3 = _points[i_start]
		for k in range(maxi(0, i_start - 1), mini(n, i_end + 1)):
			var pk: Vector3 = _points[k]
			var sk: Vector3 = _substep_start[k]
			p_min = p_min.min(pk).min(sk)
			p_max = p_max.max(pk).max(sk)
		var pad: float = CABLE_RADIUS_M + PUSH_OFFSET_M + 0.16
		_broadphase_box.size = (p_max - p_min) + Vector3.ONE * (pad * 2.0)
		bp_q.transform = Transform3D(Basis.IDENTITY, (p_min + p_max) * 0.5)
		if space.intersect_shape(bp_q, 1).is_empty():
			i_start = i_end
			continue

		# Node checks (NO Check C teleportation! Only swept ray hit_from_inside=false + sphere rest_info)
		for i in range(i_start, i_end):
			var local_exclude := fairlead_exclude if i <= 3 and _points[i].distance_to(anchor_world) < 0.36 else exclude_rids
			shape_q.exclude = local_exclude
			var prev_p: Vector3 = _substep_start[i]
			var cur_p: Vector3 = _points[i]
			var disp: Vector3 = cur_p - prev_p
			var collided: bool = false
			var hit_nrm: Vector3 = Vector3.UP

			# A) Swept node raycast — hit_from_inside=false & accept ONLY opposing normals!
			if disp.length_squared() > 1e-6:
				var rq := PhysicsRayQueryParameters3D.create(prev_p, cur_p, 1, local_exclude)
				rq.hit_from_inside = false
				var rh: Dictionary = space.intersect_ray(rq)
				if not rh.is_empty():
					var cand_nrm: Vector3 = (rh["normal"] as Vector3).normalized()
					if cand_nrm.length_squared() > 0.2 and cand_nrm.dot(disp) < 0.0:
						var hit_pos: Vector3 = rh["position"] as Vector3
						var depth := PUSH_OFFSET_M - (cur_p - hit_pos).dot(cand_nrm)
						_points[i] = cur_p + cand_nrm * depth
						hit_nrm = cand_nrm
						collided = true

			# B) Sphere rest-info check ejects embedded nodes along outward normal (clamped)
			if not collided:
				shape_q.transform = Transform3D(Basis.IDENTITY, _points[i])
				var rest: Dictionary = space.get_rest_info(shape_q)
				if not rest.is_empty():
					var r_pos: Vector3 = rest["point"] as Vector3
					var r_nrm: Vector3 = (rest["normal"] as Vector3).normalized()
					if r_nrm.length_squared() > 0.2:
						var corr_r: Vector3 = (r_pos + r_nrm * PUSH_OFFSET_M) - _points[i]
						if corr_r.dot(r_nrm) > 0.0:
							_points[i] += corr_r.limit_length(MAX_SINGLE_PUSH_M)
							hit_nrm = r_nrm
							collided = true

			if collided:
				_apply_collision_to_node(i, hit_nrm, apply_friction)

		# Symmetric Segment Midpoint Sweep + CapsuleShape3D Rest-Info (anti-tunneling for thin pool hoops!)
		# Each link once, including the first and last. Only the pins themselves are immobile.
		for i in range(i_start - 1, i_end if i_end == n - 1 else i_end - 1):
			var local_exclude := fairlead_exclude if i <= 2 and _points[i].distance_to(anchor_world) < 0.36 else exclude_rids
			cap_q.exclude = local_exclude
			var p0: Vector3 = _points[i]
			var p1: Vector3 = _points[i + 1]
			var mid_prev: Vector3 = 0.5 * (_substep_start[i] + _substep_start[i + 1])
			var mid_cur: Vector3 = 0.5 * (p0 + p1)
			var mid_disp: Vector3 = mid_cur - mid_prev
			var seg_pushed: bool = false

			# D1) Swept midpoint raycast (pushes BOTH endpoints (i, i+1) symmetrically by (1-t, t)!)
			if mid_disp.length_squared() > 1e-6:
				var mq := PhysicsRayQueryParameters3D.create(mid_prev, mid_cur, 1, local_exclude)
				mq.hit_from_inside = false
				var mh: Dictionary = space.intersect_ray(mq)
				if not mh.is_empty():
					var m_nrm: Vector3 = (mh["normal"] as Vector3).normalized()
					if m_nrm.length_squared() > 0.2 and m_nrm.dot(mid_disp) < 0.0:
						var m_pos: Vector3 = mh["position"] as Vector3
						var push_v: Vector3 = (m_pos + m_nrm * PUSH_OFFSET_M) - mid_cur
						_push_segment_endpoints(i, 0.5, push_v, m_nrm, apply_friction)
						seg_pushed = true

			if seg_pushed or p0.distance_squared_to(p1) < 0.000004:
				continue
			# A fast crosswise sweep can clear a whole rail between substeps,
			# even when neither endpoint nor the centre ray hits it.
			var a0 := _substep_start[i]
			var b0 := _substep_start[i + 1]
			var travel := maxf(a0.distance_to(p0), b0.distance_to(p1))
			if travel > CABLE_RADIUS_M and a0.distance_squared_to(b0) > 0.000004:
				var samples := clampi(ceili(travel / CABLE_RADIUS_M), 2, 16)
				for j in range(1, samples):
					var fraction := float(j) / samples
					var a := a0.lerp(p0, fraction)
					var b := b0.lerp(p1, fraction)
					if a.distance_squared_to(b) < 0.000004:
						continue
					if _resolve_capsule(space, cap_q, i, a, b, apply_friction):
						seg_pushed = true
						break
			if not seg_pushed:
				_resolve_capsule(space, cap_q, i, p0, p1, apply_friction)

		# A correction on one edge may push its neighbour back into a corner.
		# Resolve those edges again against the final, shared node positions.
		for pass_i in 2:
			var corrected := false
			for i in range(i_start - 1, i_end if i_end == n - 1 else i_end - 1):
				if not (_hit_flags[i] or _hit_flags[i + 1]):
					continue
				if _points[i].distance_squared_to(_points[i + 1]) < 0.000004:
					continue
				cap_q.exclude = fairlead_exclude if i <= 2 and _points[i].distance_to(anchor_world) < 0.36 else exclude_rids
				if _resolve_capsule(space, cap_q, i, _points[i], _points[i + 1], false):
					corrected = true
			if not corrected:
				break
		i_start = i_end


func _resolve_capsule(space: PhysicsDirectSpaceState3D, query: PhysicsShapeQueryParameters3D,
		i: int, a: Vector3, b: Vector3, friction: bool) -> bool:
	_orient_probe(query, a, b)
	var hit := space.get_rest_info(query)
	if hit.is_empty():
		return false
	var normal: Vector3 = hit["normal"]
	var point: Vector3 = hit["point"]
	if normal.length_squared() < 0.2:
		return false
	var ab := b - a
	var t := clampf((point - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	var current := _points[i].lerp(_points[i + 1], t)
	var depth := PUSH_OFFSET_M - (current - point).dot(normal)
	if depth <= 0.0:
		return false
	_push_segment_endpoints(i, t, normal * depth, normal, friction)
	return true


func rebuild_mesh() -> void:
	var vis: bool = not broken and tether_enabled and (physics_mode != PhysicsMode.OFF) and (not TETHER_SUSPENDED)
	_set_visuals_visible(vis)
	if not vis:
		return

	if _mat != null:
		if _last_tether_type == "aramid":
			_mat.albedo_color = Color(0.08, 0.80, 0.92)
		elif _last_tether_type == "floating_yellow":
			_mat.albedo_color = Color(0.92, 0.74, 0.14, 1.0)
		elif _last_tether_type == "armored_heavy":
			_mat.albedo_color = Color(0.16, 0.18, 0.20, 1.0)
		else:
			_mat.albedo_color = Color(0.22, 0.24, 0.26, 1.0)

	if _snag_marker != null:
		_snag_marker.visible = wrap_active
		if wrap_active:
			_snag_marker.global_position = last_wrap_pos

	var n: int = _points.size()
	if n < 2:
		return

	if DisplayServer.get_name() != "headless":
		_update_array_mesh(n)

	for fi in range(_float_nodes.size()):
		var seg_idx: int = clampi(int(roundf((float(fi + 1) / float(_float_nodes.size() + 1)) * float(n - 1))), 1, n - 2)
		var pt: Vector3 = _points[seg_idx]
		var fm: MeshInstance3D = _float_nodes[fi]
		var show_fl: bool = (pt.distance_to(anchor_world) > 0.35) and (pt.distance_to(_last_rov_lug) > 0.32)
		fm.visible = show_fl
		if not show_fl:
			continue
		var tang_f: Vector3 = (_points[seg_idx + 1] - _points[seg_idx - 1]).normalized()
		if tang_f.length_squared() < 1e-5:
			tang_f = Vector3.DOWN
		var up_v: Vector3 = Vector3.RIGHT if absf(tang_f.y) > 0.9 else Vector3.UP
		fm.global_position = pt
		var bx: Vector3 = up_v.cross(tang_f).normalized()
		var bz: Vector3 = bx.cross(tang_f).normalized()
		fm.global_transform.basis = Basis(bx, tang_f, bz)


func _ensure_mesh_buffers(n: int) -> void:
	var v_count: int = n * TUBE_SIDES
	if _verts.size() != v_count:
		_verts.resize(v_count)
		_normals.resize(v_count)
	if _cached_index_n != n:
		_cached_index_n = n
		var i_count: int = (n - 1) * TUBE_SIDES * 6
		_indices.resize(i_count)
		var w: int = 0
		for i in range(n - 1):
			var row0: int = i * TUBE_SIDES
			var row1: int = (i + 1) * TUBE_SIDES
			for s in range(TUBE_SIDES):
				var sn: int = (s + 1) % TUBE_SIDES
				var i00: int = row0 + s
				var i10: int = row0 + sn
				var i01: int = row1 + s
				var i11: int = row1 + sn
				_indices[w] = i00
				_indices[w + 1] = i10
				_indices[w + 2] = i11
				_indices[w + 3] = i00
				_indices[w + 4] = i11
				_indices[w + 5] = i01
				w += 6


func _update_array_mesh(n: int) -> void:
	_ensure_mesh_buffers(n)
	var radius: float = 0.0075
	var prev_side_a := Vector3.ZERO
	var cos_tab := PackedFloat32Array()
	var sin_tab := PackedFloat32Array()
	cos_tab.resize(TUBE_SIDES)
	sin_tab.resize(TUBE_SIDES)
	for s in range(TUBE_SIDES):
		var ang: float = float(s) * TAU / float(TUBE_SIDES)
		cos_tab[s] = cos(ang)
		sin_tab[s] = sin(ang)

	for i in range(n):
		var p: Vector3 = _points[i]
		var tang: Vector3
		if i == 0:
			tang = (_points[1] - p).normalized()
		elif i == n - 1:
			tang = (p - _points[n - 2]).normalized()
		else:
			tang = (_points[i + 1] - _points[i - 1]).normalized()
		if tang.length_squared() < 1e-6:
			tang = Vector3.DOWN

		var side_a: Vector3
		if prev_side_a.length_squared() < 1e-5:
			var ref_up: Vector3 = Vector3.RIGHT if absf(tang.y) > 0.9 else Vector3.UP
			side_a = tang.cross(ref_up).normalized()
		else:
			var proj: Vector3 = prev_side_a - tang * prev_side_a.dot(tang)
			if proj.length_squared() < 1e-5:
				var ref_fb: Vector3 = Vector3.RIGHT if absf(tang.y) > 0.9 else Vector3.UP
				side_a = tang.cross(ref_fb).normalized()
			else:
				side_a = proj.normalized()
		prev_side_a = side_a
		var side_b: Vector3 = tang.cross(side_a).normalized()

		var base_v: int = i * TUBE_SIDES
		for s in range(TUBE_SIDES):
			var nrm: Vector3 = side_a * cos_tab[s] + side_b * sin_tab[s]
			_normals[base_v + s] = nrm
			_verts[base_v + s] = p + nrm * radius

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_INDEX] = _indices
	_array_mesh.clear_surfaces()
	_array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
