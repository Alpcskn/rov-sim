class_name ProceduralMeshes
extends RefCounted

## Procedural sculpted 3D ArrayMesh builders to replace flat primitive boxes & cylinders:
##   - True hollow airfoil Kort Nozzle (open interior bore!)
##   - Twisted 3-blade hydrodynamic propeller
##   - Fusiform sculpted fish (body + dorsal & forked tail fins)
##   - Displaced organic boulders & hydrothermal smoker chimneys
##   - Tapered beveled fairing, catamaran pontoons, shipwreck hull & volumetric light cones

static var _mesh_cache: Dictionary = {}


static func build_hollow_kort_nozzle(
	inner_r: float = 0.038,
	outer_r: float = 0.046,
	length: float = 0.060,
	segments: int = 24
) -> ArrayMesh:
	var key: String = "kort_%.3f_%.3f_%.3f_%d" % [inner_r, outer_r, length, segments]
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh

	# Profile loop (r, z) in cylindrical coordinates forming a smooth hydrodynamic Kort duct cross-section
	var hl: float = length * 0.5
	var mid_r: float = (inner_r + outer_r) * 0.5
	var profile: Array[Vector2] = [
		Vector2(inner_r + 0.002, -hl),           # Intake inner lip
		Vector2(inner_r, -hl * 0.55),            # Inner throat front
		Vector2(inner_r, hl * 0.60),             # Inner throat rear
		Vector2(inner_r + 0.0015, hl),           # Exit inner lip
		Vector2(mid_r + 0.001, hl),              # Exit rim
		Vector2(outer_r - 0.001, hl * 0.72),     # Outer taper rear
		Vector2(outer_r, 0.0),                   # Outer belly
		Vector2(outer_r + 0.0015, -hl * 0.65),   # Flared intake outer bell
		Vector2(mid_r + 0.002, -hl),             # Intake rim
	]

	var mesh := _lathe_z(profile, segments)
	_mesh_cache[key] = mesh
	return mesh


static func build_twisted_propeller_blade(
	hub_r: float = 0.012,
	tip_r: float = 0.036,
	chord: float = 0.018,
	pitch_deg_root: float = 38.0,
	pitch_deg_tip: float = 18.0
) -> ArrayMesh:
	var key: String = "propblade_%.3f_%.3f" % [hub_r, tip_r]
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var slices: int = 6
	var prev_le := Vector3.ZERO
	var prev_te := Vector3.ZERO
	var prev_mid_f := Vector3.ZERO
	var prev_mid_b := Vector3.ZERO

	for i in range(slices + 1):
		var t: float = float(i) / float(slices)
		var r: float = lerpf(hub_r, tip_r, t)
		# Elliptical blade width distribution (wider mid-span, rounded tip)
		var w_fac: float = sin(clampf(t * 0.85 + 0.12, 0.08, 0.98) * PI)
		var half_c: float = chord * 0.5 * maxf(0.28, w_fac)
		var thick: float = lerpf(0.0026, 0.0009, t)
		var pitch: float = deg_to_rad(lerpf(pitch_deg_root, pitch_deg_tip, t))
		var sweep: float = sin(t * PI) * 0.004

		var cx: float = cos(pitch)
		var sx: float = sin(pitch)
		var le := Vector3(-half_c * cx + sweep, r, -half_c * sx)
		var te := Vector3(half_c * cx + sweep, r, half_c * sx)
		var mid_f := Vector3(sweep - thick * sx, r, thick * cx)
		var mid_b := Vector3(sweep + thick * sx, r, -thick * cx)

		if i > 0:
			# Front airfoil half (LE -> Mid_F -> TE)
			_add_quad(st, prev_le, prev_mid_f, mid_f, le)
			_add_quad(st, prev_mid_f, prev_te, te, mid_f)
			# Back airfoil half (TE -> Mid_B -> LE)
			_add_quad(st, prev_te, prev_mid_b, mid_b, te)
			_add_quad(st, prev_mid_b, prev_le, le, mid_b)

		prev_le = le
		prev_te = te
		prev_mid_f = mid_f
		prev_mid_b = mid_b

	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[key] = mesh
	return mesh


static func build_sculpted_fish(length: float = 0.28) -> ArrayMesh:
	var key: String = "fish_%.2f" % length
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Cross-sections along Z from nose (-L/2) to tail (+L/2)
	# Each station: [z_norm (-0.5..0.5), half_width, half_height, y_offset]
	var stations: Array = [
		[-0.50, 0.002, 0.004, 0.000],
		[-0.36, 0.022, 0.036, 0.002],
		[-0.14, 0.032, 0.054, 0.004],
		[0.10,  0.024, 0.044, 0.002],
		[0.30,  0.009, 0.018, 0.000],
		[0.42,  0.004, 0.012, 0.000],
		[0.54,  0.002, 0.052, 0.000], # Forked caudal fin flare
	]
	var ring_n: int = 8
	var rings: Array[Array] = []
	for s in stations:
		var z: float = float(s[0]) * length
		var rx: float = float(s[1]) * (length / 0.28)
		var ry: float = float(s[2]) * (length / 0.28)
		var yo: float = float(s[3]) * (length / 0.28)
		var ring: Array[Vector3] = []
		for k in range(ring_n):
			var ang: float = float(k) * TAU / float(ring_n)
			ring.append(Vector3(cos(ang) * rx, sin(ang) * ry + yo, z))
		rings.append(ring)

	for si in range(rings.size() - 1):
		var r0: Array = rings[si]
		var r1: Array = rings[si + 1]
		for k in range(ring_n):
			var kn: int = (k + 1) % ring_n
			_add_quad(st, r0[k] as Vector3, r0[kn] as Vector3, r1[kn] as Vector3, r1[k] as Vector3)

	# Dorsal fin
	var df0 := Vector3(0.0, 0.048, -0.04) * (length / 0.28)
	var df1 := Vector3(0.0, 0.095, 0.02) * (length / 0.28)
	var df2 := Vector3(0.0, 0.034, 0.07) * (length / 0.28)
	_add_tri_double(st, df0, df1, df2)

	# Pectoral fins (left & right)
	for side in [-1.0, 1.0]:
		var pf0 := Vector3(side * 0.026, -0.012, -0.04) * (length / 0.28)
		var pf1 := Vector3(side * 0.072, -0.028, 0.02) * (length / 0.28)
		var pf2 := Vector3(side * 0.024, -0.016, 0.03) * (length / 0.28)
		_add_tri_double(st, pf0, pf1, pf2)

	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[key] = mesh
	return mesh


static func build_organic_boulder(radius: float = 1.2, seed_val: int = 17, squash_y: float = 0.68) -> ArrayMesh:
	var key: String = "boulder_%.2f_%d_%.2f" % [radius, seed_val, squash_y]
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh

	var fn := FastNoiseLite.new()
	fn.seed = seed_val
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = 0.9
	fn.fractal_octaves = 3

	var sph := SphereMesh.new()
	sph.radius = radius
	sph.height = radius * 2.0
	sph.radial_segments = 14
	sph.rings = 10

	var arrays: Array = sph.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in range(verts.size()):
		var v: Vector3 = verts[i]
		var dir: Vector3 = v.normalized()
		var n: float = fn.get_noise_3dv(dir * 1.8)
		var disp: float = 1.0 + n * 0.34
		var p: Vector3 = v * disp
		p.y *= squash_y
		if p.y < -radius * squash_y * 0.55:
			p.y = -radius * squash_y * 0.55 # Flatten base slightly to sit cleanly on seafloor
		verts[i] = p

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for idx in indices:
		st.add_vertex(verts[idx])
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[key] = mesh
	return mesh


static func build_hydrothermal_chimney(height: float = 3.6, base_r: float = 1.15, top_r: float = 0.32, seed_val: int = 99) -> ArrayMesh:
	var key: String = "vent_%.1f_%.2f_%d" % [height, base_r, seed_val]
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh

	var fn := FastNoiseLite.new()
	fn.seed = seed_val
	fn.frequency = 1.6
	fn.fractal_octaves = 3

	var rings_n: int = 12
	var segs: int = 14
	var rings: Array[Array] = []
	for ry in range(rings_n + 1):
		var t: float = float(ry) / float(rings_n)
		var y: float = t * height
		var base_rad: float = lerpf(base_r, top_r, pow(t, 0.72))
		var ring: Array[Vector3] = []
		for s in range(segs):
			var ang: float = float(s) * TAU / float(segs)
			var n: float = fn.get_noise_3d(cos(ang) * 1.5, t * 3.0, sin(ang) * 1.5)
			var r: float = base_rad * (1.0 + n * 0.28)
			ring.append(Vector3(cos(ang) * r, y, sin(ang) * r))
		rings.append(ring)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ry in range(rings_n):
		var r0: Array = rings[ry]
		var r1: Array = rings[ry + 1]
		for s in range(segs):
			var sn: int = (s + 1) % segs
			_add_quad(st, r0[s] as Vector3, r0[sn] as Vector3, r1[sn] as Vector3, r1[s] as Vector3)

	# Crater rim inward funnel
	var top_ring: Array = rings[rings_n]
	var inner_c := Vector3(0.0, height - 0.35, 0.0)
	for s in range(segs):
		var sn: int = (s + 1) % segs
		st.add_vertex(top_ring[s] as Vector3)
		st.add_vertex(top_ring[sn] as Vector3)
		st.add_vertex(inner_c)

	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[key] = mesh
	return mesh


static func build_shipwreck_hull(length: float = 12.5, beam: float = 4.4, depth: float = 2.6) -> ArrayMesh:
	var key: String = "wreck_hull_%.1f_%.1f" % [length, beam]
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh

	# Ship stations along Z (-L/2 = sharp bow prow, +L/2 = squared stern transom)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hl: float = length * 0.5
	var hb: float = beam * 0.5
	var hd: float = depth * 0.5

	var z_vals: Array[float] = [-hl, -hl * 0.72, -hl * 0.32, hl * 0.25, hl * 0.75, hl]
	var w_mult: Array[float] = [0.04, 0.55, 0.96, 1.0, 0.88, 0.76]
	var keel_y: Array[float] = [-hd * 0.35, -hd, -hd, -hd, -hd * 0.9, -hd * 0.65]
	var deck_y: Array[float] = [hd * 1.18, hd * 1.06, hd, hd, hd * 1.04, hd * 1.08]

	var rings: Array[Array] = []
	for i in range(z_vals.size()):
		var z: float = z_vals[i]
		var w: float = hb * w_mult[i]
		var ky: float = keel_y[i]
		var dy: float = deck_y[i]
		var chine_y: float = lerpf(ky, dy, 0.36)
		rings.append([
			Vector3(0.0, ky, z),
			Vector3(w * 0.78, chine_y, z),
			Vector3(w, dy, z),
			Vector3(0.0, dy + 0.08, z),
			Vector3(-w, dy, z),
			Vector3(-w * 0.78, chine_y, z),
		])

	var pts_n: int = 6
	for i in range(rings.size() - 1):
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		for k in range(pts_n):
			var kn: int = (k + 1) % pts_n
			_add_quad(st, r0[k] as Vector3, r0[kn] as Vector3, r1[kn] as Vector3, r1[k] as Vector3)

	# Cap stern transom
	var stern: Array = rings[rings.size() - 1]
	var sc := Vector3(0.0, 0.0, hl)
	for k in range(pts_n):
		var kn: int = (k + 1) % pts_n
		st.add_vertex(stern[k] as Vector3)
		st.add_vertex(sc)
		st.add_vertex(stern[kn] as Vector3)

	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[key] = mesh
	return mesh


static func build_tapered_pontoon(length: float = 4.8, width: float = 0.64, height: float = 0.48) -> ArrayMesh:
	return build_shipwreck_hull(length, width, height)


static func build_flat_bottom_foam_block(width: float, height: float, length: float, bevel: float = 0.006) -> ArrayMesh:
	## Flat-bottomed CNC-machined syntactic buoyancy block for CAD hulls.
	## Bottom sits 100% flat at y = -height*0.5 across the entire length/width (ZERO hover wedge!),
	## while top/vertical edges carry a crisp subtle marine chamfer.
	var key: String = "flatfoam_%.3f_%.3f_%.3f_%.3f" % [width, height, length, bevel]
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw: float = width * 0.5
	var hh: float = height * 0.5
	var hl: float = length * 0.5
	var b: float = minf(bevel, minf(hw, minf(hh, hl)) * 0.35)

	var z_list: Array[float] = [-hl, -hl + b, hl - b, hl]
	var rings: Array[Array] = []
	for i in range(z_list.size()):
		var z: float = z_list[i]
		var end_shrink: float = b if (i == 0 or i == 3) else 0.0
		var w_out: float = maxf(0.006, hw - end_shrink)
		var w_top: float = maxf(0.004, w_out - b)
		var y_top: float = hh - (b * 0.65 if (i == 0 or i == 3) else 0.0)
		var y_shoulder: float = maxf(-hh + 0.004, y_top - b)
		# Flat bottom ALWAYS stays at y = -hh with full w_out width along the rails!
		rings.append([
			Vector3(-w_top, y_top, z),
			Vector3(w_top, y_top, z),
			Vector3(w_out, y_shoulder, z),
			Vector3(w_out, -hh, z),
			Vector3(-w_out, -hh, z),
			Vector3(-w_out, y_shoulder, z),
		])

	var n: int = 6
	for i in range(rings.size() - 1):
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		for k in range(n):
			var kn: int = (k + 1) % n
			_add_quad(st, r0[k] as Vector3, r0[kn] as Vector3, r1[kn] as Vector3, r1[k] as Vector3)

	# Cap front (-hl) and rear (+hl) faces
	var f_c := Vector3(0.0, 0.0, -hl)
	var b_c := Vector3(0.0, 0.0, hl)
	var rf: Array = rings[0]
	var rb: Array = rings[rings.size() - 1]
	for k in range(n):
		var kn: int = (k + 1) % n
		st.add_vertex(rf[kn] as Vector3)
		st.add_vertex(f_c)
		st.add_vertex(rf[k] as Vector3)
		st.add_vertex(rb[k] as Vector3)
		st.add_vertex(b_c)
		st.add_vertex(rb[kn] as Vector3)

	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[key] = mesh
	return mesh


static func build_beveled_fairing(width: float, height: float, length: float, bevel: float = 0.018) -> ArrayMesh:
	var key: String = "fairing_%.3f_%.3f_%.3f_%.3f" % [width, height, length, bevel]
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw: float = width * 0.5
	var hh: float = height * 0.5
	var hl: float = length * 0.5
	var b: float = minf(bevel, minf(hw, hh) * 0.45)

	# 4 longitudinal cross-section rings from bow (-hl) to stern (+hl)
	var z_list: Array[float] = [-hl, -hl + b * 2.2, hl - b * 1.6, hl]
	var s_list: Array[float] = [0.76, 1.0, 1.0, 0.86]

	var rings: Array[Array] = []
	for i in range(z_list.size()):
		var z: float = z_list[i]
		var sc: float = s_list[i]
		var w_out: float = hw * sc
		var w_in: float = maxf(0.01, (hw - b) * sc)
		var h_out: float = hh * sc
		var h_in: float = maxf(0.005, (hh - b) * sc)
		rings.append([
			Vector3(-w_in, h_out, z),
			Vector3(w_in, h_out, z),
			Vector3(w_out, h_in, z),
			Vector3(w_out, -h_in, z),
			Vector3(w_in, -h_out, z),
			Vector3(-w_in, -h_out, z),
			Vector3(-w_out, -h_in, z),
			Vector3(-w_out, h_in, z),
		])

	var n: int = 8
	for i in range(rings.size() - 1):
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		for k in range(n):
			var kn: int = (k + 1) % n
			_add_quad(st, r0[k] as Vector3, r0[kn] as Vector3, r1[kn] as Vector3, r1[k] as Vector3)

	# Front & rear caps
	var r_front: Array = rings[0]
	var c_front := Vector3(0.0, 0.0, -hl)
	for k in range(n):
		var kn: int = (k + 1) % n
		st.add_vertex(r_front[kn] as Vector3)
		st.add_vertex(r_front[k] as Vector3)
		st.add_vertex(c_front)

	var r_back: Array = rings[rings.size() - 1]
	var c_back := Vector3(0.0, 0.0, hl)
	for k in range(n):
		var kn: int = (k + 1) % n
		st.add_vertex(r_back[k] as Vector3)
		st.add_vertex(r_back[kn] as Vector3)
		st.add_vertex(c_back)

	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_mesh_cache[key] = mesh
	return mesh


static func build_torpedo_hull(length: float = 0.85, radius: float = 0.095, segs: int = 22) -> ArrayMesh:
	var key: String = "torpedo_%.2f_%.3f" % [length, radius]
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh

	var hl: float = length * 0.5
	var profile: Array[Vector2] = []
	var steps: int = 16
	for i in range(steps + 1):
		var t: float = float(i) / float(steps) # 0 = bow (-hl), 1 = stern (+hl)
		var z: float = lerpf(-hl, hl, t)
		var r: float
		if t < 0.25:
			# Smooth Myring nose profile
			var nt: float = t / 0.25
			r = radius * pow(sin(nt * PI * 0.5), 0.72)
		elif t < 0.72:
			r = radius
		else:
			# Tapered tail cone
			var tt: float = (t - 0.72) / 0.28
			r = maxf(0.004, radius * (1.0 - tt * tt * 0.88))
		profile.append(Vector2(maxf(0.002, r), z))

	var mesh := _lathe_z(profile, segs, false)
	_mesh_cache[key] = mesh
	return mesh


static func build_volumetric_cone(near_r: float = 0.02, far_r: float = 1.6, length: float = 7.5, segs: int = 20) -> ArrayMesh:
	var key: String = "volcone_%.2f_%.2f_%.1f" % [near_r, far_r, length]
	if _mesh_cache.has(key):
		return _mesh_cache[key] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Extends along -Z from z=0 (UV.y = 0) to z=-length (UV.y = 1)
	for i in range(segs):
		var a0: float = float(i) * TAU / float(segs)
		var a1: float = float(i + 1) * TAU / float(segs)
		var u0: float = float(i) / float(segs)
		var u1: float = float(i + 1) / float(segs)

		var p00 := Vector3(cos(a0) * near_r, sin(a0) * near_r, 0.0)
		var p10 := Vector3(cos(a1) * near_r, sin(a1) * near_r, 0.0)
		var p01 := Vector3(cos(a0) * far_r, sin(a0) * far_r, -length)
		var p11 := Vector3(cos(a1) * far_r, sin(a1) * far_r, -length)

		var n0 := Vector3(cos(a0), sin(a0), 0.15).normalized()
		var n1 := Vector3(cos(a1), sin(a1), 0.15).normalized()

		st.set_normal(n0); st.set_uv(Vector2(u0, 0.0)); st.add_vertex(p00)
		st.set_normal(n1); st.set_uv(Vector2(u1, 0.0)); st.add_vertex(p10)
		st.set_normal(n1); st.set_uv(Vector2(u1, 1.0)); st.add_vertex(p11)

		st.set_normal(n0); st.set_uv(Vector2(u0, 0.0)); st.add_vertex(p00)
		st.set_normal(n1); st.set_uv(Vector2(u1, 1.0)); st.add_vertex(p11)
		st.set_normal(n0); st.set_uv(Vector2(u0, 1.0)); st.add_vertex(p01)

	var mesh: ArrayMesh = st.commit()
	_mesh_cache[key] = mesh
	return mesh


static func _lathe_z(profile: Array[Vector2], segments: int, closed_loop: bool = true) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var p_count: int = profile.size()
	var loop_lim: int = p_count if closed_loop else (p_count - 1)

	for pi in range(loop_lim):
		var a: Vector2 = profile[pi]
		var b: Vector2 = profile[(pi + 1) % p_count]
		for s in range(segments):
			var ang0: float = float(s) * TAU / float(segments)
			var ang1: float = float(s + 1) * TAU / float(segments)
			var c0: float = cos(ang0)
			var s0: float = sin(ang0)
			var c1: float = cos(ang1)
			var s1: float = sin(ang1)

			var p00 := Vector3(c0 * a.x, s0 * a.x, a.y)
			var p10 := Vector3(c1 * a.x, s1 * a.x, a.y)
			var p01 := Vector3(c0 * b.x, s0 * b.x, b.y)
			var p11 := Vector3(c1 * b.x, s1 * b.x, b.y)
			_add_quad(st, p00, p10, p11, p01)

	st.generate_normals()
	return st.commit()


static func _add_quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3) -> void:
	st.add_vertex(p0)
	st.add_vertex(p1)
	st.add_vertex(p2)
	st.add_vertex(p0)
	st.add_vertex(p2)
	st.add_vertex(p3)


static func _add_tri_double(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3) -> void:
	st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(p2)
	st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p1)
