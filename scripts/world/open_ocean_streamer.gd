class_name OpenOceanStreamer
extends Node3D

## Infinite Chunk-Streamed Open Ocean Bathymetry & Environment Streamer (Faz 5):
##   - Streams a 3x3 grid (768x768 m) of 256x256 m seabed chunks continuously around the active vessel
##   - Deterministic seeded continental shelf bathymetry (-16 m to -48 m, ~-22 m near origin)
##   - Zero-seam chunk borders (identical global height & analytical normals across edges)
##   - Sculpted 16x16 ArrayMesh seabed + ConcavePolygonShape3D collider per chunk
##   - Low-draw-call MultiMesh seabed reef boulders + shallow-ridge kelp patches + wave-bobbing spar buoys
##   - Floating-origin shift support (origin_offset_xz) for jitter-free multi-kilometer ocean sailing

const CHUNK_SIZE_M: float = 256.0
const ACTIVE_RADIUS_CHUNKS: int = 1
const UNLOAD_RADIUS_CHUNKS: int = 2
const GRID_SUBDIV: int = 16

var world_seed: int = 42026
var origin_offset_xz: Vector2 = Vector2.ZERO

var _seabed_mat: Material = null
var _rock_mat: StandardMaterial3D = null
var _kelp_mat: ShaderMaterial = null
var _buoy_red_mat: StandardMaterial3D = null
var _buoy_green_mat: StandardMaterial3D = null
var _buoy_white_mat: StandardMaterial3D = null
var _buoy_metal_mat: StandardMaterial3D = null
var _buoy_led_red: StandardMaterial3D = null
var _buoy_led_green: StandardMaterial3D = null
var _boulder_mesh: ArrayMesh = null
var _kelp_blade_mesh: PlaneMesh = null

var _chunks: Dictionary = {} # Vector2i(cx, cz) -> Dictionary{root, buoys}
var _last_focus_chunk: Vector2i = Vector2i(999999, 999999)
var _initialized: bool = false


static func sample_seabed_height(wx: float, wz: float, seed_val: int) -> float:
	## Deterministic rolling continental shelf bathymetry in [-48.0, -16.0] m.
	## Smooth multi-octave swells, rolling hills, broad submarine canyons & seamount ridges;
	## smoothly blended toward ~-22.0 m near global origin (0, 0) for comfortable test dives.
	var s_abs: int = absi(seed_val)
	var s1: float = float((s_abs * 13 + 7) % 1009) * 0.0062831853
	var s2: float = float((s_abs * 29 + 31) % 1013) * 0.0062831853
	var s3: float = float((s_abs * 53 + 97) % 1019) * 0.0062831853
	var s4: float = float((s_abs * 79 + 43) % 1021) * 0.0062831853

	# Broad continental shelf swells (~400-700 m wavelength)
	var swell_a: float = sin(wx * 0.0082 + wz * 0.0059 + s1) * 0.56 + cos(wx * 0.0051 - wz * 0.0088 + s2) * 0.44
	# Medium rolling seafloor hills (~150-240 m wavelength)
	var hill_b: float = sin(wx * 0.022 - wz * 0.016 + s2 * 1.3) * 0.52 + cos(wx * 0.018 + wz * 0.025 + s3) * 0.48
	# Smooth submarine canyon troughs (domain-warped broad channels)
	var canyon_arg: float = wx * 0.0068 - wz * 0.0054 + sin(wz * 0.0092 + s1) * 0.85 + s3
	var canyon_t: float = 1.0 - smoothstep(0.0, 0.50, absf(sin(canyon_arg)))
	# Rounded rocky seamount ridges (~80-120 m wavelength)
	var ridge_raw: float = 0.5 + 0.5 * (sin(wx * 0.044 + wz * 0.033 + s4) * cos(wx * 0.029 - wz * 0.049 + s1))
	var seamount: float = (ridge_raw * ridge_raw) * 2.0 - 1.0
	# Subtle gentle seabed undulation (~50-75 m wavelength — smooth, no jagged spikes)
	var micro: float = sin(wx * 0.095 + wz * 0.072 + s4) * 0.55 + cos(wx * 0.078 - wz * 0.112 + s2) * 0.45

	var depth: float = -30.2 + swell_a * 6.8 + hill_b * 3.6 - canyon_t * 4.8 + seamount * 3.2 + micro * 0.85
	depth = clampf(depth, -48.0, -16.0)

	# Comfortable ~-22 m continental shelf terrace around global origin (0, 0)
	var d2_origin: float = wx * wx + wz * wz
	if d2_origin < 36000.0:
		var origin_blend: float = exp(-d2_origin / (75.0 * 75.0))
		var origin_target: float = -22.0 + micro * 0.55
		depth = lerpf(depth, origin_target, origin_blend)

	# Subtle seabed smoothing around Ana Liman harbor, islands, MV Anatolia & SS Marmara wreck
	# Keeps global bathymetry strictly inside [-48.0, -16.0] m while preventing clipping or floating skirts.
	var d2_harbor: float = wx * wx + (wz - 4.0) * (wz - 4.0)
	if d2_harbor < 7200.0:
		var h_blend: float = exp(-d2_harbor / (46.0 * 46.0))
		depth = lerpf(depth, -19.0, h_blend * 0.92)

	var d2_wreck: float = (wx + 42.0) * (wx + 42.0) + (wz + 195.0) * (wz + 195.0)
	if d2_wreck < 3600.0:
		var w_blend: float = exp(-d2_wreck / (28.0 * 28.0))
		depth = lerpf(depth, -20.0, w_blend * 0.96)

	var d2_ship: float = (wx - 115.0) * (wx - 115.0) + (wz + 155.0) * (wz + 155.0)
	if d2_ship < 4900.0:
		var s_blend: float = exp(-d2_ship / (32.0 * 32.0))
		depth = lerpf(depth, -18.5, s_blend * 0.96)

	# Gently shoal seabed toward -16.5 m under each sculpted island footprint
	var isl_fener_d2: float = (wx + 135.0) * (wx + 135.0) + (wz + 145.0) * (wz + 145.0)
	if isl_fener_d2 < 8100.0:
		depth = lerpf(depth, -16.5, exp(-isl_fener_d2 / (62.0 * 62.0)) * 0.92)
	var isl_kuzey_d2: float = (wx - 165.0) * (wx - 165.0) + (wz + 240.0) * (wz + 240.0)
	if isl_kuzey_d2 < 4900.0:
		depth = lerpf(depth, -16.5, exp(-isl_kuzey_d2 / (44.0 * 44.0)) * 0.92)
	var isl_bati_d2: float = (wx + 280.0) * (wx + 280.0) + (wz - 95.0) * (wz - 95.0)
	if isl_bati_d2 < 12100.0:
		depth = lerpf(depth, -16.5, exp(-isl_bati_d2 / (78.0 * 78.0)) * 0.92)

	return clampf(depth, -48.0, -16.0)


static func _is_in_landmark_clear_zone(gx: float, gz: float, pad_m: float = 0.0) -> bool:
	# Harbor & channel mouth
	if gx > -42.0 - pad_m and gx < 40.0 + pad_m and gz > -34.0 - pad_m and gz < 40.0 + pad_m:
		return true
	# 3 sculpted islands + 2 sea-stacks
	if Vector2(gx + 135.0, gz + 145.0).length() < 60.0 + pad_m:
		return true
	if Vector2(gx - 165.0, gz + 240.0).length() < 42.0 + pad_m:
		return true
	if Vector2(gx + 280.0, gz - 95.0).length() < 74.0 + pad_m:
		return true
	if Vector2(gx - 250.0, gz + 60.0).length() < 20.0 + pad_m:
		return true
	if Vector2(gx - 40.0, gz + 340.0).length() < 22.0 + pad_m:
		return true
	# MV Anatolia berth & SS Marmara wreck pad
	if Vector2(gx - 115.0, gz + 155.0).length() < 28.0 + pad_m:
		return true
	if Vector2(gx + 42.0, gz + 195.0).length() < 22.0 + pad_m:
		return true
	# Slalom course water
	if gx > 32.0 - pad_m and gx < 166.0 + pad_m and gz > -84.0 - pad_m and gz < 86.0 + pad_m:
		return true
	return false


func setup(seed_val: int, seabed_mat: Material = null) -> void:
	clear_all()
	world_seed = seed_val if seed_val != 0 else 42026
	origin_offset_xz = Vector2.ZERO
	_last_focus_chunk = Vector2i(999999, 999999)

	if seabed_mat != null:
		_seabed_mat = seabed_mat
	else:
		var sh := load("res://shaders/seabed_caustics.gdshader") as Shader
		if sh != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter("caustic_intensity", 0.68)
			sm.set_shader_parameter("caustic_color", Color(0.54, 0.84, 0.96, 1.0))
			_seabed_mat = sm
		else:
			var fallback := StandardMaterial3D.new()
			fallback.albedo_color = Color(0.36, 0.37, 0.33)
			fallback.roughness = 0.92
			_seabed_mat = fallback

	_ensure_shared_assets()
	_initialized = true


func _ensure_shared_assets() -> void:
	if _rock_mat == null:
		_rock_mat = PBRMaterials.get_rock_material(Color(0.44, 0.48, 0.50), 0.52)
	if _boulder_mesh == null:
		_boulder_mesh = ProceduralMeshes.build_organic_boulder(1.0, 29, 0.65)
	if _kelp_mat == null:
		var ksh := load("res://shaders/kelp_sway.gdshader") as Shader
		if ksh != null:
			_kelp_mat = ShaderMaterial.new()
			_kelp_mat.shader = ksh
	if _kelp_blade_mesh == null:
		_kelp_blade_mesh = PlaneMesh.new()
		_kelp_blade_mesh.size = Vector2(0.34, 3.6)
		_kelp_blade_mesh.subdivide_depth = 8
		_kelp_blade_mesh.orientation = PlaneMesh.FACE_Z
	if _buoy_red_mat == null:
		_buoy_red_mat = PBRMaterials.get_syntactic_foam(Color(0.84, 0.18, 0.16), 2.5)
	if _buoy_green_mat == null:
		_buoy_green_mat = PBRMaterials.get_syntactic_foam(Color(0.14, 0.66, 0.34), 2.5)
	if _buoy_white_mat == null:
		_buoy_white_mat = PBRMaterials.get_syntactic_foam(Color(0.88, 0.91, 0.94), 2.5)
	if _buoy_metal_mat == null:
		_buoy_metal_mat = PBRMaterials.get_brushed_metal(Color(0.30, 0.34, 0.38), 0.72, 0.36)
	if _buoy_led_red == null:
		_buoy_led_red = PBRMaterials.get_emissive_led(Color(1.0, 0.28, 0.18), 2.4)
	if _buoy_led_green == null:
		_buoy_led_green = PBRMaterials.get_emissive_led(Color(0.20, 0.98, 0.48), 2.4)


func get_global_xz(local_pos: Vector3) -> Vector2:
	return Vector2(local_pos.x + origin_offset_xz.x, local_pos.z + origin_offset_xz.y)


func sample_height_local(local_x: float, local_z: float) -> float:
	return sample_seabed_height(local_x + origin_offset_xz.x, local_z + origin_offset_xz.y, world_seed)


func get_loaded_chunk_count() -> int:
	return _chunks.size()


func get_loaded_chunk_coords() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for k in _chunks.keys():
		if k is Vector2i:
			out.append(k as Vector2i)
	return out


func set_current_vec(current_vec: Vector3) -> void:
	if _kelp_mat != null:
		_kelp_mat.set_shader_parameter("current_vec", current_vec)


func update_streaming(focus_local_pos: Vector3, sim_time: float, wave_amp: float) -> void:
	if not _initialized:
		setup(world_seed, _seabed_mat)

	var g_xz: Vector2 = get_global_xz(focus_local_pos)
	var fcx: int = int(floor((g_xz.x + CHUNK_SIZE_M * 0.5) / CHUNK_SIZE_M))
	var fcz: int = int(floor((g_xz.y + CHUNK_SIZE_M * 0.5) / CHUNK_SIZE_M))
	var focus_chunk := Vector2i(fcx, fcz)

	if focus_chunk != _last_focus_chunk or _chunks.is_empty():
		_last_focus_chunk = focus_chunk
		# Load all missing chunks inside ACTIVE_RADIUS_CHUNKS (3x3 = 9 chunks)
		for dz in range(-ACTIVE_RADIUS_CHUNKS, ACTIVE_RADIUS_CHUNKS + 1):
			for dx in range(-ACTIVE_RADIUS_CHUNKS, ACTIVE_RADIUS_CHUNKS + 1):
				var key := Vector2i(fcx + dx, fcz + dz)
				if not _chunks.has(key):
					_chunks[key] = _build_chunk(key.x, key.y)

		# Free chunks strictly beyond UNLOAD_RADIUS_CHUNKS (radius > 2)
		var to_unload: Array[Vector2i] = []
		for k in _chunks.keys():
			var ck: Vector2i = k as Vector2i
			if absi(ck.x - fcx) > UNLOAD_RADIUS_CHUNKS or absi(ck.y - fcz) > UNLOAD_RADIUS_CHUNKS:
				to_unload.append(ck)
		for ck in to_unload:
			var entry: Dictionary = _chunks[ck] as Dictionary
			var root_n: Node3D = entry.get("root") as Node3D
			if root_n != null and is_instance_valid(root_n):
				if root_n.get_parent() == self:
					remove_child(root_n)
				root_n.queue_free()
			_chunks.erase(ck)

	# Bob decorative surface navigation spar buoys smoothly on ocean waves
	for k in _chunks.keys():
		var entry: Dictionary = _chunks[k] as Dictionary
		var root_n: Node3D = entry.get("root") as Node3D
		if root_n == null or not is_instance_valid(root_n):
			continue
		var buoys: Array = entry.get("buoys", [])
		for bd in buoys:
			var bdict := bd as Dictionary
			var bnode: Node3D = bdict.get("node") as Node3D
			if bnode == null or not is_instance_valid(bnode):
				continue
			var lxz: Vector2 = bdict.get("local_xz", Vector2.ZERO) as Vector2
			var wx: float = root_n.position.x + lxz.x
			var wz: float = root_n.position.z + lxz.y
			var wy: float = UnderwaterWorld.get_wave_height(wx, wz, sim_time, wave_amp)
			var h_dx: float = UnderwaterWorld.get_wave_height(wx + 0.6, wz, sim_time, wave_amp) - wy
			var h_dz: float = UnderwaterWorld.get_wave_height(wx, wz + 0.6, sim_time, wave_amp) - wy
			var phase: float = float(bdict.get("phase", 0.0))
			bnode.position = Vector3(lxz.x, wy, lxz.y)
			bnode.rotation = Vector3(
				clampf(h_dz * 0.35 + sin(sim_time * 1.15 + phase) * 0.04, -0.32, 0.32),
				phase,
				clampf(-h_dx * 0.35 + cos(sim_time * 0.95 + phase) * 0.04, -0.32, 0.32)
			)


func apply_origin_shift(shift_xz: Vector3) -> void:
	var sxz := Vector3(shift_xz.x, 0.0, shift_xz.z)
	if sxz.length_squared() < 1e-8:
		return
	origin_offset_xz += Vector2(sxz.x, sxz.z)
	for k in _chunks.keys():
		var entry: Dictionary = _chunks[k] as Dictionary
		var root_n: Node3D = entry.get("root") as Node3D
		if root_n != null and is_instance_valid(root_n):
			root_n.position -= sxz


func clear_all() -> void:
	for k in _chunks.keys():
		var entry: Dictionary = _chunks[k] as Dictionary
		var root_n: Node3D = entry.get("root") as Node3D
		if root_n != null and is_instance_valid(root_n):
			if root_n.get_parent() == self:
				remove_child(root_n)
			root_n.queue_free()
	_chunks.clear()
	_last_focus_chunk = Vector2i(999999, 999999)
	origin_offset_xz = Vector2.ZERO
	_initialized = false


func _build_chunk(cx: int, cz: int) -> Dictionary:
	var chunk_root := Node3D.new()
	chunk_root.name = "OceanChunk_%d_%d" % [cx, cz]

	var center_gx: float = float(cx) * CHUNK_SIZE_M
	var center_gz: float = float(cz) * CHUNK_SIZE_M
	var half_sz: float = CHUNK_SIZE_M * 0.5
	chunk_root.position = Vector3(center_gx - origin_offset_xz.x, 0.0, center_gz - origin_offset_xz.y)

	# 1) Sculpted 16x16 Seabed ArrayMesh + ConcavePolygonShape3D Collider
	var n: int = GRID_SUBDIV
	var stride: int = n + 1
	var pts: Array[Vector3] = []
	var nrms: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	pts.resize(stride * stride)
	nrms.resize(stride * stride)
	uvs.resize(stride * stride)

	var eps: float = 1.5
	for iz in range(stride):
		var tz: float = float(iz) / float(n)
		var lz: float = lerpf(-half_sz, half_sz, tz)
		var gz: float = center_gz + lz
		for ix in range(stride):
			var tx: float = float(ix) / float(n)
			var lx: float = lerpf(-half_sz, half_sz, tx)
			var gx: float = center_gx + lx
			var hy: float = sample_seabed_height(gx, gz, world_seed)
			var idx: int = iz * stride + ix
			pts[idx] = Vector3(lx, hy, lz)

			var hl: float = sample_seabed_height(gx - eps, gz, world_seed)
			var hr: float = sample_seabed_height(gx + eps, gz, world_seed)
			var hd: float = sample_seabed_height(gx, gz - eps, world_seed)
			var hu: float = sample_seabed_height(gx, gz + eps, world_seed)
			nrms[idx] = Vector3(hl - hr, 2.0 * eps, hd - hu).normalized()
			uvs[idx] = Vector2(gx / 32.0, gz / 32.0)

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var tex_uvs := PackedVector2Array()
	var tri_verts: int = n * n * 6
	verts.resize(tri_verts)
	norms.resize(tri_verts)
	tex_uvs.resize(tri_verts)

	var k: int = 0
	for iz in range(n):
		for ix in range(n):
			var i00: int = iz * stride + ix
			var i10: int = i00 + 1
			var i01: int = i00 + stride
			var i11: int = i01 + 1

			verts[k] = pts[i00]; norms[k] = nrms[i00]; tex_uvs[k] = uvs[i00]
			verts[k + 1] = pts[i10]; norms[k + 1] = nrms[i10]; tex_uvs[k + 1] = uvs[i10]
			verts[k + 2] = pts[i11]; norms[k + 2] = nrms[i11]; tex_uvs[k + 2] = uvs[i11]
			verts[k + 3] = pts[i00]; norms[k + 3] = nrms[i00]; tex_uvs[k + 3] = uvs[i00]
			verts[k + 4] = pts[i11]; norms[k + 4] = nrms[i11]; tex_uvs[k + 4] = uvs[i11]
			verts[k + 5] = pts[i01]; norms[k + 5] = nrms[i01]; tex_uvs[k + 5] = uvs[i01]
			k += 6

	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = tex_uvs

	var seabed_mesh := ArrayMesh.new()
	seabed_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)

	var terrain_body := StaticBody3D.new()
	terrain_body.name = "SeabedBody"
	terrain_body.collision_layer = 1
	terrain_body.collision_mask = 1

	var terrain_mi := MeshInstance3D.new()
	terrain_mi.name = "SeabedMesh"
	terrain_mi.mesh = seabed_mesh
	terrain_mi.material_override = _seabed_mat
	terrain_body.add_child(terrain_mi)

	var col_shape := CollisionShape3D.new()
	var trimesh_shape: Shape3D = seabed_mesh.create_trimesh_shape()
	if trimesh_shape is ConcavePolygonShape3D:
		(trimesh_shape as ConcavePolygonShape3D).backface_collision = true
	col_shape.shape = trimesh_shape
	terrain_body.add_child(col_shape)
	chunk_root.add_child(terrain_body)

	# Deterministic chunk RNG
	var rng := RandomNumberGenerator.new()
	var seed_mix: int = ((cx * 73856093) ^ (cz * 19349663) ^ (world_seed * 83492791)) & 0x7FFFFFFF
	rng.seed = seed_mix if seed_mix != 0 else 1337

	# 2) Procedural Seabed Reef Boulders (Single MultiMeshInstance3D + lightweight sphere colliders)
	var boulder_xforms: Array[Transform3D] = []
	var boulder_rads: Array[float] = []
	var boulder_count: int = rng.randi_range(8, 12)
	for _bi in range(boulder_count):
		var lx: float = rng.randf_range(-half_sz + 12.0, half_sz - 12.0)
		var lz: float = rng.randf_range(-half_sz + 12.0, half_sz - 12.0)
		var gx: float = center_gx + lx
		var gz: float = center_gz + lz
		if gx * gx + gz * gz < 22.0 * 22.0 or _is_in_landmark_clear_zone(gx, gz, 0.0):
			continue
		var hy: float = sample_seabed_height(gx, gz, world_seed)
		var rad: float = rng.randf_range(1.4, 4.2)
		var b_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis.from_scale(Vector3(rad, rad * rng.randf_range(0.75, 1.15), rad))
		boulder_xforms.append(Transform3D(b_basis, Vector3(lx, hy + rad * 0.18, lz)))
		boulder_rads.append(rad)

	if not boulder_xforms.is_empty():
		var b_mmi := MultiMeshInstance3D.new()
		b_mmi.name = "ReefBoulders"
		var b_mm := MultiMesh.new()
		b_mm.transform_format = MultiMesh.TRANSFORM_3D
		b_mm.mesh = _boulder_mesh
		b_mm.instance_count = boulder_xforms.size()
		var rock_col_body := StaticBody3D.new()
		rock_col_body.name = "ReefBoulderColliders"
		rock_col_body.collision_layer = 1
		rock_col_body.collision_mask = 1
		for bi in range(boulder_xforms.size()):
			var xf: Transform3D = boulder_xforms[bi]
			b_mm.set_instance_transform(bi, xf)
			var cs := CollisionShape3D.new()
			var sph := SphereShape3D.new()
			sph.radius = boulder_rads[bi] * 0.72
			cs.shape = sph
			cs.position = xf.origin
			rock_col_body.add_child(cs)
		b_mmi.multimesh = b_mm
		b_mmi.material_override = _rock_mat
		chunk_root.add_child(b_mmi)
		chunk_root.add_child(rock_col_body)

	# 3) Swaying Kelp Patches on Shallower Ridges (depth < 26 m -> hy > -26.0)
	var kelp_xforms: Array[Transform3D] = []
	for _ki in range(18):
		var lx: float = rng.randf_range(-half_sz + 14.0, half_sz - 14.0)
		var lz: float = rng.randf_range(-half_sz + 14.0, half_sz - 14.0)
		var gx: float = center_gx + lx
		var gz: float = center_gz + lz
		var hy: float = sample_seabed_height(gx, gz, world_seed)
		if hy > -26.0:
			var blades: int = rng.randi_range(3, 5)
			for bj in range(blades):
				var ox: float = rng.randf_range(-0.65, 0.65)
				var oz: float = rng.randf_range(-0.65, 0.65)
				var sc_y: float = rng.randf_range(0.75, 1.35)
				var k_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis.from_scale(Vector3(1.0, sc_y, 1.0))
				kelp_xforms.append(Transform3D(k_basis, Vector3(lx + ox, hy + 1.70 * sc_y, lz + oz)))

	if not kelp_xforms.is_empty() and _kelp_mat != null:
		var k_mmi := MultiMeshInstance3D.new()
		k_mmi.name = "ShallowRidgeKelp"
		var k_mm := MultiMesh.new()
		k_mm.transform_format = MultiMesh.TRANSFORM_3D
		k_mm.mesh = _kelp_blade_mesh
		k_mm.instance_count = kelp_xforms.size()
		for ki in range(kelp_xforms.size()):
			k_mm.set_instance_transform(ki, kelp_xforms[ki])
		k_mmi.multimesh = k_mm
		k_mmi.material_override = _kelp_mat
		k_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk_root.add_child(k_mmi)

	# 4) Occasional Distant Floating Navigation Spar Buoys on Surface (rich sailing motion parallax!)
	var chunk_buoys: Array[Dictionary] = []
	var buoy_count: int = 2 if rng.randf() < 0.45 else 1
	for bi in range(buoy_count):
		var lx: float = rng.randf_range(-half_sz + 24.0, half_sz - 24.0)
		var lz: float = rng.randf_range(-half_sz + 24.0, half_sz - 24.0)
		var gx: float = center_gx + lx
		var gz: float = center_gz + lz
		if gx * gx + gz * gz < 55.0 * 55.0 or _is_in_landmark_clear_zone(gx, gz, 8.0):
			continue
		var is_port: bool = ((cx + cz + bi) % 2 == 0)
		var bnode: Node3D = _build_nav_spar_buoy(is_port)
		bnode.name = "NavSparBuoy_%d" % bi
		bnode.position = Vector3(lx, 0.0, lz)
		chunk_root.add_child(bnode)
		chunk_buoys.append({
			"node": bnode,
			"local_xz": Vector2(lx, lz),
			"phase": rng.randf_range(0.0, TAU),
		})

	add_child(chunk_root)
	return {
		"root": chunk_root,
		"buoys": chunk_buoys,
	}


func _build_nav_spar_buoy(is_port_red: bool) -> Node3D:
	var root := Node3D.new()
	var body_mat: StandardMaterial3D = _buoy_red_mat if is_port_red else _buoy_green_mat
	var led_mat: StandardMaterial3D = _buoy_led_red if is_port_red else _buoy_led_green

	# Submerged ballast skirt + floating hull collar
	var float_collar := MeshInstance3D.new()
	var fc_cyl := CylinderMesh.new()
	fc_cyl.top_radius = 0.46
	fc_cyl.bottom_radius = 0.52
	fc_cyl.height = 0.72
	fc_cyl.radial_segments = 14
	float_collar.mesh = fc_cyl
	float_collar.position = Vector3(0.0, -0.04, 0.0)
	float_collar.material_override = body_mat
	root.add_child(float_collar)

	# White reflective waterline band
	var band := MeshInstance3D.new()
	var b_cyl := CylinderMesh.new()
	b_cyl.top_radius = 0.48
	b_cyl.bottom_radius = 0.48
	b_cyl.height = 0.18
	b_cyl.radial_segments = 14
	band.mesh = b_cyl
	band.position = Vector3(0.0, 0.22, 0.0)
	band.material_override = _buoy_white_mat
	root.add_child(band)

	# Tapered maritime spar mast
	var mast := MeshInstance3D.new()
	var m_cyl := CylinderMesh.new()
	m_cyl.top_radius = 0.08
	m_cyl.bottom_radius = 0.16
	m_cyl.height = 1.95
	m_cyl.radial_segments = 10
	mast.mesh = m_cyl
	mast.position = Vector3(0.0, 1.25, 0.0)
	mast.material_override = body_mat
	root.add_child(mast)

	# Radar reflector cross-fins
	var refl := MeshInstance3D.new()
	var r_box := BoxMesh.new()
	r_box.size = Vector3(0.36, 0.36, 0.04)
	refl.mesh = r_box
	refl.position = Vector3(0.0, 1.85, 0.0)
	refl.material_override = _buoy_metal_mat
	root.add_child(refl)

	# Top maritime beacon globe (emissive — zero dynamic light cost for ambient nav buoys)
	var lamp := MeshInstance3D.new()
	var l_sph := SphereMesh.new()
	l_sph.radius = 0.12
	l_sph.height = 0.24
	lamp.mesh = l_sph
	lamp.position = Vector3(0.0, 2.32, 0.0)
	lamp.material_override = led_mat
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(lamp)

	return root
