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
	["bluerov2_std", "KOBRA-6 (6× MITRAS)"],
	["bluerov2_heavy", "ANAKONDA-8 (8× MITRAS)"],
	["torpedo_hybrid", "ENGİN-X (6× MITRAS)"],
	["goliath_catamaran", "GOLYAT-8 (8× UTRAS)"],
	["micro_observer", "MANTİS-4 (4× M100)"],
	["piko4", "PİKO-4 Kafes (4× M100)"],
	["marti6", "MARTI-6 Kıyı (6× MITRAS)"],
	["akin6", "AKIN-6 Sprint (4× UTRAS + 2× MITRAS)"],
	["atlas8", "ATLAS-8 Derin Su (8× UTRAS)"],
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

var console := preload("res://scripts/ui/hangar_console.gd").new()
var _ui_layer: CanvasLayer = null
var _status_lbl: Label = null
var _repair_btn: Button = null
var _tank_btn: Button = null
var _hydro_lbl: Label = null
const ENCLOSURE_OPTIONS: Array[Array] = [
	["acrylic_3in", "3\" Akrilik Tüp (100 m)"],
	["acrylic_4in", "4\" Akrilik Tüp (100 m)"],
	["aluminum_4in", "4\" Alüminyum 6061 (300 m)"],
	["atlas_400", "ATLAS Derin Su (400 m)"],
]

const TETHER_MODE_OPTIONS: Array[Array] = [
	["realistic", "Gerçekçi"],
	["simplified", "Basitleştirilmiş"],
	["off", "Kablosuz (AUV Modu)"],
]

const TETHER_LEN_PRESETS: Array[Array] = [
	["auto", "Otomatik (Bölge Varsayılanı)"],
	["30", "30 m (Kısa — Yakın Çapa)"],
	["50", "50 m (Standart)"],
	["100", "100 m (Orta Menzil)"],
	["150", "150 m (Uzun Menzil)"],
	["250", "250 m (Derin Operasyon)"],
	["custom", "Özel Kablo Boyu (m)..."],
]

const USVConfigScript := preload("res://scripts/core/usv_config.gd")
const DegzKemiModelScript := preload("res://scripts/models/degz_kemi_model.gd")
const BlueBoatModelScript := preload("res://scripts/models/blueboat_model.gd")
const WeatherTimeSystemScript := preload("res://scripts/world/weather_time_system.gd")

var _variant_opt: OptionButton = null
var _enclosure_opt: OptionButton = null
var _depth_warn_lbl: Label = null
var _kit_opt: OptionButton = null
var _tool_opt: OptionButton = null
var _site_opt: OptionButton = null
var _env_opt: OptionButton = null
var _batt_info_lbl: Label = null
var _batt_drain_opt: OptionButton = null
var _tether_mode_opt: OptionButton = null
var _tether_type_opt: OptionButton = null
var _tether_len_box: VBoxContainer = null
var _chk_tutorials: CheckBox = null
var _chk_markers: CheckBox = null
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

# USV Surface Vessel Controls & Live 3D Turntable Preview
var _usv_site_btn: Button = null
var _usv_note_lbl: Label = null
var _usv_variant_opt: OptionButton = null
var _usv_livery_opt: OptionButton = null
var _usv_bow_cam_chk: CheckBox = null
var _usv_carry_rov_chk: CheckBox = null
var _usv_dvl_chk: CheckBox = null
var _usv_sonar_chk: CheckBox = null
var _usv_weather_opt: OptionButton = null
var _usv_time_opt: OptionButton = null
var _usv_support_opt: OptionButton = null
var _usv_spec_lbl: Label = null
var _tether_len_preset_opt: OptionButton = null
var _tether_len_custom_spin: SpinBox = null
var _usv_cable_preset_opt: OptionButton = null
var _usv_cable_custom_spin: SpinBox = null
var _suppress_usv_sync: bool = false

var _usv_preview_root: Node3D = null
var _usv_preview_model: Node3D = null
var _usv_preview_cradle_anchor: Node3D = null
var _usv_preview_cfg = null
var _usv_preview_variant_id: String = ""
var _usv_preview_sig: String = ""
var _usv_preview_active: bool = false
var _usv_preview_aabb_size: Vector3 = Vector3(0.45, 0.57, 1.15)


func _ready() -> void:
	_silence_underwater_audio()
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null:
		_active_cfg = (gs.call("ensure_config") as ROVConfig).duplicate_config()
	else:
		_active_cfg = ROVConfig.create_bluerov2_standard()

	_setup_environment()
	_load_atolye_glb()
	_setup_camera()
	_spawn_rov()
	_spawn_usv_preview_root()
	_refresh_rack_accessories()
	_build_ui()
	_apply_cam_anchor("CamAnchor_Overview", true)
	_sync_ui_from_config()
	_sync_damage_banner()
	console.finish()
	_start_mavlink_if_needed()


func _silence_underwater_audio() -> void:
	var aud: Node = get_node_or_null("/root/ROVAudio")
	if aud != null and aud.has_method("silence_underwater_loops"):
		aud.call("silence_underwater_loops")
	var tree: SceneTree = get_tree()
	if tree != null:
		for n in tree.get_nodes_in_group("rov_audio"):
			if n != aud and n != null and n.has_method("silence_underwater_loops"):
				n.call("silence_underwater_loops")


func _reset_orbit_cursor() -> void:
	_orbit_active = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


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
		if not _active_cfg.manual_hydrostatic_override:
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
		_tank_btn.text = "Havuzda test et"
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
		_tank_btn.text = "Tezgâha dön"
	_sync_ui_from_config()
	_apply_cam_anchor("CamAnchor_TestTank")


func toggle_test_tank() -> void:
	if in_test_tank:
		_place_rov_on_bench()
		console.focus_vehicle()
	else:
		if _usv_preview_active:
			console.show_page(0)
		_place_rov_in_tank()


func _select_ws_tab(tab_key: String) -> void:
	var tab_map := {
		"hull": 0, "thrusters": 0, "enclosure": 0,
		"tool": 1, "sensors": 1,
		"tether": 2,
		"site": 3,
		"settings": 4,
		"mount": 5, "layout": 5,
		"usv": 6,
	}
	console.show_page(int(tab_map.get(tab_key, 0)))


func _spawn_usv_preview_root() -> void:
	if _usv_preview_root != null and is_instance_valid(_usv_preview_root):
		return
	_usv_preview_root = Node3D.new()
	_usv_preview_root.name = "WorkshopUSVPreview"
	_usv_preview_root.visible = false
	_usv_preview_root.position = Vector3(mount_origin_pos.x, mount_origin_pos.y + 0.17, mount_origin_pos.z)
	_usv_preview_root.rotation_degrees = Vector3(0.0, 75.0, 0.0)
	add_child(_usv_preview_root)


func is_usv_preview_active() -> bool:
	return _usv_preview_active and _usv_preview_root != null and is_instance_valid(_usv_preview_root) and _usv_preview_root.visible


func get_usv_preview_variant_id() -> String:
	return _usv_preview_variant_id


func get_usv_preview_node() -> Node3D:
	return _usv_preview_root


func _build_usv_preview_config_from_session() -> Dictionary:
	var gs: Node = get_node_or_null("/root/GameSession")
	var vid: String = str(gs.get("selected_usv_variant")) if (gs != null and gs.get("selected_usv_variant") != null) else "kemi_utras"
	var lid: String = str(gs.get("selected_usv_livery")) if (gs != null and gs.get("selected_usv_livery") != null) else "degz_orange"
	var bow_cam: bool = bool(gs.get("selected_usv_bow_cam")) if (gs != null and gs.get("selected_usv_bow_cam") != null) else true
	var carry_rov: bool = bool(gs.get("usv_carry_rov")) if (gs != null and gs.get("usv_carry_rov") != null) else true
	var has_dvl: bool = bool(gs.get("usv_has_dvl")) if (gs != null and gs.get("usv_has_dvl") != null) else true
	var has_sonar: bool = bool(gs.get("usv_has_sonar")) if (gs != null and gs.get("usv_has_sonar") != null) else true
	var ucfg = USVConfigScript.create_by_variant(vid)
	ucfg.livery_id = lid
	ucfg.has_bow_camera = bow_cam
	ucfg.carry_rov_enabled = carry_rov
	ucfg.has_dvl = has_dvl
	ucfg.has_sonar = has_sonar
	var sig: String = "%s|%s|%d|%d|%d|%d" % [
		ucfg.variant_id, ucfg.livery_id,
		1 if bow_cam else 0, 1 if carry_rov else 0,
		1 if has_dvl else 0, 1 if has_sonar else 0,
	]
	return {"cfg": ucfg, "sig": sig, "carry_rov": carry_rov}


func _rebuild_usv_preview() -> void:
	_spawn_usv_preview_root()
	if _usv_preview_root == null or not is_instance_valid(_usv_preview_root):
		return
	var info: Dictionary = _build_usv_preview_config_from_session()
	var ucfg = info["cfg"]
	_usv_preview_cfg = ucfg
	_usv_preview_variant_id = str(ucfg.variant_id)
	_usv_preview_sig = str(info["sig"])

	for ch in _usv_preview_root.get_children():
		_usv_preview_root.remove_child(ch)
		ch.queue_free()
	_usv_preview_model = null
	_usv_preview_cradle_anchor = null

	var built: Dictionary
	if str(ucfg.hull_type) == "catamaran" or str(ucfg.variant_id) == "blueboat":
		built = BlueBoatModelScript.build_vessel(ucfg)
	else:
		built = DegzKemiModelScript.build_vessel(ucfg)

	_usv_preview_model = built.get("root") as Node3D
	_usv_preview_cradle_anchor = built.get("cradle_anchor") as Node3D

	for cam_k in ["mast_cam", "bow_cam", "winch_cam"]:
		var pc := built.get(cam_k) as Camera3D
		if pc != null:
			pc.current = false
	for ll in (built.get("led_lights", []) as Array):
		if ll is Light3D:
			(ll as Light3D).visible = false

	if _usv_preview_model != null:
		_usv_preview_root.add_child(_usv_preview_model)
		var aabb: AABB = _compute_node_local_aabb(_usv_preview_model)
		var min_y: float = clampf(aabb.position.y, -0.34, -0.09) if aabb.size.length_squared() > 1e-6 else -0.17
		_usv_preview_aabb_size = aabb.size if aabb.size.length_squared() > 1e-6 else Vector3(float(ucfg.beam_m), float(ucfg.height_m), float(ucfg.length_m))
		_usv_preview_root.global_position = Vector3(mount_origin_pos.x, mount_origin_pos.y - min_y + 0.015, mount_origin_pos.z)
		_usv_preview_root.rotation_degrees = Vector3(0.0, 75.0, 0.0)
		_add_usv_preview_stand_chocks(_usv_preview_root, ucfg, min_y - 0.015)

	if _usv_preview_active:
		_usv_preview_root.visible = true
		_sync_rov_to_usv_preview()


func _add_usv_preview_stand_chocks(parent_n: Node3D, ucfg, bench_local_y: float) -> void:
	var chock_mat := PBRMaterials.get_carbon_fiber(Color(0.08, 0.09, 0.11), 6.0)
	var is_cat: bool = (str(ucfg.hull_type) == "catamaran" or str(ucfg.variant_id) == "blueboat")
	var w: float = (float(ucfg.beam_m) * 0.92) if is_cat else 0.34
	var chock_h: float = maxf(0.032, (-0.11 - bench_local_y))
	for z_off in [-0.26, 0.26]:
		var mi := MeshInstance3D.new()
		mi.name = "WorkshopBoatStand"
		var bm := BoxMesh.new()
		bm.size = Vector3(w, chock_h, 0.045)
		mi.mesh = bm
		mi.position = Vector3(0.0, bench_local_y + chock_h * 0.5, z_off)
		mi.material_override = chock_mat
		parent_n.add_child(mi)


func _sync_rov_to_usv_preview() -> void:
	if rov == null or not is_instance_valid(rov) or not _usv_preview_active:
		return
	var gs: Node = get_node_or_null("/root/GameSession")
	var carry_rov: bool = bool(gs.get("usv_carry_rov")) if (gs != null and gs.get("usv_carry_rov") != null) else true
	rov.physics_active = false
	rov.freeze = true
	rov.linear_velocity = Vector3.ZERO
	rov.angular_velocity = Vector3.ZERO
	if carry_rov and _usv_preview_cradle_anchor != null and is_instance_valid(_usv_preview_cradle_anchor) and _usv_preview_model != null and is_instance_valid(_usv_preview_model) and _usv_preview_root != null:
		var rov_bottom_y: float = -0.14
		if rov._collision_shape != null and rov._collision_shape.shape is BoxShape3D:
			rov_bottom_y = rov._collision_shape.position.y - ((rov._collision_shape.shape as BoxShape3D).size.y * 0.5)
		var lift_y: float = clampf((-rov_bottom_y) - 0.025, 0.04, 0.18)
		var cradle_xf: Transform3D = _usv_preview_root.transform * _usv_preview_model.transform * _usv_preview_cradle_anchor.transform
		rov.global_transform = cradle_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, lift_y, 0.0))
		rov.scale = Vector3.ONE
		rov.visible = true
	else:
		rov.visible = false


func _set_usv_preview_active(active: bool) -> void:
	if active:
		if in_test_tank:
			_place_rov_on_bench()
		_usv_preview_active = true
		_rebuild_usv_preview()
		if _usv_preview_root != null and is_instance_valid(_usv_preview_root):
			_usv_preview_root.visible = true
		_sync_rov_to_usv_preview()
		# Pull workshop camera back slightly so the 1.5–1.7 m USV + docked ROV sit cleanly centered between panels.
		var center_usv: Vector3 = Vector3(mount_origin_pos.x, mount_origin_pos.y + 0.34, mount_origin_pos.z)
		_cam_look_target = center_usv
		_cam_target_pos = center_usv + Vector3(1.55, 0.96, 1.95)
		_cam_target_fov = 48.0
		_manual_orbit = false
		var dv_u: Vector3 = _cam_target_pos - _cam_look_target
		_orbit_dist = maxf(1.2, dv_u.length())
		_orbit_yaw = atan2(dv_u.x, dv_u.z)
		_orbit_pitch = asin(clampf(dv_u.y / _orbit_dist, -0.95, 0.95))
	else:
		_usv_preview_active = false
		if _usv_preview_root != null and is_instance_valid(_usv_preview_root):
			_usv_preview_root.visible = false
		if rov != null and is_instance_valid(rov):
			if rov.get_parent() != self:
				if rov.get_parent() != null:
					rov.get_parent().remove_child(rov)
				add_child(rov)
			rov.scale = Vector3.ONE
			rov.visible = true
			if not in_test_tank:
				_place_rov_on_bench()
		if not in_test_tank and _cam_anchors.has(_active_cam_key):
			_apply_cam_anchor(_active_cam_key, false)


static func _safe_mesh_aabb(m: Mesh) -> AABB:
	if m == null:
		return AABB()
	if m is BoxMesh:
		var s: Vector3 = (m as BoxMesh).size
		return AABB(-s * 0.5, s)
	if m is CylinderMesh:
		var cm := m as CylinderMesh
		var r: float = maxf(cm.top_radius, cm.bottom_radius)
		var h: float = cm.height
		return AABB(Vector3(-r, -h * 0.5, -r), Vector3(r * 2.0, h, r * 2.0))
	if m is SphereMesh:
		var sm := m as SphereMesh
		var r: float = sm.radius
		var hh: float = sm.height * 0.5
		return AABB(Vector3(-r, -hh, -r), Vector3(r * 2.0, hh, r * 2.0))
	if m is ArrayMesh and (m as ArrayMesh).get_surface_count() > 0:
		return m.get_aabb()
	return AABB()


static func _transform_aabb(xf: Transform3D, aabb: AABB) -> AABB:
	var p: Vector3 = aabb.position
	var s: Vector3 = aabb.size
	var corners: Array[Vector3] = [
		xf * Vector3(p.x, p.y, p.z),
		xf * Vector3(p.x + s.x, p.y, p.z),
		xf * Vector3(p.x, p.y + s.y, p.z),
		xf * Vector3(p.x, p.y, p.z + s.z),
		xf * Vector3(p.x + s.x, p.y + s.y, p.z),
		xf * Vector3(p.x + s.x, p.y, p.z + s.z),
		xf * Vector3(p.x, p.y + s.y, p.z + s.z),
		xf * Vector3(p.x + s.x, p.y + s.y, p.z + s.z),
	]
	var out := AABB(corners[0], Vector3.ZERO)
	for i in range(1, corners.size()):
		out = out.expand(corners[i])
	return out


func _compute_node_local_aabb(node: Node3D, rel_xf: Transform3D = Transform3D.IDENTITY) -> AABB:
	var has_any: bool = false
	var merged := AABB()
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null and mi.visible:
			var sb: AABB = _safe_mesh_aabb(mi.mesh)
			if sb.size.length_squared() > 1e-8:
				merged = _transform_aabb(rel_xf, sb)
				has_any = true
	for ch in node.get_children():
		if ch is Node3D and (ch as Node3D).visible:
			var cn := ch as Node3D
			var child_b: AABB = _compute_node_local_aabb(cn, rel_xf * cn.transform)
			if child_b.size.length_squared() > 1e-8:
				if not has_any:
					merged = child_b
					has_any = true
				else:
					merged = merged.merge(child_b)
	return merged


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
			b.set_pressed_no_signal(str(k) == _active_cam_key)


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

	# Pass 3: Keep camera outside active vehicle hull sphere from ANY orbit angle
	if _usv_preview_active and _usv_preview_root != null and is_instance_valid(_usv_preview_root):
		var usv_center: Vector3 = _usv_preview_root.global_position + Vector3(0.0, 0.14, 0.0)
		var usv_min_r: float = minf(maxf(0.68, _usv_preview_aabb_size.length() * 0.5) + 0.22, 4.25)
		var from_usv: Vector3 = safe_p - usv_center
		if from_usv.length() < usv_min_r:
			var push_dir_u: Vector3 = from_usv.normalized() if from_usv.length_squared() > 1e-4 else Vector3(-0.6, 0.45, 0.65).normalized()
			safe_p = usv_center + push_dir_u * usv_min_r
			safe_p.x = clampf(safe_p.x, -6.55, 6.55)
			safe_p.y = clampf(safe_p.y, 0.24, 4.88)
			safe_p.z = clampf(safe_p.z, -4.55, 4.55)
			hit = true
	elif rov != null and is_instance_valid(rov):
		var rov_center: Vector3 = rov.global_position
		var rov_min_r: float = minf(maxf(0.28, rov.hull_aabb.size.length() * 0.5) + 0.18, 4.25)
		var from_rov: Vector3 = safe_p - rov_center
		if from_rov.length() < rov_min_r:
			var push_dir: Vector3 = from_rov.normalized() if from_rov.length_squared() > 1e-4 else Vector3(0.0, 0.6, 0.8).normalized()
			safe_p = rov_center + push_dir * rov_min_r
			safe_p.x = clampf(safe_p.x, -6.55, 6.55)
			safe_p.y = clampf(safe_p.y, 0.24, 4.88)
			safe_p.z = clampf(safe_p.z, -4.55, 4.55)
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
			var hull_r: float = maxf(0.65, _usv_preview_aabb_size.length() * 0.5) if _usv_preview_active else (maxf(0.28, rov.hull_aabb.size.length() * 0.5) if rov != null else 0.34)
			var min_od: float = clampf(hull_r + 0.32, 0.72, 4.35)
			var max_od: float = maxf(6.5, min_od + 1.0)
			_orbit_dist = clampf(_orbit_dist, min_od, max_od)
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
				_reset_orbit_cursor()
				if _controls_overlay.visible:
					_controls_overlay.close_overlay()
				else:
					_controls_overlay.open_overlay()
				get_viewport().set_input_as_handled()
				return
			elif kev.keycode == KEY_F10:
				_reset_orbit_cursor()
				get_viewport().set_input_as_handled()
				_on_open_advanced_workshop()
				return
			elif kev.keycode == KEY_ESCAPE:
				if _controls_overlay != null and _controls_overlay.visible:
					_controls_overlay.close_overlay()
					_reset_orbit_cursor()
					get_viewport().set_input_as_handled()
					return
				if _dyno_overlay != null and _dyno_overlay.visible:
					_dyno_overlay.close_overlay()
					_reset_orbit_cursor()
					get_viewport().set_input_as_handled()
					return
	if (_controls_overlay != null and _controls_overlay.visible) or (_dyno_overlay != null and _dyno_overlay.visible):
		return
	if console.home.visible:
		return
	if event.is_action_pressed("ui_cancel"):
		console.show_home()
		get_viewport().set_input_as_handled()
		return
	if console.editor.enabled:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_orbit_active = mb.pressed
			if mb.pressed:
				_manual_orbit = true
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_manual_orbit = true
			var hr_u: float = maxf(0.65, _usv_preview_aabb_size.length() * 0.5) if _usv_preview_active else (maxf(0.28, rov.hull_aabb.size.length() * 0.5) if rov != null else 0.34)
			var min_od: float = clampf(hr_u + 0.32, 0.72, 4.35)
			var max_od: float = maxf(6.5, min_od + 1.0)
			_orbit_dist = clampf(_orbit_dist - 0.25, min_od, max_od)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_manual_orbit = true
			var hr_d: float = maxf(0.65, _usv_preview_aabb_size.length() * 0.5) if _usv_preview_active else (maxf(0.28, rov.hull_aabb.size.length() * 0.5) if rov != null else 0.34)
			var min_od2: float = clampf(hr_d + 0.32, 0.72, 4.35)
			var max_od2: float = maxf(6.5, min_od2 + 1.0)
			_orbit_dist = clampf(_orbit_dist + 0.25, min_od2, max_od2)
	elif event is InputEventMouseMotion and _orbit_active:
		var mm := event as InputEventMouseMotion
		_orbit_yaw -= mm.relative.x * 0.008
		_orbit_pitch = clampf(_orbit_pitch + mm.relative.y * 0.007, -0.30, 1.25)


func _controls_overlay_open() -> void:
	_reset_orbit_cursor()
	_controls_overlay.open_overlay()


func _build_ui() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 10
	add_child(_ui_layer)
	_ui_layer.add_child(console)
	console.build(self)
	var lv: VBoxContainer = console.pages[0]
	console.caption(lv,"ŞASİ")
	_variant_opt = OptionButton.new()
	for vo in VARIANT_OPTIONS:
		_variant_opt.add_item(str(vo[1]))
		_variant_opt.set_item_metadata(_variant_opt.item_count - 1, str(vo[0]))
	_variant_opt.item_selected.connect(_on_variant_picked)
	lv.add_child(_variant_opt)

	console.caption(lv,"BASINÇLI HAZNE")
	_enclosure_opt = OptionButton.new()
	for eo in ENCLOSURE_OPTIONS:
		_enclosure_opt.add_item(str(eo[1]))
		_enclosure_opt.set_item_metadata(_enclosure_opt.item_count - 1, str(eo[0]))
	_enclosure_opt.item_selected.connect(_on_enclosure_picked)
	lv.add_child(_enclosure_opt)

	lv = console.pages[1]
	console.caption(lv,"EKİPMAN PAKETİ")
	_kit_opt = OptionButton.new()
	_kit_opt.add_item("Kit: Boş Şasi (2×LED)"); _kit_opt.set_item_metadata(0, "bare_2led")
	_kit_opt.add_item("Kit: Gözlem (Altimetre+Lazer)"); _kit_opt.set_item_metadata(1, "inspection_kit")
	_kit_opt.add_item("Kit: Tam Offshore (Sonar+DVL+Kol)"); _kit_opt.set_item_metadata(2, "full_offshore_kit")
	_kit_opt.add_item("Özel yerleşim"); _kit_opt.set_item_metadata(3, "custom")
	_kit_opt.item_selected.connect(_on_kit_picked)
	lv.add_child(_kit_opt)

	console.caption(lv,"ÖN EKİPMAN")
	_tool_opt = OptionButton.new()
	for to in FRONT_TOOL_OPTIONS:
		_tool_opt.add_item(str(to[1]))
		_tool_opt.set_item_metadata(_tool_opt.item_count - 1, str(to[0]))
	_tool_opt.item_selected.connect(_on_tool_picked)
	lv.add_child(_tool_opt)

	console.caption(lv,"SENSÖRLER")
	_chk_sonar = CheckBox.new(); _chk_sonar.text = "Ping360 Sonar"; _chk_sonar.toggled.connect(func(v): _on_acc_toggle("has_sonar", v)); lv.add_child(_chk_sonar)
	_chk_dvl = CheckBox.new(); _chk_dvl.text = "DVL-A50 Hız Sensörü"; _chk_dvl.toggled.connect(func(v): _on_acc_toggle("has_dvl", v)); lv.add_child(_chk_dvl)
	_chk_alt = CheckBox.new(); _chk_alt.text = "Ping1D Altimetre"; _chk_alt.toggled.connect(func(v): _on_acc_toggle("has_altimeter", v)); lv.add_child(_chk_alt)
	_chk_lasers = CheckBox.new(); _chk_lasers.text = "10 cm Çift Ölçüm Lazeri"; _chk_lasers.toggled.connect(func(v): _on_acc_toggle("has_lasers", v)); lv.add_child(_chk_lasers)
	lv = console.pages[2]
	_chk_batt = CheckBox.new(); _chk_batt.text = "Ek 4S LiPo Batarya Tüpü"; _chk_batt.toggled.connect(func(v): _on_acc_toggle("extra_battery", v)); lv.add_child(_chk_batt)

	lv = console.pages[0]
	console.caption(lv,"DENGE")
	_hydro_lbl = Label.new()
	_hydro_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hydro_lbl.add_theme_font_size_override("font_size", 16)
	_hydro_lbl.add_theme_color_override("font_color", Color("b4d0df"))
	lv.add_child(_hydro_lbl)

	console.action(lv,"Otomatik dengele",_on_auto_balance,"gauge")
	_tank_btn = console.action(lv,"Havuzda test et",toggle_test_tank,"hull")
	console.action(lv,"Harici CAD (.3MF/.STEP) · F10",_on_open_advanced_workshop,"tool")
	console.action(lv,"Motor test tezgâhı",func():
		_reset_orbit_cursor()
		_dyno_overlay.open_for_config(_active_cfg)
	,"gauge")

	lv = console.pages[2]
	_batt_info_lbl = Label.new()
	_batt_info_lbl.add_theme_font_size_override("font_size", 16)
	_batt_info_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	lv.add_child(_batt_info_lbl)

	var drain_row := HBoxContainer.new()
	lv.add_child(drain_row)
	console.caption(drain_row,"Tüketim   ")
	_batt_drain_opt = OptionButton.new()
	_batt_drain_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for sc_pair in [[1.0, "1x (Gerçek Zaman)"], [4.0, "4x (Hızlı)"], [8.0, "8x (Test)"]]:
		_batt_drain_opt.add_item(str(sc_pair[1]))
		_batt_drain_opt.set_item_metadata(_batt_drain_opt.item_count - 1, float(sc_pair[0]))
	_batt_drain_opt.item_selected.connect(_on_batt_drain_picked)
	drain_row.add_child(_batt_drain_opt)

	console.caption(lv,"KABLO FİZİĞİ")
	_tether_mode_opt = OptionButton.new()
	for tm in TETHER_MODE_OPTIONS:
		_tether_mode_opt.add_item(str(tm[1]))
		_tether_mode_opt.set_item_metadata(_tether_mode_opt.item_count - 1, str(tm[0]))
	_tether_mode_opt.item_selected.connect(_on_tether_mode_picked)
	lv.add_child(_tether_mode_opt)

	_tether_type_opt = OptionButton.new()
	for kind in TetherSim.CABLES:
		_tether_type_opt.add_item(TetherSim.cable_label(kind))
		_tether_type_opt.set_item_metadata(_tether_type_opt.item_count - 1, kind)
	_tether_type_opt.item_selected.connect(_on_tether_type_picked)
	_tether_type_opt.visible = not TetherSim.TETHER_SUSPENDED
	lv.add_child(_tether_type_opt)

	_tether_len_box = VBoxContainer.new()
	_tether_len_box.add_theme_constant_override("separation", 8)
	lv.add_child(_tether_len_box)
	console.caption(_tether_len_box, "KABLO BOYU (MAKARA)")
	_tether_len_preset_opt = OptionButton.new()
	for tlp in TETHER_LEN_PRESETS:
		_tether_len_preset_opt.add_item(str(tlp[1]))
		_tether_len_preset_opt.set_item_metadata(_tether_len_preset_opt.item_count - 1, str(tlp[0]))
	_tether_len_preset_opt.item_selected.connect(_on_tether_len_preset_picked)
	_tether_len_box.add_child(_tether_len_preset_opt)

	var tl_row := HBoxContainer.new()
	_tether_len_box.add_child(tl_row)
	var tl_lbl := console.hint(tl_row, "Özel boy (15–500 m):")
	tl_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tether_len_custom_spin = SpinBox.new()
	_tether_len_custom_spin.min_value = 15.0; _tether_len_custom_spin.max_value = 500.0; _tether_len_custom_spin.step = 5.0
	_tether_len_custom_spin.suffix = " m"; _tether_len_custom_spin.value = 50.0
	_tether_len_custom_spin.custom_minimum_size = Vector2(126, 40)
	_tether_len_custom_spin.value_changed.connect(_on_tether_len_custom_changed)
	tl_row.add_child(_tether_len_custom_spin)

	lv = console.pages[4]
	_chk_tutorials = CheckBox.new()
	_chk_tutorials.text = "Öğreticiler Aktif"
	_chk_tutorials.toggled.connect(func(v: bool):
		var gs_t: Node = get_node_or_null("/root/GameSession")
		if gs_t != null:
			gs_t.call("set_tutorials_enabled", v)
	)
	lv.add_child(_chk_tutorials)

	_chk_markers = CheckBox.new()
	_chk_markers.text = "3B Yer İşaretleri"
	_chk_markers.toggled.connect(func(v: bool):
		var gs_m: Node = get_node_or_null("/root/GameSession")
		if gs_m != null:
			gs_m.call("set_world_markers_enabled", v)
	)
	lv.add_child(_chk_markers)

	lv = console.pages[3]
	console.caption(lv,"BÖLGE")
	_site_opt = OptionButton.new()
	for sm in UnderwaterWorld.DIVE_SITES:
		_site_opt.add_item(str(sm["title"]))
		_site_opt.set_item_metadata(_site_opt.item_count - 1, str(sm["id"]))
	_site_opt.item_selected.connect(_on_site_picked)
	lv.add_child(_site_opt)

	console.caption(lv,"SU KOŞULLARI")
	_env_opt = OptionButton.new()
	_env_opt.add_item("Açık Deniz", UnderwaterWorld.EnvironmentProfile.OPEN_SEA)
	_env_opt.add_item("Gece / Abisal", UnderwaterWorld.EnvironmentProfile.NIGHT_DIVE)
	_env_opt.add_item("Bulanık Göl", UnderwaterWorld.EnvironmentProfile.TURBID_LAKE)
	_env_opt.add_item("Kıyı / Resif", UnderwaterWorld.EnvironmentProfile.COASTAL_REEF)
	_env_opt.add_item("Test Havuzu", UnderwaterWorld.EnvironmentProfile.TEST_POOL)
	_env_opt.item_selected.connect(_on_env_picked)
	lv.add_child(_env_opt)

	_depth_warn_lbl = console.hint(lv,"")
	_depth_warn_lbl.visible = false

	# Page 6: Surface Vessel (USV) — Degz Kemi & BlueBoat + Weather/Time + Tandem Cable
	var pg_usv: VBoxContainer = console.pages[6]
	_usv_note_lbl = console.hint(pg_usv, "")
	_usv_site_btn = console.action(pg_usv, "Açık Deniz (USV) Haritasını Seç", func():
		var idx_oo: int = -1
		for i in range(_site_opt.item_count):
			if str(_site_opt.get_item_metadata(i)) == "acik_deniz_kemi":
				idx_oo = i
				break
		if idx_oo >= 0:
			_site_opt.select(idx_oo)
			_on_site_picked(idx_oo)
	, "pin", true, 46, 16)

	console.caption(pg_usv, "SU ÜSTÜ ARACI MODELİ")
	_usv_variant_opt = OptionButton.new()
	for uv in USVConfigScript.get_variant_list():
		_usv_variant_opt.add_item(str(uv["display_name"]))
		_usv_variant_opt.set_item_metadata(_usv_variant_opt.item_count - 1, str(uv["id"]))
	_usv_variant_opt.item_selected.connect(_on_usv_variant_picked)
	pg_usv.add_child(_usv_variant_opt)

	console.caption(pg_usv, "GÖVDE KAPLAMA & RENK")
	_usv_livery_opt = OptionButton.new()
	for lv_it in USVConfigScript.get_livery_list():
		_usv_livery_opt.add_item(str(lv_it["name"]))
		_usv_livery_opt.set_item_metadata(_usv_livery_opt.item_count - 1, str(lv_it["id"]))
	_usv_livery_opt.item_selected.connect(_on_usv_livery_picked)
	pg_usv.add_child(_usv_livery_opt)

	console.caption(pg_usv, "DONANIM & MOD")
	_usv_carry_rov_chk = CheckBox.new()
	_usv_carry_rov_chk.text = "ROV Taşıma Modu (Kızakta ROV)"
	_usv_carry_rov_chk.toggled.connect(func(v: bool):
		if _suppress_usv_sync: return
		var gs_c: Node = get_node_or_null("/root/GameSession")
		if gs_c != null and gs_c.has_method("set_usv_options"):
			gs_c.call("set_usv_options", v, null, null)
		if _usv_preview_active:
			_rebuild_usv_preview()
		_sync_ui_from_config()
	)
	pg_usv.add_child(_usv_carry_rov_chk)

	_usv_bow_cam_chk = CheckBox.new()
	_usv_bow_cam_chk.text = "Burun Kamerası (Sabit Geniş Açı)"
	_usv_bow_cam_chk.toggled.connect(func(v: bool):
		if _suppress_usv_sync: return
		var gs_b: Node = get_node_or_null("/root/GameSession")
		if gs_b != null and gs_b.has_method("set_usv_selection"):
			gs_b.call("set_usv_selection", str(gs_b.get("selected_usv_variant")), str(gs_b.get("selected_usv_livery")), v, str(gs_b.get("selected_usv_support_mode")))
		if _usv_preview_active:
			_rebuild_usv_preview()
		_sync_ui_from_config()
	)
	pg_usv.add_child(_usv_bow_cam_chk)

	_usv_dvl_chk = CheckBox.new()
	_usv_dvl_chk.text = "DVL Dalga-Akıntı Dengeleme"
	_usv_dvl_chk.toggled.connect(func(v: bool):
		if _suppress_usv_sync: return
		var gs_d: Node = get_node_or_null("/root/GameSession")
		if gs_d != null and gs_d.has_method("set_usv_options"):
			gs_d.call("set_usv_options", null, v, null)
		if _usv_preview_active:
			_rebuild_usv_preview()
		_sync_ui_from_config()
	)
	pg_usv.add_child(_usv_dvl_chk)

	_usv_sonar_chk = CheckBox.new()
	_usv_sonar_chk.text = "Yüzey Ping / Alt-Su Sonarı"
	_usv_sonar_chk.toggled.connect(func(v: bool):
		if _suppress_usv_sync: return
		var gs_s: Node = get_node_or_null("/root/GameSession")
		if gs_s != null and gs_s.has_method("set_usv_options"):
			gs_s.call("set_usv_options", null, null, v)
		if _usv_preview_active:
			_rebuild_usv_preview()
		_sync_ui_from_config()
	)
	pg_usv.add_child(_usv_sonar_chk)

	console.caption(pg_usv, "HAVA DURUMU & SAAT")
	_usv_weather_opt = OptionButton.new()
	for w_it in WeatherTimeSystemScript.get_weather_options():
		_usv_weather_opt.add_item(str(w_it[1]))
		_usv_weather_opt.set_item_metadata(_usv_weather_opt.item_count - 1, str(w_it[0]))
	_usv_weather_opt.item_selected.connect(func(idx: int):
		if _suppress_usv_sync: return
		var gs_w: Node = get_node_or_null("/root/GameSession")
		if gs_w != null and gs_w.has_method("set_weather_settings"):
			gs_w.call("set_weather_settings", str(_usv_weather_opt.get_item_metadata(idx)), "")
		_sync_ui_from_config()
	)
	pg_usv.add_child(_usv_weather_opt)

	_usv_time_opt = OptionButton.new()
	for t_it in WeatherTimeSystemScript.get_time_options():
		_usv_time_opt.add_item(str(t_it[1]))
		_usv_time_opt.set_item_metadata(_usv_time_opt.item_count - 1, str(t_it[0]))
	_usv_time_opt.item_selected.connect(func(idx: int):
		if _suppress_usv_sync: return
		var gs_tm: Node = get_node_or_null("/root/GameSession")
		if gs_tm != null and gs_tm.has_method("set_weather_settings"):
			gs_tm.call("set_weather_settings", "", str(_usv_time_opt.get_item_metadata(idx)))
		_sync_ui_from_config()
	)
	pg_usv.add_child(_usv_time_opt)

	console.caption(pg_usv, "ROV SUALTINDAYKEN DESTEK MODU")
	_usv_support_opt = OptionButton.new()
	_usv_support_opt.add_item("Serbest / Sürüklenebilir (Kablo ile Çek)"); _usv_support_opt.set_item_metadata(0, "drift")
	_usv_support_opt.add_item("GPS LOITER (Konum Tut)"); _usv_support_opt.set_item_metadata(1, "loiter")
	_usv_support_opt.add_item("USBL Takip (ROV'u Üstten İzle)"); _usv_support_opt.set_item_metadata(2, "follow_rov")
	_usv_support_opt.item_selected.connect(_on_usv_support_picked)
	pg_usv.add_child(_usv_support_opt)

	console.caption(pg_usv, "TANDEM KABLO BOYU")
	_usv_cable_preset_opt = OptionButton.new()
	for tlp2 in TETHER_LEN_PRESETS:
		_usv_cable_preset_opt.add_item(str(tlp2[1]))
		_usv_cable_preset_opt.set_item_metadata(_usv_cable_preset_opt.item_count - 1, str(tlp2[0]))
	_usv_cable_preset_opt.item_selected.connect(_on_usv_cable_preset_picked)
	pg_usv.add_child(_usv_cable_preset_opt)

	var uc_row := HBoxContainer.new()
	pg_usv.add_child(uc_row)
	var ucl := console.hint(uc_row, "Özel boy (15–500 m):")
	ucl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_usv_cable_custom_spin = SpinBox.new()
	_usv_cable_custom_spin.min_value = 15.0; _usv_cable_custom_spin.max_value = 500.0; _usv_cable_custom_spin.step = 5.0
	_usv_cable_custom_spin.suffix = " m"; _usv_cable_custom_spin.value = 50.0
	_usv_cable_custom_spin.custom_minimum_size = Vector2(126, 40)
	_usv_cable_custom_spin.value_changed.connect(_on_tether_len_custom_changed)
	uc_row.add_child(_usv_cable_custom_spin)

	_usv_spec_lbl = console.hint(pg_usv, "")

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
	console.add_child(_slot_conflict_dlg)

	_controls_overlay = ControlsSettingsOverlay.new()
	_controls_overlay.name = "WorkshopControlsOverlay"
	_controls_overlay.closed.connect(_reset_orbit_cursor)
	add_child(_controls_overlay)
	var al_ic: Node = get_node_or_null("/root/InputController")
	if al_ic != null:
		_controls_overlay.setup(al_ic)

	_dyno_overlay = DynoLabOverlay.new()
	_dyno_overlay.name = "WorkshopDynoOverlay"
	_dyno_overlay.closed.connect(_reset_orbit_cursor)
	add_child(_dyno_overlay)



func _is_custom_cad_config() -> bool:
	if _active_cfg == null:
		return false
	if not _active_cfg.cad_file_path.is_empty():
		return true
	for vo in VARIANT_OPTIONS:
		if str(vo[0]) == _active_cfg.variant_id:
			return false
	return true


func _is_builtin_slot_checked() -> bool:
	return _active_cfg != null and _active_cfg.cad_file_path.is_empty() and ROVAssetLoader.has_builtin_glb(_active_cfg.variant_id)


func _is_front_tool_supported(tool_key: String) -> bool:
	if tool_key == "none" or not _is_builtin_slot_checked():
		return true
	var slot_name: String = "Slot_HeavyArm" if tool_key == "heavy_arm_5dof" else "Slot_FrontTool"
	return ROVAssetLoader.variant_has_slot(_active_cfg.variant_id, slot_name)


func _is_accessory_supported(acc_key: String) -> bool:
	if _active_cfg.accessories.get("mount_layout",{}).has(acc_key.trim_prefix("has_")):
		return true
	if not _is_builtin_slot_checked():
		return true
	var slot_map := {
		"has_sonar": "Slot_Ping360",
		"has_dvl": "Slot_DVL",
		"has_altimeter": "Slot_Ping1D",
		"has_lasers": "Slot_ScalingLasers",
		"extra_battery": "Slot_AuxBattery",
	}
	if not slot_map.has(acc_key):
		return true
	return ROVAssetLoader.variant_has_slot(_active_cfg.variant_id, str(slot_map[acc_key]))


func _populate_variant_options() -> void:
	if _variant_opt == null:
		return
	_variant_opt.clear()
	for vo in VARIANT_OPTIONS:
		_variant_opt.add_item(str(vo[1]))
		_variant_opt.set_item_metadata(_variant_opt.item_count - 1, str(vo[0]))
	var saved_designs: Array[Dictionary] = ROVConfig.discover_garage_designs()
	for d in saved_designs:
		var dpath: String = str(d.get("path", ""))
		var dname: String = str(d.get("design_name", "Özel Araç"))
		var mcnt: int = int(d.get("thruster_count", 0))
		_variant_opt.add_item("★ %s (%dM · CAD)" % [dname, mcnt])
		_variant_opt.set_item_metadata(_variant_opt.item_count - 1, "custom::" + dpath)

	var sel_idx: int = -1
	if _active_cfg != null and not _active_cfg.custom_design_path.is_empty():
		var target_meta: String = "custom::" + _active_cfg.custom_design_path
		for i in range(_variant_opt.item_count):
			if str(_variant_opt.get_item_metadata(i)) == target_meta:
				sel_idx = i
				break
	if sel_idx < 0 and _is_custom_cad_config():
		var custom_label: String = "★ Özel tasarım · %s" % _active_cfg.design_name
		_variant_opt.add_item(custom_label)
		sel_idx = _variant_opt.item_count - 1
		_variant_opt.set_item_metadata(sel_idx, "__custom_cad__")
	elif sel_idx < 0 and _active_cfg != null:
		for i in range(_variant_opt.item_count):
			if str(_variant_opt.get_item_metadata(i)) == _active_cfg.variant_id:
				sel_idx = i
				break
	if sel_idx >= 0:
		_variant_opt.select(sel_idx)


func _sync_ui_from_config() -> void:
	if _active_cfg == null:
		return
	var gs: Node = get_node_or_null("/root/GameSession")
	if _variant_opt != null:
		_populate_variant_options()
	if _enclosure_opt != null:
		_enclosure_opt.set_item_disabled(3, _active_cfg.variant_id != "atlas8")
		var enc_id: String = str(_active_cfg.enclosure.get("id", "acrylic_4in"))
		for i in range(_enclosure_opt.item_count):
			if str(_enclosure_opt.get_item_metadata(i)) == enc_id:
				_enclosure_opt.select(i)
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
			var tk: String = str(_tool_opt.get_item_metadata(i))
			var ok_t: bool = _is_front_tool_supported(tk)
			_tool_opt.set_item_disabled(i, not ok_t)
			_tool_opt.set_item_tooltip(i, "" if ok_t else "Bu şaside yuva yok")
			if tk == ft:
				_tool_opt.select(i)
	var acc_pairs := [
		[_chk_sonar, "has_sonar", _active_cfg.has_sonar],
		[_chk_dvl, "has_dvl", _active_cfg.has_dvl],
		[_chk_alt, "has_altimeter", _active_cfg.has_altimeter()],
		[_chk_lasers, "has_lasers", _active_cfg.has_lasers()],
		[_chk_batt, "extra_battery", bool(_active_cfg.accessories.get("extra_battery", false))],
	]
	for ap in acc_pairs:
		var cb: CheckBox = ap[0] as CheckBox
		if cb != null:
			var sup: bool = _is_accessory_supported(str(ap[1]))
			cb.disabled = not sup
			cb.tooltip_text = "" if sup else "Bu şaside yuva yok"
			cb.set_pressed_no_signal(bool(ap[2]))
	if _batt_info_lbl != null:
		var cells: int = int(_active_cfg.battery.get("cells", 4))
		var cap_ah: float = float(_active_cfg.battery.get("capacity_ah", _active_cfg.battery_capacity_ah))
		var nom_v: float = float(_active_cfg.battery.get("nominal_v", _active_cfg.battery_voltage_nominal))
		_batt_info_lbl.text = "Batarya: %dS %.0f Ah (%.1f V nominal)" % [cells, cap_ah, nom_v]
	if gs != null and _batt_drain_opt != null:
		var ds: float = float(gs.get("battery_drain_scale"))
		var d_idx: int = 2 if ds >= 6.0 else (1 if ds >= 2.5 else 0)
		_batt_drain_opt.select(d_idx)
	if gs != null and _tether_mode_opt != null:
		var tm_s: String = str(gs.get("tether_mode"))
		for i in range(_tether_mode_opt.item_count):
			if str(_tether_mode_opt.get_item_metadata(i)) == tm_s:
				_tether_mode_opt.select(i)
				break
		if _tether_type_opt != null:
			_tether_type_opt.visible = (not TetherSim.TETHER_SUSPENDED) and (tm_s != "off")
		if _tether_len_box != null:
			_tether_len_box.visible = (not TetherSim.TETHER_SUSPENDED) and (tm_s != "off")
	if _tether_type_opt != null:
		for i in range(_tether_type_opt.item_count):
			if str(_tether_type_opt.get_item_metadata(i)) == _active_cfg.tether_type:
				_tether_type_opt.select(i)
				break
	if gs != null and _chk_tutorials != null:
		_chk_tutorials.set_pressed_no_signal(bool(gs.get("tutorials_enabled")))
	if gs != null and _chk_markers != null:
		_chk_markers.set_pressed_no_signal(bool(gs.get("world_markers_enabled")))
	var sid: String = str(gs.get("selected_site_id")) if gs != null else "baslangic"
	if gs != null and _site_opt != null:
		for i in range(_site_opt.item_count):
			if str(_site_opt.get_item_metadata(i)) == sid:
				_site_opt.select(i)
				break
	_update_depth_budget(sid,gs)
	if gs != null and _env_opt != null:
		_env_opt.select(clampi(int(gs.get("selected_env_profile")), 0, 4))
	if _hydro_lbl != null:
		var h: Dictionary = _active_cfg.analyze_hydrostatics()
		var rho_tag: String = "Tatlı Su (Test Havuzu)" if in_test_tank else ("%.0f kg/m³" % _active_cfg.water_density)
		_hydro_lbl.text = "Kütle: %.2f kg | Net: %+.2f kgf (%s)\nPitch: %+.1f° | Roll: %+.1f° | BG: %.1f cm\nEzilme Derinliği: %.0f m" % [
			_active_cfg.dry_mass_kg, float(h["net_buoyancy_kgf"]), rho_tag, float(h["static_pitch_deg"]), float(h["static_roll_deg"]), float(h["bg_y_m"]) * 100.0, _active_cfg.crush_depth_m
		]
		if rov != null and rov.mixer.akin_steering:
			_hydro_lbl.text += "\nA/D veya Q/E ile dön · Boşluk ↑ · Shift ↓"
		elif _active_cfg.variant_id == "akin6" and not _active_cfg.akin_quad:
			_hydro_lbl.text += "\nEski kayıt · 2 ana motor"

	_sync_usv_and_tether_len_ui(sid, gs)
	console.sync()


func _sync_usv_and_tether_len_ui(sid: String, gs: Node) -> void:
	_suppress_usv_sync = true
	var is_usv_map: bool = UnderwaterWorld.is_usv_site(sid)
	var eff_cable_m: float = float(gs.call("get_effective_tether_length_m", sid)) if (gs != null and gs.has_method("get_effective_tether_length_m")) else float(UnderwaterWorld.get_dive_site_meta(sid).get("max_tether_m", 185.0))
	var cur_preset: String = str(gs.get("tether_length_preset")) if gs != null else "auto"
	var cur_custom_m: float = float(gs.get("custom_tether_length_m")) if gs != null else 50.0
	for opt_p in [_tether_len_preset_opt, _usv_cable_preset_opt]:
		if opt_p != null:
			for i in range(opt_p.item_count):
				if str(opt_p.get_item_metadata(i)) == cur_preset:
					opt_p.select(i)
					break
	for sp_c in [_tether_len_custom_spin, _usv_cable_custom_spin]:
		if sp_c != null:
			sp_c.value = cur_custom_m if cur_preset == "custom" else eff_cable_m
	if _usv_site_btn != null:
		_usv_site_btn.visible = not is_usv_map
	if _usv_note_lbl != null:
		if is_usv_map:
			_usv_note_lbl.text = "Açık Deniz (USV) haritası aktif. Kemi / BlueBoat ve hava durumunu seçip DALIŞA BAŞLA'ya basın."
			_usv_note_lbl.add_theme_color_override("font_color", Color("85e6c0"))
		else:
			_usv_note_lbl.text = "Su üstü araçları yalnızca 'Açık Deniz — Su Üstü Operasyonu' haritasında kullanılır. Tekneyi 3B inceleyip aşağıdaki butonla o haritaya geçebilirsin."
			_usv_note_lbl.add_theme_color_override("font_color", Color("ffdd8a"))
	var sel_usv_id: String = str(gs.get("selected_usv_variant")) if gs != null else "kemi_utras"
	var sel_liv_id: String = str(gs.get("selected_usv_livery")) if gs != null else "degz_orange"
	var sel_bow: bool = bool(gs.get("selected_usv_bow_cam")) if gs != null else true
	var sel_sup: String = str(gs.get("selected_usv_support_mode")) if gs != null else "drift"
	var sel_carry: bool = bool(gs.get("usv_carry_rov")) if (gs != null and gs.get("usv_carry_rov") != null) else true
	var sel_dvl: bool = bool(gs.get("usv_has_dvl")) if (gs != null and gs.get("usv_has_dvl") != null) else true
	var sel_sonar: bool = bool(gs.get("usv_has_sonar")) if (gs != null and gs.get("usv_has_sonar") != null) else true
	var sel_wx: String = str(gs.get("weather_preset")) if (gs != null and gs.get("weather_preset") != null) else "auto"
	var sel_tm: String = str(gs.get("time_of_day_mode")) if (gs != null and gs.get("time_of_day_mode") != null) else "auto"
	var ucfg = USVConfigScript.create_by_variant(sel_usv_id)
	ucfg.carry_rov_enabled = sel_carry
	ucfg.has_dvl = sel_dvl
	ucfg.has_sonar = sel_sonar
	if _usv_variant_opt != null:
		for i in range(_usv_variant_opt.item_count):
			if str(_usv_variant_opt.get_item_metadata(i)) == sel_usv_id:
				_usv_variant_opt.select(i); break
	if _usv_livery_opt != null:
		for i in range(_usv_livery_opt.item_count):
			if str(_usv_livery_opt.get_item_metadata(i)) == sel_liv_id:
				_usv_livery_opt.select(i); break
	if _usv_bow_cam_chk != null: _usv_bow_cam_chk.set_pressed_no_signal(sel_bow)
	if _usv_carry_rov_chk != null: _usv_carry_rov_chk.set_pressed_no_signal(sel_carry)
	if _usv_dvl_chk != null: _usv_dvl_chk.set_pressed_no_signal(sel_dvl)
	if _usv_sonar_chk != null: _usv_sonar_chk.set_pressed_no_signal(sel_sonar)
	if _usv_weather_opt != null:
		for i in range(_usv_weather_opt.item_count):
			if str(_usv_weather_opt.get_item_metadata(i)) == sel_wx:
				_usv_weather_opt.select(i); break
	if _usv_time_opt != null:
		for i in range(_usv_time_opt.item_count):
			if str(_usv_time_opt.get_item_metadata(i)) == sel_tm:
				_usv_time_opt.select(i); break
	if _usv_support_opt != null:
		for i in range(_usv_support_opt.item_count):
			if str(_usv_support_opt.get_item_metadata(i)) == sel_sup:
				_usv_support_opt.select(i); break
	if _usv_spec_lbl != null:
		var prop_tr: String = "Su Jeti 280N (2.5× itki)" if ucfg.propulsion_type == "waterjet" else ("2× M200 Katamaran (96N)" if ucfg.variant_id == "blueboat" else "2× Degz Utras (%dN)" % int(ucfg.max_thrust_fwd_n))
		var load_note: String = ucfg.get_rov_compatibility_note_tr(_active_cfg.dry_mass_kg) if sel_carry else "Solo Tekne Modu: ROV yükü yok (maks hız & slalom pisti)."
		_usv_spec_lbl.text = "%s\nİtki: %s  ·  Azami Hız: %.1f kt\n%s" % [
			ucfg.payload_role_tr, prop_tr, ucfg.max_speed_mps * 1.94384, load_note
		]
	if _usv_preview_active:
		var pinfo: Dictionary = _build_usv_preview_config_from_session()
		if str(pinfo["sig"]) != _usv_preview_sig:
			_rebuild_usv_preview()
	_suppress_usv_sync = false


func _on_usv_variant_picked(idx: int) -> void:
	if _suppress_usv_sync or _usv_variant_opt == null: return
	var vid: String = str(_usv_variant_opt.get_item_metadata(idx))
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null and gs.has_method("set_usv_selection"):
		gs.call("set_usv_selection", vid, str(gs.get("selected_usv_livery")), bool(gs.get("selected_usv_bow_cam")), str(gs.get("selected_usv_support_mode")))
	if _usv_preview_active:
		_rebuild_usv_preview()
		console.focus_vehicle()
	_sync_ui_from_config()


func _on_usv_livery_picked(idx: int) -> void:
	if _suppress_usv_sync or _usv_livery_opt == null: return
	var lid: String = str(_usv_livery_opt.get_item_metadata(idx))
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null and gs.has_method("set_usv_selection"):
		gs.call("set_usv_selection", str(gs.get("selected_usv_variant")), lid, bool(gs.get("selected_usv_bow_cam")), str(gs.get("selected_usv_support_mode")))
	if _usv_preview_active:
		_rebuild_usv_preview()
	_sync_ui_from_config()


func _on_usv_support_picked(idx: int) -> void:
	if _suppress_usv_sync or _usv_support_opt == null: return
	var sup: String = str(_usv_support_opt.get_item_metadata(idx))
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null and gs.has_method("set_usv_selection"):
		gs.call("set_usv_selection", str(gs.get("selected_usv_variant")), str(gs.get("selected_usv_livery")), bool(gs.get("selected_usv_bow_cam")), sup)
	_sync_ui_from_config()


func _on_tether_len_preset_picked(idx: int) -> void:
	if _suppress_usv_sync or _tether_len_preset_opt == null: return
	var pk: String = str(_tether_len_preset_opt.get_item_metadata(idx))
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null and gs.has_method("set_tether_length_preset"):
		var cm: float = _tether_len_custom_spin.value if _tether_len_custom_spin != null else 50.0
		gs.call("set_tether_length_preset", pk, cm)
	_sync_ui_from_config()


func _on_usv_cable_preset_picked(idx: int) -> void:
	if _suppress_usv_sync or _usv_cable_preset_opt == null: return
	var pk: String = str(_usv_cable_preset_opt.get_item_metadata(idx))
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null and gs.has_method("set_tether_length_preset"):
		var cm: float = _usv_cable_custom_spin.value if _usv_cable_custom_spin != null else 50.0
		gs.call("set_tether_length_preset", pk, cm)
	_sync_ui_from_config()


func _on_tether_len_custom_changed(val: float) -> void:
	if _suppress_usv_sync: return
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null and gs.has_method("set_tether_length_preset"):
		gs.call("set_tether_length_preset", "custom", val)
	_sync_ui_from_config()


func _update_depth_budget(sid: String, gs: Node) -> void:
	if _depth_warn_lbl == null:
		return
	_depth_warn_lbl.visible = sid == "abisal_cukur"
	if not _depth_warn_lbl.visible:
		return
	var mf := EnvironmentAssetLoader.get_site_manifest(sid)
	var cable_m := float(UnderwaterWorld.get_dive_site_meta(sid)["max_tether_m"])
	var last := Vector3.ZERO
	var route := 0.0
	# Estimate cable along the survey waypoints. Actual line length depends on slack and snags.
	var points: Array = [mf["tether_anchor"]]
	points.append_array(mf["waypoints"])
	points.append(mf["interactable_spawns"]["blackbox_340m"])
	for i in range(points.size()):
		var p: Array = points[i]
		var here := Vector3(p[0],p[1],p[2])
		if i > 0:
			route += last.distance_to(here)
		last = here
	var off := TetherSim.TETHER_SUSPENDED or (gs != null and str(gs.get("tether_mode")) == "off")
	var cable := "Kablo kapalı" if off else "Kablo %.0f m · Rota ≈%.0f m · Pay ≈%.0f m" % [cable_m,route,cable_m-route]
	_depth_warn_lbl.tooltip_text = "Kablo tahmini kara kutuya giden rota içindir. Gevşeklik ve dolanma payı azaltır.\nİkinci basamakta 190 m’ye inmeden önce bazalt kemeri kuzeye doğru geçin."
	var limit := _active_cfg.crush_depth_m
	var safe := limit * 0.95 > 345.0
	_depth_warn_lbl.add_theme_color_override("font_color",Color("68dec6") if safe else CockpitTheme.RED_BRIGHT)
	_depth_warn_lbl.text = "Hazne %.0f m · Dip 345 m\n%s\n%s" % [limit,cable,"105 m turkuaz · 215 m sarı · 345 m mor" if safe else "Sızıntı riski! ATLAS-8 (400 m) seçin."]


func _sync_damage_banner() -> void:
	var gs: Node = get_node_or_null("/root/GameSession")
	if _status_lbl == null or gs == null:
		return
	_status_lbl.text = str(gs.call("get_status_summary_tr"))
	_status_lbl.tooltip_text = _status_lbl.text
	var needs_fix: bool = bool(gs.call("has_damage_or_drain"))
	_status_lbl.add_theme_color_override("font_color", CockpitTheme.RED_BRIGHT if needs_fix else CockpitTheme.GREEN_BRIGHT)
	if _repair_btn != null:
		_repair_btn.visible = needs_fix


func _rebuild_rov_and_rack() -> void:
	if not _active_cfg.manual_hydrostatic_override:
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
	if vid == "__custom_cad__":
		return
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null:
		gs.call("repair_and_recharge")
	var cable := _active_cfg.tether_type
	var wired := _active_cfg.tether_enabled
	if vid.begins_with("custom::"):
		var dpath: String = vid.trim_prefix("custom::")
		var loaded: ROVConfig = ROVConfig.load_from_file(dpath)
		if loaded == null:
			_sync_ui_from_config()
			return
		loaded.custom_design_path = dpath
		_active_cfg = loaded
		_active_cfg.tether_type = cable
		_active_cfg.tether_enabled = wired
		if gs != null and gs.has_method("remember_custom_design"):
			gs.call("remember_custom_design", dpath, true)
	else:
		_active_cfg = ROVConfig.create_by_variant(vid)
		_active_cfg.tether_type = cable
		_active_cfg.tether_enabled = wired
		if gs != null and gs.has_method("remember_builtin_variant"):
			gs.call("remember_builtin_variant", vid)
	_rebuild_rov_and_rack()
	if _active_cam_key == "vehicle" and not in_test_tank:
		console.focus_vehicle()
	_sync_damage_banner()


func _on_enclosure_picked(idx: int) -> void:
	var enc_id: String = str(_enclosure_opt.get_item_metadata(idx))
	if enc_id == "atlas_400" and _active_cfg.variant_id != "atlas8":
		return
	if not HydrostaticAssemblySolver.ENCLOSURE_PRESETS.has(enc_id):
		return
	_active_cfg.enclosure = (HydrostaticAssemblySolver.ENCLOSURE_PRESETS[enc_id] as Dictionary).duplicate(true)
	_active_cfg.crush_depth_m = float(_active_cfg.enclosure.get("crush_depth_m", 100.0))
	_active_cfg.manual_hydrostatic_override = false
	_rebuild_rov_and_rack()


func _on_batt_drain_picked(idx: int) -> void:
	var sc: float = float(_batt_drain_opt.get_item_metadata(idx))
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null:
		gs.call("set_battery_drain_scale", sc)


func _on_tether_mode_picked(idx: int) -> void:
	var tm: String = str(_tether_mode_opt.get_item_metadata(idx))
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null:
		gs.call("set_tether_mode", tm)
	_active_cfg.tether_enabled = (tm != "off")
	if _tether_type_opt != null:
		_tether_type_opt.visible = (not TetherSim.TETHER_SUSPENDED) and (tm != "off")
	if _tether_len_box != null:
		_tether_len_box.visible = (not TetherSim.TETHER_SUSPENDED) and (tm != "off")
	if gs != null:
		gs.call("set_active_config", _active_cfg)
		_update_depth_budget(str(gs.get("selected_site_id")),gs)
	console.sync()


func _on_tether_type_picked(idx: int) -> void:
	_active_cfg.tether_type = str(_tether_type_opt.get_item_metadata(idx))
	var gs := get_node_or_null("/root/GameSession")
	if gs != null:
		gs.call("set_pref","tether_type",_active_cfg.tether_type)
	_rebuild_rov_and_rack()


func _on_kit_picked(idx: int) -> void:
	var kit_id: String = str(_kit_opt.get_item_metadata(idx))
	if kit_id == "custom":
		_sync_ui_from_config()
		if console.tabs[5].visible:
			console.show_page(5)
		return
	_active_cfg.apply_equipment_kit(kit_id, true)
	# Strip accessories that have no physical slot on compact built-in hulls (e.g. MANTIS-4)
	if not _is_front_tool_supported(_active_cfg.get_front_tool_id()):
		_active_cfg.set_front_tool("none")
	for acc_k in ["has_sonar", "has_dvl", "has_altimeter", "has_lasers", "extra_battery"]:
		if not _is_accessory_supported(acc_k):
			_active_cfg.accessories[acc_k] = false
	_active_cfg.sync_legacy_accessory_flags()
	_refresh_equipment_balance()


func _on_tool_picked(idx: int) -> void:
	var new_key: String = str(_tool_opt.get_item_metadata(idx))
	if not _is_front_tool_supported(new_key):
		_sync_ui_from_config()
		return
	var cur_key: String = _active_cfg.get_front_tool_id()
	if cur_key != "none" and new_key != "none" and cur_key != new_key and _slot_conflict_dlg != null:
		_pending_tool_key = new_key
		_slot_conflict_dlg.dialog_text = "Ön görev yuvası şu an dolu (%s).\n'%s' ile değiştirmek istiyor musunuz?" % [cur_key, new_key]
		_slot_conflict_dlg.popup_centered()
		return
	_apply_front_tool(new_key)


func _apply_front_tool(tool_key: String) -> void:
	if not _is_front_tool_supported(tool_key):
		_sync_ui_from_config()
		return
	_active_cfg.set_front_tool(tool_key)
	_refresh_equipment_balance()


func _on_acc_toggle(key: String, val: bool) -> void:
	if val and not _is_accessory_supported(key):
		_sync_ui_from_config()
		return
	_active_cfg.accessories[key] = val
	if not val:
		var mounts: Dictionary = _active_cfg.accessories.get("mount_layout",{}).duplicate(true)
		if mounts.erase(key.trim_prefix("has_")):
			_active_cfg.apply_mount_layout(mounts)
	_refresh_equipment_balance()


func _refresh_equipment_balance() -> void:
	# Only balance after unsupported accessories have been filtered out.
	if _active_cfg.auto_balance_on_equip and not _active_cfg.manual_hydrostatic_override:
		_on_auto_balance()
	else:
		_rebuild_rov_and_rack()


func _on_auto_balance() -> void:
	var res: Dictionary = HydrostaticAssemblySolver.auto_balance_config(_active_cfg, 0.16, _active_cfg.water_density)
	_rebuild_rov_and_rack()
	if _status_lbl != null:
		_status_lbl.text = str(res.get("summary_tr", "Oto dengeleme tamamlandı"))
		_status_lbl.tooltip_text = _status_lbl.text


func _on_site_picked(idx: int) -> void:
	var sid: String = str(_site_opt.get_item_metadata(idx))
	var meta: Dictionary = UnderwaterWorld.get_dive_site_meta(sid)
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null:
		gs.call("set_selected_site", sid, int(meta.get("default_profile", 0)))
	_saved_site_water_density = float(EnvironmentAssetLoader.get_site_manifest(sid).get("water_density_kg_m3", UnderwaterWorld.get_environment_water_density(int(meta["default_profile"]))))
	if not in_test_tank:
		_active_cfg.water_density = _saved_site_water_density
	_rebuild_rov_and_rack()


func _on_env_picked(idx: int) -> void:
	var prof_id: int = _env_opt.get_item_id(idx) if _env_opt != null else idx
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null:
		gs.set("selected_env_profile", prof_id)
	_saved_site_water_density = UnderwaterWorld.get_environment_water_density(prof_id)
	if not in_test_tank and _active_cfg != null:
		_active_cfg.water_density = _saved_site_water_density
		if not _active_cfg.manual_hydrostatic_override:
			_active_cfg.sync_assembly_hydrostatics(_active_cfg.water_density)
		if rov != null:
			rov.config.water_density = _active_cfg.water_density
			rov.refresh_hydrostatics_live()
	_sync_ui_from_config()


func _on_open_advanced_workshop() -> void:
	if in_test_tank:
		_place_rov_on_bench()
	var gs: Node = get_node_or_null("/root/GameSession")
	var sm: Node = get_node_or_null("/root/SceneManager")
	if gs != null:
		gs.set_meta("open_workshop_on_enter", true)
		gs.call("set_active_config", _active_cfg)
		if sm != null:
			sm.call("go_to_dive", str(gs.get("selected_site_id")), int(gs.get("selected_env_profile")), _active_cfg)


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
			gs.set_meta("hangar_mission", console.mission.get_selected_id())
			sm.call("go_to_dive", str(gs.get("selected_site_id")), int(gs.get("selected_env_profile")), _active_cfg)


func _start_mavlink_if_needed() -> void:
	var mav: Node = get_node_or_null("/root/MAVLinkBridge")
	if mav != null:
		mav.set("is_in_workshop", true)
		if not bool(mav.get("enabled")):
			if not OS.get_cmdline_user_args().has("--mavlink-off"):
				mav.call("start_bridge", "127.0.0.1", 14550, 14555)
				if rov != null:
					mav.get("params").call("sync_from_rov", rov)
