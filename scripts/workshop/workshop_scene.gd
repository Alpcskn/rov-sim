class_name WorkshopScene
extends Node3D

## Dedicated Hangar / Workshop Entry Scene (scenes/workshop_scene.tscn):
##   - Loads env_atolye.glb with a SINGLE clean indoor WorldEnvironment (zero dual-env conflict).
##   - Places active ROVVehicle onto ROV_MountOrigin (workbench) or Station_TestTank (live freshwater tank!).
##   - Populates unmounted tools/sensors dynamically on all 7 RackSlot_* pegboard anchors.
##   - Exposes all 5 Blender CamAnchor_* presets + smooth orbit/zoom camera.
##   - Restores dive-return wear/damage/battery from GameSession with 1-click Repair & Recharge.
##   - Launches scenes/dive_scene.tscn cleanly via SceneManager while keeping MAVLink/SITL/Audio/Input alive!

const CAM_PRESET_ORDER: Array[Array] = [
	["CamAnchor_Overview", "Genel Bakış"],
	["CamAnchor_FrontTool", "Ön Ekipman"],
	["CamAnchor_Underbelly", "Alt Şasi & Balast"],
	["CamAnchor_TopSonar", "Üst Köpük & Sonar"],
	["CamAnchor_TestTank", "Havuz Denge Testi"],
]

const VARIANT_OPTIONS: Array[Array] = [
	["bluerov2_std", "KOBRA-6 (6x T200)"],
	["bluerov2_heavy", "ANAKONDA-8 (8x T200)"],
	["torpedo_hybrid", "ENGIN-X (Torpido 6x)"],
	["goliath_catamaran", "GOLYAT-8 (Katamaran 8x)"],
	["micro_observer", "MANTİS-4 (Mikro 4x)"],
]

const FRONT_TOOL_OPTIONS: Array[Array] = [
	["none", "Boş (Ekipmansız)"],
	["newton", "Newton Kıskaç"],
	["rope_cutter", "Halat / Ağ Kesici"],
	["cleaning_brush", "Temizleme Fırçası"],
	["lift_bag", "Kaldırma Balonu"],
	["thermal_probe", "Termal / Radyasyon Probu"],
	["heavy_arm_5dof", "5-Eksen Ağır Kol"],
]

var atolye_root: Node3D = null
var rov: ROVVehicle = null
var cam: Camera3D = null
var world_env: WorldEnvironment = null
var mount_origin_pos: Vector3 = Vector3(0.0, 0.85, 0.0)
var tank_center_pos: Vector3 = Vector3(0.0, 0.0, -3.8)
var tank_surface_y: float = 1.82
var tank_bounds: AABB = AABB(Vector3(-1.28, 0.30, -4.68), Vector3(2.56, 1.52, 1.76))
var in_test_tank: bool = false

var _rack_nodes: Dictionary = {}
var _rack_spawned: Array[Node3D] = []
var _cam_anchors: Dictionary = {}
var _cam_target_pos: Vector3 = Vector3(-5.05, 2.52, 4.3)
var _cam_look_target: Vector3 = Vector3(0.55, 1.08, -0.78)
var _cam_target_fov: float = 54.0
var _active_cam_key: String = "CamAnchor_Overview"
var _orbit_active: bool = false
var _orbit_yaw: float = 0.0
var _orbit_pitch: float = 0.0
var _orbit_dist: float = 4.5
var _manual_orbit: bool = false

var _ui_layer: CanvasLayer = null
var _status_lbl: Label = null
var _repair_btn: Button = null
var _tank_btn: Button = null
var _hydro_lbl: Label = null
var _variant_opt: OptionButton = null
var _kit_opt: OptionButton = null
var _tool_opt: OptionButton = null
var _site_opt: OptionButton = null
var _env_opt: OptionButton = null
var _chk_sonar: CheckBox = null
var _chk_dvl: CheckBox = null
var _chk_alt: CheckBox = null
var _chk_lasers: CheckBox = null
var _chk_batt: CheckBox = null
var _active_cfg: ROVConfig = null
var _tank_water_mesh: MeshInstance3D = null
var _slot_conflict_dlg: ConfirmationDialog = null
var _pending_tool_key: String = ""
var _cam_btns: Dictionary = {}
var _tank_glass_rid: RID = RID()
var _saved_site_water_density: float = 1025.0
var _controls_overlay: ControlsSettingsOverlay = null
var _dyno_overlay: DynoLabOverlay = null


func _ready() -> void:
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null:
		_active_cfg = (gs.call("ensure_config") as ROVConfig).duplicate_config()
	else:
		_active_cfg = ROVConfig.create_bluerov2_standard()

	_setup_environment()
	_load_atolye_glb()
	_setup_camera()
	_spawn_rov()
	_refresh_rack_accessories()
	_build_ui()
	_apply_cam_anchor("CamAnchor_Overview", true)
	_sync_ui_from_config()
	_sync_damage_banner()
	_start_mavlink_if_needed()


func _setup_environment() -> void:
	world_env = WorldEnvironment.new()
	world_env.name = "WorkshopWorldEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.18, 0.20, 0.22)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.76, 0.79, 0.82)
	env.ambient_light_energy = 0.52
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.ssao_enabled = true
	env.ssao_radius = 0.6
	env.ssao_intensity = 0.9
	world_env.environment = env
	add_child(world_env)

	var key_light := DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-52.0, -34.0, 0.0)
	key_light.light_color = Color(1.0, 0.97, 0.93)
	key_light.light_energy = 1.05
	key_light.shadow_enabled = true
	add_child(key_light)

	for lp in [
		[Vector3(0.0, 4.1, 0.0), Color(0.95, 0.97, 1.0), 2.3, 12.0],
		[Vector3(-3.4, 3.3, -1.8), Color(0.98, 0.95, 0.90), 1.4, 8.0],
		[Vector3(0.0, 3.4, -3.8), Color(0.78, 0.92, 1.0), 1.15, 7.5],
	]:
		var ol := OmniLight3D.new()
		ol.position = lp[0] as Vector3
		ol.light_color = lp[1] as Color
		ol.light_energy = float(lp[2])
		ol.omni_range = float(lp[3])
		add_child(ol)


func _load_atolye_glb() -> void:
	var mf: Dictionary = EnvironmentAssetLoader.get_site_manifest("atolye")
	var mo_arr: Array = mf.get("rov_mount_origin", [0.0, 0.85, 0.0])
	if mo_arr.size() >= 3:
		mount_origin_pos = Vector3(float(mo_arr[0]), float(mo_arr[1]), float(mo_arr[2]))
	var tw_arr: Array = mf.get("tank_water_origin", [0.0, 0.0, -3.8])
	if tw_arr.size() >= 3:
		tank_center_pos = Vector3(float(tw_arr[0]), float(tw_arr[1]), float(tw_arr[2]))
	tank_surface_y = float(mf.get("tank_water_surface_y", 1.82))
	var tb: Dictionary = mf.get("tank_inner_bounds_m", {}) if mf.get("tank_inner_bounds_m") is Dictionary else {}
	if tb.has("x") and tb.has("y") and tb.has("z"):
		var x0: float = float(tb["x"][0]); var x1: float = float(tb["x"][1])
		var y0: float = float(tb["y"][0]); var y1: float = float(tb["y"][1])
		var z0: float = float(tb["z"][0]); var z1: float = float(tb["z"][1])
		tank_bounds = AABB(Vector3(x0, y0, z0), Vector3(x1 - x0, y1 - y0, z1 - z0))

	var anchors_mf: Dictionary = mf.get("camera_anchors", {}) if mf.get("camera_anchors") is Dictionary else {}
	for ak in anchors_mf.keys():
		var ad := anchors_mf[ak] as Dictionary
		var p_a: Array = ad.get("pos", [0.0, 2.0, 4.0])
		var t_a: Array = ad.get("target", [0.0, 1.0, 0.0])
		var hfov: float = float(ad.get("hfov_deg", 60.0))
		_cam_anchors[str(ak)] = {
			"pos": Vector3(float(p_a[0]), float(p_a[1]), float(p_a[2])),
			"target": Vector3(float(t_a[0]), float(t_a[1]), float(t_a[2])),
			"vfov": clampf(rad_to_deg(2.0 * atan(tan(deg_to_rad(hfov) * 0.5) * (9.0 / 16.0))), 28.0, 72.0),
		}

	var res: Dictionary = EnvironmentAssetLoader.load_site_glb("atolye")
	if bool(res.get("ok", false)) and res.get("node") is Node3D:
		atolye_root = res["node"] as Node3D
		add_child(atolye_root)
		var mo_node: Node3D = EnvironmentAssetLoader.find_exact(atolye_root, "ROV_MountOrigin")
		if mo_node != null:
			mount_origin_pos = mo_node.global_position
		var tw_node: Node3D = EnvironmentAssetLoader.find_exact(atolye_root, "TankWater_Origin")
		if tw_node != null:
			tank_center_pos = tw_node.global_position
		for rs_name in ["RackSlot_Gripper", "RackSlot_Cutter", "RackSlot_Brush", "RackSlot_LiftBag", "RackSlot_Probe", "RackSlot_HeavyArm", "RackSlot_Sensors"]:
			var rn: Node3D = EnvironmentAssetLoader.find_exact(atolye_root, rs_name)
			if rn != null:
				_rack_nodes[rs_name] = rn
		var glass_n: Node3D = EnvironmentAssetLoader.find_exact(atolye_root, "TT_AcrylicFront")
		if glass_n != null:
			var gcol := glass_n.get_node_or_null("TT_AcrylicFront_Col") as CollisionObject3D
			if gcol != null:
				_tank_glass_rid = gcol.get_rid()

	# Translucent water surface inside Station_TestTank
	_tank_water_mesh = MeshInstance3D.new()
	_tank_water_mesh.name = "WorkshopTankWaterSurface"
	var pm := PlaneMesh.new()
	pm.size = Vector2(maxf(0.5, tank_bounds.size.x - 0.04), maxf(0.5, tank_bounds.size.z - 0.04))
	_tank_water_mesh.mesh = pm
	_tank_water_mesh.position = Vector3(tank_bounds.position.x + tank_bounds.size.x * 0.5, tank_surface_y, tank_bounds.position.z + tank_bounds.size.z * 0.5)
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.18, 0.58, 0.78, 0.34)
	wm.roughness = 0.08
	wm.metallic_specular = 0.65
	wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wm.cull_mode = BaseMaterial3D.CULL_DISABLED
	wm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	wm.render_priority = -1
	_tank_water_mesh.material_override = wm
	add_child(_tank_water_mesh)


func _setup_camera() -> void:
	cam = Camera3D.new()
	cam.name = "WorkshopCamera"
	cam.near = 0.05
	cam.far = 60.0
	cam.current = true
	add_child(cam)


func _spawn_rov() -> void:
	rov = ROVVehicle.new()
	rov.name = "WorkshopROV"
	rov.config = _active_cfg.duplicate_config()
	add_child(rov)
	rov.rebuild_from_config(_active_cfg)
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null:
		gs.call("apply_to_rov", rov)
	_saved_site_water_density = _active_cfg.water_density
	_apply_workshop_rov_visual_state()
	_place_rov_on_bench()


func _apply_workshop_rov_visual_state() -> void:
	if rov == null:
		return
	# Keep spotlights & lasers off inside the brightly lit Hangar/Test Tank so they never blow out tiles
	rov.set_lights_enabled(false)
	rov.set_lasers_enabled(false)
	var gs: Node = get_node_or_null("/root/GameSession")
	var damaged_dome: bool = false
	if gs != null and bool(gs.get("has_dive_return_state")):
		var snap: Dictionary = gs.get("damage_snapshot") as Dictionary
		if bool(snap.get("enclosure_imploded", false)) or float(snap.get("dome_scratch_level", 0.0)) > 0.15:
			damaged_dome = true
	# Visually tint the front acrylic dome when returning damaged/imploded from a dive
	if rov._hull_container != null:
		var dome_n: Node3D = ROVAssetLoader.find_prefix(rov._hull_container, "AcrylicDome")
		if dome_n == null:
			dome_n = ROVAssetLoader.find_prefix(rov._hull_container, "CameraDome")
		if dome_n is MeshInstance3D:
			var dmi := dome_n as MeshInstance3D
			if damaged_dome:
				var crack_m := StandardMaterial3D.new()
				crack_m.albedo_color = Color(0.42, 0.16, 0.14, 0.82)
				crack_m.roughness = 0.88
				crack_m.emission_enabled = true
				crack_m.emission = Color(0.55, 0.10, 0.08)
				crack_m.emission_energy_multiplier = 0.45
				crack_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				dmi.material_override = crack_m
			else:
				dmi.material_override = null


func _place_rov_on_bench() -> void:
	var was_in_tank: bool = in_test_tank
	in_test_tank = false
	if was_in_tank and _active_cfg != null:
		_active_cfg.water_density = _saved_site_water_density
		_active_cfg.sync_assembly_hydrostatics(_active_cfg.water_density)
	if rov == null:
		return
	rov.config.water_density = _active_cfg.water_density if _active_cfg != null else _saved_site_water_density
	rov.physics_active = false
	rov.freeze = true
	rov.controller.armed = false
	rov.wave_surface_y = 99.0
	rov.world_border_bounds = AABB()
	var bottom_y: float = -0.14
	if rov._collision_shape != null and rov._collision_shape.shape is BoxShape3D:
		bottom_y = rov._collision_shape.position.y - ((rov._collision_shape.shape as BoxShape3D).size.y * 0.5)
	rov.global_position = Vector3(mount_origin_pos.x, mount_origin_pos.y - bottom_y, mount_origin_pos.z)
	rov.global_rotation = Vector3.ZERO
	rov.linear_velocity = Vector3.ZERO
	rov.angular_velocity = Vector3.ZERO
	if _tank_btn != null:
		_tank_btn.text = "💧 Havuz Denge Testine Al"
	if was_in_tank:
		_sync_ui_from_config()


func _place_rov_in_tank() -> void:
	if not in_test_tank and _active_cfg != null:
		_saved_site_water_density = _active_cfg.water_density
	in_test_tank = true
	if rov == null:
		return
	_active_cfg.water_density = 1000.0
	rov.config.water_density = 1000.0
	rov.refresh_hydrostatics_live()
	rov.wave_surface_y = tank_surface_y
	rov.wave_amplitude_m = 0.01
	rov.world_border_bounds = AABB(tank_bounds.position + Vector3(0.06, 0.04, 0.06), tank_bounds.size - Vector3(0.12, 0.0, 0.12))
	rov.global_position = Vector3(tank_center_pos.x, tank_surface_y - 0.55, tank_center_pos.z)
	rov.global_rotation = Vector3.ZERO
	rov.linear_velocity = Vector3.ZERO
	rov.angular_velocity = Vector3.ZERO
	rov.controller.armed = false
	rov.freeze = false
	rov.physics_active = true
	if _tank_btn != null:
		_tank_btn.text = "🔧 Tezgaha Geri Al"
	_sync_ui_from_config()
	_apply_cam_anchor("CamAnchor_TestTank")


func toggle_test_tank() -> void:
	if in_test_tank:
		_place_rov_on_bench()
		_apply_cam_anchor("CamAnchor_Overview")
	else:
		_place_rov_in_tank()


func _refresh_rack_accessories() -> void:
	for n in _rack_spawned:
		if is_instance_valid(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.queue_free()
	_rack_spawned.clear()

	var gs: Node = get_node_or_null("/root/GameSession")
	var rack_map: Dictionary = gs.call("get_unmounted_rack_items", _active_cfg) if gs != null else {}
	for slot_name in rack_map.keys():
		var slot_n: Node3D = _rack_nodes.get(slot_name) as Node3D
		if slot_n == null:
			continue
		var glbs: Array = rack_map[slot_name] as Array
		for gi in range(glbs.size()):
			var glb_file: String = str(glbs[gi])
			var path: String = "res://assets/models/accessories/" + glb_file
			if not ResourceLoader.exists(path):
				continue
			var sc := load(path) as PackedScene
			if sc == null:
				continue
			var inst_raw := sc.instantiate()
			var inst := inst_raw as Node3D
			if inst == null:
				continue
			ROVAssetLoader.remap_materials(inst, _active_cfg.variant_id, _active_cfg.hull_color)
			if str(slot_name) == "RackSlot_Sensors":
				inst.position = Vector3((float(gi) - float(glbs.size() - 1) * 0.5) * 0.19, 0.0, 0.0)
			slot_n.add_child(inst)
			_rack_spawned.append(inst)


func _apply_cam_anchor(anchor_key: String, instant: bool = false) -> void:
	if not _cam_anchors.has(anchor_key):
		return
	var a: Dictionary = _cam_anchors[anchor_key] as Dictionary
	_active_cam_key = anchor_key
	_cam_target_pos = a["pos"] as Vector3
	_cam_look_target = a["target"] as Vector3
	_cam_target_fov = float(a["vfov"])
	_manual_orbit = false
	var d_vec: Vector3 = _cam_target_pos - _cam_look_target
	_orbit_dist = maxf(0.5, d_vec.length())
	_orbit_yaw = atan2(d_vec.x, d_vec.z)
	_orbit_pitch = asin(clampf(d_vec.y / _orbit_dist, -0.95, 0.95))
	if instant and cam != null:
		cam.global_position = _cam_target_pos
		cam.look_at(_cam_look_target, Vector3.UP)
		cam.fov = _cam_target_fov
	for k in _cam_btns.keys():
		var b: Button = _cam_btns[k] as Button
		if b != null:
			CockpitTheme.style_action_button(b, "slate" if str(k) == _active_cam_key else "dark")


func get_cam_anchor_keys() -> PackedStringArray:
	var out: PackedStringArray = []
	for k in _cam_anchors.keys():
		out.append(str(k))
	return out


func get_rack_spawned_count() -> int:
	return _rack_spawned.size()


func _depenetrate_workshop_cam(pos: Vector3, space: PhysicsDirectSpaceState3D, radius: float = 0.20) -> Dictionary:
	var p: Vector3 = pos
	var pushed: bool = false
	var sq := PhysicsShapeQueryParameters3D.new()
	var sp := SphereShape3D.new()
	sp.radius = radius
	sq.shape = sp
	sq.collision_mask = 1
	# Empty exclude -> keeps camera strictly outside EVERY solid object: workbench, walls, floor, ceiling, racks, tank glass AND the ROV itself!
	for _it in range(5):
		sq.transform = Transform3D(Basis.IDENTITY, p)
		var rest: Dictionary = space.get_rest_info(sq)
		if rest.is_empty():
			break
		var rn: Vector3 = rest.get("normal", Vector3.UP) as Vector3
		var pt: Vector3 = rest.get("point", p) as Vector3
		if rn.length_squared() < 1e-4:
			rn = Vector3.UP
		else:
			rn = rn.normalized()
		# Distance from sphere center to contact point along -normal; push out to full radius + 0.02 m margin
		var pen: float = maxf(0.03, radius - (p - pt).dot(rn))
		p += rn * (pen + 0.015)
		p.x = clampf(p.x, -6.55, 6.55)
		p.y = clampf(p.y, 0.24, 4.88)
		p.z = clampf(p.z, -4.55, 4.55)
		pushed = true
	return {"pos": p, "pushed": pushed}


func _resolve_workshop_cam_pos(look_target: Vector3, desired_pos: Vector3) -> Dictionary:
	# Strictly keep camera inside the 14x10x5.2 m Hangar room interior
	var p := Vector3(
		clampf(desired_pos.x, -6.55, 6.55),
		clampf(desired_pos.y, 0.24, 4.88),
		clampf(desired_pos.z, -4.55, 4.55)
	)
	var vec: Vector3 = p - look_target
	var total_d: float = vec.length()
	if total_d < 0.02:
		return {"pos": p, "hit": false}
	var world_ref: World3D = get_world_3d()
	if world_ref == null:
		return {"pos": p, "hit": false}
	var space := world_ref.direct_space_state
	if space == null:
		return {"pos": p, "hit": false}

	var dir: Vector3 = vec / total_d
	var cam_r: float = 0.17
	var best_d: float = total_d
	var hit: bool = false
	var ray_excl: Array[RID] = []
	if rov != null and is_instance_valid(rov):
		ray_excl.append(rov.get_rid())
	# When looking at the ROV inside the glass Test Tank, let the LOS ray pass through TT_AcrylicFront
	# (point depenetration still stops the camera body itself from clipping into the acrylic glass!)
	if _tank_glass_rid.is_valid() and tank_bounds.grow(0.15).has_point(look_target):
		ray_excl.append(_tank_glass_rid)

	# Pass 1: Line-of-sight raycast from look_target -> desired_pos + cam_r margin
	var rq := PhysicsRayQueryParameters3D.create(look_target, p + dir * cam_r, 1, ray_excl)
	rq.hit_from_inside = true
	var r_hit: Dictionary = space.intersect_ray(rq)
	if not r_hit.is_empty():
		var hd: float = look_target.distance_to(r_hit["position"] as Vector3)
		best_d = minf(best_d, maxf(0.10, hd - cam_r))
		hit = true

	# Pass 2: Offset-start sphere cast during manual orbit (authored CamAnchor_* presets are already validated clear!)
	if _manual_orbit:
		var sweep_off: float = minf(0.45, best_d * 0.45)
		var sweep_len: float = best_d - sweep_off
		if sweep_len > 0.08:
			var sweep_origin: Vector3 = look_target + dir * sweep_off
			var sq := PhysicsShapeQueryParameters3D.new()
			var sp := SphereShape3D.new()
			sp.radius = 0.10
			sq.shape = sp
			sq.transform = Transform3D(Basis.IDENTITY, sweep_origin)
			sq.motion = dir * sweep_len
			sq.collision_mask = 1
			sq.exclude = ray_excl
			var cast_res: PackedFloat32Array = space.cast_motion(sq)
			if cast_res.size() >= 1 and cast_res[0] > 0.001 and cast_res[0] < 0.999:
				best_d = minf(best_d, maxf(0.10, sweep_off + sweep_len * cast_res[0] - 0.04))
				hit = true

	var safe_p: Vector3 = look_target + dir * best_d
	safe_p.x = clampf(safe_p.x, -6.55, 6.55)
	safe_p.y = clampf(safe_p.y, 0.24, 4.88)
	safe_p.z = clampf(safe_p.z, -4.55, 4.55)

	# Pass 3: Keep camera outside ROV hull sphere from ANY orbit angle (even offset Overview pivot)
	if rov != null and is_instance_valid(rov):
		var rov_center: Vector3 = rov.global_position
		var rov_min_r: float = maxf(0.28, rov.hull_aabb.size.length() * 0.5) + 0.18
		var from_rov: Vector3 = safe_p - rov_center
		if from_rov.length() < rov_min_r:
			var push_dir: Vector3 = from_rov.normalized() if from_rov.length_squared() > 1e-4 else Vector3(0.0, 0.6, 0.8).normalized()
			safe_p = rov_center + push_dir * rov_min_r
			hit = true

	# Pass 4: Iterative solid depenetration against ALL hangar & ROV colliders (zero object clipping!)
	var dep: Dictionary = _depenetrate_workshop_cam(safe_p, space, cam_r)
	safe_p = dep["pos"] as Vector3
	if bool(dep["pushed"]):
		hit = true
	return {"pos": safe_p, "hit": hit}


func _process(delta: float) -> void:
	if cam != null:
		if _manual_orbit:
			var hull_r: float = maxf(0.28, rov.hull_aabb.size.length() * 0.5) if rov != null else 0.34
			_orbit_dist = clampf(_orbit_dist, hull_r + 0.32, 6.5)
			var ox: float = _orbit_dist * cos(_orbit_pitch) * sin(_orbit_yaw)
			var oy: float = _orbit_dist * sin(_orbit_pitch)
			var oz: float = _orbit_dist * cos(_orbit_pitch) * cos(_orbit_yaw)
			_cam_target_pos = _cam_look_target + Vector3(ox, oy, oz)
		var target_res: Dictionary = _resolve_workshop_cam_pos(_cam_look_target, _cam_target_pos)
		var safe_target: Vector3 = target_res["pos"] as Vector3
		var next_p: Vector3 = safe_target if bool(target_res["hit"]) else cam.global_position.lerp(safe_target, clampf(delta * 6.5, 0.0, 1.0))
		var final_res: Dictionary = _resolve_workshop_cam_pos(_cam_look_target, next_p)
		cam.global_position = final_res["pos"] as Vector3
		if cam.global_position.distance_to(_cam_look_target) > 0.05:
			cam.look_at(_cam_look_target, Vector3.UP)
		cam.fov = lerpf(cam.fov, _cam_target_fov, clampf(delta * 6.5, 0.0, 1.0))

	# Keep ROV softly contained inside tank bounds when testing buoyancy
	if in_test_tank and rov != null:
		var p: Vector3 = rov.global_position
		var cx: float = clampf(p.x, tank_bounds.position.x + 0.30, tank_bounds.end.x - 0.30)
		var cy: float = clampf(p.y, tank_bounds.position.y + 0.22, tank_surface_y + 0.25)
		var cz: float = clampf(p.z, tank_bounds.position.z + 0.30, tank_bounds.end.z - 0.30)
		if p.distance_to(Vector3(cx, cy, cz)) > 0.01:
			rov.global_position = Vector3(cx, cy, cz)
			rov.linear_velocity *= 0.5

	# Keep persistent MAVLink bridge heartbeating while user prepares ROV in Workshop
	var mav: Node = get_node_or_null("/root/MAVLinkBridge")
	if mav != null and bool(mav.get("enabled")) and rov != null:
		mav.call("step_bridge", delta, rov, {})


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var kev := event as InputEventKey
		if kev.pressed and not kev.echo:
			if kev.keycode == KEY_F9 and _controls_overlay != null:
				if _controls_overlay.visible:
					_controls_overlay.close_overlay()
				else:
					_controls_overlay.open_overlay()
				get_viewport().set_input_as_handled()
				return
			elif kev.keycode == KEY_ESCAPE:
				if _controls_overlay != null and _controls_overlay.visible:
					_controls_overlay.close_overlay()
					get_viewport().set_input_as_handled()
					return
				if _dyno_overlay != null and _dyno_overlay.visible:
					_dyno_overlay.close_overlay()
					get_viewport().set_input_as_handled()
					return
	if (_controls_overlay != null and _controls_overlay.visible) or (_dyno_overlay != null and _dyno_overlay.visible):
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_orbit_active = mb.pressed
			if mb.pressed:
				_manual_orbit = true
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_manual_orbit = true
			var min_od: float = (maxf(0.28, rov.hull_aabb.size.length() * 0.5) + 0.32) if rov != null else 0.72
			_orbit_dist = clampf(_orbit_dist - 0.25, min_od, 6.5)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_manual_orbit = true
			var min_od2: float = (maxf(0.28, rov.hull_aabb.size.length() * 0.5) + 0.32) if rov != null else 0.72
			_orbit_dist = clampf(_orbit_dist + 0.25, min_od2, 6.5)
	elif event is InputEventMouseMotion and _orbit_active:
		var mm := event as InputEventMouseMotion
		_orbit_yaw -= mm.relative.x * 0.008
		_orbit_pitch = clampf(_orbit_pitch + mm.relative.y * 0.007, -0.30, 1.25)


func _build_ui() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 10
	add_child(_ui_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = CockpitTheme.get_theme()
	_ui_layer.add_child(root)

	# Top Title & Dive-Return Status Strip
	var top_bar := PanelContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_left = 14.0; top_bar.offset_top = 12.0; top_bar.offset_right = -14.0; top_bar.offset_bottom = 58.0
	top_bar.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_OBSIDIAN, CockpitTheme.BORDER_SUBTLE, 1, 6, 10))
	root.add_child(top_bar)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 12)
	top_bar.add_child(top_h)

	var title := Label.new()
	title.text = "ROVLab ATÖLYE & HANGAR"
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", CockpitTheme.TEXT_PRIMARY)
	top_h.add_child(title)

	_status_lbl = Label.new()
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lbl.add_theme_font_size_override("font_size", 12)
	_status_lbl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT)
	top_h.add_child(_status_lbl)

	_repair_btn = Button.new()
	_repair_btn.text = "🔧 Tamir & Şarj Et (%100)"
	CockpitTheme.style_action_button(_repair_btn, "red")
	_repair_btn.pressed.connect(_on_repair_pressed)
	top_h.add_child(_repair_btn)

	var btn_dyno_top := Button.new()
	btn_dyno_top.text = "🧪 Dyno Lab"
	CockpitTheme.style_action_button(btn_dyno_top, "green")
	btn_dyno_top.pressed.connect(func():
		if _dyno_overlay != null and _active_cfg != null:
			_dyno_overlay.open_for_config(_active_cfg)
	)
	top_h.add_child(btn_dyno_top)

	var btn_ctrl_top := Button.new()
	btn_ctrl_top.text = "🎮 Kontroller (F9)"
	CockpitTheme.style_action_button(btn_ctrl_top, "slate")
	btn_ctrl_top.pressed.connect(func():
		if _controls_overlay != null:
			_controls_overlay.open_overlay()
	)
	top_h.add_child(btn_ctrl_top)

	var btn_quit_top := Button.new()
	btn_quit_top.text = "✖ Çıkış"
	CockpitTheme.style_action_button(btn_quit_top, "charcoal")
	btn_quit_top.pressed.connect(func(): get_tree().quit())
	top_h.add_child(btn_quit_top)

	# Left Hangar Configuration Panel (compact, opaque matte gray)
	var left_p := PanelContainer.new()
	left_p.set_anchors_preset(Control.PRESET_TOP_LEFT)
	left_p.offset_left = 12.0; left_p.offset_top = 68.0; left_p.offset_right = 292.0; left_p.offset_bottom = 656.0
	left_p.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_OBSIDIAN, CockpitTheme.BORDER_SUBTLE, 1, 7, 12))
	root.add_child(left_p)

	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 7)
	left_p.add_child(lv)

	var s1 := Label.new(); s1.text = "ARAÇ & EKİPMAN"; s1.add_theme_font_size_override("font_size", 11); s1.add_theme_color_override("font_color", CockpitTheme.RED_BRIGHT)
	lv.add_child(s1)

	_variant_opt = OptionButton.new()
	for vo in VARIANT_OPTIONS:
		_variant_opt.add_item(str(vo[1]))
		_variant_opt.set_item_metadata(_variant_opt.item_count - 1, str(vo[0]))
	_variant_opt.item_selected.connect(_on_variant_picked)
	lv.add_child(_variant_opt)

	_kit_opt = OptionButton.new()
	_kit_opt.add_item("Kit: Boş Şasi (2×LED)"); _kit_opt.set_item_metadata(0, "bare_2led")
	_kit_opt.add_item("Kit: Gözlem (Altimetre+Lazer)"); _kit_opt.set_item_metadata(1, "inspection_kit")
	_kit_opt.add_item("Kit: Tam Offshore (Sonar+DVL+Kol)"); _kit_opt.set_item_metadata(2, "full_offshore_kit")
	_kit_opt.add_item("Kit: Özel Konfigürasyon"); _kit_opt.set_item_metadata(3, "custom")
	_kit_opt.item_selected.connect(_on_kit_picked)
	lv.add_child(_kit_opt)

	var lbl_t := Label.new(); lbl_t.text = "Ön Görev Aleti (Tek Slot):"; lbl_t.add_theme_font_size_override("font_size", 11)
	lv.add_child(lbl_t)
	_tool_opt = OptionButton.new()
	for to in FRONT_TOOL_OPTIONS:
		_tool_opt.add_item(str(to[1]))
		_tool_opt.set_item_metadata(_tool_opt.item_count - 1, str(to[0]))
	_tool_opt.item_selected.connect(_on_tool_picked)
	lv.add_child(_tool_opt)

	_chk_sonar = CheckBox.new(); _chk_sonar.text = "Ping360 Sonar"; _chk_sonar.toggled.connect(func(v): _on_acc_toggle("has_sonar", v)); lv.add_child(_chk_sonar)
	_chk_dvl = CheckBox.new(); _chk_dvl.text = "DVL-A50 Hız Sensörü"; _chk_dvl.toggled.connect(func(v): _on_acc_toggle("has_dvl", v)); lv.add_child(_chk_dvl)
	_chk_alt = CheckBox.new(); _chk_alt.text = "Ping1D Altimetre"; _chk_alt.toggled.connect(func(v): _on_acc_toggle("has_altimeter", v)); lv.add_child(_chk_alt)
	_chk_lasers = CheckBox.new(); _chk_lasers.text = "10 cm Çift Ölçüm Lazeri"; _chk_lasers.toggled.connect(func(v): _on_acc_toggle("has_lasers", v)); lv.add_child(_chk_lasers)
	_chk_batt = CheckBox.new(); _chk_batt.text = "Ek 4S LiPo Batarya Tüpü"; _chk_batt.toggled.connect(func(v): _on_acc_toggle("extra_battery", v)); lv.add_child(_chk_batt)

	_hydro_lbl = Label.new()
	_hydro_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hydro_lbl.add_theme_font_size_override("font_size", 11)
	_hydro_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	lv.add_child(_hydro_lbl)

	var btn_ab := Button.new()
	btn_ab.text = "⚖ Oto Dengele (Güvenli Köpük/Balast)"
	CockpitTheme.style_action_button(btn_ab, "slate")
	btn_ab.pressed.connect(_on_auto_balance)
	lv.add_child(btn_ab)

	_tank_btn = Button.new()
	_tank_btn.text = "💧 Havuz Denge Testine Al"
	CockpitTheme.style_action_button(_tank_btn, "charcoal")
	_tank_btn.pressed.connect(toggle_test_tank)
	lv.add_child(_tank_btn)

	lv.add_child(HSeparator.new())
	var s2 := Label.new(); s2.text = "DALIŞ BÖLGESİ (4 HARİTA)"; s2.add_theme_font_size_override("font_size", 11); s2.add_theme_color_override("font_color", CockpitTheme.RED_BRIGHT)
	lv.add_child(s2)

	_site_opt = OptionButton.new()
	for sm in UnderwaterWorld.DIVE_SITES:
		_site_opt.add_item(str(sm["title"]))
		_site_opt.set_item_metadata(_site_opt.item_count - 1, str(sm["id"]))
	_site_opt.item_selected.connect(_on_site_picked)
	lv.add_child(_site_opt)

	_env_opt = OptionButton.new()
	_env_opt.add_item("🌊 Açık Deniz", UnderwaterWorld.EnvironmentProfile.OPEN_SEA)
	_env_opt.add_item("🌑 Gece / Abisal", UnderwaterWorld.EnvironmentProfile.NIGHT_DIVE)
	_env_opt.add_item("🌫 Bulanık Göl", UnderwaterWorld.EnvironmentProfile.TURBID_LAKE)
	_env_opt.add_item("🏝 Kıyı / Resif", UnderwaterWorld.EnvironmentProfile.COASTAL_REEF)
	_env_opt.add_item("🧪 Test Havuzu", UnderwaterWorld.EnvironmentProfile.TEST_POOL)
	_env_opt.item_selected.connect(_on_env_picked)
	lv.add_child(_env_opt)

	var btn_dive := Button.new()
	btn_dive.text = "▶  DALIŞA BAŞLA"
	btn_dive.custom_minimum_size = Vector2(0, 42)
	CockpitTheme.style_action_button(btn_dive, "red")
	btn_dive.pressed.connect(_on_launch_dive)
	lv.add_child(btn_dive)

	# Bottom Camera Anchor Bar (5 CamAnchor_* presets)
	var cam_bar := PanelContainer.new()
	cam_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	cam_bar.offset_left = 326.0; cam_bar.offset_top = -54.0; cam_bar.offset_right = -14.0; cam_bar.offset_bottom = -12.0
	cam_bar.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(CockpitTheme.BG_OBSIDIAN, CockpitTheme.BORDER_SUBTLE, 1, 6, 8))
	root.add_child(cam_bar)

	var ch := HBoxContainer.new()
	ch.alignment = BoxContainer.ALIGNMENT_CENTER
	ch.add_theme_constant_override("separation", 8)
	cam_bar.add_child(ch)
	for cp in CAM_PRESET_ORDER:
		var ck: String = str(cp[0])
		var cb := Button.new()
		cb.text = str(cp[1])
		CockpitTheme.style_action_button(cb, "slate" if ck == _active_cam_key else "dark")
		cb.pressed.connect(func(): _apply_cam_anchor(ck))
		ch.add_child(cb)
		_cam_btns[ck] = cb

	_slot_conflict_dlg = ConfirmationDialog.new()
	_slot_conflict_dlg.title = "Konum Dolu Uyarısı"
	_slot_conflict_dlg.ok_button_text = "Değiştir"
	_slot_conflict_dlg.cancel_button_text = "İptal"
	_slot_conflict_dlg.confirmed.connect(func():
		if not _pending_tool_key.is_empty():
			_apply_front_tool(_pending_tool_key)
			_pending_tool_key = ""
	)
	_slot_conflict_dlg.canceled.connect(func():
		_pending_tool_key = ""
		_sync_ui_from_config()
	)
	root.add_child(_slot_conflict_dlg)

	_controls_overlay = ControlsSettingsOverlay.new()
	_controls_overlay.name = "WorkshopControlsOverlay"
	add_child(_controls_overlay)
	var al_ic: Node = get_node_or_null("/root/InputController")
	if al_ic != null:
		_controls_overlay.setup(al_ic)

	_dyno_overlay = DynoLabOverlay.new()
	_dyno_overlay.name = "WorkshopDynoOverlay"
	add_child(_dyno_overlay)

	CockpitTheme.disable_focus_tree(root)


func _sync_ui_from_config() -> void:
	if _active_cfg == null:
		return
	var gs: Node = get_node_or_null("/root/GameSession")
	if _variant_opt != null:
		for i in range(_variant_opt.item_count):
			if str(_variant_opt.get_item_metadata(i)) == _active_cfg.variant_id:
				_variant_opt.select(i)
				break
	if _kit_opt != null:
		var kid: String = _active_cfg.get_equipment_kit_id()
		var matched_k: int = 3 # Özel Konfigürasyon
		for i in range(_kit_opt.item_count):
			if str(_kit_opt.get_item_metadata(i)) == kid:
				matched_k = i
				break
		_kit_opt.select(matched_k)
	if _tool_opt != null:
		var ft: String = _active_cfg.get_front_tool_id()
		for i in range(_tool_opt.item_count):
			if str(_tool_opt.get_item_metadata(i)) == ft:
				_tool_opt.select(i)
				break
	if _chk_sonar != null: _chk_sonar.set_pressed_no_signal(_active_cfg.has_sonar)
	if _chk_dvl != null: _chk_dvl.set_pressed_no_signal(_active_cfg.has_dvl)
	if _chk_alt != null: _chk_alt.set_pressed_no_signal(_active_cfg.has_altimeter())
	if _chk_lasers != null: _chk_lasers.set_pressed_no_signal(_active_cfg.has_lasers())
	if _chk_batt != null: _chk_batt.set_pressed_no_signal(bool(_active_cfg.accessories.get("extra_battery", false)))
	if gs != null and _site_opt != null:
		var sid: String = str(gs.get("selected_site_id"))
		for i in range(_site_opt.item_count):
			if str(_site_opt.get_item_metadata(i)) == sid:
				_site_opt.select(i)
				break
	if gs != null and _env_opt != null:
		_env_opt.select(clampi(int(gs.get("selected_env_profile")), 0, 4))
	if _hydro_lbl != null:
		var h: Dictionary = _active_cfg.analyze_hydrostatics()
		var rho_tag: String = "Tatlı Su (Test Havuzu)" if in_test_tank else ("%.0f kg/m³" % _active_cfg.water_density)
		_hydro_lbl.text = "Kütle: %.2f kg | Net: %+.2f kgf (%s)\nPitch: %+.1f° | Roll: %+.1f° | BG: %.1f cm\nEzilme Derinliği: %.0f m" % [
			_active_cfg.dry_mass_kg, float(h["net_buoyancy_kgf"]), rho_tag, float(h["static_pitch_deg"]), float(h["static_roll_deg"]), float(h["bg_y_m"]) * 100.0, _active_cfg.crush_depth_m
		]


func _sync_damage_banner() -> void:
	var gs: Node = get_node_or_null("/root/GameSession")
	if _status_lbl == null or gs == null:
		return
	_status_lbl.text = str(gs.call("get_status_summary_tr"))
	var needs_fix: bool = bool(gs.call("has_damage_or_drain"))
	_status_lbl.add_theme_color_override("font_color", CockpitTheme.RED_BRIGHT if needs_fix else CockpitTheme.GREEN_BRIGHT)
	if _repair_btn != null:
		_repair_btn.visible = needs_fix


func _rebuild_rov_and_rack() -> void:
	_active_cfg.sync_assembly_hydrostatics(_active_cfg.water_density)
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null:
		gs.call("set_active_config", _active_cfg)
	if rov != null:
		rov.rebuild_from_config(_active_cfg)
		_apply_workshop_rov_visual_state()
		if in_test_tank:
			_place_rov_in_tank()
		else:
			_place_rov_on_bench()
	_refresh_rack_accessories()
	_sync_ui_from_config()


func _on_variant_picked(idx: int) -> void:
	var vid: String = str(_variant_opt.get_item_metadata(idx))
	_active_cfg = ROVConfig.create_by_variant(vid)
	_rebuild_rov_and_rack()


func _on_kit_picked(idx: int) -> void:
	var kit_id: String = str(_kit_opt.get_item_metadata(idx))
	if kit_id == "custom":
		return
	_active_cfg.apply_equipment_kit(kit_id)
	_rebuild_rov_and_rack()


func _on_tool_picked(idx: int) -> void:
	var new_key: String = str(_tool_opt.get_item_metadata(idx))
	var cur_key: String = _active_cfg.get_front_tool_id()
	if cur_key != "none" and new_key != "none" and cur_key != new_key and _slot_conflict_dlg != null:
		_pending_tool_key = new_key
		_slot_conflict_dlg.dialog_text = "Ön görev yuvası şu an dolu (%s).\n'%s' ile değiştirmek istiyor musunuz?" % [cur_key, new_key]
		_slot_conflict_dlg.popup_centered()
		return
	_apply_front_tool(new_key)


func _apply_front_tool(tool_key: String) -> void:
	_active_cfg.set_front_tool(tool_key)
	_rebuild_rov_and_rack()


func _on_acc_toggle(key: String, val: bool) -> void:
	_active_cfg.accessories[key] = val
	_rebuild_rov_and_rack()


func _on_auto_balance() -> void:
	var res: Dictionary = HydrostaticAssemblySolver.auto_balance_config(_active_cfg, 0.16, _active_cfg.water_density)
	_rebuild_rov_and_rack()
	if _status_lbl != null:
		_status_lbl.text = str(res.get("summary_tr", "Oto dengeleme tamamlandı"))


func _on_site_picked(idx: int) -> void:
	var sid: String = str(_site_opt.get_item_metadata(idx))
	var meta: Dictionary = UnderwaterWorld.get_dive_site_meta(sid)
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null:
		gs.call("set_selected_site", sid, int(meta.get("default_profile", 0)))
	_saved_site_water_density = float(EnvironmentAssetLoader.get_site_manifest(sid).get("water_density_kg_m3", 1025.0))
	if not in_test_tank:
		_active_cfg.water_density = _saved_site_water_density
	_rebuild_rov_and_rack()


func _on_env_picked(idx: int) -> void:
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null:
		gs.set("selected_env_profile", idx)


func _on_repair_pressed() -> void:
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null:
		gs.call("repair_and_recharge")
	if rov != null:
		rov.perform_full_maintenance()
		_apply_workshop_rov_visual_state()
	_sync_damage_banner()


func _on_launch_dive() -> void:
	if in_test_tank:
		_place_rov_on_bench()
	var gs: Node = get_node_or_null("/root/GameSession")
	var sm: Node = get_node_or_null("/root/SceneManager")
	if gs != null:
		gs.call("set_active_config", _active_cfg)
		if sm != null:
			sm.call("go_to_dive", str(gs.get("selected_site_id")), int(gs.get("selected_env_profile")), _active_cfg)


func _start_mavlink_if_needed() -> void:
	var mav: Node = get_node_or_null("/root/MAVLinkBridge")
	if mav != null and not bool(mav.get("enabled")):
		if not OS.get_cmdline_user_args().has("--mavlink-off"):
			mav.call("start_bridge", "127.0.0.1", 14550, 14555)
			if rov != null:
				mav.get("params").call("sync_from_rov", rov)
