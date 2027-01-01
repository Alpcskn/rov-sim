class_name DiveHUD
extends CanvasLayer

## Tactical Black / Crimson Red / Phosphor Green Glass-Cockpit HUD:
##   - Full-screen CockpitWidgets vector HUD + Live Oscilloscope [O]
##   - Dual-Camera native-sharp swap (FPV Main <-> 3rd-Person Chase Main) with clickable PIP
##   - 4 Optical Vision Modes [I]: OPTİK / X-ROV ISP / NVG YEŞİL / TERMAL-KENAR
##   - Clickable Phosphor-Green Ping360 Polar Sonar (cycles 12m / 22m / 40m)
##   - Collapsible Right Engineering Drawer [Tab] with 3 Tabs:
##       1) Görev & Ortam (5 missions, live ballast, CoG trim, currents, wave height, turbidity)
##       2) Motor & Arıza (PWM, Amps, ESC Temp °C, Fault Injection, Dyno Lab)
##       3) Canlı PID Ayarı (Live Attitude/Yaw/Depth/PosHold PID tuning sliders!)

signal workshop_requested()
signal dyno_requested()
signal controls_requested()
signal environments_requested()
signal auto_balance_requested()
signal balance_tutorial_requested()
signal menu_requested()
signal return_to_workshop_requested()
signal reset_rov_requested()
signal mission_selected(mission_id: int)
signal environment_selected(profile_id: int)
signal flight_mode_selected(mode_id: int)
signal variant_selected(variant_id: String)
signal custom_design_selected(design_path: String)
signal pilot_gain_selected(gain_val: float)
signal gripper_requested()
signal photo_requested()
signal maintenance_requested()
signal mavlink_toggled(enabled: bool, host: String, port: int)
signal sitl_toggled(enabled: bool, port: int)
signal camera_view_changed(view_mode: int)
signal isp_toggled(enabled: bool)
signal vision_mode_changed(vmode: int)
signal lasers_toggled()
signal waypoints_toggled()
signal mute_toggled()
signal lights_toggled()
signal vectors_toggled()
signal arm_toggled()
signal csv_export_requested()

enum CameraViewMode {
	COCKPIT_FPV_MAIN = 0,
	CHASE_WITH_PIP = 1,
	CLEAN_CINEMATIC = 2,
	AUX_FIXED_CAM = 3,
}

var current_speed_mps: float = 0.0
var current_dir_deg: float = 90.0
var wave_height_m: float = 0.14
var water_turbidity: float = 0.16
const DiveStyle := preload("res://scripts/ui/dive_style.gd")
const SITLRef := preload("res://scripts/network/sitl_json_bridge.gd")

var env_profile: int = UnderwaterWorld.EnvironmentProfile.OPEN_SEA
var last_backscatter_glare: float = 0.0
var isp_enabled: bool = false
var vision_mode: int = 0 # 0: RAW, 1: ISP, 2: NVG GREEN, 3: THERMAL/EDGE
var view_mode: int = CameraViewMode.COCKPIT_FPV_MAIN
var drawer_open: bool = false

var _ui_root: Control
var _screen_fx_rect: ColorRect
var _screen_fx_mat: ShaderMaterial
var _cockpit: CockpitWidgets
var control_bindings: Node

var _pip_viewport: SubViewport
var _pip_cam_proxy: Camera3D
var _pip_container: PanelContainer
var _pip_rect: TextureRect
var _pip_shader_mat: ShaderMaterial
var _pip_title_lbl: Label

var _sonar_panel: PanelContainer
var _sonar_draw: Control
var _sonar_off_style := DiveStyle.panel(Color("1f1919f5"),10)
var _sonar_bins: PackedFloat32Array = PackedFloat32Array()
var _sonar_blips: Array[Vector2] = []
var _sonar_sweep_t: float = 0.0
var _sonar_range_m: float = 22.0

var _top_bar: PanelContainer
var _mission_lbl: Label
var _telemetry_pill_lbl: Label
var _hull_warn_lbl: Label
var _mav_top_lbl: Label
var _csv_status_lbl: Label

var _variant_opt: OptionButton
var _garage_paths: Dictionary = {}
var _env_opt: OptionButton
var _vehicle_info: PanelContainer
var _vehicle_name_lbl: Label
var _site_badge_lbl: Label
var _equipment_lbl: Label
var _equipment_summary_key: Array = []
var _mission_header: HBoxContainer
var _env_label: Label
var _btn_maint: Button
var _drawer_env_opt: OptionButton
var _btn_env_dock: Button = null
var _btn_env_drawer: Button = null
var _btn_ws_drawer: Button = null
var _btn_reel: Button = null
var _reel_held: bool = false
var _signal_lost_panel: PanelContainer = null
var _signal_lost_title: Label = null
var _signal_lost_desc: Label = null
var _restart_button: Button
var _tether_game_over := false
var _usv_mode_active: bool = false
var camera_above_water: bool = false
var _bms_sonar_off: bool = false
var _mav_chk: CheckBox
var _mav_addr_edit: LineEdit
var _mav_status_lbl: Label
var _sitl_chk: CheckBox
var _sitl_status_lbl: Label
var _mode_opt: OptionButton
var _mission_opt: OptionButton
var _gain_btns: Array[Button] = []

var _btn_arm: Button
var _btn_drawer: Button
var _btn_mute: Button
var _btn_menu: Button

# Bottom Floating Action Dock
var _dock_bar: PanelContainer
var _btn_view: Button
var _btn_lights: Button
var _btn_lasers: Button
var _btn_isp: Button
var _btn_gripper: Button
var _btn_photo: Button
var _btn_osc: Button
var _btn_glass: Button
var _btn_wp: Button

# Collapsible Right Drawer
var _drawer_panel: PanelContainer
var _thruster_bars_box: VBoxContainer
var _thruster_ui_rows: Array[Dictionary] = []
var _ballast_slider: HSlider
var _trim_slider: HSlider
var _current_slider: HSlider
var _current_dir_slider: HSlider
var _wave_slider: HSlider
var _turb_slider: HSlider
var _pid_sliders: Dictionary = {}
var _slider_labels: Dictionary = {}

var _active_rov: ROVVehicle = null


func _ready() -> void:
	_build_hud()


func _process(delta: float) -> void:
	_sonar_sweep_t = fmod(_sonar_sweep_t + delta * 1.45, 1.0)
	if _sonar_draw != null and _sonar_panel.visible:
		_sonar_draw.queue_redraw()


func set_dive_site(site_id: String, short_name: String) -> void:
	if _site_badge_lbl != null:
		_site_badge_lbl.text = short_name
	if _mission_opt != null:
		_mission_header.visible = site_id == "baslangic"
		_mission_opt.visible = site_id == "baslangic"
		for i in range(_mission_opt.item_count):
			var mid: int = _mission_opt.get_item_id(i)
			var allow: bool = (mid == MissionManager.MissionType.FREE_TEST) or (site_id == "baslangic")
			_mission_opt.set_item_disabled(i, not allow)
		if site_id != "baslangic" and _mission_opt.selected > 0:
			_mission_opt.select(0)


func set_environment_locked(locked: bool) -> void:
	# Keep pre-dive selections intact. Hidden controls must not reserve a row.
	for button in [_env_opt, _drawer_env_opt, _btn_env_dock, _btn_env_drawer, _variant_opt, _btn_ws_drawer]:
		if button != null:
			button.visible = not locked
			button.disabled = locked
	_env_label.visible = not locked


func set_usv_mode_active(active: bool) -> void:
	_usv_mode_active = active
	if _vehicle_info != null:
		_vehicle_info.visible = (not _usv_mode_active) and (view_mode != CameraViewMode.CLEAN_CINEMATIC)


func is_text_input_focused() -> bool:
	var vp := get_viewport()
	if vp == null:
		return false
	var fo: Control = vp.gui_get_focus_owner()
	return (fo is LineEdit) or (fo is TextEdit)


func release_ui_focus() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.gui_release_focus()


func _bind_release_focus_signals(node: Node) -> void:
	if node == null:
		return
	if node is OptionButton:
		(node as OptionButton).item_selected.connect(func(_idx: int): release_ui_focus())
	elif node is HSlider:
		(node as HSlider).drag_ended.connect(func(_changed: bool): release_ui_focus())
	elif node is CheckBox:
		(node as CheckBox).toggled.connect(func(_pressed: bool): release_ui_focus())
	elif node is LineEdit:
		(node as LineEdit).text_submitted.connect(func(_txt: String): release_ui_focus())
	for ch in node.get_children():
		_bind_release_focus_signals(ch)


func set_environment_profile(profile_id: int) -> void:
	env_profile = clampi(profile_id, UnderwaterWorld.EnvironmentProfile.OPEN_SEA, UnderwaterWorld.EnvironmentProfile.TEST_POOL)
	if _env_opt != null and _env_opt.selected != env_profile:
		_env_opt.select(env_profile)
	if _drawer_env_opt != null and _drawer_env_opt.selected != env_profile:
		_drawer_env_opt.select(env_profile)


func sync_from_current_field(cf: OceanCurrentField) -> void:
	if cf == null:
		return
	current_speed_mps = cf.base_speed_mps
	current_dir_deg = cf.base_dir_deg
	wave_height_m = cf.wave_height_m
	water_turbidity = cf.turbidity
	_set_slider_and_label(_current_slider, current_speed_mps)
	_set_slider_and_label(_current_dir_slider, fposmod(current_dir_deg, 360.0))
	_set_slider_and_label(_wave_slider, wave_height_m)
	_set_slider_and_label(_turb_slider, water_turbidity)


func _set_slider_and_label(sl: HSlider, val: float, fmt: String = "%.2f") -> void:
	if sl == null:
		return
	var clamped: float = clampf(val, sl.min_value, sl.max_value)
	sl.set_value_no_signal(clamped)
	var info: Dictionary = _slider_labels.get(sl, {}) as Dictionary
	if not info.is_empty():
		var lbl: Label = info.get("lbl") as Label
		if lbl != null:
			lbl.text = ("%s " + fmt) % [str(info.get("title", "")), clamped]


func set_mavlink_ui_state(is_on: bool, addr_txt: String, mav: Node) -> void:
	if _mav_addr_edit != null and not addr_txt.is_empty():
		_mav_addr_edit.text = addr_txt
	if _mav_chk != null:
		_mav_chk.set_pressed_no_signal(is_on)
	sync_mavlink_status(mav)


func sync_mavlink_status(mav: Node) -> void:
	if mav == null:
		return
	var st: String = mav.get_status_text()
	if _mav_status_lbl != null:
		_mav_status_lbl.text = "%s (TX:%d RX:%d)" % [st, mav.packets_tx, mav.packets_rx]
		_mav_status_lbl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT if mav.gcs_connected else CockpitTheme.TEXT_SECONDARY)
	if _mav_top_lbl != null:
		_mav_top_lbl.visible = mav.enabled
		_mav_top_lbl.text = "🔌 %s  " % ("MAVLink: BAĞLI (QGC/Cockpit)" if mav.gcs_connected else "MAVLink: UDP %d" % mav.gcs_port)
		_mav_top_lbl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT if mav.gcs_connected else CockpitTheme.RED_BRIGHT)


func sync_sitl_status(sitl: Node) -> void:
	if _sitl_chk != null and sitl != null:
		_sitl_chk.set_pressed_no_signal(sitl.enabled)
	if _sitl_status_lbl != null and sitl != null:
		if not sitl.enabled:
			_sitl_status_lbl.text = "SITL JSON Köprüsü: KAPALI (UDP 9002)"
			_sitl_status_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
		elif sitl.sitl_connected:
			_sitl_status_lbl.text = "SITL BAĞLI! (F:%d TX:%d RX:%d)" % [sitl.frame_count, sitl.tx_packet_count, sitl.rx_packet_count]
			_sitl_status_lbl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT)
		else:
			_sitl_status_lbl.text = "SITL UDP %d Dinleniyor (sim_vehicle.py --model JSON)" % sitl.listen_port
			_sitl_status_lbl.add_theme_color_override("font_color", CockpitTheme.AMBER_WARN)


static func compute_backscatter_glare(eff_light: float, turbidity: float, silt_cloud: float, profile: int) -> float:
	if eff_light <= 0.04:
		return 0.0
	if profile == UnderwaterWorld.EnvironmentProfile.TEST_POOL:
		return 0.0
	var base_turb: float = maxf(turbidity, silt_cloud * 0.85)
	if profile == UnderwaterWorld.EnvironmentProfile.TURBID_LAKE:
		base_turb = maxf(base_turb, 0.82)
	elif profile == UnderwaterWorld.EnvironmentProfile.COASTAL_REEF:
		base_turb = maxf(base_turb * 0.88, silt_cloud * 0.78)
	elif profile == UnderwaterWorld.EnvironmentProfile.NIGHT_DIVE:
		base_turb = maxf(base_turb * 0.65, silt_cloud * 0.70)
	if base_turb <= 0.24:
		return 0.0
	# Non-linear backscatter: 100% LED blasts suspended particles; 50% LED cuts glare ~72%!
	return clampf(pow(eff_light, 1.85) * (base_turb - 0.24) * 1.18, 0.0, 0.84)


func show_tether_loss(kind: String, load_n: float, strength_n: float, depth_m: float, reset_key: String) -> void:
	# This is a terminal loss. The next dive creates a fresh HUD.
	_tether_game_over = true
	_reel_held = false
	release_ui_focus()
	_ui_root.hide()
	_screen_fx_rect.hide()
	_pip_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	set_process(false)
	# Cover the external camera, cockpit, sonar and any previously open overlays.
	layer = 100
	visible = true
	_signal_lost_panel.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(Color("050e18"), Color("983c40"), 2, 0, 24))
	_signal_lost_title.text = "KABLO KOPTU"
	_signal_lost_title.add_theme_font_size_override("font_size", 44)
	_signal_lost_title.add_theme_color_override("font_color", Color("ff7669"))
	_signal_lost_desc.add_theme_font_size_override("font_size", 20)
	_signal_lost_desc.add_theme_color_override("font_color", Color("c5ddeb"))
	_signal_lost_desc.text = "Görüntü ve araç kontrolü kaybedildi. Dalış sona erdi.\n\n%s    /    %.1f m derinlik    /    Çekiş %d N    /    Sınır %d N" % [kind, depth_m, roundi(load_n), roundi(strength_n)]
	_restart_button.text = "Yeniden Başla" + ("   [%s]" % reset_key if not reset_key.is_empty() else "")
	_signal_lost_panel.show()
	_restart_button.grab_focus()


func set_active(active: bool) -> void:
	visible = active or _tether_game_over


func toggle_drawer() -> void:
	set_drawer_open(not drawer_open)


func set_drawer_open(open_state: bool) -> void:
	drawer_open = open_state
	if _drawer_panel != null:
		if open_state:
			_drawer_panel.offset_top = _vehicle_info.get_rect().end.y + 8.0
		_drawer_panel.visible = open_state
	if _sonar_panel != null:
		if open_state:
			# Shift Ping360 Sonar cleanly to the left of the open Engineering Drawer (zero overlap!)
			_sonar_panel.offset_left = -572.0
			_sonar_panel.offset_right = -384.0
		else:
			_sonar_panel.offset_left = -204.0
			_sonar_panel.offset_right = -16.0
	if _btn_drawer != null:
		_btn_drawer.text = "✖ Kapat (Tab)" if open_state else "⚙ Mühendislik (Tab)"


func toggle_oscilloscope() -> void:
	if _cockpit != null:
		_cockpit.show_oscilloscope = not _cockpit.show_oscilloscope
		if _btn_osc != null:
			_btn_osc.text = "📈 Osil: AÇIK (O)" if _cockpit.show_oscilloscope else "📈 Osil. (O)"
		_cockpit.queue_redraw()


func toggle_combiner_glass() -> void:
	if _cockpit != null:
		_cockpit.show_combiner_glass = not _cockpit.show_combiner_glass
		if _btn_glass != null:
			_btn_glass.text = "🪟 Cam: AÇIK (G)" if _cockpit.show_combiner_glass else "🪟 Cam (G)"
		_cockpit.queue_redraw()


func show_csv_toast(msg: String) -> void:
	if _csv_status_lbl != null:
		_csv_status_lbl.text = msg


func sync_pip_camera(pip_source_cam: Camera3D, main_active_cam: Camera3D, world_3d: World3D) -> void:
	if _cockpit != null:
		_cockpit.active_camera = main_active_cam
	if _pip_viewport == null or _pip_cam_proxy == null:
		return
	if world_3d != null and _pip_viewport.world_3d != world_3d:
		_pip_viewport.world_3d = world_3d
	if pip_source_cam != null and is_instance_valid(pip_source_cam):
		_pip_cam_proxy.global_transform = pip_source_cam.global_transform
		_pip_cam_proxy.fov = pip_source_cam.fov


func sync_fpv_camera(source_cam: Camera3D, world_3d: World3D) -> void:
	sync_pip_camera(source_cam, source_cam, world_3d)


func sync_variant_selection(cfg: ROVConfig) -> void:
	if _variant_opt == null or cfg == null:
		return
	refresh_garage_dropdown()
	if not cfg.cad_file_path.is_empty():
		for i in range(_variant_opt.item_count):
			if _variant_opt.get_item_id(i) >= 100 and _variant_opt.get_item_text(i).contains(cfg.design_name.left(12)):
				_variant_opt.select(i)
				return
		var cad_idx: int = _variant_opt.get_item_index(5)
		if cad_idx < 0:
			_variant_opt.add_item("CAD: %s" % cfg.design_name.left(14), 5)
			cad_idx = _variant_opt.get_item_index(5)
		else:
			_variant_opt.set_item_text(cad_idx, "CAD: %s" % cfg.design_name.left(14))
		_variant_opt.select(cad_idx)
	elif ROVConfig.EXPEDITION.has(cfg.variant_id):
		_variant_opt.select(_variant_opt.get_item_index(10 + ROVConfig.EXPEDITION.keys().find(cfg.variant_id)))
	elif cfg.variant_id == "bluerov2_heavy" or cfg.chassis_type == "heavy_work":
		_variant_opt.select(1)
	elif cfg.variant_id == "torpedo_hybrid" or cfg.chassis_type == "torpedo":
		_variant_opt.select(2)
	elif cfg.variant_id == "goliath_catamaran" or cfg.chassis_type == "catamaran":
		_variant_opt.select(3)
	elif cfg.variant_id == "micro_observer" or cfg.chassis_type == "micro_sphere":
		_variant_opt.select(4)
	else:
		_variant_opt.select(0)


func refresh_garage_dropdown() -> void:
	if _variant_opt == null:
		return
	for i in range(_variant_opt.item_count - 1, -1, -1):
		if _variant_opt.get_item_id(i) >= 100:
			_variant_opt.remove_item(i)
	_garage_paths.clear()
	var designs: Array[Dictionary] = ROVConfig.discover_garage_designs()
	for k in range(designs.size()):
		var item_id: int = 100 + k
		_garage_paths[item_id] = str(designs[k]["path"])
		_variant_opt.add_item("🛠 %s" % str(designs[k]["design_name"]).left(16), item_id)


func set_current_speed_mps(v: float) -> void:
	current_speed_mps = clampf(v, 0.0, 2.2)
	_set_slider_and_label(_current_slider, current_speed_mps)


func reset_live_trim_sliders() -> void:
	_set_slider_and_label(_ballast_slider, 0.0)
	_set_slider_and_label(_trim_slider, 0.0)


func rebuild_thruster_rows(rov: ROVVehicle) -> void:
	_active_rov = rov
	for child in _thruster_bars_box.get_children():
		child.queue_free()
	_thruster_ui_rows.clear()

	if rov == null or rov.config == null:
		return

	sync_variant_selection(rov.config)
	_sync_pid_sliders_from_config(rov.config)

	for i in range(rov.config.thrusters.size()):
		var t: Dictionary = rov.config.thrusters[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 5)

		var name_lbl := Label.new()
		name_lbl.text = "M%d %s" % [int(t.get("motor_num", i + 1)), str(t.get("model", ""))]
		name_lbl.tooltip_text = "%s · %.2f kgf" % [str(t.get("name", "")), float(t.get("max_thrust_fwd_kgf", 0.0))]
		name_lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		name_lbl.custom_minimum_size = Vector2(82, 0)
		name_lbl.add_theme_font_size_override("font_size", 10)
		row.add_child(name_lbl)

		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 100.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(54, 15)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(bar)

		var val_lbl := Label.new()
		val_lbl.text = "1500µs 0A 20°"
		val_lbl.custom_minimum_size = Vector2(104, 0)
		val_lbl.add_theme_font_size_override("font_size", 10)
		row.add_child(val_lbl)

		var fail_btn := Button.new()
		fail_btn.toggle_mode = true
		fail_btn.text = "Arıza"
		fail_btn.button_pressed = bool(t.get("failed", false))
		fail_btn.add_theme_font_size_override("font_size", 10)
		DiveStyle.action(fail_btn, "red" if fail_btn.button_pressed else "dark")
		var idx_cap: int = i
		fail_btn.toggled.connect(func(pressed: bool):
			rov.set_thruster_failed(idx_cap, pressed)
			DiveStyle.action(fail_btn, "red" if pressed else "dark")
		)
		row.add_child(fail_btn)

		_thruster_bars_box.add_child(row)
		_thruster_ui_rows.append({"bar": bar, "label": val_lbl, "fail_btn": fail_btn})
	CockpitTheme.disable_focus_tree(_thruster_bars_box)


func _sync_pid_sliders_from_config(cfg: ROVConfig) -> void:
	for k in _pid_sliders.keys():
		if cfg.pid_gains.has(k):
			var sl: HSlider = _pid_sliders[k] as HSlider
			if sl != null:
				_set_slider_and_label(sl, float(cfg.pid_gains[k]))


func is_reel_held() -> bool:
	return _reel_held


func _key_label(action: String) -> String:
	var code: int = control_bindings.get_key_for_action(action)
	return OS.get_keycode_string(code) if code > 0 else "–"


func _sync_arm(rov: ROVVehicle, world: UnderwaterWorld) -> void:
	_cockpit.arm_controls = ""
	_cockpit.arm_hint = ""
	if not rov.has_articulated_arm() or control_bindings == null:
		return
	var mode := _key_label("arm_control")
	var grip := _key_label("tool_use")
	var arm := rov.manipulator
	_cockpit.arm_hint = "%s   5 eksenli kol     ·     %s   Kıskaç" % [mode, grip]
	if not arm.active:
		return
	var a := arm.angles
	_cockpit.arm_controls = "%s  Sürüş     %s/%s  Taban     %s/%s  Omuz     %s/%s  Dirsek     %s/%s  Bilek     %s  Kıskaç     %s  Merkez" % [
		mode, _key_label("move_sway_neg"), _key_label("move_sway_pos"), _key_label("move_heave_pos"),
		_key_label("move_heave_neg"), _key_label("move_surge_pos"), _key_label("move_surge_neg"),
		_key_label("move_yaw_neg"), _key_label("move_yaw_pos"), grip, _key_label("arm_center")]
	var tip := rov._jaw_tip()
	var loaded := is_instance_valid(rov.grabbed_item)
	_cockpit.arm_tip = tip
	_cockpit.arm_target = Vector3.INF
	_cockpit.arm_blocked = arm.blocked
	_cockpit.arm_ready = loaded or rov.find_grip_target(world) != null
	var status := "Açık" if rov.gripper_open else "Kapalı"
	if loaded:
		status = "%s  Bırak   %.2f kg" % [grip, rov.carried_mass_kg]
	elif world != null:
		var nearest := 1.5
		for sample in world.interactables:
			if is_instance_valid(sample) and sample.has_method("grip_point") and not sample.get_meta("done",false):
				var point: Vector3 = sample.grip_point()
				if point.distance_to(tip) < nearest:
					nearest = point.distance_to(tip)
					_cockpit.arm_target = point
		if _cockpit.arm_ready:
			status = grip + ("  Kavra" if rov.gripper_open else "  Aç")
		elif _cockpit.arm_target.is_finite():
			status = "Sap  %.1f cm" % (nearest * 100)
	if arm.blocked:
		status = "Engel"
	elif arm.centering:
		status = "Merkezleniyor"
	_cockpit.arm_status = "Taban  %d°     Omuz  %d°     Dirsek  %d°     Bilek  %d°      /      %s" % [roundi(a.x),roundi(a.y),roundi(a.z),roundi(a.w),status]


func update_telemetry(
	rov: ROVVehicle,
	tel: Dictionary,
	tether_len_m: float,
	input_name: String,
	world: UnderwaterWorld = null,
	mission_mgr: MissionManager = null,
	tether_info: Dictionary = {},
	ops_info: Dictionary = {}
) -> void:
	_active_rov = rov
	if _tether_game_over:
		return
	var depth_m: float = float(tel.get("depth_m", 0.0))
	var pressure_bar: float = 1.0 + depth_m * 0.1008
	var temp_c: float = world.sample_water_temp_c(rov.global_position) if world != null else lerpf(18.5, 8.2, clampf(depth_m / 32.0, 0.0, 1.0))

	var show_tether: bool = bool(tether_info.get("enabled", not TetherSim.TETHER_SUSPENDED))
	if show_tether:
		var reel_tag: String = " [SAR]" if bool(tether_info.get("reeling_in", false)) else ""
		_telemetry_pill_lbl.text = "BAT %.1fV  %.1fA  %%%.0f  |  %.2f bar  %.1f°C  |  ESC %.0f°C  |  Kablo %.1fm%s  |  %s" % [
			float(tel.get("voltage_v", 14.8)),
			float(tel.get("current_a", 0.0)),
			float(tel.get("battery_pct", 100.0)),
			pressure_bar,
			temp_c,
			float(tel.get("max_esc_temp_c", 20.0)),
			tether_len_m,
			reel_tag,
			input_name,
		]
	else:
		_telemetry_pill_lbl.text = "BAT %.1fV  %.1fA  %%%.0f  |  %.2f bar  %.1f°C  |  ESC %.0f°C  |  %s" % [
			float(tel.get("voltage_v", 14.8)),
			float(tel.get("current_a", 0.0)),
			float(tel.get("battery_pct", 100.0)),
			pressure_bar,
			temp_c,
			float(tel.get("max_esc_temp_c", 20.0)),
			input_name,
		]

	var is_armed: bool = bool(tel.get("armed", true))
	_btn_arm.text = "● ARMED (M)" if is_armed else "✖ DISARM (M)"
	DiveStyle.action(_btn_arm, "green" if is_armed else "red")

	var cfg := rov.config
	var ft_id := cfg.get_front_tool_id()
	# A configured light without a physical mounting slot has a null light node.
	var light_count := rov._spotlights.size() - rov._spotlights.count(null)
	_sync_vehicle_info(cfg, light_count, ft_id)
	_mode_opt.select(_mode_opt.get_item_index(int(tel.get("mode", FlightController.Mode.DEPTH_HOLD))))
	var eff_light: float = clampf(float(tel.get("effective_light_level", rov.get_effective_light_level())), 0.0, 1.0)
	var lights_on: bool = eff_light > 0.05
	_btn_lights.visible = light_count > 0
	_btn_lasers.visible = cfg.has_lasers()
	_btn_gripper.visible = ft_id != "none"
	_btn_lights.text = "☀ LED %%%.0f (L)" % (eff_light * 100.0)
	_btn_lasers.text = "⊕ Lazer (K)" if rov.lasers_enabled else "⊕ Lazer kapalı (K)"
	_btn_gripper.tooltip_text = ROVConfig.get_front_tool_display_name(ft_id)
	var tool_name := ""
	if ft_id != "none":
		tool_name = ROVToolManager.TOOL_SHORT[ROVConfig.tool_key_to_enum(ft_id)]
		var caption := tool_name
		if ft_id == "newton" or ft_id == "heavy_arm_5dof":
			if ft_id == "heavy_arm_5dof":
				tool_name = "5 eksenli kol"
			caption = "Bırak" if rov.grabbed_item != null else ("Kavra" if rov.gripper_open else "Çeneyi aç")
		_btn_gripper.text = "%s (F)" % caption
	var arm_active := rov.manipulator.active
	_btn_view.visible = not arm_active
	_btn_glass.visible = not arm_active and view_mode == CameraViewMode.COCKPIT_FPV_MAIN
	_btn_osc.visible = not arm_active and view_mode != CameraViewMode.CLEAN_CINEMATIC
	_cockpit.show_hud = arm_active or view_mode != CameraViewMode.CLEAN_CINEMATIC
	_sonar_panel.visible = cfg.has_sonar and view_mode != CameraViewMode.CLEAN_CINEMATIC
	if arm_active:
		_pip_title_lbl.text = "ANA KAMERA"
	elif view_mode == CameraViewMode.COCKPIT_FPV_MAIN:
		_pip_title_lbl.text = "SABİT KAMERA (V)" if cfg.has_aux_camera() else "DIŞ KAMERA (V)"
	elif view_mode == CameraViewMode.CHASE_WITH_PIP:
		_pip_title_lbl.text = "ROV FPV (V)"
	elif view_mode == CameraViewMode.AUX_FIXED_CAM:
		_pip_title_lbl.text = "ANA KAMERA (V)"

	var dyn_warn: String = ""
	var cutout_i: int = int(tel.get("esc_cutout_idx", -1))
	var burned_cnt: int = int(tel.get("esc_burned_count", 0))
	var bms_t: int = int(tel.get("bms_tier", 0))
	var bat_dead: bool = bool(tel.get("battery_dead", false))
	var imploded: bool = bool(tel.get("enclosure_imploded", false))
	var press_warn: bool = bool(tel.get("pressure_warning", false))
	var pressure_banner := false
	var min_vent: float = float(tel.get("min_vent_factor", 1.0))
	_bms_sonar_off = (bms_t >= 2 or bat_dead or imploded)

	if _signal_lost_panel != null:
		if imploded and bat_dead:
			_signal_lost_panel.visible = true
			_signal_lost_title.text = "SIGNAL LOST — HAZNE PATLADI & BATARYA BİTTİ"
			_signal_lost_desc.text = "Aşırı hidrostatik basınç nedeniyle iç tüp çöktü ve batarya tamamen tükendi (0.0 V). Araç devre dışı kaldı."
		elif imploded:
			_signal_lost_panel.visible = true
			_signal_lost_title.text = "SIGNAL LOST — BASINÇLI HAZNE PATLADI"
			_signal_lost_desc.text = "Aşırı hidrostatik basınç nedeniyle iç tüp çöktü (Implosion). Araç devre dışı kaldı."
		elif bat_dead:
			_signal_lost_panel.visible = true
			_signal_lost_title.text = "NO SIGNAL — BATARYA TÜKENDİ (0.0 V)"
			_signal_lost_desc.text = "Batarya tamamen boşaldı. Motorlar, sensörler ve FPV bağlantısı kapandı."
		else:
			_signal_lost_panel.visible = false

	if imploded:
		dyn_warn = "💥 SIGNAL LOST — HAZNE PATLADI"
	elif bat_dead:
		dyn_warn = "⚡ NO SIGNAL — BATARYA TÜKENDİ (0.0V)"
	elif bool(tel.get("leak_detected", false)):
		dyn_warn = "💧 LEAK SENSOR: SIZINTI ALARMI (+%.2f kg)" % float(tel.get("leak_water_kg", 0.0))
	elif burned_cnt > 0:
		dyn_warn = "🔥 %d× ESC YANDI (KALICI ARIZA — [H] BAKIM)" % burned_cnt
	elif cutout_i >= 0:
		dyn_warn = "🔥 ESC #%d AŞIRI ISINMA (%.0f°C)" % [cutout_i + 1, float(tel.get("max_esc_temp_c", 102.0))]
	elif press_warn:
		pressure_banner = true
		dyn_warn = "⚠ BASINÇ UYARISI — GÖVDE GICIRDIYOR!"
	elif bms_t == 3:
		dyn_warn = "⚡ BMS %d%%: ALETLER KİLİTLİ | LIMP-HOME %%40" % int(roundf(float(tel.get("battery_pct", 5.0))))
	elif bms_t == 2:
		dyn_warn = "⚡ BMS %d%%: LED / LAZER / SONAR KAPALI" % int(roundf(float(tel.get("battery_pct", 10.0))))
	elif bms_t == 1:
		dyn_warn = "⚡ BMS DÜŞÜK PİL (%%%d) — İTKİ DÜŞÜYOR" % int(roundf(float(tel.get("battery_pct", 20.0))))
	elif bool(tel.get("vert_saturated_sinking", false)):
		dyn_warn = "⚠ AŞIRI AĞIRLIK: DİKEY İTKİ DOYUMDA"
	elif min_vent < 0.45 and depth_m < 0.45 and rov.last_submergence > 0.05:
		dyn_warn = "⚠ YÜZEY VENTİLASYONU (%%%d) — AĞIRLIK EKLEYİN" % int(roundf(min_vent * 100.0))
	elif bool(tel.get("pitch_uncontrolled", false)):
		dyn_warn = "⚠ %d motor · Pitch kontrolü yok (%.1f°) — Arka balast ile dengeleyin" % [cfg.thrusters.size(), float(tel.get("pitch_deg", 0.0))]
	elif bool(tel.get("brownout_active", false)):
		dyn_warn = "⚡ DÜŞÜK PİL / VOLTAJ ÇÖKMESİ (%.1fV)" % float(tel.get("voltage_v", 12.0))
	elif bool(tel.get("hull_warning", false)):
		dyn_warn = "⚠ GÖVDE SAĞLIK: %%%.0f" % float(tel.get("hull_health_pct", 100.0))

	# Avoid duplicating the same warning in both top bar and cockpit overlay when cockpit overlay is visible
	if not dyn_warn.is_empty() and view_mode == CameraViewMode.CLEAN_CINEMATIC:
		_hull_warn_lbl.visible = true
		_hull_warn_lbl.text = dyn_warn + "  "
	else:
		_hull_warn_lbl.visible = false

	var gains: Array[float] = [0.25, 0.50, 0.75, 1.00]
	for gi in range(_gain_btns.size()):
		if gi < gains.size():
			var is_sel: bool = absf(rov.pilot_gain - gains[gi]) < 0.05
			DiveStyle.action(_gain_btns[gi], "slate" if is_sel else "dark")

	var active_env: int = world.env_profile if world != null else env_profile
	var silt_v: float = float(tel.get("silt_cloud", 0.0))
	var dome_scratch: float = float(tel.get("dome_scratch_level", 0.0))
	var shutter_fl: float = float(ops_info.get("shutter_flash", 0.0))
	var impact_fl: float = float(tel.get("impact_flash", 0.0))
	last_backscatter_glare = 0.0 if camera_above_water else compute_backscatter_glare(eff_light, water_turbidity, silt_v, active_env)
	var eff_vm: int = vision_mode if vision_mode > 0 else (1 if isp_enabled else 0)
	if _screen_fx_rect != null:
		_screen_fx_rect.visible = (view_mode == CameraViewMode.COCKPIT_FPV_MAIN or view_mode == CameraViewMode.AUX_FIXED_CAM) and (not camera_above_water)
		if _screen_fx_mat != null:
			_screen_fx_mat.set_shader_parameter("depth_m", 0.0 if camera_above_water else depth_m)
			_screen_fx_mat.set_shader_parameter("turbidity", 0.0 if camera_above_water else water_turbidity)
			_screen_fx_mat.set_shader_parameter("isp_correction", isp_enabled)
			_screen_fx_mat.set_shader_parameter("vision_mode", eff_vm)
			_screen_fx_mat.set_shader_parameter("lights_on", lights_on)
			_screen_fx_mat.set_shader_parameter("light_level", eff_light)
			_screen_fx_mat.set_shader_parameter("env_profile", active_env)
			_screen_fx_mat.set_shader_parameter("backscatter_glare", last_backscatter_glare)
			_screen_fx_mat.set_shader_parameter("dome_scratch_level", dome_scratch)
			_screen_fx_mat.set_shader_parameter("shutter_flash", shutter_fl)
			_screen_fx_mat.set_shader_parameter("impact_flash", impact_fl)
			_screen_fx_mat.set_shader_parameter("silt_cloud", silt_v)

	if _pip_shader_mat != null:
		var pip_is_fpv: bool = (view_mode == CameraViewMode.CHASE_WITH_PIP)
		var pip_above: bool = bool(ops_info.get("pip_above_water", false))
		_pip_shader_mat.set_shader_parameter("depth_m", 0.0 if pip_above else (depth_m if pip_is_fpv else 0.5))
		_pip_shader_mat.set_shader_parameter("turbidity", 0.0 if pip_above else (water_turbidity if pip_is_fpv else 0.05))
		_pip_shader_mat.set_shader_parameter("isp_correction", isp_enabled and pip_is_fpv and not pip_above)
		_pip_shader_mat.set_shader_parameter("vision_mode", eff_vm if (pip_is_fpv and not pip_above) else 0)
		_pip_shader_mat.set_shader_parameter("lights_on", lights_on)
		_pip_shader_mat.set_shader_parameter("light_level", eff_light if pip_is_fpv else 1.0)
		_pip_shader_mat.set_shader_parameter("env_profile", active_env)
		_pip_shader_mat.set_shader_parameter("backscatter_glare", last_backscatter_glare if (pip_is_fpv and not pip_above) else 0.0)
		_pip_shader_mat.set_shader_parameter("dome_scratch_level", dome_scratch if pip_is_fpv else 0.0)
		_pip_shader_mat.set_shader_parameter("shutter_flash", shutter_fl if pip_is_fpv else 0.0)
		_pip_shader_mat.set_shader_parameter("impact_flash", impact_fl if pip_is_fpv else 0.0)
		_pip_shader_mat.set_shader_parameter("silt_cloud", silt_v if (pip_is_fpv and not pip_above) else 0.0)

	if _cockpit != null:
		_sync_arm(rov, world)
		_cockpit.heading_deg = float(tel.get("heading_deg", 0.0))
		_cockpit.pitch_deg = float(tel.get("pitch_deg", 0.0))
		_cockpit.roll_deg = float(tel.get("roll_deg", 0.0))
		_cockpit.depth_m = depth_m
		_cockpit.target_depth_m = float(tel.get("target_depth_m", 2.0))
		_cockpit.crush_depth_m = float(tel.get("crush_depth_m", 100.0))
		_cockpit.altimeter_m = float(tel.get("altimeter_m", 5.0))
		_cockpit.speed_mps = float(tel.get("speed_mps", 0.0))
		_cockpit.quad_stern = rov.config.akin_quad
		var vl: Variant = tel.get("velocity_local", Vector3.ZERO)
		_cockpit.velocity_local = vl as Vector3 if vl is Vector3 else Vector3.ZERO
		_cockpit.fpv_tilt_deg = float(tel.get("fpv_tilt_deg", -5.0))
		_cockpit.flight_mode = int(tel.get("mode", 2))
		_cockpit.vision_mode = eff_vm
		_cockpit.isp_enabled = isp_enabled
		_cockpit.has_lasers = cfg.has_lasers()
		_cockpit.lasers_enabled = rov.lasers_enabled
		_cockpit.laser_range_m = float(tel.get("laser_range_m", -1.0))
		_cockpit.max_esc_temp_c = float(tel.get("max_esc_temp_c", 22.0))
		_cockpit.thruster_load_pct = clampf(rov.max_thruster_load * 100.0, 0.0, 100.0)
		_cockpit.current_a = float(tel.get("current_a", 0.0))
		_cockpit.tether_visible = show_tether
		_cockpit.tether_load_n = float(tether_info.get("load_n", 0.0))
		_cockpit.tether_deployed_m = tether_len_m
		_cockpit.tether_poly_len_m = float(tether_info.get("poly_length_m", tether_len_m))
		_cockpit.tether_tension_ratio = float(tether_info.get("tension_ratio", 0.0))
		_cockpit.tether_snag_active = bool(tether_info.get("wrap_active", tether_info.get("snag_active", false)))
		_cockpit.tether_wrap_angle_deg = rad_to_deg(float(tether_info.get("wrap_angle_rad", 0.0)))
		_cockpit.tether_reeling_in = bool(tether_info.get("reeling_in", false))
		_cockpit.tether_contact_count = int(tether_info.get("contact_count", 0))
		if _btn_reel != null:
			_btn_reel.visible = show_tether
		_cockpit.backscatter_glare = last_backscatter_glare
		_cockpit.env_profile = active_env
		_cockpit.leak_detected = bool(tel.get("leak_detected", false))
		_cockpit.leak_water_kg = float(tel.get("leak_water_kg", 0.0))
		_cockpit.bms_tier = bms_t
		_cockpit.pressure_warning = press_warn
		_cockpit.esc_burned_count = burned_cnt
		_cockpit.damage_alert_text = str(tel.get("damage_event", ""))
		var ops_hw: String = str(ops_info.get("hazard_warning", ""))
		if ops_hw.is_empty() and not pressure_banner and not dyn_warn.is_empty() and not bool(tel.get("leak_detected", false)):
			ops_hw = dyn_warn
		_cockpit.hazard_warning_text = ops_hw
		_cockpit.active_tool_name = tool_name
		_cockpit.tool_progress_01 = float(ops_info.get("tool_progress", 0.0))
		_cockpit.tool_status_text = str(ops_info.get("tool_status", ""))
		_cockpit.photo_feedback_text = str(ops_info.get("photo_feedback", ""))
		_cockpit.photo_feedback_ok = bool(ops_info.get("photo_ok", false))
		_cockpit.maintenance_available = bool(ops_info.get("maint_avail", false))
		_btn_maint.visible = _cockpit.maintenance_available
		_cockpit.maintenance_progress_01 = float(ops_info.get("maint_progress", 0.0))
		_cockpit.current_speed_mps = current_speed_mps
		_cockpit.current_dir_deg = current_dir_deg
		_cockpit.thrusters_cfg = rov.config.thrusters
		_cockpit.thruster_actual = rov.thruster_actual
		_cockpit.thruster_forces_n = rov.thruster_forces_n
		_cockpit.bathy_profile = rov.bathy_profile
		_cockpit.telemetry_history = rov.telemetry_history

		if world != null:
			var tool_p: String = str(ops_info.get("tool_prompt", ""))
			_cockpit.interact_prompt = tool_p if not tool_p.is_empty() else world.get_nearest_interactable_prompt(rov)
			var mid: int = mission_mgr.active_mission if mission_mgr != null else MissionManager.MissionType.FREE_TEST
			var wp: Dictionary = world.get_primary_waypoint(mid, rov, mission_mgr)
			_cockpit.waypoint_active = bool(wp.get("has_target", false))
			_cockpit.waypoint_world = wp.get("pos", Vector3.ZERO) as Vector3
			_cockpit.waypoint_label = str(wp.get("label", ""))
		_cockpit.queue_redraw()

	_sonar_range_m = rov.sonar_range_m
	_sonar_bins = rov.sonar_bins
	_sonar_blips.clear()
	if world != null:
		var sonar_inverse := rov.sonar_contact_frame().affine_inverse()
		for node in world.interactables:
			if not is_instance_valid(node) or bool(node.get_meta("done", false)):
				continue
			var rel_local: Vector3 = sonar_inverse * node.global_position
			var dist_xz: float = Vector2(rel_local.x, rel_local.z).length()
			if dist_xz <= _sonar_range_m:
				var ang: float = atan2(rel_local.x, -rel_local.z)
				if absf(rad_to_deg(ang)) <= ROVVehicle.SONAR_HALF_FOV_DEG:
					_sonar_blips.append(Vector2(ang, dist_xz))

	if drawer_open:
		for i in range(_thruster_ui_rows.size()):
			if i >= rov.thruster_actual.size():
				break
			var rdict: Dictionary = _thruster_ui_rows[i]
			var bar: ProgressBar = rdict["bar"]
			var lbl: Label = rdict["label"]
			var u: float = rov.thruster_actual[i]
			var amp: float = rov.thruster_currents_a[i]
			var tc: float = rov.thruster_temps_c[i] if i < rov.thruster_temps_c.size() else 20.0
			var eff_p: float = rov.damage.get_thruster_efficiency(i) * 100.0
			var pwm: int = int(roundf(1500.0 + u * 400.0))
			bar.value = absf(u) * 100.0
			if eff_p < 95.0:
				lbl.text = "%dµs %%%.0f %.0f°" % [pwm, eff_p, tc]
			else:
				lbl.text = "%dµs %.0fA %.0f°" % [pwm, amp, tc]
			lbl.add_theme_color_override("font_color", CockpitTheme.RED_BRIGHT if (tc > 78.0 or eff_p < 95.0) else CockpitTheme.TEXT_PRIMARY)


func update_mission_banner(status: Dictionary) -> void:
	if _mission_lbl != null:
		_mission_lbl.text = "%s — %s" % [str(status.get("title", "")), str(status.get("detail", ""))]


func set_camera_view_mode(m: int) -> void:
	var has_aux: bool = (_active_rov != null and _active_rov.config != null and _active_rov.config.has_aux_camera())
	var mod_n: int = 4 if has_aux else 3
	view_mode = posmod(m, mod_n)
	if view_mode == CameraViewMode.COCKPIT_FPV_MAIN:
		_pip_container.visible = true
		_pip_title_lbl.text = "2. SABİT KAMERA (V)" if has_aux else "DIŞ KAMERA (Tıkla/V)"
		_btn_view.text = "📷 FPV Kokpit (V)"
		_cockpit.show_hud = true
		_cockpit.fpv_fighter_mode = true
		_dock_bar.visible = true
	elif view_mode == CameraViewMode.CHASE_WITH_PIP:
		_pip_container.visible = true
		_pip_title_lbl.text = "ROV FPV (Tıkla/V)"
		_btn_view.text = "📷 3. Şahıs (V)"
		_cockpit.show_hud = true
		_cockpit.fpv_fighter_mode = false
		_dock_bar.visible = true
	elif view_mode == CameraViewMode.AUX_FIXED_CAM:
		_pip_container.visible = true
		_pip_title_lbl.text = "ANA TİLT FPV (V)"
		_btn_view.text = "📷 2. Sabit Kam (V)"
		_cockpit.show_hud = true
		_cockpit.fpv_fighter_mode = false
		_dock_bar.visible = true
	else:
		_pip_container.visible = false
		_btn_view.text = "📷 Sinematik (V)"
		_cockpit.show_hud = false
		_cockpit.fpv_fighter_mode = false
		_sonar_panel.visible = false
		_dock_bar.visible = true
	_sonar_panel.visible = view_mode != CameraViewMode.CLEAN_CINEMATIC and _active_rov != null and _active_rov.config != null and _active_rov.config.has_sonar
	if _vehicle_info != null:
		_vehicle_info.visible = (not _usv_mode_active) and (view_mode != CameraViewMode.CLEAN_CINEMATIC)
	_cockpit.queue_redraw()


func set_isp_state(enabled: bool) -> void:
	isp_enabled = enabled
	vision_mode = 1 if enabled else 0
	_update_vision_btn_text()


func cycle_vision_mode() -> int:
	vision_mode = (vision_mode + 1) % 4
	isp_enabled = (vision_mode == 1)
	_update_vision_btn_text()
	vision_mode_changed.emit(vision_mode)
	return vision_mode


func _update_vision_btn_text() -> void:
	var labels: Array[String] = ["👁 OPTİK (I)", "👁 ISP RENK (I)", "👁 NVG YEŞİL (I)", "👁 TERMAL (I)"]
	_btn_isp.text = labels[clampi(vision_mode, 0, 3)]
	var sty: String = "dark"
	if vision_mode == 1 or vision_mode == 2: sty = "green"
	elif vision_mode == 3: sty = "red"
	DiveStyle.action(_btn_isp, sty)


func set_waypoints_enabled(enabled: bool) -> void:
	if _cockpit != null:
		_cockpit.show_waypoints = enabled
	if _btn_wp != null:
		_btn_wp.text = "◇ AR: AÇIK (P)" if enabled else "◇ AR: KAPALI (P)"


func set_mute_state(is_muted: bool) -> void:
	if _btn_mute != null:
		_btn_mute.text = "🔇 Sessiz" if is_muted else "🔊 Ses"


func toggle_help_bar() -> void:
	_dock_bar.visible = not _dock_bar.visible


func _build_vehicle_info() -> void:
	# The arm guide occupies the top centre, tutorials and plots use the left.
	_vehicle_info = PanelContainer.new()
	_vehicle_info.name = "VehicleInfo"
	_vehicle_info.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_vehicle_info.offset_left = -368.0
	_vehicle_info.offset_right = -16.0
	_vehicle_info.offset_top = 60.0
	_vehicle_info.offset_bottom = 60.0
	_vehicle_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate := DiveStyle.panel(DiveStyle.PANEL,14,12,Color.TRANSPARENT,true)
	_vehicle_info.add_theme_stylebox_override("panel", plate)
	_ui_root.add_child(_vehicle_info)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 5)
	_vehicle_info.add_child(grid)
	_vehicle_name_lbl = _add_info_row(grid, "ARAÇ")
	_vehicle_name_lbl.add_theme_font_size_override("font_size", 16)
	_vehicle_name_lbl.add_theme_color_override("font_color", Color("9ce7ed"))
	_site_badge_lbl = _add_info_row(grid, "BÖLGE")
	_equipment_lbl = _add_info_row(grid, "EKİPMAN")
	_equipment_lbl.clip_text = false
	_equipment_lbl.custom_minimum_size.y = 20
	_equipment_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_equipment_lbl.add_theme_color_override("font_color", Color("d4e4eb"))
	_vehicle_info.minimum_size_changed.connect(func(): _vehicle_info.size.y = 0)
	_vehicle_info.resized.connect(func():
		if _drawer_panel != null:
			_drawer_panel.offset_top = _vehicle_info.get_rect().end.y + 8.0
	)


func _add_info_row(grid: GridContainer, caption: String) -> Label:
	var title := Label.new()
	title.text = caption
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	title.add_theme_font_size_override("font_size", 12)
	title.add_theme_color_override("font_color", Color("95b7c8"))
	grid.add_child(title)
	var value := Label.new()
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	value.add_theme_font_size_override("font_size", 14)
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.clip_text = true
	grid.add_child(value)
	return value


static func equipment_text(cfg: ROVConfig, light_count: int = -1) -> String:
	if cfg == null:
		return ""
	if light_count < 0:
		light_count = cfg.lights.size()
	var tool_id := cfg.get_front_tool_id()
	var extra_battery := bool(cfg.accessories.get("extra_battery", false))
	var items := PackedStringArray()
	if tool_id != "none":
		items.append(ROVConfig.get_front_tool_display_name(tool_id).get_slice(" (", 0))
	if cfg.has_aux_camera():
		items.append("Sabit kamera")
	if light_count > 0:
		items.append("%d\u00A0LED" % light_count)
	if cfg.has_lasers():
		items.append("Lazer")
	if cfg.has_sonar:
		items.append("Sonar")
	if cfg.has_dvl:
		items.append("DVL")
	if cfg.has_altimeter():
		items.append("Altimetre")
	if extra_battery:
		items.append("Ek batarya")
	return "  ·  ".join(items) if not items.is_empty() else "Ana kamera"


func _sync_vehicle_info(cfg: ROVConfig, light_count: int, tool_id: String) -> void:
	var extra_battery := bool(cfg.accessories.get("extra_battery", false))
	var key := [cfg.design_name, tool_id, cfg.has_aux_camera(), light_count, cfg.has_lasers(),
		cfg.has_sonar, cfg.has_dvl, cfg.has_altimeter(), extra_battery]
	if _equipment_summary_key == key:
		return
	_equipment_summary_key = key
	_vehicle_name_lbl.text = cfg.design_name.get_slice(" (", 0)
	_equipment_lbl.text = equipment_text(cfg, light_count)
	# Controller modes keep their original numeric IDs and keyboard bindings.
	_mode_opt.clear()
	var mode_names := ["MANUEL", "STABILIZE", "DEPTH HOLD", "POS HOLD (DVL)",
		"ALT HOLD (DİP)", "SURFACE (YÜZEY)", "GUIDED (HEDEF)", "AUTO (GÖREV)"]
	for mode in mode_names.size():
		if mode == FlightController.Mode.POS_HOLD and not cfg.has_dvl:
			continue
		if mode == FlightController.Mode.ALTITUDE_HOLD and not cfg.has_altimeter():
			continue
		_mode_opt.add_item("%d: %s" % [mode + 1, mode_names[mode]], mode)


func _build_hud() -> void:
	# 1) Fullscreen Optical FX Layer
	_screen_fx_rect = ColorRect.new()
	_screen_fx_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_screen_fx_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen_fx_mat = ShaderMaterial.new()
	_screen_fx_mat.shader = load("res://shaders/cockpit_screen_fx.gdshader") as Shader
	_screen_fx_rect.material = _screen_fx_mat
	add_child(_screen_fx_rect)

	# Theme container for all interactive HUD controls
	_ui_root = Control.new()
	_ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.theme = DiveStyle.controls()
	add_child(_ui_root)

	# 2) Vector Glass-Cockpit Overlay (inside _ui_root so PRESET_FULL_RECT sizes to full viewport!)
	_cockpit = CockpitWidgets.new()
	_cockpit.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.add_child(_cockpit)

	# 3) PIP SubViewport & Clickable Bottom-Left Tactical Feed
	_pip_viewport = SubViewport.new()
	_pip_viewport.size = Vector2i(512, 300)
	_pip_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_pip_viewport)

	_pip_cam_proxy = Camera3D.new()
	_pip_cam_proxy.near = 0.04
	_pip_cam_proxy.far = 160.0
	_pip_viewport.add_child(_pip_cam_proxy)

	_pip_container = PanelContainer.new()
	_pip_container.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_pip_container.offset_left = 16.0
	_pip_container.offset_top = -238.0
	_pip_container.offset_right = 336.0
	_pip_container.offset_bottom = -52.0
	_pip_container.add_theme_stylebox_override("panel", DiveStyle.panel(DiveStyle.BAR,15,3,DiveStyle.EDGE,true))
	_pip_container.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			set_camera_view_mode(view_mode + 1)
			camera_view_changed.emit(view_mode)
	)
	_ui_root.add_child(_pip_container)

	_pip_rect = TextureRect.new()
	_pip_rect.texture = _pip_viewport.get_texture()
	_pip_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pip_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_pip_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pip_shader_mat = ShaderMaterial.new()
	_pip_shader_mat.shader = load("res://shaders/underwater_fpv.gdshader") as Shader
	_pip_rect.material = _pip_shader_mat
	_pip_rect.resized.connect(func(): _pip_shader_mat.set_shader_parameter("preview_size", _pip_rect.size))
	_pip_container.add_child(_pip_rect)

	_pip_title_lbl = Label.new()
	_pip_title_lbl.text = "DIŞ KAMERA (Tıkla/V)"
	_pip_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pip_title_lbl.add_theme_font_size_override("font_size", 11)
	_pip_title_lbl.size_flags_vertical = Control.SIZE_SHRINK_END
	_pip_title_lbl.add_theme_stylebox_override("normal", DiveStyle.panel(Color.TRANSPARENT,0,9))
	_pip_title_lbl.add_theme_color_override("font_shadow_color", Color.BLACK)
	_pip_title_lbl.add_theme_constant_override("shadow_outline_size", 2)
	_pip_title_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_ON_DARK)
	_pip_container.add_child(_pip_title_lbl)

	# 4) Bottom-Right Clickable Ping360 Polar Sonar (Phosphor Green + Red Proximity!)
	_sonar_panel = PanelContainer.new()
	_sonar_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_sonar_panel.offset_left = -204.0
	_sonar_panel.offset_top = -238.0
	_sonar_panel.offset_right = -16.0
	_sonar_panel.offset_bottom = -52.0
	_sonar_panel.add_theme_stylebox_override("panel", DiveStyle.panel(DiveStyle.PANEL,15,6,Color.TRANSPARENT,true))
	_sonar_panel.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			if _active_rov != null:
				_sonar_range_m = _active_rov.cycle_sonar_range()
				_sonar_draw.queue_redraw()
	)
	_ui_root.add_child(_sonar_panel)

	_sonar_draw = Control.new()
	_sonar_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sonar_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sonar_draw.draw.connect(_draw_ping360_sonar)
	_sonar_panel.add_child(_sonar_draw)

	# 5) Top Obsidian Cockpit Telemetry & Command Bar
	_top_bar = PanelContainer.new()
	_top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_top_bar.offset_left = 10.0
	_top_bar.offset_right = -10.0
	_top_bar.offset_top = 5.0
	_top_bar.offset_bottom = 49.0
	_top_bar.add_theme_stylebox_override("panel",DiveStyle.panel(DiveStyle.BAR,14,5,Color.TRANSPARENT,true))
	_ui_root.add_child(_top_bar)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 5)
	_top_bar.add_child(top_h)

	_btn_menu = Button.new()
	_btn_menu.text = "☰ MENÜ (Esc)"
	DiveStyle.action(_btn_menu, "red")
	_btn_menu.pressed.connect(func(): menu_requested.emit())
	top_h.add_child(_btn_menu)

	_btn_arm = Button.new()
	_btn_arm.text = "● ARMED (M)"
	DiveStyle.action(_btn_arm, "green")
	_btn_arm.pressed.connect(func(): arm_toggled.emit())
	top_h.add_child(_btn_arm)

	_mode_opt = OptionButton.new()
	_mode_opt.item_selected.connect(func(idx: int): flight_mode_selected.emit(_mode_opt.get_item_id(idx)))
	top_h.add_child(_mode_opt)

	_gain_btns.clear()
	for pct in [25, 50, 75, 100]:
		var gb := Button.new()
		gb.text = "%%%d" % pct
		var gv: float = float(pct) * 0.01
		gb.pressed.connect(func(): pilot_gain_selected.emit(gv))
		top_h.add_child(gb)
		_gain_btns.append(gb)

	_variant_opt = OptionButton.new()
	_variant_opt.add_item("KOBRA-6 (6× MITRAS)", 0)
	_variant_opt.add_item("ANAKONDA-8 (8× MITRAS)", 1)
	_variant_opt.add_item("ENGİN-X (6× MITRAS)", 2)
	_variant_opt.add_item("GOLYAT-8 (8× UTRAS)", 3)
	_variant_opt.add_item("MANTİS-4 (4× M100)", 4)
	for id in ROVConfig.EXPEDITION:
		_variant_opt.add_item(ROVConfig.EXPEDITION[id][1], 10 + ROVConfig.EXPEDITION.keys().find(id))
	_variant_opt.item_selected.connect(func(idx: int):
		var map_v := ["bluerov2_std", "bluerov2_heavy", "torpedo_hybrid", "goliath_catamaran", "micro_observer"]
		var id_i: int = _variant_opt.get_item_id(idx)
		if id_i >= 10 and id_i < 10 + ROVConfig.EXPEDITION.size():
			variant_selected.emit(ROVConfig.EXPEDITION.keys()[id_i-10])
		elif id_i >= 0 and id_i < map_v.size():
			variant_selected.emit(map_v[id_i])
		elif _garage_paths.has(id_i):
			custom_design_selected.emit(str(_garage_paths[id_i]))
	)
	refresh_garage_dropdown()
	top_h.add_child(_variant_opt)

	_build_vehicle_info()

	_env_opt = OptionButton.new()
	_env_opt.add_item("🌊 Açık Deniz", UnderwaterWorld.EnvironmentProfile.OPEN_SEA)
	_env_opt.add_item("🌑 Gece Dalışı", UnderwaterWorld.EnvironmentProfile.NIGHT_DIVE)
	_env_opt.add_item("🌫 Bulanık Göl", UnderwaterWorld.EnvironmentProfile.TURBID_LAKE)
	_env_opt.add_item("🏝 Kıyı / Resif", UnderwaterWorld.EnvironmentProfile.COASTAL_REEF)
	_env_opt.add_item("🧪 Test Havuzu", UnderwaterWorld.EnvironmentProfile.TEST_POOL)
	_env_opt.select(env_profile)
	_env_opt.item_selected.connect(func(idx: int):
		if _env_opt.disabled:
			return
		var pid: int = _env_opt.get_item_id(idx)
		set_environment_profile(pid)
		environment_selected.emit(pid)
	)
	top_h.add_child(_env_opt)

	var info_v := VBoxContainer.new()
	info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_v.custom_minimum_size = Vector2(120, 0)
	info_v.clip_contents = true
	top_h.add_child(info_v)

	_telemetry_pill_lbl = Label.new()
	_telemetry_pill_lbl.text = "Telemetri bekleniyor..."
	_telemetry_pill_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_telemetry_pill_lbl.clip_text = true
	_telemetry_pill_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_telemetry_pill_lbl.add_theme_font_size_override("font_size", 11)
	_telemetry_pill_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_PRIMARY)
	info_v.add_child(_telemetry_pill_lbl)

	var m_row := HBoxContainer.new()
	m_row.clip_contents = true
	info_v.add_child(m_row)
	_hull_warn_lbl = Label.new()
	_hull_warn_lbl.visible = false
	_hull_warn_lbl.add_theme_font_size_override("font_size", 11)
	_hull_warn_lbl.add_theme_color_override("font_color", CockpitTheme.RED_BRIGHT)
	m_row.add_child(_hull_warn_lbl)

	_mav_top_lbl = Label.new()
	_mav_top_lbl.visible = false
	_mav_top_lbl.add_theme_font_size_override("font_size", 11)
	_mav_top_lbl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT)
	m_row.add_child(_mav_top_lbl)

	_mission_lbl = Label.new()
	_mission_lbl.text = "Serbest Sualtı Sürüşü"
	_mission_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mission_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_mission_lbl.clip_text = true
	_mission_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_mission_lbl.add_theme_font_size_override("font_size", 11)
	_mission_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_PRIMARY)
	m_row.add_child(_mission_lbl)

	_btn_mute = Button.new()
	_btn_mute.text = "🔊 Ses"
	_btn_mute.pressed.connect(func(): mute_toggled.emit())
	top_h.add_child(_btn_mute)

	_btn_drawer = Button.new()
	_btn_drawer.text = "⚙ Mühendislik (Tab)"
	DiveStyle.action(_btn_drawer, "green")
	_btn_drawer.pressed.connect(toggle_drawer)
	top_h.add_child(_btn_drawer)

	# 6) Bottom Floating Action Dock
	_dock_bar = PanelContainer.new()
	_dock_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_dock_bar.offset_top = -44.0
	_dock_bar.offset_bottom = -6.0
	_dock_bar.offset_left = 10.0
	_dock_bar.offset_right = -10.0
	_dock_bar.add_theme_stylebox_override("panel", DiveStyle.panel(DiveStyle.BAR,13,5,Color.TRANSPARENT,true))
	_ui_root.add_child(_dock_bar)

	var dock_h := HBoxContainer.new()
	dock_h.add_theme_constant_override("separation", 4)
	dock_h.alignment = BoxContainer.ALIGNMENT_CENTER
	_dock_bar.add_child(dock_h)

	_btn_view = Button.new()
	_btn_view.text = "📷 FPV Kokpit (V)"
	_btn_view.pressed.connect(func():
		set_camera_view_mode(view_mode + 1)
		camera_view_changed.emit(view_mode)
	)
	dock_h.add_child(_btn_view)

	_btn_lights = Button.new()
	_btn_lights.text = "☀ LED %100 (L)"
	_btn_lights.pressed.connect(func(): lights_toggled.emit())
	dock_h.add_child(_btn_lights)

	_btn_lasers = Button.new()
	_btn_lasers.text = "⊕ Lazer: AÇIK (K)"
	_btn_lasers.pressed.connect(func(): lasers_toggled.emit())
	dock_h.add_child(_btn_lasers)

	_btn_isp = Button.new()
	_btn_isp.text = "👁 OPTİK (I)"
	_btn_isp.pressed.connect(func():
		cycle_vision_mode()
		isp_toggled.emit(isp_enabled)
	)
	dock_h.add_child(_btn_isp)

	_btn_gripper = Button.new()
	_btn_gripper.text = "🦾 Kıskaç (F)"
	_btn_gripper.pressed.connect(func(): gripper_requested.emit())
	dock_h.add_child(_btn_gripper)

	_btn_photo = Button.new()
	_btn_photo.text = "📸 Foto (C)"
	_btn_photo.pressed.connect(func(): photo_requested.emit())
	dock_h.add_child(_btn_photo)

	_btn_osc = Button.new()
	_btn_osc.text = "📈 Osil. (O)"
	_btn_osc.pressed.connect(toggle_oscilloscope)
	dock_h.add_child(_btn_osc)

	_btn_glass = Button.new()
	_btn_glass.text = "🪟 Cam (G)"
	_btn_glass.pressed.connect(toggle_combiner_glass)
	dock_h.add_child(_btn_glass)

	_btn_wp = Button.new()
	_btn_wp.text = "◇ AR (P)"
	_btn_wp.pressed.connect(func(): waypoints_toggled.emit())
	dock_h.add_child(_btn_wp)

	var btn_ctrl_d := Button.new()
	btn_ctrl_d.text = "🎮 Kontrol"
	btn_ctrl_d.pressed.connect(func(): controls_requested.emit())
	dock_h.add_child(btn_ctrl_d)

	var btn_env_d := Button.new()
	btn_env_d.text = "🌊 Ortam (F8)"
	btn_env_d.pressed.connect(func(): environments_requested.emit())
	dock_h.add_child(btn_env_d)
	_btn_env_dock = btn_env_d

	var btn_dyno := Button.new()
	btn_dyno.text = "🧪 Dyno"
	DiveStyle.action(btn_dyno, "green")
	btn_dyno.pressed.connect(func(): dyno_requested.emit())
	dock_h.add_child(btn_dyno)

	_btn_reel = Button.new()
	_btn_reel.text = "🧵 Vinç Sar (F6)"
	_btn_reel.tooltip_text = "Basılı tut: kabloyu manuel olarak makaraya sar (otomatik geri sarma kapalı)"
	_btn_reel.visible = not TetherSim.TETHER_SUSPENDED
	_btn_reel.button_down.connect(func(): _reel_held = true)
	_btn_reel.button_up.connect(func(): _reel_held = false)
	_btn_reel.mouse_exited.connect(func(): _reel_held = false)
	dock_h.add_child(_btn_reel)

	var btn_rst := Button.new()
	btn_rst.text = "↺ Sıfırla (R)"
	DiveStyle.action(btn_rst, "red")
	btn_rst.pressed.connect(func(): reset_rov_requested.emit())
	dock_h.add_child(btn_rst)

	# 7) Collapsible Right Engineering, PID & Fault Drawer (Closed by default; shifts Sonar left when open!)
	_drawer_panel = PanelContainer.new()
	_drawer_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_drawer_panel.offset_left = -368.0
	_drawer_panel.offset_top = _vehicle_info.get_rect().end.y + 8.0
	_drawer_panel.offset_bottom = -52.0
	_drawer_panel.visible = false
	_drawer_panel.add_theme_stylebox_override("panel", DiveStyle.panel(DiveStyle.BAR,14,8,Color.TRANSPARENT,true))
	_ui_root.add_child(_drawer_panel)

	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_drawer_panel.add_child(tabs)

	# TAB 1: Görev & Fizik Ortamı
	var t1_sc := ScrollContainer.new()
	t1_sc.name = "Görev & Ortam"
	tabs.add_child(t1_sc)
	var rv1 := VBoxContainer.new()
	rv1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv1.add_theme_constant_override("separation", 6)
	t1_sc.add_child(rv1)

	_mission_header = CockpitTheme.make_section_header(rv1, "GÖREV", false)
	_mission_opt = OptionButton.new()
	_mission_opt.add_item("Serbest Sürüş (Tüm Hedefler Açık)", MissionManager.MissionType.FREE_TEST)
	_mission_opt.add_item("Görev 1: Slalom Kapı Parkuru", MissionManager.MissionType.SLALOM_RINGS)
	_mission_opt.add_item("Görev 2: Boru Hattı & Vana Kapatma", MissionManager.MissionType.PIPELINE_INSPECT)
	_mission_opt.add_item("Görev 3: Kara Kutu Kurtarma (2.2 kg)", MissionManager.MissionType.BLACKBOX_RECOVERY)
	_mission_opt.add_item("Görev 4: Hidrotermal Baca Sabit Kalma", MissionManager.MissionType.DEEP_STATION_KEEP)
	_mission_opt.add_item("Görev 5: Motor Arızalı TMS Acil Dönüş", MissionManager.MissionType.EMERGENCY_TMS_RETURN)
	_mission_opt.add_item("Görev 6: Ticari Temizlik & Lazerli Fotoğraf", MissionManager.MissionType.COMMERCIAL_INSPECTION)
	_mission_opt.add_item("Görev 7: Ağır Kurtarma (Kaldırma Balonu)", MissionManager.MissionType.HEAVY_SALVAGE_OPS)
	_mission_opt.item_selected.connect(func(idx: int): mission_selected.emit(_mission_opt.get_item_id(idx)))
	rv1.add_child(_mission_opt)

	_env_label = Label.new()
	_env_label.text = "Sualtı Ortam Profili (Işık & Görüş):"
	_env_label.add_theme_font_size_override("font_size", 11)
	rv1.add_child(_env_label)

	_drawer_env_opt = OptionButton.new()
	_drawer_env_opt.add_item("Açık Deniz (Jerlov IB — Kostik)", UnderwaterWorld.EnvironmentProfile.OPEN_SEA)
	_drawer_env_opt.add_item("Gece Dalışı (Abisal Karanlık + Fener)", UnderwaterWorld.EnvironmentProfile.NIGHT_DIVE)
	_drawer_env_opt.add_item("Bulanık Göl (Jerlov 3C — Tatlı Su)", UnderwaterWorld.EnvironmentProfile.TURBID_LAKE)
	_drawer_env_opt.add_item("Kıyı / Resif (Jerlov II — Ege Turkuaz)", UnderwaterWorld.EnvironmentProfile.COASTAL_REEF)
	_drawer_env_opt.add_item("Kapalı Test Havuzu (Berrak 1000 kg/m³)", UnderwaterWorld.EnvironmentProfile.TEST_POOL)
	_drawer_env_opt.select(env_profile)
	_drawer_env_opt.item_selected.connect(func(idx: int):
		if _drawer_env_opt.disabled:
			return
		var pid: int = _drawer_env_opt.get_item_id(idx)
		set_environment_profile(pid)
		environment_selected.emit(pid)
	)
	rv1.add_child(_drawer_env_opt)

	var btn_env_panel := Button.new()
	btn_env_panel.text = "🌊 Ortamlar & Deniz Durumu Paneli (F8)"
	DiveStyle.action(btn_env_panel, "green")
	btn_env_panel.pressed.connect(func(): environments_requested.emit())
	rv1.add_child(btn_env_panel)
	_btn_env_drawer = btn_env_panel

	var bal_row := HBoxContainer.new()
	bal_row.add_theme_constant_override("separation", 4)
	var btn_ab_dr := Button.new()
	btn_ab_dr.text = "⚖ Oto Dengele"
	btn_ab_dr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_ab_dr.add_theme_font_size_override("font_size", 10)
	DiveStyle.action(btn_ab_dr, "green")
	btn_ab_dr.pressed.connect(func(): auto_balance_requested.emit())
	bal_row.add_child(btn_ab_dr)
	var btn_tut_dr := Button.new()
	btn_tut_dr.text = "📖 Denge Rehberi"
	btn_tut_dr.add_theme_font_size_override("font_size", 10)
	DiveStyle.action(btn_tut_dr, "dark")
	btn_tut_dr.pressed.connect(func(): balance_tutorial_requested.emit())
	bal_row.add_child(btn_tut_dr)
	rv1.add_child(bal_row)

	var btn_vec := Button.new()
	btn_vec.text = "➡ 3D İtki Okları & CoG/CoB/CoD Göster (B)"
	btn_vec.pressed.connect(func(): vectors_toggled.emit())
	rv1.add_child(btn_vec)

	CockpitTheme.make_section_header(rv1, "CANLI HİDROSTATİK & OKYANUS FİZİĞİ", true)
	_ballast_slider = _add_slider(rv1, "Ek Balast Ağırlığı (kg):", -1.5, 2.5, 0.05, 0.0, func(v: float):
		if _active_rov != null:
			_active_rov.extra_ballast_kg = v
			_active_rov._apply_mass_properties()
	)
	_trim_slider = _add_slider(rv1, "CoG Ön/Arka Trim (cm):", -8.0, 8.0, 0.25, 0.0, func(v: float):
		if _active_rov != null:
			_active_rov.cog_trim_z_m = v * 0.01
			_active_rov._apply_mass_properties()
	)
	_current_slider = _add_slider(rv1, "Akıntı Hızı (m/s):", 0.0, 2.2, 0.05, 0.0, func(v: float): current_speed_mps = v)
	_current_dir_slider = _add_slider(rv1, "Akıntı Yönü (°):", 0.0, 360.0, 5.0, 90.0, func(v: float): current_dir_deg = v)
	_wave_slider = _add_slider(rv1, "Yüzey Dalga Yüksekliği (m):", 0.0, 1.50, 0.02, 0.14, func(v: float): wave_height_m = v)
	_turb_slider = _add_slider(rv1, "Su Bulanıklığı:", 0.0, 1.0, 0.02, 0.16, func(v: float): water_turbidity = v)

	var btn_csv := Button.new()
	btn_csv.text = "💾 Telemetri Günlüğünü Dışa Aktar (.CSV)"
	DiveStyle.action(btn_csv, "green")
	btn_csv.pressed.connect(func(): csv_export_requested.emit())
	rv1.add_child(btn_csv)

	CockpitTheme.make_section_header(rv1, "BLUEOS COCKPIT / QGC MAVLINK v2 KÖPRÜSÜ", false)
	_mav_chk = CheckBox.new()
	_mav_chk.text = "🔌 MAVLink Köprüsü (UDP 14550)"
	_mav_chk.toggled.connect(func(b: bool): _emit_mavlink_toggle(b))
	rv1.add_child(_mav_chk)

	var mav_row := HBoxContainer.new()
	var mlbl := Label.new()
	mlbl.text = "GCS IP:Port:"
	mlbl.add_theme_font_size_override("font_size", 11)
	mav_row.add_child(mlbl)
	_mav_addr_edit = LineEdit.new()
	_mav_addr_edit.text = "127.0.0.1:14550"
	_mav_addr_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mav_row.add_child(_mav_addr_edit)
	rv1.add_child(mav_row)

	_mav_status_lbl = Label.new()
	_mav_status_lbl.text = "MAVLink: KAPALI"
	_mav_status_lbl.add_theme_font_size_override("font_size", 10)
	_mav_status_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	rv1.add_child(_mav_status_lbl)

	_sitl_chk = CheckBox.new()
	_sitl_chk.text = "🧩 BlueSim SITL JSON Köprüsü (UDP 9002)"
	_sitl_chk.toggled.connect(func(b: bool): sitl_toggled.emit(b, SITLRef.DEFAULT_PORT))
	rv1.add_child(_sitl_chk)

	_sitl_status_lbl = Label.new()
	_sitl_status_lbl.text = "SITL JSON Köprüsü: KAPALI (UDP 9002)"
	_sitl_status_lbl.add_theme_font_size_override("font_size", 10)
	_sitl_status_lbl.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	rv1.add_child(_sitl_status_lbl)

	var btn_ctrl_dr := Button.new()
	btn_ctrl_dr.text = "🎮 Kontrol & Joystick Ayarları (F9)"
	btn_ctrl_dr.pressed.connect(func(): controls_requested.emit())
	rv1.add_child(btn_ctrl_dr)

	_csv_status_lbl = Label.new()
	_csv_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_csv_status_lbl.add_theme_font_size_override("font_size", 10)
	_csv_status_lbl.add_theme_color_override("font_color", CockpitTheme.GREEN_BRIGHT)
	rv1.add_child(_csv_status_lbl)

	# TAB 2: Motor & Arıza
	var t2_sc := ScrollContainer.new()
	t2_sc.name = "Motor ve arıza"
	tabs.add_child(t2_sc)
	var rv2 := VBoxContainer.new()
	rv2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv2.add_theme_constant_override("separation", 6)
	t2_sc.add_child(rv2)

	CockpitTheme.make_section_header(rv2, "CANLI PWM, AKIM, ESC ISI & ARIZA ENJEKSİYONU", true)
	_thruster_bars_box = VBoxContainer.new()
	_thruster_bars_box.add_theme_constant_override("separation", 4)
	rv2.add_child(_thruster_bars_box)

	_btn_maint = Button.new()
	_btn_maint.text = "🔧 TMS BAKIM & ONARIM + BATARYA ŞARJ (H)"
	DiveStyle.action(_btn_maint, "green")
	_btn_maint.pressed.connect(func(): maintenance_requested.emit())
	rv2.add_child(_btn_maint)

	var btn_dyno2 := Button.new()
	btn_dyno2.text = "🧪 SANAL TEST HAVUZU & DYNO BENCH"
	DiveStyle.action(btn_dyno2, "green")
	btn_dyno2.pressed.connect(func(): dyno_requested.emit())
	rv2.add_child(btn_dyno2)

	var btn_ws := Button.new()
	btn_ws.text = "⚖ ARAÇ DENGE & DONANIM ATÖLYESİ (F10)"
	DiveStyle.action(btn_ws, "charcoal")
	btn_ws.pressed.connect(func(): workshop_requested.emit())
	rv2.add_child(btn_ws)
	_btn_ws_drawer = btn_ws

	# TAB 3: Live PID Tuner
	var t3_sc := ScrollContainer.new()
	t3_sc.name = "PID Ayarı"
	tabs.add_child(t3_sc)
	var rv3 := VBoxContainer.new()
	rv3.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv3.add_theme_constant_override("separation", 5)
	t3_sc.add_child(rv3)

	CockpitTheme.make_section_header(rv3, "CANLI ARDUSUB PID KONTROLCÜ KAZANÇLARI", false)
	var pid_specs := [
		["att_p", "Roll/Pitch P:", 0.2, 4.5, 0.05, 2.15],
		["att_i", "Roll/Pitch I:", 0.0, 3.5, 0.05, 2.55],
		["att_d", "Roll/Pitch D:", 0.05, 1.8, 0.02, 0.48],
		["yaw_p", "Yaw Kilit P:", 0.2, 3.5, 0.05, 1.28],
		["yaw_d", "Yaw Sönüm D:", 0.05, 1.5, 0.02, 0.44],
		["depth_p", "Derinlik P:", 0.2, 4.0, 0.05, 1.38],
		["depth_i", "Derinlik I:", 0.0, 1.5, 0.02, 0.42],
		["depth_d", "Derinlik D:", 0.1, 2.5, 0.04, 0.92],
		["pos_p", "DVL Pozisyon P:", 0.2, 3.5, 0.05, 1.18],
		["pos_d", "DVL Sönüm D:", 0.1, 2.5, 0.04, 1.06],
	]
	for ps in pid_specs:
		var key_s: String = str(ps[0])
		var sl_p: HSlider = _add_slider(rv3, str(ps[1]), float(ps[2]), float(ps[3]), float(ps[4]), float(ps[5]), func(v: float):
			if _active_rov != null and _active_rov.config != null:
				_active_rov.config.pid_gains[key_s] = v
		)
		_pid_sliders[key_s] = sl_p

	# Shared signal-loss panel stays interactive when the rest of the HUD is hidden.
	_signal_lost_panel = PanelContainer.new()
	_signal_lost_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_signal_lost_panel.visible = false
	_signal_lost_panel.add_theme_stylebox_override("panel", CockpitTheme.make_panel_style(Color(0.05, 0.05, 0.06, 0.96), CockpitTheme.RED_BRIGHT, 2, 0, 24))
	_signal_lost_panel.theme = _ui_root.theme
	add_child(_signal_lost_panel)
	_signal_lost_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var sl_center := CenterContainer.new()
	_signal_lost_panel.add_child(sl_center)
	var sl_vb := VBoxContainer.new()
	sl_vb.add_theme_constant_override("separation", 14)
	sl_center.add_child(sl_vb)

	_signal_lost_title = Label.new()
	_signal_lost_title.text = "NO SIGNAL — BATARYA TÜKENDİ"
	_signal_lost_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_signal_lost_title.add_theme_font_size_override("font_size", 28)
	_signal_lost_title.add_theme_color_override("font_color", CockpitTheme.RED_BRIGHT)
	sl_vb.add_child(_signal_lost_title)

	_signal_lost_desc = Label.new()
	_signal_lost_desc.text = "Bağlantı kesildi."
	_signal_lost_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_signal_lost_desc.add_theme_font_size_override("font_size", 14)
	_signal_lost_desc.add_theme_color_override("font_color", CockpitTheme.TEXT_SECONDARY)
	sl_vb.add_child(_signal_lost_desc)

	var sl_btns := HBoxContainer.new()
	sl_btns.alignment = BoxContainer.ALIGNMENT_CENTER
	sl_btns.add_theme_constant_override("separation", 14)
	sl_vb.add_child(sl_btns)

	_restart_button = Button.new()
	_restart_button.text = "Yeniden Başla"
	_restart_button.custom_minimum_size = Vector2(238, 54)
	_restart_button.add_theme_font_size_override("font_size", 18)
	DiveStyle.action(_restart_button, "green")
	_restart_button.pressed.connect(func(): reset_rov_requested.emit())
	sl_btns.add_child(_restart_button)

	var btn_sl_ws := Button.new()
	btn_sl_ws.text = "Atölyeye Dön"
	btn_sl_ws.add_theme_font_size_override("font_size", 18)
	btn_sl_ws.custom_minimum_size = Vector2(210, 42)
	DiveStyle.action(btn_sl_ws, "slate")
	btn_sl_ws.pressed.connect(func(): return_to_workshop_requested.emit())
	sl_btns.add_child(btn_sl_ws)

	var btn_sl_menu := Button.new()
	btn_sl_menu.text = "Ana Menüye Dön"
	btn_sl_menu.add_theme_font_size_override("font_size", 18)
	btn_sl_menu.custom_minimum_size = Vector2(200, 42)
	DiveStyle.action(btn_sl_menu, "red")
	btn_sl_menu.pressed.connect(func(): menu_requested.emit())
	sl_btns.add_child(btn_sl_menu)

	set_camera_view_mode(CameraViewMode.COCKPIT_FPV_MAIN)
	CockpitTheme.disable_focus_tree(_ui_root)
	_bind_release_focus_signals(_ui_root)


func _draw_ping360_sonar() -> void:
	if _sonar_draw == null:
		return
	var sz: Vector2 = _sonar_draw.size
	var fnt: Font = ThemeDB.fallback_font
	if _bms_sonar_off:
		_sonar_draw.draw_style_box(_sonar_off_style,Rect2(Vector2.ZERO,sz))
		_sonar_draw.draw_string(fnt, Vector2(10, 22), "PING360 SONAR", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, CockpitTheme.TEXT_SECONDARY)
		_sonar_draw.draw_string(fnt, Vector2(10, sz.y * 0.5), "BMS KAPATTI", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, CockpitTheme.RED_BRIGHT)
		_sonar_draw.draw_string(fnt, Vector2(10, sz.y * 0.5 + 18), "Düşük pil yük kesmesi (<%15)", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.TEXT_MUTED)
		return
	var origin := Vector2(sz.x * 0.5, sz.y - 18.0)
	var radius_px: float = minf(sz.x * 0.50, sz.y - 36.0)

	var ring_col := Color(0.56, 0.62, 0.60, 0.72)
	var half_rad: float = deg_to_rad(ROVVehicle.SONAR_HALF_FOV_DEG)
	for frac_r in [0.33, 0.66, 1.0]:
		var rp: float = frac_r * radius_px
		_sonar_draw.draw_arc(origin, rp, -PI * 0.5 - half_rad, -PI * 0.5 + half_rad, 30, ring_col, 1.1)

	_sonar_draw.draw_line(origin, origin + Vector2(sin(-half_rad), -cos(-half_rad)) * radius_px, ring_col, 1.1)
	_sonar_draw.draw_line(origin, origin + Vector2(sin(half_rad), -cos(half_rad)) * radius_px, ring_col, 1.1)

	# Calm daylight marine radar sweep fan
	var sweep_ang: float = lerpf(-half_rad, half_rad, _sonar_sweep_t)
	var trail_ang: float = maxf(-half_rad, sweep_ang - 0.18)
	var fan_pts := PackedVector2Array([
		origin,
		origin + Vector2(sin(trail_ang), -cos(trail_ang)) * radius_px,
		origin + Vector2(sin(sweep_ang), -cos(sweep_ang)) * radius_px,
	])
	_sonar_draw.draw_colored_polygon(fan_pts, Color(0.11, 0.56, 0.36, 0.18))
	_sonar_draw.draw_line(origin, origin + Vector2(sin(sweep_ang), -cos(sweep_ang)) * radius_px, CockpitTheme.GREEN_BRIGHT, 1.8)

	var n: int = _sonar_bins.size()
	for i in range(n):
		var d: float = _sonar_bins[i]
		if d >= _sonar_range_m - 0.35:
			continue
		var frac: float = float(i) / float(max(1, n - 1))
		var ang: float = deg_to_rad(lerpf(-ROVVehicle.SONAR_HALF_FOV_DEG, ROVVehicle.SONAR_HALF_FOV_DEG, frac))
		var r_px: float = (d / _sonar_range_m) * radius_px
		var pt := origin + Vector2(sin(ang), -cos(ang)) * r_px
		var echo_col := CockpitTheme.GREEN_BRIGHT if d > 3.2 else CockpitTheme.RED_BRIGHT
		_sonar_draw.draw_circle(pt, 2.5, echo_col)

	for blip in _sonar_blips:
		var ang_b: float = blip.x
		var r_b: float = (blip.y / _sonar_range_m) * radius_px
		var pt_b := origin + Vector2(sin(ang_b), -cos(ang_b)) * r_b
		_sonar_draw.draw_circle(pt_b, 3.8, CockpitTheme.RED_BRIGHT)
		_sonar_draw.draw_arc(pt_b, 5.5, 0.0, TAU, 12, CockpitTheme.RED_BRIGHT, 1.2)

	_sonar_draw.draw_string(fnt, Vector2(8, 16), "PING360 SONAR (%.0fm)" % _sonar_range_m, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, CockpitTheme.TEXT_PRIMARY)
	_sonar_draw.draw_string(fnt, Vector2(8, 28), "Menzil için tıkla", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, CockpitTheme.TEXT_MUTED)


func _emit_mavlink_toggle(enabled: bool) -> void:
	var txt: String = _mav_addr_edit.text.strip_edges() if _mav_addr_edit != null else "127.0.0.1:14550"
	var parts: PackedStringArray = txt.split(":")
	var host: String = parts[0] if parts.size() >= 1 and not parts[0].is_empty() else "127.0.0.1"
	var port: int = int(parts[1]) if parts.size() >= 2 else 14550
	mavlink_toggled.emit(enabled, host, port)


func _add_slider(parent: Control, title_txt: String, min_v: float, max_v: float, step_v: float, init_v: float, cb: Callable) -> HSlider:
	var box := VBoxContainer.new()
	parent.add_child(box)
	var lbl := Label.new()
	lbl.text = "%s %.2f" % [title_txt, init_v]
	lbl.add_theme_font_size_override("font_size", 11)
	box.add_child(lbl)

	var sl := HSlider.new()
	sl.min_value = min_v
	sl.max_value = max_v
	sl.step = step_v
	sl.value = init_v
	_slider_labels[sl] = {"lbl": lbl, "title": title_txt}
	sl.value_changed.connect(func(v: float):
		lbl.text = "%s %.2f" % [title_txt, v]
		cb.call(v)
	)
	box.add_child(sl)
	return sl
