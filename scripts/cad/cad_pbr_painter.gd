class_name CADPBRPainter
extends RefCounted

## Calibrated PBR Material Painter & Auto-Classifier for imported CAD assemblies (.step/.3mf/.stl/.obj/.glb).
## Maps CAD sub-parts (by material preset, enclosure/acrylic flags, and Turkish/English engineering names)
## to studio-calibrated PBRMaterials / StandardMaterial3D instances with CULL_DISABLED for CAD geometry.

const FINISH_PRESETS: Array[Dictionary] = [
	{"id": "auto", "label": "Otomatik PBR (Malzemeye Göre)"},
	{"id": "hull_paint", "label": "Kaporta Boyası (Seçili Renk)"},
	{"id": "alu_silver", "label": "Alüminyum 6061 (CNC Gümüş)"},
	{"id": "alu_black", "label": "Eloksal Siyah Alüminyum"},
	{"id": "alu_titanium", "label": "Eloksal Titanyum Gri"},
	{"id": "alu_red", "label": "Eloksal Kırmızı Alüminyum"},
	{"id": "alu_blue", "label": "Eloksal Kobalt Mavi"},
	{"id": "stainless", "label": "Paslanmaz Çelik 316"},
	{"id": "carbon", "label": "Karbon Fiber 2×2"},
	{"id": "foam_paint", "label": "Sentetik Köpük (Kaporta Rengi)"},
	{"id": "foam_yellow", "label": "Sarı Sentetik Köpük"},
	{"id": "acrylic_clear", "label": "Şeffaf Optik Akrilik (PMMA)"},
	{"id": "hdpe_dark", "label": "Mat Siyah HDPE / Delrin"},
	{"id": "brass", "label": "Deniz Pirinci C360"},
	{"id": "custom_paint", "label": "Özel Boya Rengi"},
]

const _CANONICAL_COLORS: Dictionary = {
	"alu_silver": Color(0.86, 0.89, 0.92, 1.0),
	"alu_black": Color(0.28, 0.30, 0.33, 1.0),
	"alu_titanium": Color(0.54, 0.57, 0.60, 1.0),
	"alu_red": Color(0.84, 0.17, 0.20, 1.0),
	"alu_blue": Color(0.20, 0.49, 0.88, 1.0),
	"stainless": Color(0.843, 0.860, 0.876, 1.0),
	"carbon": Color(0.19, 0.20, 0.22, 1.0),
	"foam_yellow": Color(0.95, 0.78, 0.14, 1.0),
	"acrylic_clear": Color(0.84, 0.92, 0.88, 0.24),
	"hdpe_dark": Color(0.16, 0.175, 0.195, 1.0),
	"brass": Color(0.896, 0.761, 0.410, 1.0),
}

static var _mat_cache: Dictionary = {}


static func clear_cache() -> void:
	_mat_cache.clear()


static func get_finish_preset(finish_id: String) -> Dictionary:
	for entry in FINISH_PRESETS:
		if str(entry["id"]) == finish_id:
			return entry
	return FINISH_PRESETS[0]


static func get_finish_index(finish_id: String) -> int:
	for i in range(FINISH_PRESETS.size()):
		if str(FINISH_PRESETS[i]["id"]) == finish_id:
			return i
	return 0


static func _has_any_kw(haystack: String, keywords: PackedStringArray) -> bool:
	for kw in keywords:
		if haystack.find(kw) >= 0:
			return true
	return false


static func _extract_name_context(raw_name: String) -> Dictionary:
	var decoded: String = CADOptimizer.decode_iso10303_escapes(raw_name)
	var clean_full: String = CADOptimizer.normalize_cad_name(decoded)
	var segs: PackedStringArray = clean_full.split("/", false)
	var u_leaf: String = segs[segs.size() - 1] if not segs.is_empty() else clean_full
	var u_near: String = ""
	for si in range(segs.size() - 2, -1, -1):
		var cand: String = segs[si]
		if not CADOptimizer.is_generic_body_name(cand):
			u_near = cand
			break
	var leaf_is_generic: bool = CADOptimizer.is_generic_body_name(u_leaf)
	var u_primary: String = u_near if (leaf_is_generic and not u_near.is_empty()) else u_leaf
	var u_ctx: String = (u_primary + " " + u_leaf) if (leaf_is_generic and not u_near.is_empty()) else u_leaf
	return {
		"decoded": decoded,
		"full": clean_full,
		"leaf": u_leaf,
		"near": u_near,
		"primary": u_primary,
		"ctx": u_ctx,
		"leaf_is_generic": leaf_is_generic,
	}


static func get_base_leaf_name(raw_name: String) -> String:
	## Extracts display/override leaf name matching CADOptimizationModal's collapsing convention:
	## promotes generic Fusion/STEP solid leaves (Gövde1/Body1/Solid1) to nearest parent,
	## strips instance suffix ":12" and copy tag " (1)".
	var clean: String = CADOptimizer.decode_iso10303_escapes(raw_name)
	var segs: PackedStringArray = clean.split("/", false)
	if segs.is_empty():
		return clean
	var lf: String = segs[segs.size() - 1].strip_edges()
	if CADOptimizer.is_generic_body_name(CADOptimizer.normalize_cad_name(lf)) and segs.size() >= 2:
		for si in range(segs.size() - 2, -1, -1):
			var cand: String = segs[si].strip_edges()
			if not CADOptimizer.is_generic_body_name(CADOptimizer.normalize_cad_name(cand)):
				lf = cand
				break
	var col_i: int = lf.rfind(":")
	if col_i > 0:
		var tail: String = lf.substr(col_i + 1).strip_edges()
		if tail.is_valid_int():
			lf = lf.substr(0, col_i).strip_edges()
	if lf.ends_with(")"):
		var lp: int = lf.rfind(" (")
		if lp > 0:
			var num_s: String = lf.substr(lp + 2, lf.length() - lp - 3).strip_edges()
			if num_s.is_valid_int():
				lf = lf.substr(0, lp).strip_edges()
	return lf


static func _coerce_color(raw: Variant, fallback: Color) -> Color:
	if raw is Color:
		var c: Color = raw as Color
		return c if c.r >= 0.0 else fallback
	if raw is Array and (raw as Array).size() >= 3:
		var a := raw as Array
		var alpha: float = float(a[3]) if a.size() >= 4 else 1.0
		return Color(float(a[0]), float(a[1]), float(a[2]), alpha)
	if raw is String:
		var s: String = (raw as String).strip_edges()
		if not s.is_empty() and Color.html_is_valid(s):
			return Color.html(s)
	return fallback


static func _is_explicit_lens_or_dome(u_ctx: String) -> bool:
	return _has_any_kw(u_ctx, PackedStringArray([
		"DOME", "KUBBE", "LENS", "OPTIK", "OPTICAL", "GLASS", "CAM_KUBBE", "PLEXI", "PMMA",
	]))


static func resolve_auto_finish_id(part: Dictionary, transparent_acrylic: bool = false) -> String:
	## Maps a CAD part's material preset, acrylic/enclosure flags, and Turkish/English name keywords
	## to a crisp, realistic PBR finish ID.
	var raw_name: String = str(part.get("name", ""))
	var nc: Dictionary = _extract_name_context(raw_name)
	var u_ctx: String = str(nc["ctx"])
	var u_full: String = str(nc["full"])
	var preset_idx: int = int(part.get("material_preset_idx", 2))
	var is_acrylic: bool = bool(part.get("is_acrylic", false))
	var is_hollow: bool = bool(part.get("is_hollow_enclosure", false))
	var part_col: Color = _coerce_color(part.get("color"), Color(-1.0, -1.0, -1.0, 1.0))
	var has_col: bool = part_col.r >= 0.0

	# 1) Carbon Fiber (explicit weave)
	if _has_any_kw(u_ctx, PackedStringArray(["KARBON", "CARBON", "CFRP", "CF_PLATE"])):
		return "carbon"

	# 2) Marine Brass / Copper / Bronze
	if _has_any_kw(u_ctx, PackedStringArray(["PIRINC", "BRASS", "BRONZ", "BRONZE", "C360", "BAKIR", "COPPER"])):
		return "brass"

	# 3) Stainless Steel 316 / Chrome / Fasteners / Bearings
	if _has_any_kw(u_ctx, PackedStringArray([
		"KROM", "PASLANMAZ", "INOX", "STAINLESS", "SS316", "SS304", "316L", "CELIK", "STEEL",
		"VIDA", "CIVATA", "SOMUN", "PUL", "RONDELA", "BOLT", "SCREW", "NUT", "WASHER",
		"RULMAN", "BEARING", "DIN912", "DIN934", "DIN125", "ISO4762", "ISO4032", "SETUSKUR",
		"PERCIN", "RIVET", "SHAFT", "MIL",
	])) or CADOptimizer._has_metric_thread_token(u_ctx) or preset_idx == 7:
		return "stainless"

	# 4) Optical Acrylic / Glass / Pressure Enclosure Tubes
	if is_acrylic or _has_any_kw(u_ctx, PackedStringArray(["AKRILIK", "AKRIL", "ACRYL", "PMMA", "PLEXI", "DOME", "KUBBE", "GLASS"])):
		if not _has_any_kw(u_ctx, PackedStringArray(["ALUM", "ALUMINYUM", "6061", "7075", "TITAN"])):
			return "acrylic_clear"

	if is_hollow or preset_idx == 1 or _has_any_kw(u_ctx, PackedStringArray(["HAZNE", "TUP", "TUBE", "ENCLOSURE", "HOUSING_TUBE", "CANISTER"])):
		if _has_any_kw(u_ctx, PackedStringArray(["ALUM", "ALUMINYUM", "6061", "7075", "TITAN", "METAL"])):
			return "alu_titanium"
		if transparent_acrylic or is_acrylic or preset_idx == 1:
			return "acrylic_clear"
		return "alu_titanium"

	# 5) Syntactic Buoyancy Foam
	if preset_idx == 0 or _has_any_kw(u_ctx, PackedStringArray(["KOPUK", "FOAM", "BUOY", "YUZDUR", "SYNTACTIC", "SENTETIK"])):
		if _has_any_kw(u_ctx, PackedStringArray(["SARI", "YELLOW"])):
			return "foam_yellow"
		if has_col and part_col.s > 0.35 and not (part_col.r > 0.72 and part_col.g > 0.58 and part_col.b < 0.35):
			return "foam_paint"
		return "foam_yellow"

	# 6) Sigma Profiles & CNC Aluminum 6061/7075
	if _has_any_kw(u_ctx, PackedStringArray(["SIGMA", "PROFIL", "EXTRUSION", "2020", "3030", "4040"])):
		return "alu_silver"

	if preset_idx == 6 or _has_any_kw(u_ctx, PackedStringArray([
		"ALUMINYUM", "ALUM", "ALU", "6061", "7075", "FLANS", "FLANGE",
		"SABITLEME", "SABITLEYICI", "BRACKET", "BRAKET", "APARAT", "KELEPCE", "CLAMP",
	])):
		if _has_any_kw(u_ctx, PackedStringArray(["SIYAH", "BLACK", "ELOKSAL_SIYAH"])):
			return "alu_black"
		if _has_any_kw(u_ctx, PackedStringArray(["KIRMIZI", "RED", "CRIMSON"])):
			return "alu_red"
		if _has_any_kw(u_ctx, PackedStringArray(["MAVI", "BLUE", "COBALT"])):
			return "alu_blue"
		if _has_any_kw(u_ctx, PackedStringArray(["TITAN", "GUNMETAL", "GRI", "GREY", "GRAY", "FLANS", "FLANGE", "KAPAK", "CAP"])):
			return "alu_titanium"
		if has_col:
			var lum: float = part_col.get_luminance()
			if part_col.r > 0.52 and part_col.g < 0.28 and part_col.b < 0.28:
				return "alu_red"
			if part_col.b > 0.52 and part_col.r < 0.28 and part_col.g < 0.48:
				return "alu_blue"
			if lum < 0.20:
				return "alu_black"
			if lum < 0.58 and part_col.s < 0.22:
				return "alu_titanium"
		return "alu_silver"

	# 7) Lead / Ballast Weights
	if preset_idx == 8 or _has_any_kw(u_ctx, PackedStringArray(["KURSUN", "LEAD", "BALAST", "BALLAST"])):
		return "alu_titanium"

	# 8) Thrusters & Propellers (MITRAS / UTRAS / T200 / T500 / M100 / M200)
	var u_motor_check: String = u_ctx + " " + u_full
	if preset_idx == 4 or _has_any_kw(u_ctx, PackedStringArray([
		"MITRAS", "UTRAS", "T200", "T500", "M100", "M200", "MOTOR", "THRUST", "ITICI",
		"NOZZLE", "NOZUL", "SHROUD", "DIS_GOVDE", "PERVANE", "PROP", "BLADE",
	])):
		if _has_any_kw(u_ctx, PackedStringArray(["PERVANE", "PROP", "BLADE", "KANAT"])):
			if u_motor_check.find("UTRAS") >= 0 or u_motor_check.find("T500") >= 0:
				return "alu_red"
			return "alu_blue"
		if _has_any_kw(u_ctx, PackedStringArray(["NOZZLE", "NOZUL", "SHROUD", "DIS_GOVDE", "MITRAS", "UTRAS"])):
			return "hdpe_dark"
		return "alu_black"

	# 9) Battery Packs & Camera/Sensor Housings
	if preset_idx == 5 or _has_any_kw(u_ctx, PackedStringArray(["BATARYA", "LIPO", "BATT", "PIL"])):
		return "alu_black"
	if preset_idx == 3 or _has_any_kw(u_ctx, PackedStringArray(["KAMERA", "CAMERA", "CAM", "LENS", "SONAR", "DVL"])):
		if _has_any_kw(u_ctx, PackedStringArray(["LENS", "OPTIK"])):
			return "acrylic_clear"
		return "alu_black"

	# 10) Explicit HDPE / Delrin / Skid / Rubber
	if _has_any_kw(u_ctx, PackedStringArray(["HDPE", "DELRIN", "POM", "PLASTIK", "PLASTIC", "KIZAK", "SKID", "RUBBER", "KAUÇUK", "KAUCUK", "CONTA", "KABLO"])):
		return "hdpe_dark"

	# 11) General painted / colored polymer or composite CAD parts
	if has_col and part_col.s > 0.30 and part_col.get_luminance() > 0.14:
		return "custom_paint"

	return "hdpe_dark"


static func is_paintable_chassis_part(part: Dictionary) -> bool:
	## Returns true for structural frame, shell, hull, fairing, body, plate, foam, and generic
	## SOLID/COMPOUND chassis parts; returns false for acrylic tubes, steel fasteners, thrusters,
	## cameras/lenses, electronics, and ballast weights so hull painting preserves functional hardware.
	var raw_name: String = str(part.get("name", ""))
	var nc: Dictionary = _extract_name_context(raw_name)
	var u_ctx: String = str(nc["ctx"])
	var u_leaf: String = str(nc["leaf"])
	var preset_idx: int = int(part.get("material_preset_idx", 2))
	var vis_class: int = int(part.get("vis_class", CADOptimizer.PartVisClass.KEEP_VISIBLE))
	var sub_role: int = int(part.get("sub_role", CADOptimizer.ThrusterSubRole.SUBROLE_NONE))

	# 1) Never paint acrylic tubes, glass domes, or hollow pressure enclosures
	if bool(part.get("is_acrylic", false)) or bool(part.get("is_hollow_enclosure", false)) or preset_idx == 1:
		return false
	if _has_any_kw(u_ctx, PackedStringArray([
		"AKRILIK", "AKRIL", "ACRYL", "PMMA", "PLEXI", "HAZNE", "TUP", "TUBE",
		"ENCLOSURE", "HOUSING_TUBE", "CANISTER", "DOME", "KUBBE", "GLASS", "LENS", "OPTIK",
	])):
		return false

	# 2) Never paint fasteners, bearings, stainless/chrome/brass accents
	if vis_class == CADOptimizer.PartVisClass.HIDE_FASTENER or sub_role == CADOptimizer.ThrusterSubRole.SUBROLE_FASTENER:
		return false
	if preset_idx == 7:
		return false
	if _has_any_kw(u_ctx, PackedStringArray([
		"VIDA", "CIVATA", "SOMUN", "PUL", "RONDELA", "BOLT", "SCREW", "NUT", "WASHER",
		"RULMAN", "BEARING", "ORING", "O_RING", "CONTA", "KROM", "PASLANMAZ", "INOX",
		"STAINLESS", "SS316", "SS304", "CELIK", "STEEL", "PIRINC", "BRASS", "BAKIR", "COPPER",
		"DIN912", "DIN934", "DIN125", "ISO4762", "ISO4032", "SETUSKUR", "SEGMAN", "PERCIN", "RIVET",
	])) or CADOptimizer._has_metric_thread_token(u_ctx):
		return false

	# 3) Never paint thrusters, propellers, or motor internals
	if preset_idx == 4 or vis_class == CADOptimizer.PartVisClass.HIDE_MOTOR_INTERNAL:
		return false
	if sub_role in [
		CADOptimizer.ThrusterSubRole.SUBROLE_HOUSING,
		CADOptimizer.ThrusterSubRole.SUBROLE_PROPELLER,
		CADOptimizer.ThrusterSubRole.SUBROLE_CORE,
	]:
		return false
	if _has_any_kw(u_ctx, PackedStringArray([
		"MITRAS", "UTRAS", "T200", "T500", "M100", "M200", "MOTOR", "THRUST", "ITICI",
		"PERVANE", "PROP", "BLADE", "NOZZLE", "NOZUL", "SHROUD", "DIS_GOVDE", "ROTOR", "STATOR",
	])):
		return false

	# 4) Never paint cameras, sensors, lights, batteries, or enclosed electronics
	if preset_idx in [3, 5] or vis_class == CADOptimizer.PartVisClass.HIDE_ENCLOSED_INTERNAL:
		return false
	if _has_any_kw(u_ctx, PackedStringArray([
		"KAMERA", "CAMERA", "FPV", "SONAR", "DVL", "LUMEN", "LED", "FENER", "LIGHT",
		"PIXHAWK", "NAVIGATOR", "PCB", "ESC", "BATARYA", "LIPO", "BATT", "PIL",
		"KABLO", "WIRE", "HARNESS", "KONNEKTOR", "CONNECTOR", "PENETRATOR",
	])):
		return false

	# 5) Never paint ballast weights
	if preset_idx == 8 or _has_any_kw(u_ctx, PackedStringArray(["KURSUN", "LEAD", "BALAST", "BALLAST", "AGIRLIK", "WEIGHT"])):
		return false

	# 6) Explicitly paintable structural frame / hull / fairing / body / plate / foam / generic CAD solids
	if preset_idx == 0:
		return true
	if _has_any_kw(u_ctx, PackedStringArray([
		"GOVDE", "HULL", "SASI", "FRAME", "CHASSIS", "KAPORTA", "FAIRING", "SHELL", "KABUK",
		"BODY", "PLAKA", "PLATE", "LEVHA", "PANEL", "KAPAK", "COVER", "KIZAK", "SKID",
		"KOPUK", "FOAM", "BUOY", "YUZDUR", "PONTOON", "BURUN", "NOSE", "KARBON", "CARBON",
		"HDPE", "DELRIN", "SIGMA", "PROFIL", "DESTEK", "SUPPORT", "BRACKET", "BRAKET",
		"SABITLEME", "YAN", "UST", "ALT", "SOLID", "COMPOUND", "PART", "PARCA", "BILESEN",
	])):
		return true
	if CADOptimizer.is_generic_body_name(u_leaf) or bool(nc["leaf_is_generic"]):
		return true

	# Safe default for remaining exterior structural/HDPE/aluminum body parts
	return preset_idx in [0, 2, 6]


static func _lookup_part_override(raw_name: String, overrides: Dictionary) -> Variant:
	if overrides.is_empty():
		return null
	if overrides.has(raw_name):
		return overrides[raw_name]
	var decoded: String = CADOptimizer.decode_iso10303_escapes(raw_name)
	if overrides.has(decoded):
		return overrides[decoded]
	var base_leaf: String = get_base_leaf_name(raw_name)
	if not base_leaf.is_empty() and overrides.has(base_leaf):
		return overrides[base_leaf]
	var norm_full: String = CADOptimizer.normalize_cad_name(decoded)
	if overrides.has(norm_full):
		return overrides[norm_full]
	var norm_leaf: String = CADOptimizer.normalize_cad_name(base_leaf)
	if not norm_leaf.is_empty() and overrides.has(norm_leaf):
		return overrides[norm_leaf]
	return null


static func _resolve_finish_color(finish_id: String, part_col: Color, hull_color: Color) -> Color:
	if finish_id == "hull_paint" or finish_id == "foam_paint":
		return hull_color
	if finish_id == "custom_paint" or finish_id == "legacy":
		return part_col
	if _CANONICAL_COLORS.has(finish_id):
		return _CANONICAL_COLORS[finish_id] as Color
	return part_col


static func resolve_part_material_key(part: Dictionary, pbr_opts: Dictionary) -> Dictionary:
	## Resolves the bucket key, finish ID, final tint color, and transparency flag for a CAD part.
	## Honors:
	##   - part_pbr_overrides (full decoded part name AND normalized base leaf name)
	##   - paint_hull_override (paints paintable chassis parts, or ALL parts when parts_count == 1)
	##   - enable_pbr / enable_pbr_materials (auto realistic PBR vs legacy quantized CAD color)
	##   - transparent_acrylic / transparent_acrylic_tube
	var raw_name: String = str(part.get("name", ""))
	var hull_color: Color = _coerce_color(
		pbr_opts.get("hull_color", pbr_opts.get("fallback_tint", Color(0.76, 0.11, 0.14, 1.0))),
		Color(0.76, 0.11, 0.14, 1.0)
	)
	var part_col: Color = _coerce_color(part.get("color", hull_color), hull_color)
	var enable_pbr: bool = bool(pbr_opts.get("enable_pbr", pbr_opts.get("enable_pbr_materials", true)))
	var paint_hull: bool = bool(pbr_opts.get("paint_hull_override", false))
	var hull_finish_opt: String = str(pbr_opts.get("hull_pbr_finish", "auto")).strip_edges()
	var transparent_acrylic: bool = bool(pbr_opts.get("transparent_acrylic", pbr_opts.get("transparent_acrylic_tube", false)))
	var parts_count: int = int(pbr_opts.get("parts_count", 2))
	var overrides_raw: Variant = pbr_opts.get("part_pbr_overrides", {})
	var overrides: Dictionary = overrides_raw as Dictionary if overrides_raw is Dictionary else {}

	var finish_id: String = "auto"
	var out_color: Color = part_col
	var is_trans: bool = false
	var has_explicit_override: bool = false

	# 1) Per-part PBR override (checked by full decoded part name AND normalized base leaf name)
	var ov: Variant = _lookup_part_override(raw_name, overrides)
	if ov is String:
		var ov_s: String = (ov as String).strip_edges()
		if not ov_s.is_empty() and ov_s != "auto":
			finish_id = ov_s
			out_color = _resolve_finish_color(finish_id, part_col, hull_color)
			is_trans = (finish_id == "acrylic_clear")
			has_explicit_override = true
	elif ov is Dictionary:
		var ov_d := ov as Dictionary
		var ov_f: String = str(ov_d.get("finish_id", ov_d.get("finish", ""))).strip_edges()
		if not ov_f.is_empty() and ov_f != "auto":
			finish_id = ov_f
			if ov_d.has("color"):
				out_color = _coerce_color(ov_d["color"], hull_color)
			else:
				out_color = _resolve_finish_color(finish_id, part_col, hull_color)
			if ov_d.has("transparent"):
				is_trans = bool(ov_d["transparent"])
			else:
				is_trans = (finish_id == "acrylic_clear")
			has_explicit_override = true

	# 2) Hull paint override OR Automatic PBR OR Legacy quantized mode
	if not has_explicit_override:
		var apply_hull_paint: bool = paint_hull and (parts_count == 1 or is_paintable_chassis_part(part))
		if not enable_pbr:
			finish_id = "legacy"
			out_color = hull_color if apply_hull_paint else part_col
			is_trans = transparent_acrylic and bool(part.get("is_acrylic", false))
		elif apply_hull_paint:
			if hull_finish_opt.is_empty() or hull_finish_opt == "auto":
				finish_id = "hull_paint"
			else:
				finish_id = hull_finish_opt
			out_color = hull_color if finish_id in ["hull_paint", "foam_paint", "custom_paint"] else _resolve_finish_color(finish_id, hull_color, hull_color)
			is_trans = (finish_id == "acrylic_clear")
		else:
			finish_id = resolve_auto_finish_id(part, transparent_acrylic)
			out_color = _resolve_finish_color(finish_id, part_col, hull_color)
			if finish_id == "acrylic_clear":
				var nc: Dictionary = _extract_name_context(raw_name)
				is_trans = transparent_acrylic or _is_explicit_lens_or_dome(str(nc["ctx"]))
			else:
				is_trans = false

	# Quantize color for draw-call batching (coarse 6-level quantization for legacy, 12-level for PBR)
	var q_steps: float = 5.0 if finish_id == "legacy" else 12.0
	var qr: int = int(round(clampf(out_color.r, 0.0, 1.0) * q_steps))
	var qg: int = int(round(clampf(out_color.g, 0.0, 1.0) * q_steps))
	var qb: int = int(round(clampf(out_color.b, 0.0, 1.0) * q_steps))
	var bucket_key: String = "%s_%d_%d_%d_%d" % [finish_id, qr, qg, qb, 1 if is_trans else 0]

	return {
		"bucket_key": bucket_key,
		"finish_id": finish_id,
		"color": out_color,
		"transparent": is_trans,
	}


static func _make_cad_std(col: Color, met: float, rgh: float, coat: float = 0.0, coat_rgh: float = 0.14) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = met
	m.roughness = rgh
	if coat > 0.01:
		m.clearcoat_enabled = true
		m.clearcoat = coat
		m.clearcoat_roughness = coat_rgh
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


static func build_material(finish_id: String, tint: Color = Color(0.76, 0.11, 0.14, 1.0), is_transparent: bool = false) -> StandardMaterial3D:
	## Builds (and caches) a CAD-safe StandardMaterial3D with CULL_DISABLED for the given PBR finish.
	var fid: String = finish_id.strip_edges()
	if fid.is_empty() or fid == "auto":
		fid = "hdpe_dark"
	var eff_tint: Color = tint if tint.r >= 0.0 else Color(0.76, 0.11, 0.14, 1.0)
	var key: String = "%s_%s_%d" % [fid, eff_tint.to_html(false), 1 if is_transparent else 0]
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D

	var mat: StandardMaterial3D = null
	match fid:
		"hull_paint":
			mat = PBRMaterials.get_syntactic_foam(eff_tint, 3.8).duplicate() as StandardMaterial3D
			mat.metallic = 0.22
			mat.roughness = 0.28
			mat.clearcoat_enabled = true
			mat.clearcoat = 0.62
			mat.clearcoat_roughness = 0.15
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		"alu_silver":
			mat = PBRMaterials.get_brushed_metal(Color(0.86, 0.89, 0.92), 0.94, 0.23, 5.5).duplicate() as StandardMaterial3D
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		"alu_black":
			mat = PBRMaterials.get_brushed_metal(Color(0.28, 0.30, 0.33), 0.88, 0.28, 5.0).duplicate() as StandardMaterial3D
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		"alu_titanium":
			mat = PBRMaterials.get_brushed_metal(Color(0.54, 0.57, 0.60), 0.90, 0.26, 5.0).duplicate() as StandardMaterial3D
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		"alu_red":
			mat = PBRMaterials.get_brushed_metal(Color(0.84, 0.17, 0.20), 0.88, 0.22, 5.0).duplicate() as StandardMaterial3D
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		"alu_blue":
			mat = PBRMaterials.get_brushed_metal(Color(0.20, 0.49, 0.88), 0.88, 0.22, 5.0).duplicate() as StandardMaterial3D
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		"stainless":
			mat = _make_cad_std(Color(0.843, 0.860, 0.876), 0.96, 0.18, 0.20, 0.12)
		"carbon":
			mat = PBRMaterials.get_carbon_fiber(Color(0.19, 0.20, 0.22), 6.0).duplicate() as StandardMaterial3D
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		"foam_paint":
			mat = PBRMaterials.get_syntactic_foam(eff_tint, 4.0).duplicate() as StandardMaterial3D
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		"foam_yellow":
			mat = PBRMaterials.get_syntactic_foam(Color(0.95, 0.78, 0.14), 4.0).duplicate() as StandardMaterial3D
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		"acrylic_clear":
			if is_transparent:
				mat = PBRMaterials.get_acrylic_glass().duplicate() as StandardMaterial3D
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			else:
				mat = _make_cad_std(Color(0.18, 0.24, 0.26), 0.16, 0.06, 1.0, 0.04)
				mat.rim_enabled = true
				mat.rim = 0.45
				mat.rim_tint = 0.35
		"hdpe_dark":
			mat = _make_cad_std(Color(0.16, 0.175, 0.195), 0.04, 0.46, 0.14, 0.36)
		"brass":
			mat = _make_cad_std(Color(0.896, 0.761, 0.410), 0.94, 0.22, 0.16, 0.14)
		"custom_paint":
			mat = PBRMaterials.get_syntactic_foam(eff_tint, 3.4).duplicate() as StandardMaterial3D
			mat.metallic = 0.16
			mat.roughness = 0.30
			mat.clearcoat_enabled = true
			mat.clearcoat = 0.48
			mat.clearcoat_roughness = 0.20
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_:
			# Legacy CAD color rendering (or unknown finish fallback)
			if is_transparent:
				mat = StandardMaterial3D.new()
				mat.albedo_color = Color(eff_tint.r, eff_tint.g, eff_tint.b, 0.28)
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.roughness = 0.08
				mat.metallic = 0.05
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			else:
				mat = PBRMaterials.get_syntactic_foam(eff_tint, 3.0).duplicate() as StandardMaterial3D
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_mat_cache[key] = mat
	return mat
