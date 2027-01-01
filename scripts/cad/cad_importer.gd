class_name CADImporter
extends RefCounted

## Unified runtime CAD loader for .step/.stp (via scripts/tools/step_to_glb.py),
## .3mf (pure-GDScript ZIP+XML), .stl (ASCII & Binary), .obj (+ .mtl), and .glb / .gltf.
## Computes:
##   - Exact signed tetrahedral mesh volume (Liters) — overall AND per sub-part!
##   - Exact 3D volumetric centroid (CoB) — overall AND per sub-part!
##   - Exact polyhedral principal inertia tensor (Tonon 2004 formulas, normalized per kg)
##   - True projected cross-sectional drag areas (Ax, Ay, Az) from surface normals
##   - Per-part material density -> automatic composite Mass, CoG, CoB & Net Buoyancy
##   - Smart part-name component auto-detection (MOTOR_1..8, THRUSTER, KAMERA, CAMERA)

const MATERIAL_PRESETS: Array[Dictionary] = [
	{"id": "foam", "label": "Sentetik Köpük (450 kg/m³)", "density": 450.0},
	{"id": "acrylic_tube", "label": "Akrilik Hava Tüpü (320 kg/m³)", "density": 320.0},
	{"id": "hdpe", "label": "HDPE Plastik (960 kg/m³)", "density": 960.0},
	{"id": "camera", "label": "Kamera / Sensör (1300 kg/m³)", "density": 1300.0},
	{"id": "thruster", "label": "İtici Motor Podu (1600 kg/m³)", "density": 1600.0},
	{"id": "battery", "label": "LiPo Batarya Paketi (1850 kg/m³)", "density": 1850.0},
	{"id": "aluminum", "label": "Alüminyum 6061 (2700 kg/m³)", "density": 2700.0},
	{"id": "steel", "label": "Paslanmaz Çelik (7900 kg/m³)", "density": 7900.0},
	{"id": "lead", "label": "Kurşun Balast (11340 kg/m³)", "density": 11340.0},
]


const MAX_SURFACES_PER_MESH: int = 240
const ThreeMFImporterScript := preload("res://scripts/cad/threemf_importer.gd")


static func guess_material_preset_idx(part_name: String) -> int:
	# Decode ISO 10303-21 escapes & Turkish diacritics first, inspect leaf & nearest parent separately
	var clean_full: String = CADOptimizer.normalize_cad_name(part_name)
	var segs: PackedStringArray = clean_full.split("/", false)
	var u_leaf: String = segs[segs.size() - 1] if not segs.is_empty() else clean_full
	var u_near: String = ""
	for si in range(segs.size() - 2, -1, -1):
		u_near = segs[si]
		if not CADOptimizer.is_generic_body_name(u_near):
			break
	var leaf_is_generic: bool = CADOptimizer.is_generic_body_name(u_leaf)
	var u_primary: String = u_near if (leaf_is_generic and not u_near.is_empty()) else u_leaf
	var u_ctx: String = (u_primary + " " + u_leaf) if (leaf_is_generic and not u_near.is_empty()) else u_leaf

	# 1) Fasteners & bearings FIRST (so "Mitras:1/Broşlu Vida" -> Steel, NOT motor pod!)
	if _has_any_kw(u_ctx, PackedStringArray([
		"VIDA", "CIVATA", "SOMUN", "PUL", "RONDELA", "SCREW", "BOLT", "NUT", "WASHER",
		"RULMAN", "BEARING", "DIN912", "DIN934", "DIN125", "ISO4762", "ISO4032", "ANSI", "ASME",
		"BSHCS", "BHSFCHCS", "SETUSKUR", "SEGMAN", "PERCIN", "RIVET",
	])) or CADOptimizer._has_metric_thread_token(u_ctx):
		return 7 # Stainless / Steel

	# 2) Brackets, flanges, caps, mounts BEFORE motor (so "X dikey motor sabitleme" -> Al 6061, NOT motor!)
	if _has_any_kw(u_ctx, PackedStringArray([
		"SABITLEME", "SABITLEYICI", "APARAT", "BRACKET", "BRAKET", "MOUNT", "TUTUCU",
		"FLANS", "FLANGE", "KAPAK", "CAP", "PLAKA", "PLATE", "LEVHA", "BURUN", "NOSE",
		"KELEPCE", "CLAMP", "HOLDER", "SUPPORT", "DESTEK",
	])):
		if u_ctx.find("KROM") >= 0 or u_ctx.find("PASLANMAZ") >= 0 or u_ctx.find("STEEL") >= 0 or u_ctx.find("CELIK") >= 0:
			return 7 # Stainless / Steel
		return 6 # Al 6061

	# 3) Buoyancy foam
	if _has_any_kw(u_ctx, PackedStringArray(["KOPUK", "FOAM", "BUOY", "YUZDUR"])):
		return 0

	# 4) Profile / chassis / structural aluminum
	if _has_any_kw(u_ctx, PackedStringArray(["SIGMA", "PROFIL", "ALUMINYUM", "ALUM", "ALU", "6061", "7075", "SASI", "FRAME", "CHASSIS"])):
		return 6

	# 5) Sealed pressure enclosure tube (air-filled ~320 kg/m³)
	if _has_any_kw(u_ctx, PackedStringArray(["HAZNE", "TUP", "TUBE", "ENCLOSURE", "HOUSING_TUBE", "AKRILIK", "AKRIL", "ACRYL", "ELEKTRON", "CANISTER"])):
		return 1

	# 6) Camera / sensors
	if _has_any_kw(u_ctx, PackedStringArray(["KAMERA", "CAMERA", "CAM", "LENS", "SONAR", "DVL"])):
		return 3

	# 7) Battery pack
	if _has_any_kw(u_ctx, PackedStringArray(["BATARYA", "BATT", "LIPO", "PIL"])):
		return 5

	# 8) Explicit metals / ballast
	if _has_any_kw(u_ctx, PackedStringArray(["CELIK", "STEEL", "KROM", "PASLANMAZ"])):
		return 7
	if _has_any_kw(u_ctx, PackedStringArray(["KURSUN", "LEAD", "BALAST", "BALLAST"])):
		return 8

	# 9) Thruster motor pod (checked on leaf/near AND parent path as fallback)
	var u_motor_check: String = u_ctx + " " + clean_full
	if _has_any_kw(u_motor_check, PackedStringArray(["MOTOR", "MITRAS", "UTRAS", "T200", "T500", "M100", "M200", "THRUST", "ITICI", "PROP", "PERVANE"])):
		return 4

	return 2 # HDPE default


static func _has_any_kw(haystack: String, keywords: PackedStringArray) -> bool:
	for kw in keywords:
		if haystack.find(kw) >= 0:
			return true
	return false


static func is_hollow_enclosure_name(part_name: String) -> bool:
	var clean_full: String = CADOptimizer.normalize_cad_name(part_name)
	var segs: PackedStringArray = clean_full.split("/", false)
	var u_leaf: String = segs[segs.size() - 1] if not segs.is_empty() else clean_full
	var u_near: String = ""
	for si in range(segs.size() - 2, -1, -1):
		u_near = segs[si]
		if not CADOptimizer.is_generic_body_name(u_near):
			break
	var u_check: String = u_near if (CADOptimizer.is_generic_body_name(u_leaf) and not u_near.is_empty()) else u_leaf
	# Immediate sub-assembly cap/flange guard (e.g. "H100 Hazne/kapak/Bileşen1/SOLID")
	for si2 in range(segs.size() - 1, -1, -1):
		var sg: String = segs[si2]
		if _has_any_kw(sg, PackedStringArray(["KAPAK", "FLANS", "FLANGE", "LEVHA", "PLAKA", "VIDA", "SOMUN", "SABITLEME", "APARAT", "BRACKET", "IC_RAFI", "TUP_IC", "ELECTRONICS_TRAY", "INNER_TRAY", "AKTARICI"])):
			return false
	return _has_any_kw(u_check, PackedStringArray(["HAZNE", "TUP", "TUBE", "ENCLOSURE", "HOUSING_TUBE", "AKRILIK", "ACRYL", "CANISTER"]))


static func convert_step_to_cached_glb(step_path: String) -> Dictionary:
	var step_abs: String = ProjectSettings.globalize_path(step_path)
	if not FileAccess.file_exists(step_abs) and not FileAccess.file_exists(step_path):
		return {"ok": false, "error": "STEP dosyası bulunamadı: %s" % step_path}

	var script_abs: String = ProjectSettings.globalize_path("res://scripts/tools/step_to_glb.py")
	if not FileAccess.file_exists(script_abs):
		return {"ok": false, "error": "STEP dönüştürücü betiği bulunamadı: scripts/tools/step_to_glb.py"}

	var cache_dir_abs: String = ProjectSettings.globalize_path("user://cad_cache")
	DirAccess.make_dir_recursive_absolute(cache_dir_abs)

	var mtime: int = FileAccess.get_modified_time(step_abs)
	var path_hash: int = abs(step_abs.hash())
	var out_glb_abs: String = cache_dir_abs.path_join("%s_%d_%d_v2fc.glb" % [step_path.get_file().get_basename(), path_hash % 100000, mtime])

	if FileAccess.file_exists(out_glb_abs):
		return {"ok": true, "glb_path": out_glb_abs, "backend": "cached"}

	var last_err: String = ""
	for py_cmd in ["python", "python3", "py"]:
		var out_lines: Array = []
		var args := PackedStringArray([script_abs, step_abs, out_glb_abs])
		if py_cmd == "py":
			args = PackedStringArray(["-3", script_abs, step_abs, out_glb_abs])
		var exit_code: int = OS.execute(py_cmd, args, out_lines, true)
		var joined: String = "\n".join(PackedStringArray(out_lines)).strip_edges()
		if exit_code == 0 and FileAccess.file_exists(out_glb_abs):
			return {"ok": true, "glb_path": out_glb_abs, "backend": joined}
		last_err = joined if not joined.is_empty() else "exit_code=%d (%s)" % [exit_code, py_cmd]

	return {"ok": false, "error": "STEP -> GLB dönüşümü başarısız: %s" % last_err}


static func _axis_str_to_vec(ax: String) -> Vector3:
	match ax.strip_edges().to_upper():
		"+X", "X":
			return Vector3.RIGHT
		"-X":
			return Vector3.LEFT
		"+Y", "Y":
			return Vector3.UP
		"-Y":
			return Vector3.DOWN
		"+Z", "Z":
			return Vector3.BACK
		"-Z":
			return Vector3.FORWARD
	return Vector3.FORWARD


static func build_orientation_basis(bow_axis: String = "-Z", up_axis: String = "+Y", z_up: bool = false) -> Basis:
	var b_s: String = bow_axis.strip_edges().to_upper()
	var u_s: String = up_axis.strip_edges().to_upper()
	var z_corr: Basis = Basis(Vector3.RIGHT, -PI * 0.5) if z_up else Basis.IDENTITY
	if (b_s == "-Z" or b_s.is_empty()) and (u_s == "+Y" or u_s.is_empty()):
		return z_corr
	var src_fwd: Vector3 = _axis_str_to_vec(b_s)
	var src_up: Vector3 = _axis_str_to_vec(u_s)
	if absf(src_fwd.dot(src_up)) > 0.95:
		src_up = Vector3.UP if absf(src_fwd.y) < 0.9 else Vector3.BACK
	var src_right: Vector3 = src_fwd.cross(src_up).normalized()
	src_up = src_right.cross(src_fwd).normalized()
	# Map source (src_right, src_up, -src_fwd) -> Godot (+X, +Y, +Z) so src_fwd -> -Z, src_up -> +Y!
	var src_basis := Basis(src_right, src_up, -src_fwd)
	return src_basis.transposed() * z_corr


static func load_cad_file(
	path: String,
	scale_override: float = -1.0,
	z_up: bool = false,
	center_mesh: bool = true,
	tint_color: Color = Color(0.76, 0.11, 0.14, 1.0),
	bow_axis: String = "-Z",
	up_axis: String = "+Y"
) -> Dictionary:
	var ext: String = path.get_extension().to_lower()
	var surfaces: Array[Dictionary] = []
	var step_backend: String = ""
	var explicit_unit_scale: float = -1.0

	if ext == "step" or ext == "stp":
		var conv: Dictionary = convert_step_to_cached_glb(path)
		if not bool(conv.get("ok", false)):
			return conv
		step_backend = str(conv.get("backend", "step"))
		var res_step_gltf: Dictionary = _extract_gltf_surfaces(str(conv["glb_path"]))
		if not bool(res_step_gltf.get("ok", false)):
			return res_step_gltf
		for s in res_step_gltf.get("surfaces", []):
			if s is Dictionary:
				surfaces.append(s)
	elif ext == "3mf":
		var res_3mf: Dictionary = ThreeMFImporterScript.load_triangles(path)
		if not bool(res_3mf.get("ok", false)):
			return res_3mf
		step_backend = "3mf (%s)" % str(res_3mf.get("unit_name", "mm"))
		explicit_unit_scale = float(res_3mf.get("unit_scale_m", 0.001))
		for s in res_3mf.get("surfaces", []):
			if s is Dictionary:
				var sd3: Dictionary = s
				if not sd3.has("part_name"):
					sd3["part_name"] = path.get_file().get_basename()
				surfaces.append(sd3)
	elif ext == "stl":
		var res: Dictionary = STLImporter.load_triangles(path)
		if not bool(res.get("ok", false)):
			return res
		for s in res.get("surfaces", []):
			if s is Dictionary:
				var sd: Dictionary = s
				if not sd.has("part_name"):
					sd["part_name"] = path.get_file().get_basename()
				surfaces.append(sd)
	elif ext == "obj":
		var res_obj: Dictionary = OBJImporter.load_triangles(path)
		if not bool(res_obj.get("ok", false)):
			return res_obj
		for s in res_obj.get("surfaces", []):
			if s is Dictionary:
				var sd: Dictionary = s
				if not sd.has("part_name"):
					sd["part_name"] = str(sd.get("material_name", path.get_file().get_basename()))
				surfaces.append(sd)
	elif ext == "glb" or ext == "gltf":
		var res_gltf: Dictionary = _extract_gltf_surfaces(path)
		if not bool(res_gltf.get("ok", false)):
			return res_gltf
		for s in res_gltf.get("surfaces", []):
			if s is Dictionary:
				surfaces.append(s)
	else:
		return {"ok": false, "error": "Desteklenmeyen dosya biçimi (.%s). 3MF, GLB, GLTF, STEP, STP, STL veya OBJ kullanın." % ext}

	if surfaces.is_empty():
		return {"ok": false, "error": "CAD dosyası boş."}

	# 1) Raw AABB & exact file unit / automatic mm/cm/m scale detection
	var raw_aabb: AABB = _compute_surfaces_aabb(surfaces)
	var max_dim: float = maxf(raw_aabb.size.x, maxf(raw_aabb.size.y, raw_aabb.size.z))
	var used_scale: float = scale_override
	if used_scale <= 0.0:
		if explicit_unit_scale > 0.0:
			used_scale = explicit_unit_scale
		elif max_dim > 5.0:
			used_scale = 0.001 # mm -> m
		elif max_dim > 1.8:
			used_scale = 0.01 # cm -> m
		else:
			used_scale = 1.0 # m

	# 2) Bow/Up orientation alignment (or legacy Z-Up -> Y-Up) and scale
	var rot_basis: Basis = build_orientation_basis(bow_axis, up_axis, z_up)

	var transformed_surfaces: Array[Dictionary] = []
	var total_tris: int = 0
	for s_i in range(surfaces.size()):
		var s: Dictionary = surfaces[s_i]
		var v_in: PackedVector3Array = s["vertices"]
		var n_in: PackedVector3Array = s["normals"]
		var count: int = v_in.size()
		var v_out := PackedVector3Array()
		var n_out := PackedVector3Array()
		v_out.resize(count)
		n_out.resize(count)
		var flip_rot: bool = rot_basis.determinant() < 0.0
		for i in range(0, count, 3):
			if i + 2 < count:
				var rv0: Vector3 = (rot_basis * v_in[i]) * used_scale
				var rv1: Vector3 = (rot_basis * v_in[i + 1]) * used_scale
				var rv2: Vector3 = (rot_basis * v_in[i + 2]) * used_scale
				var rn0: Vector3 = (rot_basis * n_in[i]).normalized()
				var rn1: Vector3 = (rot_basis * n_in[i + 1]).normalized()
				var rn2: Vector3 = (rot_basis * n_in[i + 2]).normalized()
				if flip_rot:
					v_out[i] = rv0; v_out[i + 1] = rv2; v_out[i + 2] = rv1
					n_out[i] = rn0; n_out[i + 1] = rn2; n_out[i + 2] = rn1
				else:
					v_out[i] = rv0; v_out[i + 1] = rv1; v_out[i + 2] = rv2
					n_out[i] = rn0; n_out[i + 1] = rn1; n_out[i + 2] = rn2
			elif i < count:
				v_out[i] = (rot_basis * v_in[i]) * used_scale
				n_out[i] = (rot_basis * n_in[i]).normalized()
		total_tris += count / 3
		transformed_surfaces.append({
			"vertices": v_out,
			"normals": n_out,
			"color": s.get("color", Color(-1.0, -1.0, -1.0, 1.0)),
			"material_name": s.get("material_name", "cad"),
			"part_name": str(s.get("part_name", s.get("material_name", "PARCA_%d" % (s_i + 1)))),
		})

	# 3) Centering to bounding box midpoint
	var scaled_aabb: AABB = _compute_surfaces_aabb(transformed_surfaces)
	var center_offset: Vector3 = scaled_aabb.get_center() if center_mesh else Vector3.ZERO
	if center_mesh:
		for s in transformed_surfaces:
			var verts: PackedVector3Array = s["vertices"]
			for i in range(verts.size()):
				verts[i] -= center_offset
			s["vertices"] = verts
		scaled_aabb.position -= center_offset

	# 4) Local-origin tetrahedral Volume, Volumetric Centroid (CoB), Inertia Tensor & Projected Drag Areas
	#    computed per sub-part around its OWN AABB center (eliminates 33x open-mesh ghost volumes
	#    and prevents mirrored parts from canceling hull volume), AND bucketed render ArrayMesh
	#    guaranteed <= MAX_SURFACES_PER_MESH (240) surfaces per mesh (zero Godot 256-surface overflow!).
	var mesh := ArrayMesh.new()
	var surface_buckets: Array[ArrayMesh] = []
	var part_meshes: Array[ArrayMesh] = []
	var color_buckets: Dictionary = {} # quantized RGBA key -> {"verts", "norms", "color"}
	var color_bucket_keys: Array[String] = []
	var proj_area_acc := Vector3.ZERO
	var surface_area_m2: float = 0.0
	var all_points := PackedVector3Array()
	var parts_out: Array[Dictionary] = []
	var non_watertight_count: int = 0

	var total_vol_l: float = 0.0
	var global_cob_acc := Vector3.ZERO
	var part_inertias_local: Array[Vector3] = []
	var part_vols_m3: Array[float] = []
	var part_cents: Array[Vector3] = []

	for s_i in range(transformed_surfaces.size()):
		var s: Dictionary = transformed_surfaces[s_i]
		var verts: PackedVector3Array = s["vertices"]
		var norms: PackedVector3Array = s["normals"]
		if verts.size() < 3:
			continue

		# Pass 1: Part AABB so signed tetrahedra are evaluated relative to LOCAL center c_loc!
		var p_aabb := AABB(verts[0], Vector3.ZERO)
		for i in range(1, verts.size()):
			p_aabb = p_aabb.expand(verts[i])
		var c_loc: Vector3 = p_aabb.get_center()

		# Pass 2: Local-centered signed volume, centroid, and Tonon 2004 local second moments
		var p_signed_vol: float = 0.0
		var p_centroid_acc := Vector3.ZERO
		var p_ixx_acc: float = 0.0
		var p_iyy_acc: float = 0.0
		var p_izz_acc: float = 0.0

		for i in range(0, verts.size() - 2, 3):
			var v0: Vector3 = verts[i]
			var v1: Vector3 = verts[i + 1]
			var v2: Vector3 = verts[i + 2]

			var a: Vector3 = v0 - c_loc
			var b: Vector3 = v1 - c_loc
			var d: Vector3 = v2 - c_loc
			var cross_v: Vector3 = b.cross(d)
			var tri_vol6: float = a.dot(cross_v)
			var tet_v: float = tri_vol6 / 6.0
			p_signed_vol += tet_v
			p_centroid_acc += (a + b + d) * (tet_v * 0.25)

			var xx: float = a.x * a.x + b.x * b.x + d.x * d.x + a.x * b.x + b.x * d.x + d.x * a.x
			var yy: float = a.y * a.y + b.y * b.y + d.y * d.y + a.y * b.y + b.y * d.y + d.y * a.y
			var zz: float = a.z * a.z + b.z * b.z + d.z * d.z + a.z * b.z + b.z * d.z + d.z * a.z
			var w_i: float = tri_vol6 / 60.0
			p_ixx_acc += (yy + zz) * w_i
			p_iyy_acc += (xx + zz) * w_i
			p_izz_acc += (xx + yy) * w_i

			# Surface area & projected cross-sectional areas (0.5 * sum |n_k| * A_tri)
			var face_cross: Vector3 = (v1 - v0).cross(v2 - v0)
			var area: float = face_cross.length() * 0.5
			if area > 1e-9:
				surface_area_m2 += area
				var fn: Vector3 = face_cross / (area * 2.0)
				proj_area_acc.x += absf(fn.x) * area * 0.5
				proj_area_acc.y += absf(fn.y) * area * 0.5
				proj_area_acc.z += absf(fn.z) * area * 0.5

		all_points.append_array(verts)

		var col: Color = s.get("color", Color(-1.0, -1.0, -1.0, 1.0))
		if col.r < 0.0:
			col = tint_color

		# Individual 1-surface ArrayMesh per part (for selection, gizmos, highlighting)
		var p_mesh := ArrayMesh.new()
		var p_arr: Array = []
		p_arr.resize(Mesh.ARRAY_MAX)
		p_arr[Mesh.ARRAY_VERTEX] = verts
		p_arr[Mesh.ARRAY_NORMAL] = norms
		p_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, p_arr)
		var p_mat: StandardMaterial3D = PBRMaterials.get_syntactic_foam(col, 3.0).duplicate() as StandardMaterial3D
		p_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		p_mesh.surface_set_material(0, p_mat)
		part_meshes.append(p_mesh)

		# Color-bucketed merged surface for primary render mesh (strictly <= MAX_SURFACES_PER_MESH!)
		var qr: int = int(round(clampf(col.r, 0.0, 1.0) * 12.0))
		var qg: int = int(round(clampf(col.g, 0.0, 1.0) * 12.0))
		var qb: int = int(round(clampf(col.b, 0.0, 1.0) * 12.0))
		var bkey: String = "%d_%d_%d" % [qr, qg, qb]
		if not color_buckets.has(bkey):
			if color_bucket_keys.size() >= MAX_SURFACES_PER_MESH:
				# Merge into closest existing color bucket so we never exceed 240 surfaces
				var best_key: String = color_bucket_keys[0]
				var best_d2: float = 1e9
				for ek in color_bucket_keys:
					var ec: Color = color_buckets[ek]["color"] as Color
					var d2: float = (ec.r - col.r) * (ec.r - col.r) + (ec.g - col.g) * (ec.g - col.g) + (ec.b - col.b) * (ec.b - col.b)
					if d2 < best_d2:
						best_d2 = d2
						best_key = ek
				bkey = best_key
			else:
				color_bucket_keys.append(bkey)
				color_buckets[bkey] = {
					"verts": PackedVector3Array(),
					"norms": PackedVector3Array(),
					"color": col,
					"surf_idx": color_bucket_keys.size() - 1,
				}
		var cb: Dictionary = color_buckets[bkey]
		var cb_v: PackedVector3Array = cb["verts"]
		cb_v.append_array(verts)
		cb["verts"] = cb_v
		var cb_n: PackedVector3Array = cb["norms"]
		cb_n.append_array(norms)
		cb["norms"] = cb_n
		var surf_idx: int = int(cb["surf_idx"])

		# Clamped local-origin part volume & centroid with watertight check
		var aabb_vol_l: float = maxf(0.0, p_aabb.size.x * p_aabb.size.y * p_aabb.size.z * 1000.0)
		var p_abs_vol_m3: float = absf(p_signed_vol)
		var raw_vol_l: float = p_abs_vol_m3 * 1000.0
		var is_watertight: bool = true
		var p_vol_l: float = clampf(raw_vol_l, 0.0, aabb_vol_l)
		var p_cent: Vector3 = c_loc

		if p_abs_vol_m3 > 1e-9:
			p_cent = c_loc + (p_centroid_acc / p_signed_vol)
			if not p_aabb.grow(0.01).has_point(p_cent):
				p_cent = c_loc
				is_watertight = false
			if raw_vol_l > aabb_vol_l * 1.08:
				is_watertight = false
		else:
			is_watertight = false
			p_vol_l = clampf(aabb_vol_l * 0.45, 0.0001, aabb_vol_l) if aabb_vol_l > 0.0 else 0.0001

		if p_vol_l < 0.0001 and aabb_vol_l > 0.0:
			p_vol_l = minf(aabb_vol_l, 0.0001)
		if not is_watertight:
			non_watertight_count += 1

		var eff_m3: float = maxf(1e-8, p_vol_l * 0.001)
		var p_sign: float = 1.0 if p_signed_vol >= 0.0 else -1.0
		var p_in_loc: Vector3
		if p_abs_vol_m3 > 1e-9 and is_watertight:
			var dc: Vector3 = p_cent - c_loc
			p_in_loc = Vector3(
				maxf(1e-5, (p_ixx_acc * p_sign) / p_abs_vol_m3 - (dc.y * dc.y + dc.z * dc.z)),
				maxf(1e-5, (p_iyy_acc * p_sign) / p_abs_vol_m3 - (dc.x * dc.x + dc.z * dc.z)),
				maxf(1e-5, (p_izz_acc * p_sign) / p_abs_vol_m3 - (dc.x * dc.x + dc.y * dc.y))
			)
		else:
			var ps: Vector3 = p_aabb.size
			p_in_loc = Vector3(
				maxf(1e-5, (ps.y * ps.y + ps.z * ps.z) / 12.0),
				maxf(1e-5, (ps.x * ps.x + ps.z * ps.z) / 12.0),
				maxf(1e-5, (ps.x * ps.x + ps.y * ps.y) / 12.0)
			)

		total_vol_l += p_vol_l
		global_cob_acc += p_cent * p_vol_l
		part_vols_m3.append(eff_m3)
		part_cents.append(p_cent)
		part_inertias_local.append(p_in_loc)

		var pname: String = CADOptimizer.decode_iso10303_escapes(str(s.get("part_name", "PARCA_%d" % (s_i + 1))))
		var mat_preset_idx: int = guess_material_preset_idx(pname)
		var def_density: float = float(MATERIAL_PRESETS[mat_preset_idx]["density"])
		var is_hollow: bool = is_hollow_enclosure_name(pname)
		var outer_disp_l: float = 0.0
		if is_hollow:
			var dims: Array[float] = [p_aabb.size.x, p_aabb.size.y, p_aabb.size.z]
			dims.sort()
			var d_avg: float = 0.5 * (dims[0] + dims[1])
			var cyl_l: float = PI * (d_avg * 0.5) * (d_avg * 0.5) * dims[2] * 1000.0
			if dims[0] > 0.025 and dims[1] / maxf(dims[0], 1e-4) < 1.35:
				outer_disp_l = clampf(cyl_l, p_vol_l, aabb_vol_l)
			else:
				outer_disp_l = clampf(aabb_vol_l * 0.85, p_vol_l, aabb_vol_l)

		parts_out.append({
			"name": pname,
			"surface_idx": surf_idx,
			"bucket_idx": 0,
			"mesh": p_mesh,
			"volume_liters": p_vol_l,
			"aabb_volume_liters": aabb_vol_l,
			"is_watertight": is_watertight,
			"is_hollow_enclosure": is_hollow,
			"outer_displacement_l": outer_disp_l,
			"centroid": p_cent,
			"aabb": p_aabb,
			"size": p_aabb.size,
			"color": col,
			"material_preset_idx": mat_preset_idx,
			"density_kg_m3": def_density,
			"vertices": verts,
			"normals": norms,
			"tri_count": verts.size() / 3,
			"render_visible": true,
			"vis_class": CADOptimizer.PartVisClass.KEEP_VISIBLE,
			"role_physics": CADOptimizer.PhysicsRole.WETTED_EXTERIOR,
			"sub_role": CADOptimizer.ThrusterSubRole.SUBROLE_NONE,
			"is_acrylic": false,
		})

	# Finalize color-bucketed primary ArrayMesh (<= 240 surfaces guaranteed!)
	for bk in color_bucket_keys:
		var cb_fin: Dictionary = color_buckets[bk]
		var bv: PackedVector3Array = cb_fin["verts"]
		var bn: PackedVector3Array = cb_fin["norms"]
		if bv.size() < 3:
			continue
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = bv
		arr[Mesh.ARRAY_NORMAL] = bn
		var bi: int = mesh.get_surface_count()
		if bi >= MAX_SURFACES_PER_MESH:
			break
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var bcol: Color = cb_fin["color"] as Color
		var bmat: StandardMaterial3D = PBRMaterials.get_syntactic_foam(bcol, 3.0).duplicate() as StandardMaterial3D
		bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mesh.surface_set_material(bi, bmat)
	surface_buckets.append(mesh)

	var volume_liters: float = total_vol_l
	var abs_vol_m3: float = total_vol_l * 0.001
	var centroid_cob := Vector3.ZERO
	var inertia_per_kg := Vector3.ZERO

	if abs_vol_m3 > 0.00025:
		centroid_cob = global_cob_acc / total_vol_l
		# Parallel axis theorem from local-centered positive part inertias
		var ix_sum: float = 0.0
		var iy_sum: float = 0.0
		var iz_sum: float = 0.0
		for pi in range(part_vols_m3.size()):
			var vm: float = part_vols_m3[pi]
			var il: Vector3 = part_inertias_local[pi]
			var dr: Vector3 = part_cents[pi] - centroid_cob
			ix_sum += vm * (il.x + dr.y * dr.y + dr.z * dr.z)
			iy_sum += vm * (il.y + dr.x * dr.x + dr.z * dr.z)
			iz_sum += vm * (il.z + dr.x * dr.x + dr.y * dr.y)
		inertia_per_kg = Vector3(
			maxf(0.004, ix_sum / abs_vol_m3),
			maxf(0.004, iy_sum / abs_vol_m3),
			maxf(0.004, iz_sum / abs_vol_m3)
		)
	else:
		volume_liters = max(0.5, scaled_aabb.size.x * scaled_aabb.size.y * scaled_aabb.size.z * 1000.0 * 0.42)
		var s_sz: Vector3 = scaled_aabb.size
		inertia_per_kg = Vector3((s_sz.y * s_sz.y + s_sz.z * s_sz.z) / 12.0, (s_sz.x * s_sz.x + s_sz.z * s_sz.z) / 12.0, (s_sz.x * s_sz.x + s_sz.y * s_sz.y) / 12.0)

	var drag_areas := Vector3(
		maxf(0.015, proj_area_acc.x if proj_area_acc.x > 0.008 else scaled_aabb.size.y * scaled_aabb.size.z * 0.65),
		maxf(0.015, proj_area_acc.y if proj_area_acc.y > 0.008 else scaled_aabb.size.x * scaled_aabb.size.z * 0.65),
		maxf(0.015, proj_area_acc.z if proj_area_acc.z > 0.008 else scaled_aabb.size.x * scaled_aabb.size.y * 0.65)
	)

	var hull_shape: Shape3D = _build_safe_convex_shape(all_points, scaled_aabb)

	# 5) ROVLab v3/v4 CAD Optimization classification, thruster/enclosure detection & wet/enclosed physics
	var opt_summary: Dictionary = CADOptimizer.classify_parts(parts_out, scaled_aabb)
	var thruster_clusters: Array[Dictionary] = CADOptimizer.cluster_thruster_assemblies(parts_out, scaled_aabb)
	var detected_enclosures: Array[Dictionary] = CADOptimizer.detect_pressure_enclosures(parts_out, scaled_aabb)
	var compound_shapes: Array[Shape3D] = CADOptimizer.build_compound_convex_shapes(parts_out, scaled_aabb, 10)
	var mass_bal: Dictionary = CADOptimizer.compute_wetted_and_enclosed_mass_balance(parts_out, 1025.0)

	return {
		"ok": true,
		"mesh": mesh,
		"part_meshes": part_meshes,
		"surface_buckets": surface_buckets,
		"all_watertight": non_watertight_count == 0,
		"non_watertight_count": non_watertight_count,
		"aabb": scaled_aabb,
		"detected_scale": used_scale,
		"detected_unit_scale": used_scale,
		"triangle_count": total_tris,
		"volume_liters": volume_liters,
		"wetted_volume_liters": float(mass_bal["displaced_volume_liters"]),
		"centroid_cob": centroid_cob,
		"wetted_cob": mass_bal["cob_offset"],
		"inertia_per_kg": inertia_per_kg,
		"surface_area_m2": surface_area_m2,
		"drag_areas": drag_areas,
		"collision_shape": hull_shape,
		"compound_shapes": compound_shapes,
		"parts": parts_out,
		"optimization_summary": opt_summary,
		"thruster_clusters": thruster_clusters,
		"detected_enclosures": detected_enclosures,
		"step_backend": step_backend,
	}


static func compute_assembly_mass_balance(parts: Array[Dictionary], water_density: float = 1025.0) -> Dictionary:
	return CADOptimizer.compute_wetted_and_enclosed_mass_balance(parts, water_density)


static func make_thruster_from_part(part: Dictionary, thruster_index: int) -> Dictionary:
	var pname: String = str(part.get("name", "MOTOR_%d" % (thruster_index + 1)))
	var cent: Vector3 = part.get("centroid", Vector3.ZERO) as Vector3
	var psize: Vector3 = part.get("size", Vector3(0.07, 0.07, 0.09)) as Vector3
	var rot_deg := Vector3.ZERO
	var u: String = pname.to_upper()

	# Infer smart thruster orientation from part name and elongated principal axis!
	var is_vertical: bool = (
		u.find("VERT") >= 0 or u.find("DIKEY") >= 0 or u.find("HEAVE") >= 0
		or psize.y > maxf(psize.x, psize.z) * 1.15
	)
	if is_vertical:
		rot_deg = Vector3(90.0, 0.0, 0.0) # Thrust upward (+Y)
	elif psize.x > maxf(psize.y, psize.z) * 1.25:
		rot_deg = Vector3(0.0, -90.0, 0.0) # Pure lateral sway thruster
	elif absf(cent.x) > 0.08 and absf(cent.z) > 0.08:
		# Classic 45° vectored corner placement based on quadrant
		var yaw_v: float = 45.0 if (cent.x * cent.z < 0.0) else -45.0
		rot_deg = Vector3(0.0, yaw_v, 0.0)

	var spin: int = 1 if (thruster_index % 2 == 0) else -1
	return ROVConfig.make_thruster_from_preset(pname, cent, rot_deg, CADOptimizer.detect_thruster_brand(pname), spin)


static func auto_detect_components_from_parts(parts: Array[Dictionary], hull_aabb: AABB = AABB()) -> Dictionary:
	var detected_thrusters: Array[Dictionary] = []
	var detected_cameras: Array[Dictionary] = []
	var matched_names: Array[String] = []

	var effective_aabb: AABB = hull_aabb
	if effective_aabb.size.length() < 0.01:
		var has_b: bool = false
		for p in parts:
			var pa: AABB = p.get("aabb", AABB()) as AABB
			if pa.size.length() > 0.001:
				effective_aabb = pa if not has_b else effective_aabb.merge(pa)
				has_b = true

	# Use v3 4-stage clusterer so Nozzle + Propeller + hidden Core become ONE single thruster!
	var clusters: Array[Dictionary] = CADOptimizer.cluster_thruster_assemblies(parts, effective_aabb)
	if not clusters.is_empty():
		detected_thrusters = CADOptimizer.build_thrusters_from_clusters(clusters)
		for cl in clusters:
			matched_names.append(str(cl.get("label", "MOTOR")))
	else:
		for p in parts:
			var pname: String = str(p.get("name", ""))
			var u: String = CADOptimizer.normalize_cad_name(pname)
			if u.find("MOTOR") >= 0 or u.find("THRUST") >= 0 or u.find("ITICI") >= 0:
				detected_thrusters.append(make_thruster_from_part(p, detected_thrusters.size()))
				matched_names.append(pname)

	for p in parts:
		var pname: String = str(p.get("name", ""))
		var u: String = CADOptimizer.normalize_cad_name(pname)
		if u.find("KAMERA") >= 0 or u.find("CAMERA") >= 0 or u.find("FPV") >= 0 or u.begins_with("CAM"):
			var cent: Vector3 = p.get("centroid", Vector3(0.0, 0.01, -0.22)) as Vector3
			detected_cameras.append({
				"name": pname,
				"position": [cent.x, cent.y, cent.z],
				"tilt_deg": -5.0,
				"fov": 96.0,
			})
			matched_names.append(pname)

	return {
		"thrusters": detected_thrusters,
		"thruster_clusters": clusters,
		"cameras": detected_cameras,
		"matched_parts": matched_names,
	}


static func _extract_gltf_surfaces(path: String) -> Dictionary:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = doc.append_from_file(path, state)
	if err != OK:
		return {"ok": false, "error": "GLB/GLTF dosyası yüklenemedi (Hata kodu: %d)." % err}
	var scene_root: Node = doc.generate_scene(state)
	if scene_root == null:
		return {"ok": false, "error": "GLB/GLTF sahnesi oluşturulamadı."}

	var surfaces: Array[Dictionary] = []
	_collect_meshes_recursive(scene_root, Transform3D.IDENTITY, "", surfaces)
	scene_root.free()

	if surfaces.is_empty():
		return {"ok": false, "error": "GLB/GLTF içinde 3D ağ (Mesh) bulunamadı."}
	return {"ok": true, "surfaces": surfaces}


static func _collect_meshes_recursive(node: Node, parent_xform: Transform3D, path_prefix: String, out_surfaces: Array[Dictionary]) -> void:
	var xform: Transform3D = parent_xform
	if node is Node3D:
		xform = parent_xform * (node as Node3D).transform

	var nname: String = str(node.name)
	var is_generic_root: bool = (
		nname.is_empty()
		or nname == "STEP_Assembly"
		or nname == "Scene"
		or nname == "RootNode"
		or nname.begins_with("MeshInstance")
		or nname.begins_with("@")
	)
	var next_prefix: String = path_prefix
	if not is_generic_root and not (node is MeshInstance3D):
		next_prefix = nname if path_prefix.is_empty() else "%s/%s" % [path_prefix, nname]

	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			var normal_basis: Basis = xform.basis.inverse().transposed()
			var leaf_name: String = str(mi.name)
			if leaf_name.is_empty() or leaf_name.begins_with("MeshInstance"):
				if mi.get_parent() != null:
					leaf_name = str(mi.get_parent().name)
			var base_part_name: String = leaf_name if path_prefix.is_empty() else "%s/%s" % [path_prefix, leaf_name]
			for s_idx in range(mi.mesh.get_surface_count()):
				var arrays: Array = mi.mesh.surface_get_arrays(s_idx)
				if arrays.size() <= Mesh.ARRAY_VERTEX or not (arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array):
					continue
				var v_raw: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var n_raw: PackedVector3Array = PackedVector3Array()
				if arrays.size() > Mesh.ARRAY_NORMAL and arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array:
					n_raw = arrays[Mesh.ARRAY_NORMAL]

				var verts := PackedVector3Array()
				var norms := PackedVector3Array()
				var flip_winding: bool = xform.basis.determinant() < 0.0

				var has_indices: bool = arrays.size() > Mesh.ARRAY_INDEX and arrays[Mesh.ARRAY_INDEX] is PackedInt32Array and (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0
				if has_indices:
					var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
					verts.resize(indices.size())
					norms.resize(indices.size())
					for k in range(indices.size()):
						var vi: int = indices[k]
						verts[k] = xform * v_raw[vi]
						norms[k] = (normal_basis * n_raw[vi]).normalized() if vi < n_raw.size() else Vector3.UP
				else:
					verts.resize(v_raw.size())
					norms.resize(v_raw.size())
					for k in range(v_raw.size()):
						verts[k] = xform * v_raw[k]
						norms[k] = (normal_basis * n_raw[k]).normalized() if k < n_raw.size() else Vector3.UP

				if flip_winding:
					# Restore outward winding after negative-determinant mirror transform
					for k in range(0, verts.size() - 2, 3):
						var tv: Vector3 = verts[k + 1]
						verts[k + 1] = verts[k + 2]
						verts[k + 2] = tv
						var tn: Vector3 = norms[k + 1]
						norms[k + 1] = norms[k + 2]
						norms[k + 2] = tn

				var col := Color(-1.0, -1.0, -1.0, 1.0)
				var mat: Material = mi.get_active_material(s_idx)
				if mat is StandardMaterial3D:
					col = (mat as StandardMaterial3D).albedo_color

				var p_lbl: String = base_part_name if mi.mesh.get_surface_count() == 1 else "%s_%d" % [base_part_name, s_idx + 1]
				out_surfaces.append({
					"vertices": verts,
					"normals": norms,
					"color": col,
					"material_name": "gltf_%d" % s_idx,
					"part_name": p_lbl,
				})

	for child in node.get_children():
		_collect_meshes_recursive(child, xform, next_prefix, out_surfaces)


static func _compute_surfaces_aabb(surfaces: Array[Dictionary]) -> AABB:
	var has_pt: bool = false
	var aabb := AABB()
	for s in surfaces:
		var verts: PackedVector3Array = s["vertices"]
		for p in verts:
			if not has_pt:
				aabb = AABB(p, Vector3.ZERO)
				has_pt = true
			else:
				aabb = aabb.expand(p)
	if not has_pt:
		return AABB(Vector3(-0.2, -0.12, -0.24), Vector3(0.4, 0.24, 0.48))
	return aabb


static func _build_safe_convex_shape(all_points: PackedVector3Array, aabb: AABB) -> Shape3D:
	if all_points.size() < 4 or aabb.size.length() < 0.02:
		var box := BoxShape3D.new()
		box.size = Vector3(max(0.15, aabb.size.x), max(0.10, aabb.size.y), max(0.15, aabb.size.z))
		return box

	var sampled := PackedVector3Array()
	var max_samples: int = 320
	var step: int = maxi(1, all_points.size() / max_samples)
	for i in range(0, all_points.size(), step):
		sampled.append(all_points[i])
		if sampled.size() >= max_samples:
			break

	for ix in [0.0, 1.0]:
		for iy in [0.0, 1.0]:
			for iz in [0.0, 1.0]:
				sampled.append(aabb.position + Vector3(aabb.size.x * ix, aabb.size.y * iy, aabb.size.z * iz))

	var convex := ConvexPolygonShape3D.new()
	convex.points = sampled
	return convex
