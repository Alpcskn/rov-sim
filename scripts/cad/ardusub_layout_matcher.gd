class_name ArduSubLayoutMatcher
extends RefCounted

## ArduSub Standard Frame Layout Matcher & Angle Snapper for ROVLab (Godot 4.3)
##
## Maps detected CAD thrusters to official ArduSub FRAME_CONFIG layouts (0..6) while
## strictly preserving real CAD 3D positions and metadata. Only cleans up:
##   - motor_num (1..N)
##   - name (Turkish slot label)
##   - rotation_deg (exact clean template angle in ROVLab local frame)
##   - spin_dir (balanced CW/CCW +1/-1)
##
## ROVLab Godot local coordinate convention (matches ROVConfig & ThrusterMixer):
##   -Z = Forward (Bow)     +Z = Aft (Stern)
##   +X = Starboard (Right) -X = Port (Left)
##   +Y = Up                -Y = Down
##   thrust_dir = Basis.from_euler(deg_to_rad(rotation_deg)) * Vector3(0, 0, -1)
##     (0,   0, 0) -> ( 0.000, 0, -1.000) Forward
##     (0,  45, 0) -> (-0.707, 0, -0.707) Forward-Left  (yaw +45°)
##     (0, -45, 0) -> (+0.707, 0, -0.707) Forward-Right (yaw -45°)
##     (0, -90, 0) -> (+1.000, 0,  0.000) Right / Starboard (+X)
##     (0,  90, 0) -> (-1.000, 0,  0.000) Left / Port (-X)
##     (0, 180, 0) -> ( 0.000, 0, +1.000) Aft / Backward
##     (90,  0, 0) -> ( 0.000, +1.000, 0) Up (+Y)

const VERT_DIR_THRESHOLD: float = 0.65
const ANGLE_FIX_THRESHOLD_DEG: float = 3.0

const FRAME_SPECS: Array[Dictionary] = [
	{
		"id": 0,
		"name": "BlueROV1 (6 Motor)",
		"short_name": "BlueROV1 (6)",
		"motor_count": 6,
		"description_tr": "2 ileri yatay (sağ/sol) + 3 dikey (ön, arka-sağ, arka-sol) + 1 yanal (sway).",
		"slots": [
			{"motor_num": 1, "name": "M1 Sağ İleri", "kind": "fwd", "norm_pos": [0.9, -0.5, 0.8], "rotation_deg": [0.0, 0.0, 0.0], "spin_dir": 1},
			{"motor_num": 2, "name": "M2 Sol İleri", "kind": "fwd", "norm_pos": [-0.9, -0.5, 0.8], "rotation_deg": [0.0, 0.0, 0.0], "spin_dir": -1},
			{"motor_num": 3, "name": "M3 Ön Dikey", "kind": "vert", "norm_pos": [0.0, 0.8, -0.85], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": 1},
			{"motor_num": 4, "name": "M4 Arka-Sağ Dikey", "kind": "vert", "norm_pos": [0.8, 0.8, 0.7], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": -1},
			{"motor_num": 5, "name": "M5 Arka-Sol Dikey", "kind": "vert", "norm_pos": [-0.8, 0.8, 0.7], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": 1},
			{"motor_num": 6, "name": "M6 Yanal (Sway)", "kind": "lat", "norm_pos": [0.0, -0.5, 0.0], "rotation_deg": [0.0, -90.0, 0.0], "spin_dir": -1},
		],
	},
	{
		"id": 1,
		"name": "Vectored (BlueROV2 Standart 6 Motor)",
		"short_name": "Vectored (6)",
		"motor_count": 6,
		"description_tr": "4 köşe vektörel 45° yatay + 2 yan dikey (Roll kontrollü, 5-DoF).",
		"slots": [
			{"motor_num": 1, "name": "M1 Ön-Sağ Vektörel", "kind": "vect", "norm_pos": [1.0, -0.5, -1.0], "rotation_deg": [0.0, 45.0, 0.0], "spin_dir": 1},
			{"motor_num": 2, "name": "M2 Ön-Sol Vektörel", "kind": "vect", "norm_pos": [-1.0, -0.5, -1.0], "rotation_deg": [0.0, -45.0, 0.0], "spin_dir": -1},
			{"motor_num": 3, "name": "M3 Arka-Sağ Vektörel", "kind": "vect", "norm_pos": [1.0, -0.5, 1.0], "rotation_deg": [0.0, -45.0, 0.0], "spin_dir": 1},
			{"motor_num": 4, "name": "M4 Arka-Sol Vektörel", "kind": "vect", "norm_pos": [-1.0, -0.5, 1.0], "rotation_deg": [0.0, 45.0, 0.0], "spin_dir": -1},
			{"motor_num": 5, "name": "M5 Sağ Dikey", "kind": "vert", "norm_pos": [0.7, 0.8, 0.0], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": 1},
			{"motor_num": 6, "name": "M6 Sol Dikey", "kind": "vert", "norm_pos": [-0.7, 0.8, 0.0], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": -1},
		],
	},
	{
		"id": 2,
		"name": "Vectored-6DOF (BlueROV2 Heavy 8 Motor)",
		"short_name": "Heavy 6DOF (8)",
		"motor_count": 8,
		"description_tr": "4 köşe vektörel 45° yatay + 4 köşe dikey (tam 6-DoF denge ve kontrol).",
		"slots": [
			{"motor_num": 1, "name": "M1 Ön-Sağ Vektörel", "kind": "vect", "norm_pos": [1.0, -0.5, -1.0], "rotation_deg": [0.0, 45.0, 0.0], "spin_dir": 1},
			{"motor_num": 2, "name": "M2 Ön-Sol Vektörel", "kind": "vect", "norm_pos": [-1.0, -0.5, -1.0], "rotation_deg": [0.0, -45.0, 0.0], "spin_dir": -1},
			{"motor_num": 3, "name": "M3 Arka-Sağ Vektörel", "kind": "vect", "norm_pos": [1.0, -0.5, 1.0], "rotation_deg": [0.0, -45.0, 0.0], "spin_dir": 1},
			{"motor_num": 4, "name": "M4 Arka-Sol Vektörel", "kind": "vect", "norm_pos": [-1.0, -0.5, 1.0], "rotation_deg": [0.0, 45.0, 0.0], "spin_dir": -1},
			{"motor_num": 5, "name": "M5 Ön-Sağ Dikey", "kind": "vert", "norm_pos": [0.7, 0.8, -0.75], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": 1},
			{"motor_num": 6, "name": "M6 Ön-Sol Dikey", "kind": "vert", "norm_pos": [-0.7, 0.8, -0.75], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": -1},
			{"motor_num": 7, "name": "M7 Arka-Sağ Dikey", "kind": "vert", "norm_pos": [0.7, 0.8, 0.75], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": -1},
			{"motor_num": 8, "name": "M8 Arka-Sol Dikey", "kind": "vert", "norm_pos": [-0.7, 0.8, 0.75], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": 1},
		],
	},
	{
		"id": 3,
		"name": "Vectored-6DOF-90 (8 Motor)",
		"short_name": "Vectored-90 (8)",
		"motor_count": 8,
		"description_tr": "4 Yatay 90° (2 İleri + 2 Yanal) + 4 köşe Dikey (tam 6-DoF ortogonal).",
		"slots": [
			{"motor_num": 1, "name": "M1 Sağ İleri", "kind": "fwd", "norm_pos": [1.0, -0.5, 0.0], "rotation_deg": [0.0, 0.0, 0.0], "spin_dir": 1},
			{"motor_num": 2, "name": "M2 Sol İleri", "kind": "fwd", "norm_pos": [-1.0, -0.5, 0.0], "rotation_deg": [0.0, 0.0, 0.0], "spin_dir": -1},
			{"motor_num": 3, "name": "M3 Ön Yanal", "kind": "lat", "norm_pos": [0.0, -0.5, -1.0], "rotation_deg": [0.0, -90.0, 0.0], "spin_dir": 1},
			{"motor_num": 4, "name": "M4 Arka Yanal", "kind": "lat", "norm_pos": [0.0, -0.5, 1.0], "rotation_deg": [0.0, -90.0, 0.0], "spin_dir": -1},
			{"motor_num": 5, "name": "M5 Ön-Sağ Dikey", "kind": "vert", "norm_pos": [0.7, 0.8, -0.75], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": 1},
			{"motor_num": 6, "name": "M6 Ön-Sol Dikey", "kind": "vert", "norm_pos": [-0.7, 0.8, -0.75], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": -1},
			{"motor_num": 7, "name": "M7 Arka-Sağ Dikey", "kind": "vert", "norm_pos": [0.7, 0.8, 0.75], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": -1},
			{"motor_num": 8, "name": "M8 Arka-Sol Dikey", "kind": "vert", "norm_pos": [-0.7, 0.8, 0.75], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": 1},
		],
	},
	{
		"id": 4,
		"name": "SimpleROV-3 (3 Motor)",
		"short_name": "SimpleROV-3",
		"motor_count": 3,
		"description_tr": "2 ileri yatay (sağ/sol) + 1 merkez dikey (temel 3-DoF gözlem).",
		"slots": [
			{"motor_num": 1, "name": "M1 Sağ İleri", "kind": "fwd", "norm_pos": [1.0, -0.5, 0.5], "rotation_deg": [0.0, 0.0, 0.0], "spin_dir": 1},
			{"motor_num": 2, "name": "M2 Sol İleri", "kind": "fwd", "norm_pos": [-1.0, -0.5, 0.5], "rotation_deg": [0.0, 0.0, 0.0], "spin_dir": -1},
			{"motor_num": 3, "name": "M3 Merkez Dikey", "kind": "vert", "norm_pos": [0.0, 0.8, 0.0], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": 1},
		],
	},
	{
		"id": 5,
		"name": "SimpleROV-4 (4 Motor)",
		"short_name": "SimpleROV-4",
		"motor_count": 4,
		"description_tr": "2 ileri yatay (sağ/sol) + 2 yan dikey (sağ/sol, 4-DoF).",
		"slots": [
			{"motor_num": 1, "name": "M1 Sağ İleri", "kind": "fwd", "norm_pos": [1.0, -0.5, 0.5], "rotation_deg": [0.0, 0.0, 0.0], "spin_dir": 1},
			{"motor_num": 2, "name": "M2 Sol İleri", "kind": "fwd", "norm_pos": [-1.0, -0.5, 0.5], "rotation_deg": [0.0, 0.0, 0.0], "spin_dir": -1},
			{"motor_num": 3, "name": "M3 Sağ Dikey", "kind": "vert", "norm_pos": [0.8, 0.8, 0.0], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": 1},
			{"motor_num": 4, "name": "M4 Sol Dikey", "kind": "vert", "norm_pos": [-0.8, 0.8, 0.0], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": -1},
		],
	},
	{
		"id": 6,
		"name": "SimpleROV-5 (5 Motor)",
		"short_name": "SimpleROV-5",
		"motor_count": 5,
		"description_tr": "2 ileri yatay (sağ/sol) + 2 yan dikey + 1 yanal (sway, 5-DoF).",
		"slots": [
			{"motor_num": 1, "name": "M1 Sağ İleri", "kind": "fwd", "norm_pos": [1.0, -0.5, 0.6], "rotation_deg": [0.0, 0.0, 0.0], "spin_dir": 1},
			{"motor_num": 2, "name": "M2 Sol İleri", "kind": "fwd", "norm_pos": [-1.0, -0.5, 0.6], "rotation_deg": [0.0, 0.0, 0.0], "spin_dir": -1},
			{"motor_num": 3, "name": "M3 Sağ Dikey", "kind": "vert", "norm_pos": [0.8, 0.8, 0.0], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": 1},
			{"motor_num": 4, "name": "M4 Sol Dikey", "kind": "vert", "norm_pos": [-0.8, 0.8, 0.0], "rotation_deg": [90.0, 0.0, 0.0], "spin_dir": -1},
			{"motor_num": 5, "name": "M5 Yanal (Sway)", "kind": "lat", "norm_pos": [0.0, -0.5, 0.0], "rotation_deg": [0.0, -90.0, 0.0], "spin_dir": 1},
		],
	},
]

const SNAP_AXES_DEG: Array[Vector3] = [
	Vector3(0.0, 0.0, 0.0),     # Forward (-Z)
	Vector3(0.0, 45.0, 0.0),    # Forward-Left
	Vector3(0.0, -45.0, 0.0),   # Forward-Right
	Vector3(0.0, 90.0, 0.0),    # Left (-X)
	Vector3(0.0, -90.0, 0.0),   # Right (+X)
	Vector3(0.0, 135.0, 0.0),   # Rear-Left
	Vector3(0.0, -135.0, 0.0),  # Rear-Right
	Vector3(0.0, 180.0, 0.0),   # Aft (+Z)
	Vector3(90.0, 0.0, 0.0),    # Up (+Y)
	Vector3(-90.0, 0.0, 0.0),   # Down (-Y)
]


static func get_frame_options() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for spec in FRAME_SPECS:
		out.append({
			"id": int(spec["id"]),
			"name": str(spec["name"]),
			"short_name": str(spec["short_name"]),
			"motor_count": int(spec["motor_count"]),
			"description_tr": str(spec["description_tr"]),
		})
	return out


static func _find_frame_spec(frame_id: int) -> Dictionary:
	for spec in FRAME_SPECS:
		if int(spec["id"]) == frame_id:
			return spec
	return {}


static func _extract_preserved_mount_dir(thruster: Dictionary) -> Vector3:
	var md_raw: Variant = thruster.get("cad_mount_dir", null)
	if md_raw is Array and (md_raw as Array).size() >= 3:
		var md := Vector3(float(md_raw[0]), float(md_raw[1]), float(md_raw[2]))
		if md.length_squared() > 1e-6:
			return md.normalized()
	var rot_arr: Array = thruster.get("rotation_deg", [0.0, 0.0, 0.0])
	var rz: float = float(rot_arr[2]) if rot_arr.size() > 2 else 0.0
	if absf(rz) > 1.0:
		var rx: float = float(rot_arr[0]) if rot_arr.size() > 0 else 0.0
		var ry: float = float(rot_arr[1]) if rot_arr.size() > 1 else 0.0
		var old_b := Basis.from_euler(Vector3(deg_to_rad(rx), deg_to_rad(ry), deg_to_rad(rz)), EULER_ORDER_YXZ)
		return (old_b * Vector3.UP).normalized()
	return Vector3.ZERO


static func _rot_arr_to_dir(rot_arr: Array) -> Vector3:
	var rx: float = float(rot_arr[0]) if rot_arr.size() > 0 else 0.0
	var ry: float = float(rot_arr[1]) if rot_arr.size() > 1 else 0.0
	var rz: float = float(rot_arr[2]) if rot_arr.size() > 2 else 0.0
	var b := Basis.from_euler(Vector3(deg_to_rad(rx), deg_to_rad(ry), deg_to_rad(rz)))
	return (b * Vector3(0.0, 0.0, -1.0)).normalized()


static func suggest_frame_for_thrusters(thrusters: Array[Dictionary]) -> int:
	var total: int = thrusters.size()
	var vert_cnt: int = 0
	var horiz_cnt: int = 0
	var diag_cnt: int = 0
	var ortho_cnt: int = 0
	var non_pure_lat_cnt: int = 0

	for t in thrusters:
		var d: Vector3 = ROVConfig.get_thruster_force_dir_local(t)
		if absf(d.y) >= VERT_DIR_THRESHOLD:
			vert_cnt += 1
			continue
		horiz_cnt += 1
		var hx: float = absf(d.x)
		var hz: float = absf(d.z)
		var hlen: float = sqrt(hx * hx + hz * hz)
		if hlen < 1e-4:
			continue
		var nx: float = hx / hlen
		var nz: float = hz / hlen
		if nx < 0.90:
			non_pure_lat_cnt += 1
		if nx >= 0.35 and nz >= 0.35:
			diag_cnt += 1
		elif nx >= 0.90 or nz >= 0.90:
			ortho_cnt += 1

	if total == 8:
		if horiz_cnt == 4 and vert_cnt == 4:
			if diag_cnt >= ortho_cnt and diag_cnt >= 2:
				return 2
			if ortho_cnt >= 2:
				return 3
		return 3 if (ortho_cnt > diag_cnt and ortho_cnt >= 2) else 2
	if total == 6:
		return 1 if non_pure_lat_cnt >= 3 else 0
	if total == 5:
		return 6
	if total == 4:
		return 5
	if total == 3:
		return 4

	if total >= 7:
		return 3 if (ortho_cnt > diag_cnt and ortho_cnt >= 2) else 2
	if total >= 5:
		return 1
	if total >= 4:
		return 5
	return 4


static func apply_frame_layout_preserving_positions(thrusters: Array[Dictionary], frame_id: int) -> Dictionary:
	var spec: Dictionary = _find_frame_spec(frame_id)
	if spec.is_empty():
		return {
			"ok": false,
			"frame_id": frame_id,
			"frame_name": "",
			"thrusters": [],
			"matched_count": 0,
			"expected_count": 0,
			"angle_fixes": 0,
			"max_angle_fix_deg": 0.0,
			"message": "Geçersiz ArduSub çerçeve kimliği: %d" % frame_id,
		}

	var frame_name: String = str(spec["name"])
	var slots: Array = spec["slots"]
	var m: int = thrusters.size()
	var n: int = slots.size()
	if m == 0:
		return {
			"ok": false,
			"frame_id": frame_id,
			"frame_name": frame_name,
			"thrusters": [],
			"matched_count": 0,
			"expected_count": n,
			"angle_fixes": 0,
			"max_angle_fix_deg": 0.0,
			"message": "Eşleştirilecek motor bulunamadı (%s)." % frame_name,
		}

	# Copy thrusters deeply so original CAD metadata & positions are never mutated externally
	var copies: Array[Dictionary] = []
	var positions: Array[Vector3] = []
	var directions: Array[Vector3] = []
	var centroid: Vector3 = Vector3.ZERO
	for t in thrusters:
		var cpy: Dictionary = t.duplicate(true)
		copies.append(cpy)
		var p: Vector3 = ROVConfig.get_thruster_pos_local(cpy)
		positions.append(p)
		directions.append(ROVConfig.get_thruster_force_dir_local(cpy))
		centroid += p
	centroid /= float(m)

	var max_dx: float = 0.0
	var max_dy: float = 0.0
	var max_dz: float = 0.0
	for p in positions:
		max_dx = maxf(max_dx, absf(p.x - centroid.x))
		max_dy = maxf(max_dy, absf(p.y - centroid.y))
		max_dz = maxf(max_dz, absf(p.z - centroid.z))
	var max_span: float = maxf(maxf(max_dx, max_dz), maxf(max_dy, 0.05))
	var min_axis_spread: float = maxf(0.025, max_span * 0.12)
	var use_x: bool = max_dx >= min_axis_spread
	var use_y: bool = max_dy >= min_axis_spread
	var use_z: bool = max_dz >= min_axis_spread

	var norm_positions: Array[Vector3] = []
	for p in positions:
		norm_positions.append(Vector3(
			(p.x - centroid.x) / max_dx if use_x else 0.0,
			(p.y - centroid.y) / max_dy if use_y else 0.0,
			(p.z - centroid.z) / max_dz if use_z else 0.0
		))

	# Build m x n assignment cost matrix combining normalized quadrant & axis orientation.
	# Orientation mismatch stays strong enough to beat inverted-Y layouts, yet finite so
	# SVD misclassifications can still pair by best overall spatial geometry.
	var cost_matrix: Array[PackedFloat64Array] = []
	for i in range(m):
		var row := PackedFloat64Array()
		row.resize(n)
		var np: Vector3 = norm_positions[i]
		var d: Vector3 = directions[i]
		for j in range(n):
			var slot: Dictionary = slots[j]
			var sp_arr: Array = slot["norm_pos"]
			var sp := Vector3(float(sp_arr[0]), float(sp_arr[1]), float(sp_arr[2]))
			var dx: float = np.x - sp.x
			var dy: float = np.y - sp.y
			var dz: float = np.z - sp.z
			var pos_cost: float = dx * dx + dz * dz + 0.20 * dy * dy

			var kind: String = str(slot["kind"])
			var dir_cost: float = 0.0
			if kind == "vert":
				dir_cost = (1.0 - absf(d.y)) * 2.2
			elif kind == "fwd":
				dir_cost = absf(d.y) * 2.2 + (1.0 - absf(d.z)) * 0.65
			elif kind == "lat":
				dir_cost = absf(d.y) * 2.2 + (1.0 - absf(d.x)) * 0.65
			else: # "vect" (45° corner horizontal)
				var s_dir: Vector3 = _rot_arr_to_dir(slot["rotation_deg"] as Array)
				# absf handles ±180° SVD axis-sign ambiguity on horizontal housings
				dir_cost = absf(d.y) * 2.2 + (1.0 - absf(d.dot(s_dir))) * 0.45

			row[j] = pos_cost + dir_cost
		cost_matrix.append(row)

	# Optimal global 1-to-1 assignment via rectangular-padded Hungarian algorithm
	var assignment: PackedInt32Array = _solve_hungarian_min_cost(cost_matrix, m, n)

	var angle_fixes: int = 0
	var max_angle_fix_deg: float = 0.0
	var matched_count: int = 0
	var matched_list: Array[Dictionary] = []
	var extra_list: Array[Dictionary] = []

	for i in range(m):
		var cpy: Dictionary = copies[i]
		var slot_idx: int = assignment[i]
		if slot_idx >= 0 and slot_idx < n:
			var slot: Dictionary = slots[slot_idx]
			var target_rot: Array = (slot["rotation_deg"] as Array).duplicate()
			var old_dir: Vector3 = directions[i]
			var new_dir: Vector3 = _rot_arr_to_dir(target_rot)
			var ang_deg: float = rad_to_deg(acos(clampf(old_dir.dot(new_dir), -1.0, 1.0)))
			if ang_deg > ANGLE_FIX_THRESHOLD_DEG:
				angle_fixes += 1
			if ang_deg > max_angle_fix_deg:
				max_angle_fix_deg = ang_deg

			cpy["motor_num"] = int(slot["motor_num"])
			cpy["name"] = str(slot["name"])
			var old_mount_dir: Vector3 = _extract_preserved_mount_dir(cpy)
			var t_rx: float = float(target_rot[0])
			var t_ry: float = float(target_rot[1])
			var new_roll: float = float(target_rot[2])
			if old_mount_dir.length_squared() > 1e-6:
				new_roll = CADOptimizer.compute_roll_deg_for_mount_dir(t_rx, t_ry, old_mount_dir)
				cpy["cad_mount_dir"] = [old_mount_dir.x, old_mount_dir.y, old_mount_dir.z]
			cpy["rotation_deg"] = [t_rx, t_ry, new_roll]
			cpy["spin_dir"] = int(slot["spin_dir"])
			matched_list.append(cpy)
			matched_count += 1
		else:
			extra_list.append(cpy)

	matched_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("motor_num", 999)) < int(b.get("motor_num", 999))
	)

	# Append any extra unmatched thrusters at the end labeled "Ek Motor"
	for k in range(extra_list.size()):
		var ext: Dictionary = extra_list[k]
		var extra_num: int = n + k + 1
		ext["motor_num"] = extra_num
		ext["name"] = "M%d Ek Motor" % extra_num
		matched_list.append(ext)

	var msg: String = ""
	if m == n:
		msg = "%s şablonu %d motora uygulandı (CAD konumları korundu, %d açı düzeltildi, maks. %.1f°)." % [
			frame_name, matched_count, angle_fixes, max_angle_fix_deg
		]
	elif m > n:
		msg = "⚠ Motor sayısı farklı: %d tespit / %d beklenen (%s). %d motor eşleştirildi, %d ek motor sonda korundu (%d açı düzeltildi)." % [
			m, n, frame_name, matched_count, extra_list.size(), angle_fixes
		]
	else:
		msg = "⚠ Motor sayısı farklı: %d tespit / %d beklenen (%s). %d motor eşleştirildi, %d yuva boş kaldı (%d açı düzeltildi)." % [
			m, n, frame_name, matched_count, n - matched_count, angle_fixes
		]

	return {
		"ok": true,
		"frame_id": frame_id,
		"frame_name": frame_name,
		"thrusters": matched_list,
		"matched_count": matched_count,
		"expected_count": n,
		"angle_fixes": angle_fixes,
		"max_angle_fix_deg": max_angle_fix_deg,
		"message": msg,
	}


static func snap_single_thruster_to_nearest_axis(thruster: Dictionary) -> Dictionary:
	var out: Dictionary = thruster.duplicate(true)
	var rot_arr: Array = out.get("rotation_deg", [0.0, 0.0, 0.0])
	# Snap raw rotation basis so any "reversed" flag retains its exact meaning
	var raw_dir: Vector3 = _rot_arr_to_dir(rot_arr)

	var best_rot: Vector3 = SNAP_AXES_DEG[0]
	var best_dot: float = -2.0
	for cand in SNAP_AXES_DEG:
		var cd: Vector3 = _rot_arr_to_dir([cand.x, cand.y, cand.z])
		var dp: float = raw_dir.dot(cd)
		if dp > best_dot:
			best_dot = dp
			best_rot = cand

	var old_mount_dir: Vector3 = _extract_preserved_mount_dir(out)
	var new_roll: float = best_rot.z
	if old_mount_dir.length_squared() > 1e-6:
		new_roll = CADOptimizer.compute_roll_deg_for_mount_dir(best_rot.x, best_rot.y, old_mount_dir)
		out["cad_mount_dir"] = [old_mount_dir.x, old_mount_dir.y, old_mount_dir.z]
	out["rotation_deg"] = [best_rot.x, best_rot.y, new_roll]
	return out


## Global minimum-cost 1-to-1 assignment (1-indexed Kuhn-Munkres / Hungarian).
## Pads rectangular inputs with 0.0 dummy entries so unmatched extras/slots have zero penalty.
## Returns array of length m mapping row i -> column j (or -1 if matched to a dummy column).
static func _solve_hungarian_min_cost(cost: Array[PackedFloat64Array], m: int, n: int) -> PackedInt32Array:
	var dim: int = maxi(m, n)
	var u := PackedFloat64Array()
	var v := PackedFloat64Array()
	var p := PackedInt32Array()
	var way := PackedInt32Array()
	u.resize(dim + 1)
	v.resize(dim + 1)
	p.resize(dim + 1)
	way.resize(dim + 1)
	u.fill(0.0)
	v.fill(0.0)
	p.fill(0)
	way.fill(0)

	var inf: float = 1e30
	for i in range(1, dim + 1):
		p[0] = i
		var j0: int = 0
		var minv := PackedFloat64Array()
		var used := PackedByteArray()
		minv.resize(dim + 1)
		used.resize(dim + 1)
		minv.fill(inf)
		used.fill(0)

		while true:
			used[j0] = 1
			var i0: int = p[j0]
			var delta: float = inf
			var j1: int = 0
			for j in range(1, dim + 1):
				if used[j] == 0:
					var c_ij: float = 0.0
					if i0 - 1 < m:
						c_ij = cost[i0 - 1][j - 1] if (j - 1 < n) else 1000.0
					var cur: float = c_ij - u[i0] - v[j]
					if cur < minv[j]:
						minv[j] = cur
						way[j] = j0
					if minv[j] < delta:
						delta = minv[j]
						j1 = j
			for j in range(dim + 1):
				if used[j] != 0:
					u[p[j]] += delta
					v[j] -= delta
				else:
					minv[j] -= delta
			j0 = j1
			if p[j0] == 0:
				break

		while true:
			var j_prev: int = way[j0]
			p[j0] = p[j_prev]
			j0 = j_prev
			if j0 == 0:
				break

	var result := PackedInt32Array()
	result.resize(m)
	result.fill(-1)
	for j in range(1, dim + 1):
		var row_idx: int = p[j] - 1
		if row_idx >= 0 and row_idx < m and j - 1 < n:
			result[row_idx] = j - 1
	return result
