class_name BlueROV2Model
extends RefCounted

## High-detail PBR procedural 3D ROV builder supporting 5 parametric chassis archetypes:
##   - open_frame (Tactical 6x Open-Frame ROV)
##   - heavy_work (8x Heavy Work-Class ROV)
##   - torpedo    (Low-Drag Hydrodynamic AUV/ROV Hybrid)
##   - catamaran  (Twin-Hull Work-Class Heavy ROV)
##   - micro_sphere (Compact Spherical Inspection Drone)
## Plus true hollow airfoil Kort Nozzle thrusters, twisted 3-blade propellers,
## rotating Ping360 sonar turret, 4-beam DVL array & articulated Newton Subsea Gripper.


static func build_bluerov2(is_heavy: bool, fairing_color: Color = Color(0.76, 0.11, 0.14)) -> Dictionary:
	var tmp_cfg: ROVConfig = ROVConfig.create_bluerov2_heavy() if is_heavy else ROVConfig.create_bluerov2_standard()
	tmp_cfg.hull_color = fairing_color
	return build_vehicle(tmp_cfg)


static func build_vehicle(cfg: ROVConfig) -> Dictionary:
	if cfg != null and cfg.cad_file_path.is_empty() and ROVAssetLoader.has_builtin_glb(cfg.variant_id):
		var glb_res: Dictionary = ROVAssetLoader.build_builtin_rov(cfg)
		if bool(glb_res.get("ok", false)):
			return glb_res
	match cfg.chassis_type:
		"torpedo":
			return _build_torpedo_rov(cfg)
		"catamaran":
			return _build_catamaran_rov(cfg)
		"micro_sphere":
			return _build_micro_sphere_rov(cfg)
		_:
			var is_heavy: bool = (cfg.chassis_type == "heavy_work" or cfg.variant_id == "bluerov2_heavy" or cfg.thrusters.size() >= 8)
			return _build_open_frame_rov(cfg, is_heavy)


static func _build_open_frame_rov(cfg: ROVConfig, is_heavy: bool) -> Dictionary:
	var root := Node3D.new()
	root.name = "TacticalROV_Heavy" if is_heavy else "TacticalROV_Standard"

	var width: float = clampf(cfg.hull_size_hint.x, 0.24, 0.72)
	var height: float = clampf(cfg.hull_size_hint.y, 0.18, 0.48)
	var length: float = clampf(cfg.hull_size_hint.z, 0.32, 0.85)
	if is_heavy and width < 0.39:
		width = 0.420
	var half_w: float = width * 0.5
	var sy: float = height / 0.254
	var sz: float = length / 0.457

	# Rich Procedural PBR Materials (Carbon Fiber, Brushed Aluminum, Syntactic Foam, Hazard Stripes, Acrylic)
	var mat_fairing: StandardMaterial3D = PBRMaterials.get_syntactic_foam(cfg.hull_color, 3.8)
	var mat_carbon: StandardMaterial3D = PBRMaterials.get_carbon_fiber(Color(0.14, 0.15, 0.16), 5.0)
	var mat_alu: StandardMaterial3D = PBRMaterials.get_brushed_metal(Color(0.44, 0.47, 0.49), 0.84, 0.26, 4.0)
	var mat_bolt: StandardMaterial3D = PBRMaterials.get_brushed_metal(Color(0.76, 0.78, 0.80), 0.92, 0.20, 6.0)
	var mat_acrylic: StandardMaterial3D = PBRMaterials.get_acrylic_glass()
	var mat_hazard: StandardMaterial3D = PBRMaterials.get_hazard_stripe(Color(0.78, 0.15, 0.19), Color(0.16, 0.18, 0.19), 4.0)
	var mat_pcb := PBRMaterials.get_carbon_fiber(Color(0.10, 0.34, 0.20), 8.0)
	var mat_led_green: StandardMaterial3D = PBRMaterials.get_emissive_led(Color(0.16, 0.72, 0.44), 1.3)
	var mat_led_red: StandardMaterial3D = PBRMaterials.get_emissive_led(Color(0.88, 0.18, 0.22), 1.4)
	var mat_batt := PBRMaterials.get_syntactic_foam(Color(0.78, 0.16, 0.18), 4.0)

	# 1) Carbon-Fiber Side Chassis Plates, Lower Skids, Bumpers & Lead Ballast Bricks
	var plate_x: float = half_w - 0.022
	for sx in [-plate_x, plate_x]:
		var side_plate := _add_box(root, Vector3(0.013, 0.194 * sy, 0.41 * sz), Vector3(sx, -0.006 * sy, 0.0), mat_carbon)
		side_plate.name = "SidePlate"
		# Reinforced upper/lower frame rails + beveled skid runner
		_add_box(root, Vector3(0.028, 0.016 * sy, 0.46 * sz), Vector3(sx, -0.118 * sy, 0.0), mat_carbon)
		_add_box(root, Vector3(0.032, 0.024 * sy, 0.048 * sz), Vector3(sx, -0.118 * sy, -0.215 * sz), mat_hazard)
		_add_box(root, Vector3(0.032, 0.024 * sy, 0.048 * sz), Vector3(sx, -0.118 * sy, 0.215 * sz), mat_alu)

		# Hex mounting bolts along side plates
		for bz in [-0.15, -0.05, 0.05, 0.15]:
			_add_cyl(root, 0.005, 0.018, Vector3(sx, 0.052 * sy, bz * sz), Vector3(0.0, 0.0, 90.0), mat_bolt, 6)
			_add_cyl(root, 0.005, 0.018, Vector3(sx, -0.088 * sy, bz * sz), Vector3(0.0, 0.0, 90.0), mat_bolt, 6)

	# Brushed aluminum crossbars & rear tether strain-relief gantry
	for cz in [-0.16, 0.0, 0.16]:
		_add_cyl(root, 0.009, plate_x * 2.04, Vector3(0.0, -0.095 * sy, cz * sz), Vector3(0.0, 0.0, 90.0), mat_alu)
		_add_cyl(root, 0.008, plate_x * 2.02, Vector3(0.0, 0.055 * sy, cz * sz), Vector3(0.0, 0.0, 90.0), mat_alu)

	# 2) Modular Cuttable / Movable Syntactic Foam Blocks & Free Ballast Bricks + Nose Bow Bumper
	var fb_res: Dictionary = build_modular_foam_and_ballast(root, cfg, mat_fairing, mat_alu, mat_carbon)
	var bow_fair := MeshInstance3D.new()
	bow_fair.mesh = ProceduralMeshes.build_beveled_fairing((width - 0.020) * 0.90, 0.036 * sy, 0.082 * sz, 0.012)
	bow_fair.position = Vector3(0.0, 0.078 * sy, -0.190 * sz)
	bow_fair.rotation_degrees = Vector3(14.0, 0.0, 0.0)
	bow_fair.material_override = mat_carbon
	root.add_child(bow_fair)

	# Port (-X) = Red nav strip, Starboard (+X) = Green nav strip on shoulder rails
	for side_i in [-1.0, 1.0]:
		var sx_n: float = side_i * (half_w - 0.014)
		var nav_mat: StandardMaterial3D = mat_led_green if side_i > 0.0 else mat_led_red
		_add_box(root, Vector3(0.006, 0.008, 0.22 * sz), Vector3(sx_n, 0.068 * sy, -0.02 * sz), nav_mat)

	# 3) 4" Electronics Enclosure (Acrylic vs Aluminum 6061) + Dual O-Ring Flanges + Internal PCB & Gimbal Camera
	var encl_mat_s: String = str(cfg.enclosure.get("material", "acrylic"))
	var mat_encl: Material = mat_alu if encl_mat_s == "aluminum" else mat_acrylic
	_add_cyl(root, 0.056, 0.29 * sz, Vector3(0.0, 0.012 * sy, 0.015 * sz), Vector3(90.0, 0.0, 0.0), mat_encl, 24)
	_add_cyl(root, 0.060, 0.022, Vector3(0.0, 0.012 * sy, -0.125 * sz), Vector3(90.0, 0.0, 0.0), mat_alu, 24)
	_add_cyl(root, 0.060, 0.028, Vector3(0.0, 0.012 * sy, 0.165 * sz), Vector3(90.0, 0.0, 0.0), mat_alu, 24)
	_add_cyl(root, 0.0615, 0.005, Vector3(0.0, 0.012 * sy, -0.118 * sz), Vector3(90.0, 0.0, 0.0), mat_led_red, 24)
	_add_cyl(root, 0.0615, 0.005, Vector3(0.0, 0.012 * sy, 0.155 * sz), Vector3(90.0, 0.0, 0.0), mat_led_green, 24)

	# Internal electronics stack (Flight controller, ESC rails, heartbeat status LEDs)
	_add_box(root, Vector3(0.070, 0.008, 0.20 * sz), Vector3(0.0, 0.002 * sy, 0.02 * sz), mat_pcb)
	_add_box(root, Vector3(0.054, 0.015, 0.085 * sz), Vector3(0.0, 0.020 * sy, 0.04 * sz), mat_alu)
	_add_box(root, Vector3(0.010, 0.008, 0.010), Vector3(0.020, 0.029 * sy, -0.02 * sz), mat_led_green)
	_add_box(root, Vector3(0.010, 0.008, 0.010), Vector3(-0.020, 0.029 * sy, -0.02 * sz), mat_led_red)

	# Front optical dome + gimbal camera
	var dome := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.056
	sph.height = 0.112
	sph.radial_segments = 24
	sph.rings = 14
	dome.mesh = sph
	dome.material_override = mat_acrylic
	dome.position = Vector3(0.0, 0.012 * sy, -0.132 * sz)
	root.add_child(dome)

	var cam_gimbal := _build_camera_gimbal(Vector3(0.0, 0.012 * sy, -0.136 * sz), mat_alu, mat_carbon, mat_led_green)
	root.add_child(cam_gimbal)

	# 4) 3" Lower Battery Tube + 4S High-Discharge Pack
	_add_cyl(root, 0.042, 0.25 * sz, Vector3(0.0, -0.072 * sy, 0.015 * sz), Vector3(90.0, 0.0, 0.0), mat_acrylic, 20)
	_add_cyl(root, 0.045, 0.018, Vector3(0.0, -0.072 * sy, -0.110 * sz), Vector3(90.0, 0.0, 0.0), mat_alu, 20)
	_add_cyl(root, 0.045, 0.022, Vector3(0.0, -0.072 * sy, 0.140 * sz), Vector3(90.0, 0.0, 0.0), mat_alu, 20)
	_add_cyl(root, 0.032, 0.19 * sz, Vector3(0.0, -0.072 * sy, 0.015 * sz), Vector3(90.0, 0.0, 0.0), mat_batt, 16)

	# 5) Lumen Subsea LED Light Pods + Modular Detachable Equipment (Sonar, DVL, Ping1D, Lasers, AuxCam, Gripper/Arm, Extra Batt)
	var lamp_lenses: Array[MeshInstance3D] = _build_light_housings(root, cfg, mat_alu, mat_carbon)
	var acc_res: Dictionary = build_modular_accessories(root, cfg, sy, sz, mat_alu, mat_carbon, mat_hazard, mat_led_green, mat_batt, false)

	var aabb := AABB(Vector3(-half_w - 0.04, -height * 0.5, -length * 0.52), Vector3(width + 0.08, height, length * 1.04))
	var box_shape := BoxShape3D.new()
	box_shape.size = aabb.size

	return {
		"ok": true,
		"node": root,
		"aabb": aabb,
		"collision_shape": box_shape,
		"volume_liters": cfg.displaced_volume_liters,
		"triangle_count": 1850,
		"camera_gimbal": cam_gimbal,
		"sonar_head": acc_res.get("sonar_head"),
		"lamp_lenses": lamp_lenses,
		"jaw_left": acc_res.get("jaw_left"),
		"jaw_right": acc_res.get("jaw_right"),
		"grab_anchor": acc_res.get("grab_anchor"),
		"foam_nodes": fb_res.get("foam_nodes", []),
		"ballast_nodes": fb_res.get("ballast_nodes", []),
	}


static func _build_torpedo_rov(cfg: ROVConfig) -> Dictionary:
	var root := Node3D.new()
	root.name = "TorpedoHybridROV"
	var length: float = clampf(cfg.hull_size_hint.z, 0.55, 1.40)
	var rad: float = clampf(cfg.hull_size_hint.x * 0.44, 0.075, 0.18)

	var mat_hull := PBRMaterials.get_carbon_fiber(cfg.hull_color.lerp(Color(0.10, 0.12, 0.11), 0.35), 4.0)
	var mat_alu := PBRMaterials.get_brushed_metal(Color(0.24, 0.26, 0.25), 0.88, 0.22, 4.0)
	var mat_led_g := PBRMaterials.get_emissive_led(cfg.accent_color, 2.4)
	var mat_led_r := PBRMaterials.get_emissive_led(Color(0.98, 0.16, 0.18), 2.2)
	var mat_acrylic := PBRMaterials.get_acrylic_glass()

	var body := MeshInstance3D.new()
	body.mesh = ProceduralMeshes.build_torpedo_hull(length, rad, 26)
	body.material_override = mat_hull
	root.add_child(body)

	# Structural anodized clamping rings + racing/tactical accent rings
	for zf in [-0.22, 0.0, 0.22]:
		_add_cyl(root, rad * 1.03, 0.022, Vector3(0.0, 0.0, zf * length), Vector3(90.0, 0.0, 0.0), mat_alu, 24)
	_add_cyl(root, rad * 1.04, 0.008, Vector3(0.0, 0.0, -0.18 * length), Vector3(90.0, 0.0, 0.0), mat_led_r, 24)
	_add_cyl(root, rad * 1.04, 0.008, Vector3(0.0, 0.0, 0.18 * length), Vector3(90.0, 0.0, 0.0), mat_led_g, 24)

	# Hydrodynamic cruciform tail stabilizer fins (4x)
	for fi in range(4):
		var piv := Node3D.new()
		piv.position = Vector3(0.0, 0.0, length * 0.33)
		piv.rotation_degrees = Vector3(0.0, 0.0, float(fi) * 90.0 + 45.0)
		_add_box(piv, Vector3(0.008, rad * 1.45, 0.14), Vector3(0.0, rad * 0.95, 0.0), mat_alu)
		root.add_child(piv)

	# Front acrylic nose dome + gimbal
	var dome := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = rad * 0.72
	sph.height = rad * 1.44
	dome.mesh = sph
	dome.material_override = mat_acrylic
	dome.position = Vector3(0.0, 0.0, -length * 0.45)
	root.add_child(dome)
	var cam_gimbal := _build_camera_gimbal(Vector3(0.0, 0.0, -length * 0.44), mat_alu, mat_hull, mat_led_g)
	root.add_child(cam_gimbal)

	var mat_haz := PBRMaterials.get_hazard_stripe(Color(0.78, 0.15, 0.19), Color(0.16, 0.18, 0.19), 4.0)
	var mat_batt := PBRMaterials.get_syntactic_foam(Color(0.78, 0.16, 0.18), 4.0)
	var fb_res := build_modular_foam_and_ballast(root, cfg, mat_hull, mat_alu, mat_hull)
	var lamp_lenses := _build_light_housings(root, cfg, mat_alu, mat_hull)
	var acc_res := build_modular_accessories(root, cfg, 1.0, length / 0.457, mat_alu, mat_hull, mat_haz, mat_led_g, mat_batt, false)

	var aabb := AABB(Vector3(-rad * 1.3, -rad * 1.2, -length * 0.5), Vector3(rad * 2.6, rad * 2.4, length))
	var box_shape := BoxShape3D.new()
	box_shape.size = aabb.size
	return {
		"ok": true, "node": root, "aabb": aabb, "collision_shape": box_shape,
		"volume_liters": cfg.displaced_volume_liters, "triangle_count": 1400,
		"camera_gimbal": cam_gimbal, "sonar_head": acc_res.get("sonar_head"), "lamp_lenses": lamp_lenses,
		"jaw_left": acc_res.get("jaw_left"), "jaw_right": acc_res.get("jaw_right"), "grab_anchor": acc_res.get("grab_anchor"),
		"foam_nodes": fb_res.get("foam_nodes", []), "ballast_nodes": fb_res.get("ballast_nodes", []),
	}


static func _build_catamaran_rov(cfg: ROVConfig) -> Dictionary:
	var root := Node3D.new()
	root.name = "CatamaranWorkROV"
	var w: float = clampf(cfg.hull_size_hint.x, 0.44, 0.95)
	var h: float = clampf(cfg.hull_size_hint.y, 0.24, 0.55)
	var l: float = clampf(cfg.hull_size_hint.z, 0.50, 1.10)

	var mat_fair := PBRMaterials.get_syntactic_foam(cfg.hull_color, 3.2)
	var mat_carbon := PBRMaterials.get_carbon_fiber(Color(0.09, 0.10, 0.10), 4.5)
	var mat_alu := PBRMaterials.get_brushed_metal(Color(0.24, 0.26, 0.25), 0.85, 0.25, 3.5)
	var mat_haz := PBRMaterials.get_hazard_stripe(Color(0.95, 0.16, 0.18), Color(0.05, 0.06, 0.05), 3.5)
	var mat_led_g := PBRMaterials.get_emissive_led(cfg.accent_color, 2.4)
	var mat_led_r := PBRMaterials.get_emissive_led(Color(0.98, 0.16, 0.18), 2.2)

	# Twin sculpted syntactic buoyancy pontoons + under-skids
	for side in [-1.0, 1.0]:
		var px: float = side * (w * 0.34)
		var pod := MeshInstance3D.new()
		pod.mesh = ProceduralMeshes.build_beveled_fairing(w * 0.30, h * 0.36, l * 0.94, 0.022)
		pod.position = Vector3(px, h * 0.26, 0.0)
		pod.material_override = mat_fair
		root.add_child(pod)

		_add_box(root, Vector3(0.036, h * 0.52, l * 0.84), Vector3(px, -h * 0.10, 0.0), mat_carbon)
		_add_box(root, Vector3(0.065, 0.024, l * 0.96), Vector3(px, -h * 0.44, 0.0), mat_alu)
		_add_box(root, Vector3(0.070, 0.030, 0.065), Vector3(px, -h * 0.44, -l * 0.46), mat_haz)
		_add_box(root, Vector3(0.008, 0.012, l * 0.56), Vector3(px + side * (w * 0.155), h * 0.26, 0.0), mat_led_g if side > 0.0 else mat_led_r)

	# Center structural bridge truss & heavy pressure canister
	_add_box(root, Vector3(w * 0.72, 0.028, l * 0.62), Vector3(0.0, h * 0.08, 0.0), mat_carbon)
	_add_cyl(root, 0.072, l * 0.55, Vector3(0.0, -0.02, 0.04), Vector3(90.0, 0.0, 0.0), mat_alu, 24)
	_add_cyl(root, 0.076, 0.022, Vector3(0.0, -0.02, -l * 0.24), Vector3(90.0, 0.0, 0.0), mat_led_r, 24)

	var cam_gimbal := _build_camera_gimbal(Vector3(0.0, 0.02, -l * 0.35), mat_alu, mat_carbon, mat_led_g)
	root.add_child(cam_gimbal)
	var mat_batt := PBRMaterials.get_syntactic_foam(Color(0.78, 0.16, 0.18), 4.0)
	var fb_res := build_modular_foam_and_ballast(root, cfg, mat_fair, mat_alu, mat_carbon)
	var lamp_lenses := _build_light_housings(root, cfg, mat_alu, mat_carbon)
	var acc_res := build_modular_accessories(root, cfg, h / 0.254, l / 0.457, mat_alu, mat_carbon, mat_haz, mat_led_g, mat_batt, false)

	var aabb := AABB(Vector3(-w * 0.52, -h * 0.5, -l * 0.5), Vector3(w * 1.04, h, l))
	var box_shape := BoxShape3D.new()
	box_shape.size = aabb.size
	return {
		"ok": true, "node": root, "aabb": aabb, "collision_shape": box_shape,
		"volume_liters": cfg.displaced_volume_liters, "triangle_count": 1950,
		"camera_gimbal": cam_gimbal, "sonar_head": acc_res.get("sonar_head"), "lamp_lenses": lamp_lenses,
		"jaw_left": acc_res.get("jaw_left"), "jaw_right": acc_res.get("jaw_right"), "grab_anchor": acc_res.get("grab_anchor"),
		"foam_nodes": fb_res.get("foam_nodes", []), "ballast_nodes": fb_res.get("ballast_nodes", []),
	}


static func _build_micro_sphere_rov(cfg: ROVConfig) -> Dictionary:
	var root := Node3D.new()
	root.name = "MicroSphereROV"
	var r: float = clampf(cfg.hull_size_hint.x * 0.45, 0.085, 0.18)

	var mat_shell := PBRMaterials.get_syntactic_foam(cfg.hull_color, 4.5)
	var mat_carbon := PBRMaterials.get_carbon_fiber(Color(0.09, 0.10, 0.10), 6.0)
	var mat_alu := PBRMaterials.get_brushed_metal(Color(0.24, 0.26, 0.25), 0.86, 0.24, 4.0)
	var mat_acrylic := PBRMaterials.get_acrylic_glass()
	var mat_led := PBRMaterials.get_emissive_led(cfg.accent_color, 2.6)

	var hull_sph := MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = r
	sp.height = r * 1.92
	sp.radial_segments = 28
	sp.rings = 16
	hull_sph.mesh = sp
	hull_sph.material_override = mat_shell
	root.add_child(hull_sph)

	# Equatorial carbon bumper ring + glowing tactical band
	var torus_m := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = r * 0.92
	tor.outer_radius = r * 1.12
	torus_m.mesh = tor
	torus_m.material_override = mat_carbon
	root.add_child(torus_m)

	_add_cyl(root, r * 1.03, 0.008, Vector3(0.0, r * 0.24, 0.0), Vector3.ZERO, mat_led, 28)

	# Front viewing dome
	var dome := MeshInstance3D.new()
	var dsp := SphereMesh.new()
	dsp.radius = r * 0.56
	dsp.height = r * 1.12
	dome.mesh = dsp
	dome.position = Vector3(0.0, 0.0, -r * 0.72)
	dome.material_override = mat_acrylic
	root.add_child(dome)

	var cam_gimbal := _build_camera_gimbal(Vector3(0.0, 0.0, -r * 0.75), mat_alu, mat_carbon, mat_led)
	root.add_child(cam_gimbal)
	var mat_haz := PBRMaterials.get_hazard_stripe(Color(0.78, 0.15, 0.19), Color(0.16, 0.18, 0.19), 4.0)
	var mat_batt := PBRMaterials.get_syntactic_foam(Color(0.78, 0.16, 0.18), 4.0)
	var fb_res := build_modular_foam_and_ballast(root, cfg, mat_shell, mat_alu, mat_carbon)
	var lamp_lenses := _build_light_housings(root, cfg, mat_alu, mat_carbon)
	var acc_res := build_modular_accessories(root, cfg, 0.85, 0.65, mat_alu, mat_carbon, mat_haz, mat_led, mat_batt, false)

	var aabb := AABB(Vector3(-r * 1.2, -r * 1.1, -r * 1.2), Vector3(r * 2.4, r * 2.2, r * 2.4))
	var sph_shape := SphereShape3D.new()
	sph_shape.radius = r * 1.05
	return {
		"ok": true, "node": root, "aabb": aabb, "collision_shape": sph_shape,
		"volume_liters": cfg.displaced_volume_liters, "triangle_count": 1100,
		"camera_gimbal": cam_gimbal, "sonar_head": acc_res.get("sonar_head"), "lamp_lenses": lamp_lenses,
		"jaw_left": acc_res.get("jaw_left"), "jaw_right": acc_res.get("jaw_right"), "grab_anchor": acc_res.get("grab_anchor"),
		"foam_nodes": fb_res.get("foam_nodes", []), "ballast_nodes": fb_res.get("ballast_nodes", []),
	}


static func _build_camera_gimbal(pos: Vector3, mat_alu: Material, mat_dark: Material, mat_led: Material) -> Node3D:
	var g := Node3D.new()
	g.name = "CameraGimbal"
	g.position = pos
	_add_box(g, Vector3(0.038, 0.034, 0.036), Vector3.ZERO, mat_alu)
	_add_cyl(g, 0.014, 0.022, Vector3(0.0, 0.0, -0.022), Vector3(90.0, 0.0, 0.0), mat_dark, 18)
	_add_cyl(g, 0.0155, 0.004, Vector3(0.0, 0.0, -0.030), Vector3(90.0, 0.0, 0.0), mat_led, 18)
	return g


static func _build_ping360_turret(parent: Node3D, pos: Vector3, mat_alu: Material, mat_dark: Material, mat_led: Material) -> Node3D:
	var base := Node3D.new()
	base.name = "Ping360Sonar"
	base.position = pos
	_add_cyl(base, 0.028, 0.022, Vector3.ZERO, Vector3.ZERO, mat_alu, 20)
	var head := Node3D.new()
	head.name = "SonarHead"
	head.position = Vector3(0.0, 0.022, 0.0)
	_add_cyl(head, 0.024, 0.026, Vector3.ZERO, Vector3.ZERO, mat_dark, 20)
	_add_box(head, Vector3(0.012, 0.014, 0.022), Vector3(0.0, 0.0, -0.018), mat_led)
	base.add_child(head)
	parent.add_child(base)
	return head


static func _build_dvl_pod(parent: Node3D, pos: Vector3, mat_alu: Material, mat_led: Material) -> void:
	var dvl := Node3D.new()
	dvl.name = "DVLPod"
	dvl.position = pos
	_add_cyl(dvl, 0.034, 0.022, Vector3.ZERO, Vector3.ZERO, mat_alu, 20)
	for i in range(4):
		var a: float = float(i) * PI * 0.5 + PI * 0.25
		_add_cyl(dvl, 0.009, 0.010, Vector3(cos(a) * 0.018, -0.012, sin(a) * 0.018), Vector3(sin(a) * 20.0, 0.0, -cos(a) * 20.0), mat_led, 12)
	parent.add_child(dvl)


static func _build_light_housings(parent: Node3D, cfg: ROVConfig, mat_alu: Material, mat_dark: Material) -> Array[MeshInstance3D]:
	var lenses: Array[MeshInstance3D] = []
	for l_dict in cfg.lights:
		if not bool(l_dict.get("enabled", true)):
			continue
		var lp_a: Array = l_dict.get("position", [0.0, 0.05, -0.20])
		var lr_a: Array = l_dict.get("rotation_deg", [-6.0, 0.0, 0.0])
		var lp := Vector3(float(lp_a[0]), float(lp_a[1]), float(lp_a[2]))
		var pod := Node3D.new()
		pod.name = "LumenLightPod"
		pod.position = lp
		pod.rotation_degrees = Vector3(float(lr_a[0]), float(lr_a[1]), float(lr_a[2]))
		_add_cyl(pod, 0.020, 0.042, Vector3(0.0, 0.0, 0.016), Vector3(90.0, 0.0, 0.0), mat_alu, 18)
		_add_cyl(pod, 0.022, 0.010, Vector3(0.0, 0.0, 0.0), Vector3(90.0, 0.0, 0.0), mat_dark, 18)
		var lens_mat := StandardMaterial3D.new()
		lens_mat.albedo_color = Color(0.96, 1.0, 0.95)
		lens_mat.emission_enabled = true
		lens_mat.emission = Color(0.90, 1.0, 0.92)
		lens_mat.emission_energy_multiplier = 2.2
		var lens := _add_cyl(pod, 0.016, 0.006, Vector3(0.0, 0.0, -0.006), Vector3(90.0, 0.0, 0.0), lens_mat, 18)
		parent.add_child(pod)
		lenses.append(lens)
	return lenses


static func build_modular_foam_and_ballast(
	parent: Node3D,
	cfg: ROVConfig,
	mat_foam_base: Material,
	mat_alu: Material,
	mat_dark: Material
) -> Dictionary:
	var foam_nodes: Array[Node3D] = []
	var ballast_nodes: Array[Node3D] = []

	var foam_list: Array[Dictionary] = cfg.foam_blocks
	if foam_list.is_empty() and cfg.cad_file_path.is_empty() and not cfg.use_modular_hydrostatics:
		var w_f: float = maxf(0.20, cfg.hull_size_hint.x - 0.020)
		var mi := MeshInstance3D.new()
		mi.mesh = ProceduralMeshes.build_beveled_fairing(w_f, 0.062, cfg.hull_size_hint.z * 0.85, 0.016)
		mi.position = Vector3(0.0, cfg.hull_size_hint.y * 0.37, 0.0)
		mi.material_override = mat_foam_base
		parent.add_child(mi)
		foam_nodes.append(mi)
	else:
		var mat_eps := PBRMaterials.get_syntactic_foam(Color(0.84, 0.78, 0.62), 3.6)
		var mat_epx := PBRMaterials.get_syntactic_foam(cfg.hull_color.lerp(Color(0.82, 0.42, 0.25), 0.35), 3.8)
		for fb in foam_list:
			if not bool(fb.get("enabled", true)):
				continue
			var pos_a: Array = fb.get("position", [0.0, 0.11, 0.0])
			var bsz_a: Array = fb.get("base_size_m", [0.14, 0.06, 0.11])
			var csc_a: Array = fb.get("cut_scale_xyz", [1.0, 1.0, 1.0])
			var sx_f: float = maxf(0.02, float(bsz_a[0]) * clampf(float(csc_a[0]), 0.1, 1.5))
			var sy_f: float = maxf(0.015, float(bsz_a[1]) * clampf(float(csc_a[1]), 0.1, 1.5))
			var sz_f: float = maxf(0.02, float(bsz_a[2]) * clampf(float(csc_a[2]), 0.1, 1.5))
			var gr: String = str(fb.get("grade", "syntactic_300m"))
			var fmat: Material = mat_eps if gr == "eps_30m" else (mat_epx if gr == "epoxy_100m" else mat_foam_base)
			var f_mi := MeshInstance3D.new()
			f_mi.name = "Foam_%s" % str(fb.get("id", "blk"))
			if not cfg.cad_file_path.is_empty():
				f_mi.mesh = ProceduralMeshes.build_flat_bottom_foam_block(sx_f, sy_f, sz_f, minf(0.007, minf(sx_f, sy_f) * 0.22))
			else:
				f_mi.mesh = ProceduralMeshes.build_beveled_fairing(sx_f, sy_f, sz_f, minf(0.014, minf(sx_f, sy_f) * 0.24))
			f_mi.position = Vector3(float(pos_a[0]), float(pos_a[1]), float(pos_a[2]))
			f_mi.material_override = fmat
			parent.add_child(f_mi)
			foam_nodes.append(f_mi)

	var mat_lead := PBRMaterials.get_brushed_metal(Color(0.24, 0.26, 0.30), 0.72, 0.42, 4.0)
	for bw in cfg.ballast_weights:
		if not bw.get("enabled", true):
			continue
		var pos_b: Array = bw.get("position", [0.0, -0.09, 0.0])
		var m_kg: float = maxf(0.01, float(bw.get("mass_kg", 0.20)))
		var dens: float = maxf(1000.0, float(bw.get("density_kg_m3", 11340.0)))
		var mat_kind: String = str(bw.get("material", "lead"))
		var vol_m3: float = m_kg / dens
		var side_m: float = clampf(pow(vol_m3, 1.0 / 3.0), 0.016, 0.085)
		var b_node := _add_box(
			parent,
			Vector3(side_m * 0.85, side_m * 0.62, side_m * 1.55),
			Vector3(float(pos_b[0]), float(pos_b[1]), float(pos_b[2])),
			mat_alu if mat_kind == "steel" else mat_lead
		)
		b_node.name = "Ballast_%s" % str(bw.get("id", "w"))
		_add_cyl(b_node, 0.004, side_m * 0.72, Vector3.ZERO, Vector3.ZERO, mat_dark, 8)
		ballast_nodes.append(b_node)

	return {"foam_nodes": foam_nodes, "ballast_nodes": ballast_nodes}


static func build_modular_accessories(
	parent: Node3D,
	cfg: ROVConfig,
	sy: float,
	sz: float,
	mat_alu: Material,
	mat_dark: Material,
	mat_haz: Material,
	mat_led_g: Material,
	mat_batt: Material,
	is_cad_overlay: bool
) -> Dictionary:
	var acc: Dictionary = cfg.accessories
	var sonar_head: Node3D = null
	var grip_res: Dictionary = {}

	# 1) Top Ping360 Sonar (or empty blanking clamp when unmounted!)
	var sonar_pos := Vector3(0.0, 0.134 * sy, -0.115 * sz)
	if is_cad_overlay:
		sonar_pos = HydrostaticAssemblySolver.ACCESSORY_SPECS["ping360_sonar"]["pos"] as Vector3
	if bool(acc.get("has_sonar", false)):
		sonar_head = _build_ping360_turret(parent, sonar_pos, mat_alu, mat_dark, mat_led_g)
		_add_cyl(parent, 0.004, 0.09, sonar_pos + Vector3(0.0, -0.038, 0.03), Vector3(38.0, 0.0, 0.0), mat_dark, 8)
	elif not is_cad_overlay:
		_add_cyl(parent, 0.016, 0.008, sonar_pos - Vector3(0.0, 0.018, 0.0), Vector3.ZERO, mat_alu, 14)

	# 2) Aft Bottom DVL-A50 (or empty T-slot bracket when unmounted!)
	var dvl_pos := Vector3(0.0, -0.112 * sy, 0.135 * sz)
	if is_cad_overlay:
		dvl_pos = HydrostaticAssemblySolver.ACCESSORY_SPECS["dvl_a50"]["pos"] as Vector3
	if bool(acc.get("has_dvl", false)):
		_build_dvl_pod(parent, dvl_pos, mat_alu, mat_led_g)
	elif not is_cad_overlay:
		_add_box(parent, Vector3(0.044, 0.006, 0.036), dvl_pos + Vector3(0.0, 0.010, 0.0), mat_dark)

	# 3) Bottom Ping1D Altimeter
	if bool(acc.get("has_altimeter", false)):
		var alt_pos := Vector3(0.0, -0.105 * sy, -0.04 * sz)
		if is_cad_overlay:
			alt_pos = HydrostaticAssemblySolver.ACCESSORY_SPECS["ping1d_altimeter"]["pos"] as Vector3
		var alt_pod := Node3D.new()
		alt_pod.name = "Ping1DAltimeter"
		alt_pod.position = alt_pos
		_add_cyl(alt_pod, 0.019, 0.034, Vector3.ZERO, Vector3.ZERO, mat_alu, 16)
		_add_cyl(alt_pod, 0.015, 0.008, Vector3(0.0, -0.019, 0.0), Vector3.ZERO, mat_led_g, 16)
		parent.add_child(alt_pod)

	# 4) Dual 10 cm Green Scaling Laser Diodes (visible only when mounted!)
	if bool(acc.get("has_lasers", false)):
		for lx in [-0.05, 0.05]:
			_add_cyl(parent, 0.007, 0.036, Vector3(lx, 0.014 * sy, -0.175 * sz), Vector3(90.0, 0.0, 0.0), mat_alu)
			_add_cyl(parent, 0.004, 0.005, Vector3(lx, 0.014 * sy, -0.194 * sz), Vector3(90.0, 0.0, 0.0), mat_led_g)

	# 5) Gripper / Heavy 5-DoF Manipulator / Empty Clamp
	var g_type: String = cfg.get_gripper_type()
	var grip_pos := Vector3(0.0, -0.078 * sy, -0.15 * sz)
	if is_cad_overlay:
		grip_pos = Vector3(0.0, -0.078, -0.15)
	if g_type == "newton":
		grip_res = _build_newton_gripper(parent, grip_pos, mat_alu, mat_dark, mat_haz)
	elif g_type == "heavy_arm_5dof":
		grip_res = _build_heavy_arm_5dof(parent, grip_pos + Vector3(0.0, -0.004, -0.02), mat_alu, mat_dark, mat_haz, mat_led_g)
	elif not is_cad_overlay:
		_add_box(parent, Vector3(0.044, 0.012, 0.032), Vector3(0.0, -0.078 * sy, -0.165 * sz), mat_dark)

	# 6) Extra 4S LiPo Battery Tube (mounted parallel under main frame when enabled)
	if bool(acc.get("extra_battery", false)):
		var bx: float = 0.088
		_add_cyl(parent, 0.040, 0.24 * sz, Vector3(bx, -0.088 * sy, 0.03 * sz), Vector3(90.0, 0.0, 0.0), mat_alu, 18)
		_add_cyl(parent, 0.034, 0.20 * sz, Vector3(bx, -0.088 * sy, 0.03 * sz), Vector3(90.0, 0.0, 0.0), mat_batt, 14)

	# 7) Optional Auxiliary Fixed Camera Pod (replaces tilt gimbal; oriented freely)
	var aux_raw: Variant = acc.get("aux_camera", {})
	if aux_raw is Dictionary and bool((aux_raw as Dictionary).get("enabled", false)):
		var aux_d := aux_raw as Dictionary
		var ap_a: Array = aux_d.get("position", [0.0, -0.108, -0.02])
		var ar_a: Array = aux_d.get("rotation_deg", [-90.0, 0.0, 0.0])
		var aux_pod := Node3D.new()
		aux_pod.name = "AuxFixedCameraPod"
		aux_pod.position = Vector3(float(ap_a[0]), float(ap_a[1]), float(ap_a[2]))
		aux_pod.rotation_degrees = Vector3(float(ar_a[0]), float(ar_a[1]), float(ar_a[2]))
		_add_box(aux_pod, Vector3(0.036, 0.032, 0.046), Vector3.ZERO, mat_dark)
		_add_cyl(aux_pod, 0.015, 0.018, Vector3(0.0, 0.0, -0.024), Vector3(90.0, 0.0, 0.0), mat_alu, 16)
		_add_cyl(aux_pod, 0.011, 0.005, Vector3(0.0, 0.0, -0.034), Vector3(90.0, 0.0, 0.0), mat_led_g, 14)
		parent.add_child(aux_pod)

	return {
		"sonar_head": sonar_head,
		"jaw_left": grip_res.get("jaw_left"),
		"jaw_right": grip_res.get("jaw_right"),
		"grab_anchor": grip_res.get("grab_anchor"),
	}


static func build_cad_modular_overlays(parent: Node3D, cfg: ROVConfig) -> Dictionary:
	var mat_fair := PBRMaterials.get_syntactic_foam(cfg.hull_color, 3.8)
	var mat_carbon := PBRMaterials.get_carbon_fiber(Color(0.14, 0.15, 0.16), 5.0)
	var mat_alu := PBRMaterials.get_brushed_metal(Color(0.44, 0.47, 0.49), 0.84, 0.26, 4.0)
	var mat_haz := PBRMaterials.get_hazard_stripe(Color(0.78, 0.15, 0.19), Color(0.16, 0.18, 0.19), 4.0)
	var mat_led_g := PBRMaterials.get_emissive_led(Color(0.16, 0.72, 0.44), 1.3)
	var mat_batt := PBRMaterials.get_syntactic_foam(Color(0.78, 0.16, 0.18), 4.0)
	var fb := build_modular_foam_and_ballast(parent, cfg, mat_fair, mat_alu, mat_carbon)
	var acc := build_modular_accessories(parent, cfg, 1.0, 1.0, mat_alu, mat_carbon, mat_haz, mat_led_g, mat_batt, true)
	var lenses := _build_light_housings(parent, cfg, mat_alu, mat_carbon)
	acc["lamp_lenses"] = lenses
	acc["foam_nodes"] = fb.get("foam_nodes", [])
	acc["ballast_nodes"] = fb.get("ballast_nodes", [])
	return acc


static func _build_heavy_arm_5dof(parent: Node3D, pos: Vector3, mat_alu: Material, mat_dark: Material, mat_haz: Material, mat_led: Material) -> Dictionary:
	# A CAD hull has no Blender slot. Mount the same joint hierarchy at its
	# accessory origin, keeping the procedural mesh as a missing-asset fallback.
	var rig := ROVAssetLoader._load_scene("res://assets/models/accessories/acc_heavy_arm_5dof.glb")
	if rig != null:
		rig.name = "ModularManipulator"
		rig.position = pos
		parent.add_child(rig)
		return {"jaw_left": ROVAssetLoader.find_prefix(rig, "JawLeft"),
			"jaw_right": ROVAssetLoader.find_prefix(rig, "JawRight"),
			"grab_anchor": ROVAssetLoader.find_prefix(rig, "GrabAnchor")}
	var arm_root := Node3D.new()
	arm_root.name = "HeavyArm5DoF"
	arm_root.position = pos
	# Base rotary actuator turret + lower heavy boom + wrist wrist-pitch + heavy claws
	_add_cyl(arm_root, 0.032, 0.056, Vector3(0.0, 0.0, -0.028), Vector3(90.0, 0.0, 0.0), mat_dark, 18)
	_add_box(arm_root, Vector3(0.044, 0.042, 0.115), Vector3(0.0, -0.012, -0.092), mat_alu)
	_add_box(arm_root, Vector3(0.052, 0.032, 0.075), Vector3(0.0, -0.008, -0.175), mat_haz)
	_add_cyl(arm_root, 0.012, 0.012, Vector3(0.0, 0.018, -0.155), Vector3.ZERO, mat_led, 12)

	var jaw_left := Node3D.new()
	jaw_left.position = Vector3(-0.020, -0.008, -0.212)
	jaw_left.rotation_degrees = Vector3(0.0, 24.0, 0.0)
	_add_box(jaw_left, Vector3(0.016, 0.026, 0.078), Vector3(-0.008, 0.0, -0.036), mat_alu)
	_add_box(jaw_left, Vector3(0.016, 0.022, 0.034), Vector3(0.004, 0.0, -0.074), mat_haz)
	arm_root.add_child(jaw_left)

	var jaw_right := Node3D.new()
	jaw_right.position = Vector3(0.020, -0.008, -0.212)
	jaw_right.rotation_degrees = Vector3(0.0, -24.0, 0.0)
	_add_box(jaw_right, Vector3(0.016, 0.026, 0.078), Vector3(0.008, 0.0, -0.036), mat_alu)
	_add_box(jaw_right, Vector3(0.016, 0.022, 0.034), Vector3(-0.004, 0.0, -0.074), mat_haz)
	arm_root.add_child(jaw_right)

	var grab_anchor := Node3D.new()
	grab_anchor.name = "GrabAnchor"
	grab_anchor.position = Vector3(0.0, -0.008, -0.265)
	arm_root.add_child(grab_anchor)
	parent.add_child(arm_root)
	return {"jaw_left": jaw_left, "jaw_right": jaw_right, "grab_anchor": grab_anchor}


static func _build_newton_gripper(parent: Node3D, pos: Vector3, mat_alu: Material, mat_dark: Material, mat_haz: Material) -> Dictionary:
	var gripper_base := Node3D.new()
	gripper_base.name = "NewtonGripper"
	gripper_base.position = pos
	_add_cyl(gripper_base, 0.018, 0.130, Vector3(0.0, 0.0, -0.055), Vector3(90.0, 0.0, 0.0), mat_alu, 18)
	_add_box(gripper_base, Vector3(0.052, 0.026, 0.024), Vector3(0.0, 0.0, -0.116), mat_dark)

	var jaw_left := Node3D.new()
	jaw_left.position = Vector3(-0.014, 0.0, -0.126)
	jaw_left.rotation_degrees = Vector3(0.0, 24.0, 0.0)
	_add_box(jaw_left, Vector3(0.011, 0.017, 0.060), Vector3(-0.006, 0.0, -0.028), mat_alu)
	_add_box(jaw_left, Vector3(0.011, 0.015, 0.026), Vector3(0.003, 0.0, -0.058), mat_haz)
	gripper_base.add_child(jaw_left)

	var jaw_right := Node3D.new()
	jaw_right.position = Vector3(0.014, 0.0, -0.126)
	jaw_right.rotation_degrees = Vector3(0.0, -24.0, 0.0)
	_add_box(jaw_right, Vector3(0.011, 0.017, 0.060), Vector3(0.006, 0.0, -0.028), mat_alu)
	_add_box(jaw_right, Vector3(0.011, 0.015, 0.026), Vector3(-0.003, 0.0, -0.058), mat_haz)
	gripper_base.add_child(jaw_right)

	var grab_anchor := Node3D.new()
	grab_anchor.name = "GrabAnchor"
	grab_anchor.position = Vector3(0.0, 0.0, -0.175)
	gripper_base.add_child(grab_anchor)
	parent.add_child(gripper_base)
	return {"jaw_left": jaw_left, "jaw_right": jaw_right, "grab_anchor": grab_anchor}


static func build_t200_pod(t: Dictionary, show_vector: bool) -> Dictionary:
	var pod := Node3D.new()
	pod.position = ROVConfig.get_thruster_pos_local(t)
	var rot_arr: Array = t.get("rotation_deg", [0.0, 0.0, 0.0])
	pod.rotation_degrees = Vector3(float(rot_arr[0]), float(rot_arr[1]), float(rot_arr[2]))

	var is_failed: bool = bool(t.get("failed", false))
	var mdl: String = str(t.get("model", "T200"))
	var sc: float = 1.32 if mdl == "T500" else (0.76 if mdl == "M100" else 1.0)
	var spin_dir: int = int(t.get("spin_dir", 1))

	var mat_shroud: StandardMaterial3D = PBRMaterials.get_emissive_led(Color(0.88, 0.16, 0.18), 1.1) if is_failed else PBRMaterials.get_carbon_fiber(Color(0.16, 0.17, 0.18), 5.0)
	var mat_alu: StandardMaterial3D = PBRMaterials.get_brushed_metal(Color(0.46, 0.49, 0.51), 0.86, 0.24, 5.0)
	# CW = Crimson Red Propeller, CCW = Matte Slate-Silver Propeller (refined red & black/gray palette)
	var prop_col: Color = Color(0.80, 0.15, 0.19) if spin_dir >= 0 else Color(0.30, 0.34, 0.36)
	if is_failed:
		prop_col = Color(0.32, 0.08, 0.08)
	var mat_prop: StandardMaterial3D = PBRMaterials.get_syntactic_foam(prop_col, 6.0)

	# TRUE HOLLOW HYDRODYNAMIC KORT NOZZLE!
	var shroud := MeshInstance3D.new()
	shroud.name = "ShroudMesh"
	shroud.mesh = ProceduralMeshes.build_hollow_kort_nozzle(0.038 * sc, 0.047 * sc, 0.062 * sc, 24)
	shroud.material_override = mat_shroud
	pod.add_child(shroud)

	# 3-Strut Stator Mount + Brushless Motor Core
	for si in range(3):
		var st_piv := Node3D.new()
		st_piv.rotation_degrees = Vector3(0.0, 0.0, float(si) * 120.0)
		_add_box(st_piv, Vector3(0.004 * sc, 0.036 * sc, 0.012 * sc), Vector3(0.0, 0.020 * sc, 0.016 * sc), mat_alu)
		pod.add_child(st_piv)
	_add_cyl(pod, 0.015 * sc, 0.042 * sc, Vector3(0.0, 0.0, 0.006 * sc), Vector3(90.0, 0.0, 0.0), mat_alu, 16)

	# Sculpted Twisted 3-Blade Hydrodynamic Propeller
	var prop_hub := Node3D.new()
	prop_hub.name = "Propeller"
	var blade_mesh: ArrayMesh = ProceduralMeshes.build_twisted_propeller_blade(0.012 * sc, 0.035 * sc, 0.019 * sc)
	for b_i in range(3):
		var blade_piv := Node3D.new()
		blade_piv.rotation_degrees = Vector3(0.0, 0.0, float(b_i) * 120.0)
		var bm := MeshInstance3D.new()
		bm.mesh = blade_mesh
		bm.material_override = mat_prop
		if spin_dir < 0:
			bm.scale = Vector3(-1.0, 1.0, 1.0)
		blade_piv.add_child(bm)
		prop_hub.add_child(blade_piv)
	# Hydrodynamic nose spinner cone
	var spinner := MeshInstance3D.new()
	var scyl := CylinderMesh.new()
	scyl.top_radius = 0.002 * sc
	scyl.bottom_radius = 0.014 * sc
	scyl.height = 0.018 * sc
	spinner.mesh = scyl
	spinner.position = Vector3(0.0, 0.0, -0.018 * sc)
	spinner.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	spinner.material_override = mat_prop
	prop_hub.add_child(spinner)
	pod.add_child(prop_hub)

	# Propeller Cavitation Micro-Bubble Wash (+Z exhaust)
	var wash := GPUParticles3D.new()
	wash.name = "CavitationWash"
	wash.amount = 18
	wash.lifetime = 0.48
	wash.emitting = false
	var pmat := ParticleProcessMaterial.new()
	pmat.direction = Vector3(0.0, 0.0, 1.0)
	pmat.spread = 15.0
	pmat.initial_velocity_min = 1.6
	pmat.initial_velocity_max = 3.0
	pmat.gravity = Vector3(0.0, 0.50, 0.0)
	wash.process_material = pmat
	var bubble_m := SphereMesh.new()
	bubble_m.radius = 0.0065
	bubble_m.height = 0.013
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.86, 0.96, 0.90, 0.58)
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bubble_m.material = bmat
	wash.draw_pass_1 = bubble_m
	wash.position = Vector3(0.0, 0.0, 0.042 * sc)
	pod.add_child(wash)

	# Thrust Vector Arrow (Phosphor Green = OK, Crimson Red = Failed)
	var arrow_root := Node3D.new()
	if bool(t.get("reversed", false)):
		arrow_root.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	var arrow_mat := PBRMaterials.get_emissive_led(Color(0.14, 0.62, 0.40) if not is_failed else Color(0.84, 0.16, 0.20), 0.8)

	_add_cyl(arrow_root, 0.005, 0.11, Vector3(0.0, 0.0, -0.08), Vector3(90.0, 0.0, 0.0), arrow_mat)
	var tip := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.016
	cone.height = 0.036
	tip.mesh = cone
	tip.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	tip.position = Vector3(0.0, 0.0, -0.145)
	tip.material_override = arrow_mat
	arrow_root.add_child(tip)
	arrow_root.visible = show_vector
	pod.add_child(arrow_root)

	return {
		"pod": pod,
		"shroud": shroud,
		"propeller": prop_hub,
		"arrow": arrow_root,
		"wash": wash,
	}


static func _add_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_cyl(parent: Node3D, r: float, h: float, pos: Vector3, rot_deg: Vector3, mat: Material, segs: int = 18) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = segs
	mi.mesh = cm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.material_override = mat
	parent.add_child(mi)
	return mi
