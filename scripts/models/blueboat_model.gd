class_name BlueBoatModel
extends RefCounted

## Detailed procedural PBR 3D model builder for the BlueBoat Catamaran (1.56 x 1.12 x 0.54 m).
## Features twin wave-piercing pontoons (scaled to beam_m), brushed aluminum twin forward crossbars,
## central waterproof payload/electronics bridge with solar telemetry panel, 180-deg Pan/Tilt Mast
## FPV Gimbal, aft-facing Winch Deck Camera, detachable bow camera, 3000 lm front LED bar,
## recessed stern ROV cradle tray with V-chock rails, tie-down eyes, toggleable twin tactical
## locking straps, swept stern winch gantry, and 2x M200 open weedless stern propellers
## (STRICT RULE: BlueBoat is NEVER waterjet!).
## Matches DegzKemiModel.build_vessel(cfg) return dictionary contract identically.

const USVConfigScript := preload("res://scripts/core/usv_config.gd")
const USVAssetLoaderScript := preload("res://scripts/models/usv_asset_loader.gd")

static var _pontoon_mesh_cache: Dictionary = {}


static func build_vessel(cfg) -> Dictionary:
	if USVAssetLoaderScript.has_builtin_glb("blueboat"):
		var glb_built: Dictionary = USVAssetLoaderScript.build_from_glb(cfg)
		if not glb_built.is_empty():
			return glb_built
	return _build_vessel_procedural(cfg)


static func _build_vessel_procedural(cfg) -> Dictionary:
	var root := Node3D.new()
	root.name = "BlueBoat_Catamaran"

	var hull_len: float = clampf(float(cfg.length_m), 1.0, 2.20) if cfg != null else 1.56
	var beam: float = clampf(float(cfg.beam_m), 0.78, 1.60) if cfg != null else 1.12
	var height_m: float = clampf(float(cfg.height_m), 0.42, 0.85) if cfg != null else 0.54
	var pontoon_w: float = clampf(beam * 0.215, 0.19, 0.28)
	var pontoon_h: float = clampf(height_m * 0.48, 0.21, 0.30)
	var pontoon_x: float = beam * 0.5 - pontoon_w * 0.5
	var half_l: float = hull_len * 0.5
	var pontoon_top_y: float = pontoon_h * 0.5 - 0.012
	var pontoon_bot_y: float = -pontoon_h * 0.5 - 0.012

	var cradle_local: Vector3 = Vector3(0.0, 0.115, 0.32)
	var winch_local: Vector3 = Vector3(0.0, 0.30, 0.74)
	if cfg != null and cfg.rov_carrier_bay is Dictionary:
		cradle_local = cfg.rov_carrier_bay.get("cradle_local", cradle_local) as Vector3
		winch_local = cfg.rov_carrier_bay.get("winch_local", winch_local) as Vector3

	var livery_id: String = str(cfg.livery_id) if cfg != null else "blue_robotics"
	var cols: Dictionary = USVConfigScript.get_livery_colors(livery_id)
	var col_hull: Color = cols["hull"] as Color
	var col_deck: Color = cols["deck"] as Color
	var col_accent: Color = cols["accent"] as Color
	var col_trim: Color = cols["trim"] as Color
	var col_bottom: Color = cols["bottom"] as Color

	var mat_hull: StandardMaterial3D = PBRMaterials.get_syntactic_foam(col_hull, 3.4).duplicate() as StandardMaterial3D
	mat_hull.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mat_deck: StandardMaterial3D = PBRMaterials.get_syntactic_foam(col_deck, 4.0)
	var mat_carbon: StandardMaterial3D = PBRMaterials.get_carbon_fiber(Color(0.11, 0.13, 0.15), 5.0)
	var mat_rubrail: StandardMaterial3D = PBRMaterials.get_carbon_fiber(Color(0.06, 0.07, 0.08), 7.0)
	var mat_bottom: StandardMaterial3D = PBRMaterials.get_carbon_fiber(col_bottom, 4.0)
	var mat_alu: StandardMaterial3D = PBRMaterials.get_brushed_metal(Color(0.72, 0.76, 0.80), 0.88, 0.22, 4.0)
	var mat_dark_steel: StandardMaterial3D = PBRMaterials.get_brushed_metal(Color(0.17, 0.19, 0.21), 0.82, 0.30, 4.0)
	var mat_accent: StandardMaterial3D = PBRMaterials.get_syntactic_foam(col_accent, 4.2)
	var mat_trim: StandardMaterial3D = PBRMaterials.get_syntactic_foam(col_trim, 4.2)
	var mat_solar: StandardMaterial3D = PBRMaterials.get_brushed_metal(Color(0.07, 0.12, 0.22), 0.35, 0.18, 8.0)
	var mat_glass: StandardMaterial3D = PBRMaterials.get_acrylic_glass()
	var mat_nav_red: StandardMaterial3D = PBRMaterials.get_emissive_led(Color(0.98, 0.14, 0.14), 2.4)
	var mat_nav_green: StandardMaterial3D = PBRMaterials.get_emissive_led(Color(0.12, 0.96, 0.34), 2.4)
	var mat_nav_white: StandardMaterial3D = PBRMaterials.get_emissive_led(Color(0.96, 0.98, 1.0), 2.0)
	var mat_cable: StandardMaterial3D = PBRMaterials.get_syntactic_foam(Color(0.96, 0.78, 0.08), 8.0)
	var strap_col: Color = Color(0.98, 0.34, 0.05) if livery_id == "marine_yellow" else Color(0.98, 0.84, 0.08)
	var mat_strap: StandardMaterial3D = PBRMaterials.get_syntactic_foam(strap_col, 6.0)

	var led_bar_mat := StandardMaterial3D.new()
	led_bar_mat.albedo_color = Color(0.88, 0.94, 1.0)
	led_bar_mat.emission_enabled = true
	led_bar_mat.emission = Color(0.92, 0.97, 1.0)
	led_bar_mat.emission_energy_multiplier = 0.25
	led_bar_mat.roughness = 0.12

	var recovery_beacon_mat := StandardMaterial3D.new()
	recovery_beacon_mat.albedo_color = Color(0.14, 0.95, 0.45)
	recovery_beacon_mat.emission_enabled = true
	recovery_beacon_mat.emission = Color(0.14, 1.0, 0.48)
	recovery_beacon_mat.emission_energy_multiplier = 0.8
	recovery_beacon_mat.roughness = 0.18

	# 1) Twin Tapered Wave-Piercing Catamaran Pontoons
	var pontoon_mesh: ArrayMesh = _build_catamaran_pontoon(hull_len, pontoon_w, pontoon_h)
	for side in [-1.0, 1.0]:
		var px: float = side * pontoon_x
		var p_mi := MeshInstance3D.new()
		p_mi.name = "Pontoon_%s" % ("Stbd" if side > 0.0 else "Port")
		p_mi.mesh = pontoon_mesh
		p_mi.position = Vector3(px, -0.012, 0.0)
		p_mi.material_override = mat_hull
		root.add_child(p_mi)

		# Waterproof top access hatch lid on each pontoon (battery bays)
		var hatch := MeshInstance3D.new()
		hatch.mesh = ProceduralMeshes.build_beveled_fairing(pontoon_w * 0.70, 0.024, hull_len * 0.48, 0.009)
		hatch.position = Vector3(px, pontoon_top_y + 0.008, -0.02)
		hatch.material_override = mat_deck
		root.add_child(hatch)

		# Side accent stripe + keel rub strip
		_add_box(root, Vector3(0.008, 0.024, hull_len * 0.64), Vector3(px + side * (pontoon_w * 0.49), 0.028, 0.02), mat_accent)
		_add_box(root, Vector3(0.036, 0.016, hull_len * 0.74), Vector3(px, pontoon_bot_y - 0.004, 0.04), mat_bottom)

		# Anodized grab handles near bow & stern
		_add_cyl(root, 0.007, 0.18, Vector3(px, pontoon_top_y + 0.030, -half_l * 0.56), Vector3(90.0, 0.0, 0.0), mat_alu, 8)
		_add_cyl(root, 0.007, 0.18, Vector3(px, pontoon_top_y + 0.030, half_l * 0.60), Vector3(90.0, 0.0, 0.0), mat_alu, 8)

	# 2) Brushed Aluminum Twin Forward Crossbars + Central Waterproof Electronics & Payload Bridge
	var span_w: float = pontoon_x * 2.0 + pontoon_w * 0.70
	var bar_fwd_z: float = -half_l * 0.56
	var bar_mid_z: float = minf(cradle_local.z - 0.34, -0.04)
	var bar_y: float = pontoon_top_y + 0.024
	for cz in [bar_fwd_z, bar_mid_z]:
		_add_cyl(root, 0.020, span_w, Vector3(0.0, bar_y, cz), Vector3(0.0, 0.0, 90.0), mat_alu, 16)
		for side in [-1.0, 1.0]:
			_add_box(root, Vector3(0.068, 0.042, 0.066), Vector3(side * pontoon_x, bar_y - 0.012, cz), mat_dark_steel)

	# Central payload bridge deck suspended cleanly forward of the stern ROV cradle bay
	var bridge_z: float = (bar_fwd_z + bar_mid_z) * 0.5
	var bridge_len: float = maxf(0.46, absf(bar_mid_z - bar_fwd_z) + 0.18)
	var bridge_w: float = clampf(pontoon_x * 1.24, 0.44, 0.62)
	var bridge := MeshInstance3D.new()
	bridge.name = "CentralPayloadDeck"
	bridge.mesh = ProceduralMeshes.build_beveled_fairing(bridge_w, 0.056, bridge_len, 0.016)
	bridge.position = Vector3(0.0, bar_y + 0.020, bridge_z)
	bridge.material_override = mat_deck
	root.add_child(bridge)

	# Central electronics housing pod + flush solar telemetry panel + sonar well underneath
	_add_box(root, Vector3(bridge_w * 0.68, 0.046, bridge_len * 0.58), Vector3(0.0, bar_y + 0.058, bridge_z), mat_carbon)
	_add_box(root, Vector3(bridge_w * 0.58, 0.009, bridge_len * 0.50), Vector3(0.0, bar_y + 0.084, bridge_z), mat_solar)
	_add_cyl(root, 0.046, 0.052, Vector3(0.0, bar_y - 0.028, bridge_z - 0.04), Vector3.ZERO, mat_dark_steel, 16)

	# 3) Front LED Lightbar + Navigation Lights
	var led_lights: Array[Light3D] = []
	var led_housing := Node3D.new()
	led_housing.name = "FrontLEDBar"
	led_housing.position = Vector3(0.0, bar_y + 0.056, bridge_z - bridge_len * 0.50 - 0.02)
	root.add_child(led_housing)

	_add_box(led_housing, Vector3(0.22, 0.032, 0.040), Vector3.ZERO, mat_dark_steel)
	for li in range(4):
		var lx: float = lerpf(-0.074, 0.074, float(li) / 3.0)
		_add_cyl(led_housing, 0.012, 0.008, Vector3(lx, 0.0, -0.020), Vector3(90.0, 0.0, 0.0), led_bar_mat, 12)

	var spot := SpotLight3D.new()
	spot.name = "BowLightbarSpot"
	spot.position = Vector3(0.0, 0.0, -0.028)
	spot.rotation_degrees = Vector3(-4.0, 0.0, 0.0)
	spot.light_color = Color(0.95, 0.98, 1.0)
	spot.light_energy = 5.2
	spot.spot_range = 40.0
	spot.spot_angle = 52.0
	spot.spot_attenuation = 1.35
	spot.visible = false
	led_housing.add_child(spot)
	led_lights.append(spot)
	if cfg != null and not bool(cfg.has_led_bar):
		led_housing.visible = false

	# Nav Lights on pontoon shoulders + stern mast
	_add_sphere(root, 0.015, Vector3(-pontoon_x, pontoon_top_y + 0.024, -half_l * 0.74), mat_nav_red, 10)
	_add_sphere(root, 0.015, Vector3(pontoon_x, pontoon_top_y + 0.024, -half_l * 0.74), mat_nav_green, 10)
	_add_cyl(root, 0.007, 0.14, Vector3(0.0, winch_local.y + 0.095, winch_local.z - 0.04), Vector3.ZERO, mat_alu, 8)
	_add_sphere(root, 0.015, Vector3(0.0, winch_local.y + 0.17, winch_local.z - 0.04), mat_nav_white, 10)

	# 4) Top Mast FPV Gimbal Turret + Aft Winch Deck Camera + GPS Puck + RF Antennas
	var mast_z: float = bridge_z + 0.04
	var mast_h: float = clampf(height_m - bar_y - 0.12, 0.22, 0.34)
	var mast_arch := Node3D.new()
	mast_arch.name = "MastArch"
	mast_arch.position = Vector3(0.0, bar_y + 0.056, mast_z)
	root.add_child(mast_arch)

	var leg_x: float = clampf(bridge_w * 0.26, 0.11, 0.16)
	for side in [-1.0, 1.0]:
		var leg := _add_cyl(mast_arch, 0.013, mast_h, Vector3(side * leg_x, mast_h * 0.48, 0.0), Vector3(0.0, 0.0, side * 16.0), mat_alu, 12)
		leg.name = "MastLeg"
	_add_box(mast_arch, Vector3(leg_x * 1.95, 0.020, 0.070), Vector3(0.0, mast_h * 0.90, 0.0), mat_dark_steel)
	_add_cyl(mast_arch, 0.064, 0.020, Vector3(0.0, mast_h, 0.0), Vector3.ZERO, mat_dark_steel, 16)
	# GPS puck & twin telemetry whips
	_add_cyl(mast_arch, 0.030, 0.016, Vector3(-leg_x * 0.95, mast_h - 0.012, 0.035), Vector3.ZERO, mat_deck, 14)
	_add_cyl(mast_arch, 0.0045, 0.22, Vector3(leg_x * 0.95, mast_h + 0.075, 0.035), Vector3.ZERO, mat_carbon, 8)

	# Dedicated Aft-Facing Winch & Deck Observation Camera (-28 deg pitch over stern cradle & drop zone)
	var winch_cam_pod := Node3D.new()
	winch_cam_pod.name = "WinchCamPod"
	winch_cam_pod.position = Vector3(0.0, bar_y + 0.056 + mast_h * 0.85, mast_z + 0.064)
	var aft_down_dir := Vector3(0.0, -sin(deg_to_rad(28.0)), cos(deg_to_rad(28.0))).normalized()
	winch_cam_pod.transform.basis = Basis.looking_at(aft_down_dir, Vector3.UP)
	root.add_child(winch_cam_pod)

	_add_box(winch_cam_pod, Vector3(0.052, 0.036, 0.046), Vector3(0.0, 0.0, 0.012), mat_dark_steel)
	_add_cyl(winch_cam_pod, 0.014, 0.018, Vector3(0.0, 0.0, -0.018), Vector3(90.0, 0.0, 0.0), mat_alu, 14)
	_add_sphere(winch_cam_pod, 0.013, Vector3(0.0, 0.0, -0.026), mat_glass, 12)

	var winch_cam := Camera3D.new()
	winch_cam.name = "WinchDeckCamera"
	winch_cam.position = Vector3(0.0, 0.0, -0.038)
	winch_cam.fov = 84.0
	winch_cam.near = 0.04
	winch_cam.far = 650.0
	winch_cam_pod.add_child(winch_cam)

	var mast_pan_node := Node3D.new()
	mast_pan_node.name = "MastPanNode"
	mast_pan_node.position = Vector3(0.0, bar_y + 0.070 + mast_h, mast_z)
	root.add_child(mast_pan_node)

	_add_cyl(mast_pan_node, 0.044, 0.018, Vector3(0.0, 0.005, 0.0), Vector3.ZERO, mat_alu, 16)
	for side in [-1.0, 1.0]:
		_add_box(mast_pan_node, Vector3(0.012, 0.056, 0.028), Vector3(side * 0.043, 0.030, 0.0), mat_dark_steel)

	var mast_tilt_node := Node3D.new()
	mast_tilt_node.name = "MastTiltNode"
	mast_tilt_node.position = Vector3(0.0, 0.042, 0.0)
	mast_pan_node.add_child(mast_tilt_node)

	_add_box(mast_tilt_node, Vector3(0.068, 0.054, 0.072), Vector3(0.0, 0.0, 0.006), mat_dark_steel)
	_add_cyl(mast_tilt_node, 0.024, 0.026, Vector3(0.0, 0.0, -0.034), Vector3(90.0, 0.0, 0.0), mat_alu, 16)
	_add_sphere(mast_tilt_node, 0.023, Vector3(0.0, 0.0, -0.044), mat_glass, 14)

	var mast_cam := Camera3D.new()
	mast_cam.name = "MastFPVCamera"
	mast_cam.position = Vector3(0.0, 0.0, -0.062)
	mast_cam.fov = 88.0
	mast_cam.near = 0.05
	mast_cam.far = 650.0
	mast_tilt_node.add_child(mast_cam)

	# 5) Optional Bow / Observation Camera Pod
	var bow_cam_pod := Node3D.new()
	bow_cam_pod.name = "BowFixedCamPod"
	bow_cam_pod.position = Vector3(0.0, bar_y + 0.012, bridge_z - bridge_len * 0.54 - 0.04)
	bow_cam_pod.rotation_degrees = Vector3(-8.0, 0.0, 0.0)
	bow_cam_pod.visible = bool(cfg.has_bow_camera) if cfg != null else true
	root.add_child(bow_cam_pod)

	_add_box(bow_cam_pod, Vector3(0.054, 0.038, 0.056), Vector3(0.0, 0.0, 0.012), mat_dark_steel)
	_add_cyl(bow_cam_pod, 0.016, 0.020, Vector3(0.0, 0.0, -0.020), Vector3(90.0, 0.0, 0.0), mat_alu, 14)
	_add_sphere(bow_cam_pod, 0.014, Vector3(0.0, 0.0, -0.028), mat_glass, 12)

	var bow_cam := Camera3D.new()
	bow_cam.name = "BowFixedCamera"
	bow_cam.position = Vector3(0.0, 0.0, -0.042)
	bow_cam.fov = 96.0
	bow_cam.near = 0.05
	bow_cam.far = 650.0
	bow_cam_pod.add_child(bow_cam)

	# 6) Recessed Stern ROV Cradle Bay, V-Chocks, Tie-Down Eyes, Locking Straps & A-Frame Winch Gantry
	var bay_half_w: float = clampf((pontoon_x - pontoon_w * 0.5) - 0.065, 0.20, 0.28)
	var bay_floor_y: float = clampf(cradle_local.y - 0.106, 0.004, 0.035)
	var bay_len: float = 0.52
	var inner_pontoon_x: float = pontoon_x - pontoon_w * 0.44

	# Lowered perforated-style carbon cradle tray slung cleanly between twin pontoons
	_add_box(root, Vector3(bay_half_w * 2.0, 0.014, bay_len), Vector3(0.0, bay_floor_y, cradle_local.z), mat_carbon)
	# Forward bumper stop bar on recessed bay
	_add_box(root, Vector3(bay_half_w * 1.50, 0.038, 0.024), Vector3(0.0, bay_floor_y + 0.034, cradle_local.z - bay_len * 0.48), mat_rubrail)

	for side in [-1.0, 1.0]:
		# Rubberized ROV skid rest rails on tray floor
		_add_box(root, Vector3(0.036, 0.014, bay_len * 0.90), Vector3(side * 0.145, bay_floor_y + 0.012, cradle_local.z), mat_rubrail)
		# Angled rubberized V-chock side bumpers cradling ROV hull
		var vchock := _add_box(root, Vector3(0.026, 0.068, bay_len * 0.88), Vector3(side * (bay_half_w - 0.014), bay_floor_y + 0.056, cradle_local.z), mat_rubrail)
		vchock.rotation_degrees = Vector3(0.0, 0.0, side * 14.0)
		# Brushed aluminum suspension L-brackets connecting recessed cradle tray up to inner pontoon decks
		for bz_off in [-0.17, 0.17]:
			var bz: float = cradle_local.z + bz_off
			var arm_h: float = maxf(0.06, (pontoon_top_y + 0.010) - bay_floor_y)
			_add_box(root, Vector3(0.018, arm_h, 0.034), Vector3(side * (bay_half_w + 0.008), bay_floor_y + arm_h * 0.5, bz), mat_alu)
			var bridge_span: float = maxf(0.04, inner_pontoon_x - bay_half_w)
			_add_box(root, Vector3(bridge_span + 0.04, 0.018, 0.038), Vector3(side * ((bay_half_w + inner_pontoon_x) * 0.5), pontoon_top_y + 0.010, bz), mat_alu)
		# 4 Stainless steel tie-down padeyes on inner pontoon shoulders
		for sz_off in [-0.145, 0.145]:
			var tz: float = cradle_local.z + sz_off
			var tx: float = side * inner_pontoon_x
			_add_box(root, Vector3(0.028, 0.008, 0.034), Vector3(tx, pontoon_top_y + 0.016, tz), mat_alu)
			_add_cyl(root, 0.010, 0.018, Vector3(tx, pontoon_top_y + 0.024, tz), Vector3(90.0, 0.0, 0.0), mat_alu, 10)

	# Twin Bright Tactical Locking Straps (toggled visible when ROV is stowed, hidden when deployed or solo)
	var cradle_straps := Node3D.new()
	cradle_straps.name = "CradleStraps"
	root.add_child(cradle_straps)

	var strap_top_y: float = cradle_local.y + 0.136
	var tie_x: float = inner_pontoon_x
	var tie_y: float = pontoon_top_y + 0.022
	var shoulder_x: float = 0.172
	for sz_off in [-0.145, 0.145]:
		var sz: float = cradle_local.z + sz_off
		_add_box(cradle_straps, Vector3(shoulder_x * 2.04, 0.010, 0.032), Vector3(0.0, strap_top_y, sz), mat_strap)
		_add_box(cradle_straps, Vector3(0.054, 0.018, 0.038), Vector3(0.0, strap_top_y + 0.007, sz), mat_dark_steel)
		_add_box(cradle_straps, Vector3(0.024, 0.020, 0.026), Vector3(0.0, strap_top_y + 0.009, sz), mat_alu)
		for side in [-1.0, 1.0]:
			var p_top := Vector3(side * shoulder_x, strap_top_y, sz)
			var p_tie := Vector3(side * tie_x, tie_y, sz)
			var mid_p: Vector3 = (p_top + p_tie) * 0.5
			var seg_v: Vector3 = p_top - p_tie
			var seg_len: float = seg_v.length()
			var angle_z: float = rad_to_deg(atan2(-seg_v.x, seg_v.y))
			var strap_arm := _add_box(cradle_straps, Vector3(0.010, seg_len, 0.032), mid_p, mat_strap)
			strap_arm.rotation_degrees = Vector3(0.0, 0.0, angle_z)

	# Swept Aluminum Stern A-Frame Winch Gantry anchored on twin pontoons
	var sling_x: float = pontoon_x * 0.90
	var gantry_top_y: float = winch_local.y + 0.032
	var gantry_top_z: float = winch_local.z - 0.04
	var post_base_z: float = half_l * 0.78
	var post_h: float = Vector2(gantry_top_z - post_base_z, gantry_top_y - pontoon_top_y).length()
	var post_pitch_deg: float = rad_to_deg(atan2(gantry_top_z - post_base_z, gantry_top_y - pontoon_top_y))
	for side in [-1.0, 1.0]:
		_add_cyl(root, 0.014, post_h, Vector3(side * sling_x, (pontoon_top_y + gantry_top_y) * 0.5, (post_base_z + gantry_top_z) * 0.5), Vector3(post_pitch_deg, 0.0, 0.0), mat_alu, 12)
		var brace_z0: float = half_l * 0.54
		var brace_h: float = Vector2(gantry_top_z - brace_z0, gantry_top_y - pontoon_top_y).length()
		var brace_pitch_deg: float = rad_to_deg(atan2(gantry_top_z - brace_z0, gantry_top_y - pontoon_top_y))
		_add_cyl(root, 0.010, brace_h, Vector3(side * sling_x, (pontoon_top_y + gantry_top_y) * 0.5, (brace_z0 + gantry_top_z) * 0.5), Vector3(brace_pitch_deg, 0.0, 0.0), mat_dark_steel, 10)
		_add_box(root, Vector3(0.056, 0.018, 0.16), Vector3(side * sling_x, pontoon_top_y + 0.008, half_l * 0.68), mat_dark_steel)
	_add_cyl(root, 0.016, sling_x * 2.10, Vector3(0.0, gantry_top_y, gantry_top_z), Vector3(0.0, 0.0, 90.0), mat_alu, 14)

	var winch_drum := Node3D.new()
	winch_drum.name = "SternWinchDrum"
	winch_drum.position = Vector3(0.0, winch_local.y + 0.006, winch_local.z - 0.04)
	root.add_child(winch_drum)
	_add_cyl(winch_drum, 0.030, 0.15, Vector3.ZERO, Vector3(0.0, 0.0, 90.0), mat_cable, 14)
	for side in [-1.0, 1.0]:
		_add_cyl(winch_drum, 0.044, 0.010, Vector3(side * 0.078, 0.0, 0.0), Vector3(0.0, 0.0, 90.0), mat_dark_steel, 14)

	var recovery_beacon_nodes: Array[Node3D] = []
	for side in [-1.0, 1.0]:
		var beacon := _add_sphere(root, 0.018, Vector3(side * (sling_x + 0.012), gantry_top_y + 0.006, gantry_top_z + 0.01), recovery_beacon_mat, 12)
		beacon.name = "RecoveryBeacon_%s" % ("Stbd" if side > 0.0 else "Port")
		recovery_beacon_nodes.append(beacon)

	var cradle_anchor := Node3D.new()
	cradle_anchor.name = "CradleAnchor"
	cradle_anchor.position = cradle_local
	root.add_child(cradle_anchor)

	var winch_anchor := Node3D.new()
	winch_anchor.name = "WinchAnchor"
	winch_anchor.position = winch_local
	root.add_child(winch_anchor)

	# 7) 2x M200 Weedless Open Stern Propellers (Mounted aft of each pontoon, NO nozzle shroud, NEVER waterjet!)
	var prop_nodes: Array[Node3D] = []
	var blade_mesh: ArrayMesh = ProceduralMeshes.build_twisted_propeller_blade(0.014, 0.052, 0.022, 32.0, 16.0)
	for side in [-1.0, 1.0]:
		var px: float = side * pontoon_x
		var pod := Node3D.new()
		pod.name = "M200Thruster_%s" % ("Stbd" if side > 0.0 else "Port")
		pod.position = Vector3(px, pontoon_bot_y + 0.025, half_l * 0.94)
		root.add_child(pod)

		# Swept weedless transom thruster strut
		var strut := _add_box(pod, Vector3(0.018, 0.165, 0.044), Vector3(0.0, 0.080, -0.028), mat_dark_steel)
		strut.rotation_degrees = Vector3(-16.0, 0.0, 0.0)
		# M200 streamlined torpedo motor pod + weed-deflector nose cone
		_add_cyl(pod, 0.025, 0.10, Vector3.ZERO, Vector3(90.0, 0.0, 0.0), mat_dark_steel, 14)
		_add_sphere(pod, 0.025, Vector3(0.0, 0.0, -0.048), mat_alu, 12)

		# Open weedless 3-blade propeller at rear of M200 pod
		var prop := Node3D.new()
		prop.name = "M200Propeller"
		prop.position = Vector3(0.0, 0.0, 0.060)
		pod.add_child(prop)
		_add_cyl(prop, 0.015, 0.022, Vector3.ZERO, Vector3(90.0, 0.0, 0.0), mat_accent, 12)
		for bi in range(3):
			var b_mi := MeshInstance3D.new()
			b_mi.mesh = blade_mesh
			b_mi.rotation_degrees = Vector3(0.0, 0.0, float(bi) * 120.0)
			b_mi.material_override = mat_accent
			prop.add_child(b_mi)
		prop_nodes.append(prop)

	return {
		"root": root,
		"mast_pan_node": mast_pan_node,
		"mast_tilt_node": mast_tilt_node,
		"mast_cam": mast_cam,
		"bow_cam": bow_cam,
		"bow_cam_pod": bow_cam_pod,
		"winch_cam": winch_cam,
		"cradle_straps": cradle_straps,
		"prop_nodes": prop_nodes,
		"nozzle_node": null,
		"bucket_node": null,
		"led_lights": led_lights,
		"led_bar_mat": led_bar_mat,
		"winch_drum": winch_drum,
		"recovery_beacon_nodes": recovery_beacon_nodes,
		"recovery_beacon_mat": recovery_beacon_mat,
		"cradle_anchor": cradle_anchor,
		"winch_anchor": winch_anchor,
	}


static func _build_catamaran_pontoon(length: float, width: float, height: float) -> ArrayMesh:
	var key: String = "bb_pontoon2_%.3f_%.3f_%.3f" % [length, width, height]
	if _pontoon_mesh_cache.has(key):
		return _pontoon_mesh_cache[key] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var hl: float = length * 0.5
	var hw: float = width * 0.5
	var hh: float = height * 0.5

	var z_vals: Array[float] = [-hl, -hl * 0.78, -hl * 0.45, 0.0, hl * 0.48, hl * 0.84, hl]
	var w_mult: Array[float] = [0.05, 0.62, 0.94, 1.00, 0.96, 0.84, 0.66]
	var bot_y: Array[float] = [0.02, -hh * 0.86, -hh * 1.04, -hh * 1.06, -hh * 1.02, -hh * 0.88, -hh * 0.70]
	var top_y: Array[float] = [hh * 0.85, hh * 0.98, hh * 1.00, hh * 1.00, hh * 0.98, hh * 0.94, hh * 0.90]

	var rings: Array[Array] = []
	for i in range(z_vals.size()):
		var z: float = z_vals[i]
		var w: float = hw * w_mult[i]
		var by: float = bot_y[i]
		var ty: float = top_y[i]
		var mid_y: float = lerpf(by, ty, 0.42)
		rings.append([
			Vector3(0.0, by, z),
			Vector3(w * 0.88, mid_y, z),
			Vector3(w, ty - 0.015, z),
			Vector3(w * 0.68, ty, z),
			Vector3(-w * 0.68, ty, z),
			Vector3(-w, ty - 0.015, z),
			Vector3(-w * 0.88, mid_y, z),
		])

	var pts_n: int = 7
	for i in range(rings.size() - 1):
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		for k in range(pts_n):
			var kn: int = (k + 1) % pts_n
			_add_quad(st, r0[k] as Vector3, r0[kn] as Vector3, r1[kn] as Vector3, r1[k] as Vector3)

	# Cap bow nose
	var bow_ring: Array = rings[0]
	var bow_c := Vector3(0.0, 0.03, -hl - 0.012)
	for k in range(pts_n):
		var kn: int = (k + 1) % pts_n
		st.add_vertex(bow_ring[kn] as Vector3)
		st.add_vertex(bow_ring[k] as Vector3)
		st.add_vertex(bow_c)

	# Cap stern transom
	var stern_ring: Array = rings[rings.size() - 1]
	var stern_c := Vector3(0.0, 0.01, hl)
	for k in range(pts_n):
		var kn: int = (k + 1) % pts_n
		st.add_vertex(stern_ring[k] as Vector3)
		st.add_vertex(stern_c)
		st.add_vertex(stern_ring[kn] as Vector3)

	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_pontoon_mesh_cache[key] = mesh
	return mesh


static func _add_quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3) -> void:
	st.add_vertex(p0)
	st.add_vertex(p1)
	st.add_vertex(p2)
	st.add_vertex(p0)
	st.add_vertex(p2)
	st.add_vertex(p3)


static func _add_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_cyl(parent: Node3D, radius: float, height: float, pos: Vector3, rot_deg: Vector3, mat: Material, segs: int = 16) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = segs
	mi.mesh = cm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_sphere(parent: Node3D, radius: float, pos: Vector3, mat: Material, segs: int = 12) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = segs
	sm.rings = maxi(6, segs / 2)
	mi.mesh = sm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi
