class_name MainApp
extends Node3D

## Top-level coordinator for ROVLab Tactical Subsea Simulator & Vehicle Design Platform:
##   - Starts in DIVE engine state with live 3D underwater showcase + Tactical Black/Red/Green Cockpit Command Menu
##   - Seamless transitions: Cockpit Command Hub (Esc) <-> Dive Cockpit <-> CAD & Parametric Workshop (F10) <-> Virtual Tow-Tank Dyno Lab
##   - Full Fossen 6-DoF Hydrodynamics + 3D Ocean Currents/Waves/Hydrothermal Vents + Morison Tether + RPI Mixer
##   - Dual-Camera native-sharp swap (FPV <-> 3rd-Person Chase), 4 Vision Modes, Live Oscilloscope & CSV Telemetry Export

enum AppMode {
	WORKSHOP = 0,
	DIVE = 1,
}

var app_mode: int = AppMode.DIVE
var active_config: ROVConfig = null

var input_ctrl: Node
var audio_sys: Node
var workshop: WorkshopController
var world_arena: UnderwaterWorld
var rov: ROVVehicle
var tether: TetherSim
var mission_mgr: MissionManager
var dive_hud: DiveHUD
var main_menu: MainMenuOverlay
var dyno_lab: DynoLabOverlay
var controls_settings: ControlsSettingsOverlay
var env_panel: EnvironmentsPanel
var balance_tutorial: BalanceTutorialOverlay
const TutorialMgrScript := preload("res://scripts/ui/contextual_tutorial_mgr.gd")
var tutorial_mgr: TutorialMgrScript
var mavlink: Node
var sitl_bridge: Node
var _owns_input_ctrl: bool = false
var _owns_audio_sys: bool = false
var _owns_mavlink: bool = false
var _owns_sitl: bool = false
var _autoload_conns: Array[Array] = []
var tool_mgr: ROVToolManager = ROVToolManager.new()
var photo_sys: InspectionPhotoSystem = InspectionPhotoSystem.new()

var _maint_active: bool = false
var _maint_timer: float = 0.0
var _prev_snag_active: bool = false

var chase_cam: Camera3D
var _chase_yaw_offset_deg: float = 0.0
var _chase_pitch_deg: float = -16.0
var _chase_dist: float = 1.95
var _chase_curr_dist: float = 1.95
var _chase_orbiting: bool = false
var _menu_orbit_angle: float = 0.0
var _last_telemetry: Dictionary = {}
var _last_tether_res: Dictionary = {}
var _tether_len_m: float = 4.0
var _waypoints_enabled: bool = true
var _sim_time: float = 0.0
var _dive_session_started: bool = false
var test_pilot_override: bool = false


func _connect_tracked(obj: Object, sig_name: String, cb: Callable) -> void:
	if obj != null and obj.has_signal(sig_name):
		obj.connect(sig_name, cb)
		_autoload_conns.append([obj, sig_name, cb])


func _exit_tree() -> void:
	for entry in _autoload_conns:
		var obj: Object = entry[0] as Object
		var sn: String = str(entry[1])
		var cb: Callable = entry[2] as Callable
		if obj != null and is_instance_valid(obj) and obj.is_connected(sn, cb):
			obj.disconnect(sn, cb)
	_autoload_conns.clear()


func return_to_workshop() -> void:
	var sm: Node = get_node_or_null("/root/SceneManager")
	if sm != null and scene_file_path == "res://scenes/dive_scene.tscn":
		sm.call("go_to_workshop", rov)
	else:
		var gs: Node = get_node_or_null("/root/GameSession")
		if gs != null and rov != null:
			gs.call("save_from_rov", rov)
		end_dive_to_menu()


func _ready() -> void:
	var gs: Node = get_node_or_null("/root/GameSession")
	if gs != null and gs.get("active_config") != null:
		active_config = (gs.get("active_config") as ROVConfig).duplicate_config()
	else:
		active_config = ROVConfig.create_bluerov2_standard()

	var al_inp: Node = get_node_or_null("/root/InputController")
	if al_inp != null:
		input_ctrl = al_inp
	else:
		input_ctrl = preload("res://scripts/core/input_controller.gd").new()
		input_ctrl.name = "InputController"
		add_child(input_ctrl)
		_owns_input_ctrl = true

	var al_aud: Node = get_node_or_null("/root/ROVAudio")
	if al_aud != null:
		audio_sys = al_aud
	else:
		audio_sys = preload("res://scripts/audio/rov_audio.gd").new()
		audio_sys.name = "ROVAudio"
		add_child(audio_sys)
		_owns_audio_sys = true

	var al_sitl: Node = get_node_or_null("/root/SITLJSONBridge")
	if al_sitl != null:
		sitl_bridge = al_sitl
	else:
		sitl_bridge = preload("res://scripts/network/sitl_json_bridge.gd").new()
		sitl_bridge.name = "SITLJSONBridge"
		add_child(sitl_bridge)
		_owns_sitl = true

	world_arena = UnderwaterWorld.new()
	world_arena.name = "UnderwaterWorld"
	add_child(world_arena)

	rov = ROVVehicle.new()
	rov.name = "ROVVehicle"
	rov.config = active_config.duplicate_config()
	rov.telemetry_updated.connect(_on_rov_telemetry)
	add_child(rov)

	tether = TetherSim.new()
	tether.name = "TetherSim"
	add_child(tether)
	if TetherSim.TETHER_SUSPENDED:
		tether.visible = false
		tether.tether_enabled = false

	chase_cam = Camera3D.new()
	chase_cam.name = "ChaseCamera"
	chase_cam.near = 0.025
	chase_cam.far = 190.0
	add_child(chase_cam)

	mission_mgr = MissionManager.new()
	mission_mgr.name = "MissionManager"
	add_child(mission_mgr)

	dive_hud = DiveHUD.new()
	dive_hud.name = "DiveHUD"
	add_child(dive_hud)

	main_menu = MainMenuOverlay.new()
	main_menu.name = "MainMenuOverlay"
	add_child(main_menu)
	main_menu.bind_context(world_arena, input_ctrl)

	dyno_lab = DynoLabOverlay.new()
	dyno_lab.name = "DynoLabOverlay"
	add_child(dyno_lab)

	controls_settings = ControlsSettingsOverlay.new()
	controls_settings.name = "ControlsSettingsOverlay"
	add_child(controls_settings)
	controls_settings.setup(input_ctrl)

	env_panel = EnvironmentsPanel.new()
	env_panel.name = "EnvironmentsPanel"
	add_child(env_panel)
	env_panel.bind_world(world_arena)
	env_panel.environment_changed.connect(_on_environment_selected)
	env_panel.sea_state_changed.connect(_on_sea_state_changed)

	balance_tutorial = BalanceTutorialOverlay.new()
	balance_tutorial.name = "BalanceTutorialOverlay"
	add_child(balance_tutorial)

	tutorial_mgr = TutorialMgrScript.new()
	tutorial_mgr.name = "ContextualTutorialManager"
	add_child(tutorial_mgr)
	_waypoints_enabled = tutorial_mgr.world_markers_enabled
	dive_hud.set_waypoints_enabled(_waypoints_enabled)
	world_arena.set_world_markers_enabled(_waypoints_enabled)
	rov.battery_drain_scale = tutorial_mgr.battery_drain_scale
	main_menu.sync_player_prefs(tutorial_mgr.tutorials_enabled, tutorial_mgr.world_markers_enabled, tutorial_mgr.battery_drain_scale)
	main_menu.tutorials_toggled.connect(func(v: bool): tutorial_mgr.set_tutorials_enabled(v))
	main_menu.tutorials_reset_requested.connect(func(): tutorial_mgr.reset_tutorials())
	main_menu.world_markers_toggled.connect(func(v: bool):
		tutorial_mgr.set_world_markers_enabled(v)
		_waypoints_enabled = v
		dive_hud.set_waypoints_enabled(v)
		world_arena.set_world_markers_enabled(v)
	)
	main_menu.battery_drain_scale_changed.connect(func(sv: float):
		tutorial_mgr.set_battery_drain_scale(sv)
		if rov != null:
			rov.battery_drain_scale = sv
	)
	balance_tutorial.auto_balance_requested.connect(_on_auto_balance_requested)
	balance_tutorial.open_workshop_balance_requested.connect(func():
		if main_menu != null and main_menu.is_open:
			main_menu.close_menu()
		enter_workshop_mode()
		if workshop != null:
			workshop.switch_workshop_tab(WorkshopController.WorkshopTab.BALANCE)
	)

	var al_mav: Node = get_node_or_null("/root/MAVLinkBridge")
	if al_mav != null:
		mavlink = al_mav
	else:
		mavlink = preload("res://scripts/network/mavlink_bridge.gd").new()
		mavlink.name = "MAVLinkBridge"
		add_child(mavlink)
		_owns_mavlink = true
	_connect_tracked(mavlink, "gcs_arm_requested", func(arm: bool):
		if arm:
			rov.stop_motor_test()
		rov.controller.armed = arm
		audio_sys.play_chirp(960.0 if arm else 380.0, 0.14)
	)
	_connect_tracked(mavlink, "gcs_mode_requested", _on_flight_mode_selected)
	_connect_tracked(mavlink, "gcs_mount_tilt_requested", func(td: float):
		rov.fpv_tilt_deg = clampf(td, -55.0, 45.0)
		rov.adjust_fpv_tilt(0.0)
	)
	_connect_tracked(mavlink, "gcs_servo_requested", _on_mavlink_servo)
	_connect_tracked(mavlink, "gcs_motor_test_requested", func(m_idx: int, thr: float, dur_s: float):
		rov.set_motor_test(m_idx, thr, dur_s)
		audio_sys.play_chirp(520.0 + float(m_idx) * 60.0, 0.06)
	)
	_connect_tracked(mavlink, "gcs_gripper_requested", func(act: int):
		var g_msg: String = ""
		if act == 0:
			g_msg = rov.set_gripper_open(true, world_arena)
		elif act == 1:
			g_msg = rov.set_gripper_open(false, world_arena)
		else:
			_on_tool_use_pressed()
			return
		mavlink.send_statustext(g_msg, 6)
		audio_sys.play_chirp(860.0, 0.08)
	)
	_connect_tracked(mavlink, "gcs_button_action_requested", _on_mavlink_button_action)
	_connect_tracked(mavlink, "gcs_photo_requested", _on_capture_inspection_photo)
	_connect_tracked(mavlink, "gcs_reboot_requested", _reset_rov_to_spawn)
	_connect_tracked(mavlink, "gcs_param_changed", func(_pid: String, _nval: float):
		if dive_hud != null:
			dive_hud.rebuild_thruster_rows(rov)
	)
	_connect_tracked(mavlink, "gcs_activity_detected", func():
		if main_menu != null and main_menu.is_open and DisplayServer.get_name() != "headless":
			close_cockpit_menu()
	)

	_connect_tracked(input_ctrl, "command_triggered", _on_input_command)

	# Wire DiveHUD signals
	mission_mgr.mission_updated.connect(dive_hud.update_mission_banner)
	dive_hud.workshop_requested.connect(enter_workshop_mode)
	dive_hud.dyno_requested.connect(func(): dyno_lab.open_for_config(rov.config if rov != null else active_config))
	dive_hud.controls_requested.connect(func(): controls_settings.open_overlay())
	dive_hud.environments_requested.connect(_open_environments_panel)
	dive_hud.auto_balance_requested.connect(_on_auto_balance_requested)
	dive_hud.balance_tutorial_requested.connect(func(): balance_tutorial.open_tutorial(0))
	dive_hud.menu_requested.connect(open_cockpit_menu)
	dive_hud.return_to_workshop_requested.connect(return_to_workshop)
	dive_hud.reset_rov_requested.connect(_reset_rov_to_spawn)
	dive_hud.mission_selected.connect(_on_mission_selected)
	dive_hud.environment_selected.connect(_on_environment_selected)
	dive_hud.flight_mode_selected.connect(_on_flight_mode_selected)
	dive_hud.variant_selected.connect(_on_variant_selected)
	dive_hud.equipment_kit_selected.connect(_on_equipment_kit_selected)
	dive_hud.custom_design_selected.connect(_on_custom_design_selected)
	dive_hud.pilot_gain_selected.connect(func(g: float):
		rov.pilot_gain = g
		audio_sys.play_chirp(760.0 + g * 240.0, 0.08)
	)
	dive_hud.gripper_requested.connect(_on_tool_use_pressed)
	dive_hud.tool_selected.connect(_on_tool_selected)
	dive_hud.photo_requested.connect(_on_capture_inspection_photo)
	dive_hud.maintenance_requested.connect(_start_maintenance_sequence)
	dive_hud.mavlink_toggled.connect(_on_mavlink_toggled)
	dive_hud.sitl_toggled.connect(_on_sitl_toggled)
	dive_hud.camera_view_changed.connect(func(_vm: int): _apply_active_main_camera())
	dive_hud.isp_toggled.connect(func(_b: bool): audio_sys.play_chirp(980.0, 0.08))
	dive_hud.vision_mode_changed.connect(func(vm: int): audio_sys.play_chirp(720.0 + float(vm) * 180.0, 0.08))
	dive_hud.lasers_toggled.connect(_toggle_lasers)
	dive_hud.waypoints_toggled.connect(_toggle_waypoints)
	dive_hud.mute_toggled.connect(_toggle_mute)
	dive_hud.lights_toggled.connect(_toggle_lights)
	dive_hud.vectors_toggled.connect(_toggle_vectors)
	dive_hud.arm_toggled.connect(_toggle_arm)
	dive_hud.csv_export_requested.connect(_on_export_csv)

	# Wire MainMenuOverlay signals
	main_menu.resume_dive_requested.connect(close_cockpit_menu)
	main_menu.end_dive_requested.connect(end_dive_to_menu)
	main_menu.return_to_workshop_requested.connect(return_to_workshop)
	main_menu.dive_site_selected.connect(_on_dive_site_selected)
	main_menu.mission_launch_requested.connect(func(mid: int):
		close_cockpit_menu()
		_on_mission_selected(mid)
	)
	main_menu.environment_selected.connect(_on_environment_selected)
	main_menu.sea_state_changed.connect(_on_sea_state_changed)
	main_menu.variant_preview_requested.connect(func(vid: String):
		_on_variant_selected(vid)
		main_menu.refresh_vehicle_spec(active_config)
	)
	main_menu.equipment_kit_requested.connect(func(kit_id: String):
		_on_equipment_kit_selected(kit_id)
		main_menu.refresh_vehicle_spec(active_config)
	)
	main_menu.custom_design_selected.connect(func(dpath: String):
		_on_custom_design_selected(dpath)
		main_menu.refresh_vehicle_spec(active_config)
	)
	main_menu.workshop_requested.connect(func():
		main_menu.close_menu()
		enter_workshop_mode()
	)
	main_menu.dyno_requested.connect(func():
		dyno_lab.open_for_config(active_config)
	)
	main_menu.controls_requested.connect(func():
		controls_settings.open_overlay()
	)
	main_menu.environments_requested.connect(_open_environments_panel)
	main_menu.auto_balance_requested.connect(_on_auto_balance_requested)
	main_menu.auto_balance_mode_toggled.connect(_on_auto_balance_mode_toggled)
	main_menu.balance_tutorial_requested.connect(func(): balance_tutorial.open_tutorial(0))
	main_menu.quit_requested.connect(func(): get_tree().quit())

	# Wire CAD & Parametric Workshop
	workshop = WorkshopController.new()
	workshop.name = "WorkshopController"
	add_child(workshop)
	workshop.setup(self, active_config)
	workshop.dive_requested.connect(func(cfg: ROVConfig):
		_dive_session_started = true
		enter_dive_mode(cfg)
	)
	workshop.dyno_requested.connect(func(cfg: ROVConfig):
		active_config = cfg.duplicate_config()
		dyno_lab.open_for_config(active_config)
	)
	workshop.menu_requested.connect(func():
		enter_dive_mode(workshop.config)
		open_cockpit_menu()
	)
	workshop.config_changed.connect(func(cfg: ROVConfig): active_config = cfg.duplicate_config())
	workshop.balance_tutorial_requested.connect(func(): balance_tutorial.open_tutorial(0))
	workshop.design_saved.connect(func(_p: String):
		if main_menu != null: main_menu.refresh_garage()
		if dive_hud != null: dive_hud.refresh_garage_dropdown()
	)

	if gs != null and scene_file_path == "res://scenes/dive_scene.tscn":
		var init_sid: String = str(gs.get("selected_site_id"))
		if world_arena != null and init_sid != world_arena.dive_site_id:
			world_arena.load_dive_site(init_sid)
		_apply_environment_profile(int(gs.get("selected_env_profile")), false)
	enter_dive_mode(active_config)
	if gs != null and scene_file_path == "res://scenes/dive_scene.tscn":
		gs.call("apply_to_rov", rov)
	_sync_site_ui()
	_sync_dive_lock_ui()
	if mavlink != null and not bool(mavlink.get("enabled")):
		_start_default_mavlink_bridge()
	elif mavlink != null and dive_hud != null:
		dive_hud.set_mavlink_ui_state(bool(mavlink.get("enabled")), "%s:%d" % [str(mavlink.get("gcs_host")), int(mavlink.get("gcs_port"))], mavlink)
	# When launched directly into dive_scene.tscn from Workshop, start right in active cockpit!
	if scene_file_path == "res://scenes/dive_scene.tscn":
		close_cockpit_menu()
	elif DisplayServer.get_name() != "headless":
		open_cockpit_menu()


func _parse_mavlink_cli_args() -> Dictionary:
	var res := {"enabled": true, "host": "127.0.0.1", "port": 14550, "bind_port": 14555}
	for arg in OS.get_cmdline_user_args():
		if arg == "--mavlink-off":
			res["enabled"] = false
		elif arg.begins_with("--mavlink-target="):
			var raw: String = arg.trim_prefix("--mavlink-target=")
			var parts: PackedStringArray = raw.split(":")
			if parts.size() >= 1 and not parts[0].is_empty():
				res["host"] = parts[0]
			if parts.size() >= 2:
				res["port"] = clampi(int(parts[1]), 1024, 65535)
		elif arg.begins_with("--mavlink-bind="):
			res["bind_port"] = clampi(int(arg.trim_prefix("--mavlink-bind=")), 0, 65535)
	return res


func _start_default_mavlink_bridge() -> void:
	var cfg_m: Dictionary = _parse_mavlink_cli_args()
	if not bool(cfg_m["enabled"]):
		if dive_hud != null:
			dive_hud.set_mavlink_ui_state(false, "127.0.0.1:14550", mavlink)
		return
	var host_m: String = str(cfg_m["host"])
	var port_m: int = int(cfg_m["port"])
	var bind_m: int = int(cfg_m["bind_port"])
	var ok: bool = mavlink.start_bridge(host_m, port_m, bind_m)
	mavlink.params.sync_from_rov(rov)
	if ok:
		mavlink.send_statustext("ROVLab ArduSub MAVLink v2 Ready", 6)
	if dive_hud != null:
		dive_hud.set_mavlink_ui_state(ok, "%s:%d" % [host_m, port_m], mavlink)


func _position_menu_showcase_cam() -> void:
	if chase_cam == null or rov == null:
		return
	var yaw_r: float = deg_to_rad(world_arena.get_spawn_yaw_deg()) if world_arena != null else 0.0
	var init_sway: float = sin(_menu_orbit_angle) * 0.48
	var focus_pt: Vector3 = rov.global_position + Vector3(0.0, 0.02, 0.0)
	var offset: Vector3 = Basis(Vector3.UP, yaw_r) * Vector3(sin(init_sway) * 1.28, 0.24 + sin(_menu_orbit_angle * 0.6) * 0.05, -cos(init_sway) * 1.28)
	var desired_p: Vector3 = rov.global_position + offset
	var col_res: Dictionary = _resolve_camera_collision(focus_pt, desired_p, _get_camera_exclude_rids(), 0.20, 0.45)
	var safe_p: Vector3 = col_res["pos"] as Vector3
	chase_cam.global_position = safe_p
	if safe_p.distance_to(focus_pt) > 0.05:
		chase_cam.look_at(focus_pt, Vector3.UP)
	chase_cam.current = true


func _sync_dive_lock_ui() -> void:
	var locked: bool = _dive_session_started
	if main_menu != null:
		main_menu.set_dive_locked(locked)
	if dive_hud != null:
		dive_hud.set_environment_locked(locked)
	if env_panel != null:
		env_panel.set_dive_locked(locked)


func _sync_site_ui() -> void:
	if world_arena == null:
		return
	var meta: Dictionary = UnderwaterWorld.get_dive_site_meta(world_arena.dive_site_id)
	var sid: String = str(meta.get("id", world_arena.dive_site_id))
	if tether != null:
		tether.max_tether_length = float(meta.get("max_tether_m", 68.0))
	if dive_hud != null:
		dive_hud.set_dive_site(sid, str(meta.get("short_name", "Başlangıç")))
		if world_arena.current_field != null:
			dive_hud.sync_from_current_field(world_arena.current_field)
		dive_hud.set_environment_profile(world_arena.env_profile)
	if main_menu != null:
		main_menu.set_dive_site(sid)
		main_menu.set_environment_profile(world_arena.env_profile)
		if main_menu.is_open and active_config != null:
			main_menu.refresh_vehicle_spec(active_config)
	if env_panel != null:
		env_panel.refresh_ui()


func open_cockpit_menu() -> void:
	if app_mode == AppMode.WORKSHOP:
		enter_dive_mode(active_config)
	if world_arena != null and world_arena.current_field != null and dive_hud != null:
		world_arena.current_field.base_speed_mps = dive_hud.current_speed_mps
		world_arena.current_field.base_dir_deg = dive_hud.current_dir_deg
		world_arena.current_field.wave_height_m = dive_hud.wave_height_m
		world_arena.current_field.turbidity = dive_hud.water_turbidity
	if dive_hud != null:
		dive_hud.set_active(false)
	_position_menu_showcase_cam()
	if main_menu != null:
		main_menu.open_menu(active_config, _dive_session_started)
	_sync_dive_lock_ui()


func close_cockpit_menu() -> void:
	_dive_session_started = true
	if main_menu != null:
		main_menu.close_menu()
	if dive_hud != null:
		dive_hud.set_active(true)
	_sync_dive_lock_ui()
	_apply_active_main_camera()


func end_dive_to_menu() -> void:
	_dive_session_started = false
	_maint_active = false
	_maint_timer = 0.0
	if env_panel != null and env_panel.visible:
		env_panel.close_overlay()
	if rov != null and rov.grabbed_item != null:
		if is_instance_valid(rov.grabbed_item):
			var gp: Node = rov.grabbed_item.get_parent()
			if gp != null:
				gp.remove_child(rov.grabbed_item)
		rov.grabbed_item = null
		rov.carried_mass_kg = 0.0
		rov.gripper_open = (rov.config != null and rov.config.get_gripper_type() != "none")
	if rov != null:
		rov.gripper_status_text = "Kıskaç: AÇIK" if (rov.config != null and rov.config.get_gripper_type() != "none") else "Kıskaç: TAKILI DEĞİL"
	if tool_mgr != null:
		tool_mgr.status_banner = ""
		tool_mgr.status_timer = 0.0
		tool_mgr.live_prompt = ""
	if world_arena != null:
		world_arena.reset_interactive_props()
	if photo_sys != null:
		photo_sys.reset()
	_reset_rov_to_spawn()
	if mission_mgr != null and world_arena != null:
		mission_mgr.start_mission(MissionManager.MissionType.FREE_TEST, world_arena)
	open_cockpit_menu()
	_sync_site_ui()
	_sync_dive_lock_ui()


func enter_workshop_mode() -> void:
	if _dive_session_started and app_mode != AppMode.WORKSHOP:
		if tool_mgr != null:
			tool_mgr.status_banner = "🔒 Dalış sırasında Atölye kilitli ([Esc] → Dalışı Bitir)"
			tool_mgr.status_timer = 3.2
		if audio_sys != null:
			audio_sys.play_chirp(360.0, 0.08)
		return
	app_mode = AppMode.WORKSHOP
	if main_menu != null:
		main_menu.close_menu()
	if audio_sys != null:
		audio_sys.set_telemetry_state(0.0, 0.0, 99.0, 0.0)
	if rov != null:
		rov.physics_active = false
		rov.freeze = true
		rov.visible = false
	if world_arena != null:
		world_arena.visible = false
	if tether != null:
		tether.visible = false
	if dive_hud != null:
		dive_hud.set_active(false)
	if workshop != null:
		workshop.config = active_config.duplicate_config()
		workshop.set_active(true)


func enter_dive_mode(cfg: ROVConfig = null) -> void:
	if cfg != null:
		active_config = cfg.duplicate_config()
	elif workshop != null and workshop.config != null:
		active_config = workshop.config.duplicate_config()

	app_mode = AppMode.DIVE
	if workshop != null:
		workshop.set_active(false)

	world_arena.visible = true
	if world_arena != null:
		active_config.water_density = world_arena.get_water_density_kg_m3()
		if active_config.use_modular_hydrostatics and not active_config.has_manual_hydrostatic_override():
			active_config.sync_assembly_hydrostatics(active_config.water_density)
	rov.visible = true
	rov.extra_ballast_kg = 0.0
	rov.cog_trim_z_m = 0.0
	rov.world_border_bounds = world_arena.world_border_bounds if world_arena != null else AABB()
	rov.rebuild_from_config(active_config)
	_reset_rov_to_spawn()
	rov.freeze = false
	rov.physics_active = true

	tether.visible = (not TetherSim.TETHER_SUSPENDED) and active_config.tether_enabled
	dive_hud.set_active(not main_menu.is_open)
	dive_hud.reset_live_trim_sliders()
	dive_hud.rebuild_thruster_rows(rov)
	if mavlink != null and mavlink.params != null:
		mavlink.params.sync_from_rov(rov)
	_apply_active_main_camera()
	_sync_dive_lock_ui()
	mission_mgr.start_mission(MissionManager.MissionType.FREE_TEST, world_arena)


func _apply_active_main_camera() -> void:
	if dive_hud == null or rov == null:
		return
	if main_menu != null and main_menu.is_open:
		if chase_cam != null:
			chase_cam.current = true
		return
	var fpv_cam: Camera3D = rov.get_fpv_camera()
	var aux_cam: Camera3D = rov.get_aux_camera()
	if dive_hud.view_mode == DiveHUD.CameraViewMode.AUX_FIXED_CAM and aux_cam == null:
		dive_hud.set_camera_view_mode(DiveHUD.CameraViewMode.COCKPIT_FPV_MAIN)
	if dive_hud.view_mode == DiveHUD.CameraViewMode.AUX_FIXED_CAM and aux_cam != null:
		aux_cam.current = true
	elif dive_hud.view_mode == DiveHUD.CameraViewMode.COCKPIT_FPV_MAIN and fpv_cam != null:
		fpv_cam.current = true
	elif chase_cam != null:
		chase_cam.current = true


func _on_variant_selected(variant_id: String) -> void:
	if _dive_session_started:
		if tool_mgr != null:
			tool_mgr.status_banner = "🔒 Dalış sırasında araç değiştirilemez! ([Esc] → Dalışı Bitir)"
			tool_mgr.status_timer = 3.2
		if audio_sys != null:
			audio_sys.play_chirp(360.0, 0.08)
		return
	active_config = ROVConfig.create_by_variant(variant_id)
	if world_arena != null:
		active_config.water_density = world_arena.get_water_density_kg_m3()
		active_config.sync_assembly_hydrostatics(active_config.water_density)
	var def_spawn: Vector3 = world_arena.get_spawn_pos() if world_arena != null else Vector3(0.0, -2.2, 1.2)
	var def_yaw: float = world_arena.get_spawn_yaw_deg() if world_arena != null else 0.0
	var saved_pos: Vector3 = def_spawn if (main_menu != null and main_menu.is_open) else rov.global_position
	if saved_pos.y > -0.6:
		saved_pos.y = def_spawn.y
	var saved_yaw_deg: float = def_yaw if (main_menu != null and main_menu.is_open) else rad_to_deg(rov.global_transform.basis.get_euler(EULER_ORDER_YXZ).y)
	rov.extra_ballast_kg = 0.0
	rov.cog_trim_z_m = 0.0
	rov.rebuild_from_config(active_config)
	rov.reset_pose(saved_pos, saved_yaw_deg)
	if (rov.controller.mode == FlightController.Mode.POS_HOLD and not active_config.has_dvl) or (rov.controller.mode == FlightController.Mode.ALTITUDE_HOLD and not active_config.has_altimeter()):
		rov.controller.set_mode(FlightController.Mode.DEPTH_HOLD, maxf(0.5, -saved_pos.y), deg_to_rad(saved_yaw_deg), saved_pos)
	if not TetherSim.TETHER_SUSPENDED and main_menu != null and main_menu.is_open and tether != null and world_arena != null:
		tether.reset_chain(world_arena.tether_anchor_world, rov.get_tether_lug_world())
	if dive_hud != null:
		dive_hud.reset_live_trim_sliders()
		dive_hud.rebuild_thruster_rows(rov)
	if mavlink != null and mavlink.params != null:
		mavlink.params.sync_from_rov(rov)
	_apply_active_main_camera()
	audio_sys.play_chirp(680.0, 0.12)


func _on_equipment_kit_selected(kit_id: String) -> void:
	if active_config == null or rov == null:
		return
	if _dive_session_started and world_arena != null and not world_arena.is_in_dock_zone(rov.global_position):
		tool_mgr.status_banner = "🔒 Donanım kiti açık suda değiştirilemez — Ana Kalkış Noktasına dönün!"
		tool_mgr.status_timer = 3.5
		audio_sys.play_chirp(360.0, 0.08)
		return
	active_config.apply_equipment_kit(kit_id)
	if world_arena != null:
		active_config.water_density = world_arena.get_water_density_kg_m3()
		if active_config.use_modular_hydrostatics and not active_config.has_manual_hydrostatic_override():
			active_config.sync_assembly_hydrostatics(active_config.water_density)
	var saved_pos: Vector3 = rov.global_position
	var saved_yaw_deg: float = rad_to_deg(rov.global_transform.basis.get_euler(EULER_ORDER_YXZ).y)
	rov.rebuild_from_config(active_config)
	rov.reset_pose(saved_pos, saved_yaw_deg)
	if (rov.controller.mode == FlightController.Mode.POS_HOLD and not active_config.has_dvl) or (rov.controller.mode == FlightController.Mode.ALTITUDE_HOLD and not active_config.has_altimeter()):
		rov.controller.set_mode(FlightController.Mode.DEPTH_HOLD, maxf(0.5, -saved_pos.y), deg_to_rad(saved_yaw_deg), saved_pos)
	if dive_hud != null:
		dive_hud.rebuild_thruster_rows(rov)
		dive_hud.sync_kit_selection(active_config)
	if main_menu != null and main_menu.is_open:
		main_menu.refresh_vehicle_spec(active_config)
	if mavlink != null and mavlink.params != null:
		mavlink.params.sync_from_rov(rov)
	_apply_active_main_camera()
	var kit_lbl: String = "Tam Offshore Kiti" if kit_id == "full_offshore_kit" else ("Denetim Kiti" if kit_id == "inspection_kit" else "Çıplak 2x LED")
	tool_mgr.status_banner = "✔ Donanım Kiti Takıldı: %s" % kit_lbl
	tool_mgr.status_timer = 3.2
	audio_sys.play_chirp(880.0, 0.10)


func _on_custom_design_selected(design_path: String) -> void:
	if _dive_session_started:
		if tool_mgr != null:
			tool_mgr.status_banner = "🔒 Dalış sırasında araç değiştirilemez! ([Esc] → Dalışı Bitir)"
			tool_mgr.status_timer = 3.2
		if audio_sys != null:
			audio_sys.play_chirp(360.0, 0.08)
		return
	var loaded: ROVConfig = ROVConfig.load_from_file(design_path)
	if loaded == null:
		return
	active_config = loaded
	var def_spawn: Vector3 = world_arena.get_spawn_pos() if world_arena != null else Vector3(0.0, -2.2, 1.2)
	var def_yaw: float = world_arena.get_spawn_yaw_deg() if world_arena != null else 0.0
	var saved_pos: Vector3 = def_spawn if (main_menu != null and main_menu.is_open) else rov.global_position
	if saved_pos.y > -0.6:
		saved_pos.y = def_spawn.y
	var saved_yaw_deg: float = def_yaw if (main_menu != null and main_menu.is_open) else rad_to_deg(rov.global_transform.basis.get_euler(EULER_ORDER_YXZ).y)
	rov.extra_ballast_kg = 0.0
	rov.cog_trim_z_m = 0.0
	rov.rebuild_from_config(active_config)
	rov.reset_pose(saved_pos, saved_yaw_deg)
	if (rov.controller.mode == FlightController.Mode.POS_HOLD and not active_config.has_dvl) or (rov.controller.mode == FlightController.Mode.ALTITUDE_HOLD and not active_config.has_altimeter()):
		rov.controller.set_mode(FlightController.Mode.DEPTH_HOLD, maxf(0.5, -saved_pos.y), deg_to_rad(saved_yaw_deg), saved_pos)
	if not TetherSim.TETHER_SUSPENDED and main_menu != null and main_menu.is_open and tether != null and world_arena != null:
		tether.reset_chain(world_arena.tether_anchor_world, rov.get_tether_lug_world())
	if dive_hud != null:
		dive_hud.reset_live_trim_sliders()
		dive_hud.rebuild_thruster_rows(rov)
	if mavlink != null and mavlink.params != null:
		mavlink.params.sync_from_rov(rov)
		mavlink.send_statustext("Custom ROV loaded: %s" % active_config.design_name, 6)
	_apply_active_main_camera()
	audio_sys.play_chirp(820.0, 0.12)


func _reset_rov_to_spawn() -> void:
	var spawn_pos: Vector3 = world_arena.get_spawn_pos() if world_arena != null else Vector3(0.0, -2.2, 1.2)
	var spawn_yaw_deg: float = world_arena.get_spawn_yaw_deg() if world_arena != null else 0.0
	# Clear any fault injections when resetting
	for i in range(rov.config.thrusters.size()):
		if bool(rov.config.thrusters[i].get("failed", false)):
			rov.set_thruster_failed(i, false)
	rov.damage.repair_all(true)
	rov.reset_pose(spawn_pos, spawn_yaw_deg)
	rov.controller.set_mode(FlightController.Mode.DEPTH_HOLD, maxf(0.0, -spawn_pos.y), deg_to_rad(spawn_yaw_deg), spawn_pos)
	rov.battery_mah_used = 0.0
	rov.battery_percent = 100.0
	rov.battery_dead = false
	rov.bms_tier = 0
	rov.world_border_bounds = world_arena.world_border_bounds if world_arena != null else AABB()
	if not TetherSim.TETHER_SUSPENDED and tether != null and world_arena != null:
		tether.reset_chain(world_arena.tether_anchor_world, rov.get_tether_lug_world())
	if main_menu != null and main_menu.is_open:
		_position_menu_showcase_cam()
	else:
		_chase_curr_dist = _chase_dist
		var cam_off: Vector3 = Basis(Vector3.UP, deg_to_rad(spawn_yaw_deg)) * Vector3(0.0, 0.65, _chase_dist)
		var focus_r: Vector3 = spawn_pos + Vector3(0.0, 0.06, 0.0)
		var reset_res: Dictionary = _resolve_camera_collision(focus_r, spawn_pos + cam_off, _get_camera_exclude_rids(), 0.22, 0.20)
		chase_cam.global_position = reset_res["pos"] as Vector3
		if chase_cam.global_position.distance_to(spawn_pos) > 0.05:
			chase_cam.look_at(spawn_pos, Vector3.UP)
	if dive_hud != null:
		dive_hud.rebuild_thruster_rows(rov)
		dive_hud.sync_kit_selection(active_config)


func _on_mission_selected(mission_id: int) -> void:
	if mission_id != MissionManager.MissionType.FREE_TEST and world_arena != null and world_arena.dive_site_id != "baslangic":
		mission_id = MissionManager.MissionType.FREE_TEST
		if tool_mgr != null:
			tool_mgr.status_banner = "ℹ Bu görev yalnızca 'Başlangıç' bölgesinde kullanılabilir."
			tool_mgr.status_timer = 3.5
	mission_mgr.start_mission(mission_id, world_arena)
	for i in range(rov.config.thrusters.size()):
		if bool(rov.config.thrusters[i].get("failed", false)):
			rov.set_thruster_failed(i, false)
	rov.damage.repair_all(true)
	rov.hull_health_pct = 100.0
	rov.hull_warning_timer = 0.0

	var target_cur: float = 0.0
	var target_tool: int = ROVToolManager.ToolType.GRIPPER
	var m_pos: Vector3 = world_arena.get_spawn_pos() if world_arena != null else Vector3(0.0, -2.2, 1.2)
	var m_yaw_deg: float = world_arena.get_spawn_yaw_deg() if world_arena != null else 0.0

	if mission_id == MissionManager.MissionType.SLALOM_RINGS:
		m_pos = Vector3(3.0, -2.5, -3.5)
		m_yaw_deg = -20.0
	elif mission_id == MissionManager.MissionType.PIPELINE_INSPECT:
		var pipe_floor: float = UnderwaterWorld.get_seabed_height(-10.5, -13.0)
		m_pos = Vector3(-10.5, maxf(-13.2, pipe_floor + 2.2), -13.0)
		m_yaw_deg = 35.0
	elif mission_id == MissionManager.MissionType.BLACKBOX_RECOVERY:
		m_pos = Vector3(2.4, -26.5, -40.5)
		m_yaw_deg = 0.0
	elif mission_id == MissionManager.MissionType.DEEP_STATION_KEEP:
		m_pos = Vector3(4.0, -22.5, -39.0)
		m_yaw_deg = 0.0
		target_cur = 0.70
	elif mission_id == MissionManager.MissionType.EMERGENCY_TMS_RETURN:
		m_pos = Vector3(-5.5, -11.5, -14.0)
		m_yaw_deg = -155.0
		if rov.config.thrusters.size() > 0:
			rov.set_thruster_failed(0, true)
		target_cur = 0.55
	elif mission_id == MissionManager.MissionType.COMMERCIAL_INSPECTION:
		photo_sys.reset()
		target_tool = ROVToolManager.ToolType.CLEANING_BRUSH
		var rig_y: float = UnderwaterWorld.get_seabed_height(-7.5, -32.0)
		m_pos = Vector3(-5.7, rig_y + 7.5, -27.4)
		m_yaw_deg = 0.0
	elif mission_id == MissionManager.MissionType.HEAVY_SALVAGE_OPS:
		target_tool = ROVToolManager.ToolType.LIFT_BAG
		# Clear of CalibSlab_Base (z in [-10, +6]) & CalibPiers, directly facing the heavy engine at (-4.2, -11.3, -8.8)
		m_pos = Vector3(-4.2, -9.8, -11.4)
		m_yaw_deg = 180.0
	else:
		_reset_rov_to_spawn()

	if mission_id != MissionManager.MissionType.FREE_TEST:
		var safe_floor: float = UnderwaterWorld.get_seabed_height(m_pos.x, m_pos.z) + 1.15
		if m_pos.y < safe_floor:
			m_pos.y = safe_floor
		rov.reset_pose(m_pos, m_yaw_deg)
		var yaw_r: float = deg_to_rad(m_yaw_deg)
		var cam_back := Basis(Vector3.UP, yaw_r) * Vector3(0.0, 0.55, _chase_dist)
		chase_cam.global_position = m_pos + cam_back
		chase_cam.look_at(m_pos, Vector3.UP)

	dive_hud.set_current_speed_mps(target_cur)
	if world_arena != null and world_arena.current_field != null:
		world_arena.current_field.base_speed_mps = target_cur
	_on_tool_selected(target_tool, true)
	dive_hud.rebuild_thruster_rows(rov)
	if not TetherSim.TETHER_SUSPENDED and tether != null and world_arena != null:
		tether.reset_chain(world_arena.tether_anchor_world, rov.get_tether_lug_world())
	audio_sys.play_chirp(1040.0, 0.14)

	# Non-blocking Mission Equipment Readiness Check (allows diving bare if user chooses, but warns clearly)
	if rov != null and rov.config != null:
		var miss_eq: PackedStringArray = []
		if (mission_id == MissionManager.MissionType.PIPELINE_INSPECT or mission_id == MissionManager.MissionType.BLACKBOX_RECOVERY) and rov.config.get_gripper_type() == "none":
			miss_eq.append("Kıskaç")
		if mission_id == MissionManager.MissionType.COMMERCIAL_INSPECTION and not rov.config.has_lasers():
			miss_eq.append("10 cm Lazer")
		if mission_id == MissionManager.MissionType.DEEP_STATION_KEEP and not rov.config.has_dvl:
			miss_eq.append("DVL-A50")
		if world_arena != null and world_arena.env_profile == UnderwaterWorld.EnvironmentProfile.NIGHT_DIVE and rov.config.lights.is_empty():
			miss_eq.append("Lumen LED")
		if not miss_eq.is_empty():
			tool_mgr.status_banner = "⚠ Eksik Donanım (%s) — [Tab] Mühendislik veya [F10] Atölyeden tek tıkla Kit takabilirsiniz!" % ", ".join(miss_eq)
			tool_mgr.status_timer = 4.5


func _on_dive_site_selected(site_id: String) -> bool:
	if _dive_session_started or world_arena == null:
		return false
	_maint_active = false
	_maint_timer = 0.0
	if rov != null and rov.grabbed_item != null:
		if is_instance_valid(rov.grabbed_item):
			var gp: Node = rov.grabbed_item.get_parent()
			if gp != null:
				gp.remove_child(rov.grabbed_item)
			rov.grabbed_item.queue_free()
		rov.grabbed_item = null
		rov.carried_mass_kg = 0.0
		rov.gripper_open = (rov.config != null and rov.config.get_gripper_type() != "none")

	if rov != null:
		rov.gripper_status_text = "Kıskaç: AÇIK" if (rov.config != null and rov.config.get_gripper_type() != "none") else "Kıskaç: TAKILI DEĞİL"
	if tool_mgr != null:
		tool_mgr.status_banner = ""
		tool_mgr.status_timer = 0.0
		tool_mgr.live_prompt = ""
	if not world_arena.load_dive_site(site_id):
		return false

	var meta: Dictionary = UnderwaterWorld.get_dive_site_meta(site_id)
	var default_prof: int = int(meta.get("default_profile", UnderwaterWorld.EnvironmentProfile.OPEN_SEA))
	_apply_environment_profile(default_prof, false)
	_sync_site_ui()
	if photo_sys != null:
		photo_sys.reset()
	_reset_rov_to_spawn()
	if mission_mgr != null:
		mission_mgr.start_mission(MissionManager.MissionType.FREE_TEST, world_arena)
	if world_arena.current_field != null and chase_cam != null:
		world_arena.update_environment(chase_cam.global_position, Vector3.ZERO, world_arena.current_field.turbidity)
	if audio_sys != null:
		audio_sys.play_chirp(780.0, 0.11)
	return true


func _on_environment_selected(profile_id: int) -> void:
	if _dive_session_started:
		return
	_apply_environment_profile(profile_id, true)


func _apply_environment_profile(profile_id: int, play_sfx: bool = true) -> void:
	if world_arena != null:
		world_arena.set_environment_profile(profile_id)
		if profile_id == UnderwaterWorld.EnvironmentProfile.TEST_POOL and world_arena.current_field != null:
			world_arena.current_field.apply_beaufort_preset(OceanCurrentField.BeaufortPreset.POOL_B0)
			if dive_hud != null:
				dive_hud.sync_from_current_field(world_arena.current_field)
	if active_config != null and rov != null and rov.config != null:
		var rho_env: float = world_arena.get_water_density_kg_m3() if world_arena != null else UnderwaterWorld.get_environment_water_density(profile_id)
		active_config.water_density = rho_env
		rov.config.water_density = rho_env
		if rov.config.use_modular_hydrostatics and not rov.config.has_manual_hydrostatic_override():
			rov.config.sync_assembly_hydrostatics(rho_env)
			rov.refresh_hydrostatics_live()
	if dive_hud != null:
		dive_hud.set_environment_profile(profile_id)
	if main_menu != null:
		main_menu.set_environment_profile(profile_id)
		if main_menu.is_open and active_config != null:
			main_menu.refresh_vehicle_spec(active_config)
	if env_panel != null:
		env_panel.refresh_ui()
	if play_sfx and audio_sys != null:
		audio_sys.play_chirp(640.0 + float(profile_id) * 140.0, 0.09)


func _open_environments_panel() -> void:
	if env_panel == null:
		return
	if world_arena != null and world_arena.current_field != null and dive_hud != null:
		world_arena.current_field.base_speed_mps = dive_hud.current_speed_mps
		world_arena.current_field.base_dir_deg = dive_hud.current_dir_deg
		world_arena.current_field.wave_height_m = dive_hud.wave_height_m
		world_arena.current_field.turbidity = dive_hud.water_turbidity
	env_panel.open_overlay()


func _on_sea_state_changed() -> void:
	if world_arena == null or world_arena.current_field == null:
		return
	var cf: OceanCurrentField = world_arena.current_field
	world_arena.wave_amplitude_m = cf.wave_height_m
	if dive_hud != null:
		dive_hud.sync_from_current_field(cf)
	if active_config != null and rov != null and rov.config != null:
		var rho_now: float = world_arena.get_water_density_kg_m3()
		active_config.water_density = rho_now
		rov.config.water_density = rho_now
		if rov.config.use_modular_hydrostatics and not rov.config.has_manual_hydrostatic_override():
			if active_config.auto_balance_on_equip:
				HydrostaticAssemblySolver.auto_balance_config(active_config, 0.16, rho_now)
				var saved_p: Vector3 = rov.global_position
				var saved_y: float = rad_to_deg(rov.global_transform.basis.get_euler(EULER_ORDER_YXZ).y)
				rov.rebuild_from_config(active_config)
				rov.reset_pose(saved_p, saved_y)
			else:
				rov.config.sync_assembly_hydrostatics(rho_now)
				rov.refresh_hydrostatics_live()
	if main_menu != null and main_menu.is_open and active_config != null:
		main_menu.set_environment_profile(world_arena.env_profile)
		main_menu.refresh_vehicle_spec(active_config)
	if env_panel != null and env_panel.visible:
		env_panel.refresh_ui()
	audio_sys.play_chirp(780.0, 0.05)


func _on_auto_balance_mode_toggled(enabled: bool) -> void:
	if active_config != null:
		active_config.auto_balance_on_equip = enabled
	if rov != null and rov.config != null:
		rov.config.auto_balance_on_equip = enabled
	if workshop != null and workshop.config != null:
		workshop.config.auto_balance_on_equip = enabled
	if enabled:
		_on_auto_balance_requested()
	elif main_menu != null and active_config != null:
		main_menu.refresh_vehicle_spec(active_config)


func _on_auto_balance_requested() -> void:
	if app_mode == AppMode.WORKSHOP and workshop != null:
		var w_res: Dictionary = workshop.run_auto_balance_live()
		active_config = workshop.config.duplicate_config()
		if main_menu != null:
			main_menu.show_balance_feedback(str(w_res.get("summary_tr", "")))
		audio_sys.play_chirp(1040.0, 0.10)
		return
	if active_config == null or rov == null:
		return
	var rho_now: float = world_arena.get_water_density_kg_m3() if world_arena != null else active_config.water_density
	var res: Dictionary = HydrostaticAssemblySolver.auto_balance_config(active_config, 0.16, rho_now)
	var saved_pos: Vector3 = rov.global_position
	var saved_yaw_deg: float = rad_to_deg(rov.global_transform.basis.get_euler(EULER_ORDER_YXZ).y)
	rov.extra_ballast_kg = 0.0
	rov.cog_trim_z_m = 0.0
	rov.rebuild_from_config(active_config)
	rov.reset_pose(saved_pos, saved_yaw_deg)
	if dive_hud != null:
		dive_hud.reset_live_trim_sliders()
		dive_hud.rebuild_thruster_rows(rov)
	if main_menu != null:
		main_menu.refresh_vehicle_spec(active_config)
		main_menu.show_balance_feedback(str(res.get("summary_tr", "")))
	if mavlink != null and mavlink.params != null:
		mavlink.params.sync_from_rov(rov)
	_apply_active_main_camera()
	tool_mgr.status_banner = str(res.get("summary_tr", "✔ Araç otomatik dengelendi!"))
	tool_mgr.status_timer = 4.2
	audio_sys.play_chirp(1040.0, 0.10)


func _on_flight_mode_selected(mode_id: int) -> void:
	if mode_id == FlightController.Mode.POS_HOLD and rov != null and rov.config != null and not rov.config.has_dvl:
		tool_mgr.status_banner = "⚠ POS HOLD KİLİTLİ: DVL-A50 alt hız sensörü takılı değil (Atölyeden ekleyin)!"
		tool_mgr.status_timer = 3.2
		audio_sys.play_chirp(360.0, 0.10)
		return
	if mode_id == FlightController.Mode.ALTITUDE_HOLD and rov != null and rov.config != null and not rov.config.has_altimeter():
		tool_mgr.status_banner = "⚠ ALT HOLD KİLİTLİ: Ping1D Altimetre takılı değil (Atölyeden ekleyin)!"
		tool_mgr.status_timer = 3.2
		audio_sys.play_chirp(360.0, 0.10)
		return
	var euler: Vector3 = rov.global_transform.basis.get_euler(EULER_ORDER_YXZ)
	rov.controller.set_mode(mode_id, max(0.0, -rov.global_position.y), euler.y, rov.global_position, maxf(0.5, rov.altimeter_m))
	audio_sys.play_chirp(720.0 + float(mode_id) * 140.0, 0.10)


func _on_gripper_pressed() -> void:
	_on_tool_use_pressed()


func _on_tool_selected(tool_id: int, allow_anywhere: bool = false) -> void:
	if not allow_anywhere and _dive_session_started and world_arena != null and rov != null and not world_arena.is_in_dock_zone(rov.global_position):
		tool_mgr.status_banner = "🔒 Ön alet sadece Ana Kalkış / İkmal Bölgesinde veya Atölyede değiştirilebilir!"
		tool_mgr.status_timer = 3.4
		audio_sys.play_chirp(360.0, 0.08)
		return
	tool_mgr.set_tool(tool_id)
	if active_config != null and active_config.get_front_tool_id() != "heavy_arm_5dof":
		active_config.set_front_tool(ROVConfig.tool_enum_to_key(tool_mgr.active_tool))
		if rov != null and rov.config != null:
			rov.config.set_front_tool(ROVConfig.tool_enum_to_key(tool_mgr.active_tool))
	if rov != null:
		rov.set_active_front_tool(tool_mgr.active_tool)
	if dive_hud != null:
		dive_hud.sync_active_tool(tool_mgr.active_tool)
	audio_sys.play_chirp(780.0 + float(tool_mgr.active_tool) * 110.0, 0.07)


func _on_tool_use_pressed() -> void:
	var msg: String = tool_mgr.on_tool_pressed(rov, world_arena, world_arena.hazards)
	if rov != null and tool_mgr.active_tool == ROVToolManager.ToolType.ROPE_CUTTER:
		rov.trigger_cutter_snap()
	if msg.begins_with("Yakalandı") or msg.begins_with("Taşınıyor") or msg.begins_with("Teslim") or msg.begins_with("Vana") or msg.begins_with("✔") or msg.begins_with("Balon"):
		audio_sys.play_chirp(1180.0, 0.16)
		mavlink.send_statustext(msg, 6)
	else:
		audio_sys.play_chirp(520.0, 0.09)
	if dive_hud != null:
		dive_hud.rebuild_thruster_rows(rov)
		dive_hud.sync_kit_selection(active_config)


func _on_capture_inspection_photo() -> void:
	var res: Dictionary = photo_sys.capture_inspection_photo(get_viewport(), rov, world_arena, world_arena.hazards)
	audio_sys.play_shutter()
	if bool(res.get("ok", false)):
		mavlink.send_statustext("INSPECTION PHOTO CERTIFIED: %s" % str(res.get("target_label", "")), 6)


func _start_maintenance_sequence() -> void:
	if world_arena != null and world_arena.is_in_maintenance_zone(rov.global_position):
		_maint_active = true
		audio_sys.play_chirp(880.0, 0.09)
	else:
		tool_mgr.status_banner = "Bakım için TMS Kafesine (<2m) veya Araştırma Katamaranı altına yanaşın!"
		tool_mgr.status_timer = 3.5
		audio_sys.play_chirp(420.0, 0.09)


func _on_mavlink_toggled(enabled: bool, host: String, port: int) -> void:
	if enabled:
		var ok: bool = mavlink.start_bridge(host, port)
		if ok:
			mavlink.send_statustext("ROVLab v2 MAVLink Bridge Online", 6)
		audio_sys.play_chirp(1060.0 if ok else 340.0, 0.10)
	else:
		mavlink.stop_bridge()
		audio_sys.play_chirp(480.0, 0.08)
	if dive_hud != null:
		dive_hud.sync_mavlink_status(mavlink)


func _on_sitl_toggled(enabled: bool, port: int) -> void:
	if enabled:
		var ok: bool = sitl_bridge.start_bridge(port)
		audio_sys.play_chirp(1120.0 if ok else 320.0, 0.10)
	else:
		sitl_bridge.stop_bridge()
		if rov != null:
			rov.sitl_pwm_override_active = false
		audio_sys.play_chirp(460.0, 0.08)
	if dive_hud != null:
		dive_hud.sync_sitl_status(sitl_bridge)


func _on_mavlink_servo(channel: int, pwm_us: int) -> void:
	if channel == 8: # ArduSub Channel 8: Camera Gimbal Tilt (1100=-55° .. 1900=+45°)
		var td: float = clampf(((float(pwm_us) - 1500.0) / 400.0) * 50.0, -55.0, 45.0)
		rov.fpv_tilt_deg = td
		rov.adjust_fpv_tilt(0.0)
	elif channel == 9: # ArduSub Channel 9: Lumen Lights (1100=0% .. 1900=100%)
		var frac: float = clampf((float(pwm_us) - 1100.0) / 800.0, 0.0, 1.0)
		rov.light_level = frac
		rov.set_lights_enabled(frac > 0.05)
	elif channel == 10: # ArduSub Channel 10: Gripper / Active Tool
		if pwm_us >= 1650:
			var msg_c: String = rov.set_gripper_open(false, world_arena)
			mavlink.send_statustext(msg_c, 6)
		elif pwm_us <= 1350:
			var msg_o: String = rov.set_gripper_open(true, world_arena)
			mavlink.send_statustext(msg_o, 6)
		else:
			_on_tool_use_pressed()
	elif channel == 11: # Optional Lasers toggle
		rov.set_lasers_enabled(pwm_us >= 1500)


func _on_mavlink_button_action(fn_code: int) -> void:
	match fn_code:
		MAVLinkParams.BTN_FN_ARM_TOGGLE: _toggle_arm()
		MAVLinkParams.BTN_FN_ARM:
			rov.stop_motor_test()
			rov.controller.armed = true
			audio_sys.play_chirp(960.0, 0.14)
		MAVLinkParams.BTN_FN_DISARM:
			rov.controller.armed = false
			audio_sys.play_chirp(380.0, 0.14)
		MAVLinkParams.BTN_FN_MODE_MANUAL: _on_flight_mode_selected(FlightController.Mode.MANUAL)
		MAVLinkParams.BTN_FN_MODE_STABILIZE: _on_flight_mode_selected(FlightController.Mode.STABILIZE)
		MAVLinkParams.BTN_FN_MODE_DEPTH_HOLD: _on_flight_mode_selected(FlightController.Mode.DEPTH_HOLD)
		MAVLinkParams.BTN_FN_MODE_POSHOLD: _on_flight_mode_selected(FlightController.Mode.POS_HOLD)
		MAVLinkParams.BTN_FN_MODE_AUTO: _on_flight_mode_selected(FlightController.Mode.AUTO)
		MAVLinkParams.BTN_FN_MODE_SURFACE: _on_flight_mode_selected(FlightController.Mode.SURFACE)
		MAVLinkParams.BTN_FN_MODE_GUIDED: _on_flight_mode_selected(FlightController.Mode.GUIDED)
		MAVLinkParams.BTN_FN_MODE_ALTHOLD_TERRAIN: _on_flight_mode_selected(FlightController.Mode.ALTITUDE_HOLD)
		MAVLinkParams.BTN_FN_MOUNT_CENTER:
			rov.fpv_tilt_deg = 0.0
			rov.adjust_fpv_tilt(0.0)
			audio_sys.play_chirp(840.0, 0.06)
		MAVLinkParams.BTN_FN_MOUNT_TILT_UP:
			rov.adjust_fpv_tilt(mavlink.params.get_param_value("CAM_TILT_STEP", 5.0))
		MAVLinkParams.BTN_FN_MOUNT_TILT_DOWN:
			rov.adjust_fpv_tilt(-mavlink.params.get_param_value("CAM_TILT_STEP", 5.0))
		MAVLinkParams.BTN_FN_LIGHTS1_CYCLE: _toggle_lights()
		MAVLinkParams.BTN_FN_LIGHTS1_BRIGHTER:
			rov.step_light_level(mavlink.params.get_param_value("LIGHTS_STEP", 25.0) * 0.01)
			audio_sys.play_chirp(920.0, 0.06)
		MAVLinkParams.BTN_FN_LIGHTS1_DIMMER:
			rov.step_light_level(-mavlink.params.get_param_value("LIGHTS_STEP", 25.0) * 0.01)
			audio_sys.play_chirp(720.0, 0.06)
		MAVLinkParams.BTN_FN_GAIN_TOGGLE, MAVLinkParams.BTN_FN_GAIN_INC:
			rov.cycle_pilot_gain(1)
			mavlink.params.sync_from_rov(rov)
			audio_sys.play_chirp(880.0, 0.06)
		MAVLinkParams.BTN_FN_GAIN_DEC:
			rov.cycle_pilot_gain(-1)
			mavlink.params.sync_from_rov(rov)
			audio_sys.play_chirp(680.0, 0.06)
		MAVLinkParams.BTN_FN_SERVO1_MIN:
			rov.set_gripper_open(true, world_arena)
		MAVLinkParams.BTN_FN_SERVO1_MAX:
			rov.set_gripper_open(false, world_arena)
		MAVLinkParams.BTN_FN_SERVO1_TOGGLE:
			_on_tool_use_pressed()
		MAVLinkParams.BTN_FN_CUSTOM_LASERS:
			_toggle_lasers()
		MAVLinkParams.BTN_FN_CUSTOM_PHOTO:
			_on_capture_inspection_photo()
		MAVLinkParams.BTN_FN_CUSTOM_TOOL_CYCLE:
			_on_tool_selected(tool_mgr.active_tool + 1)


func _on_input_command(cmd_id: String) -> void:
	if app_mode != AppMode.DIVE or (main_menu != null and main_menu.is_open) or (dyno_lab != null and dyno_lab.visible) or (controls_settings != null and controls_settings.visible) or (env_panel != null and env_panel.visible) or (balance_tutorial != null and balance_tutorial.visible):
		return
	match cmd_id:
		"arm":
			rov.controller.armed = true
			audio_sys.play_chirp(960.0, 0.14)
		"disarm":
			rov.controller.armed = false
			audio_sys.play_chirp(380.0, 0.14)
		"reset_rov": _reset_rov_to_spawn()
		"mode_manual": _on_flight_mode_selected(FlightController.Mode.MANUAL)
		"mode_stabilize": _on_flight_mode_selected(FlightController.Mode.STABILIZE)
		"mode_depth_hold": _on_flight_mode_selected(FlightController.Mode.DEPTH_HOLD)
		"mode_pos_hold": _on_flight_mode_selected(FlightController.Mode.POS_HOLD)
		"mode_alt_hold": _on_flight_mode_selected(FlightController.Mode.ALTITUDE_HOLD)
		"toggle_roll_pitch":
			if input_ctrl.enable_roll_pitch_toggle:
				tool_mgr.status_banner = "🎮 Çubuk Modu: ROLL / PITCH (Normal sürüş için tekrar Shift+Y)" if input_ctrl.roll_pitch_mode else "🎮 Çubuk Modu: İLERİ / YANA (Normal Sürüş)"
				tool_mgr.status_timer = 3.2
				audio_sys.play_chirp(1020.0 if input_ctrl.roll_pitch_mode else 740.0, 0.08)
		"toggle_lasers": _toggle_lasers()
		"level_trim":
			rov.controller.level_attitude_trim()
			tool_mgr.status_banner = "✔ Pitch / Roll Trimi Sıfırlandı (0°)"
			tool_mgr.status_timer = 2.0
			audio_sys.play_chirp(860.0, 0.07)
		"lights_down":
			rov.step_light_level(-0.25)
			audio_sys.play_chirp(720.0, 0.06)
		"lights_up":
			rov.step_light_level(0.25)
			audio_sys.play_chirp(920.0, 0.06)
		"toggle_isp": dive_hud.cycle_vision_mode()
		"cycle_camera":
			dive_hud.set_camera_view_mode(dive_hud.view_mode + 1)
			_apply_active_main_camera()
		"gain_down":
			rov.cycle_pilot_gain(-1)
			audio_sys.play_chirp(680.0, 0.06)
		"gain_up", "gain_boost":
			rov.cycle_pilot_gain(1)
			audio_sys.play_chirp(880.0, 0.06)
		"tool_prev": _on_tool_selected(tool_mgr.active_tool - 1)
		"tool_next": _on_tool_selected(tool_mgr.active_tool + 1)
		"tool_use": _on_tool_use_pressed()
		"take_photo": _on_capture_inspection_photo()
		"gimbal_center":
			rov.fpv_tilt_deg = 0.0
			rov.adjust_fpv_tilt(0.0)
			audio_sys.play_chirp(840.0, 0.06)


func _on_export_csv() -> void:
	var p: String = DynoBench.export_telemetry_csv(rov.telemetry_history)
	if dive_hud != null:
		dive_hud.show_csv_toast("CSV kaydedildi: %s" % p if not p.is_empty() else "Kayıt hatası!")
	audio_sys.play_chirp(1220.0, 0.12)


func _toggle_lights() -> void:
	if rov.config != null and rov.config.lights.is_empty():
		tool_mgr.status_banner = "⚠ Lumen LED takılı değil — [F10] Atölye > Denge sekmesinden ekleyebilirsiniz!"
		tool_mgr.status_timer = 3.2
		audio_sys.play_chirp(360.0, 0.08)
		return
	rov.cycle_light_level()
	audio_sys.play_chirp(860.0, 0.07)


func _toggle_lasers() -> void:
	if rov.config != null and not rov.config.has_lasers():
		tool_mgr.status_banner = "⚠ 10 cm Lazer takılı değil — [Tab] Mühendislik > Donanım Kiti'nden tek tıkla takabilirsiniz!"
		tool_mgr.status_timer = 3.5
		audio_sys.play_chirp(360.0, 0.08)
		return
	rov.set_lasers_enabled(not rov.lasers_enabled)
	audio_sys.play_chirp(1120.0 if rov.lasers_enabled else 480.0, 0.07)


func _toggle_waypoints() -> void:
	_waypoints_enabled = not _waypoints_enabled
	dive_hud.set_waypoints_enabled(_waypoints_enabled)
	if world_arena != null:
		world_arena.set_world_markers_enabled(_waypoints_enabled)
	if tutorial_mgr != null:
		tutorial_mgr.set_world_markers_enabled(_waypoints_enabled)
	if main_menu != null and tutorial_mgr != null:
		main_menu.sync_player_prefs(tutorial_mgr.tutorials_enabled, _waypoints_enabled, tutorial_mgr.battery_drain_scale)
	audio_sys.play_chirp(920.0, 0.07)


func _toggle_mute() -> void:
	var m: bool = audio_sys.toggle_mute()
	dive_hud.set_mute_state(m)


func _toggle_vectors() -> void:
	var next_v: bool = not rov.show_vectors
	rov.set_vectors_visible(next_v)
	rov.set_markers_visible(next_v)


func _toggle_arm() -> void:
	rov.controller.armed = not rov.controller.armed
	audio_sys.play_chirp(960.0 if rov.controller.armed else 380.0, 0.14)


func _on_rov_telemetry(tel: Dictionary) -> void:
	_last_telemetry = tel


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey:
		var kev := ev as InputEventKey
		if kev.pressed and not kev.echo:
			if kev.keycode == KEY_ESCAPE:
				if dive_hud != null and dive_hud.is_text_input_focused():
					dive_hud.release_ui_focus()
					get_viewport().set_input_as_handled()
					return
				if balance_tutorial != null and balance_tutorial.visible:
					balance_tutorial.close_tutorial()
				elif env_panel != null and env_panel.visible:
					env_panel.close_overlay()
				elif controls_settings != null and controls_settings.visible:
					controls_settings.close_overlay()
				elif dyno_lab != null and dyno_lab.visible:
					dyno_lab.close_overlay()
				elif app_mode == AppMode.WORKSHOP:
					enter_dive_mode(workshop.config)
					open_cockpit_menu()
				elif main_menu != null and main_menu.is_open:
					close_cockpit_menu()
				else:
					open_cockpit_menu()
				get_viewport().set_input_as_handled()
				return

			if kev.keycode == KEY_F8:
				if _dive_session_started and (main_menu == null or not main_menu.is_open):
					if env_panel != null and env_panel.visible:
						env_panel.close_overlay()
					elif tool_mgr != null:
						tool_mgr.status_banner = "🔒 Dalış sırasında ortam kilitli ([Esc] → Dalışı Bitir)"
						tool_mgr.status_timer = 3.0
					get_viewport().set_input_as_handled()
					return
				if env_panel != null:
					if env_panel.visible:
						env_panel.close_overlay()
					else:
						_open_environments_panel()
				get_viewport().set_input_as_handled()
				return

			if (dyno_lab != null and dyno_lab.visible) or (controls_settings != null and controls_settings.visible) or (env_panel != null and env_panel.visible) or (balance_tutorial != null and balance_tutorial.visible):
				return

			if kev.keycode == KEY_F9:
				controls_settings.open_overlay()
				get_viewport().set_input_as_handled()
				return

			if kev.keycode == KEY_F10:
				if app_mode == AppMode.WORKSHOP:
					_dive_session_started = true
					enter_dive_mode()
				elif _dive_session_started:
					if tool_mgr != null:
						tool_mgr.status_banner = "🔒 Dalış sırasında Atölye kilitli ([Esc] → Dalışı Bitir)"
						tool_mgr.status_timer = 3.2
					if audio_sys != null:
						audio_sys.play_chirp(360.0, 0.08)
				else:
					enter_workshop_mode()
				get_viewport().set_input_as_handled()
				return

			if main_menu != null and main_menu.is_open:
				return

			if dive_hud != null and dive_hud.is_text_input_focused():
				return

			if kev.keycode == KEY_TAB:
				if app_mode == AppMode.DIVE:
					dive_hud.toggle_drawer()
				else:
					enter_dive_mode()
				get_viewport().set_input_as_handled()
				return

			if app_mode == AppMode.DIVE:
				var pk: int = int(kev.physical_keycode if kev.physical_keycode != KEY_NONE else kev.keycode)
				if pk == KEY_Y and kev.shift_pressed and input_ctrl != null and input_ctrl.enable_roll_pitch_toggle:
					input_ctrl.toggle_roll_pitch_guarded()
					tool_mgr.status_banner = "🎮 Çubuk Modu: ROLL / PITCH (Shift+Y)" if input_ctrl.roll_pitch_mode else "🎮 Çubuk Modu: İLERİ / YANA (Shift+Y)"
					tool_mgr.status_timer = 3.0
					audio_sys.play_chirp(1020.0 if input_ctrl.roll_pitch_mode else 740.0, 0.08)
					get_viewport().set_input_as_handled()
					return
				if pk == input_ctrl.get_key_for_action("tool_use") or ev.is_action_pressed("rov_gripper"):
					_on_tool_use_pressed()
					return
				elif pk == input_ctrl.get_key_for_action("tool_next"):
					_on_tool_selected(tool_mgr.active_tool + 1)
					return
				elif pk == input_ctrl.get_key_for_action("take_photo"):
					_on_capture_inspection_photo()
					return
				elif pk == input_ctrl.get_key_for_action("maintenance_repair"):
					_start_maintenance_sequence()
					return
				elif pk == input_ctrl.get_key_for_action("arm"):
					_toggle_arm()
					return
				elif pk == input_ctrl.get_key_for_action("disarm"):
					rov.controller.armed = false
					audio_sys.play_chirp(380.0, 0.14)
					return
				elif pk == input_ctrl.get_key_for_action("lights_up"):
					_toggle_lights()
					return
				elif pk == input_ctrl.get_key_for_action("toggle_lasers"):
					_toggle_lasers()
					return
				elif pk == input_ctrl.get_key_for_action("toggle_isp"):
					dive_hud.cycle_vision_mode()
					return
				elif pk == input_ctrl.get_key_for_action("cycle_camera"):
					dive_hud.set_camera_view_mode(dive_hud.view_mode + 1)
					_apply_active_main_camera()
					return
				elif pk == input_ctrl.get_key_for_action("reset_rov"):
					_reset_rov_to_spawn()
					return
				match kev.keycode:
					KEY_1: _on_flight_mode_selected(FlightController.Mode.MANUAL)
					KEY_2: _on_flight_mode_selected(FlightController.Mode.STABILIZE)
					KEY_3: _on_flight_mode_selected(FlightController.Mode.DEPTH_HOLD)
					KEY_4: _on_flight_mode_selected(FlightController.Mode.POS_HOLD)
					KEY_5: _on_flight_mode_selected(FlightController.Mode.ALTITUDE_HOLD)
					KEY_X: rov.controller.level_attitude_trim()
					KEY_BRACKETLEFT, KEY_MINUS: rov.cycle_pilot_gain(-1)
					KEY_BRACKETRIGHT, KEY_EQUAL: rov.cycle_pilot_gain(1)
					KEY_P: _toggle_waypoints()
					KEY_N: _toggle_mute()
					KEY_B: _toggle_vectors()
					KEY_O: dive_hud.toggle_oscilloscope()
					KEY_G: dive_hud.toggle_combiner_glass()
					KEY_F5:
						dive_hud.set_camera_view_mode(dive_hud.view_mode + 1)
						_apply_active_main_camera()
					KEY_F1: dive_hud.toggle_help_bar()

	if app_mode == AppMode.DIVE and not main_menu.is_open and not dyno_lab.visible and not controls_settings.visible and (env_panel == null or not env_panel.visible) and (balance_tutorial == null or not balance_tutorial.visible):
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_RIGHT:
				_chase_orbiting = mb.pressed
			elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
				_chase_dist = clampf(_chase_dist * 0.9, 0.8, 7.5)
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
				_chase_dist = clampf(_chase_dist * 1.12, 0.8, 7.5)
		elif ev is InputEventMouseMotion and _chase_orbiting:
			var mm := ev as InputEventMouseMotion
			_chase_yaw_offset_deg -= mm.relative.x * 0.35
			_chase_pitch_deg = clampf(_chase_pitch_deg - mm.relative.y * 0.35, -75.0, 55.0)


func _process(delta: float) -> void:
	if app_mode != AppMode.DIVE:
		return
	_sim_time += delta

	var menu_blocking: bool = (main_menu != null and main_menu.is_open) or (dyno_lab != null and dyno_lab.visible) or (controls_settings != null and controls_settings.visible) or (env_panel != null and env_panel.visible) or (balance_tutorial != null and balance_tutorial.visible)
	var text_focused: bool = (dive_hud != null and dive_hud.is_text_input_focused())
	if input_ctrl != null:
		input_ctrl.keyboard_suppressed = text_focused

	# 1) Pilot inputs (MAVLink GCS MANUAL_CONTROL / RC_OVERRIDE takes priority when active; zeroed while overlays open)
	var gcs_driving: bool = (mavlink != null and mavlink.enabled and mavlink.is_gcs_driving())
	if gcs_driving:
		var g_axes: Dictionary = mavlink.get_active_axes()
		rov.pilot_surge = float(g_axes["surge"])
		rov.pilot_sway = float(g_axes["sway"])
		rov.pilot_heave = float(g_axes["heave"])
		rov.pilot_yaw = float(g_axes["yaw"])
		rov.pilot_pitch = float(g_axes["pitch"])
		rov.pilot_roll = float(g_axes["roll"])
	elif menu_blocking or text_focused:
		rov.pilot_surge = 0.0; rov.pilot_sway = 0.0; rov.pilot_heave = 0.0
		rov.pilot_pitch = 0.0; rov.pilot_yaw = 0.0; rov.pilot_roll = 0.0
	elif not test_pilot_override:
		var axes: Dictionary = input_ctrl.sample_axes(delta)
		rov.pilot_surge = float(axes["surge"])
		rov.pilot_sway = float(axes["sway"])
		rov.pilot_heave = float(axes["heave"])
		rov.pilot_pitch = float(axes["pitch"])
		rov.pilot_yaw = float(axes["yaw"])
		rov.pilot_roll = float(axes["roll"])
		var tilt_cmd: float = float(axes["cam_tilt"])
		if absf(tilt_cmd) > 0.05:
			rov.adjust_fpv_tilt(tilt_cmd * 45.0 * delta)

	# 2) Spatially-varying 3D Ocean Currents (Dynamic Gusts + 3-Layer Shear) + Surface Waves + Hydrothermal Updrafts
	world_arena.wave_amplitude_m = dive_hud.wave_height_m
	var base_current: Vector3 = world_arena.current_field.get_instantaneous_base_current(_sim_time, dive_hud.current_speed_mps, dive_hud.current_dir_deg)
	var local_fluid_vel: Vector3 = world_arena.sample_fluid_velocity(rov.global_position, base_current)
	rov.water_current_world = local_fluid_vel
	rov.wave_amplitude_m = world_arena.wave_amplitude_m
	rov.wave_time_s = _sim_time
	rov.wave_surface_y = UnderwaterWorld.get_wave_height(rov.global_position.x, rov.global_position.z, _sim_time, world_arena.wave_amplitude_m)
	rov.water_temp_c = world_arena.sample_water_temp_c(rov.global_position)

	# 3) XPBD Free-Roaming Hydrodynamic Tether Simulation (true pay-out, anisotropic drag & broadphase wrapping)
	var tether_active: bool = (not TetherSim.TETHER_SUSPENDED) and active_config.tether_enabled
	var manual_reel_in: bool = tether_active and (not menu_blocking) and (not text_focused) and (
		Input.is_physical_key_pressed(KEY_F6) or (dive_hud != null and dive_hud.is_reel_held())
	)
	var exclude_rids: Array[RID] = [rov.get_rid()]
	if world_arena != null:
		exclude_rids.append_array(world_arena.get_launch_rig_rids())
	var t_res: Dictionary = tether.step_and_draw(
		minf(delta, 0.033),
		rov.get_tether_lug_world(),
		base_current,
		tether_active,
		get_world_3d(),
		exclude_rids,
		world_arena,
		active_config.tether_type,
		manual_reel_in
	)
	_last_tether_res = t_res
	rov.external_tether_force = t_res["tension_force"] as Vector3 if tether_active else Vector3.ZERO
	_tether_len_m = float(t_res["deployed_m"]) if tether_active else 0.0

	# 4) Environment, Hazards, Modular Tools, Inspection Photo, TMS Maintenance & MAVLink Bridge
	var active_cam_for_env: Camera3D = get_viewport().get_camera_3d()
	var env_cam_y: float = active_cam_for_env.global_position.y if active_cam_for_env != null else rov.global_position.y
	if dive_hud != null:
		dive_hud.camera_above_water = (env_cam_y > rov.wave_surface_y + 0.04)
	world_arena.update_environment(rov.global_position, base_current, dive_hud.water_turbidity, env_cam_y)
	photo_sys.step(delta)
	var haz_res: Dictionary = {}
	if not menu_blocking:
		if world_arena.hazards != null:
			haz_res = world_arena.hazards.step_hazards(delta, rov)
		var tool_held: bool = (not text_focused) and input_ctrl.is_tool_held()
		tool_mgr.step_tool(delta, tool_held, rov, world_arena, world_arena.hazards)
		if rov != null:
			rov.trigger_tool_animation(tool_mgr.active_tool, tool_mgr.action_progress if tool_held else 0.0, delta, tool_held)
		if dive_hud != null:
			dive_hud.set_dock_zone_available(world_arena.is_in_dock_zone(rov.global_position))
		if tutorial_mgr != null:
			if rov != null and (rov.battery_dead or (rov.damage != null and rov.damage.enclosure_imploded)):
				tutorial_mgr.dismiss_active(false)
			else:
				tutorial_mgr.evaluate_context(delta, rov, tool_mgr, world_arena, world_arena.hazards, _dive_session_started)
		mission_mgr.step(delta, rov, world_arena)

	# TMS / Research Catamaran 3-Second Maintenance & Battery Recharge Sequence
	var in_maint: bool = world_arena.is_in_maintenance_zone(rov.global_position)
	if not in_maint:
		_maint_active = false
		_maint_timer = 0.0
	elif _maint_active or input_ctrl.is_repair_held():
		_maint_active = true
		_maint_timer += delta
		if _maint_timer >= 3.0:
			_maint_active = false
			_maint_timer = 0.0
			rov.perform_full_maintenance()
			audio_sys.play_repair_complete()
			if dive_hud != null:
				dive_hud.rebuild_thruster_rows(rov)
			mavlink.send_statustext("TMS MAINTENANCE COMPLETE: 100% REPAIRED & CHARGED", 6)

	# Forward regional damage & tight tether wrap events to MAVLink STATUSTEXT
	var snag_now: bool = bool(_last_tether_res.get("wrap_active", _last_tether_res.get("snag_active", false)))
	if snag_now and not _prev_snag_active:
		mavlink.send_statustext("WARNING: TETHER WRAPPED TAUT ON OBSTACLE!", 4)
	_prev_snag_active = snag_now
	for dmg_ev in rov.damage.pop_pending_events():
		mavlink.send_statustext(dmg_ev, 3)
	for rt_ev in rov.pop_runtime_events():
		tool_mgr.status_banner = rt_ev
		tool_mgr.status_timer = 4.5
		mavlink.send_statustext(rt_ev, 4)
	for a_ev in rov.pop_audio_events():
		match a_ev:
			"electric_arc": audio_sys.play_electric_arc()
			"pressure_creak": audio_sys.play_pressure_creak()
			"implosion": audio_sys.play_implosion()
	audio_sys.set_brush_active(rov.is_brush_spinning())
	for tool_ev in tool_mgr.pop_events():
		mavlink.send_statustext(tool_ev, 6)

	if sitl_bridge != null and sitl_bridge.enabled:
		sitl_bridge.step_bridge(delta, rov)
		if dive_hud != null:
			dive_hud.sync_sitl_status(sitl_bridge)

	if mavlink != null and mavlink.enabled:
		mavlink.step_bridge(delta, rov, _last_telemetry)
		if dive_hud != null:
			dive_hud.sync_mavlink_status(mavlink)

	var bb_dist: float = 999.0
	if world_arena != null and world_arena.has_blackbox and not world_arena.recovered_items.has("Uçuş Kara Kutusu (Blackbox)"):
		bb_dist = rov.global_position.distance_to(world_arena.blackbox_pos)
	var vent_prox: float = 0.0
	for vp in world_arena.vent_positions:
		var vd: float = rov.global_position.distance_to(vp + Vector3(0.0, 2.0, 0.0))
		if vd < 10.0:
			vent_prox = maxf(vent_prox, 1.0 - vd / 10.0)
	if rov.last_impact_dv > 1.5:
		audio_sys.play_impact(rov.last_impact_dv)
	var imbal: float = clampf(float(rov.damage.get_damaged_thruster_count()) * 0.5, 0.0, 1.0)
	audio_sys.set_telemetry_state(rov.max_thruster_load, maxf(0.0, -rov.global_position.y), bb_dist, vent_prox, imbal)

	# 5) Camera Update (Clean Front-3/4 Studio Showcase in Main Menu vs Chase/FPV Dual-Cam in Dive)
	if main_menu != null and main_menu.is_open:
		_menu_orbit_angle += delta * 0.24
		var yaw_r: float = deg_to_rad(world_arena.get_spawn_yaw_deg()) if world_arena != null else 0.0
		var sway_rad: float = sin(_menu_orbit_angle) * 0.48
		var show_focus: Vector3 = rov.global_position + Vector3(0.0, 0.01, 0.0)
		var show_pos: Vector3 = rov.global_position + (Basis(Vector3.UP, yaw_r) * Vector3(sin(sway_rad) * 1.28, 0.24 + sin(_menu_orbit_angle * 0.6) * 0.05, -cos(sway_rad) * 1.28))
		var excl_m: Array[RID] = _get_camera_exclude_rids()
		var show_res: Dictionary = _resolve_camera_collision(show_focus, show_pos, excl_m, 0.20, 0.45)
		var next_show: Vector3 = chase_cam.global_position.lerp(show_res["pos"] as Vector3, clampf(delta * 5.0, 0.0, 1.0))
		var final_show: Dictionary = _resolve_camera_collision(show_focus, next_show, excl_m, 0.18, 0.40)
		chase_cam.global_position = final_show["pos"] as Vector3
		if chase_cam.global_position.distance_to(show_focus) > 0.05:
			chase_cam.look_at(show_focus, Vector3.UP)
	else:
		_update_chase_camera(delta)
		var fpv_cam: Camera3D = rov.get_fpv_camera()
		var aux_cam: Camera3D = rov.get_aux_camera()
		var main_cam: Camera3D = fpv_cam
		var pip_cam: Camera3D = aux_cam if aux_cam != null else chase_cam
		if dive_hud.view_mode == DiveHUD.CameraViewMode.AUX_FIXED_CAM and aux_cam != null:
			main_cam = aux_cam
			pip_cam = fpv_cam
		elif dive_hud.view_mode == DiveHUD.CameraViewMode.CHASE_WITH_PIP:
			main_cam = chase_cam
			pip_cam = fpv_cam
		dive_hud.sync_pip_camera(pip_cam, main_cam, get_world_3d())
		if not _last_telemetry.is_empty():
			var ops_info: Dictionary = {
				"hazard_warning": str(haz_res.get("warning", "")),
				"tool_short": tool_mgr.get_active_tool_short(),
				"tool_prompt": tool_mgr.live_prompt,
				"tool_progress": tool_mgr.action_progress,
				"tool_status": tool_mgr.status_banner,
				"photo_feedback": photo_sys.last_feedback,
				"photo_ok": photo_sys.last_feedback_ok,
				"shutter_flash": photo_sys.shutter_flash,
				"maint_avail": in_maint and (rov.damage.has_any_damage() or rov.battery_percent < 98.0 or rov.hull_health_pct < 99.0),
				"maint_progress": clampf(_maint_timer / 3.0, 0.0, 1.0) if _maint_active else 0.0,
			}
			var inp_lbl: String = "MAVLink (QGC/Cockpit)" if (mavlink != null and mavlink.enabled and mavlink.is_gcs_driving()) else input_ctrl.active_gamepad_name
			dive_hud.update_telemetry(rov, _last_telemetry, _tether_len_m, inp_lbl, world_arena, mission_mgr, _last_tether_res, ops_info)


func _get_camera_exclude_rids() -> Array[RID]:
	var excl: Array[RID] = []
	if rov != null and is_instance_valid(rov):
		excl.append(rov.get_rid())
		if rov.grabbed_item != null and is_instance_valid(rov.grabbed_item) and rov.grabbed_item is CollisionObject3D:
			excl.append((rov.grabbed_item as CollisionObject3D).get_rid())
	return excl


func _resolve_camera_collision(origin: Vector3, target: Vector3, exclude_rids: Array[RID], cam_radius: float = 0.22, min_dist: float = 0.16) -> Dictionary:
	var vec: Vector3 = target - origin
	var total_d: float = vec.length()
	if total_d < 0.01:
		return {"pos": target, "hit": false, "dist": total_d, "normal": Vector3.UP}
	var world_ref: World3D = get_world_3d()
	if world_ref == null:
		return {"pos": target, "hit": false, "dist": total_d, "normal": Vector3.UP}
	var space := world_ref.direct_space_state
	if space == null:
		return {"pos": target, "hit": false, "dist": total_d, "normal": Vector3.UP}

	var dir: Vector3 = vec / total_d
	var best_d: float = total_d
	var hit: bool = false
	var hit_normal: Vector3 = Vector3.UP

	# Pass 1: Raycast with hit_from_inside + margin beyond target so near-plane never pokes into walls
	var rq := PhysicsRayQueryParameters3D.create(origin, target + dir * cam_radius, 1, exclude_rids)
	rq.hit_from_inside = true
	var r_hit: Dictionary = space.intersect_ray(rq)
	if not r_hit.is_empty():
		var hit_d: float = origin.distance_to(r_hit["position"] as Vector3)
		best_d = minf(best_d, maxf(min_dist, hit_d - cam_radius))
		hit_normal = r_hit.get("normal", Vector3.UP) as Vector3
		hit = true

	# Pass 2: Sphere cast_motion to protect camera frustum corners from grazing walls, pipes & rocks
	if best_d > min_dist + 0.01:
		var sq := PhysicsShapeQueryParameters3D.new()
		var sp := SphereShape3D.new()
		sp.radius = cam_radius
		sq.shape = sp
		sq.transform = Transform3D(Basis.IDENTITY, origin)
		sq.motion = dir * best_d
		sq.collision_mask = 1
		sq.exclude = exclude_rids
		var cast_res: PackedFloat32Array = space.cast_motion(sq)
		if cast_res.size() >= 1 and cast_res[0] < 0.999:
			if cast_res[0] > 0.001:
				best_d = minf(best_d, maxf(min_dist, best_d * cast_res[0] - 0.04))
				hit = true
			else:
				# Starting sphere overlapped a tight wall; retry with compact 0.09 m probe sphere
				var sp_small := SphereShape3D.new()
				sp_small.radius = 0.09
				sq.shape = sp_small
				var cast_small: PackedFloat32Array = space.cast_motion(sq)
				if cast_small.size() >= 1 and cast_small[0] > 0.001 and cast_small[0] < 0.999:
					best_d = minf(best_d, maxf(min_dist, best_d * cast_small[0] - 0.06))
					hit = true

	var cand_pos: Vector3 = origin + dir * best_d

	# Pass 3: Iterative rest-info depenetration check at final candidate point to stop side-wall grazing clips
	var rest_q := PhysicsShapeQueryParameters3D.new()
	var rest_sp := SphereShape3D.new()
	var rest_r: float = cam_radius * 0.85
	rest_sp.radius = rest_r
	rest_q.shape = rest_sp
	rest_q.collision_mask = 1
	rest_q.exclude = exclude_rids
	for _di in range(3):
		rest_q.transform = Transform3D(Basis.IDENTITY, cand_pos)
		var rest: Dictionary = space.get_rest_info(rest_q)
		if rest.is_empty():
			break
		var rn: Vector3 = rest.get("normal", Vector3.UP) as Vector3
		var rpt: Vector3 = rest.get("point", cand_pos) as Vector3
		if rn.length_squared() > 0.01:
			var n_unit: Vector3 = rn.normalized()
			var pen: float = maxf(0.03, rest_r - (cand_pos - rpt).dot(n_unit))
			var nudged: Vector3 = cand_pos + n_unit * (pen + 0.015)
			var rq2 := PhysicsRayQueryParameters3D.create(origin, nudged, 1, exclude_rids)
			rq2.hit_from_inside = true
			if space.intersect_ray(rq2).is_empty():
				cand_pos = nudged
			else:
				best_d = maxf(min_dist, best_d - 0.10)
				cand_pos = origin + dir * best_d
		hit = true

	return {"pos": cand_pos, "hit": hit, "dist": origin.distance_to(cand_pos), "normal": hit_normal}


func _update_chase_camera(delta: float) -> void:
	var rov_euler: Vector3 = rov.global_transform.basis.get_euler(EULER_ORDER_YXZ)
	var yaw_rad: float = rov_euler.y + deg_to_rad(_chase_yaw_offset_deg)
	var cam_basis := Basis(Vector3.UP, yaw_rad) * Basis(Vector3.RIGHT, deg_to_rad(_chase_pitch_deg))
	var focus_pt: Vector3 = rov.global_position + Vector3(0.0, 0.06, 0.0)
	var hull_radius: float = maxf(0.24, rov.hull_aabb.size.length() * 0.5)
	var min_open_d: float = hull_radius + 0.35
	var eff_dist: float = maxf(_chase_dist, min_open_d)
	var ideal_pos: Vector3 = rov.global_position + cam_basis * Vector3(0.0, 0.14, eff_dist)

	# Keep ideal camera target above seabed & below water surface before obstacle collision check
	var min_floor_y: float = UnderwaterWorld.get_seabed_height(ideal_pos.x, ideal_pos.z) + 0.28
	if ideal_pos.y < min_floor_y:
		ideal_pos.y = min_floor_y
	if rov.global_position.y < -0.35 and ideal_pos.y > -0.14:
		ideal_pos.y = -0.14

	var exclude_rids: Array[RID] = _get_camera_exclude_rids()
	var col_res: Dictionary = _resolve_camera_collision(focus_pt, ideal_pos, exclude_rids, 0.24, 0.18)
	var target_pos: Vector3 = col_res["pos"] as Vector3
	var hit_obs: bool = bool(col_res["hit"])

	if not hit_obs:
		# In open water, keep camera comfortably outside the ROV hull sphere
		var open_vec: Vector3 = target_pos - focus_pt
		if open_vec.length() < min_open_d:
			var fb_dir: Vector3 = open_vec.normalized() if open_vec.length_squared() > 1e-4 else cam_basis.z.normalized()
			var pushed_open: Vector3 = focus_pt + fb_dir * min_open_d
			var chk_open: Dictionary = _resolve_camera_collision(focus_pt, pushed_open, exclude_rids, 0.24, 0.18)
			target_pos = chk_open["pos"] as Vector3
			hit_obs = bool(chk_open["hit"])
	elif focus_pt.distance_to(target_pos) < hull_radius + 0.16:
		# ROV is backed tightly against a wall: try a safe overhead perch if ceiling allows
		var up_cand: Vector3 = focus_pt + Vector3(0.0, hull_radius + 0.34, 0.0) + cam_basis.z * 0.22
		if rov.global_position.y < -0.35 and up_cand.y > -0.14:
			up_cand.y = -0.14
		var up_res: Dictionary = _resolve_camera_collision(focus_pt, up_cand, exclude_rids, 0.22, 0.18)
		if float(up_res["dist"]) > focus_pt.distance_to(target_pos) + 0.12:
			target_pos = up_res["pos"] as Vector3

	# SpringArm smoothing: instant pull-in on obstacle hit (zero frames inside walls), smooth pull-out in open water
	var target_d: float = focus_pt.distance_to(target_pos)
	if hit_obs or target_d < _chase_curr_dist:
		_chase_curr_dist = target_d
	else:
		_chase_curr_dist = lerpf(_chase_curr_dist, target_d, clampf(delta * 5.5, 0.0, 1.0))

	var dir_t: Vector3 = target_pos - focus_pt
	var clamped_target: Vector3 = focus_pt + (dir_t.normalized() * _chase_curr_dist if dir_t.length_squared() > 1e-5 else Vector3(0.0, 0.25, 0.35))
	var next_pos: Vector3 = clamped_target if hit_obs else chase_cam.global_position.lerp(clamped_target, clampf(delta * 12.0, 0.0, 1.0))

	# Final ironclad line-of-sight collision guarantee on the actual interpolated camera position
	var final_res: Dictionary = _resolve_camera_collision(focus_pt, next_pos, exclude_rids, 0.22, 0.16)
	next_pos = final_res["pos"] as Vector3
	var final_floor_y: float = UnderwaterWorld.get_seabed_height(next_pos.x, next_pos.z) + 0.22
	if next_pos.y < final_floor_y and not bool(final_res["hit"]):
		next_pos.y = final_floor_y

	chase_cam.global_position = next_pos
	var look_pt: Vector3 = rov.global_position + Vector3(0.0, 0.04, 0.0)
	if next_pos.distance_to(look_pt) > 0.05:
		chase_cam.look_at(look_pt, Vector3.UP)
