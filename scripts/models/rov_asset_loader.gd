class_name ROVAssetLoader
extends RefCounted

## Native Godot 4.3 PackedScene loader for the 5 Blender-authored built-in ROV hulls,
## 15 modular accessories, 33 detachable CNC adapters, and 62-slot rov_mount_manifest.json.
##
## Architecture (Phase 1 — Physics-Safe Visual Integration):
##   - Never uses CADImporter or config.cad_file_path, preserving 100% of existing
##     hydrostatics, inertia, thruster mixer, and collision logic.
##   - Remaps all 46 Cycles-exported materials (40 of which export flat white in glTF)
##     to calibrated sRGB PBRMaterials / StandardMaterial3D instances via per-surface
##     set_surface_override_material() so multi-surface meshes (e.g. MANTIS-4 Shell_UpperGreen)
##     stay accurate.
##   - Always matches Blender-suffixed child names with prefix helpers ('.' -> '_' in Godot 4).
##   - Assigns unique .duplicate() material_override to each headlamp *_Emitter mesh so
##     ROVVehicle._update_headlamp_outputs() dimming and damage flicker work independently.

const VARIANT_TO_STEM: Dictionary = {
	"piko4": "piko4", "marti6": "marti6", "akin6": "akin6", "atlas8": "atlas8",
	"bluerov2_std": "kobra6_mitras_std",
	"bluerov2_heavy": "anakonda8_mitras",
	"goliath_catamaran": "golyat8_utras",
	"torpedo_hybrid": "enginx_mitras",
	"micro_observer": "mantis4_m100",
}

const ROOT_NODE_NAMES: Dictionary = {
	"bluerov2_std": "KOBRA6_Root",
	"bluerov2_heavy": "ANAKONDA8_Root",
	"goliath_catamaran": "GOLYAT8_Root",
	"torpedo_hybrid": "ENGINX_Root",
	"micro_observer": "MANTIS4_Root",
}

const MOUNT_ORDER: Dictionary = {
	"akin6": ["Mount_M1_Utras", "Mount_M2_Utras", "Mount_M3_Utras", "Mount_M4_Utras", "Mount_M5_FwdLat", "Mount_M6_FwdVert"],
	"bluerov2_std": ["Mount_M1_FR", "Mount_M2_FL", "Mount_M3_RR", "Mount_M4_RL", "Mount_M5_VR", "Mount_M6_VL"],
	"bluerov2_heavy": ["Mount_M1_FR", "Mount_M2_FL", "Mount_M3_RR", "Mount_M4_RL", "Mount_M5_VFR", "Mount_M6_VFL", "Mount_M7_VAR", "Mount_M8_VAL"],
	"goliath_catamaran": ["Mount_M1_FR", "Mount_M2_FL", "Mount_M3_RR", "Mount_M4_RL", "Mount_M5_VFR", "Mount_M6_VFL", "Mount_M7_VAR", "Mount_M8_VAL"],
	"torpedo_hybrid": ["Mount_M1_SR", "Mount_M2_SL", "Mount_M3_FwdLat", "Mount_M4_AftLat", "Mount_M5_FwdVert", "Mount_M6_AftVert"],
	"micro_observer": ["Mount_M1_SR", "Mount_M2_SL", "Mount_M3_VR", "Mount_M4_VL"],
}

const BUILTIN_LED_NAMES: Dictionary = {
	"bluerov2_std": [["Lumen_LED_L", "Lumen_LED_L_Emitter"], ["Lumen_LED_R", "Lumen_LED_R_Emitter"]],
	"bluerov2_heavy": [["Lumen_LED_L", "Lumen_LED_L_Emitter"], ["Lumen_LED_R", "Lumen_LED_R_Emitter"]],
	"goliath_catamaran": [["Flood_LED_L", "Flood_LED_L_Emitter"], ["Flood_LED_R", "Flood_LED_R_Emitter"]],
	"torpedo_hybrid": [["Lumen_LED_Port", "Lumen_LED_Port_Emitter"], ["Lumen_LED_Stbd", "Lumen_LED_Stbd_Emitter"]],
	"micro_observer": [["MicroLED_L", "MicroLED_L_Emitter"], ["MicroLED_R", "MicroLED_R_Emitter"]],
}

const TETHER_NODE_NAMES: Dictionary = {
	"bluerov2_std": "TetherAnchor",
	"bluerov2_heavy": "TetherAnchor",
	"goliath_catamaran": "TetherBoot",
	"torpedo_hybrid": "Stern_TethBoot",
	"micro_observer": "Teth_Boot",
}

const TETHER_FALLBACKS: Dictionary = {
	"bluerov2_std": Vector3(0.0, 0.078, 0.222),
	"bluerov2_heavy": Vector3(0.0, 0.076, 0.236),
	"goliath_catamaran": Vector3(0.0, 0.104, 0.360),
	"torpedo_hybrid": Vector3(0.0, 0.000, 0.446),
	"micro_observer": Vector3(0.0, 0.000, 0.136),
}

const FPV_PIVOT_Z: Dictionary = {
	"bluerov2_std": -0.218,
	"bluerov2_heavy": -0.232,
	"goliath_catamaran": -0.355,
	"torpedo_hybrid": -0.442,
	"micro_observer": -0.146,
}

const GLB_AABBS: Dictionary = {
	"bluerov2_std": AABB(Vector3(-0.1966, -0.1378, -0.2569), Vector3(0.3932, 0.3033, 0.5029)),
	"bluerov2_heavy": AABB(Vector3(-0.2246, -0.1399, -0.2707), Vector3(0.4492, 0.3071, 0.5327)),
	"goliath_catamaran": AABB(Vector3(-0.3233, -0.1804, -0.4192), Vector3(0.6466, 0.4502, 0.8252)),
	"torpedo_hybrid": AABB(Vector3(-0.1975, -0.1300, -0.4280), Vector3(0.3950, 0.2682, 0.9040)),
	"micro_observer": AABB(Vector3(-0.1903, -0.1060, -0.1340), Vector3(0.3807, 0.2215, 0.2980)),
}

const TOOL_GLBS: Array[String] = [
	"acc_newton_gripper.glb",      # 0: GRIPPER
	"acc_lift_bag_dispenser.glb",  # 1: LIFT_BAG
	"acc_rope_cutter.glb",         # 2: ROPE_CUTTER
	"acc_cleaning_brush.glb",      # 3: CLEANING_BRUSH
	"acc_thermal_probe.glb",       # 4: THERMAL_PROBE
]

const SHROUD_HINTS: PackedStringArray = ["dıs_govde", "dis_govde", "govde_05_05", "govde_04_03", "M100_Shroud"]

const Bracket := preload("res://scripts/models/equipment_bracket.gd")
const AUX_PRESET_TO_SLOT: Dictionary = {
	"downward": "Slot_AuxCam_Down",
	"rear_tether": "Slot_AuxCam_Rear",
	"gripper_close": "Slot_AuxCam_Fwd",
}

const DEFAULT_FOAM_IDS: Dictionary = {
	"bluerov2_std": ["foam_fl", "foam_fr", "foam_ml", "foam_mr", "foam_al", "foam_ar"],
	"bluerov2_heavy": ["foam_fl", "foam_fr", "foam_ml", "foam_mr", "foam_al", "foam_ar", "foam_wl", "foam_wr"],
	"goliath_catamaran": ["foam_fl", "foam_fr", "foam_ml", "foam_mr", "foam_al", "foam_ar"],
	"torpedo_hybrid": ["foam_t0", "foam_t1", "foam_t2", "foam_t3"],
	"micro_observer": ["foam_fl", "foam_fr", "foam_al", "foam_ar"],
}

const DECORATIVE_BALLAST_PREFIXES: PackedStringArray = [
	"Ballast_FL", "Ballast_FR", "Ballast_AL", "Ballast_AR",
	"Bolt_Ballast", "KeelBallast_L", "KeelBallast_R", "KeelW_L", "KeelW_R",
]

static var _scene_cache: Dictionary = {}
static var _mat_cache: Dictionary = {}
static var _manifest: Dictionary = {}
static var _last_unmapped_materials: PackedStringArray = PackedStringArray()


static func has_builtin_glb(variant_id: String) -> bool:
	if not VARIANT_TO_STEM.has(variant_id):
		return false
	var path: String = "res://assets/models/rovs/%s.glb" % str(VARIANT_TO_STEM[variant_id])
	return ResourceLoader.exists(path)


static func get_stem(variant_id: String) -> String:
	return str(VARIANT_TO_STEM.get(variant_id, ""))


static func _hull_stem(cfg: ROVConfig) -> String:
	if cfg.variant_id == "akin6" and not cfg.akin_quad:
		return "akin6_legacy"
	return get_stem(cfg.variant_id)


static func variant_has_slot(variant_id: String, slot_name: String) -> bool:
	var stem: String = get_stem(ROVConfig.platform_for(variant_id))
	if stem.is_empty():
		return false
	var man: Dictionary = get_manifest()
	if not man.has(stem):
		return false
	var slots: Dictionary = (man[stem] as Dictionary).get("slots", {}) as Dictionary
	return slots.has(slot_name)


static func get_variant_slots(variant_id: String) -> Dictionary:
	var stem: String = get_stem(ROVConfig.platform_for(variant_id))
	if stem.is_empty():
		return {}
	var man: Dictionary = get_manifest()
	if not man.has(stem):
		return {}
	return (man[stem] as Dictionary).get("slots", {}) as Dictionary


static func get_last_unmapped_materials() -> PackedStringArray:
	return _last_unmapped_materials


static func _load_scene(path: String) -> Node3D:
	if not _scene_cache.has(path):
		if not ResourceLoader.exists(path):
			return null
		_scene_cache[path] = load(path)
	var ps: PackedScene = _scene_cache[path] as PackedScene
	return ps.instantiate() as Node3D if ps != null else null


static func get_manifest() -> Dictionary:
	if _manifest.is_empty():
		var f := FileAccess.open("res://data/rov_mount_manifest.json", FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_manifest = parsed as Dictionary
	return _manifest


static func find_exact(root: Node, target_name: String) -> Node3D:
	if root == null or target_name.is_empty():
		return null
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if String(n.name) == target_name and n is Node3D:
			return n as Node3D
		for c in n.get_children():
			stack.append(c)
	return null


static func find_prefix(root: Node, prefix: String) -> Node3D:
	## Godot glTF importer converts '.' -> '_' (e.g. RailClamp.001 -> RailClamp_001).
	if root == null or prefix.is_empty():
		return null
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var nm: String = String(n.name)
		if (nm == prefix or nm.begins_with(prefix + "_") or nm.begins_with(prefix + ".")) and n is Node3D:
			return n as Node3D
		for c in n.get_children():
			stack.append(c)
	return null


static func find_all_prefixes(root: Node, prefix: String) -> Array[Node3D]:
	var out: Array[Node3D] = []
	if root == null or prefix.is_empty():
		return out
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var nm: String = String(n.name)
		if (nm == prefix or nm.begins_with(prefix + "_") or nm.begins_with(prefix + ".")) and n is Node3D:
			out.append(n as Node3D)
		for c in n.get_children():
			stack.append(c)
	return out


static func find_contains(root: Node, needle: String) -> Node3D:
	if root == null or needle.is_empty():
		return null
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if String(n.name).contains(needle) and n is Node3D:
			return n as Node3D
		for c in n.get_children():
			stack.append(c)
	return null


static func local_transform_in(node: Node3D, ancestor: Node3D) -> Transform3D:
	## Computes local transform of `node` relative to `ancestor` safely even before entering SceneTree.
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != ancestor:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


static func _arr_to_vec3(v: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if v is Array and (v as Array).size() >= 3:
		var a := v as Array
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


static func _euler_xyz_deg(deg: Vector3) -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(deg.x), deg_to_rad(deg.y), deg_to_rad(deg.z)), EULER_ORDER_XYZ)


static func _strip_material_suffix(mname: String) -> String:
	## Blender duplicates materials as .001/.002 (or Godot _001/_002); never strip steel grades like _316!
	if mname == "StainlessSteel_316":
		return mname
	var dot_i: int = mname.rfind(".")
	if dot_i > 0 and dot_i == mname.length() - 4 and mname.substr(dot_i + 1).is_valid_int():
		return mname.substr(0, dot_i)
	var us_i: int = mname.rfind("_")
	if us_i > 0 and us_i == mname.length() - 4:
		var sfx: String = mname.substr(us_i + 1)
		if sfx.is_valid_int() and sfx.begins_with("0"):
			return mname.substr(0, us_i)
	return mname


static func _make_std(col: Color, met: float, rgh: float, coat: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = met
	m.roughness = rgh
	if coat > 0.01:
		m.clearcoat_enabled = true
		m.clearcoat = coat
		m.clearcoat_roughness = 0.12
	return m


static func _get_remapped_material(mname_raw: String, variant_id: String, hull_color: Color) -> Material:
	var mname: String = mname_raw
	var base_name: String = _strip_material_suffix(mname_raw)

	# Livery-aware primary syntactic foam materials (so accent stripes on graphite/green ROVs stay crisp!)
	if base_name == "SyntacticFoam_Crimson":
		if variant_id == "bluerov2_std" or variant_id == "goliath_catamaran":
			return PBRMaterials.get_syntactic_foam(hull_color, 4.0)
		return PBRMaterials.get_syntactic_foam(Color(0.74, 0.12, 0.16), 4.0)
	if base_name == "SyntacticFoam_StealthGraphite":
		if (variant_id == "bluerov2_heavy" or variant_id == "torpedo_hybrid") and hull_color.get_luminance() > 0.25:
			return PBRMaterials.get_syntactic_foam(hull_color, 4.0)
		if not _mat_cache.has("SyntacticFoam_StealthGraphite"):
			_mat_cache["SyntacticFoam_StealthGraphite"] = PBRMaterials.get_syntactic_foam(Color(0.245, 0.272, 0.260), 4.0)
		return _mat_cache["SyntacticFoam_StealthGraphite"] as Material
	if base_name == "SyntacticFoam_MantisGreen":
		if variant_id == "micro_observer":
			return PBRMaterials.get_syntactic_foam(hull_color, 4.0)
		return PBRMaterials.get_syntactic_foam(Color(0.145, 0.620, 0.310), 4.0)
	if base_name == "LED_LumenWhite":
		return PBRMaterials.get_emissive_led(Color(0.96, 1.0, 0.95), 0.0) # emitters receive unique duplicate overrides

	if _mat_cache.has(base_name):
		return _mat_cache[base_name] as Material

	var m: Material = null
	match base_name:
		"CarbonFiber_2x2":
			m = PBRMaterials.get_carbon_fiber(Color(0.19, 0.20, 0.22), 6.0)
		"AnodizedAlu_Gunmetal":
			# Brushed metal texture averages ~0.55 luminance; lift slightly so gunmetal stays sleek, not black.
			m = PBRMaterials.get_brushed_metal(Color(0.36, 0.39, 0.42), 0.90, 0.29, 5.0)
		"AnodizedAlu_Titanium":
			m = PBRMaterials.get_brushed_metal(Color(0.54, 0.57, 0.60), 0.90, 0.26, 5.0)
		"AnodizedAlu_Red":
			m = PBRMaterials.get_brushed_metal(Color(0.84, 0.17, 0.20), 0.88, 0.22, 5.0)
		"AnodizedAlu_CobaltBlue":
			m = PBRMaterials.get_brushed_metal(Color(0.20, 0.49, 0.88), 0.88, 0.22, 5.0)
		"AnodizedAlu_Emerald":
			m = PBRMaterials.get_brushed_metal(Color(0.18, 0.78, 0.44), 0.88, 0.24, 5.0)
		"AnodizedAlu_SafetyYellow":
			m = PBRMaterials.get_syntactic_foam(Color(0.96, 0.80, 0.13), 4.5)
		"MachinedAlu_Silver":
			m = PBRMaterials.get_brushed_metal(Color(0.86, 0.89, 0.92), 0.94, 0.23, 6.0)
		"StainlessSteel_316":
			m = _make_std(Color(0.843, 0.860, 0.876), 0.96, 0.18)
		"BladeSteel_Polished316":
			m = _make_std(Color(0.906, 0.921, 0.936), 0.98, 0.10, 0.20)
		"Ballast_Lead":
			m = PBRMaterials.get_brushed_metal(Color(0.46, 0.48, 0.52), 0.74, 0.52, 4.0)
		"Copper_Heatsink":
			m = _make_std(Color(0.906, 0.634, 0.485), 0.95, 0.22)
		"Gold_Contact":
			m = _make_std(Color(0.931, 0.798, 0.437), 0.97, 0.18)
		"MarineBrass_C360":
			m = _make_std(Color(0.896, 0.761, 0.410), 0.94, 0.22)
		"PiezoCeramic_Copper":
			m = _make_std(Color(0.821, 0.618, 0.437), 0.68, 0.26, 0.32)
		"Mitras_Poly_Black", "Mitras_Polycarbonate_Black":
			m = _make_std(Color(0.143, 0.156, 0.176), 0.04, 0.29, 0.34)
		"Mitras_Cone_DarkGrey":
			m = _make_std(Color(0.253, 0.262, 0.281), 0.18, 0.30, 0.22)
		"Mitras_M1_Black":
			m = _make_std(Color(0.112, 0.123, 0.143), 0.82, 0.28)
		"Mitras_Prop_Blue":
			m = _make_std(Color(0.176, 0.243, 0.593), 0.02, 0.22, 0.46)
		"Utras_PA11_Charcoal":
			m = _make_std(Color(0.209, 0.218, 0.232), 0.02, 0.42, 0.14)
		"Utras_M5_Gunmetal":
			m = _make_std(Color(0.243, 0.253, 0.267), 0.90, 0.26)
		"Utras_AluArm_Red":
			m = _make_std(Color(0.748, 0.206, 0.215), 0.88, 0.28)
		"Utras_Prop_Red":
			m = _make_std(Color(0.722, 0.196, 0.143), 0.00, 0.30, 0.28)
		"HazardStripe_Crimson":
			m = PBRMaterials.get_hazard_stripe(Color(0.77, 0.23, 0.26), Color(0.17, 0.18, 0.19), 5.0)
		"HazardStripe_Yellow":
			m = PBRMaterials.get_hazard_stripe(Color(0.88, 0.74, 0.15), Color(0.17, 0.18, 0.19), 5.0)
		"Rubber_EPDM":
			m = _make_std(Color(0.143, 0.152, 0.160), 0.00, 0.72)
		"NylonWebbing_Black":
			m = _make_std(Color(0.133, 0.143, 0.160), 0.00, 0.78)
		"Nylon_Yellow":
			m = _make_std(Color(0.916, 0.774, 0.152), 0.00, 0.38)
		"Viton_ORing":
			m = _make_std(Color(0.896, 0.410, 0.152), 0.00, 0.34, 0.28)
		"LiPo_Wrap":
			m = _make_std(Color(0.566, 0.183, 0.209), 0.00, 0.30, 0.40)
		"MarinePVC_RescueOrange":
			m = PBRMaterials.get_syntactic_foam(Color(0.96, 0.42, 0.09), 3.0)
		"ReflectiveTape_SOLAS":
			var sol := _make_std(Color(0.916, 0.936, 0.955), 0.55, 0.20, 0.45)
			sol.rim_enabled = true
			sol.rim = 0.60
			sol.rim_tint = 0.25
			m = sol
		"PCB_DarkEmerald":
			m = PBRMaterials.get_carbon_fiber(Color(0.13, 0.44, 0.32), 10.0)
		"OpticalLens_AR":
			m = _make_std(Color(0.190, 0.461, 0.424), 0.28, 0.03, 1.00)
		"OpticalAcrylic_PMMA":
			m = PBRMaterials.get_acrylic_glass()
		"Ping360_AcousticDome":
			var dm := _make_std(Color(0.20, 0.24, 0.28, 0.30), 0.05, 0.08, 0.65)
			dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			dm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			dm.cull_mode = BaseMaterial3D.CULL_DISABLED
			dm.render_priority = 1
			m = dm
		"LED_PortRed":
			m = PBRMaterials.get_emissive_led(Color(0.931, 0.152, 0.152), 1.5)
		"LED_StbdGreen":
			m = PBRMaterials.get_emissive_led(Color(0.152, 0.931, 0.547), 1.5)
		"LED_Amber":
			m = PBRMaterials.get_emissive_led(Color(1.000, 0.680, 0.100), 1.6)
		"LED_Laser532nm":
			m = PBRMaterials.get_emissive_led(Color(0.221, 1.000, 0.461), 2.8)
		"LED_TelemetryCyan":
			m = PBRMaterials.get_emissive_led(Color(0.221, 0.955, 1.000), 2.0)

	if m != null:
		_mat_cache[base_name] = m
	elif not mname.is_empty() and not _last_unmapped_materials.has(mname):
		_last_unmapped_materials.append(mname)
	return m


static func remap_materials(root: Node, variant_id: String = "", hull_color: Color = Color(0.76, 0.11, 0.14)) -> int:
	## Applies per-surface PBR material overrides to every MeshInstance3D under `root`.
	## Returns total remapped surface count.
	if root == null:
		return 0
	var count: int = 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			mi.extra_cull_margin = maxf(mi.extra_cull_margin, 0.45)
			var mesh: Mesh = mi.mesh
			if mesh != null:
				for s_i in range(mesh.get_surface_count()):
					var orig: Material = mesh.surface_get_material(s_i)
					var mname: String = orig.resource_name if orig != null else ""
					if mname.is_empty() or mname.begins_with("Ksf_"):
						continue
					var repl: Material = _get_remapped_material(mname, variant_id, hull_color)
					if repl != null:
						mi.set_surface_override_material(s_i, repl)
						count += 1
					var base_n: String = _strip_material_suffix(mname)
					if base_n == "OpticalAcrylic_PMMA" or base_n == "Ping360_AcousticDome":
						mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for c in n.get_children():
			stack.append(c)
	return count


static func _set_subtree_render_layer(root: Node, layer_bit: int) -> void:
	if root == null:
		return
	var mask: int = 1 << (layer_bit - 1)
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is VisualInstance3D:
			(n as VisualInstance3D).layers = mask
		for c in n.get_children():
			stack.append(c)


static func _mount_adapter_for_slot(model_root: Node3D, slot_info: Dictionary, variant_id: String, hull_color: Color) -> Node3D:
	var adp_raw: Variant = slot_info.get("adapter_glb", null)
	if adp_raw == null or str(adp_raw).is_empty():
		return null
	var adp_path: String = "res://assets/models/adapters/%s" % str(adp_raw)
	var adp_inst: Node3D = _load_scene(adp_path)
	if adp_inst == null:
		return null
	adp_inst.position = _arr_to_vec3(slot_info.get("adapter_pos"), Vector3.ZERO)
	adp_inst.basis = _euler_xyz_deg(_arr_to_vec3(slot_info.get("adapter_rot_deg"), Vector3.ZERO))
	remap_materials(adp_inst, variant_id, hull_color)
	model_root.add_child(adp_inst)
	return adp_inst


static func _mount_accessory_in_slot(
	model_root: Node3D,
	slot_nodes: Dictionary,
	slots_meta: Dictionary,
	slot_name: String,
	acc_glb: String,
	variant_id: String,
	hull_color: Color
) -> Dictionary:
	## Mounts `acc_glb` inside `slot_name`, attaches any manifest `adapter_glb` onto `model_root`,
	## hides `blank_cap` on `model_root`, and hides `hide_child` inside the spawned accessory.
	if not slot_nodes.has(slot_name) or not slots_meta.has(slot_name):
		return {"ok": false}
	var slot_n: Node3D = slot_nodes[slot_name] as Node3D
	var smeta: Dictionary = slots_meta[slot_name] as Dictionary
	var acc_inst: Node3D = _load_scene("res://assets/models/accessories/%s" % acc_glb)
	if acc_inst == null:
		return {"ok": false}
	acc_inst.transform = Transform3D.IDENTITY
	remap_materials(acc_inst, variant_id, hull_color)

	var hide_ch: String = str(smeta.get("hide_child", ""))
	if not hide_ch.is_empty():
		var hc_node: Node3D = find_prefix(acc_inst, hide_ch)
		if hc_node != null:
			hc_node.visible = false

	slot_n.add_child(acc_inst)
	var adp_inst: Node3D = _mount_adapter_for_slot(model_root, smeta, variant_id, hull_color)

	var blank_cap: String = str(smeta.get("blank_cap", ""))
	if not blank_cap.is_empty():
		var bc_node: Node3D = find_prefix(model_root, blank_cap)
		if bc_node != null:
			bc_node.visible = false

	return {"ok": true, "accessory": acc_inst, "adapter": adp_inst, "slot": slot_n}


# Use either a user-defined mount or the regular GLB slot, never both. A
# custom assembly lives in the ROV frame regardless of the hull's root offset.
static func _mount_equipment(
	wrapper: Node3D, model_root: Node3D, cfg: ROVConfig, slot_nodes: Dictionary, slots_meta: Dictionary,
	key: String, slot_name: String, filename: String, mounted: Dictionary
) -> Node3D:
	var mount := Bracket.record(cfg.accessories, key)
	var pod: Node3D
	if not mount.is_empty():
		pod = _load_scene("res://assets/models/accessories/" + filename)
		if pod == null:
			return null
		remap_materials(pod, cfg.platform_id(), cfg.hull_color)
		if key.begins_with("led_"):
			var clamp_node := find_prefix(pod, "BarClamp_16")
			if clamp_node != null:
				clamp_node.visible = false
		wrapper.add_child(pod)
		Bracket.install(pod, key, mount)
	else:
		var res := _mount_accessory_in_slot(model_root, slot_nodes, slots_meta, slot_name, filename, cfg.platform_id(), cfg.hull_color)
		pod = res.get("accessory") as Node3D
		var adapter := res.get("adapter") as Node3D
		if adapter != null:
			adapter.set_meta("mount_id", key)
	if pod != null:
		pod.set_meta("mount_id", key)
		mounted[key] = pod
	return pod


static func _make_emitter_override(mi: MeshInstance3D, initial_energy: float = 2.2) -> MeshInstance3D:
	if mi == null:
		return null
	var dup := PBRMaterials.get_emissive_led(Color(0.96, 1.0, 0.95), initial_energy).duplicate() as StandardMaterial3D
	dup.emission = Color(0.90, 1.0, 0.92)
	mi.material_override = dup
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func _sync_enclosure_material(model_root: Node3D, cfg: ROVConfig) -> void:
	var mat_s: String = str(cfg.enclosure.get("material", "acrylic"))
	var tube4 := find_exact(model_root, "Tube4_Acrylic") as MeshInstance3D
	if tube4 != null:
		if mat_s == "aluminum":
			var alu_m: Material = _get_remapped_material("AnodizedAlu_Titanium", cfg.variant_id, cfg.hull_color)
			if tube4.mesh != null and tube4.mesh.get_surface_count() > 0:
				tube4.set_surface_override_material(0, alu_m)
			tube4.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		else:
			var acr_m: Material = _get_remapped_material("OpticalAcrylic_PMMA", cfg.variant_id, cfg.hull_color)
			if tube4.mesh != null and tube4.mesh.get_surface_count() > 0:
				tube4.set_surface_override_material(0, acr_m)
			tube4.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var main5 := find_exact(model_root, "MainCanister_Alu5in") as MeshInstance3D
	if main5 != null:
		if mat_s == "acrylic" and cfg.platform_id() == "goliath_catamaran":
			var acr_m2: Material = _get_remapped_material("OpticalAcrylic_PMMA", cfg.variant_id, cfg.hull_color)
			if main5.mesh != null and main5.mesh.get_surface_count() > 0:
				main5.set_surface_override_material(0, acr_m2)
			main5.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			var alu_m2: Material = _get_remapped_material("AnodizedAlu_Titanium", cfg.variant_id, cfg.hull_color)
			if main5.mesh != null and main5.mesh.get_surface_count() > 0:
				main5.set_surface_override_material(0, alu_m2)
			main5.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


static func _foam_material_for_grade(grade: String, base_col: Color) -> Material:
	if grade == "eps_30m":
		return PBRMaterials.get_syntactic_foam(Color(0.84, 0.78, 0.62), 3.6)
	if grade == "epoxy_100m":
		return PBRMaterials.get_syntactic_foam(base_col.lerp(Color(0.82, 0.42, 0.25), 0.35), 3.8)
	return PBRMaterials.get_syntactic_foam(base_col, 4.0)


# Mounting strips in local metres (X, first Z, last Z). Keep clear of the vertical thruster wells.
const FOAM_STRIPS := {
	"bluerov2_std": [Vector3(0.110, -0.155, -0.115), Vector3(0.110, 0.115, 0.155)],
	"bluerov2_heavy": [Vector3(0.135, -0.175, -0.155), Vector3(0.135, -0.015, 0.015), Vector3(0.135, 0.155, 0.175)],
	"goliath_catamaran": [Vector3(0.210, -0.280, -0.235), Vector3(0.210, -0.030, 0.030), Vector3(0.210, 0.235, 0.280)],
	"torpedo_hybrid": [Vector3(0.038, -0.190, 0.190)],
	"micro_observer": [Vector3(0.029, -0.025, 0.025)],
}


static func _deck_height(faces: PackedVector3Array, x: float, z: float) -> float:
	var origin := Vector3(x, 0.5, z)
	var height := -INF
	for i in range(0, faces.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(origin, Vector3.DOWN, faces[i], faces[i+1], faces[i+2])
		if hit != null:
			height = maxf(height, (hit as Vector3).y)
	return height


# Authored in Blender against the unmodified hull in vehicle coordinates.
# Only the five original variants take these layers, never derived designs or CAD imports.
static func _install_service_layer(model: Node3D, cfg: ROVConfig) -> Node3D:
	if cfg.variant_id != cfg.platform_id() or not cfg.cad_file_path.is_empty():
		return null
	var layer := _load_scene("res://assets/models/refit/%s.glb" % cfg.variant_id)
	if layer != null:
		layer.name = "ServiceLayer"
		model.add_child(layer)
	return layer


static func _place_service_ids(model: Node3D, pads: Array[Node3D]) -> void:
	for side in ["FL","FR","AL","AR"]:
		var label := find_exact(model, "Service_" + side)
		var pod := find_exact(model, "Foam_" + side) as MeshInstance3D
		if label == null or pod == null:
			continue
		label.visible = pod.visible
		if not pod.visible:
			continue
		# Scale the anchor with the cut, not the glyphs. Keep the aspect ratio on narrow cuts.
		label.position = pod.transform * label.position
		var size := minf(1.0, minf(pod.scale.x, pod.scale.z))
		label.scale = Vector3.ONE * size
		var slope := (0.010 * 0.065 / 0.066 if side.begins_with("F") else -0.006) / 0.15
		label.rotation.x = -PI * 0.5 - atan(slope * pod.scale.y / maxf(.01,pod.scale.z))
		for pad in pads:
			if not pad.name.begins_with("ExtraFoam_foam_auto_") or not pad is MeshInstance3D:
				continue
			var bounds := pad.transform * (pad as MeshInstance3D).get_aabb()
			if absf(label.position.x - pad.position.x) < bounds.size.x*.5+.022 and absf(label.position.z - pad.position.z) < bounds.size.z*.5+.01:
				label.position = Vector3(pad.position.x,bounds.end.y+.00065,pad.position.z)
				label.rotation.x = -PI*.5


static func foam_mounts(cfg: ROVConfig) -> Array[Vector3]:
	# Sample the same trimmed surfaces that are rendered. Return the lower contact
	# height for each mirrored pair, excluding holes and asymmetric supports.
	var mounts: Array[Vector3] = []
	var vid := cfg.platform_id()
	if not cfg.cad_file_path.is_empty() or not FOAM_STRIPS.has(vid):
		return mounts
	var wrapper := _load_scene("res://assets/models/rovs/%s.glb" % _hull_stem(cfg))
	if wrapper == null:
		return mounts
	var model := find_exact(wrapper, ROOT_NODE_NAMES[vid])
	if model == null:
		model = wrapper
	var surfaces: Array[Node3D] = []
	if vid == "torpedo_hybrid":
		for part in ["Bay_FwdTunnels", "Center_DryHull", "DryTail_navy" if cfg.akin_quad else "Bay_AftTunnels"]:
			surfaces.append(find_exact(model, part))
	elif vid == "micro_observer":
		var seat := _install_service_layer(model,cfg)
		if seat != null:
			surfaces.append(find_exact(seat,"ConformalBase_iron"))
		else:
			surfaces.append(find_exact(model, "Shell_UpperGreen"))
	else:
		surfaces = _sync_stock_foam(model, cfg, cfg.hull_color)
	var faces := PackedVector3Array()
	for node in surfaces:
		if node is MeshInstance3D and node.visible and node.mesh != null:
			faces.append_array(local_transform_in(node, model) * node.mesh.get_faces())
	wrapper.free()
	for strip: Vector3 in FOAM_STRIPS[vid]:
		for step in range(roundi(strip.y * 200), roundi(strip.z * 200) + 1):
			var z := step * 0.005
			var left := _deck_height(faces, -strip.x, z)
			var right := _deck_height(faces, strip.x, z)
			if minf(left, right) > 0.0 and absf(left - right) < 0.003:
				mounts.append(Vector3(strip.x, minf(left, right) - 0.001, z))
	return mounts


static func _sync_stock_foam(model_root: Node3D, cfg: ROVConfig, primary_foam_col: Color) -> Array[Node3D]:
	var vid := cfg.platform_id()
	var foam_nodes: Array[Node3D] = []
	var fb_by_id: Dictionary = {}
	for fb in cfg.foam_blocks:
		fb_by_id[str(fb.get("id", ""))] = fb

	# 1) Map internal GLB sculpted foam blocks without spawning duplicate rectangular boxes
	var foam_map: Dictionary = {}
	var allow_scale: bool = true
	if vid == "bluerov2_std":
		foam_map = {
			"Foam_FL": ["foam_fl", "foam_ml"],
			"Foam_FR": ["foam_fr", "foam_mr"],
			"Foam_AL": ["foam_al", "foam_ml"],
			"Foam_AR": ["foam_ar", "foam_mr"],
		}
	elif vid == "bluerov2_heavy":
		foam_map = {
			"Foam_FL": ["foam_fl"],
			"Foam_FR": ["foam_fr"],
			"Foam_ML": ["foam_ml", "foam_wl"],
			"Foam_MR": ["foam_mr", "foam_wr"],
			"Foam_AL": ["foam_al"],
			"Foam_AR": ["foam_ar"],
		}
	elif vid == "goliath_catamaran":
		foam_map = {
			"Pontoon_FL": ["foam_fl"],
			"Pontoon_FR": ["foam_fr"],
			"Pontoon_ML": ["foam_ml"],
			"Pontoon_MR": ["foam_mr"],
			"Pontoon_AL": ["foam_al"],
			"Pontoon_AR": ["foam_ar"],
		}
	elif vid == "torpedo_hybrid":
		foam_map = {"Nose_Fairing": ["foam_t0", "foam_t1", "foam_t2", "foam_t3"]}
		allow_scale = false
	elif vid == "micro_observer":
		foam_map = {"Shell_UpperGreen": ["foam_fl", "foam_fr", "foam_al", "foam_ar"]}
		allow_scale = false

	if not cfg.foam_blocks.is_empty():
		for glb_name in foam_map.keys():
			var ids: Array = foam_map[glb_name] as Array
			var mesh_n: Node3D = find_exact(model_root, str(glb_name))
			if mesh_n == null:
				continue
			var en_count: int = 0
			var avg_sc := Vector3.ZERO
			var grade_s: String = "syntactic_300m"
			for fid in ids:
				if fb_by_id.has(fid):
					var fb: Dictionary = fb_by_id[fid] as Dictionary
					if bool(fb.get("enabled", true)):
						en_count += 1
						avg_sc += _arr_to_vec3(fb.get("cut_scale_xyz"), Vector3.ONE)
						grade_s = str(fb.get("grade", "syntactic_300m"))
			var visible_now: bool = (en_count > 0)
			if vid == "micro_observer" and mesh_n is MeshInstance3D:
				# Never hide outer green pressure shell on MANTIS-4; darken/tint surface 0 only.
				var smi := mesh_n as MeshInstance3D
				if smi.mesh != null and smi.mesh.get_surface_count() > 0:
					var m_col: Color = primary_foam_col if visible_now else Color(0.18, 0.20, 0.21)
					smi.set_surface_override_material(0, _foam_material_for_grade(grade_s if visible_now else "syntactic_300m", m_col))
			else:
				mesh_n.visible = visible_now
				if visible_now:
					if allow_scale:
						var sc_v: Vector3 = (avg_sc / float(en_count)).clamp(Vector3(0.20, 0.20, 0.20), Vector3(1.50, 1.50, 1.50))
						# The sculpted pods use the vehicle origin. Cut from the top, keeping the base on the deck.
						if mesh_n is MeshInstance3D:
							mesh_n.position.y += (mesh_n as MeshInstance3D).get_aabb().position.y * (1.0 - sc_v.y)
						mesh_n.scale = sc_v
					if grade_s != "syntactic_300m" and mesh_n is MeshInstance3D:
						var fmi := mesh_n as MeshInstance3D
						if fmi.mesh != null and fmi.mesh.get_surface_count() > 0:
							fmi.set_surface_override_material(0, _foam_material_for_grade(grade_s, primary_foam_col))
			foam_nodes.append(mesh_n)
			if allow_scale and (not visible_now or mesh_n.scale != Vector3.ONE):
				# GLB fasteners are siblings, not children of the cut pod.
				var suffix := str(glb_name).right(2)
				var prefixes := ["FoamBoss_", "Bolt_Foam_", "Bolt_F_", "FoamAccent_", "PBoss_", "Bolt_P_"]
				if suffix.begins_with("M"):
					prefixes.append_array(["Bolt_FM_", "Bolt_PM_"])
				for prefix in prefixes:
					var tag := suffix.right(1) if prefix in ["Bolt_FM_", "Bolt_PM_"] else suffix
					for part in find_all_prefixes(model_root, prefix + tag):
						part.visible = visible_now
						part.position = mesh_n.transform * part.position

	return foam_nodes


static func _sync_foam_and_ballast(
	model_root: Node3D,
	cfg: ROVConfig,
	slot_nodes: Dictionary
) -> Dictionary:
	var vid: String = cfg.platform_id()
	var ballast_nodes: Array[Node3D] = []

	var default_ids: Array = DEFAULT_FOAM_IDS.get(vid, []) as Array
	var primary_foam_col: Color = cfg.hull_color
	if vid == "bluerov2_heavy" or vid == "torpedo_hybrid":
		primary_foam_col = Color(0.245, 0.272, 0.260) if cfg.hull_color.get_luminance() <= 0.25 else cfg.hull_color
	elif vid == "micro_observer":
		primary_foam_col = cfg.hull_color

	var foam_nodes := _sync_stock_foam(model_root, cfg, primary_foam_col)
	# 2) Spawn procedural beveled foam blocks ONLY for custom/auto-balance additions (e.g. foam_auto_*)
	for fb in cfg.foam_blocks:
		if not bool(fb.get("enabled", true)):
			continue
		var fid: String = str(fb.get("id", ""))
		if default_ids.has(fid):
			continue
		var pos_v: Vector3 = _arr_to_vec3(fb.get("position"), Vector3(0.0, 0.11, 0.0))
		var bsz_v: Vector3 = _arr_to_vec3(fb.get("base_size_m"), Vector3(0.10, 0.04, 0.08))
		var csc_v: Vector3 = _arr_to_vec3(fb.get("cut_scale_xyz"), Vector3.ONE).clamp(Vector3(0.1, 0.1, 0.1), Vector3(1.5, 1.5, 1.5))
		var sz_v: Vector3 = (bsz_v * csc_v).max(Vector3(0.02, 0.015, 0.02))
		var gr: String = str(fb.get("grade", "syntactic_300m"))
		var extra_mi := MeshInstance3D.new()
		extra_mi.name = "ExtraFoam_%s" % fid
		extra_mi.mesh = ProceduralMeshes.build_beveled_fairing(sz_v.x, sz_v.y, sz_v.z, minf(0.012, minf(sz_v.x, sz_v.y) * 0.24))
		extra_mi.position = pos_v
		extra_mi.material_override = _foam_material_for_grade(gr, primary_foam_col)
		model_root.add_child(extra_mi)
		foam_nodes.append(extra_mi)

	if cfg.variant_id == "bluerov2_std":
		_place_service_ids(model_root, foam_nodes)
	elif cfg.variant_id == "micro_observer":
		var seat := find_exact(model_root,"MantisSeat")
		if seat != null:
			seat.visible = foam_nodes.any(func(n: Node3D): return n.name.begins_with("ExtraFoam_foam_auto_"))
			if seat.visible:
				foam_nodes.append(find_exact(seat,"ConformalBase_iron"))

	# 3) Always hide static decorative ballast bricks in GLB and instantiate real acc_ballast_weight.glb
	for bpref in DECORATIVE_BALLAST_PREFIXES:
		for dn in find_all_prefixes(model_root, bpref):
			dn.visible = false

	var avail_ballast_slots: Array[Node3D] = []
	for sname in slot_nodes.keys():
		if str(sname).begins_with("Slot_Ballast"):
			avail_ballast_slots.append(slot_nodes[sname] as Node3D)

	var mat_lead: Material = _get_remapped_material("Ballast_Lead", vid, cfg.hull_color)
	var mat_steel: Material = _get_remapped_material("StainlessSteel_316", vid, cfg.hull_color)
	var mat_brass: Material = _get_remapped_material("MarineBrass_C360", vid, cfg.hull_color)
	var used_slot_idx: Dictionary = {}
	for bw in cfg.ballast_weights:
		if not bw.get("enabled", true):
			continue
		var m_kg: float = maxf(0.01, float(bw.get("mass_kg", 0.20)))
		var pos_b: Vector3 = _arr_to_vec3(bw.get("position"), Vector3(0.0, -0.09, 0.0))
		var bw_id: String = str(bw.get("id", "w"))
		var is_auto: bool = bw_id.begins_with("w_auto_")
		var mat_kind: String = str(bw.get("material", "lead")).to_lower()
		var sc_f: float = clampf(pow(m_kg / 0.20, 1.0 / 3.0), 0.55, 1.85)

		var b_inst: Node3D = _load_scene("res://assets/models/accessories/acc_ballast_weight.glb")
		if b_inst == null:
			continue
		remap_materials(b_inst, vid, cfg.hull_color)
		var chosen_ballast_mat: Material = mat_steel if mat_kind == "steel" else (mat_brass if mat_kind == "brass" else mat_lead)
		var b_stack: Array[Node] = [b_inst]
		while not b_stack.is_empty():
			var bn: Node = b_stack.pop_back()
			if bn is MeshInstance3D:
				var bmi := bn as MeshInstance3D
				if bmi.mesh != null and bmi.mesh.get_surface_count() > 0:
					var bname: String = String(bmi.name).to_lower()
					if not bname.contains("bolt") and not bname.contains("screw") and not bname.contains("clamp"):
						bmi.set_surface_override_material(0, chosen_ballast_mat)
			for c in bn.get_children():
				b_stack.append(c)
		b_inst.name = "Ballast_%s" % bw_id
		b_inst.scale = Vector3(sc_f, sc_f, sc_f)

		# Snap default weights to nearest free Slot_Ballast_*; keep w_auto_* and overflow at exact physics position.
		var chosen_slot: int = -1
		if not is_auto and not avail_ballast_slots.is_empty():
			var best_d: float = 0.24
			for si in range(avail_ballast_slots.size()):
				if used_slot_idx.has(si):
					continue
				var sp: Vector3 = local_transform_in(avail_ballast_slots[si], model_root).origin
				var d: float = sp.distance_to(pos_b)
				if d < best_d:
					best_d = d
					chosen_slot = si
		if chosen_slot >= 0:
			used_slot_idx[chosen_slot] = true
			b_inst.position = Vector3.ZERO
			b_inst.rotation = Vector3.ZERO
			avail_ballast_slots[chosen_slot].add_child(b_inst)
		else:
			b_inst.position = pos_b
			model_root.add_child(b_inst)
		ballast_nodes.append(b_inst)

	return {"foam_nodes": foam_nodes, "ballast_nodes": ballast_nodes}


static func _sync_lights(
	model_root: Node3D,
	wrapper_root: Node3D,
	cfg: ROVConfig,
	slot_nodes: Dictionary,
	slots_meta: Dictionary,
	equipment_mounts: Dictionary
) -> Dictionary:
	## Binds lights[0..1] to built-in LEDs, lights[2..3] to Slot_AuxLED_L/R when front-facing,
	## and remaining/downward/rear lights to free-mounted acc_lumen_led.glb pods.
	## Returns { "lamp_lenses": Array[MeshInstance3D], "lamp_origins": Array[Transform3D] } aligned with cfg.lights.
	var vid: String = cfg.platform_id()
	var lamp_lenses: Array[MeshInstance3D] = []
	var lamp_origins: Array = []
	var lamp_mounted: Array[bool] = []

	var builtin_pairs: Array = BUILTIN_LED_NAMES.get(vid, []) as Array
	for bi in range(builtin_pairs.size()):
		var pair: Array = builtin_pairs[bi] as Array
		var body_name: String = str(pair[0])
		var emit_name: String = str(pair[1])
		var is_present: bool = (bi < cfg.lights.size())
		var is_on: bool = is_present and bool(cfg.lights[bi].get("enabled", true))

		var body_n: Node3D = find_exact(model_root, body_name)
		var emit_n: MeshInstance3D = find_exact(model_root, emit_name) as MeshInstance3D
		# Toggle sibling bracket/clamp/yoke/cable nodes if LED is stripped
		for sib in find_all_prefixes(model_root, body_name):
			sib.visible = is_present
		if body_n != null:
			body_n.visible = is_present
		if emit_n != null:
			emit_n.visible = is_present

		if is_present:
			var lens_mi: MeshInstance3D = _make_emitter_override(emit_n, 2.2 if is_on else 0.0)
			if lens_mi != null:
				lamp_lenses.append(lens_mi)
			else:
				lamp_lenses.append(null)
			var orig_xf: Transform3D
			var ld: Dictionary = cfg.lights[bi]
			var lr: Vector3 = _arr_to_vec3(ld.get("rotation_deg"), Vector3(-6.0, 0.0, 0.0))
			if emit_n != null:
				var e_pos: Vector3 = local_transform_in(emit_n, wrapper_root).origin
				var b_dir: Basis = _euler_xyz_deg(lr)
				orig_xf = Transform3D(b_dir, e_pos + (-b_dir.z) * 0.014)
			elif body_n != null:
				var b_pos: Vector3 = local_transform_in(body_n, wrapper_root).origin
				var b_dir2: Basis = _euler_xyz_deg(lr)
				orig_xf = Transform3D(b_dir2, b_pos + (-b_dir2.z) * 0.036)
			else:
				var lp: Vector3 = _arr_to_vec3(ld.get("position"), Vector3(0.0, 0.05, -0.22))
				orig_xf = Transform3D(_euler_xyz_deg(lr), lp)
			lamp_origins.append(orig_xf)
			lamp_mounted.append(true)

	# Extra lights (index >= builtin_pairs.size())
	var aux_slot_names: Array[String] = ["Slot_AuxLED_L", "Slot_AuxLED_R"]
	var aux_used: Dictionary = {}
	for li in range(builtin_pairs.size(), cfg.lights.size()):
		var ld: Dictionary = cfg.lights[li]
		var is_on: bool = bool(ld.get("enabled", true))
		var lp: Vector3 = _arr_to_vec3(ld.get("position"), Vector3(0.0, 0.04, -0.22))
		var lr: Vector3 = _arr_to_vec3(ld.get("rotation_deg"), Vector3(-6.0, 0.0, 0.0))
		var is_front_facing: bool = (lr.x > -45.0 and absf(lr.y) < 110.0)

		var target_slot: String = ""
		if is_front_facing:
			var pref_idx: int = 0 if lp.x <= 0.0 else 1
			var alt_idx: int = 1 - pref_idx
			if slot_nodes.has(aux_slot_names[pref_idx]) and not aux_used.has(aux_slot_names[pref_idx]):
				target_slot = aux_slot_names[pref_idx]
			elif slot_nodes.has(aux_slot_names[alt_idx]) and not aux_used.has(aux_slot_names[alt_idx]):
				target_slot = aux_slot_names[alt_idx]

		var pod_inst: Node3D = null
		var is_kit_side_aux: bool = str(ld.get("name", "")).begins_with("Yan-")
		var key := str(ld.get("mount_id", "led_%d" % (li - builtin_pairs.size())))
		if key.begins_with("led_") and not Bracket.record(cfg.accessories, key).is_empty():
			pod_inst = _mount_equipment(wrapper_root, model_root, cfg, slot_nodes, slots_meta, key, "", "acc_lumen_led.glb", equipment_mounts)
		elif not target_slot.is_empty():
			aux_used[target_slot] = true
			pod_inst = _mount_equipment(wrapper_root, model_root, cfg, slot_nodes, slots_meta, key, target_slot, "acc_lumen_led.glb", equipment_mounts)
		elif not slot_nodes.has("Slot_AuxLED_L") and not slot_nodes.has("Slot_AuxLED_R"):
			# Compact ROVs without Slot_AuxLED_L/R (e.g. MANTIS-4, ENGIN-X) do not mount floating extra Lumen pods or beams.
			pod_inst = null
		elif is_kit_side_aux and is_front_facing:
			pod_inst = null
		else:
			pod_inst = _load_scene("res://assets/models/accessories/acc_lumen_led.glb")
			if pod_inst != null:
				remap_materials(pod_inst, vid, cfg.hull_color)
				var clamp_n: Node3D = find_prefix(pod_inst, "BarClamp_16")
				if clamp_n != null:
					clamp_n.visible = false
				if vid == "micro_observer":
					pod_inst.scale = Vector3(0.72, 0.72, 0.72)
				pod_inst.position = lp
				pod_inst.basis = _euler_xyz_deg(lr)
				model_root.add_child(pod_inst)
				pod_inst.set_meta("mount_id", key)
				equipment_mounts[key] = pod_inst

		if pod_inst != null:
			var em_mi: MeshInstance3D = find_prefix(pod_inst, "LumenCore_Emitter") as MeshInstance3D
			lamp_lenses.append(_make_emitter_override(em_mi, 2.2 if is_on else 0.0))
			var em_orig: Node3D = find_prefix(pod_inst, "LightEmitter_Origin")
			if em_orig != null:
				var xf_e: Transform3D = local_transform_in(em_orig, wrapper_root)
				var fwd_e: Vector3 = (-xf_e.basis.z).normalized()
				lamp_origins.append(Transform3D(xf_e.basis, xf_e.origin + fwd_e * 0.014))
			else:
				var bd: Basis = _euler_xyz_deg(lr)
				lamp_origins.append(Transform3D(bd, lp + (-bd.z) * 0.042))
			lamp_mounted.append(true)
		else:
			lamp_lenses.append(null)
			lamp_origins.append(null)
			lamp_mounted.append(false)

	return {"lamp_lenses": lamp_lenses, "lamp_origins": lamp_origins, "lamp_mounted": lamp_mounted}


static func find_anim_player(root: Node) -> AnimationPlayer:
	if root == null:
		return null
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is AnimationPlayer:
			return n as AnimationPlayer
		for c in n.get_children():
			stack.append(c)
	return null


static func set_active_front_tool(tool_rig: Dictionary, tool_id: int, _hull_container: Node = null) -> Dictionary:
	## Swaps the visible front tool (0=GRIPPER, 1=LIFT_BAG, 2=ROPE_CUTTER, 3=CLEANING_BRUSH, 4=THERMAL_PROBE)
	## on either Slot_FrontTool (newton mode) or HeavyArm5DoF/ToolQuickMount (heavy_arm_5dof mode).
	var out: Dictionary = {
		"jaw_left": null,
		"jaw_right": null,
		"grab_anchor": null,
		"cutter_blade": null,
		"brush_spinner": null,
		"release_latch": null,
		"probe_tip": null,
		"anim_player": null,
	}
	if tool_rig.is_empty():
		return out

	var gtype: String = str(tool_rig.get("gripper_type", "none"))
	var vid: String = str(tool_rig.get("variant_id", ""))
	var hull_col: Color = tool_rig.get("hull_color", Color(0.76, 0.11, 0.14)) as Color
	var tid: int = posmod(tool_id, TOOL_GLBS.size())

	# Clear previously spawned dynamic tool node
	var prev_node: Node3D = tool_rig.get("active_tool_node") as Node3D
	if prev_node != null and is_instance_valid(prev_node):
		prev_node.queue_free()
	tool_rig["active_tool_node"] = null
	tool_rig["active_tool_id"] = tid
	tool_rig["anim_player"] = null

	if gtype == "none":
		return out

	if gtype == "heavy_arm_5dof":
		var arm: Node3D = tool_rig.get("heavy_arm") as Node3D
		if arm == null or not is_instance_valid(arm):
			return out
		var arm_jl: Node3D = find_prefix(arm, "JawLeft")
		var arm_jr: Node3D = find_prefix(arm, "JawRight")
		var arm_ga: Node3D = find_prefix(arm, "GrabAnchor")
		if tid == 0:
			if arm_jl != null: arm_jl.visible = true
			if arm_jr != null: arm_jr.visible = true
			out["jaw_left"] = arm_jl
			out["jaw_right"] = arm_jr
			out["grab_anchor"] = arm_ga
			out["anim_player"] = find_anim_player(arm)
			tool_rig["anim_player"] = out["anim_player"]
			return out
		# Hide heavy arm's own jaws and attach tool[1..4] onto ToolQuickMount without RailClamp*
		if arm_jl != null: arm_jl.visible = false
		if arm_jr != null: arm_jr.visible = false
		var qm: Node3D = tool_rig.get("quick_mount") as Node3D
		if qm == null or not is_instance_valid(qm):
			out["grab_anchor"] = arm_ga
			return out
		var t_inst: Node3D = _load_scene("res://assets/models/accessories/%s" % TOOL_GLBS[tid])
		if t_inst != null:
			t_inst.transform = Transform3D.IDENTITY
			remap_materials(t_inst, vid, hull_col)
			for rc in find_all_prefixes(t_inst, "RailClamp"):
				rc.visible = false
			qm.add_child(t_inst)
			tool_rig["active_tool_node"] = t_inst
			out["cutter_blade"] = find_prefix(t_inst, "CutterBlade")
			out["brush_spinner"] = find_prefix(t_inst, "BrushHead_Spin")
			out["release_latch"] = find_prefix(t_inst, "ReleaseLatch")
			out["probe_tip"] = find_prefix(t_inst, "ProbeTip")
			out["anim_player"] = find_anim_player(t_inst)
			tool_rig["anim_player"] = out["anim_player"]
			out["grab_anchor"] = find_prefix(t_inst, "CutAnchor") if tid == 2 else (out["probe_tip"] if tid == 4 else arm_ga)
		return out

	# Standard Newton / Rail-mounted front tool slot
	var slot_front: Node3D = tool_rig.get("slot_front") as Node3D
	if slot_front == null or not is_instance_valid(slot_front):
		return out
	var t_std: Node3D = _load_scene("res://assets/models/accessories/%s" % TOOL_GLBS[tid])
	if t_std != null:
		t_std.transform = Transform3D.IDENTITY
		remap_materials(t_std, vid, hull_col)
		slot_front.add_child(t_std)
		tool_rig["active_tool_node"] = t_std
		out["jaw_left"] = find_prefix(t_std, "JawLeft")
		out["jaw_right"] = find_prefix(t_std, "JawRight")
		out["probe_tip"] = find_prefix(t_std, "ProbeTip")
		out["anim_player"] = find_anim_player(t_std)
		tool_rig["anim_player"] = out["anim_player"]
		out["grab_anchor"] = find_prefix(t_std, "GrabAnchor")
		if out["grab_anchor"] == null and tid == 2:
			out["grab_anchor"] = find_prefix(t_std, "CutAnchor")
		elif out["grab_anchor"] == null and tid == 4:
			out["grab_anchor"] = out["probe_tip"]
		out["cutter_blade"] = find_prefix(t_std, "CutterBlade")
		out["brush_spinner"] = find_prefix(t_std, "BrushHead_Spin")
		out["release_latch"] = find_prefix(t_std, "ReleaseLatch")
	return out


static func build_inflated_lift_bag() -> Node3D:
	var n: Node3D = _load_scene("res://assets/models/accessories/acc_lift_bag_inflated.glb")
	if n != null:
		remap_materials(n)
	return n


static func build_builtin_rov(cfg: ROVConfig, initial_tool_id: int = 0) -> Dictionary:
	if cfg == null or not has_builtin_glb(cfg.variant_id):
		return {"ok": false}
	var vid: String = cfg.platform_id()
	var stem: String = _hull_stem(cfg)
	var wrapper: Node3D = _load_scene("res://assets/models/rovs/%s.glb" % stem)
	if wrapper == null:
		return {"ok": false}

	var expected_root_name: String = str(ROOT_NODE_NAMES.get(vid, ""))
	var model_root: Node3D = wrapper
	if not expected_root_name.is_empty():
		var found_r: Node3D = find_exact(wrapper, expected_root_name)
		if found_r != null:
			model_root = found_r

	# Safety strip: ensure zero StaticBody3D/CollisionShape3D ever came through GLB import
	var phys_stack: Array[Node] = [wrapper]
	while not phys_stack.is_empty():
		var pn: Node = phys_stack.pop_back()
		if pn is PhysicsBody3D or pn is CollisionShape3D:
			pn.queue_free()
			continue
		for c in pn.get_children():
			phys_stack.append(c)

	# 1) Remap all 46 Cycles PBR materials (per-surface!)
	_last_unmapped_materials.clear()
	remap_materials(wrapper, vid, cfg.hull_color)
	_install_service_layer(model_root, cfg)

	# 2) Pressure enclosure acrylic <-> aluminum override
	_sync_enclosure_material(model_root, cfg)

	# 3) Collect Slot_* nodes from the GLB scene
	var slot_nodes: Dictionary = {}
	var s_stack: Array[Node] = [model_root]
	while not s_stack.is_empty():
		var sn: Node = s_stack.pop_back()
		if sn is Node3D and String(sn.name).begins_with("Slot_"):
			slot_nodes[String(sn.name)] = sn as Node3D
		for c in sn.get_children():
			s_stack.append(c)

	var manifest: Dictionary = get_manifest()
	var rov_meta: Dictionary = manifest.get(get_stem(vid), {}) as Dictionary
	var slots_meta: Dictionary = rov_meta.get("slots", {}) as Dictionary

	# 4) Collect embedded thrusters in exact MOUNT_ORDER matching cfg.thrusters
	var embedded_thrusters: Array[Dictionary] = []
	var m_names: Array = MOUNT_ORDER.get("akin6" if cfg.akin_quad else vid, []) as Array
	for mname in m_names:
		var mount: Node3D = find_exact(model_root, str(mname))
		var prop: Node3D = null
		var shroud: MeshInstance3D = null
		var def_shroud_mat: Material = null
		if mount != null:
			prop = find_contains(mount, "Propeller")
			var ms: Array[Node] = [mount]
			while not ms.is_empty():
				var mn: Node = ms.pop_back()
				if mn is MeshInstance3D and shroud == null:
					var mstr: String = String(mn.name)
					for hint in SHROUD_HINTS:
						if mstr.contains(hint):
							shroud = mn as MeshInstance3D
							if shroud.mesh != null and shroud.mesh.get_surface_count() > 0:
								def_shroud_mat = shroud.get_surface_override_material(0)
							break
				for c in mn.get_children():
					ms.append(c)
		embedded_thrusters.append({
			"mount": mount,
			"propeller": prop,
			"shroud": shroud,
			"default_shroud_mat": def_shroud_mat,
		})

	# 5) Camera gimbal (put its meshes on render layer 2 so FPVCamera can cull them and never clip!)
	var cam_gimbal: Node3D = find_exact(model_root, "CameraGimbal")
	if cam_gimbal != null:
		_set_subtree_render_layer(cam_gimbal, 2)

	# 6) Built-in + extra LEDs (unique .duplicate() material_override on every emitter!)
	var equipment_mounts := {}
	var light_res: Dictionary = _sync_lights(model_root, wrapper, cfg, slot_nodes, slots_meta, equipment_mounts)

	# 7) Foam & ballast sync (Section 8.7)
	var fb_res: Dictionary = _sync_foam_and_ballast(model_root, cfg, slot_nodes)

	# 8) Modular accessories via manifest (62 slots) — never spawn floating accessories on unsupported ROVs
	var acc: Dictionary = cfg.accessories
	var sonar_head: Node3D = null
	var sonar_anim_player: AnimationPlayer = null
	var altimeter_node: Node3D = null
	var laser_tips: Array[Node3D] = []
	var aux_cam_lens: Node3D = null
	var has_subskid: bool = false

	# Ping360 Sonar
	if bool(acc.get("has_sonar", false)):
		var s_inst := _mount_equipment(wrapper, model_root, cfg, slot_nodes, slots_meta, "sonar", "Slot_Ping360", "acc_ping360_sonar.glb", equipment_mounts)
		if s_inst != null:
			sonar_head = find_prefix(s_inst, "SonarHead")
			sonar_anim_player = find_anim_player(s_inst)

	# DVL-A50
	if bool(acc.get("has_dvl", false)):
		_mount_accessory_in_slot(model_root, slot_nodes, slots_meta, "Slot_DVL", "acc_dvl_a50.glb", vid, cfg.hull_color)

	# Ping1D Altimeter
	if bool(acc.get("has_altimeter", false)):
		altimeter_node = _mount_equipment(wrapper, model_root, cfg, slot_nodes, slots_meta, "altimeter", "Slot_Ping1D", "acc_ping1d_altimeter.glb", equipment_mounts)

	# Dual 10 cm Scaling Lasers
	if bool(acc.get("has_lasers", false)):
		var l_inst := _mount_equipment(wrapper, model_root, cfg, slot_nodes, slots_meta, "lasers", "Slot_ScalingLasers", "acc_scaling_lasers.glb", equipment_mounts)
		if l_inst != null:
			var tl: Node3D = find_prefix(l_inst, "LaserLeft_Tip")
			var tr: Node3D = find_prefix(l_inst, "LaserRight_Tip")
			if tl != null: laser_tips.append(tl)
			if tr != null: laser_tips.append(tr)

	# Auxiliary Fixed Camera
	var aux_raw: Variant = acc.get("aux_camera", {})
	if aux_raw is Dictionary and bool((aux_raw as Dictionary).get("enabled", false)):
		var ad := aux_raw as Dictionary
		var preset_s: String = str(ad.get("preset", "downward"))
		var slot_cam: String = str(AUX_PRESET_TO_SLOT.get(preset_s, "Slot_AuxCam_Down"))
		if not slot_nodes.has(slot_cam):
			slot_cam = "Slot_AuxCam_Rear" if slot_nodes.has("Slot_AuxCam_Rear") else ""
		var c_inst := _mount_equipment(wrapper, model_root, cfg, slot_nodes, slots_meta, "camera", slot_cam, "acc_aux_fixed_camera.glb", equipment_mounts)
		if c_inst != null:
			_set_subtree_render_layer(c_inst, 3)
			aux_cam_lens = find_prefix(c_inst, "CamLens_Origin")

	# Extra 4S LiPo Battery Tube (triggers sub-skid adapter on KOBRA-6 / ANAKONDA-8)
	if bool(acc.get("extra_battery", false)):
		var bres: Dictionary = _mount_accessory_in_slot(model_root, slot_nodes, slots_meta, "Slot_AuxBattery", "acc_aux_battery_tube.glb", vid, cfg.hull_color)
		if bool(bres.get("ok", false)):
			has_subskid = true

	# 9) Front Tool Rig (Newton Gripper/Tools 0..4 OR Heavy 5-DoF Manipulator)
	var gtype: String = cfg.get_gripper_type()
	var tool_rig: Dictionary = {
		"variant_id": vid,
		"hull_color": cfg.hull_color,
		"gripper_type": gtype,
		"slot_front": slot_nodes.get("Slot_FrontTool"),
		"heavy_arm": null,
		"heavy_arm_anim_player": null,
		"quick_mount": null,
		"active_tool_node": null,
		"active_tool_id": initial_tool_id,
	}
	if gtype == "heavy_arm_5dof" and slot_nodes.has("Slot_HeavyArm"):
		var hres: Dictionary = _mount_accessory_in_slot(model_root, slot_nodes, slots_meta, "Slot_HeavyArm", "acc_heavy_arm_5dof.glb", vid, cfg.hull_color)
		if bool(hres.get("ok", false)):
			var arm_inst: Node3D = hres["accessory"] as Node3D
			tool_rig["heavy_arm"] = arm_inst
			tool_rig["heavy_arm_anim_player"] = find_anim_player(arm_inst)
			tool_rig["quick_mount"] = find_prefix(arm_inst, "ToolQuickMount")
	elif gtype == "newton" and slot_nodes.has("Slot_FrontTool") and slots_meta.has("Slot_FrontTool"):
		# Mount front-tool adapter once (e.g. adp_enginx_chin_tool.glb on ENGIN-X)
		_mount_adapter_for_slot(model_root, slots_meta["Slot_FrontTool"] as Dictionary, vid, cfg.hull_color)
	elif gtype == "heavy_arm_5dof" and not slot_nodes.has("Slot_HeavyArm"):
		tool_rig["gripper_type"] = "none"

	var tool_refs: Dictionary = set_active_front_tool(tool_rig, initial_tool_id)

	# 10) Exact AABB & Collision AABB (extend bottom Y to subskid_y_bot when extra battery sub-skid is attached)
	var aabb: AABB = GLB_AABBS.get(vid, AABB(Vector3(-0.2, -0.14, -0.25), Vector3(0.4, 0.28, 0.5))) as AABB
	if cfg.akin_quad:
		# Quad ducts and the lowered skid shoes extend past the original fairing.
		aabb = AABB(Vector3(-0.192, -0.142, -0.428), Vector3(0.384, 0.2802, 0.904))
	var col_aabb: AABB = aabb
	var skid_y: float = aabb.position.y if cfg.akin_quad else float(rov_meta.get("skid_y_bot", aabb.position.y))
	var subskid_y: float = float(rov_meta.get("subskid_y_bot", skid_y))
	if has_subskid and subskid_y < skid_y - 0.005:
		var old_top: float = col_aabb.position.y + col_aabb.size.y
		col_aabb.position.y = subskid_y
		col_aabb.size.y = old_top - subskid_y
	else:
		# Align collision bottom tightly to real physical skid runner bottom
		var old_top2: float = col_aabb.position.y + col_aabb.size.y
		col_aabb.position.y = skid_y
		col_aabb.size.y = old_top2 - skid_y

	var box_shape := BoxShape3D.new()
	box_shape.size = col_aabb.size

	# 11) Tether anchor local position
	var tether_local: Vector3 = TETHER_FALLBACKS.get(vid, Vector3(0.0, 0.0, aabb.position.z + aabb.size.z)) as Vector3
	var t_name: String = str(TETHER_NODE_NAMES.get(vid, ""))
	if not t_name.is_empty():
		var t_node: Node3D = find_exact(model_root, t_name)
		if t_node != null:
			tether_local = local_transform_in(t_node, wrapper).origin

	return {
		"ok": true,
		"is_builtin_glb": true,
		"node": wrapper,
		"model_root": model_root,
		"aabb": aabb,
		"collision_aabb": col_aabb,
		"collision_shape": box_shape,
		"volume_liters": cfg.displaced_volume_liters,
		"triangle_count": 0,
		"camera_gimbal": cam_gimbal,
		"sonar_head": sonar_head,
		"sonar_anim_player": sonar_anim_player,
		"altimeter_node": altimeter_node,
		"lamp_lenses": light_res.get("lamp_lenses", []),
		"lamp_origins": light_res.get("lamp_origins", []),
		"lamp_mounted": light_res.get("lamp_mounted", []),
		"jaw_left": tool_refs.get("jaw_left"),
		"jaw_right": tool_refs.get("jaw_right"),
		"grab_anchor": tool_refs.get("grab_anchor"),
		"cutter_blade": tool_refs.get("cutter_blade"),
		"brush_spinner": tool_refs.get("brush_spinner"),
		"release_latch": tool_refs.get("release_latch"),
		"probe_tip": tool_refs.get("probe_tip"),
		"tool_anim_player": tool_refs.get("anim_player"),
		"heavy_arm_anim_player": tool_rig.get("heavy_arm_anim_player"),
		"foam_nodes": fb_res.get("foam_nodes", []),
		"ballast_nodes": fb_res.get("ballast_nodes", []),
		"embedded_thrusters": embedded_thrusters,
		"slot_nodes": slot_nodes,
		"tool_rig": tool_rig,
		"tether_anchor_local": tether_local,
		"laser_tips": laser_tips,
		"aux_cam_lens": aux_cam_lens,
		"equipment_mounts": equipment_mounts,
		"has_subskid": has_subskid,
	}


static func _clear_subtree_owner(root: Node) -> void:
	if root == null:
		return
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		n.owner = null
		for c in n.get_children():
			stack.append(c)


static func build_standalone_thruster(model_name: String, target_diameter_m: float = -1.0) -> Dictionary:
	## Extracts a crisp standalone Blender GLB thruster pod aligned with local -Z = forward thrust.
	## Supported models:
	##   - "MITRAS"        -> kobra6_mitras_std.glb :: Mount_M1_FR (native shroud ~0.0830 m)
	##   - "T200"          -> kobra6_mitras_std.glb :: Mount_M1_FR (default target ~0.100 m)
	##   - "UTRAS" / "T500"-> golyat8_utras.glb     :: Mount_M1_FR (native shroud ~0.1200 m; T500 default ~0.130 m)
	##   - "M100" / "M200" -> mantis4_m100.glb      :: Mount_M1_SR (native shroud ~0.0567 m; M200 default ~0.075 m)
	## Returns: { "ok": bool, "pod": Node3D, "propeller": Node3D, "flip_sign": float, "native_diam_m": float }
	var mdl: String = model_name.strip_edges().to_upper()
	var glb_path: String = "res://assets/models/rovs/kobra6_mitras_std.glb"
	var mount_name: String = "Mount_M1_FR"
	var variant_hint: String = "bluerov2_std"
	var native_diam_m: float = 0.0830
	var default_diam_m: float = -1.0

	match mdl:
		"MITRAS":
			glb_path = "res://assets/models/rovs/kobra6_mitras_std.glb"
			mount_name = "Mount_M1_FR"
			variant_hint = "bluerov2_std"
			native_diam_m = 0.0830
		"UTRAS":
			glb_path = "res://assets/models/rovs/golyat8_utras.glb"
			mount_name = "Mount_M1_FR"
			variant_hint = "goliath_catamaran"
			native_diam_m = 0.1200
		"T500":
			glb_path = "res://assets/models/rovs/golyat8_utras.glb"
			mount_name = "Mount_M1_FR"
			variant_hint = "goliath_catamaran"
			native_diam_m = 0.1200
			default_diam_m = 0.130
		"M100":
			glb_path = "res://assets/models/rovs/mantis4_m100.glb"
			mount_name = "Mount_M1_SR"
			variant_hint = "micro_observer"
			native_diam_m = 0.0567
		"M200":
			glb_path = "res://assets/models/rovs/mantis4_m100.glb"
			mount_name = "Mount_M1_SR"
			variant_hint = "micro_observer"
			native_diam_m = 0.0567
			default_diam_m = 0.075
		"T200", _:
			glb_path = "res://assets/models/rovs/kobra6_mitras_std.glb"
			mount_name = "Mount_M1_FR"
			variant_hint = "bluerov2_std"
			native_diam_m = 0.0830
			default_diam_m = 0.100

	var wrapper: Node3D = _load_scene(glb_path)
	if wrapper == null:
		return {"ok": false, "pod": null, "propeller": null, "flip_sign": 1.0, "native_diam_m": 0.0}

	var mount: Node3D = find_exact(wrapper, mount_name)
	if mount == null:
		wrapper.free()
		return {"ok": false, "pod": null, "propeller": null, "flip_sign": 1.0, "native_diam_m": 0.0}

	# Detach ONLY the target mount subtree and immediately free the remaining hull nodes (zero leaks!)
	var mount_parent: Node = mount.get_parent()
	if mount_parent != null:
		mount_parent.remove_child(mount)
	_clear_subtree_owner(mount)
	wrapper.free()

	# Strip any accidental physics nodes & reset mount local transform (verified local -Z = forward thrust!)
	var pstack: Array[Node] = [mount]
	while not pstack.is_empty():
		var pn: Node = pstack.pop_back()
		if pn is PhysicsBody3D or pn is CollisionShape3D:
			var pp: Node = pn.get_parent()
			if pp != null:
				pp.remove_child(pn)
			pn.free()
			continue
		for c in pn.get_children():
			pstack.append(c)

	mount.transform = Transform3D.IDENTITY
	remap_materials(mount, variant_hint)

	# Uniform scaling to requested shroud diameter (clamped safely to [0.55, 1.8] of native size)
	var eff_target_d: float = target_diameter_m if target_diameter_m > 0.03 else default_diam_m
	var sc: float = 1.0
	if eff_target_d > 0.03 and native_diam_m > 0.01:
		sc = clampf(eff_target_d / native_diam_m, 0.55, 1.8)
	mount.scale = Vector3(sc, sc, sc)

	var prop: Node3D = find_contains(mount, "Propeller")
	var shroud: MeshInstance3D = null
	var def_shroud_mat: Material = null
	var ms: Array[Node] = [mount]
	while not ms.is_empty():
		var mn: Node = ms.pop_back()
		if mn is MeshInstance3D and shroud == null:
			var mstr: String = String(mn.name)
			for hint in SHROUD_HINTS:
				if mstr.contains(hint):
					shroud = mn as MeshInstance3D
					if shroud.mesh != null and shroud.mesh.get_surface_count() > 0:
						def_shroud_mat = shroud.get_surface_override_material(0)
					break
		for c in mn.get_children():
			ms.append(c)

	# Wrap mount in a clean identity pod so caller can freely position/orient `pod` without overwriting scale
	var pod := Node3D.new()
	pod.name = "GLBThruster_%s" % (mdl if not mdl.is_empty() else "T200")
	pod.add_child(mount)

	return {
		"ok": true,
		"pod": pod,
		"propeller": prop,
		"shroud": shroud,
		"default_shroud_mat": def_shroud_mat,
		"flip_sign": 1.0,
		"native_diam_m": native_diam_m,
	}


static func _is_standalone_enclosure_node(node_name: String, include_electronics: bool) -> bool:
	if (
		node_name == "Tube4_Acrylic"
		or node_name == "Tube4_FrontDome"
		or node_name == "Tube4_DomeBezel"
		or node_name == "Tube4_Flange_Fwd"
		or node_name == "Tube4_Flange_Aft"
		or node_name == "Tube4_Liner_Fwd"
		or node_name == "Tube4_Liner_Aft"
		or node_name.begins_with("Tube4_ORing_")
	):
		return true
	if include_electronics:
		if (
			node_name.begins_with("Tray_")
			or node_name.begins_with("Pixhawk_")
			or node_name.begins_with("ESC_")
			or node_name.begins_with("PCB_")
			or node_name.begins_with("Heatsink_Fin_")
			or node_name.begins_with("StatusLED_")
			or node_name.begins_with("Cap_")
			or node_name.begins_with("GoldPin_")
			or node_name == "Internal_XT90"
		):
			return true
	return false


static func build_standalone_enclosure(
	target_length_m: float,
	target_diam_m: float,
	material_type: String = "acrylic",
	include_electronics: bool = true
) -> Dictionary:
	## Extracts the 4" Optical Acrylic / Aluminum Pressure Enclosure (and optional internal electronics tray)
	## from kobra6_mitras_std.glb, re-centers it around (0, 0.022, 0) -> Vector3.ZERO, remaps PBR materials,
	## and scales radial (X, Y) and axial (Z) dimensions to fit the target CAD enclosure.
	## Measured native geometry (kobra6_mitras_std.glb):
	##   - Tube4_Acrylic OD = 0.110 m (centered at Y = +0.022 m)
	##   - Full Tube4 assembly length (FrontDome -0.193 to Flange_Aft +0.158) = 0.351 m
	## Returns: { "ok": bool, "node": Node3D, "native_length_m": float, "native_diam_m": float }
	const NATIVE_DIAM_M: float = 0.110
	const NATIVE_LENGTH_M: float = 0.351
	const TUBE4_CENTER_OFFSET := Vector3(0.0, 0.022, 0.0)

	var wrapper: Node3D = _load_scene("res://assets/models/rovs/kobra6_mitras_std.glb")
	if wrapper == null:
		return {"ok": false, "node": null, "native_length_m": 0.0, "native_diam_m": 0.0}

	var kroot: Node3D = find_exact(wrapper, "KOBRA6_Root")
	if kroot == null:
		kroot = wrapper

	# Collect matching nodes + their transforms relative to KOBRA6_Root BEFORE detaching
	var kept_nodes: Array[Node3D] = []
	var kept_xforms: Array[Transform3D] = []
	var stack: Array[Node] = [kroot]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n != kroot and n is Node3D and _is_standalone_enclosure_node(String(n.name), include_electronics):
			kept_nodes.append(n as Node3D)
			kept_xforms.append(local_transform_in(n as Node3D, kroot))
			continue # keep node subtree intact without duplicating descendants
		for c in n.get_children():
			stack.append(c)

	if kept_nodes.is_empty():
		wrapper.free()
		return {"ok": false, "node": null, "native_length_m": 0.0, "native_diam_m": 0.0}

	var inner := Node3D.new()
	inner.name = "EnclosureOffset"
	inner.position = -TUBE4_CENTER_OFFSET

	for i in range(kept_nodes.size()):
		var kn: Node3D = kept_nodes[i]
		var kp: Node = kn.get_parent()
		if kp != null:
			kp.remove_child(kn)
		_clear_subtree_owner(kn)
		kn.transform = kept_xforms[i]
		inner.add_child(kn)

	# Immediately free the entire remaining hull/foam/thruster scene (zero leaks!)
	wrapper.free()

	remap_materials(inner, "bluerov2_std")

	var mtype: String = material_type.strip_edges().to_lower()
	var tube4 := find_exact(inner, "Tube4_Acrylic") as MeshInstance3D
	if tube4 != null and tube4.mesh != null and tube4.mesh.get_surface_count() > 0:
		if mtype == "aluminum" or mtype == "alu":
			var alu_m: Material = _get_remapped_material("AnodizedAlu_Titanium", "bluerov2_std", Color(0.76, 0.11, 0.14))
			tube4.set_surface_override_material(0, alu_m)
			tube4.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		else:
			var acr_m: Material = _get_remapped_material("OpticalAcrylic_PMMA", "bluerov2_std", Color(0.76, 0.11, 0.14))
			tube4.set_surface_override_material(0, acr_m)
			tube4.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var dome := find_exact(inner, "Tube4_FrontDome") as MeshInstance3D
	if dome != null:
		dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var radial_sc: float = clampf(target_diam_m / NATIVE_DIAM_M, 0.45, 2.2) if target_diam_m > 0.02 else 1.0
	var axial_sc: float = clampf(target_length_m / NATIVE_LENGTH_M, 0.45, 2.5) if target_length_m > 0.02 else 1.0

	var scale_pivot := Node3D.new()
	scale_pivot.name = "EnclosureScale"
	scale_pivot.scale = Vector3(radial_sc, radial_sc, axial_sc)
	scale_pivot.add_child(inner)

	var root := Node3D.new()
	root.name = "GLBEnclosure_%s" % ("aluminum" if (mtype == "aluminum" or mtype == "alu") else "acrylic")
	root.add_child(scale_pivot)

	return {
		"ok": true,
		"node": root,
		"native_length_m": NATIVE_LENGTH_M,
		"native_diam_m": NATIVE_DIAM_M,
	}

