class_name USVAssetLoader
extends RefCounted

## Native Godot 4.3 PackedScene loader for the 4 Blender 5.3 CAD-authored Surface Vessels (USV):
##   - degz_kemi_utras.glb   (Degz Kemi Utras — Deep-V Monohull + Dual CAD UTRAS + Toggleable LARS ROV Bay)
##   - degz_kemi_jet.glb     (Degz Kemi Jet   — Deep-V Monohull + Vectored Waterjet & Reverse Bucket + Toggleable LARS)
##   - degz_kemi_carrier.glb (Degz Kemi Carrier — Outrigger Pontoons + Heavy LARS ROV Bay + Dual Pontoon UTRAS)
##   - blueboat.glb          (BlueBoat Katamaran — Wave-Piercing Pontoons + 2x M200 Open Weedless Props + Slung ROV Bay)
##
## Architecture (mirrors ROVAssetLoader):
##   - Loads native Godot PackedScene (.glb imported via Godot) with runtime GLTFDocument fallback.
##   - Remaps 100% of Cycles procedural materials to calibrated Godot 4.3 PBR StandardMaterial3D instances
##     with full livery tinting (Degz Obsidian Black, Degz Orange, Tactical Red, Marine Yellow, Blue Robotics).
##   - Binds all live animations & sensors directly to Blender hierarchy nodes:
##       CamTurret_Pan / CamTurret_Tilt, AuxBowCam_Module, WinchCam_Anchor, SpotLED_*, VertLED_*,
##       M2_L_Propeller / M1_R_Propeller / Jet_Impeller, JetNozzle_Steer, Jet_ReverseBucket,
##       Carrier_LARS_Cradle, Carrier_Winch_Drum, Carrier_Cradle_Lock, Carrier_Tether_WinchPoint,
##       Cradle_LockStraps, GuideBeacon_*, Sensor_DVL_Pod, Sensor_Sonar_Pod.
##   - Keeps CradleAnchor & WinchAnchor as unscaled (1,1,1) children of vessel root so stowed ROVs
##     inherit exact world position with unit orthonormal scale!

const USVConfigScript := preload("res://scripts/core/usv_config.gd")

const VARIANT_TO_STEM: Dictionary = {
	"kemi_utras": "degz_kemi_utras",
	"kemi_jet": "degz_kemi_jet",
	"kemi_carrier": "degz_kemi_carrier",
	"blueboat": "blueboat",
}

const BASE_CAD_LENGTH_M: Dictionary = {
	"kemi_utras": 1.10,
	"kemi_jet": 1.10,
	"kemi_carrier": 1.10,
	"blueboat": 1.20,
}

static var _last_unmapped_materials: PackedStringArray = PackedStringArray()


static func has_builtin_glb(variant_id: String) -> bool:
	if not VARIANT_TO_STEM.has(variant_id):
		return false
	var path: String = "res://assets/models/usvs/%s.glb" % str(VARIANT_TO_STEM[variant_id])
	return ResourceLoader.exists(path) or FileAccess.file_exists(path)


static func get_glb_path(variant_id: String) -> String:
	var stem: String = str(VARIANT_TO_STEM.get(variant_id, "degz_kemi_utras"))
	return "res://assets/models/usvs/%s.glb" % stem


static func get_last_unmapped_materials() -> PackedStringArray:
	return _last_unmapped_materials


static func _load_scene_instance(path: String) -> Node3D:
	if ResourceLoader.exists(path):
		var loaded: Resource = ResourceLoader.load(path)
		if loaded is PackedScene:
			return (loaded as PackedScene).instantiate() as Node3D

	# Runtime GLTFDocument fallback (works even if .import hasn't been generated yet)
	if FileAccess.file_exists(path):
		var abs_path: String = ProjectSettings.globalize_path(path)
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		var err: Error = doc.append_from_file(abs_path, state)
		if err == OK:
			var gen_root: Node = doc.generate_scene(state)
			if gen_root is Node3D:
				return gen_root as Node3D
	return null


static func _strip_mat_suffix(mname: String) -> String:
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


static func _make_std(col: Color, met: float, rgh: float, coat: float = 0.0, coat_rgh: float = 0.10) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = met
	m.roughness = rgh
	if coat > 0.01:
		m.clearcoat_enabled = true
		m.clearcoat = coat
		m.clearcoat_roughness = coat_rgh
	return m


static func _get_remapped_material(
	mname_raw: String,
	variant_id: String,
	livery_id: String,
	livery_cols: Dictionary,
	led_bar_mat: StandardMaterial3D,
	recovery_beacon_mat: StandardMaterial3D,
	unmapped_out: PackedStringArray
) -> Material:
	var base_name: String = _strip_mat_suffix(mname_raw)
	var hull_col: Color = livery_cols.get("hull", Color(0.045, 0.050, 0.058)) as Color
	var accent_col: Color = livery_cols.get("accent", Color(0.95, 0.36, 0.06)) as Color
	var is_black_livery: bool = (livery_id == "degz_black")

	# Per-instance dynamic emissive materials (never cached globally so each vessel toggles independently)
	if base_name == "LED_LumenWhite":
		return led_bar_mat
	if base_name == "LED_RecoveryGreen":
		return recovery_beacon_mat

	# Livery-aware hull & pontoon materials
	if base_name.begins_with("Kemi_Hull"):
		var c_h: Color = Color(0.042, 0.048, 0.058) if is_black_livery else hull_col
		var m_h := _make_std(c_h, 0.04 if is_black_livery else 0.02, 0.19 if is_black_livery else 0.22, 0.78, 0.055)
		m_h.cull_mode = BaseMaterial3D.CULL_DISABLED
		return m_h

	if base_name.begins_with("Kemi_Hatch"):
		return _make_std(Color(0.052, 0.058, 0.068), 0.04, 0.17, 0.80, 0.045)

	if base_name == "BlueBoat_Pontoon":
		var c_b: Color = Color(0.11, 0.44, 0.84) if livery_id == "blue_robotics" else (Color(0.05, 0.056, 0.066) if is_black_livery else hull_col)
		var m_b := _make_std(c_b, 0.02, 0.24, 0.52, 0.10)
		m_b.cull_mode = BaseMaterial3D.CULL_DISABLED
		return m_b

	if base_name == "BlueBoat_Accent":
		var c_a: Color = Color(0.92, 0.95, 0.98) if livery_id == "blue_robotics" else accent_col
		return _make_std(c_a, 0.05, 0.28, 0.25)

	if base_name == "LockStrap_HiVis":
		var c_s: Color = Color(0.98, 0.36, 0.06) if livery_id == "marine_yellow" else Color(0.96, 0.80, 0.10)
		return _make_std(c_s, 0.00, 0.56, 0.08)

	var m: Material = null
	match base_name:
		"Kemi_Deck_SatinBlack":
			m = _make_std(Color(0.085, 0.095, 0.110), 0.03, 0.40, 0.22, 0.16)
		"Kemi_Arch_BrushedSS316", "BlueBoat_BrushedAlu":
			m = PBRMaterials.get_brushed_metal(Color(0.80, 0.83, 0.86), 0.92, 0.24, 5.0)
		"Kemi_Waterjet_POMBlack":
			m = _make_std(Color(0.10, 0.11, 0.13), 0.08, 0.26, 0.36, 0.12)
		"BlueBoat_Hatch":
			m = _make_std(Color(0.135, 0.150, 0.170), 0.05, 0.34, 0.24, 0.14)
		"SolarPanel_Marine":
			m = _make_std(Color(0.06, 0.15, 0.34), 0.36, 0.14, 0.82, 0.05)
		"M200_Prop_Black":
			m = _make_std(Color(0.11, 0.12, 0.14), 0.06, 0.34, 0.22, 0.16)
		"MarineRadome_White":
			m = _make_std(Color(0.92, 0.94, 0.96), 0.02, 0.20, 0.52, 0.10)
		"Tether_YellowCoiled", "Tether_YellowLine":
			m = _make_std(Color(0.95, 0.76, 0.09), 0.02, 0.42, 0.16, 0.18)
		"CarbonFiber_2x2":
			m = PBRMaterials.get_carbon_fiber(Color(0.19, 0.20, 0.22), 6.0)
		"AnodizedAlu_Gunmetal":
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
		"Copper_Heatsink":
			m = _make_std(Color(0.906, 0.634, 0.485), 0.95, 0.22)
		"Gold_Contact":
			m = _make_std(Color(0.931, 0.798, 0.437), 0.97, 0.18)
		"MarineBrass_C360":
			m = _make_std(Color(0.896, 0.761, 0.410), 0.94, 0.22)
		"PiezoCeramic_Copper":
			m = _make_std(Color(0.821, 0.618, 0.437), 0.68, 0.26, 0.32)
		"Utras_PA11_Charcoal":
			m = _make_std(Color(0.209, 0.218, 0.232), 0.02, 0.42, 0.14)
		"Utras_M5_Gunmetal":
			m = _make_std(Color(0.243, 0.253, 0.267), 0.90, 0.26)
		"Utras_AluArm_Red":
			m = _make_std(Color(0.748, 0.206, 0.215), 0.88, 0.28)
		"Utras_Prop_Red":
			m = _make_std(Color(0.76, 0.18, 0.13), 0.02, 0.28, 0.30)
		"Rubber_EPDM":
			m = _make_std(Color(0.135, 0.145, 0.155), 0.00, 0.72)
		"NylonWebbing_Black":
			m = _make_std(Color(0.13, 0.14, 0.16), 0.00, 0.78)
		"Acrylic_Clear", "OpticalAcrylic_PMMA":
			m = PBRMaterials.get_acrylic_glass()
		"Lens_DarkGlass", "OpticalLens_AR":
			m = _make_std(Color(0.12, 0.28, 0.32), 0.28, 0.04, 1.00, 0.03)
		"LED_PortRed", "LED_NavRed":
			m = PBRMaterials.get_emissive_led(Color(0.96, 0.14, 0.14), 2.2)
		"LED_StbdGreen", "LED_NavGreen":
			m = PBRMaterials.get_emissive_led(Color(0.12, 0.95, 0.42), 2.2)
		"LED_NavWhite":
			m = PBRMaterials.get_emissive_led(Color(0.96, 0.98, 1.0), 2.0)
		"LED_Amber":
			m = PBRMaterials.get_emissive_led(Color(1.0, 0.68, 0.10), 1.8)
		"LED_TelemetryCyan":
			m = PBRMaterials.get_emissive_led(Color(0.18, 0.92, 1.0), 2.0)
		_:
			if not unmapped_out.has(base_name) and not base_name.is_empty():
				unmapped_out.append(base_name)
			m = _make_std(Color(0.28, 0.30, 0.34), 0.20, 0.45)

	return m


static func _remap_tree_materials(
	node: Node,
	variant_id: String,
	livery_id: String,
	livery_cols: Dictionary,
	led_bar_mat: StandardMaterial3D,
	recovery_beacon_mat: StandardMaterial3D,
	unmapped_out: PackedStringArray
) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var mesh: Mesh = mi.mesh
		if mesh != null:
			var nm_low: String = String(mi.name).to_lower()
			var is_acrylic_tube: bool = nm_low.contains("acrylic") or nm_low.contains("_glass")
			if is_acrylic_tube:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			for si in range(mesh.get_surface_count()):
				var orig_mat: Material = mi.get_active_material(si)
				var mname: String = String(orig_mat.resource_name) if orig_mat != null else ""
				if mname.is_empty() and mesh.surface_get_material(si) != null:
					mname = String(mesh.surface_get_material(si).resource_name)
				var mapped: Material = _get_remapped_material(
					mname, variant_id, livery_id, livery_cols, led_bar_mat, recovery_beacon_mat, unmapped_out
				)
				if mapped != null:
					mi.set_surface_override_material(si, mapped)
	for c in node.get_children():
		_remap_tree_materials(c, variant_id, livery_id, livery_cols, led_bar_mat, recovery_beacon_mat, unmapped_out)


static func _find_exact(root: Node, target_name: String) -> Node3D:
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


static func _find_prefix(root: Node, prefix: String) -> Node3D:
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


static func _find_all_prefix(root: Node, prefix: String) -> Array[Node3D]:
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


static func _local_transform_in(node: Node3D, ancestor: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != ancestor:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


static func build_from_glb(cfg) -> Dictionary:
	var vid: String = str(cfg.variant_id) if cfg != null else "kemi_utras"
	if not VARIANT_TO_STEM.has(vid):
		vid = "kemi_utras"
	var glb_path: String = get_glb_path(vid)
	var glb_inst: Node3D = _load_scene_instance(glb_path)
	if glb_inst == null:
		return {}

	var root := Node3D.new()
	root.name = "USV_GLB_%s" % vid
	root.set_meta("uses_blender_glb", true)
	root.set_meta("glb_path", glb_path)

	# Compute uniform operational scale from Blender base CAD length to USVConfig.length_m
	var base_len: float = float(BASE_CAD_LENGTH_M.get(vid, 1.10))
	var target_len: float = clampf(float(cfg.length_m), 1.0, 2.20) if cfg != null else base_len
	# Kemi Carrier shares the 1.10 m main hull (+ extended stern cradle) -> scale proportionally ~1.35x
	var scale_f: float = clampf(target_len / base_len, 1.0, 1.42)
	if vid == "kemi_carrier":
		scale_f = clampf(1.48 / 1.10, 1.25, 1.40) # Keeps 1.48m main hull + 1.33m outrigger beam + 2.1m overall w/ cradle

	var model_pivot := Node3D.new()
	model_pivot.name = "BlenderGLBPivot"
	model_pivot.scale = Vector3.ONE * scale_f
	root.add_child(model_pivot)
	model_pivot.add_child(glb_inst)

	var livery_id: String = str(cfg.livery_id) if cfg != null else ("blue_robotics" if vid == "blueboat" else "degz_black")
	var cols: Dictionary = USVConfigScript.get_livery_colors(livery_id)

	# Dedicated per-instance dynamic emissive materials
	var led_bar_mat := StandardMaterial3D.new()
	led_bar_mat.albedo_color = Color(0.90, 0.96, 1.0)
	led_bar_mat.emission_enabled = true
	led_bar_mat.emission = Color(0.94, 0.98, 1.0)
	led_bar_mat.emission_energy_multiplier = 0.25
	led_bar_mat.roughness = 0.12

	var recovery_beacon_mat := StandardMaterial3D.new()
	recovery_beacon_mat.albedo_color = Color(0.14, 0.96, 0.46)
	recovery_beacon_mat.emission_enabled = true
	recovery_beacon_mat.emission = Color(0.14, 1.0, 0.48)
	recovery_beacon_mat.emission_energy_multiplier = 0.85
	recovery_beacon_mat.roughness = 0.16

	var unmapped := PackedStringArray()
	_remap_tree_materials(glb_inst, vid, livery_id, cols, led_bar_mat, recovery_beacon_mat, unmapped)
	_last_unmapped_materials = unmapped

	# --- 1) Modular Visibility Toggles (ROV Carrier Cradle, Bow Camera, DVL, Sonar) ---
	var carry_rov: bool = bool(cfg.carry_rov_enabled) if (cfg != null and cfg.get("carry_rov_enabled") != null) else true
	var has_bow_cam: bool = bool(cfg.has_bow_camera) if cfg != null else true
	var has_dvl: bool = bool(cfg.has_dvl) if cfg != null else true
	var has_sonar: bool = bool(cfg.has_sonar) if cfg != null else true

	var lars_cradle: Node3D = _find_prefix(glb_inst, "Carrier_LARS_Cradle")
	if lars_cradle != null:
		lars_cradle.visible = carry_rov

	var cradle_straps: Node3D = _find_prefix(glb_inst, "Cradle_LockStraps")
	if cradle_straps != null:
		cradle_straps.visible = carry_rov

	var bow_cam_pod: Node3D = _find_prefix(glb_inst, "AuxBowCam_Module")
	if bow_cam_pod != null:
		bow_cam_pod.visible = has_bow_cam

	var dvl_pod: Node3D = _find_prefix(glb_inst, "Sensor_DVL_Pod")
	if dvl_pod != null:
		dvl_pod.visible = has_dvl

	var sonar_pod: Node3D = _find_prefix(glb_inst, "Sensor_Sonar_Pod")
	if sonar_pod != null:
		sonar_pod.visible = has_sonar

	# --- 2) Mast Pan/Tilt 300-deg Camera Turret + Live Mast FPV Camera3D ---
	var mast_pan_node: Node3D = _find_prefix(glb_inst, "CamTurret_Pan")
	var mast_tilt_node: Node3D = _find_prefix(glb_inst, "CamTurret_Tilt")
	if mast_pan_node == null:
		mast_pan_node = Node3D.new()
		mast_pan_node.name = "FallbackMastPan"
		mast_pan_node.position = Vector3(0.0, 0.44, 0.30)
		root.add_child(mast_pan_node)
	if mast_tilt_node == null:
		mast_tilt_node = Node3D.new()
		mast_tilt_node.name = "FallbackMastTilt"
		mast_pan_node.add_child(mast_tilt_node)

	var mast_cam := Camera3D.new()
	mast_cam.name = "MastFPVCamera"
	mast_cam.fov = 72.0
	mast_cam.near = 0.04
	mast_cam.far = 900.0
	# Position cleanly just ahead of turret glass so acrylic barrel never occludes FPV view
	mast_cam.position = Vector3(0.0, 0.0, -0.042)
	mast_cam.scale = Vector3.ONE / scale_f
	mast_tilt_node.add_child(mast_cam)

	# --- 3) Detachable Fixed Bow Camera3D ---
	var bow_cam := Camera3D.new()
	bow_cam.name = "BowFixedCamera"
	bow_cam.fov = 108.0
	bow_cam.near = 0.03
	bow_cam.far = 900.0
	if bow_cam_pod != null:
		bow_cam.position = Vector3(0.0, 0.004, -0.024)
		bow_cam.scale = Vector3.ONE / scale_f
		bow_cam_pod.add_child(bow_cam)
	else:
		bow_cam.position = Vector3(0.0, 0.20, -target_len * 0.48)
		bow_cam.rotation_degrees = Vector3(-6.0, 0.0, 0.0)
		root.add_child(bow_cam)

	# --- 4) Aft-Facing Stern Winch Deck Camera3D (4th USV Camera: 'Kıç Vinç') ---
	var winch_cam := Camera3D.new()
	winch_cam.name = "WinchDeckCamera"
	winch_cam.fov = 82.0
	winch_cam.near = 0.04
	winch_cam.far = 900.0
	var winch_cam_anchor: Node3D = _find_prefix(glb_inst, "WinchCam_Anchor")
	if winch_cam_anchor != null:
		# Place unscaled camera at exact world position of Blender WinchCam_Anchor aiming aft-down (-28 deg)
		var wc_xf: Transform3D = _local_transform_in(winch_cam_anchor, root)
		winch_cam.position = wc_xf.origin
		# Camera looks aft (+Z) and downward (-28 deg pitch) with upright +Y
		winch_cam.basis = Basis.looking_at(Vector3(0.0, -0.47, 0.883).normalized(), Vector3.UP)
		root.add_child(winch_cam)
	else:
		winch_cam.position = Vector3(0.0, 0.52, 0.45)
		winch_cam.basis = Basis.looking_at(Vector3(0.0, -0.47, 0.883).normalized(), Vector3.UP)
		root.add_child(winch_cam)

	# --- 5) Live Front LED SpotLights mounted at Blender SpotLED_Port & SpotLED_Stbd ---
	var led_lights: Array[Light3D] = []
	for spot_name in ["SpotLED_Port", "SpotLED_Stbd"]:
		var sp_node: Node3D = _find_prefix(glb_inst, spot_name)
		var spot := SpotLight3D.new()
		spot.name = "%s_Light" % spot_name
		spot.light_color = Color(0.95, 0.98, 1.0)
		spot.light_energy = 0.0
		spot.spot_range = 42.0
		spot.spot_angle = 44.0
		spot.spot_attenuation = 0.82
		spot.shadow_enabled = false
		if sp_node != null:
			var sp_xf: Transform3D = _local_transform_in(sp_node, root)
			spot.position = sp_xf.origin + Vector3(0.0, 0.0, -0.05)
		else:
			spot.position = Vector3(-0.14 if spot_name.ends_with("Port") else 0.14, 0.48, 0.42)
		spot.rotation_degrees = Vector3(-5.0, 0.0, 0.0)
		root.add_child(spot)
		led_lights.append(spot)

	# --- 6) Propulsion Moving Parts (Port/Stbd Props OR Waterjet Impeller + Nozzle + Bucket) ---
	var prop_nodes: Array[Node3D] = []
	var prop_port: Node3D = _find_prefix(glb_inst, "M2_L_Propeller")
	var prop_stbd: Node3D = _find_prefix(glb_inst, "M1_R_Propeller")
	var jet_imp: Node3D = _find_prefix(glb_inst, "Jet_Impeller")
	if prop_port != null:
		prop_nodes.append(prop_port)
	if prop_stbd != null:
		prop_nodes.append(prop_stbd)
	if prop_nodes.is_empty() and jet_imp != null:
		prop_nodes.append(jet_imp)

	var nozzle_node: Node3D = _find_prefix(glb_inst, "JetNozzle_Steer")
	var bucket_node: Node3D = _find_prefix(glb_inst, "Jet_ReverseBucket")
	if bucket_node != null:
		# Preserve Blender stowed rest pitch (-42 deg) so forward thrust leaves jet clear!
		bucket_node.set_meta("rest_rot_x_deg", bucket_node.rotation_degrees.x)

	# --- 7) Winch Drum, Unscaled CradleAnchor & WinchAnchor, Recovery Guide Beacons ---
	var winch_drum: Node3D = _find_prefix(glb_inst, "Carrier_Winch_Drum")

	# IMPORTANT: Create unscaled (1,1,1) anchor children directly on `root` so stowed ROVs
	# inherit exact world position without inheriting `scale_f`!
	var cradle_anchor := Node3D.new()
	cradle_anchor.name = "CradleAnchor"
	var bl_cradle: Node3D = _find_prefix(glb_inst, "Carrier_Cradle_Lock")
	if bl_cradle != null:
		cradle_anchor.position = _local_transform_in(bl_cradle, root).origin
	elif cfg != null and cfg.rov_carrier_bay is Dictionary:
		cradle_anchor.position = cfg.rov_carrier_bay.get("cradle_local", Vector3(0.0, 0.24, 1.05)) as Vector3
	else:
		cradle_anchor.position = Vector3(0.0, 0.24, 1.05)
	root.add_child(cradle_anchor)

	var winch_anchor := Node3D.new()
	winch_anchor.name = "WinchAnchor"
	var bl_winch: Node3D = _find_prefix(glb_inst, "Carrier_Tether_WinchPoint")
	if bl_winch != null:
		winch_anchor.position = _local_transform_in(bl_winch, root).origin
	elif cfg != null and cfg.rov_carrier_bay is Dictionary:
		winch_anchor.position = cfg.rov_carrier_bay.get("winch_local", Vector3(0.0, 0.44, 1.16)) as Vector3
	else:
		winch_anchor.position = Vector3(0.0, 0.44, 1.16)
	root.add_child(winch_anchor)

	var recovery_beacon_nodes: Array[Node3D] = _find_all_prefix(glb_inst, "GuideBeacon")

	return {
		"root": root,
		"mast_pan_node": mast_pan_node,
		"mast_tilt_node": mast_tilt_node,
		"mast_cam": mast_cam,
		"bow_cam": bow_cam,
		"bow_cam_pod": bow_cam_pod,
		"winch_cam": winch_cam,
		"cradle_straps": cradle_straps,
		"lars_cradle": lars_cradle,
		"dvl_pod": dvl_pod,
		"sonar_pod": sonar_pod,
		"prop_nodes": prop_nodes,
		"nozzle_node": nozzle_node,
		"bucket_node": bucket_node,
		"led_lights": led_lights,
		"led_bar_mat": led_bar_mat,
		"winch_drum": winch_drum,
		"recovery_beacon_nodes": recovery_beacon_nodes,
		"recovery_beacon_mat": recovery_beacon_mat,
		"cradle_anchor": cradle_anchor,
		"winch_anchor": winch_anchor,
		"uses_blender_glb": true,
		"unmapped_materials": unmapped,
	}
