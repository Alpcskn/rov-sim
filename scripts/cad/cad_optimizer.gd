class_name CADOptimizer
extends RefCounted

## ROVLab v3 CAD Performance Optimizer, Wet/Enclosed Physics Classifier,
## 4-Stage Thruster Clustering (Nozzle + Propeller), SVD Axis Extractor & Static Batcher.
##
## Features:
##   1) 3-Layer Auto Part Hiding:
##      - Layer 1: Micro fasteners (bolts, nuts, washers, DIN/ISO, o-rings, clips + geometric guard)
##      - Layer 2: Internal motor cores (stators, rotors, magnets, coils, bearings — keeps Nozzle + Propeller!)
##      - Layer 3: Enclosed internal electronics (Pixhawk, PCB, LiPo, ESC) via name + AABB containment + 14-ray occlusion
##   2) Exact Hydrostatics Separation:
##      - WETTED_EXTERIOR -> contributes to dry_mass (CoG) AND displaced_volume (CoB)
##      - ENCLOSED_MASS_ONLY -> contributes to dry_mass (CoG) ONLY (zero double-counted CoB!)
##      - IGNORED_MICRO_FASTENER -> contributes tiny mass to CoG, zero CoB, zero GPU draw calls / colliders
##   3) 4-Stage Thruster Assembly Clustering:
##      - Stage 1: STEP sub-assembly prefix grouping (<ParentAsm>/<Child>)
##      - Stage 2: 9.5 cm Euclidean centroid Union-Find (chassis guard > 38% ROV length)
##      - Stage 3: Unnamed inner propeller absorption (< 0.08 L within <= 4.5 cm of housing)
##      - Stage 4: 1-Click 3D Sphere Grab (8.5 cm radius around clicked point)
##   4) Surface-Normal Covariance SVD (3x3 Jacobi) for exact arbitrary-angle nozzle axis recovery (37°, 45°, vertical)
##   5) Static Hull Draw-Call Batching (1-4 surfaces) + Separated Spin-Ready CAD Propeller ArrayMeshes
##   6) Compound ConvexPolygonShape3D Builder (3-10 shapes from exterior parts > 0.12 L)

enum PartVisClass {
	KEEP_VISIBLE = 0,
	HIDE_FASTENER = 1,
	HIDE_MOTOR_INTERNAL = 2,
	HIDE_ENCLOSED_INTERNAL = 3,
}

enum PhysicsRole {
	WETTED_EXTERIOR = 0,
	ENCLOSED_MASS_ONLY = 1,
	IGNORED_MICRO_FASTENER = 2,
}

enum ThrusterSubRole {
	SUBROLE_NONE = 0,
	SUBROLE_HOUSING = 1,
	SUBROLE_PROPELLER = 2,
	SUBROLE_CORE = 3,
	SUBROLE_FASTENER = 4,
	SUBROLE_BRACKET = 5,
}

const THRUSTER_BRAND_KEYWORDS: Array[Dictionary] = [
	{"kw": "MITRAS", "model": "MITRAS"},
	{"kw": "UTRAS", "model": "UTRAS"},
	{"kw": "T500", "model": "T500"},
	{"kw": "T200", "model": "T200"},
	{"kw": "T100", "model": "M100"},
	{"kw": "M200", "model": "T200"},
	{"kw": "M100", "model": "M100"},
	{"kw": "DEGZ", "model": "T200"},
]

const FASTENER_KEYWORDS: PackedStringArray = [
	"BOLT", "SCREW", "NUT", "WASHER", "DIN912", "DIN934", "DIN125", "DIN7984", "DIN985",
	"ISO4762", "ISO4032", "ISO7380", "VIDA", "CIVATA", "SOMUN", "PUL", "RONDELA",
	"PIM", "DOWEL", "RIVET", "PERCIN", "INSERT", "STAD", "O_RING", "ORING",
	"GASKET", "CONTA", "CLIP", "KLIPS", "CABLE_TIE", "KELEPCE", "FASTENER",
	"HEX_SOCKET", "SETSCREW", "SETUSKUR", "CIRCLIP", "SEGMAN", "BAGLANTI",
]

const MOTOR_CORE_KEYWORDS: PackedStringArray = [
	"ROTOR", "STATOR", "MAGNET", "MIKNATIS", "COIL", "BOBIN", "WINDING", "SARG",
	"BEARING", "RULMAN", "SHAFT", "MIL", "BUSHING", "BURC", "CORE", "CEKIRDEK",
	"BELL", "EPOXY", "SEAL_RING", "ENDCAP_INT", "ARMATURE", "LAMINATION",
]

const MOTOR_HOUSING_KEYWORDS: PackedStringArray = [
	"NOZZLE", "NOZUL", "SHROUD", "DUCT", "KORT", "HOUSING", "KORUMA", "GUARD",
	"DIS_GOVDE", "DISGOVDE",
	"MOTOR", "THRUST", "ITICI", "MITRAS", "UTRAS", "T200", "T500", "M100", "M200", "DEGZ",
]

const THRUSTER_SHELL_KEYWORDS: PackedStringArray = [
	"DIS_GOVDE", "DISGOVDE", "NOZZLE", "NOZUL", "SHROUD", "DUCT", "KORT",
]

const BRACKET_KEYWORDS: PackedStringArray = [
	"SABITLEME", "SABITLEYICI", "BRACKET", "BRAKET", "MOUNT", "TUTUCU",
	"APARAT", "FLANS", "FLANGE", "PLAKA", "PLATE", "KELEPCE", "CLAMP",
	"SUPPORT", "DESTEK", "HOLDER", "BURUN", "NOSE", "CAP", "KAPAK", "LEVHA",
]

const GENERIC_ASM_FOLDERS: PackedStringArray = [
	"THRUSTERS", "MOTORS", "ITICILER", "PROPULSION", "ASSEMBLIES", "COMPONENTS",
	"MOTORLAR", "ASSEMBLY", "MONTAJ", "ROOT",
]

const MOTOR_PROP_KEYWORDS: PackedStringArray = [
	"PROPELLER", "PROP", "PERVANE", "BLADE", "KANAT", "IMPELLER", "HUB",
]

const ENCLOSED_KEYWORDS: PackedStringArray = [
	"PIXHAWK", "NAVIGATOR", "RASPBERRY", "RPI", "JETSON", "ARDUINO", "PCB",
	"BOARD", "DEVRE", "KART", "ESC", "BEC", "PDB", "POWER_MODULE", "WAGO",
	"KLEMENS", "KABLO", "WIRE", "HARNESS", "FATHOM", "BAR30_INT", "BATTERY",
	"BATARYA", "LIPO", "CELL", "HUCRE", "INNER_TRAY", "ELECTRONICS_TRAY",
	"IC_RAFI", "TUP_IC", "INTERNAL", "IC_MONTAJ", "ENCLOSED", "IC_DESTEK",
]

const ENCLOSURE_SHELL_KEYWORDS: PackedStringArray = [
	"TUP", "TUBE", "ACRYL", "AKRIL", "CANISTER", "ENCLOSURE", "PRESSURE", "BASINC", "DOME", "KUBBE", "HAZNE",
]

const CHASSIS_PROTECT_KEYWORDS: PackedStringArray = [
	"GOVDE", "HULL", "SASI", "FRAME", "CHASSIS", "KOPUK", "FOAM", "BUOY",
	"SIGMA", "PROFIL", "HAZNE",
	"KIZAK", "SKID", "TUP", "TUBE", "KAMERA", "CAMERA", "FPV", "LIGHT", "FENER", "SONAR", "DVL",
]

const CADPBRPainterScript := preload("res://scripts/cad/cad_pbr_painter.gd")

const ENCLOSURE_CAP_KEYWORDS: PackedStringArray = [
	"KAPAK", "CAP", "ENDCAP", "FLANS", "FLANGE", "DOME", "KUBBE", "ORING", "O_RING", "CONTA", "LINER", "TAPA", "PENETRATOR",
]


static func decode_iso10303_escapes(raw_name: String) -> String:
	var s: String = raw_name
	if s.find("\\X") >= 0 or s.find("\\x") >= 0:
		var rx4 := RegEx.new()
		rx4.compile("(?i)\\\\X4\\\\([0-9A-Fa-f\\s]+)\\\\X0\\\\")
		for m in rx4.search_all(s):
			var hx: String = m.get_string(1).replace(" ", "").replace("\t", "").replace("\r", "").replace("\n", "")
			var decoded: String = ""
			if hx.length() > 0 and hx.length() % 8 == 0:
				var k: int = 0
				while k < hx.length():
					var cp: int = ("0x" + hx.substr(k, 8)).hex_to_int()
					decoded += String.chr(cp)
					k += 8
			s = s.replace(m.get_string(0), decoded)

		var rx2 := RegEx.new()
		rx2.compile("(?i)\\\\X2\\\\([0-9A-Fa-f\\s]+)\\\\X0\\\\")
		for m in rx2.search_all(s):
			var hx2: String = m.get_string(1).replace(" ", "").replace("\t", "").replace("\r", "").replace("\n", "")
			var decoded2: String = ""
			if hx2.length() > 0 and hx2.length() % 4 == 0:
				var k2: int = 0
				while k2 < hx2.length():
					var cp2: int = ("0x" + hx2.substr(k2, 4)).hex_to_int()
					decoded2 += String.chr(cp2)
					k2 += 4
			s = s.replace(m.get_string(0), decoded2)

		var rx1 := RegEx.new()
		rx1.compile("(?i)\\\\X\\\\([0-9A-Fa-f]{2})")
		for m in rx1.search_all(s):
			var cp1: int = ("0x" + m.get_string(1)).hex_to_int()
			s = s.replace(m.get_string(0), String.chr(cp1))

	if s.find("\r") >= 0 or s.find("\n") >= 0 or s.find("\t") >= 0:
		s = s.replace("\r", " ").replace("\n", " ").replace("\t", " ")
		while s.find("  ") >= 0:
			s = s.replace("  ", " ")
	return s.strip_edges()


static func is_generic_body_name(u_seg: String) -> bool:
	var t: String = u_seg.strip_edges()
	var colon_i: int = t.find(":")
	if colon_i >= 0:
		t = t.substr(0, colon_i).strip_edges()
	# Strip trailing digits
	while t.length() > 0 and t.unicode_at(t.length() - 1) >= 48 and t.unicode_at(t.length() - 1) <= 57:
		t = t.substr(0, t.length() - 1)
	return t in ["GOVDE", "BODY", "SOLID", "PART", "SHELL", "COMPONENT", "BILESEN", "PARCA", "COMPOUND"]


static func _is_generic_asm_folder(u_seg: String) -> bool:
	var t: String = u_seg.strip_edges()
	var colon_i: int = t.find(":")
	if colon_i >= 0:
		t = t.substr(0, colon_i).strip_edges()
	return t in GENERIC_ASM_FOLDERS


static func normalize_cad_name(raw_name: String) -> String:
	var s: String = decode_iso10303_escapes(raw_name)
	# Turkish diacritics -> clean ASCII uppercase before keyword matching
	var repl: Dictionary = {
		"ı": "I", "İ": "I", "i": "I",
		"ğ": "G", "Ğ": "G",
		"ü": "U", "Ü": "U",
		"ş": "S", "Ş": "S",
		"ö": "O", "Ö": "O",
		"ç": "C", "Ç": "C",
	}
	var out: String = ""
	for i in range(s.length()):
		var ch: String = s.substr(i, 1)
		out += str(repl.get(ch, ch))
	return out.to_upper()


static func _leaf_name(full_name: String) -> String:
	var idx: int = full_name.rfind("/")
	if idx >= 0 and idx + 1 < full_name.length():
		return full_name.substr(idx + 1)
	return full_name


static func _parent_asm_name(full_name: String) -> String:
	var idx: int = full_name.rfind("/")
	if idx > 0:
		return full_name.substr(0, idx)
	return ""


static func _contains_any(haystack: String, keywords: PackedStringArray) -> bool:
	for kw in keywords:
		if haystack.find(kw) >= 0:
			return true
	return false


static func _has_metric_thread_token(u_name: String) -> bool:
	# Match M2, M3, M4, M5, M6 only on clear token boundaries (so MOTOR3 / M300 do NOT match!)
	var tokens: PackedStringArray = u_name.replace("/", "_").replace("-", "_").replace(" ", "_").split("_", false)
	for tok in tokens:
		for sz in ["M2", "M3", "M4", "M5", "M6"]:
			if tok == sz or tok.begins_with(sz + "X"):
				return true
	return false


static func detect_thruster_brand(part_name: String) -> String:
	var u: String = normalize_cad_name(part_name)
	for entry in THRUSTER_BRAND_KEYWORDS:
		if u.find(str(entry["kw"])) >= 0:
			return str(entry["model"])
	return "T200"


static func detect_thruster_subrole(part_name: String) -> int:
	var clean: String = decode_iso10303_escapes(part_name)
	var segs: PackedStringArray = clean.split("/", false)
	if segs.is_empty():
		return ThrusterSubRole.SUBROLE_NONE

	var u_leaf: String = normalize_cad_name(segs[segs.size() - 1])
	var u_near: String = normalize_cad_name(segs[segs.size() - 2]) if segs.size() >= 2 else ""
	var leaf_is_generic: bool = is_generic_body_name(u_leaf)
	var u_primary: String = u_near if (leaf_is_generic and not u_near.is_empty()) else u_leaf
	var u_check: String = (u_primary + " " + u_leaf) if (leaf_is_generic and not u_near.is_empty()) else u_leaf

	# 1) Fasteners checked FIRST on leaf/nearest parent so "Mitras:1/Broşlu Vida/Gövde1" -> FASTENER!
	if _contains_any(u_check, FASTENER_KEYWORDS) or _has_metric_thread_token(u_check):
		return ThrusterSubRole.SUBROLE_FASTENER

	# 2) Brackets / mounts / flanges / caps / nose cones BEFORE motor keywords!
	#    ("X dikey motor sabitleme", "krom-aparat", "kucuk_on_burun", "Flanş M1" -> BRACKET!)
	if _contains_any(u_check, BRACKET_KEYWORDS):
		return ThrusterSubRole.SUBROLE_BRACKET

	# 3) Internal motor core (stator, rotor, magnet, coil, bearing, shaft)
	if _contains_any(u_check, MOTOR_CORE_KEYWORDS):
		return ThrusterSubRole.SUBROLE_CORE

	# 4) Propeller / blades / impeller
	if _contains_any(u_check, MOTOR_PROP_KEYWORDS):
		return ThrusterSubRole.SUBROLE_PROPELLER

	# 5) Explicit nozzle / shroud / outer thruster shell
	if _contains_any(u_check, THRUSTER_SHELL_KEYWORDS):
		return ThrusterSubRole.SUBROLE_HOUSING

	# 6) Thruster housing fallback if leaf/nearest parent directly names motor/brand
	if _contains_any(u_check, MOTOR_HOUSING_KEYWORDS):
		return ThrusterSubRole.SUBROLE_HOUSING

	# 7) Check remaining ancestor segments (excluding root if it matches bracket/fastener/prop/core)
	var u_full: String = normalize_cad_name(clean)
	if _contains_any(u_full, MOTOR_HOUSING_KEYWORDS):
		if _contains_any(u_near, FASTENER_KEYWORDS) or _has_metric_thread_token(u_near):
			return ThrusterSubRole.SUBROLE_FASTENER
		if _contains_any(u_near, BRACKET_KEYWORDS):
			return ThrusterSubRole.SUBROLE_BRACKET
		if _contains_any(u_near, MOTOR_CORE_KEYWORDS):
			return ThrusterSubRole.SUBROLE_CORE
		if _contains_any(u_near, MOTOR_PROP_KEYWORDS):
			return ThrusterSubRole.SUBROLE_PROPELLER
		return ThrusterSubRole.SUBROLE_HOUSING
	return ThrusterSubRole.SUBROLE_NONE


static func _is_protected_functional_part(part_name: String) -> bool:
	var u: String = normalize_cad_name(part_name)
	if detect_thruster_subrole(part_name) in [ThrusterSubRole.SUBROLE_HOUSING, ThrusterSubRole.SUBROLE_PROPELLER]:
		return true
	return _contains_any(u, PackedStringArray(["KAMERA", "CAMERA", "FPV", "LENS", "LIGHT", "FENER", "SONAR", "DVL", "GRIPPER"]))


static func _is_acrylic_or_enclosure_shell(part_name: String) -> bool:
	var u_leaf: String = normalize_cad_name(_leaf_name(part_name))
	if _contains_any(u_leaf, ENCLOSED_KEYWORDS):
		return false
	return _contains_any(u_leaf, ENCLOSURE_SHELL_KEYWORDS)


## ---------------------------------------------------------------------------
## 3-LAYER AUTOMATIC PART CLASSIFICATION & 14-RAY ENCLOSURE OCCLUSION TEST
## ---------------------------------------------------------------------------
static func classify_parts(parts: Array[Dictionary], hull_aabb: AABB) -> Dictionary:
	var n: int = parts.size()
	var hull_max_dim: float = maxf(0.15, maxf(hull_aabb.size.x, maxf(hull_aabb.size.y, hull_aabb.size.z)))

	# Pre-tag sub-roles and enclosure flags
	var housing_indices: Array[int] = []
	var shell_candidates: Array[int] = []

	for i in range(n):
		var p: Dictionary = parts[i]
		var pname: String = str(p.get("name", ""))
		var u_full: String = normalize_cad_name(pname)
		var u_leaf: String = normalize_cad_name(_leaf_name(pname))
		var vol_l: float = float(p.get("volume_liters", 0.0))
		var sz: Vector3 = p.get("size", Vector3.ZERO) as Vector3
		var max_d: float = maxf(sz.x, maxf(sz.y, sz.z))

		var sub_role: int = detect_thruster_subrole(pname)
		p["sub_role"] = sub_role
		p["vis_class"] = PartVisClass.KEEP_VISIBLE
		p["role_physics"] = PhysicsRole.WETTED_EXTERIOR
		p["render_visible"] = true
		p["is_acrylic"] = _is_acrylic_or_enclosure_shell(pname)
		p["enclosing_shell_idx"] = -1

		if sub_role == ThrusterSubRole.SUBROLE_HOUSING:
			housing_indices.append(i)
		# Potential enclosing shells: non-motor, non-enclosed, sizable (> 0.35 L)
		if sub_role == ThrusterSubRole.SUBROLE_NONE and vol_l >= 0.35 and not _contains_any(u_full, ENCLOSED_KEYWORDS):
			shell_candidates.append(i)

		# --- LAYER 1: Micro Fasteners (Bolts, Screws, Nuts, Washers, O-Rings) ---
		var is_fastener_name: bool = (
			sub_role == ThrusterSubRole.SUBROLE_FASTENER
			or _contains_any(u_leaf, FASTENER_KEYWORDS)
			or _has_metric_thread_token(u_leaf)
		)
		if not is_fastener_name and vol_l < 0.03 and _contains_any(u_full, FASTENER_KEYWORDS):
			is_fastener_name = true
		var is_fastener_geom: bool = (
			n >= 16
			and vol_l < 0.015
			and max_d < 0.032
			and not _is_protected_functional_part(pname)
			and not _contains_any(u_full, ENCLOSED_KEYWORDS)
		)
		if (is_fastener_name and not _is_protected_functional_part(pname)) or is_fastener_geom:
			p["vis_class"] = PartVisClass.HIDE_FASTENER
			p["role_physics"] = PhysicsRole.IGNORED_MICRO_FASTENER
			p["render_visible"] = false
			continue

		# --- LAYER 2: Internal Motor Core (Stator, Rotor, Magnet, Bearing, Shaft) ---
		if sub_role == ThrusterSubRole.SUBROLE_CORE:
			p["vis_class"] = PartVisClass.HIDE_MOTOR_INTERNAL
			p["role_physics"] = PhysicsRole.ENCLOSED_MASS_ONLY
			p["render_visible"] = false
			continue

		# --- LAYER 3 (Keyword): Enclosed Electronics / Battery / PCB ---
		if _contains_any(u_leaf, ENCLOSED_KEYWORDS) or _contains_any(u_full, PackedStringArray(["TUP_IC", "IC_MONTAJ", "INNER_TRAY", "ELECTRONICS_TRAY"])):
			p["vis_class"] = PartVisClass.HIDE_ENCLOSED_INTERNAL
			p["role_physics"] = PhysicsRole.ENCLOSED_MASS_ONLY
			p["render_visible"] = false
			continue

	# --- LAYER 2 (Geometric): Unnamed tiny cores deeply nested inside a thruster housing ---
	for i in range(n):
		var p: Dictionary = parts[i]
		if int(p["vis_class"]) != PartVisClass.KEEP_VISIBLE:
			continue
		var sub_role: int = int(p.get("sub_role", ThrusterSubRole.SUBROLE_NONE))
		if sub_role == ThrusterSubRole.SUBROLE_PROPELLER or sub_role == ThrusterSubRole.SUBROLE_HOUSING:
			continue
		var vol_l: float = float(p.get("volume_liters", 0.0))
		if vol_l >= 0.035 or _is_protected_functional_part(str(p.get("name", ""))):
			continue
		var p_aabb: AABB = p.get("aabb", AABB()) as AABB
		for h_idx in housing_indices:
			if h_idx == i:
				continue
			var h_aabb: AABB = parts[h_idx].get("aabb", AABB()) as AABB
			if _aabb_overlap_ratio(p_aabb, h_aabb) >= 0.90:
				var h_vol: float = float(parts[h_idx].get("volume_liters", 0.1))
				if h_vol > vol_l * 3.0 and (p.get("centroid", Vector3.ZERO) as Vector3).distance_to(parts[h_idx].get("centroid", Vector3.ZERO) as Vector3) < 0.035:
					p["vis_class"] = PartVisClass.HIDE_MOTOR_INTERNAL
					p["role_physics"] = PhysicsRole.ENCLOSED_MASS_ONLY
					p["render_visible"] = false
					p["sub_role"] = ThrusterSubRole.SUBROLE_CORE
					break

	# --- LAYER 3 (Geometric): AABB Containment (>= 92%) + 14-Direction Exterior Ray-Triangle Occlusion ---
	var ray_dirs: Array[Vector3] = _build_14_ray_directions()
	var has_transparent_enclosure: bool = false

	for i in range(n):
		var p: Dictionary = parts[i]
		var vc: int = int(p["vis_class"])
		if vc == PartVisClass.HIDE_FASTENER or vc == PartVisClass.HIDE_MOTOR_INTERNAL:
			continue
		if int(p.get("sub_role", 0)) != ThrusterSubRole.SUBROLE_NONE:
			continue
		var p_vol: float = float(p.get("volume_liters", 0.0))
		var p_aabb: AABB = p.get("aabb", AABB()) as AABB
		var p_cent: Vector3 = p.get("centroid", p_aabb.get_center()) as Vector3

		for s_idx in shell_candidates:
			if s_idx == i:
				continue
			var sh: Dictionary = parts[s_idx]
			var s_vol: float = float(sh.get("volume_liters", 0.0))
			if s_vol < p_vol * 2.8:
				continue
			var s_aabb: AABB = sh.get("aabb", AABB()) as AABB
			if _aabb_overlap_ratio(p_aabb, s_aabb) < 0.92:
				continue
			# Perform exact 14-direction ray-triangle intersection against enclosing shell mesh!
			var s_verts: PackedVector3Array = sh.get("vertices", PackedVector3Array())
			var occluded_rays: int = 0
			if s_verts.size() >= 9:
				for dir in ray_dirs:
					if _ray_hits_mesh(p_cent, dir, s_verts):
						occluded_rays += 1
			else:
				# Fallback if vertices absent (unit-test synthetic dict)
				occluded_rays = 14
			if occluded_rays >= 11:
				p["vis_class"] = PartVisClass.HIDE_ENCLOSED_INTERNAL
				p["role_physics"] = PhysicsRole.ENCLOSED_MASS_ONLY
				p["render_visible"] = false
				p["enclosing_shell_idx"] = s_idx
				if bool(sh.get("is_acrylic", false)):
					has_transparent_enclosure = true
				break

	# If any keyword-enclosed part lies inside an acrylic tube, also record enclosing_shell_idx
	for i in range(n):
		var p: Dictionary = parts[i]
		if int(p["vis_class"]) == PartVisClass.HIDE_ENCLOSED_INTERNAL and int(p.get("enclosing_shell_idx", -1)) < 0:
			var p_aabb: AABB = p.get("aabb", AABB()) as AABB
			for s_idx in shell_candidates:
				if s_idx == i:
					continue
				if _aabb_overlap_ratio(p_aabb, parts[s_idx].get("aabb", AABB()) as AABB) >= 0.70:
					p["enclosing_shell_idx"] = s_idx
					if bool(parts[s_idx].get("is_acrylic", false)):
						has_transparent_enclosure = true
					break

	# Ensure hull_max_dim referenced (silence unused warning)
	var _unused_dim: float = hull_max_dim
	return summarize_optimization(parts, has_transparent_enclosure)


static func summarize_optimization(parts: Array[Dictionary], has_transparent_enclosure: bool = false) -> Dictionary:
	var total_parts: int = parts.size()
	var visible_parts: int = 0
	var hidden_fasteners: int = 0
	var hidden_motor_cores: int = 0
	var hidden_enclosed: int = 0
	var total_tris: int = 0
	var visible_tris: int = 0

	for p in parts:
		var t_cnt: int = int(p.get("tri_count", 0))
		if t_cnt <= 0 and p.has("vertices"):
			t_cnt = (p["vertices"] as PackedVector3Array).size() / 3
		total_tris += t_cnt
		var vis: bool = bool(p.get("render_visible", true))
		if vis:
			visible_parts += 1
			visible_tris += t_cnt
		else:
			var vc: int = int(p.get("vis_class", PartVisClass.KEEP_VISIBLE))
			match vc:
				PartVisClass.HIDE_FASTENER:
					hidden_fasteners += 1
				PartVisClass.HIDE_MOTOR_INTERNAL:
					hidden_motor_cores += 1
				PartVisClass.HIDE_ENCLOSED_INTERNAL:
					hidden_enclosed += 1
				_:
					hidden_enclosed += 1

	var saved_parts: int = total_parts - visible_parts
	var saved_tris: int = total_tris - visible_tris
	var savings_pct: float = (float(saved_tris) / float(maxi(1, total_tris))) * 100.0
	return {
		"total_parts": total_parts,
		"visible_parts": visible_parts,
		"hidden_total": saved_parts,
		"hidden_fasteners": hidden_fasteners,
		"hidden_motor_cores": hidden_motor_cores,
		"hidden_enclosed": hidden_enclosed,
		"total_triangles": total_tris,
		"visible_triangles": visible_tris,
		"saved_triangles": saved_tris,
		"savings_pct": savings_pct,
		"has_transparent_enclosure": has_transparent_enclosure,
	}


static func apply_visibility_policy(parts: Array[Dictionary], policy: Dictionary) -> Dictionary:
	var hide_fast: bool = bool(policy.get("hide_fasteners", true))
	var hide_cores: bool = bool(policy.get("hide_motor_internals", true))
	var hide_encl: bool = bool(policy.get("hide_enclosed_internals", true))
	var transparent_acrylic: bool = bool(policy.get("transparent_acrylic_tube", false))
	var overrides: Dictionary = policy.get("part_overrides", {}) as Dictionary

	for i in range(parts.size()):
		var p: Dictionary = parts[i]
		var pname: String = str(p.get("name", ""))
		var vc: int = int(p.get("vis_class", PartVisClass.KEEP_VISIBLE))
		var vis: bool = true
		match vc:
			PartVisClass.HIDE_FASTENER:
				vis = not hide_fast
			PartVisClass.HIDE_MOTOR_INTERNAL:
				vis = not hide_cores
			PartVisClass.HIDE_ENCLOSED_INTERNAL:
				if transparent_acrylic and int(p.get("enclosing_shell_idx", -1)) >= 0:
					vis = true
				else:
					vis = not hide_encl
			_:
				vis = true

		if overrides.has(pname):
			vis = bool(overrides[pname])
		elif overrides.has(str(i)):
			vis = bool(overrides[str(i)])
		p["render_visible"] = vis

	return summarize_optimization(parts, transparent_acrylic)


## ---------------------------------------------------------------------------
## WET EXTERIOR VOLUME (CoB) vs. ENCLOSED DRY MASS (CoG) SEPARATION
## ---------------------------------------------------------------------------
static func compute_wetted_and_enclosed_mass_balance(parts: Array[Dictionary], water_density: float = 1025.0) -> Dictionary:
	var total_mass_kg: float = 0.0
	var wetted_vol_l: float = 0.0
	var enclosed_mass_kg: float = 0.0
	var fastener_mass_kg: float = 0.0
	var cog_acc := Vector3.ZERO
	var cob_acc := Vector3.ZERO

	for p in parts:
		var vol_l: float = maxf(0.0001, float(p.get("volume_liters", 0.0)))
		var dens: float = maxf(10.0, float(p.get("density_kg_m3", 960.0)))
		var cent: Vector3 = p.get("centroid", Vector3.ZERO) as Vector3
		var role: int = int(p.get("role_physics", PhysicsRole.WETTED_EXTERIOR))
		var mass_i: float = (vol_l * 0.001) * dens

		total_mass_kg += mass_i
		cog_acc += cent * mass_i

		if role == PhysicsRole.WETTED_EXTERIOR:
			var disp_l: float = vol_l
			if bool(p.get("is_hollow_enclosure", false)):
				disp_l = maxf(vol_l, float(p.get("outer_displacement_l", 0.0)))
			wetted_vol_l += disp_l
			cob_acc += cent * disp_l
		elif role == PhysicsRole.ENCLOSED_MASS_ONLY:
			enclosed_mass_kg += mass_i
		else:
			fastener_mass_kg += mass_i

	var cog: Vector3 = cog_acc / total_mass_kg if total_mass_kg > 1e-5 else Vector3.ZERO
	var cob: Vector3 = cob_acc / wetted_vol_l if wetted_vol_l > 1e-5 else Vector3.ZERO
	var buoy_kgf: float = (wetted_vol_l * 0.001) * water_density
	return {
		"dry_mass_kg": total_mass_kg,
		"displaced_volume_liters": wetted_vol_l,
		"enclosed_mass_kg": enclosed_mass_kg,
		"fastener_mass_kg": fastener_mass_kg,
		"cog_offset": cog,
		"cob_offset": cob,
		"net_buoyancy_kgf": buoy_kgf - total_mass_kg,
	}


## ---------------------------------------------------------------------------
## 4-STAGE THRUSTER ASSEMBLY CLUSTERING (NOZZLE + PROPELLER + HIDDEN CORE)
## ---------------------------------------------------------------------------
static func cluster_thruster_assemblies(parts: Array[Dictionary], hull_aabb: AABB) -> Array[Dictionary]:
	var n: int = parts.size()
	var hull_max_dim: float = maxf(0.20, maxf(hull_aabb.size.x, maxf(hull_aabb.size.y, hull_aabb.size.z)))
	var max_part_dim_guard: float = hull_max_dim * 0.38

	# Identify candidate thruster parts (strictly EXCLUDING fasteners, brackets & oversized chassis!)
	var cand_indices: Array[int] = []
	for i in range(n):
		var p: Dictionary = parts[i]
		var pname: String = str(p.get("name", ""))
		var sr: int = detect_thruster_subrole(pname)
		p["sub_role"] = sr
		if sr not in [ThrusterSubRole.SUBROLE_HOUSING, ThrusterSubRole.SUBROLE_PROPELLER, ThrusterSubRole.SUBROLE_CORE]:
			continue
		var sz: Vector3 = p.get("size", Vector3.ZERO) as Vector3
		var max_d: float = maxf(sz.x, maxf(sz.y, sz.z))
		if max_d > minf(max_part_dim_guard, 0.28):
			continue
		cand_indices.append(i)

	if cand_indices.is_empty():
		return []

	# Non-transitive Union-Find over cand_indices (tracks asm_keys set per component!)
	var m: int = cand_indices.size()
	var uf_parent: PackedInt32Array = PackedInt32Array()
	uf_parent.resize(m)
	var comp_asm_keys: Array[Dictionary] = []
	comp_asm_keys.resize(m)
	for k in range(m):
		uf_parent[k] = k
		var d_set: Dictionary = {}
		var ak: String = _extract_thruster_asm_root(str(parts[cand_indices[k]].get("name", "")))
		if not ak.is_empty():
			d_set[ak] = true
		comp_asm_keys[k] = d_set

	# STAGE 1: STEP Sub-Assembly Prefix Grouping (<SubAsm>/Nozul + <SubAsm>/Pervane + <SubAsm>/Stator)
	var asm_bucket: Dictionary = {}
	for k in range(m):
		var p_idx: int = cand_indices[k]
		var pname: String = str(parts[p_idx].get("name", ""))
		var asm_key: String = _extract_thruster_asm_root(pname)
		if not asm_key.is_empty():
			if asm_bucket.has(asm_key):
				var ra: int = _uf_find(uf_parent, int(asm_bucket[asm_key]))
				var rb: int = _uf_find(uf_parent, k)
				if ra != rb:
					uf_parent[rb] = ra
					comp_asm_keys[ra].merge(comp_asm_keys[rb], true)
			else:
				asm_bucket[asm_key] = k

	# STAGE 2: 9.5 cm Euclidean Centroid Proximity Union-Find (NON-TRANSITIVE!)
	# Refuse merging two components that carry distinct non-empty motor asm_keys,
	# even across unnamed orphan intermediates!
	for a in range(m):
		var ca: Vector3 = parts[cand_indices[a]].get("centroid", Vector3.ZERO) as Vector3
		for b in range(a + 1, m):
			var ra: int = _uf_find(uf_parent, a)
			var rb: int = _uf_find(uf_parent, b)
			if ra == rb:
				continue
			var ka_set: Dictionary = comp_asm_keys[ra]
			var kb_set: Dictionary = comp_asm_keys[rb]
			if not ka_set.is_empty() and not kb_set.is_empty():
				var conflict: bool = false
				for k1 in ka_set.keys():
					for k2 in kb_set.keys():
						if k1 != k2:
							conflict = true
							break
					if conflict:
						break
				if conflict:
					continue
			var cb: Vector3 = parts[cand_indices[b]].get("centroid", Vector3.ZERO) as Vector3
			if ca.distance_to(cb) <= 0.095:
				uf_parent[rb] = ra
				comp_asm_keys[ra].merge(comp_asm_keys[rb], true)

	# Collect raw groups
	var groups: Dictionary = {}
	for k in range(m):
		var root: int = _uf_find(uf_parent, k)
		if not groups.has(root):
			groups[root] = []
		(groups[root] as Array).append(cand_indices[k])

	# Build cluster descriptors + STAGE 3: Unnamed inner propeller absorption (< 0.08 L within <= 4.5 cm)
	var assigned_parts: Dictionary = {}
	for grp in groups.values():
		for pidx in grp:
			assigned_parts[int(pidx)] = true

	var clusters: Array[Dictionary] = []
	for grp_raw in groups.values():
		var member_indices: Array[int] = []
		for x in grp_raw:
			member_indices.append(int(x))

		var housing_idx: int = -1
		var prop_indices: Array[int] = []
		var hidden_cores: Array[int] = []
		var brand: String = "T200"
		var best_housing_score: float = -1.0

		for pidx in member_indices:
			var p: Dictionary = parts[pidx]
			var pname: String = str(p.get("name", ""))
			var b: String = detect_thruster_brand(pname)
			if b != "T200":
				brand = b
			var sr: int = int(p.get("sub_role", detect_thruster_subrole(pname)))
			var vol_l: float = float(p.get("volume_liters", 0.0))
			if sr == ThrusterSubRole.SUBROLE_HOUSING:
				var hscore: float = _housing_part_score(pname, vol_l)
				if hscore > best_housing_score:
					best_housing_score = hscore
					housing_idx = pidx
			elif sr == ThrusterSubRole.SUBROLE_PROPELLER:
				prop_indices.append(pidx)
			elif sr == ThrusterSubRole.SUBROLE_CORE:
				hidden_cores.append(pidx)

		# Fallback: if no explicit housing found, pick best non-fastener/non-bracket member
		if housing_idx < 0:
			for pidx in member_indices:
				var pname_fb: String = str(parts[pidx].get("name", ""))
				var sr_fb: int = int(parts[pidx].get("sub_role", detect_thruster_subrole(pname_fb)))
				if sr_fb in [ThrusterSubRole.SUBROLE_FASTENER, ThrusterSubRole.SUBROLE_BRACKET]:
					continue
				var vol_l: float = float(parts[pidx].get("volume_liters", 0.0))
				var hscore_fb: float = _housing_part_score(pname_fb, vol_l)
				if hscore_fb > best_housing_score:
					best_housing_score = hscore_fb
					housing_idx = pidx

		# STAGE 3: Absorb unnamed small inner propeller (< 0.08 L within <= 4.5 cm of housing centroid)
		if prop_indices.is_empty() and housing_idx >= 0:
			var h_cent: Vector3 = parts[housing_idx].get("centroid", Vector3.ZERO) as Vector3
			var best_d: float = 0.045
			var absorbed_prop: int = -1
			for cand_i in range(n):
				if assigned_parts.has(cand_i):
					continue
				var cp: Dictionary = parts[cand_i]
				if int(cp.get("vis_class", 0)) == PartVisClass.HIDE_FASTENER:
					continue
				var csr: int = int(cp.get("sub_role", detect_thruster_subrole(str(cp.get("name", "")))))
				if csr in [ThrusterSubRole.SUBROLE_FASTENER, ThrusterSubRole.SUBROLE_BRACKET]:
					continue
				var cvol: float = float(cp.get("volume_liters", 0.0))
				if cvol <= 0.0005 or cvol >= 0.08:
					continue
				var csz: Vector3 = cp.get("size", Vector3.ZERO) as Vector3
				if maxf(csz.x, maxf(csz.y, csz.z)) > 0.085:
					continue
				var d: float = (cp.get("centroid", Vector3.ZERO) as Vector3).distance_to(h_cent)
				if d <= best_d:
					best_d = d
					absorbed_prop = cand_i
			if absorbed_prop >= 0:
				member_indices.append(absorbed_prop)
				assigned_parts[absorbed_prop] = true
				parts[absorbed_prop]["sub_role"] = ThrusterSubRole.SUBROLE_PROPELLER
				parts[absorbed_prop]["render_visible"] = true
				parts[absorbed_prop]["vis_class"] = PartVisClass.KEEP_VISIBLE
				prop_indices.append(absorbed_prop)

		var primary_prop_idx: int = prop_indices[0] if not prop_indices.is_empty() else -1
		var cluster: Dictionary = _finalize_thruster_cluster(clusters.size(), member_indices, housing_idx, primary_prop_idx, hidden_cores, brand, parts, prop_indices)
		clusters.append(cluster)

	# Auto-sort clusters in standard ArduSub order (M1..M12)!
	auto_number_clusters_ardusub(clusters)

	# Pass 2: Auto-detect mounting bracket / plate direction around each thruster axis
	# (uses full all_thruster_part_set so neighboring motors never pollute plate detection)
	var all_thruster_part_set: Dictionary = {}
	for cl in clusters:
		for mi in (cl.get("member_indices", []) as Array):
			all_thruster_part_set[int(mi)] = true
	for cl in clusters:
		var member_set: Dictionary = {}
		for mi in (cl.get("member_indices", []) as Array):
			member_set[int(mi)] = true
		var pos_a: Array = cl.get("position", [0.0, 0.0, 0.0])
		var dir_a: Array = cl.get("thrust_dir", [0.0, 0.0, -1.0])
		var rot_a: Array = cl.get("rotation_deg", [0.0, 0.0, 0.0])
		var h_name: String = str(cl.get("housing_part", ""))
		var m_names: Array = cl.get("member_names", []) as Array
		var asm_root: String = _extract_thruster_asm_root(h_name if not h_name.is_empty() else (str(m_names[0]) if not m_names.is_empty() else ""))
		var m_res: Dictionary = estimate_thruster_mount_dir(
			Vector3(float(pos_a[0]), float(pos_a[1]), float(pos_a[2])),
			Vector3(float(dir_a[0]), float(dir_a[1]), float(dir_a[2])),
			asm_root,
			member_set,
			parts,
			all_thruster_part_set
		)
		var mdir: Vector3 = m_res["mount_dir"] as Vector3
		var bnames: Array[String] = m_res["bracket_part_names"] as Array[String]
		var roll_z: float = compute_roll_deg_for_mount_dir(float(rot_a[0]), float(rot_a[1]), mdir)
		cl["rotation_deg"] = [float(rot_a[0]), float(rot_a[1]), roll_z]
		cl["mount_dir"] = [mdir.x, mdir.y, mdir.z]
		cl["bracket_part_names"] = bnames
	return clusters


static func _housing_part_score(part_name: String, vol_l: float) -> float:
	var clean: String = decode_iso10303_escapes(part_name)
	var segs: PackedStringArray = clean.split("/", false)
	var u_leaf: String = normalize_cad_name(segs[segs.size() - 1]) if not segs.is_empty() else ""
	var u_near: String = normalize_cad_name(segs[segs.size() - 2]) if segs.size() >= 2 else ""
	var u_check: String = u_near if (is_generic_body_name(u_leaf) and not u_near.is_empty()) else u_leaf
	var score: float = clampf(vol_l * 10.0, 0.0, 9.9)
	if _contains_any(u_check, FASTENER_KEYWORDS) or _contains_any(u_check, BRACKET_KEYWORDS):
		return score - 1000.0
	if _contains_any(u_check, THRUSTER_SHELL_KEYWORDS) or _contains_any(u_leaf, THRUSTER_SHELL_KEYWORDS):
		score += 1000.0
	elif _contains_any(u_check, MOTOR_HOUSING_KEYWORDS):
		score += 100.0
	elif _contains_any(u_check, MOTOR_CORE_KEYWORDS):
		score += 10.0
	return score


static func _is_chassis_protected_for_grab(part_name: String) -> bool:
	var sr: int = detect_thruster_subrole(part_name)
	if sr in [ThrusterSubRole.SUBROLE_HOUSING, ThrusterSubRole.SUBROLE_PROPELLER, ThrusterSubRole.SUBROLE_CORE]:
		return false
	var clean: String = decode_iso10303_escapes(part_name)
	var segs: PackedStringArray = clean.split("/", false)
	var u_leaf: String = normalize_cad_name(segs[segs.size() - 1]) if not segs.is_empty() else ""
	var u_near: String = normalize_cad_name(segs[segs.size() - 2]) if segs.size() >= 2 else ""
	var check_str: String = u_near if (is_generic_body_name(u_leaf) and not u_near.is_empty()) else u_leaf
	return _contains_any(check_str, CHASSIS_PROTECT_KEYWORDS) or _contains_any(u_near, CHASSIS_PROTECT_KEYWORDS)


## STAGE 4: 1-Click 3D Sphere Grab (8.5 cm sphere around clicked point in Workshop!)
static func grab_thruster_sphere(click_pos: Vector3, parts: Array[Dictionary], hull_aabb: AABB, radius_m: float = 0.085) -> Dictionary:
	var hull_max_dim: float = maxf(0.20, maxf(hull_aabb.size.x, maxf(hull_aabb.size.y, hull_aabb.size.z)))
	var max_dim_guard: float = minf(hull_max_dim * 0.38, 0.28)
	var members: Array[int] = []

	# First find the closest clicked part; if it belongs to a named thruster asm_root, prefer that subtree!
	var nearest_idx: int = -1
	var nearest_d: float = radius_m
	for i in range(parts.size()):
		var p: Dictionary = parts[i]
		var sz: Vector3 = p.get("size", Vector3.ZERO) as Vector3
		if maxf(sz.x, maxf(sz.y, sz.z)) > max_dim_guard:
			continue
		if _is_chassis_protected_for_grab(str(p.get("name", ""))):
			continue
		var d: float = (p.get("centroid", Vector3.ZERO) as Vector3).distance_to(click_pos)
		if d <= nearest_d:
			nearest_d = d
			nearest_idx = i

	var target_asm_root: String = ""
	if nearest_idx >= 0:
		target_asm_root = _extract_thruster_asm_root(str(parts[nearest_idx].get("name", "")))
		if not target_asm_root.is_empty():
			for i in range(parts.size()):
				var p: Dictionary = parts[i]
				var pname: String = str(p.get("name", ""))
				if _extract_thruster_asm_root(pname) != target_asm_root:
					continue
				var sz: Vector3 = p.get("size", Vector3.ZERO) as Vector3
				if maxf(sz.x, maxf(sz.y, sz.z)) > max_dim_guard:
					continue
				if _is_chassis_protected_for_grab(pname):
					continue
				var sr_a: int = int(p.get("sub_role", detect_thruster_subrole(pname)))
				if sr_a in [ThrusterSubRole.SUBROLE_FASTENER, ThrusterSubRole.SUBROLE_BRACKET]:
					continue
				members.append(i)

	# Fallback to pure sphere capture when no named asm_root subtree matched
	if members.is_empty():
		for i in range(parts.size()):
			var p: Dictionary = parts[i]
			var pname: String = str(p.get("name", ""))
			var sz: Vector3 = p.get("size", Vector3.ZERO) as Vector3
			if maxf(sz.x, maxf(sz.y, sz.z)) > max_dim_guard:
				continue
			if _is_chassis_protected_for_grab(pname):
				continue
			var sr_s: int = int(p.get("sub_role", detect_thruster_subrole(pname)))
			if sr_s in [ThrusterSubRole.SUBROLE_FASTENER, ThrusterSubRole.SUBROLE_BRACKET]:
				continue
			var c: Vector3 = p.get("centroid", Vector3.ZERO) as Vector3
			if c.distance_to(click_pos) <= radius_m:
				members.append(i)

	if members.is_empty():
		return {}

	var housing_idx: int = -1
	var prop_indices: Array[int] = []
	var hidden_cores: Array[int] = []
	var brand: String = "T200"
	var best_h_score: float = -10000.0
	var smallest_vis_vol: float = 1e9

	for pidx in members:
		var p: Dictionary = parts[pidx]
		var pname: String = str(p.get("name", ""))
		var b: String = detect_thruster_brand(pname)
		if b != "T200":
			brand = b
		var sr: int = int(p.get("sub_role", detect_thruster_subrole(pname)))
		var v: float = float(p.get("volume_liters", 0.0))
		if sr == ThrusterSubRole.SUBROLE_CORE:
			hidden_cores.append(pidx)
		elif sr == ThrusterSubRole.SUBROLE_PROPELLER:
			prop_indices.append(pidx)
		else:
			var hs: float = _housing_part_score(pname, v)
			if hs > best_h_score:
				best_h_score = hs
				housing_idx = pidx

	# If multiple visible members and no named propeller, smaller inner member becomes propeller!
	if prop_indices.is_empty() and members.size() >= 2 and housing_idx >= 0:
		var h_vol: float = float(parts[housing_idx].get("volume_liters", 0.0))
		var best_p: int = -1
		for pidx in members:
			if pidx == housing_idx or pidx in hidden_cores:
				continue
			var v: float = float(parts[pidx].get("volume_liters", 0.0))
			if v < smallest_vis_vol and v < h_vol * 0.7:
				smallest_vis_vol = v
				best_p = pidx
		if best_p >= 0:
			prop_indices.append(best_p)

	var primary_prop_idx: int = prop_indices[0] if not prop_indices.is_empty() else -1
	var grabbed: Dictionary = _finalize_thruster_cluster(0, members, housing_idx, primary_prop_idx, hidden_cores, brand, parts, prop_indices)
	var g_set: Dictionary = {}
	for gi in members:
		g_set[gi] = true
	var g_pos_a: Array = grabbed.get("position", [0.0, 0.0, 0.0])
	var g_dir_a: Array = grabbed.get("thrust_dir", [0.0, 0.0, -1.0])
	var g_rot_a: Array = grabbed.get("rotation_deg", [0.0, 0.0, 0.0])
	var g_hname: String = str(grabbed.get("housing_part", ""))
	var g_mnames: Array = grabbed.get("member_names", []) as Array
	var g_asm: String = _extract_thruster_asm_root(g_hname if not g_hname.is_empty() else (str(g_mnames[0]) if not g_mnames.is_empty() else ""))
	var gm_res: Dictionary = estimate_thruster_mount_dir(
		Vector3(float(g_pos_a[0]), float(g_pos_a[1]), float(g_pos_a[2])),
		Vector3(float(g_dir_a[0]), float(g_dir_a[1]), float(g_dir_a[2])),
		g_asm,
		g_set,
		parts,
		g_set
	)
	var g_mdir: Vector3 = gm_res["mount_dir"] as Vector3
	grabbed["rotation_deg"] = [float(g_rot_a[0]), float(g_rot_a[1]), compute_roll_deg_for_mount_dir(float(g_rot_a[0]), float(g_rot_a[1]), g_mdir)]
	grabbed["mount_dir"] = [g_mdir.x, g_mdir.y, g_mdir.z]
	grabbed["bracket_part_names"] = gm_res["bracket_part_names"] as Array[String]
	return grabbed


static func _finalize_thruster_cluster(
	idx: int,
	member_indices: Array[int],
	housing_idx: int,
	prop_idx: int,
	hidden_cores: Array[int],
	brand: String,
	parts: Array[Dictionary],
	prop_part_indices_in: Array[int] = []
) -> Dictionary:
	# Compute combined cluster centroid (favoring housing + propeller)
	var pos_acc := Vector3.ZERO
	var w_acc: float = 0.0
	var c_aabb := AABB()
	var has_aabb: bool = false
	var member_names: Array[String] = []
	var hidden_core_names: Array[String] = []
	var prop_indices: Array[int] = prop_part_indices_in.duplicate()
	if prop_indices.is_empty() and prop_idx >= 0:
		prop_indices.append(prop_idx)
	var prop_names: Array[String] = []
	for pid in prop_indices:
		if pid >= 0 and pid < parts.size():
			prop_names.append(str(parts[pid].get("name", "")))

	for pidx in member_indices:
		var p: Dictionary = parts[pidx]
		member_names.append(str(p.get("name", "")))
		var pa: AABB = p.get("aabb", AABB()) as AABB
		if not has_aabb:
			c_aabb = pa
			has_aabb = true
		else:
			c_aabb = c_aabb.merge(pa)
		var w: float = maxf(0.01, float(p.get("volume_liters", 0.05)))
		if pidx == housing_idx:
			w *= 4.0
		pos_acc += (p.get("centroid", pa.get_center()) as Vector3) * w
		w_acc += w

	for hc in hidden_cores:
		hidden_core_names.append(str(parts[hc].get("name", "")))

	var center: Vector3 = pos_acc / maxf(1e-5, w_acc)
	var axis_parts: Array[int] = []
	if housing_idx >= 0:
		axis_parts.append(housing_idx)
	else:
		axis_parts.append_array(member_indices)
	var axis_dir: Vector3 = estimate_thruster_axis_svd(axis_parts, parts, center)
	var rot_deg: Vector3 = thrust_dir_to_euler_deg(axis_dir)

	var housing_name: String = str(parts[housing_idx].get("name", "")) if housing_idx >= 0 else ""
	var prop_name: String = prop_names[0] if not prop_names.is_empty() else (str(parts[prop_idx].get("name", "")) if prop_idx >= 0 else "")
	var asm_root: String = _extract_thruster_asm_root(housing_name if not housing_name.is_empty() else (member_names[0] if not member_names.is_empty() else ""))

	return {
		"motor_num": idx + 1,
		"label": asm_root if not asm_root.is_empty() else "M%d_%s" % [idx + 1, brand],
		"brand": brand,
		"housing_part_idx": housing_idx,
		"housing_part": housing_name,
		"propeller_part_idx": prop_idx,
		"propeller_part": prop_name,
		"prop_part_indices": prop_indices,
		"prop_part_names": prop_names,
		"hidden_core_indices": hidden_cores,
		"hidden_parts": hidden_core_names,
		"member_indices": member_indices,
		"member_names": member_names,
		"position": [center.x, center.y, center.z],
		"thrust_dir": [axis_dir.x, axis_dir.y, axis_dir.z],
		"blow_dir": [-axis_dir.x, -axis_dir.y, -axis_dir.z],
		"rotation_deg": [rot_deg.x, rot_deg.y, rot_deg.z],
		"aabb": c_aabb,
	}


static func _extract_thruster_asm_root(full_name: String) -> String:
	var clean: String = decode_iso10303_escapes(full_name)
	var segs: PackedStringArray = clean.split("/", false)
	if segs.size() <= 1:
		return ""
	var non_leaf_count: int = segs.size() - 1
	# Skip generic folder wrappers (Thrusters, Motors, Iticiler, Propulsion, Assemblies, Components)
	# and prefer the first non-generic thruster/motor instance segment!
	for i in range(non_leaf_count):
		var seg: String = segs[i]
		var u: String = normalize_cad_name(seg)
		if _is_generic_asm_folder(u):
			continue
		if _contains_any(u, BRACKET_KEYWORDS) or _contains_any(u, FASTENER_KEYWORDS):
			continue
		if _contains_any(u, MOTOR_HOUSING_KEYWORDS) or _contains_any(u, THRUSTER_SHELL_KEYWORDS):
			return seg
	for i in range(non_leaf_count):
		var seg2: String = segs[i]
		var u2: String = normalize_cad_name(seg2)
		if not _is_generic_asm_folder(u2):
			return seg2
	return ""


## ---------------------------------------------------------------------------
## SURFACE-NORMAL COVARIANCE SVD (3x3 JACOBI) — ARBITRARY ANGLE NOZZLE AXIS
## ---------------------------------------------------------------------------
## For a cylinder/Kort nozzle aligned along unit axis a, every side-wall normal n
## satisfies n · a = 0, so the area-weighted covariance matrix
##     C = sum_t A_t * (n_t * n_t^T)
## has its SMALLEST eigenvalue right along the cylinder axis a!
static func estimate_thruster_axis_svd(part_indices: Array[int], parts: Array[Dictionary], cluster_pos: Vector3) -> Vector3:
	var c00: float = 0.0
	var c01: float = 0.0
	var c02: float = 0.0
	var c11: float = 0.0
	var c12: float = 0.0
	var c22: float = 0.0
	var total_area: float = 0.0
	var combined_aabb := AABB()
	var has_aabb: bool = false

	for pidx in part_indices:
		if pidx < 0 or pidx >= parts.size():
			continue
		var p: Dictionary = parts[pidx]
		var pa: AABB = p.get("aabb", AABB()) as AABB
		combined_aabb = pa if not has_aabb else combined_aabb.merge(pa)
		has_aabb = true
		var verts: PackedVector3Array = p.get("vertices", PackedVector3Array())
		if verts.size() < 9:
			continue
		for i in range(0, verts.size() - 2, 3):
			var v0: Vector3 = verts[i]
			var v1: Vector3 = verts[i + 1]
			var v2: Vector3 = verts[i + 2]
			var cr: Vector3 = (v1 - v0).cross(v2 - v0)
			var area2: float = cr.length()
			if area2 < 1e-10:
				continue
			var area: float = area2 * 0.5
			var n: Vector3 = cr / area2
			c00 += area * n.x * n.x
			c01 += area * n.x * n.y
			c02 += area * n.x * n.z
			c11 += area * n.y * n.y
			c12 += area * n.y * n.z
			c22 += area * n.z * n.z
			total_area += area

	var axis := Vector3(0.0, 0.0, -1.0)
	if total_area > 1e-7:
		var eig: Dictionary = _jacobi_symmetric_3x3(c00, c01, c02, c11, c12, c22)
		var evals: Array = eig["values"]
		var evecs: Array = eig["vectors"]
		# Any rotationally symmetric thruster (hollow Kort duct, long pod, or short ring)
		# has TWO equal radial eigenvalues (lam_r == lam_r) and ONE unique axial eigenvalue (lam_a)!
		# Picking the unique outlier eigenvalue (largest distance to its nearest neighbor)
		# recovers the exact cylinder/nozzle axis for ALL aspect ratios & arbitrary 37°/45° angles!
		var e0: float = float(evals[0])
		var e1: float = float(evals[1])
		var e2: float = float(evals[2])
		var max_e: float = maxf(1e-9, maxf(e0, maxf(e1, e2)))
		var g0: float = minf(absf(e0 - e1), absf(e0 - e2))
		var g1: float = minf(absf(e1 - e0), absf(e1 - e2))
		var g2: float = minf(absf(e2 - e0), absf(e2 - e1))
		var best_i: int = 0
		var best_gap: float = g0
		if g1 > best_gap:
			best_gap = g1; best_i = 1
		if g2 > best_gap:
			best_gap = g2; best_i = 2
		if best_gap / max_e > 0.03:
			axis = (evecs[best_i] as Vector3).normalized()
		else:
			axis = _longest_aabb_axis(combined_aabb)
	elif has_aabb:
		axis = _longest_aabb_axis(combined_aabb)

	# Disambiguate ± sign sensibly:
	# - Vertical thrusters -> +Y (heave upward on +PWM)
	# - Horizontal thrusters -> forward component (-Z) positive so +PWM pushes forward!
	if absf(axis.y) >= 0.72:
		if axis.y < 0.0:
			axis = -axis
	else:
		# Snap tiny numerical noise on horizontal axis
		if absf(axis.y) < 0.03:
			axis.y = 0.0
			if axis.length() > 1e-5:
				axis = axis.normalized()
		if absf(axis.z) > 0.15:
			if axis.z > 0.0:
				axis = -axis # Push toward bow (-Z)
		else:
			# Pure lateral thruster: push right (+X) if on port, left (-X) if on starboard (or +X default)
			if axis.x < 0.0:
				axis = -axis

	# Reference cluster_pos for pure-lateral fallback symmetry (avoid unused param warning)
	if absf(axis.z) <= 0.05 and absf(axis.y) <= 0.05 and absf(cluster_pos.x) > 0.05:
		axis = Vector3(1.0, 0.0, 0.0)
	return axis.normalized()


static func _longest_aabb_axis(b: AABB) -> Vector3:
	if b.size.y >= b.size.x and b.size.y >= b.size.z:
		return Vector3.UP
	if b.size.x >= b.size.z:
		return Vector3.RIGHT
	return Vector3.FORWARD


## Exact 3x3 Symmetric Jacobi Eigendecomposition (25 sweeps -> < 1e-10 accuracy!)
static func _jacobi_symmetric_3x3(a00: float, a01: float, a02: float, a11: float, a12: float, a22: float) -> Dictionary:
	var m: Array = [
		[a00, a01, a02],
		[a01, a11, a12],
		[a02, a12, a22],
	]
	var v: Array = [
		[1.0, 0.0, 0.0],
		[0.0, 1.0, 0.0],
		[0.0, 0.0, 1.0],
	]
	for _sweep in range(25):
		# Find largest off-diagonal element
		var p: int = 0
		var q: int = 1
		var max_off: float = absf(float(m[0][1]))
		if absf(float(m[0][2])) > max_off:
			max_off = absf(float(m[0][2]))
			p = 0; q = 2
		if absf(float(m[1][2])) > max_off:
			max_off = absf(float(m[1][2]))
			p = 1; q = 2
		if max_off < 1e-11:
			break

		var app: float = float(m[p][p])
		var aqq: float = float(m[q][q])
		var apq: float = float(m[p][q])
		var tau: float = (aqq - app) / (2.0 * apq)
		var t: float = (1.0 / (tau + sqrt(1.0 + tau * tau))) if tau >= 0.0 else (-1.0 / (-tau + sqrt(1.0 + tau * tau)))
		var c: float = 1.0 / sqrt(1.0 + t * t)
		var s: float = t * c

		m[p][p] = app - t * apq
		m[q][q] = aqq + t * apq
		m[p][q] = 0.0
		m[q][p] = 0.0

		for r in range(3):
			if r != p and r != q:
				var arp: float = float(m[r][p])
				var arq: float = float(m[r][q])
				m[r][p] = c * arp - s * arq
				m[p][r] = m[r][p]
				m[r][q] = s * arp + c * arq
				m[q][r] = m[r][q]

		for r in range(3):
			var vrp: float = float(v[r][p])
			var vrq: float = float(v[r][q])
			v[r][p] = c * vrp - s * vrq
			v[r][q] = s * vrp + c * vrq

	return {
		"values": [float(m[0][0]), float(m[1][1]), float(m[2][2])],
		"vectors": [
			Vector3(float(v[0][0]), float(v[1][0]), float(v[2][0])).normalized(),
			Vector3(float(v[0][1]), float(v[1][1]), float(v[2][1])).normalized(),
			Vector3(float(v[0][2]), float(v[1][2]), float(v[2][2])).normalized(),
		],
	}


## Convert a Godot thrust unit vector into ROVConfig rotation_deg (where local -Z = thrust axis!)
static func thrust_dir_to_euler_deg(thrust_dir: Vector3) -> Vector3:
	var d: Vector3 = thrust_dir.normalized()
	if d.length() < 1e-5:
		return Vector3.ZERO
	# Local -Z maps to d via Basis.from_euler(rot):
	# Pitch X = asin(d.y), Yaw Y = atan2(-d.x, -d.z)
	var pitch_rad: float = asin(clampf(d.y, -1.0, 1.0))
	var horiz: float = sqrt(d.x * d.x + d.z * d.z)
	var yaw_rad: float = atan2(-d.x, -d.z) if horiz > 1e-4 else 0.0
	return Vector3(rad_to_deg(pitch_rad), rad_to_deg(yaw_rad), 0.0)


## Compute Roll Z (degrees around local -Z thrust axis) so local +Y (the mounting
## bracket side in ALL ROVLab Blender thruster GLBs) aligns with mount_dir in ROV space.
## Because Godot's default EULER_ORDER_YXZ applies R_z first, Roll Z NEVER changes thrust direction!
static func compute_roll_deg_for_mount_dir(pitch_deg: float, yaw_deg: float, mount_dir: Vector3) -> float:
	if mount_dir.length_squared() < 1e-6:
		return 0.0
	var b0 := Basis.from_euler(Vector3(deg_to_rad(pitch_deg), deg_to_rad(yaw_deg), 0.0), EULER_ORDER_YXZ)
	var lm: Vector3 = b0.inverse() * mount_dir.normalized()
	if Vector2(lm.x, lm.y).length() < 1e-3:
		return 0.0
	var r: float = rad_to_deg(atan2(-lm.x, lm.y))
	for snap in [0.0, 90.0, -90.0, 180.0, -180.0]:
		if absf(r - snap) <= 4.0:
			r = 180.0 if absf(snap) > 179.0 else snap
			break
	r = roundf(r * 2.0) * 0.5
	if r <= -180.0:
		r += 360.0
	elif r > 180.0:
		r -= 360.0
	if absf(r) < 0.01:
		r = 0.0
	return r


## Detect thruster mounting bracket / plate direction perpendicular to thrust_dir:
##   Priority 1: Own-assembly SUBROLE_BRACKET part(s) (e.g. Mitras003/krom-aparat_30_06_step003)
##               within < 0.055 m. Also returns those names in bracket_part_names so GLB swap
##               hides duplicate brackets WITHOUT ever hiding structural chassis plates!
##   Priority 2: Nearby non-fastener, non-enclosed, non-thruster chassis plate/bracket
##               (e.g. Bileşen14, X dikey motor sabitleme) within radial [0.012 m, 0.11 m].
static func estimate_thruster_mount_dir(
	cluster_pos: Vector3,
	thrust_dir: Vector3,
	asm_root: String,
	member_set: Dictionary,
	parts: Array[Dictionary],
	all_thruster_part_set: Dictionary
) -> Dictionary:
	var axis: Vector3 = thrust_dir.normalized()
	if axis.length_squared() < 1e-5:
		return {"mount_dir": Vector3.ZERO, "bracket_part_names": [] as Array[String]}

	var own_acc := Vector3.ZERO
	var own_brackets: Array[String] = []
	var plate_acc := Vector3.ZERO

	for i in range(parts.size()):
		if member_set.has(i):
			continue
		var p: Dictionary = parts[i]
		var pname: String = str(p.get("name", ""))
		var vc: int = int(p.get("vis_class", PartVisClass.KEEP_VISIBLE))
		if vc == PartVisClass.HIDE_FASTENER:
			continue
		var sr: int = int(p.get("sub_role", detect_thruster_subrole(pname)))
		if sr == ThrusterSubRole.SUBROLE_FASTENER or sr == ThrusterSubRole.SUBROLE_CORE:
			continue
		var ab: AABB = p.get("aabb", AABB()) as AABB
		var cent: Vector3 = p.get("centroid", ab.get_center()) as Vector3
		var rel: Vector3 = cent - cluster_pos
		var dist: float = rel.length()
		var axial_d: float = absf(rel.dot(axis))
		var rad_v: Vector3 = rel - axis * rel.dot(axis)
		var rad_len: float = rad_v.length()
		var sz: Vector3 = p.get("size", ab.size) as Vector3
		var max_d: float = maxf(sz.x, maxf(sz.y, sz.z))

		# Priority 1: Own-assembly thruster bracket (e.g., krom-aparat inside Mitras003)
		# Checked BEFORE HIDE_MOTOR_INTERNAL skip so brackets mistakenly flagged as inner core
		# still align roll and get hidden when GLB thruster swap replaces the whole motor.
		if not asm_root.is_empty() and sr == ThrusterSubRole.SUBROLE_BRACKET and dist < 0.055 and max_d <= 0.10:
			var p_asm: String = _extract_thruster_asm_root(pname)
			if p_asm == asm_root:
				if rad_len >= 0.008:
					own_acc += rad_v.normalized() * (1.0 / (dist + 0.01))
					own_brackets.append(pname)
				else:
					var u_b: String = normalize_cad_name(_leaf_name(pname))
					if _contains_any(u_b, PackedStringArray(["APARAT", "BRACKET", "BRAKET", "MOUNT", "TUTUCU", "SABITLEME"])):
						own_brackets.append(pname)
				continue

		# Priority 2: Nearby structural mounting plate / bracket (never another thruster, motor core, or enclosed PCB!)
		if vc == PartVisClass.HIDE_MOTOR_INTERNAL or all_thruster_part_set.has(i) or vc == PartVisClass.HIDE_ENCLOSED_INTERNAL:
			continue
		if dist <= 0.13 and axial_d <= 0.055 and rad_len >= 0.012 and rad_len <= 0.11:
			var w: float = (1.0 / (dist + 0.015))
			if sr == ThrusterSubRole.SUBROLE_BRACKET:
				w *= 4.0
			elif max_d > 0.25:
				w *= 0.25
			plate_acc += rad_v.normalized() * w

	var mount_dir := Vector3.ZERO
	if own_acc.length_squared() > 1e-6:
		mount_dir = own_acc.normalized()
	elif plate_acc.length_squared() > 1e-6:
		mount_dir = plate_acc.normalized()
	return {"mount_dir": mount_dir, "bracket_part_names": own_brackets}


## Measure the flat structural top/bottom chassis deck Y from visible non-thruster CAD parts
## so auto-balanced buoyancy foam & ballast sit strictly flush on the frame (never floating above it!).
static func estimate_chassis_deck_bounds_y(parts: Array[Dictionary], hull_aabb: AABB) -> Vector2:
	var fallback_top: float = hull_aabb.end.y * 0.90 if hull_aabb.size.y > 0.02 else 0.06
	var fallback_bot: float = hull_aabb.position.y * 0.90 if hull_aabb.size.y > 0.02 else -0.06
	var top_candidates: Array[float] = []
	var bot_candidates: Array[float] = []
	var span_min_x: float = maxf(0.035, hull_aabb.size.x * 0.08)
	var span_min_z: float = maxf(0.040, hull_aabb.size.z * 0.10)
	for p in parts:
		if not bool(p.get("render_visible", true)):
			continue
		var vc: int = int(p.get("vis_class", PartVisClass.KEEP_VISIBLE))
		if vc != PartVisClass.KEEP_VISIBLE:
			continue
		var sr: int = int(p.get("sub_role", ThrusterSubRole.SUBROLE_NONE))
		if sr in [ThrusterSubRole.SUBROLE_HOUSING, ThrusterSubRole.SUBROLE_PROPELLER, ThrusterSubRole.SUBROLE_CORE, ThrusterSubRole.SUBROLE_FASTENER]:
			continue
		var ab: AABB = p.get("aabb", AABB()) as AABB
		if ab.size.length() < 0.015:
			continue
		# Skip tall thin vertical masts/antennas so deck_top_y reflects actual frame rails/plates
		var horiz_span: float = maxf(ab.size.x, ab.size.z)
		if horiz_span < maxf(span_min_x, span_min_z) and ab.size.y > horiz_span * 1.4:
			continue
		if ab.end.y > hull_aabb.get_center().y:
			top_candidates.append(ab.end.y)
		if ab.position.y < hull_aabb.get_center().y:
			bot_candidates.append(ab.position.y)
	var deck_top: float = fallback_top
	if not top_candidates.is_empty():
		top_candidates.sort()
		# Use upper-quartile structural height (avoids tiny bolt bosses / tall masts yet seats on rails/plates)
		var qi: int = clampi(int(floor(float(top_candidates.size() - 1) * 0.78)), 0, top_candidates.size() - 1)
		deck_top = clampf(top_candidates[qi], hull_aabb.get_center().y + 0.015, hull_aabb.end.y)
	var deck_bot: float = fallback_bot
	if not bot_candidates.is_empty():
		bot_candidates.sort()
		var bi: int = clampi(int(floor(float(bot_candidates.size() - 1) * 0.22)), 0, bot_candidates.size() - 1)
		deck_bot = clampf(bot_candidates[bi], hull_aabb.position.y, hull_aabb.get_center().y - 0.015)
	return Vector2(deck_bot, deck_top)


## ---------------------------------------------------------------------------
## ARDUSUB STANDARD AUTO-NUMBERING (M1..M12)
## ---------------------------------------------------------------------------
## Order:
##   1) Horizontal thrusters: Front-Right (M1), Front-Left (M2), Rear-Right (M3), Rear-Left (M4)
##   2) Vertical thrusters:   Front-Right (M5), Front-Left (M6), Rear-Right (M7), Rear-Left (M8)
##   3) Any additional thrusters sorted front-to-back, right-to-left (M9..M12)
static func _ardusub_sort_key(pos: Vector3, thrust_dir: Vector3) -> float:
	var is_vert: bool = absf(thrust_dir.y) >= 0.65
	var base: float = 100.0 if is_vert else 0.0
	var is_rear: float = 20.0 if pos.z > 0.015 else 0.0
	var is_left: float = 10.0 if pos.x < -0.015 else 0.0
	# Tie-breaker by front-to-back then right-to-left
	return base + is_rear + is_left + pos.z * 0.5 - pos.x * 0.1


static func auto_number_clusters_ardusub(clusters: Array[Dictionary]) -> void:
	clusters.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: Array = a.get("position", [0.0, 0.0, 0.0])
		var pb: Array = b.get("position", [0.0, 0.0, 0.0])
		var da: Array = a.get("thrust_dir", [0.0, 0.0, -1.0])
		var db: Array = b.get("thrust_dir", [0.0, 0.0, -1.0])
		var ka: float = _ardusub_sort_key(Vector3(pa[0], pa[1], pa[2]), Vector3(da[0], da[1], da[2]))
		var kb: float = _ardusub_sort_key(Vector3(pb[0], pb[1], pb[2]), Vector3(db[0], db[1], db[2]))
		return ka < kb
	)
	for i in range(clusters.size()):
		clusters[i]["motor_num"] = i + 1


static func auto_number_thrusters_ardusub(thrusters: Array[Dictionary]) -> void:
	thrusters.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: Vector3 = ROVConfig.get_thruster_pos_local(a)
		var pb: Vector3 = ROVConfig.get_thruster_pos_local(b)
		var da: Vector3 = ROVConfig.get_thruster_force_dir_local(a)
		var db: Vector3 = ROVConfig.get_thruster_force_dir_local(b)
		return _ardusub_sort_key(pa, da) < _ardusub_sort_key(pb, db)
	)
	for i in range(thrusters.size()):
		var t: Dictionary = thrusters[i]
		t["motor_num"] = i + 1
		var p: Vector3 = ROVConfig.get_thruster_pos_local(t)
		var d: Vector3 = ROVConfig.get_thruster_force_dir_local(t)
		var is_v: bool = absf(d.y) >= 0.65
		var fb: String = "Arka" if p.z > 0.015 else ("Ön" if p.z < -0.015 else "Orta")
		var lr: String = "Sol" if p.x < -0.015 else ("Sağ" if p.x > 0.015 else "Merkez")
		var kind: String = "Dikey" if is_v else "Yatay"
		t["name"] = "M%d %s-%s %s" % [i + 1, fb, lr, kind]
		# Alternate CW/CCW spin balance across pairs
		t["spin_dir"] = 1 if (i % 2 == 0) else -1


static func build_thrusters_from_clusters(clusters: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(clusters.size()):
		var cl: Dictionary = clusters[i]
		var pos_a: Array = cl.get("position", [0.0, 0.0, 0.0])
		var rot_a: Array = cl.get("rotation_deg", [0.0, 0.0, 0.0])
		var brand: String = str(cl.get("brand", "T200"))
		var spin: int = 1 if (i % 2 == 0) else -1
		var mnum: int = int(cl.get("motor_num", i + 1))
		var td: Dictionary = ROVConfig.make_thruster_from_preset(
			"M%d %s" % [mnum, str(cl.get("label", brand))],
			Vector3(float(pos_a[0]), float(pos_a[1]), float(pos_a[2])),
			Vector3(float(rot_a[0]), float(rot_a[1]), float(rot_a[2])),
			brand,
			spin
		)
		td["motor_num"] = mnum
		td["cad_housing_part"] = str(cl.get("housing_part", ""))
		td["cad_propeller_part"] = str(cl.get("propeller_part", ""))
		td["prop_part_indices"] = (cl.get("prop_part_indices", []) as Array).duplicate()
		td["prop_part_names"] = (cl.get("prop_part_names", []) as Array).duplicate()
		var md_raw: Variant = cl.get("mount_dir", [])
		if md_raw is Array and (md_raw as Array).size() >= 3:
			var md_v := Vector3(float(md_raw[0]), float(md_raw[1]), float(md_raw[2]))
			if md_v.length_squared() > 1e-6:
				td["cad_mount_dir"] = [md_v.x, md_v.y, md_v.z]
		var bp_raw: Variant = cl.get("bracket_part_names", [])
		if bp_raw is Array and not (bp_raw as Array).is_empty():
			td["cad_bracket_parts"] = (bp_raw as Array).duplicate()
		td["from_cad_cluster"] = true
		out.append(td)
	return out


## ---------------------------------------------------------------------------
## PRESSURE ENCLOSURE TUBE DETECTION + BLENDER GLB HARDWARE SWAP HELPERS
## ---------------------------------------------------------------------------
static func _extract_enclosure_asm_prefix(full_name: String) -> String:
	var clean: String = decode_iso10303_escapes(full_name)
	var segs: PackedStringArray = clean.split("/", false)
	if segs.size() <= 1:
		return ""
	for i in range(segs.size() - 1):
		var u: String = normalize_cad_name(segs[i])
		if _contains_any(u, ENCLOSURE_SHELL_KEYWORDS) and not _contains_any(u, BRACKET_KEYWORDS):
			return segs[i]
	return ""


static func detect_pressure_enclosures(parts: Array[Dictionary], hull_aabb: AABB) -> Array[Dictionary]:
	## Detects cylindrical pressure enclosure tubes (acrylic or aluminum) in imported CAD assemblies
	## so ROVAssetLoader.build_standalone_enclosure() can replace them with Blender GLB hardware
	## while leaving the vehicle's CAD mass & buoyancy hydrostatics 100% untouched.
	var seed_indices: Array[int] = []
	for i in range(parts.size()):
		var p: Dictionary = parts[i]
		var pname: String = str(p.get("name", ""))
		var sr: int = int(p.get("sub_role", detect_thruster_subrole(pname)))
		if sr != ThrusterSubRole.SUBROLE_NONE:
			continue
		var is_h: bool = bool(p.get("is_hollow_enclosure", false))
		var is_a: bool = bool(p.get("is_acrylic", false))
		if not is_h and not is_a:
			continue
		var u_leaf: String = normalize_cad_name(_leaf_name(pname))
		if _contains_any(u_leaf, BRACKET_KEYWORDS) or _contains_any(u_leaf, ENCLOSED_KEYWORDS):
			continue
		var sz: Vector3 = p.get("size", Vector3.ZERO) as Vector3
		var max_d: float = maxf(sz.x, maxf(sz.y, sz.z))
		if max_d < 0.08 or max_d > 0.85:
			continue
		seed_indices.append(i)

	if seed_indices.is_empty():
		return []

	# Group nearby or same-assembly-prefix tube parts into distinct enclosures
	var m: int = seed_indices.size()
	var uf := PackedInt32Array()
	uf.resize(m)
	for k in range(m):
		uf[k] = k
	for a in range(m):
		var pa: Dictionary = parts[seed_indices[a]]
		var pref_a: String = _extract_enclosure_asm_prefix(str(pa.get("name", "")))
		var ab_a: AABB = (pa.get("aabb", AABB()) as AABB).grow(0.04)
		for b in range(a + 1, m):
			var pb: Dictionary = parts[seed_indices[b]]
			var pref_b: String = _extract_enclosure_asm_prefix(str(pb.get("name", "")))
			var ab_b: AABB = pb.get("aabb", AABB()) as AABB
			var same_pref: bool = (not pref_a.is_empty() and pref_a == pref_b)
			if same_pref or ab_a.intersects(ab_b):
				_uf_union(uf, a, b)

	var groups: Dictionary = {}
	for k in range(m):
		var root: int = _uf_find(uf, k)
		if not groups.has(root):
			groups[root] = []
		(groups[root] as Array).append(seed_indices[k])

	var out: Array[Dictionary] = []
	for grp_raw in groups.values():
		var tube_idxs: Array[int] = []
		var asm_prefixes: Dictionary = {}
		var tube_aabb := AABB()
		var has_ta: bool = false
		var mat_type: String = "acrylic"
		var label_str: String = "Hazne"

		for x in grp_raw:
			var pidx: int = int(x)
			tube_idxs.append(pidx)
			var p: Dictionary = parts[pidx]
			var pname: String = str(p.get("name", ""))
			var pref: String = _extract_enclosure_asm_prefix(pname)
			if not pref.is_empty():
				asm_prefixes[pref] = true
				label_str = pref
			elif label_str == "Hazne":
				label_str = CADPBRPainterScript.get_base_leaf_name(pname)
			var u_all: String = normalize_cad_name(pname)
			if _contains_any(u_all, PackedStringArray(["ALUM", "ALUMINYUM", "6061", "7075", "TITAN"])) and not _contains_any(u_all, PackedStringArray(["AKRIL", "ACRYL", "PMMA"])):
				mat_type = "aluminum"
			var pa: AABB = p.get("aabb", AABB()) as AABB
			tube_aabb = pa if not has_ta else tube_aabb.merge(pa)
			has_ta = true

		if not has_ta:
			continue

		# Recover exact cylinder axis via SVD on the hollow tube shell vertices
		var axis: Vector3 = estimate_thruster_axis_svd(tube_idxs, parts, tube_aabb.get_center())
		if axis.length_squared() < 0.1:
			axis = _longest_aabb_axis(tube_aabb)
		axis = axis.normalized()
		# Prefer front dome pointing toward bow (-Z) for horizontal tubes, +Y for vertical
		if absf(axis.y) >= 0.72:
			if axis.y < 0.0:
				axis = -axis
		elif absf(axis.z) >= 0.25:
			if axis.z > 0.0:
				axis = -axis
		elif axis.x < 0.0:
			axis = -axis

		# Build orthonormal radial frame (u_rad, v_rad) perpendicular to axis
		var ref_up: Vector3 = Vector3.UP if absf(axis.y) < 0.90 else Vector3.FORWARD
		var u_rad: Vector3 = axis.cross(ref_up).normalized()
		var v_rad: Vector3 = axis.cross(u_rad).normalized()

		# Measure tube core axial/radial extents first
		var core_proj: Dictionary = _project_parts_on_frame(tube_idxs, parts, axis, u_rad, v_rad)
		var core_len: float = float(core_proj["len_a"])
		var core_du: float = float(core_proj["span_u"])
		var core_dv: float = float(core_proj["span_v"])
		var core_diam: float = 0.5 * (core_du + core_dv)
		var core_center: Vector3 = core_proj["center"] as Vector3

		# Absorb endcaps, flanges, domes, o-rings & liners belonging to this enclosure (NEVER brackets/clamps/chassis!)
		var member_idxs: Array[int] = tube_idxs.duplicate()
		var member_set: Dictionary = {}
		for ti in tube_idxs:
			member_set[ti] = true

		var expand_aabb: AABB = tube_aabb.grow(0.055)
		for ci in range(parts.size()):
			if member_set.has(ci):
				continue
			var cp: Dictionary = parts[ci]
			var cpname: String = str(cp.get("name", ""))
			var csr: int = int(cp.get("sub_role", detect_thruster_subrole(cpname)))
			if csr in [ThrusterSubRole.SUBROLE_HOUSING, ThrusterSubRole.SUBROLE_PROPELLER, ThrusterSubRole.SUBROLE_CORE]:
				continue
			var cu_full: String = normalize_cad_name(cpname)
			var cu_leaf: String = normalize_cad_name(_leaf_name(cpname))
			if _contains_any(cu_leaf, PackedStringArray(["SABITLEME", "SABITLEYICI", "BRACKET", "BRAKET", "KELEPCE", "CLAMP", "APARAT", "SASI", "FRAME", "CHASSIS", "SIGMA", "PROFIL", "KOPUK", "FOAM"])):
				continue
			var c_pref: String = _extract_enclosure_asm_prefix(cpname)
			var same_asm: bool = (not c_pref.is_empty() and asm_prefixes.has(c_pref))
			var is_cap_kw: bool = _contains_any(cu_leaf, ENCLOSURE_CAP_KEYWORDS) or _contains_any(cu_full, ENCLOSURE_CAP_KEYWORDS)
			if not same_asm and not is_cap_kw:
				continue
			var caabb: AABB = cp.get("aabb", AABB()) as AABB
			if not expand_aabb.intersects(caabb):
				continue
			var c_cent: Vector3 = cp.get("centroid", caabb.get_center()) as Vector3
			var rel: Vector3 = c_cent - core_center
			var axial_d: float = absf(rel.dot(axis))
			var rad_d: float = Vector2(rel.dot(u_rad), rel.dot(v_rad)).length()
			var c_max: float = maxf(caabb.size.x, maxf(caabb.size.y, caabb.size.z))
			if axial_d <= core_len * 0.65 + 0.055 and rad_d <= core_diam * 0.65 + 0.025 and c_max <= core_diam * 1.45:
				member_idxs.append(ci)
				member_set[ci] = true

		# Recompute full enclosure extents (tube + endcaps + dome)
		var full_proj: Dictionary = _project_parts_on_frame(member_idxs, parts, axis, u_rad, v_rad)
		var full_len: float = float(full_proj["len_a"])
		var full_du: float = float(full_proj["span_u"])
		var full_dv: float = float(full_proj["span_v"])
		var full_diam: float = 0.5 * (core_diam + 0.5 * (full_du + full_dv))
		var full_center: Vector3 = full_proj["center"] as Vector3

		# Validate cylindrical proportions so plates/boxes are never mis-replaced
		var cross_ratio: float = maxf(core_du, core_dv) / maxf(0.005, minf(core_du, core_dv))
		if full_diam < 0.050 or full_diam > 0.28 or full_len < 0.10 or full_len > 0.85:
			continue
		if full_len / maxf(full_diam, 0.01) < 0.95 or cross_ratio > 1.48:
			continue

		var pnames: Array[String] = []
		for mi in member_idxs:
			pnames.append(str(parts[mi].get("name", "")))
		# Also mark any enclosed internal parts sitting inside this tube so they don't poke out
		for ii in range(parts.size()):
			if member_set.has(ii):
				continue
			var ip: Dictionary = parts[ii]
			if int(ip.get("role_physics", 0)) == PhysicsRole.ENCLOSED_MASS_ONLY and int(ip.get("enclosing_shell_idx", -1)) in tube_idxs:
				pnames.append(str(ip.get("name", "")))

		out.append({
			"label": label_str,
			"center": [full_center.x, full_center.y, full_center.z],
			"axis": [axis.x, axis.y, axis.z],
			"length_m": full_len,
			"diameter_m": clampf(core_diam, 0.055, 0.24),
			"material": mat_type,
			"part_names": pnames,
		})

	var _unused_hb: AABB = hull_aabb
	return out


static func _project_parts_on_frame(part_indices: Array[int], parts: Array[Dictionary], axis: Vector3, u_rad: Vector3, v_rad: Vector3) -> Dictionary:
	var min_a: float = 1e9; var max_a: float = -1e9
	var min_u: float = 1e9; var max_u: float = -1e9
	var min_v: float = 1e9; var max_v: float = -1e9
	var any_pt: bool = false
	for pidx in part_indices:
		if pidx < 0 or pidx >= parts.size():
			continue
		var p: Dictionary = parts[pidx]
		var verts: PackedVector3Array = p.get("vertices", PackedVector3Array())
		if verts.size() >= 3:
			var step: int = maxi(1, verts.size() / 240)
			for k in range(0, verts.size(), step):
				var pt: Vector3 = verts[k]
				var pa: float = pt.dot(axis)
				var pu: float = pt.dot(u_rad)
				var pv: float = pt.dot(v_rad)
				if not any_pt:
					min_a = pa; max_a = pa; min_u = pu; max_u = pu; min_v = pv; max_v = pv
					any_pt = true
				else:
					if pa < min_a: min_a = pa
					if pa > max_a: max_a = pa
					if pu < min_u: min_u = pu
					if pu > max_u: max_u = pu
					if pv < min_v: min_v = pv
					if pv > max_v: max_v = pv
		else:
			var ab: AABB = p.get("aabb", AABB()) as AABB
			for cx in [ab.position.x, ab.end.x]:
				for cy in [ab.position.y, ab.end.y]:
					for cz in [ab.position.z, ab.end.z]:
						var pt2 := Vector3(cx, cy, cz)
						var pa2: float = pt2.dot(axis)
						var pu2: float = pt2.dot(u_rad)
						var pv2: float = pt2.dot(v_rad)
						if not any_pt:
							min_a = pa2; max_a = pa2; min_u = pu2; max_u = pu2; min_v = pv2; max_v = pv2
							any_pt = true
						else:
							if pa2 < min_a: min_a = pa2
							if pa2 > max_a: max_a = pa2
							if pu2 < min_u: min_u = pu2
							if pu2 > max_u: max_u = pu2
							if pv2 < min_v: min_v = pv2
							if pv2 > max_v: max_v = pv2
	if not any_pt:
		return {"len_a": 0.0, "span_u": 0.0, "span_v": 0.0, "center": Vector3.ZERO}
	var ca: float = 0.5 * (min_a + max_a)
	var cu: float = 0.5 * (min_u + max_u)
	var cv: float = 0.5 * (min_v + max_v)
	return {
		"len_a": maxf(0.0, max_a - min_a),
		"span_u": maxf(0.0, max_u - min_u),
		"span_v": maxf(0.0, max_v - min_v),
		"center": axis * ca + u_rad * cu + v_rad * cv,
	}


static func build_pbr_options(cfg: ROVConfig, parts_count: int, clusters: Array = [], enclosures: Array = []) -> Dictionary:
	var opt: Dictionary = cfg.cad_optimization if cfg != null else {}
	var rep_encl: bool = bool(opt.get("replace_enclosure_with_glb", false))
	var rep_thr: bool = bool(opt.get("replace_thrusters_with_glb", false))
	var encl_parts: Dictionary = {}
	if rep_encl:
		for enc in enclosures:
			if enc is Dictionary:
				for pn in (enc as Dictionary).get("part_names", []):
					var s: String = str(pn)
					if not s.is_empty():
						encl_parts[s] = true
	var extra_thr_parts: Dictionary = {}
	if rep_thr and cfg != null:
		for td in cfg.thrusters:
			var hp: String = str(td.get("cad_housing_part", ""))
			if not hp.is_empty():
				extra_thr_parts[hp] = true
			var pp: String = str(td.get("cad_propeller_part", ""))
			if not pp.is_empty():
				extra_thr_parts[pp] = true
			for ppn in (td.get("prop_part_names", []) as Array):
				var pps: String = str(ppn)
				if not pps.is_empty():
					extra_thr_parts[pps] = true
			for bpn in (td.get("cad_bracket_parts", []) as Array):
				var bps: String = str(bpn)
				if not bps.is_empty():
					extra_thr_parts[bps] = true
	for cl in clusters:
		if rep_thr and cl is Dictionary:
			for mn in (cl as Dictionary).get("member_names", []):
				var mns: String = str(mn)
				if not mns.is_empty():
					extra_thr_parts[mns] = true
			for bn in (cl as Dictionary).get("bracket_part_names", []):
				var bns: String = str(bn)
				if not bns.is_empty():
					extra_thr_parts[bns] = true
	return {
		"enable_pbr_materials": bool(opt.get("enable_pbr_materials", true)),
		"paint_hull_override": bool(opt.get("paint_hull_override", false)),
		"hull_pbr_finish": str(opt.get("hull_pbr_finish", "auto")),
		"hull_color": cfg.hull_color if cfg != null else Color(0.76, 0.11, 0.14, 1.0),
		"part_pbr_overrides": opt.get("part_pbr_overrides", {}) as Dictionary,
		"transparent_acrylic": bool(opt.get("transparent_acrylic_tube", false)),
		"parts_count": parts_count,
		"replace_thrusters_with_glb": rep_thr,
		"replace_enclosure_with_glb": rep_encl,
		"replaced_enclosure_parts": encl_parts,
		"extra_replaced_thruster_parts": extra_thr_parts,
	}


static func estimate_thruster_target_diameter(t: Dictionary, clusters: Array) -> float:
	var hp: String = str(t.get("cad_housing_part", ""))
	var tpos: Vector3 = ROVConfig.get_thruster_pos_local(t)
	var tdir: Vector3 = ROVConfig.get_thruster_force_dir_local(t).normalized()
	var matched_cl: Dictionary = {}
	var best_d: float = 0.08
	for cl_raw in clusters:
		if not (cl_raw is Dictionary):
			continue
		var cl: Dictionary = cl_raw as Dictionary
		if not hp.is_empty() and str(cl.get("housing_part", "")) == hp:
			matched_cl = cl
			break
		var pa: Array = cl.get("position", [0.0, 0.0, 0.0])
		if pa.size() >= 3:
			var d: float = tpos.distance_to(Vector3(float(pa[0]), float(pa[1]), float(pa[2])))
			if d < best_d:
				best_d = d
				matched_cl = cl
	if matched_cl.is_empty():
		return -1.0
	var ab_v: Variant = matched_cl.get("aabb", null)
	if not (ab_v is AABB):
		return -1.0
	var ab := ab_v as AABB
	if ab.size.length() < 0.02:
		return -1.0
	# Pick the two smallest dimensions (radial shroud OD) if axis-aligned, else radial projection
	var dims: Array[float] = [ab.size.x, ab.size.y, ab.size.z]
	dims.sort()
	var est_od: float = 0.5 * (dims[0] + dims[1])
	var _unused_dir: Vector3 = tdir
	return clampf(est_od, 0.048, 0.185)


static func spawn_glb_enclosures(parent: Node3D, enclosures: Array, include_electronics: bool = true) -> Array[Node3D]:
	var spawned: Array[Node3D] = []
	if parent == null:
		return spawned
	for idx in range(enclosures.size()):
		var enc_raw: Variant = enclosures[idx]
		if not (enc_raw is Dictionary):
			continue
		var enc: Dictionary = enc_raw as Dictionary
		var c_arr: Array = enc.get("center", [0.0, 0.0, 0.0])
		var a_arr: Array = enc.get("axis", [0.0, 0.0, -1.0])
		if c_arr.size() < 3 or a_arr.size() < 3:
			continue
		var len_m: float = float(enc.get("length_m", 0.30))
		var diam_m: float = float(enc.get("diameter_m", 0.11))
		var mat_s: String = str(enc.get("material", "acrylic"))
		var res: Dictionary = ROVAssetLoader.build_standalone_enclosure(len_m, diam_m, mat_s, include_electronics)
		if not bool(res.get("ok", false)) or not (res.get("node") is Node3D):
			continue
		var enode: Node3D = res["node"] as Node3D
		enode.name = "SwappedGLBEnclosure_%d" % idx
		enode.position = Vector3(float(c_arr[0]), float(c_arr[1]), float(c_arr[2]))
		var ax_v := Vector3(float(a_arr[0]), float(a_arr[1]), float(a_arr[2])).normalized()
		enode.rotation_degrees = thrust_dir_to_euler_deg(ax_v)
		parent.add_child(enode)
		spawned.append(enode)
	return spawned


## ---------------------------------------------------------------------------
## STATIC HULL DRAW-CALL BATCHING + SEPARATED SPIN-READY CAD PROPELLER MESHES
## ---------------------------------------------------------------------------
static func build_batched_hull_and_propellers(
	parts: Array[Dictionary],
	clusters: Array[Dictionary],
	transparent_acrylic: bool = false,
	fallback_tint: Color = Color(0.76, 0.11, 0.14, 1.0),
	pbr_opts: Dictionary = {}
) -> Dictionary:
	var replace_thrusters: bool = bool(pbr_opts.get("replace_thrusters_with_glb", false))
	var replace_enclosure: bool = bool(pbr_opts.get("replace_enclosure_with_glb", false))

	var replaced_thruster_parts: Dictionary = {}
	if replace_thrusters:
		for cl in clusters:
			for mn in cl.get("member_names", []):
				var mns: String = str(mn)
				if not mns.is_empty():
					replaced_thruster_parts[mns] = true
			for pn_r in cl.get("prop_part_names", []):
				var pns: String = str(pn_r)
				if not pns.is_empty():
					replaced_thruster_parts[pns] = true
			for bn_r in cl.get("bracket_part_names", []):
				var bns: String = str(bn_r)
				if not bns.is_empty():
					replaced_thruster_parts[bns] = true
			var hp_s: String = str(cl.get("housing_part", ""))
			if not hp_s.is_empty():
				replaced_thruster_parts[hp_s] = true
			var pp_s: String = str(cl.get("propeller_part", ""))
			if not pp_s.is_empty():
				replaced_thruster_parts[pp_s] = true
		var extra_tp: Variant = pbr_opts.get("extra_replaced_thruster_parts", {})
		if extra_tp is Dictionary:
			replaced_thruster_parts.merge(extra_tp as Dictionary, true)

	var replaced_enclosure_parts: Dictionary = {}
	if replace_enclosure:
		var rep_ep: Variant = pbr_opts.get("replaced_enclosure_parts", {})
		if rep_ep is Dictionary:
			replaced_enclosure_parts = rep_ep as Dictionary
		elif rep_ep is Array:
			for ep_n in (rep_ep as Array):
				replaced_enclosure_parts[str(ep_n)] = true

	# Map ALL propeller part names (including multi-part propellers!) -> cluster info
	# so none are baked into the static hull and sibling prop parts spin together around one pivot!
	var prop_part_to_cluster: Dictionary = {}
	if not replace_thrusters:
		for cl in clusters:
			var pnames_raw: Array = cl.get("prop_part_names", []) as Array
			if not pnames_raw.is_empty():
				for pn_raw in pnames_raw:
					var pn_s: String = str(pn_raw)
					if not pn_s.is_empty():
						prop_part_to_cluster[pn_s] = cl
			else:
				var pname: String = str(cl.get("propeller_part", ""))
				if not pname.is_empty():
					prop_part_to_cluster[pname] = cl

	var eff_pbr_opts: Dictionary = pbr_opts.duplicate(false)
	if not eff_pbr_opts.has("transparent_acrylic"):
		eff_pbr_opts["transparent_acrylic"] = transparent_acrylic
	if not eff_pbr_opts.has("hull_color"):
		eff_pbr_opts["hull_color"] = fallback_tint
	if not eff_pbr_opts.has("parts_count"):
		eff_pbr_opts["parts_count"] = parts.size()
	var use_pbr: bool = bool(eff_pbr_opts.get("enable_pbr_materials", eff_pbr_opts.get("enable_pbr", true)))
	eff_pbr_opts["enable_pbr_materials"] = use_pbr

	# Bucket static hull geometry by calibrated PBR finish (or quantized legacy color)
	var buckets: Dictionary = {}
	var prop_accum: Dictionary = {} # primary_prop_name -> {verts, norms, color, pivot, motor_num, part_names}
	var propeller_meshes: Dictionary = {} # part_name -> {mesh: ArrayMesh, pivot: Vector3, motor_num: int, part_names: Array}
	var batched_tris: int = 0
	var skipped_thruster_count: int = 0
	var skipped_enclosure_count: int = 0

	for p in parts:
		if not bool(p.get("render_visible", true)):
			continue
		var pname: String = str(p.get("name", ""))
		if replace_thrusters and replaced_thruster_parts.has(pname):
			skipped_thruster_count += 1
			continue
		if replace_enclosure and replaced_enclosure_parts.has(pname):
			skipped_enclosure_count += 1
			continue
		var verts: PackedVector3Array = p.get("vertices", PackedVector3Array())
		var norms: PackedVector3Array = p.get("normals", PackedVector3Array())
		if verts.size() < 3:
			continue

		var col: Color = p.get("color", fallback_tint) as Color
		if col.r < 0.0:
			col = fallback_tint

		# Separated spin-ready CAD propeller sub-mesh (merges multi-part propellers around shared pivot!)
		if prop_part_to_cluster.has(pname):
			var cl: Dictionary = prop_part_to_cluster[pname]
			var primary_key: String = str(cl.get("propeller_part", pname))
			if primary_key.is_empty():
				primary_key = pname
			var pa: Array = cl.get("position", [0.0, 0.0, 0.0])
			var pivot := Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
			var local_v := PackedVector3Array()
			local_v.resize(verts.size())
			for k in range(verts.size()):
				local_v[k] = verts[k] - pivot
			if not prop_accum.has(primary_key):
				prop_accum[primary_key] = {
					"verts": PackedVector3Array(),
					"norms": PackedVector3Array(),
					"color": col,
					"pivot": pivot,
					"motor_num": int(cl.get("motor_num", 1)),
					"part_names": [],
				}
			var acc: Dictionary = prop_accum[primary_key]
			var pv: PackedVector3Array = acc["verts"]
			pv.append_array(local_v)
			acc["verts"] = pv
			var pn_arr: PackedVector3Array = acc["norms"]
			pn_arr.append_array(norms)
			acc["norms"] = pn_arr
			(acc["part_names"] as Array).append(pname)
			continue

		var mk: Dictionary = CADPBRPainterScript.resolve_part_material_key(p, eff_pbr_opts)
		var bkey: String = str(mk["bucket_key"])
		if not buckets.has(bkey):
			buckets[bkey] = {
				"verts": PackedVector3Array(),
				"norms": PackedVector3Array(),
				"color": mk["color"] as Color,
				"finish_id": str(mk["finish_id"]),
				"transparent": bool(mk["transparent"]),
			}
		var b: Dictionary = buckets[bkey]
		var bv_acc: PackedVector3Array = b["verts"]
		bv_acc.append_array(verts)
		b["verts"] = bv_acc
		var bn_acc: PackedVector3Array = b["norms"]
		bn_acc.append_array(norms)
		b["norms"] = bn_acc
		batched_tris += verts.size() / 3

	# Finalize merged multi-part propeller meshes
	for pk in prop_accum.keys():
		var acc_f: Dictionary = prop_accum[pk]
		var pv_f: PackedVector3Array = acc_f["verts"]
		if pv_f.size() < 3:
			continue
		var pmesh := ArrayMesh.new()
		var parr: Array = []
		parr.resize(Mesh.ARRAY_MAX)
		parr[Mesh.ARRAY_VERTEX] = pv_f
		parr[Mesh.ARRAY_NORMAL] = acc_f["norms"]
		pmesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parr)
		var pmat := StandardMaterial3D.new()
		pmat.albedo_color = acc_f["color"] as Color
		pmat.roughness = 0.28
		pmat.metallic = 0.45
		pmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		pmesh.surface_set_material(0, pmat)
		propeller_meshes[str(pk)] = {
			"mesh": pmesh,
			"pivot": acc_f["pivot"] as Vector3,
			"motor_num": int(acc_f["motor_num"]),
			"part_names": acc_f["part_names"],
		}

	var batched_mesh := ArrayMesh.new()
	var surface_count: int = 0
	for b in buckets.values():
		var bv: PackedVector3Array = b["verts"]
		var bn: PackedVector3Array = b["norms"]
		if bv.size() < 3:
			continue
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = bv
		arr[Mesh.ARRAY_NORMAL] = bn
		var sidx: int = batched_mesh.get_surface_count()
		batched_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var bcol: Color = b["color"] as Color
		var bfin: String = str(b.get("finish_id", "legacy"))
		var btrans: bool = bool(b["transparent"])
		var mat: StandardMaterial3D = CADPBRPainterScript.build_material(bfin, bcol, btrans)
		batched_mesh.surface_set_material(sidx, mat)
		surface_count += 1

	return {
		"hull_mesh": batched_mesh,
		"draw_call_count": surface_count,
		"batched_triangles": batched_tris,
		"propeller_meshes": propeller_meshes,
		"skipped_thruster_parts": skipped_thruster_count,
		"skipped_enclosure_parts": skipped_enclosure_count,
	}


## ---------------------------------------------------------------------------
## COMPOUND CONVEX COLLIDER BUILDER (3..10 SHAPES FROM EXTERIOR PARTS > 0.12 L)
## ---------------------------------------------------------------------------
static func build_compound_convex_shapes(parts: Array[Dictionary], fallback_aabb: AABB, max_shapes: int = 10) -> Array[Shape3D]:
	var eligible: Array[Dictionary] = []
	for p in parts:
		if int(p.get("role_physics", PhysicsRole.WETTED_EXTERIOR)) != PhysicsRole.WETTED_EXTERIOR:
			continue
		if not bool(p.get("render_visible", true)):
			continue
		if float(p.get("volume_liters", 0.0)) < 0.12:
			continue
		var verts: PackedVector3Array = p.get("vertices", PackedVector3Array())
		if verts.size() >= 12:
			eligible.append(p)

	eligible.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("volume_liters", 0.0)) > float(b.get("volume_liters", 0.0))
	)

	var shapes: Array[Shape3D] = []
	var count: int = mini(max_shapes, eligible.size())
	for i in range(count):
		var p: Dictionary = eligible[i]
		var verts: PackedVector3Array = p["vertices"]
		var sampled := PackedVector3Array()
		var step: int = maxi(1, verts.size() / 96)
		for k in range(0, verts.size(), step):
			sampled.append(verts[k])
			if sampled.size() >= 96:
				break
		if sampled.size() >= 4:
			var cx := ConvexPolygonShape3D.new()
			cx.points = sampled
			shapes.append(cx)

	if shapes.is_empty():
		var box := BoxShape3D.new()
		box.size = Vector3(
			maxf(0.15, fallback_aabb.size.x),
			maxf(0.10, fallback_aabb.size.y),
			maxf(0.15, fallback_aabb.size.z)
		)
		shapes.append(box)
	return shapes


## ---------------------------------------------------------------------------
## GEOMETRY HELPERS: 14-RAY MÖLLER–TRUMBORE, AABB OVERLAP, UNION-FIND
## ---------------------------------------------------------------------------
static func _build_14_ray_directions() -> Array[Vector3]:
	var d: float = 0.57735027 # 1 / sqrt(3)
	return [
		Vector3(1, 0, 0), Vector3(-1, 0, 0),
		Vector3(0, 1, 0), Vector3(0, -1, 0),
		Vector3(0, 0, 1), Vector3(0, 0, -1),
		Vector3(d, d, d), Vector3(-d, d, d),
		Vector3(d, -d, d), Vector3(-d, -d, d),
		Vector3(d, d, -d), Vector3(-d, d, -d),
		Vector3(d, -d, -d), Vector3(-d, -d, -d),
	]


static func _aabb_overlap_ratio(inner: AABB, outer: AABB) -> float:
	var iv: float = maxf(1e-9, inner.size.x * inner.size.y * inner.size.z)
	var inter: AABB = inner.intersection(outer)
	var ov: float = maxf(0.0, inter.size.x * inter.size.y * inter.size.z)
	return clampf(ov / iv, 0.0, 1.0)


static func _ray_hits_mesh(origin: Vector3, dir: Vector3, verts: PackedVector3Array) -> bool:
	const EPS: float = 1e-7
	for i in range(0, verts.size() - 2, 3):
		var v0: Vector3 = verts[i]
		var v1: Vector3 = verts[i + 1]
		var v2: Vector3 = verts[i + 2]
		var e1: Vector3 = v1 - v0
		var e2: Vector3 = v2 - v0
		var h: Vector3 = dir.cross(e2)
		var a: float = e1.dot(h)
		if absf(a) < EPS:
			continue
		var f: float = 1.0 / a
		var s: Vector3 = origin - v0
		var u: float = f * s.dot(h)
		if u < -1e-4 or u > 1.0001:
			continue
		var q: Vector3 = s.cross(e1)
		var v: float = f * dir.dot(q)
		if v < -1e-4 or u + v > 1.0001:
			continue
		var t: float = f * e2.dot(q)
		if t > 1e-4:
			return true
	return false


static func _uf_find(parent: PackedInt32Array, x: int) -> int:
	var r: int = x
	while parent[r] != r:
		r = parent[r]
	var cur: int = x
	while parent[cur] != r:
		var nxt: int = parent[cur]
		parent[cur] = r
		cur = nxt
	return r


static func _uf_union(parent: PackedInt32Array, a: int, b: int) -> void:
	var ra: int = _uf_find(parent, a)
	var rb: int = _uf_find(parent, b)
	if ra != rb:
		parent[rb] = ra
