class_name TetherSim
extends Node3D

## XPBD Free-Roaming Subsea Umbilical Tether Simulator (v5.1):
##   - Adaptive fixed-spacing node pool (ds ~= 0.40 m, 12..180 nodes) inserted/removed at winch drum
##   - True pay-out drum model: zero automatic reel-in! Returning ROV leaves drifting S-curves & loops
##   - Optional manual motorized winch reel-in (manual_reel_in flag, held via [F6] or HUD button)
##   - Substepped XPBD distance + 2-hop natural bending resistance (NO Laplacian chord shrinking!)
##   - Semi-implicit anisotropic Morison drag (Cd_t = 0.04 axial slip, Cd_n = 1.20 transverse grip)
##   - Hierarchical AABB broadphase + swept-segment / chord / rest-info collision projection
##   - Natural capstan obstacle wrapping (NO artificial snag_node_idx freeze lock!)
##   - Tension arises strictly when solved polyline path length exceeds free paid-out length

const TETHER_SUSPENDED: bool = false

const TARGET_SEG_LEN_M: float = 0.40
const MIN_NODES: int = 12
const MAX_NODES: int = 180
const TUBE_SIDES: int = 6

const CABLE_RADIUS_M: float = 0.014
const CABLE_DIAMETER_M: float = 0.012
const PUSH_OFFSET_M: float = 0.018
const CABLE_MASS_PER_M: float = 0.16

const CD_TANGENTIAL: float = 0.04
const CD_NORMAL: float = 1.20
const SURFACE_FRICTION: float = 0.48
const CAPSTAN_MU: float = 1.65

const SUBSTEPS: int = 3
const DIST_ITERS: int = 4
const DIST_COMPLIANCE: float = 1.5e-5
const BEND_COMPLIANCE: float = 0.045

const PAYOUT_MAX_SPEED_MPS: float = 6.0
const MANUAL_REEL_SPEED_MPS: float = 2.4
const BROADPHASE_GROUP_SIZE: int = 10
const WRAP_ALERT_ANGLE_RAD: float = 0.55

var anchor_world: Vector3 = Vector3(0.0, -1.66, 1.82)
var max_tether_length: float = 68.0
var slack_length: float = 4.0
var seg_len: float = TARGET_SEG_LEN_M
var tether_enabled: bool = true
var auto_payout_enabled: bool = true

# Kept at -1 (no artificial freeze lock); exposed for backward compatibility with telemetry/tests
var snag_node_idx: int = -1
var snag_world_pos: Vector3 = Vector3.ZERO
var wrap_active: bool = false
var last_tension_ratio: float = 0.0
var last_contact_count: int = 0
var last_poly_length_m: float = 0.0
var last_wrap_angle_rad: float = 0.0
var last_wrap_pos: Vector3 = Vector3.ZERO
var last_reeling_in: bool = false

var _points: PackedVector3Array = PackedVector3Array()
var _prev_points: PackedVector3Array = PackedVector3Array()
var _substep_start: PackedVector3Array = PackedVector3Array()
var _contact_frames: PackedInt32Array = PackedInt32Array()
var _contact_normals: PackedVector3Array = PackedVector3Array()
var _hit_flags: PackedByteArray = PackedByteArray()
var _lambda_dist: PackedFloat32Array = PackedFloat32Array()
var _lambda_bend: PackedFloat32Array = PackedFloat32Array()

var _probe_sphere: SphereShape3D
var _broadphase_box: BoxShape3D
var _mesh_instance: MeshInstance3D
var _imm_mesh: ImmediateMesh
var _mat: StandardMaterial3D
var _float_nodes: Array[MeshInstance3D] = []
var _snag_marker: MeshInstance3D


func _ready() -> void:
	_probe_sphere = SphereShape3D.new()
	_probe_sphere.radius = CABLE_RADIUS_M
	_broadphase_box = BoxShape3D.new()

	_imm_mesh = ImmediateMesh.new()
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(0.22, 0.24, 0.26, 1.0)
	_mat.roughness = 0.42
	_mat.metallic = 0.22

	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.mesh = _imm_mesh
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
		_mesh_instance.visible = false
		for fm in _float_nodes:
			fm.visible = false


func get_node_count() -> int:
	return _points.size()


func get_node_positions() -> PackedVector3Array:
	return _points


func get_polyline_length() -> float:
	var n: int = _points.size()
	var total: float = 0.0
	for i in range(n - 1):
		total += _points[i].distance_to(_points[i + 1])
	return total


func _compute_desired_node_count(length_m: float, current_n: int) -> int:
	var raw_n: float = length_m / TARGET_SEG_LEN_M + 1.0
	var desired: int = current_n
	# Hysteresis (+/- 0.5 seg) prevents rapid node allocation/popping at boundary lengths
	if current_n < MIN_NODES or current_n > MAX_NODES:
		desired = clampi(int(roundf(raw_n)), MIN_NODES, MAX_NODES)
	elif raw_n >= float(current_n) + 0.55:
		desired = clampi(int(floorf(raw_n)), MIN_NODES, MAX_NODES)
	elif raw_n <= float(current_n) - 0.55:
		desired = clampi(int(ceilf(raw_n)), MIN_NODES, MAX_NODES)
	return desired


func _resize_buffers(n: int) -> void:
	_points.resize(n)
	_prev_points.resize(n)
	_substep_start.resize(n)
	_contact_frames.resize(n)
	_contact_normals.resize(n)
	_hit_flags.resize(n)
	_lambda_dist.resize(maxi(1, n - 1))
	_lambda_bend.resize(maxi(1, n - 2))


func _adapt_node_pool_at_drum(target_length: float) -> void:
	var cur_n: int = _points.size()
	var desired_n: int = _compute_desired_node_count(target_length, cur_n)
	if desired_n == cur_n:
		seg_len = slack_length / float(maxi(1, cur_n - 1))
		return

	# Insert or remove nodes right at the winch fairlead (index 1) so underwater S-curves & wraps never shift!
	if desired_n > cur_n:
		var add_cnt: int = desired_n - cur_n
		var p_start: Vector3 = _points[0]
		var p_first: Vector3 = _points[1] if cur_n > 1 else p_start
		for k in range(add_cnt):
			var frac: float = float(k + 1) / float(add_cnt + 1)
			var np: Vector3 = p_start.lerp(p_first, frac)
			_points.insert(1 + k, np)
			_prev_points.insert(1 + k, np)
			_contact_frames.insert(1 + k, 0)
			_contact_normals.insert(1 + k, Vector3.UP)
	else:
		var rem_cnt: int = cur_n - desired_n
		for _k in range(rem_cnt):
			if _points.size() <= MIN_NODES:
				break
			_points.remove_at(1)
			_prev_points.remove_at(1)
			_contact_frames.remove_at(1)
			_contact_normals.remove_at(1)

	var final_n: int = _points.size()
	_substep_start.resize(final_n)
	_hit_flags.resize(final_n)
	_hit_flags.fill(0)
	_lambda_dist.resize(maxi(1, final_n - 1))
	_lambda_bend.resize(maxi(1, final_n - 2))
	seg_len = slack_length / float(maxi(1, final_n - 1))


func reset_chain(surface_pt: Vector3, rov_lug_pt: Vector3) -> void:
	anchor_world = surface_pt
	var init_dist: float = surface_pt.distance_to(rov_lug_pt)
	slack_length = clampf(init_dist * 1.06 + 0.35, maxf(0.65, init_dist + 0.12), max_tether_length)
	var n: int = clampi(int(roundf(slack_length / TARGET_SEG_LEN_M)) + 1, MIN_NODES, MAX_NODES)
	seg_len = slack_length / float(n - 1)
	_resize_buffers(n)
	_contact_frames.fill(0)
	_hit_flags.fill(0)
	_lambda_dist.fill(0.0)
	_lambda_bend.fill(0.0)

	var sag_amp: float = clampf((slack_length - init_dist) * 0.55, 0.03, 0.35)
	var lift_arch: float = clampf(init_dist * 0.14, 1.4, 4.8) if init_dist > 8.0 else 0.0
	for i in range(n):
		var t: float = float(i) / float(n - 1)
		var p: Vector3 = surface_pt.lerp(rov_lug_pt, t)
		if lift_arch > 0.05:
			p.y += sin(t * PI) * lift_arch
			p.y = minf(p.y, -0.35)
			p.y = maxf(p.y, UnderwaterWorld.get_seabed_height(p.x, p.z) + 0.65)
		else:
			p.y -= sin(t * PI) * sag_amp
		_points[i] = p
		_prev_points[i] = p
		_substep_start[i] = p
		_contact_normals[i] = Vector3.UP

	snag_node_idx = -1
	snag_world_pos = Vector3.ZERO
	wrap_active = false
	last_tension_ratio = 0.0
	last_contact_count = 0
	last_poly_length_m = get_polyline_length()
	last_wrap_angle_rad = 0.0
	last_wrap_pos = Vector3.ZERO
	last_reeling_in = false
	if _snag_marker != null:
		_snag_marker.visible = false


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
	tether_enabled = enabled
	_mesh_instance.visible = enabled
	for fm in _float_nodes:
		fm.visible = enabled
	if not enabled:
		snag_node_idx = -1
		wrap_active = false
		last_tension_ratio = 0.0
		last_contact_count = 0
		last_wrap_angle_rad = 0.0
		last_reeling_in = false
		if _snag_marker != null:
			_snag_marker.visible = false
		return {
			"enabled": false,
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
		}

	var dt_c: float = clampf(dt, 0.001, 0.04)
	if _points.size() < MIN_NODES or _points[_points.size() - 1].distance_to(rov_lug_world) > 1.85:
		reset_chain(anchor_world, rov_lug_world)

	var dist: float = anchor_world.distance_to(rov_lug_world)
	var pre_poly_len: float = get_polyline_length()
	var prev_rov_lug: Vector3 = _points[_points.size() - 1]
	var prev_tail_node: Vector3 = _points[_points.size() - 2]
	var tail_out_dir: Vector3 = (prev_rov_lug - prev_tail_node)
	tail_out_dir = tail_out_dir.normalized() if tail_out_dir.length_squared() > 1e-6 else ((rov_lug_world - anchor_world).normalized())
	var rov_pull_speed: float = ((rov_lug_world - prev_rov_lug) / dt_c).dot(tail_out_dir)

	# 1) True Pay-Out Drum Model + Optional Manual Winch Reel-In (NO auto-retract, NO runaway loop!)
	last_reeling_in = manual_reel_in
	if manual_reel_in:
		var min_reel: float = maxf(0.60, dist + 0.04)
		slack_length = maxf(min_reel, slack_length - MANUAL_REEL_SPEED_MPS * dt_c)
	elif auto_payout_enabled and slack_length < max_tether_length:
		var need_from_dist: bool = dist > slack_length * 0.94
		var need_from_wrap_pull: bool = (rov_pull_speed > 0.04 and pre_poly_len > slack_length * 1.002)
		if need_from_dist or need_from_wrap_pull:
			var demanded_len: float = maxf(dist * 1.04 + 0.14, pre_poly_len + maxf(0.0, rov_pull_speed * dt_c))
			var payout_cap_mps: float = PAYOUT_MAX_SPEED_MPS * exp(-CAPSTAN_MU * last_wrap_angle_rad)
			var feed_m: float = minf(maxf(0.0, demanded_len - slack_length), payout_cap_mps * dt_c)
			slack_length = minf(max_tether_length, slack_length + feed_m)

	_adapt_node_pool_at_drum(slack_length)
	var n: int = _points.size()

	# Cable buoyancy / material properties
	var buoy_y_acc: float = 0.015
	if tether_type == "floating_yellow":
		buoy_y_acc = 0.46
		if _mat != null:
			_mat.albedo_color = Color(0.92, 0.74, 0.14, 1.0)
	elif tether_type == "armored_heavy":
		buoy_y_acc = -0.92
		if _mat != null:
			_mat.albedo_color = Color(0.16, 0.18, 0.20, 1.0)
	else:
		if _mat != null:
			_mat.albedo_color = Color(0.22, 0.24, 0.26, 1.0)

	var rho: float = world_arena.get_water_density_kg_m3() if world_arena != null else 1025.0
	var node_mass: float = maxf(0.04, CABLE_MASS_PER_M * seg_len)
	var inv_m: float = 1.0 / node_mass
	var inv_m_contact: float = inv_m * 0.55

	# Sample spatially varying current at 5 stations along umbilical
	var cur_stations: Array[Vector3] = []
	cur_stations.resize(5)
	for s_i in range(5):
		var s_idx: int = clampi(int(roundf(float(s_i) * 0.25 * float(n - 1))), 0, n - 1)
		cur_stations[s_i] = world_arena.sample_fluid_velocity(_points[s_idx], water_current) if world_arena != null else water_current

	var space: PhysicsDirectSpaceState3D = world_3d.direct_space_state if world_3d != null else null
	var sdt: float = dt_c / float(SUBSTEPS)
	var sdt2: float = sdt * sdt
	var alpha_d: float = DIST_COMPLIANCE / maxf(1e-7, sdt2)
	var alpha_b: float = BEND_COMPLIANCE / maxf(1e-7, sdt2)
	var bend_rest_len: float = 2.0 * seg_len
	var area_seg: float = 0.5 * rho * CABLE_DIAMETER_M * seg_len

	# Save previous ROV anchor for smooth interpolation across substeps
	var total_morison_drag := Vector3.ZERO
	_hit_flags.fill(0)

	# 2) Substepped XPBD Simulation (Semi-Implicit Anisotropic Drag + Distance + Natural Bending + Broadphase Collisions)
	for sub_i in range(SUBSTEPS):
		var lug_t: float = float(sub_i + 1) / float(SUBSTEPS)
		var sub_lug: Vector3 = prev_rov_lug.lerp(rov_lug_world, lug_t)

		# 2a) Predict positions with velocity, buoyancy & semi-implicit anisotropic Morison drag
		for i in range(1, n - 1):
			var p: Vector3 = _points[i]
			_substep_start[i] = p
			var v_est: Vector3 = ((p - _prev_points[i]) / maxf(0.002, dt_c if sub_i == 0 else sdt)).limit_length(4.5)
			if sub_i == 0:
				# Convert per-frame Verlet displacement to substep velocity cleanly
				v_est = ((p - _prev_points[i]) / dt_c).limit_length(4.5)

			var tang: Vector3 = _points[i + 1] - _points[i - 1]
			tang = tang.normalized() if tang.length_squared() > 1e-6 else Vector3.DOWN

			var f_u: float = (float(i) / float(n - 1)) * 4.0
			var st_i: int = mini(3, int(floorf(f_u)))
			var local_cur: Vector3 = cur_stations[st_i].lerp(cur_stations[st_i + 1], f_u - float(st_i))

			# Anisotropic Morison drag: easy axial slip (Cd_t = 0.04), strong lateral water grip (Cd_n = 1.20)
			var v_rel: Vector3 = local_cur - v_est
			var v_rel_t: Vector3 = tang * v_rel.dot(tang)
			var v_rel_n: Vector3 = v_rel - v_rel_t
			var k_t: float = area_seg * CD_TANGENTIAL * v_rel_t.length() * inv_m
			var k_n: float = area_seg * CD_NORMAL * v_rel_n.length() * inv_m
			var dv_t: Vector3 = v_rel_t * (1.0 - exp(-k_t * sdt))
			var dv_n: Vector3 = v_rel_n * (1.0 - exp(-k_n * sdt))

			# Gentle viscous background damping keeps loops calm without killing natural S-curves
			var v_next: Vector3 = (v_est * exp(-1.8 * sdt)) + dv_t + dv_n
			var acc_y: float = buoy_y_acc
			if p.y > 0.0:
				acc_y = -4.2
			v_next.y += acc_y * sdt
			v_next = v_next.limit_length(6.5)

			_prev_points[i] = p
			_points[i] = p + v_next * sdt

			if sub_i == SUBSTEPS - 1:
				var f_cur_only: Vector3 = local_cur * local_cur.length() * (area_seg * 0.85)
				total_morison_drag += f_cur_only.limit_length(1.4)

		_substep_start[0] = anchor_world
		_substep_start[n - 1] = prev_rov_lug if sub_i == 0 else _points[n - 1]
		_points[0] = anchor_world
		_points[n - 1] = sub_lug
		_prev_points[0] = anchor_world
		_prev_points[n - 1] = sub_lug

		# Reset XPBD Lagrange multipliers at start of substep
		_lambda_dist.fill(0.0)
		_lambda_bend.fill(0.0)

		# 2b) Natural Bending Resistance FIRST, then alternating XPBD Distance LAST so arc length stays exact!
		for iter_i in range(DIST_ITERS):
			if iter_i < DIST_ITERS - 1:
				for i in range(2, n - 2):
					if _hit_flags[i] == 0 and _contact_frames[i] == 0:
						_solve_bend_triplet(i, bend_rest_len, alpha_b, inv_m)

			var forward: bool = (iter_i % 2 == 0)
			if forward:
				for i in range(n - 1):
					_solve_distance_pair(i, alpha_d, inv_m, inv_m_contact)
			else:
				for i in range(n - 2, -1, -1):
					_solve_distance_pair(i, alpha_d, inv_m, inv_m_contact)

			_points[0] = anchor_world
			_points[n - 1] = sub_lug

		# 2c) Water Surface & Seabed Analytical Clamp + Broadphase Obstacle Projection
		for i in range(1, n - 1):
			if _points[i].y > 0.08:
				_points[i].y = 0.08
			var floor_y: float = UnderwaterWorld.get_seabed_height(_points[i].x, _points[i].z) + 0.035
			if _points[i].y < floor_y:
				_points[i].y = floor_y

		if space != null:
			_project_obstacle_collisions_broadphase(space, exclude_rids, sub_i == SUBSTEPS - 1)

	# Keep velocity history synchronized with dt_c for the next frame's first substep
	var vel_scale: float = dt_c / maxf(1e-4, sdt)
	for i in range(1, n - 1):
		var v_sub: Vector3 = _points[i] - _prev_points[i]
		_prev_points[i] = _points[i] - v_sub * vel_scale
	_points[0] = anchor_world
	_points[n - 1] = rov_lug_world

	# 3) Contact Statistics & Natural Wrap Angle (for Capstan Friction & HUD advisory — NO freeze lock!)
	var contact_cnt: int = 0
	var wrap_angle_sum: float = 0.0
	var sharpest_bend_dot: float = 1.0
	var sharpest_pos: Vector3 = Vector3.ZERO
	for i in range(1, n - 1):
		if _hit_flags[i] == 1 and _contact_normals[i].y < 0.62:
			_contact_frames[i] = mini(_contact_frames[i] + 1, 180)
			contact_cnt += 1
			var v0: Vector3 = _points[i] - _points[i - 1]
			var v1: Vector3 = _points[i + 1] - _points[i]
			var l0: float = v0.length()
			var l1: float = v1.length()
			if l0 > 0.04 and l1 > 0.04:
				var bd: float = clampf((v0 / l0).dot(v1 / l1), -1.0, 1.0)
				wrap_angle_sum += acos(bd)
				if bd < sharpest_bend_dot:
					sharpest_bend_dot = bd
					sharpest_pos = _points[i]
		else:
			_contact_frames[i] = maxi(0, _contact_frames[i] - 3)

	last_contact_count = contact_cnt
	last_wrap_angle_rad = wrap_angle_sum
	last_wrap_pos = sharpest_pos if contact_cnt > 0 else Vector3.ZERO

	# 4) True Polyline Path-Length Tension (strictly > free paid-out slack_length!)
	var poly_len: float = get_polyline_length()
	last_poly_length_m = poly_len
	var stretch_ratio: float = poly_len / maxf(0.45, slack_length)
	var drum_ratio: float = poly_len / maxf(1.0, max_tether_length)
	var tension_ratio: float = 0.0
	var tension_force := Vector3.ZERO

	var excess_m: float = poly_len - slack_length * 1.018
	var is_genuinely_taut: bool = (dist >= slack_length * 0.90) or (contact_cnt > 0 and wrap_angle_sum >= 0.35) or manual_reel_in or (slack_length >= max_tether_length - 0.15)
	if excess_m > 0.0 and is_genuinely_taut:
		# Direction pulls cleanly along the solved cable tangent at the ROV tail lug (naturally wraps corners!)
		var tail_dir: Vector3 = _points[n - 2] - _points[n - 1]
		if tail_dir.length_squared() < 1e-6:
			tail_dir = anchor_world - rov_lug_world
		tail_dir = tail_dir.normalized()
		var stiffness: float = 115.0 if (slack_length >= max_tether_length - 0.15 or manual_reel_in) else 92.0
		var capstan_gain: float = 1.0 + clampf(wrap_angle_sum * 0.55, 0.0, 1.2)
		tension_force = tail_dir * clampf(excess_m * stiffness * capstan_gain, 0.0, 68.0)
		tension_ratio = maxf(drum_ratio, clampf(0.75 + (stretch_ratio - 1.018) * 4.5, 0.0, 1.35))
	elif poly_len >= max_tether_length - 0.5:
		tension_ratio = clampf(drum_ratio, 0.0, 1.0)
	elif contact_cnt > 0 and wrap_angle_sum > WRAP_ALERT_ANGLE_RAD and dist >= slack_length * 0.65:
		# Gentle wrap indicator without phantom high tension on loose grazing!
		tension_ratio = clampf((stretch_ratio - 0.88) * 2.5, 0.0, 0.72)

	last_tension_ratio = tension_ratio
	wrap_active = (contact_cnt > 0 and wrap_angle_sum > WRAP_ALERT_ANGLE_RAD and tension_ratio >= 0.72)
	snag_node_idx = -1
	snag_world_pos = last_wrap_pos if wrap_active else Vector3.ZERO

	if _snag_marker != null:
		_snag_marker.visible = wrap_active
		if wrap_active:
			_snag_marker.global_position = last_wrap_pos

	# 5) Rebuild Extruded Tube Mesh & Buoyancy Floats (skip GPU ImmediateMesh upload in headless CI)
	if DisplayServer.get_name() != "headless":
		_rebuild_tube_mesh()

	for fi in range(_float_nodes.size()):
		var seg_idx: int = clampi(int(roundf((float(fi + 1) / float(_float_nodes.size() + 1)) * float(n - 1))), 1, n - 2)
		var pt: Vector3 = _points[seg_idx]
		var fm: MeshInstance3D = _float_nodes[fi]
		var show_fl: bool = enabled and (pt.distance_to(anchor_world) > 0.35) and (pt.distance_to(rov_lug_world) > 0.32)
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

	var current_pull: Vector3 = (total_morison_drag * 0.24).limit_length(14.0)
	return {
		"enabled": true,
		"deployed_m": slack_length,
		"poly_length_m": poly_len,
		"node_count": n,
		"seg_len_m": seg_len,
		"tension_force": tension_force + current_pull,
		"drag_force": current_pull,
		"tension_ratio": tension_ratio,
		"wrap_active": wrap_active,
		"wrap_angle_rad": wrap_angle_sum,
		"snag_active": wrap_active,
		"snag_world_pos": snag_world_pos,
		"contact_count": contact_cnt,
		"reeling_in": manual_reel_in,
	}


func _solve_distance_pair(i: int, alpha: float, inv_m: float, inv_m_contact: float) -> void:
	var n: int = _points.size()
	var p0: Vector3 = _points[i]
	var p1: Vector3 = _points[i + 1]
	var delta: Vector3 = p1 - p0
	var d: float = delta.length()
	if d < 1e-5:
		return
	var w0: float = 0.0 if i == 0 else (inv_m_contact if _hit_flags[i] == 1 else inv_m)
	var w1: float = 0.0 if (i + 1 == n - 1) else (inv_m_contact if _hit_flags[i + 1] == 1 else inv_m)
	var wsum: float = w0 + w1
	if wsum < 1e-9:
		return
	var c_val: float = d - seg_len
	var d_lam: float = (-c_val - alpha * _lambda_dist[i]) / (wsum + alpha)
	_lambda_dist[i] += d_lam
	var corr: Vector3 = (delta / d) * d_lam
	_points[i] -= corr * w0
	_points[i + 1] += corr * w1


func _solve_bend_triplet(i: int, rest_len: float, alpha: float, inv_m: float) -> void:
	# 2-hop XPBD bending compliance: resists sharp kinks without shrinking sweeping S-curves!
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


func _project_obstacle_collisions_broadphase(
	space: PhysicsDirectSpaceState3D,
	exclude_rids: Array[RID],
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

	var i_start: int = 1
	while i_start < n - 1:
		var i_end: int = mini(n - 1, i_start + BROADPHASE_GROUP_SIZE)

		# Hierarchical AABB Broadphase: skip entire chunk in 1 query if empty open water!
		var p_min: Vector3 = _points[i_start]
		var p_max: Vector3 = _points[i_start]
		for k in range(maxi(0, i_start - 1), mini(n, i_end + 1)):
			var pk: Vector3 = _points[k]
			var sk: Vector3 = _substep_start[k]
			p_min = p_min.min(pk).min(sk)
			p_max = p_max.max(pk).max(sk)
		var pad: float = CABLE_RADIUS_M + PUSH_OFFSET_M + 0.14
		var b_size: Vector3 = (p_max - p_min) + Vector3.ONE * (pad * 2.0)
		_broadphase_box.size = b_size
		bp_q.transform = Transform3D(Basis.IDENTITY, (p_min + p_max) * 0.5)
		if space.intersect_shape(bp_q, 1).is_empty():
			i_start = i_end
			continue

		for i in range(i_start, i_end):
			# Skip winch fairlead mouth and ROV tail attachment collar
			if i <= 2 and _points[i].distance_to(anchor_world) < 0.55:
				continue
			if i >= n - 2 and _points[i].distance_to(_points[n - 1]) < 0.24:
				continue

			var prev_p: Vector3 = _substep_start[i]
			var cur_p: Vector3 = _points[i]
			var collided: bool = false
			var hit_nrm: Vector3 = Vector3.UP

			# A) Swept-segment raycast prevents tunneling through thin pool rings / dam pipes
			if prev_p.distance_squared_to(cur_p) > 1e-6:
				var rq := PhysicsRayQueryParameters3D.create(prev_p, cur_p, 1, exclude_rids)
				rq.hit_from_inside = true
				var rh: Dictionary = space.intersect_ray(rq)
				if not rh.is_empty():
					var hit_pos: Vector3 = rh["position"] as Vector3
					hit_nrm = (rh["normal"] as Vector3).normalized()
					if hit_nrm.length_squared() < 0.2:
						hit_nrm = (prev_p - cur_p).normalized()
					_points[i] = hit_pos + hit_nrm * PUSH_OFFSET_M
					collided = true

			# B) Sphere rest-info check ejects embedded nodes along outward normal
			if not collided:
				shape_q.transform = Transform3D(Basis.IDENTITY, _points[i])
				var rest: Dictionary = space.get_rest_info(shape_q)
				if not rest.is_empty():
					var r_pos: Vector3 = rest["point"] as Vector3
					hit_nrm = (rest["normal"] as Vector3).normalized()
					if hit_nrm.length_squared() > 0.2:
						_points[i] = r_pos + hit_nrm * PUSH_OFFSET_M
						collided = true

			# C) Neighbor chord guard prevents thin bars/hoops slipping between adjacent nodes
			if not collided and _points[i - 1].distance_squared_to(_points[i]) > 0.0004:
				var cq := PhysicsRayQueryParameters3D.create(_points[i - 1], _points[i], 1, exclude_rids)
				var ch: Dictionary = space.intersect_ray(cq)
				if not ch.is_empty():
					var c_pos: Vector3 = ch["position"] as Vector3
					hit_nrm = (ch["normal"] as Vector3).normalized()
					if hit_nrm.length_squared() > 0.2:
						_points[i] = c_pos + hit_nrm * (PUSH_OFFSET_M + 0.004)
						collided = true

			if collided:
				if hit_nrm.y < 0.62:
					_hit_flags[i] = 1
					_contact_normals[i] = hit_nrm
					if apply_friction:
						var disp: Vector3 = _points[i] - _prev_points[i]
						var tang_disp: Vector3 = disp - hit_nrm * disp.dot(hit_nrm)
						_prev_points[i] = _points[i] - tang_disp * (1.0 - SURFACE_FRICTION)

		i_start = i_end


func _rebuild_tube_mesh() -> void:
	_imm_mesh.clear_surfaces()
	var n: int = _points.size()
	if n < 2:
		return
	var radius: float = 0.0075
	var rings: Array[Array] = []
	var prev_side_a := Vector3.ZERO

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

		# Parallel-transport (Bishop) frame keeps tube twist-free along loops & S-curves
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

		var ring: Array[Vector3] = []
		for s in range(TUBE_SIDES):
			var ang: float = float(s) * TAU / float(TUBE_SIDES)
			ring.append(p + (side_a * cos(ang) + side_b * sin(ang)) * radius)
		rings.append(ring)

	_imm_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(n - 1):
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		for s in range(TUBE_SIDES):
			var sn: int = (s + 1) % TUBE_SIDES
			var p00: Vector3 = r0[s]
			var p10: Vector3 = r0[sn]
			var p01: Vector3 = r1[s]
			var p11: Vector3 = r1[sn]
			var n0: Vector3 = (p00 - _points[i]).normalized()
			var n1: Vector3 = (p10 - _points[i]).normalized()
			_imm_mesh.surface_set_normal(n0); _imm_mesh.surface_add_vertex(p00)
			_imm_mesh.surface_set_normal(n1); _imm_mesh.surface_add_vertex(p10)
			_imm_mesh.surface_set_normal(n1); _imm_mesh.surface_add_vertex(p11)
			_imm_mesh.surface_set_normal(n0); _imm_mesh.surface_add_vertex(p00)
			_imm_mesh.surface_set_normal(n1); _imm_mesh.surface_add_vertex(p11)
			_imm_mesh.surface_set_normal(n0); _imm_mesh.surface_add_vertex(p01)
	_imm_mesh.surface_end()
