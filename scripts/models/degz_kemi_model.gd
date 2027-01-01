class_name DegzKemiModel
extends RefCounted

## Detailed procedural PBR 3D model builder for Degz Kemi USV variants:
##   - kemi_utras   (1.48 x 0.62 x 0.64 m Deep-V Monohull + Twin Ducted Degz Utras Thrusters)
##   - kemi_jet     (1.48 x 0.62 x 0.64 m Deep-V Monohull + Flush Intake + Steerable Waterjet & Reverse Bucket)
##   - kemi_carrier (1.68 x 1.18 x 0.68 m Deep-V Monohull + Twin Outrigger Pontoons + Heavy Winch Gantry)
## Features sculpted recessed stern ROV cradle bay with V-chock bumper rails, tie-down eyes,
## toggleable twin tactical locking straps, aft-facing Winch Deck Camera, 180-deg Pan/Tilt Mast FPV
## Gimbal, Detachable Bow Camera, 3000 lm LED Lightbar, Nav Lights & Recovery Guide Beacons.

const USVConfigScript := preload("res://scripts/core/usv_config.gd")
const USVAssetLoaderScript := preload("res://scripts/models/usv_asset_loader.gd")

static var _hull_mesh_cache: Dictionary = {}


static func build_vessel(cfg) -> Dictionary:
	var vid_check: String = str(cfg.variant_id) if cfg != null else "kemi_utras"
	if USVAssetLoaderScript.has_builtin_glb(vid_check):
		var glb_built: Dictionary = USVAssetLoaderScript.build_from_glb(cfg)
		if not glb_built.is_empty():
			return glb_built
	return _build_vessel_procedural(cfg)


static func _build_vessel_procedural(cfg) -> Dictionary:
	var root := Node3D.new()
	var vid: String = str(cfg.variant_id) if cfg != null else "kemi_utras"
	root.name = "DegzKemi_%s" % vid

	var hull_len: float = clampf(float(cfg.length_m), 0.90, 2.20) if cfg != null else 1.48
	var total_beam: float = clampf(float(cfg.beam_m), 0.40, 1.60) if cfg != null else 0.62
	var hull_h: float = clampf(float(cfg.height_m), 0.45, 0.95) if cfg != null else 0.64
	var has_outriggers: bool = bool(cfg.has_outriggers) if cfg != null else false
	var is_jet: bool = (str(cfg.propulsion_type) == "waterjet") if cfg != null else false
	var central_beam: float = clampf(total_beam * 0.56, 0.54, 0.68) if has_outriggers else clampf(total_beam, 0.42, 0.76)
	var half_b: float = central_beam * 0.5
	var half_l: float = hull_len * 0.5
	var scale_h: float = clampf(hull_h / 0.64, 0.82, 1.25)

	var cradle_local: Vector3 = Vector3(0.0, 0.125, 0.40)
	var winch_local: Vector3 = Vector3(0.0, 0.34, 0.72)
	if cfg != null and cfg.rov_carrier_bay is Dictionary:
		cradle_local = cfg.rov_carrier_bay.get("cradle_local", cradle_local) as Vector3
		winch_local = cfg.rov_carrier_bay.get("winch_local", winch_local) as Vector3

	var livery_id: String = str(cfg.livery_id) if cfg != null else "degz_orange"
	var cols: Dictionary = USVConfigScript.get_livery_colors(livery_id)
	var col_hull: Color = cols["hull"] as Color
	var col_deck: Color = cols["deck"] as Color
	var col_accent: Color = cols["accent"] as Color
	var col_trim: Color = cols["trim"] as Color
	var col_bottom: Color = cols["bottom"] as Color

	var mat_hull: StandardMaterial3D = PBRMaterials.get_syntactic_foam(col_hull, 3.2).duplicate() as StandardMaterial3D
	mat_hull.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mat_deck: StandardMaterial3D = PBRMaterials.get_carbon_fiber(col_deck, 5.5)
	var mat_bottom: StandardMaterial3D = PBRMaterials.get_carbon_fiber(col_bottom, 4.0)
	var mat_rubrail: StandardMaterial3D = PBRMaterials.get_carbon_fiber(Color(0.06, 0.07, 0.07), 7.0)
	var mat_alu: StandardMaterial3D = PBRMaterials.get_brushed_metal(Color(0.68, 0.72, 0.76), 0.88, 0.22, 4.0)
	var mat_dark_steel: StandardMaterial3D = PBRMaterials.get_brushed_metal(Color(0.18, 0.20, 0.22), 0.82, 0.32, 4.0)
	var mat_accent: StandardMaterial3D = PBRMaterials.get_syntactic_foam(col_accent, 4.0)
	var mat_trim: StandardMaterial3D = PBRMaterials.get_syntactic_foam(col_trim, 4.0)
	var mat_solar: StandardMaterial3D = PBRMaterials.get_brushed_metal(Color(0.07, 0.12, 0.22), 0.35, 0.18, 8.0)
	var mat_glass: StandardMaterial3D = PBRMaterials.get_acrylic_glass()
	var mat_nav_red: StandardMaterial3D = PBRMaterials.get_emissive_led(Color(0.98, 0.14, 0.14), 2.4)
	var mat_nav_green: StandardMaterial3D = PBRMaterials.get_emissive_led(Color(0.12, 0.96, 0.34), 2.4)
	var mat_nav_white: StandardMaterial3D = PBRMaterials.get_emissive_led(Color(0.96, 0.98, 1.0), 2.0)
	var mat_cable: StandardMaterial3D = PBRMaterials.get_syntactic_foam(Color(0.96, 0.78, 0.08), 8.0)
	var strap_col: Color = Color(0.98, 0.34, 0.05) if livery_id == "marine_yellow" else Color(0.98, 0.84, 0.08)
	var mat_strap: StandardMaterial3D = PBRMaterials.get_syntactic_foam(strap_col, 6.0)

	# Dedicated per-instance emissive materials so runtime toggling never mutates PBRMaterials cache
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

	# Recessed Stern ROV Cradle Bay geometry metrics
	var deck_sheer_y: float = 0.142 * scale_h
	var keel_y_ref: float = -0.165 * scale_h
	var bay_z_start: float = clampf(cradle_local.z - 0.27, 0.04, half_l * 0.45)
	var bay_z_end: float = half_l - 0.015
	var bay_len: float = maxf(0.46, bay_z_end - bay_z_start)
	var bay_floor_y: float = clampf(cradle_local.y - 0.112, 0.008, 0.048)
	var bay_half_w: float = clampf(half_b - 0.072, 0.17, 0.26)

	# 1) Sculpted Deep-V Monohull Shell (-Z bow, +Z stern) with integrated Recessed Stern ROV Bay
	var hull_mi := MeshInstance3D.new()
	hull_mi.name = "DeepVHull"
	hull_mi.mesh = _build_deep_v_hull_mesh(hull_len, central_beam, scale_h, bay_z_start, bay_floor_y, bay_half_w)
	hull_mi.material_override = mat_hull
	root.add_child(hull_mi)

	# Dark keel/strake underside skid strip
	_add_box(root, Vector3(central_beam * 0.20, 0.026, hull_len * 0.74), Vector3(0.0, keel_y_ref + 0.005, 0.04), mat_bottom)

	# Wrap-around heavy black gunwale rubrails + high-vis livery stripes + bow bumper
	var bow_dx: float = maxf(0.04, half_b - 0.032)
	var bow_dz: float = half_l * 0.74
	var bow_rail_len: float = sqrt(bow_dx * bow_dx + bow_dz * bow_dz)
	var bow_yaw_deg: float = rad_to_deg(atan2(bow_dx, bow_dz))
	for side in [-1.0, 1.0]:
		var rail_mid := _add_box(root, Vector3(0.026, 0.032, hull_len * 0.56), Vector3(side * (half_b + 0.005), deck_sheer_y - 0.002, half_l * 0.28), mat_rubrail)
		rail_mid.name = "GunwaleRail"
		var rail_fwd := _add_box(root, Vector3(0.024, 0.030, bow_rail_len), Vector3(side * (half_b * 0.54), deck_sheer_y + 0.008, -half_l * 0.58), mat_rubrail)
		rail_fwd.name = "GunwaleRailBow"
		rail_fwd.rotation_degrees = Vector3(2.2, side * bow_yaw_deg, 0.0)
		_add_box(root, Vector3(0.009, 0.028, hull_len * 0.54), Vector3(side * (half_b + 0.003), deck_sheer_y - 0.044, half_l * 0.14), mat_accent)
		_add_box(root, Vector3(0.008, 0.012, hull_len * 0.48), Vector3(side * (half_b + 0.004), deck_sheer_y - 0.072, half_l * 0.16), mat_trim)

	# Heavy bow rubber bumper
	_add_cyl(root, 0.044, 0.16 * scale_h, Vector3(0.0, deck_sheer_y * 0.62, -half_l - 0.008), Vector3(18.0, 0.0, 0.0), mat_rubrail, 12)

	# 2) Forward Waterproof Carbon Electronics Deck Hatch, Solar Telemetry Panel & Grab Rails
	var hatch_len: float = maxf(0.36, (bay_z_start - 0.04) - (-half_l * 0.58))
	var hatch_z: float = ((-half_l * 0.58) + (bay_z_start - 0.04)) * 0.5
	var hatch := MeshInstance3D.new()
	hatch.name = "DeckHatch"
	hatch.mesh = ProceduralMeshes.build_beveled_fairing(central_beam * 0.72, 0.052, hatch_len, 0.016)
	hatch.position = Vector3(0.0, deck_sheer_y + 0.026, hatch_z)
	hatch.material_override = mat_deck
	root.add_child(hatch)

	# Flush solar / telemetry top panel on forward hatch
	_add_box(root, Vector3(central_beam * 0.46, 0.008, hatch_len * 0.52), Vector3(0.0, deck_sheer_y + 0.054, hatch_z - 0.03), mat_solar)

	# Anodized hatch clamp latches + deck grip rails
	for l_frac in [-0.34, 0.0, 0.34]:
		var lz: float = hatch_z + hatch_len * l_frac
		for side in [-1.0, 1.0]:
			_add_box(root, Vector3(0.020, 0.014, 0.030), Vector3(side * central_beam * 0.36, deck_sheer_y + 0.036, lz), mat_alu)
	for side in [-1.0, 1.0]:
		_add_cyl(root, 0.008, hatch_len * 0.78, Vector3(side * (half_b - 0.036), deck_sheer_y + 0.046, hatch_z), Vector3(90.0, 0.0, 0.0), mat_alu, 10)

	# 3) Optional Twin Outrigger Pontoons + Cross-Struts (kemi_carrier — 1.68 x 1.18 m)
	if has_outriggers:
		var out_w: float = clampf(total_beam * 0.145, 0.14, 0.19)
		var out_x: float = total_beam * 0.5 - out_w * 0.5
		var out_len: float = hull_len * 0.72
		var out_mesh: ArrayMesh = _build_outrigger_pontoon_mesh(out_len, out_w, 0.74 * scale_h)
		var cross_fwd_z: float = -half_l * 0.36
		var cross_mid_z: float = bay_z_start - 0.04
		for side in [-1.0, 1.0]:
			var pm := MeshInstance3D.new()
			pm.name = "OutriggerPontoon_%s" % ("Stbd" if side > 0.0 else "Port")
			pm.mesh = out_mesh
			pm.position = Vector3(side * out_x, -0.016, 0.04)
			pm.material_override = mat_hull
			root.add_child(pm)
			_add_box(root, Vector3(0.012, 0.020, out_len * 0.64), Vector3(side * (out_x + out_w * 0.48), 0.014, 0.04), mat_deck)
			# Vertical pylon collars on outrigger
			for cz in [cross_fwd_z, cross_mid_z]:
				_add_cyl(root, 0.018, 0.11, Vector3(side * out_x, deck_sheer_y - 0.042, cz), Vector3.ZERO, mat_dark_steel, 10)
			# Aft pontoon diagonal brace connecting to stern gunwale without crossing the open ROV bay
			var aft_brace_len: float = maxf(0.14, (out_x - half_b) + 0.06)
			_add_cyl(root, 0.014, aft_brace_len, Vector3(side * ((half_b + out_x) * 0.5), deck_sheer_y - 0.036, bay_z_start + bay_len * 0.56), Vector3(0.0, 0.0, 90.0), mat_alu, 12)
			_add_cyl(root, 0.016, 0.09, Vector3(side * out_x, deck_sheer_y - 0.056, bay_z_start + bay_len * 0.56), Vector3.ZERO, mat_dark_steel, 10)
		# Dual heavy aluminum forward/mid cross-beams (clear of recessed ROV bay)
		for cz in [cross_fwd_z, cross_mid_z]:
			_add_cyl(root, 0.018, out_x * 2.04, Vector3(0.0, deck_sheer_y + 0.002, cz), Vector3(0.0, 0.0, 90.0), mat_alu, 14)
			_add_box(root, Vector3(central_beam * 0.90, 0.028, 0.044), Vector3(0.0, deck_sheer_y + 0.008, cz), mat_dark_steel)

	# 4) 3000 lm Front LED Lightbar (Toggleable SpotLight3D + 4 Emissive Lenses)
	var led_lights: Array[Light3D] = []
	var led_housing := Node3D.new()
	led_housing.name = "FrontLEDBar"
	led_housing.position = Vector3(0.0, deck_sheer_y + 0.044, -half_l * 0.66)
	root.add_child(led_housing)

	_add_box(led_housing, Vector3(0.22, 0.034, 0.044), Vector3.ZERO, mat_dark_steel)
	for side in [-1.0, 1.0]:
		_add_box(led_housing, Vector3(0.014, 0.038, 0.026), Vector3(side * 0.104, -0.018, 0.0), mat_alu)
	for li in range(4):
		var lx: float = lerpf(-0.076, 0.076, float(li) / 3.0)
		_add_cyl(led_housing, 0.013, 0.009, Vector3(lx, 0.0, -0.022), Vector3(90.0, 0.0, 0.0), led_bar_mat, 12)

	var spot := SpotLight3D.new()
	spot.name = "BowLightbarSpot"
	spot.position = Vector3(0.0, 0.0, -0.032)
	spot.rotation_degrees = Vector3(-4.0, 0.0, 0.0)
	spot.light_color = Color(0.95, 0.98, 1.0)
	spot.light_energy = 5.5
	spot.spot_range = 42.0
	spot.spot_angle = 52.0
	spot.spot_attenuation = 1.35
	spot.visible = false
	led_housing.add_child(spot)
	led_lights.append(spot)
	if cfg != null and not bool(cfg.has_led_bar):
		led_housing.visible = false

	# 5) Navigation Lights (Port Red, Starboard Green, Stern White)
	_add_sphere(root, 0.015, Vector3(-half_b + 0.018, deck_sheer_y + 0.036, -half_l * 0.28), mat_nav_red, 10)
	_add_sphere(root, 0.015, Vector3(half_b - 0.018, deck_sheer_y + 0.036, -half_l * 0.28), mat_nav_green, 10)
	_add_cyl(root, 0.007, 0.13, Vector3(0.0, winch_local.y + 0.10, winch_local.z - 0.03), Vector3.ZERO, mat_alu, 8)
	_add_sphere(root, 0.015, Vector3(0.0, winch_local.y + 0.17, winch_local.z - 0.03), mat_nav_white, 10)

	# 6) Top Mast Telemetry Arch (scaled to height_m) with Animated Pan + Tilt FPV Gimbal & Aft Winch Camera
	var mast_z: float = clampf(bay_z_start - 0.16, -half_l * 0.34, -0.04)
	var mast_leg_h: float = clampf(hull_h - deck_sheer_y - 0.17, 0.26, 0.42)
	var mast_base := Node3D.new()
	mast_base.name = "TopMastPedestal"
	mast_base.position = Vector3(0.0, deck_sheer_y + 0.032, mast_z)
	root.add_child(mast_base)

	var leg_x: float = clampf(half_b * 0.42, 0.10, 0.15)
	for side in [-1.0, 1.0]:
		var leg := _add_box(mast_base, Vector3(0.026, mast_leg_h, 0.050), Vector3(side * leg_x, mast_leg_h * 0.48, 0.02), mat_deck)
		leg.rotation_degrees = Vector3(-9.0, 0.0, side * 14.0)
	# Cross-beam wing & top turret platform plate
	_add_box(mast_base, Vector3(leg_x * 1.95, 0.022, 0.075), Vector3(0.0, mast_leg_h * 0.92, 0.008), mat_dark_steel)
	_add_cyl(mast_base, 0.074, 0.022, Vector3(0.0, mast_leg_h, 0.0), Vector3.ZERO, mat_dark_steel, 18)
	# GNSS / RTK dome puck + 4km RF telemetry whip antennas
	_add_cyl(mast_base, 0.032, 0.016, Vector3(-leg_x * 0.92, mast_leg_h - 0.012, 0.035), Vector3.ZERO, mat_trim, 14)
	_add_cyl(mast_base, 0.0045, 0.24, Vector3(leg_x * 0.92, mast_leg_h + 0.085, 0.035), Vector3(0.0, 0.0, -5.0), mat_rubrail, 8)
	_add_cyl(mast_base, 0.004, 0.16, Vector3(-leg_x * 0.92, mast_leg_h + 0.055, -0.02), Vector3(0.0, 0.0, 6.0), mat_rubrail, 8)

	# Dedicated Aft-Facing Winch & Deck Observation Camera (-28 deg pitch over stern cradle, winch drum & drop zone)
	var winch_cam_pod := Node3D.new()
	winch_cam_pod.name = "WinchCamPod"
	winch_cam_pod.position = Vector3(0.0, deck_sheer_y + 0.032 + mast_leg_h * 0.86, mast_z + 0.068)
	var aft_down_dir := Vector3(0.0, -sin(deg_to_rad(28.0)), cos(deg_to_rad(28.0))).normalized()
	winch_cam_pod.transform.basis = Basis.looking_at(aft_down_dir, Vector3.UP)
	root.add_child(winch_cam_pod)

	_add_box(winch_cam_pod, Vector3(0.054, 0.038, 0.048), Vector3(0.0, 0.0, 0.012), mat_dark_steel)
	_add_cyl(winch_cam_pod, 0.015, 0.018, Vector3(0.0, 0.0, -0.018), Vector3(90.0, 0.0, 0.0), mat_alu, 14)
	_add_sphere(winch_cam_pod, 0.013, Vector3(0.0, 0.0, -0.026), mat_glass, 12)

	var winch_cam := Camera3D.new()
	winch_cam.name = "WinchDeckCamera"
	winch_cam.position = Vector3(0.0, 0.0, -0.038)
	winch_cam.fov = 84.0
	winch_cam.near = 0.04
	winch_cam.far = 650.0
	winch_cam_pod.add_child(winch_cam)

	# Pan Node (rotates around Y: -90..+90 deg)
	var mast_pan_node := Node3D.new()
	mast_pan_node.name = "MastPanNode"
	mast_pan_node.position = Vector3(0.0, deck_sheer_y + 0.048 + mast_leg_h, mast_z)
	root.add_child(mast_pan_node)

	_add_cyl(mast_pan_node, 0.048, 0.020, Vector3(0.0, 0.006, 0.0), Vector3.ZERO, mat_alu, 16)
	for side in [-1.0, 1.0]:
		_add_box(mast_pan_node, Vector3(0.013, 0.060, 0.030), Vector3(side * 0.046, 0.034, 0.0), mat_dark_steel)

	# Tilt Node (rotates around X: -45..+20 deg)
	var mast_tilt_node := Node3D.new()
	mast_tilt_node.name = "MastTiltNode"
	mast_tilt_node.position = Vector3(0.0, 0.046, 0.0)
	mast_pan_node.add_child(mast_tilt_node)

	# Detailed gimbal optical camera turret housing + glass dome + lens + status LED
	_add_box(mast_tilt_node, Vector3(0.074, 0.058, 0.078), Vector3(0.0, 0.0, 0.006), mat_dark_steel)
	_add_cyl(mast_tilt_node, 0.026, 0.028, Vector3(0.0, 0.0, -0.036), Vector3(90.0, 0.0, 0.0), mat_alu, 16)
	_add_sphere(mast_tilt_node, 0.025, Vector3(0.0, 0.0, -0.047), mat_glass, 14)
	_add_box(mast_tilt_node, Vector3(0.011, 0.006, 0.006), Vector3(0.024, 0.022, -0.034), mat_nav_green)

	var mast_cam := Camera3D.new()
	mast_cam.name = "MastFPVCamera"
	mast_cam.position = Vector3(0.0, 0.0, -0.066)
	mast_cam.fov = 88.0
	mast_cam.near = 0.05
	mast_cam.far = 650.0
	mast_tilt_node.add_child(mast_cam)

	# 7) Optional Detachable Bow Fixed Camera (scaled to bow station)
	var bow_cam_pod := Node3D.new()
	bow_cam_pod.name = "BowFixedCamPod"
	bow_cam_pod.position = Vector3(0.0, deck_sheer_y + 0.042, -half_l * 0.88)
	bow_cam_pod.rotation_degrees = Vector3(-6.0, 0.0, 0.0)
	bow_cam_pod.visible = bool(cfg.has_bow_camera) if cfg != null else true
	root.add_child(bow_cam_pod)

	_add_box(bow_cam_pod, Vector3(0.056, 0.040, 0.058), Vector3(0.0, 0.0, 0.012), mat_dark_steel)
	_add_box(bow_cam_pod, Vector3(0.028, 0.028, 0.018), Vector3(0.0, -0.026, 0.018), mat_alu)
	_add_cyl(bow_cam_pod, 0.016, 0.020, Vector3(0.0, 0.0, -0.022), Vector3(90.0, 0.0, 0.0), mat_alu, 14)
	_add_sphere(bow_cam_pod, 0.014, Vector3(0.0, 0.0, -0.030), mat_glass, 12)

	var bow_cam := Camera3D.new()
	bow_cam.name = "BowFixedCamera"
	bow_cam.position = Vector3(0.0, 0.0, -0.044)
	bow_cam.fov = 96.0
	bow_cam.near = 0.05
	bow_cam.far = 650.0
	bow_cam_pod.add_child(bow_cam)

	# 8) Recessed Stern ROV Cradle Bay Hardware, V-Chocks, Tie-Down Eyes, Locking Straps & A-Frame Winch Gantry
	var bay_mid_z: float = (bay_z_start + bay_z_end) * 0.5
	# Non-slip carbon floor liner + forward bow-stop cushion inside recessed bay
	_add_box(root, Vector3(bay_half_w * 1.94, 0.010, bay_len * 0.96), Vector3(0.0, bay_floor_y + 0.004, bay_mid_z), mat_deck)
	_add_box(root, Vector3(bay_half_w * 1.45, 0.044, 0.026), Vector3(0.0, bay_floor_y + 0.046, bay_z_start + 0.022), mat_rubrail)

	# Rubberized V-chocks, skid rest runners & stainless tie-down eyes
	for side in [-1.0, 1.0]:
		# Bottom rubber skid runner strips
		_add_box(root, Vector3(0.036, 0.014, bay_len * 0.86), Vector3(side * 0.145, bay_floor_y + 0.012, bay_mid_z), mat_rubrail)
		# Angled rubberized V-chock bumper rails along recessed bay side walls
		var vchock := _add_box(root, Vector3(0.026, 0.068, bay_len * 0.84), Vector3(side * (bay_half_w - 0.016), bay_floor_y + 0.058, bay_mid_z), mat_rubrail)
		vchock.rotation_degrees = Vector3(0.0, 0.0, side * 14.0)
		# Brushed stainless gunwale edge guard strip
		_add_box(root, Vector3(0.012, 0.010, bay_len * 0.88), Vector3(side * (bay_half_w + 0.008), deck_sheer_y + 0.006, bay_mid_z), mat_alu)
		# 4 Stainless steel tie-down eyes (2 port, 2 starboard)
		for sz_off in [-0.145, 0.145]:
			var tz: float = cradle_local.z + sz_off
			var tx: float = side * (bay_half_w + 0.036)
			_add_box(root, Vector3(0.026, 0.007, 0.032), Vector3(tx, deck_sheer_y + 0.005, tz), mat_alu)
			_add_cyl(root, 0.009, 0.018, Vector3(tx, deck_sheer_y + 0.014, tz), Vector3(90.0, 0.0, 0.0), mat_alu, 10)

	# Twin Bright Tactical Locking Straps (toggled visible when ROV is stowed, hidden when deployed or solo)
	var cradle_straps := Node3D.new()
	cradle_straps.name = "CradleStraps"
	root.add_child(cradle_straps)

	var strap_top_y: float = cradle_local.y + 0.136
	var tie_x: float = bay_half_w + 0.036
	var tie_y: float = deck_sheer_y + 0.012
	var shoulder_x: float = 0.172
	for sz_off in [-0.145, 0.145]:
		var sz: float = cradle_local.z + sz_off
		# Top horizontal strap across ROV deck
		_add_box(cradle_straps, Vector3(shoulder_x * 2.04, 0.010, 0.032), Vector3(0.0, strap_top_y, sz), mat_strap)
		# Stainless cam-ratchet buckle clasp centered on top of strap
		_add_box(cradle_straps, Vector3(0.054, 0.018, 0.038), Vector3(0.0, strap_top_y + 0.007, sz), mat_dark_steel)
		_add_box(cradle_straps, Vector3(0.024, 0.020, 0.026), Vector3(0.0, strap_top_y + 0.009, sz), mat_alu)
		# Port & starboard angled side webbing running down to tie-down eyes
		for side in [-1.0, 1.0]:
			var p_top := Vector3(side * shoulder_x, strap_top_y, sz)
			var p_tie := Vector3(side * tie_x, tie_y, sz)
			var mid_p: Vector3 = (p_top + p_tie) * 0.5
			var seg_v: Vector3 = p_top - p_tie
			var seg_len: float = seg_v.length()
			var angle_z: float = rad_to_deg(atan2(-seg_v.x, seg_v.y))
			var strap_arm := _add_box(cradle_straps, Vector3(0.010, seg_len, 0.032), mid_p, mat_strap)
			strap_arm.rotation_degrees = Vector3(0.0, 0.0, angle_z)

	# Heavy-Duty Swept Stern A-Frame Winch Gantry
	var arch_x: float = bay_half_w + 0.040
	var gantry_top_y: float = winch_local.y + 0.034
	var gantry_top_z: float = winch_local.z - 0.03
	var base_z_post: float = half_l - 0.12
	var post_h: float = Vector2(gantry_top_z - base_z_post, gantry_top_y - deck_sheer_y).length()
	var post_pitch_deg: float = rad_to_deg(atan2(gantry_top_z - base_z_post, gantry_top_y - deck_sheer_y))
	for side in [-1.0, 1.0]:
		var post := _add_cyl(root, 0.014, post_h, Vector3(side * arch_x, (deck_sheer_y + gantry_top_y) * 0.5, (base_z_post + gantry_top_z) * 0.5), Vector3(post_pitch_deg, 0.0, 0.0), mat_dark_steel, 12)
		post.name = "WinchArchPost"
		# Forward angled diagonal brace leg for A-frame truss rigidity
		var brace_z0: float = half_l - 0.28
		var brace_h: float = Vector2(gantry_top_z - brace_z0, gantry_top_y - deck_sheer_y).length()
		var brace_pitch_deg: float = rad_to_deg(atan2(gantry_top_z - brace_z0, gantry_top_y - deck_sheer_y))
		_add_cyl(root, 0.010, brace_h, Vector3(side * arch_x, (deck_sheer_y + gantry_top_y) * 0.5, (brace_z0 + gantry_top_z) * 0.5), Vector3(brace_pitch_deg, 0.0, 0.0), mat_alu, 10)
		# Base mounting flange on stern gunwale
		_add_box(root, Vector3(0.044, 0.016, 0.18), Vector3(side * arch_x, deck_sheer_y + 0.008, half_l - 0.18), mat_dark_steel)

	# Top gantry crossbar + winch sheave fairlead
	_add_cyl(root, 0.015, arch_x * 2.12, Vector3(0.0, gantry_top_y, gantry_top_z), Vector3(0.0, 0.0, 90.0), mat_dark_steel, 14)

	# Rotating Winch Drum (rotates around X during ROV deploy/recover)
	var winch_drum := Node3D.new()
	winch_drum.name = "SternWinchDrum"
	winch_drum.position = Vector3(0.0, winch_local.y + 0.008, winch_local.z - 0.04)
	root.add_child(winch_drum)
	_add_cyl(winch_drum, 0.032, 0.14, Vector3.ZERO, Vector3(0.0, 0.0, 90.0), mat_cable, 14)
	for side in [-1.0, 1.0]:
		_add_cyl(winch_drum, 0.046, 0.010, Vector3(side * 0.074, 0.0, 0.0), Vector3(0.0, 0.0, 90.0), mat_alu, 14)

	# Glowing Green Recovery Guide Beacon LEDs on stern A-frame shoulders
	var recovery_beacon_nodes: Array[Node3D] = []
	for side in [-1.0, 1.0]:
		var beacon := _add_sphere(root, 0.018, Vector3(side * (arch_x + 0.012), gantry_top_y + 0.008, gantry_top_z + 0.01), recovery_beacon_mat, 12)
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

	# 9) Propulsion Visuals: Steerable Waterjet + Reverse Bucket vs Twin Ducted Degz Utras
	var prop_nodes: Array[Node3D] = []
	var nozzle_node: Node3D = null
	var bucket_node: Node3D = null

	if is_jet:
		# Flush bottom waterjet intake grate
		_add_box(root, Vector3(0.115, 0.014, 0.18), Vector3(0.0, keel_y_ref + 0.006, half_l * 0.48), mat_alu)
		# Transom jet stator housing
		_add_cyl(root, 0.052, 0.10, Vector3(0.0, -0.058 * scale_h, half_l + 0.020), Vector3(90.0, 0.0, 0.0), mat_dark_steel, 18)

		# Steerable Jet Nozzle (rotates around Y ±30 deg)
		nozzle_node = Node3D.new()
		nozzle_node.name = "WaterjetNozzle"
		nozzle_node.position = Vector3(0.0, -0.058 * scale_h, half_l + 0.062)
		root.add_child(nozzle_node)

		var noz_cone := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.034
		cm.bottom_radius = 0.050
		cm.height = 0.10
		cm.radial_segments = 16
		noz_cone.mesh = cm
		noz_cone.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		noz_cone.position = Vector3(0.0, 0.0, 0.048)
		noz_cone.material_override = mat_alu
		nozzle_node.add_child(noz_cone)
		# Steering linkage fin
		_add_box(nozzle_node, Vector3(0.012, 0.058, 0.072), Vector3(0.0, 0.044, 0.042), mat_accent)

		# Hinged Reverse Bucket (pivots down around X over nozzle exit when reversing)
		bucket_node = Node3D.new()
		bucket_node.name = "ReverseBucket"
		bucket_node.position = Vector3(0.0, 0.002, half_l + 0.070)
		root.add_child(bucket_node)

		for side in [-1.0, 1.0]:
			_add_box(bucket_node, Vector3(0.010, 0.018, 0.086), Vector3(side * 0.054, 0.006, 0.038), mat_dark_steel)
		_add_box(bucket_node, Vector3(0.114, 0.016, 0.068), Vector3(0.0, 0.018, 0.080), mat_accent)
		var scoop_lip := _add_box(bucket_node, Vector3(0.112, 0.052, 0.016), Vector3(0.0, -0.006, 0.112), mat_dark_steel)
		scoop_lip.rotation_degrees = Vector3(24.0, 0.0, 0.0)
	else:
		# Twin ducted Degz Utras thrusters under stern (scaled proportionally with central beam)
		var thr_x: float = clampf(central_beam * 0.36, 0.16, 0.27)
		var kort_mesh: ArrayMesh = ProceduralMeshes.build_hollow_kort_nozzle(0.046, 0.056, 0.082, 20)
		var blade_mesh: ArrayMesh = ProceduralMeshes.build_twisted_propeller_blade(0.013, 0.042, 0.021, 36.0, 18.0)

		for side in [-1.0, 1.0]:
			var pod := Node3D.new()
			pod.name = "UtrasThruster_%s" % ("Stbd" if side > 0.0 else "Port")
			pod.position = Vector3(side * thr_x, keel_y_ref + 0.015, half_l * 0.70)
			root.add_child(pod)

			# Hydrodynamic mounting pylon to hull underside
			_add_box(pod, Vector3(0.016, 0.082, 0.056), Vector3(0.0, 0.072, 0.0), mat_dark_steel)
			# Hollow Kort nozzle shroud
			var duct := MeshInstance3D.new()
			duct.mesh = kort_mesh
			duct.material_override = mat_dark_steel
			pod.add_child(duct)
			# Center brushless motor stator hub
			_add_cyl(pod, 0.018, 0.068, Vector3.ZERO, Vector3(90.0, 0.0, 0.0), mat_alu, 12)

			# Spinning 3-blade propeller
			var prop := Node3D.new()
			prop.name = "Propeller"
			prop.position = Vector3(0.0, 0.0, 0.005)
			pod.add_child(prop)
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
		"nozzle_node": nozzle_node,
		"bucket_node": bucket_node,
		"led_lights": led_lights,
		"led_bar_mat": led_bar_mat,
		"winch_drum": winch_drum,
		"recovery_beacon_nodes": recovery_beacon_nodes,
		"recovery_beacon_mat": recovery_beacon_mat,
		"cradle_anchor": cradle_anchor,
		"winch_anchor": winch_anchor,
	}


static func _build_deep_v_hull_mesh(
	length: float,
	beam: float,
	scale_h: float,
	bay_z_start: float = 99.0,
	bay_floor_y: float = 0.015,
	bay_half_w: float = 0.22
) -> ArrayMesh:
	var has_bay: bool = bay_z_start < (length * 0.45)
	var key: String = "kemi_v2_%.3f_%.3f_%.3f_%.3f_%.3f_%.3f" % [length, beam, scale_h, bay_z_start if has_bay else 99.0, bay_floor_y, bay_half_w]
	if _hull_mesh_cache.has(key):
		return _hull_mesh_cache[key] as ArrayMesh

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var hl: float = length * 0.5
	var hb: float = beam * 0.5

	# Build longitudinal stations; insert crisp bulkhead transition when stern bay is enabled
	var stations: Array[Dictionary] = []
	var base_specs := [
		[-1.00, 0.03, 0.024, 0.052, 0.184],
		[-0.74, 0.50, -0.125, -0.042, 0.168],
		[-0.42, 0.86, -0.164, -0.072, 0.154],
		[-0.08, 1.00, -0.168, -0.076, 0.144],
		[0.32, 0.99, -0.162, -0.072, 0.142],
		[0.72, 0.95, -0.152, -0.064, 0.142],
		[1.00, 0.90, -0.142, -0.056, 0.144],
	]

	var z_list: Array[float] = []
	for sp in base_specs:
		z_list.append(float(sp[0]) * hl)
	if has_bay:
		var zb0: float = clampf(bay_z_start - 0.006, -hl * 0.20, hl * 0.75)
		var zb1: float = clampf(bay_z_start + 0.012, zb0 + 0.010, hl * 0.80)
		z_list.append(zb0)
		z_list.append(zb1)
		z_list.sort()
		# Deduplicate nearly identical Z stations
		var dedup: Array[float] = []
		for zv in z_list:
			if dedup.is_empty() or absf(zv - dedup[dedup.size() - 1]) > 0.005:
				dedup.append(zv)
		z_list = dedup

	for zv in z_list:
		var z_norm: float = clampf(zv / maxf(0.01, hl), -1.0, 1.0)
		var wm: float = _interp_station(base_specs, z_norm, 1)
		var ky: float = _interp_station(base_specs, z_norm, 2) * scale_h
		var cy: float = _interp_station(base_specs, z_norm, 3) * scale_h
		var dy: float = _interp_station(base_specs, z_norm, 4) * scale_h
		var in_bay: bool = has_bay and (zv >= bay_z_start + 0.004)
		stations.append({"z": zv, "w": hb * wm, "ky": ky, "cy": cy, "dy": dy, "in_bay": in_bay})

	var rings: Array[Array] = []
	for s_d in stations:
		var z: float = float(s_d["z"])
		var w: float = float(s_d["w"])
		var ky: float = float(s_d["ky"])
		var cy: float = float(s_d["cy"])
		var dy: float = float(s_d["dy"])
		var in_bay: bool = bool(s_d["in_bay"])
		var chine_w: float = w * 0.88
		var inner_w: float = minf(bay_half_w, w * 0.78) if has_bay else (w * 0.65)
		var well_y: float = bay_floor_y if in_bay else dy
		var crown: float = 0.0 if in_bay else (0.016 * scale_h)
		rings.append([
			Vector3(0.0, ky, z),               # 0: keel
			Vector3(chine_w, cy, z),           # 1: stbd chine
			Vector3(w, dy, z),                 # 2: stbd outer gunwale
			Vector3(inner_w, dy, z),           # 3: stbd inner gunwale lip
			Vector3(inner_w, well_y, z),       # 4: stbd bay corner
			Vector3(0.0, well_y + crown, z),   # 5: deck/bay center
			Vector3(-inner_w, well_y, z),      # 6: port bay corner
			Vector3(-inner_w, dy, z),          # 7: port inner gunwale lip
			Vector3(-w, dy, z),                # 8: port outer gunwale
			Vector3(-chine_w, cy, z),          # 9: port chine
		])

	var pts_n: int = 10
	for i in range(rings.size() - 1):
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		for k in range(pts_n):
			var kn: int = (k + 1) % pts_n
			_add_quad(st, r0[k] as Vector3, r0[kn] as Vector3, r1[kn] as Vector3, r1[k] as Vector3)

	# Cap bow nose tip
	var bow_ring: Array = rings[0]
	var bow_c := Vector3(0.0, 0.088 * scale_h, -hl - 0.010)
	for k in range(pts_n):
		var kn: int = (k + 1) % pts_n
		st.add_vertex(bow_ring[kn] as Vector3)
		st.add_vertex(bow_ring[k] as Vector3)
		st.add_vertex(bow_c)

	# Cap stern transom (U-shaped open stern bay if recessed bay enabled, else full transom)
	var sr: Array = rings[rings.size() - 1]
	if has_bay:
		# Starboard and port raised gunwale transom end-caps
		_add_quad(st, sr[1] as Vector3, sr[2] as Vector3, sr[3] as Vector3, sr[4] as Vector3)
		_add_quad(st, sr[6] as Vector3, sr[7] as Vector3, sr[8] as Vector3, sr[9] as Vector3)
		# Lower solid transom below recessed bay floor
		var lower_c := Vector3(0.0, ((sr[0] as Vector3).y + (sr[5] as Vector3).y) * 0.5, hl)
		var lower_loop: Array = [sr[0], sr[1], sr[4], sr[5], sr[6], sr[9]]
		for li in range(lower_loop.size()):
			var ln: int = (li + 1) % lower_loop.size()
			st.add_vertex(lower_loop[li] as Vector3)
			st.add_vertex(lower_c)
			st.add_vertex(lower_loop[ln] as Vector3)
	else:
		var stern_c := Vector3(0.0, 0.0, hl)
		for k in range(pts_n):
			var kn: int = (k + 1) % pts_n
			st.add_vertex(sr[k] as Vector3)
			st.add_vertex(stern_c)
			st.add_vertex(sr[kn] as Vector3)

	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	_hull_mesh_cache[key] = mesh
	return mesh


static func _interp_station(specs: Array, z_norm: float, col: int) -> float:
	if z_norm <= float(specs[0][0]):
		return float(specs[0][col])
	for i in range(specs.size() - 1):
		var z0: float = float(specs[i][0])
		var z1: float = float(specs[i + 1][0])
		if z_norm <= z1:
			var t: float = clampf((z_norm - z0) / maxf(1e-5, z1 - z0), 0.0, 1.0)
			return lerpf(float(specs[i][col]), float(specs[i + 1][col]), t)
	return float(specs[specs.size() - 1][col])


static func _build_outrigger_pontoon_mesh(length: float, width: float, scale_h: float) -> ArrayMesh:
	var key: String = "kemi_out2_%.3f_%.3f_%.3f" % [length, width, scale_h]
	if _hull_mesh_cache.has(key):
		return _hull_mesh_cache[key] as ArrayMesh
	var mesh := _build_deep_v_hull_mesh(length, width, scale_h, 99.0, 0.0, 0.05)
	_hull_mesh_cache[key] = mesh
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
