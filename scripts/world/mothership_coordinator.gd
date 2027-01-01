class_name MothershipCoordinator
extends Node3D

## Faz 5 Surface Mothership + ROV Tandem Operations Coordinator:
##   - Full MothershipOpsStateMachine: STOWED_TRANSIT -> DEPLOYING -> ROV_ACTIVE_TANDEM -> RECOVERING -> STOWED_TRANSIT
##   - Supports ALL ROVLab surface vessels dynamically (Degz Kemi Utras/Jet/Carrier, BlueBoat Katamaran, etc.)
##   - Dynamic ROV stowed mass transfer to USV buoyancy & draft (vessel visibly rises on deploy, settles on recovery)
##   - Live moving-anchor TetherSim coupling + Two-Way Newton's 3rd Law Towing (ROV can drag vessel across open sea!)
##   - Instant [B] Surface Vessel <-> ROV control focus switching & [U] support mode cycling (Serbest / LOITER / USBL Takip)
##   - Floating-Origin shift support for jitter-free multi-kilometer open ocean navigation

const USVConfigScript := preload("res://scripts/core/usv_config.gd")
const USVVehicleScript := preload("res://scripts/physics/usv_vehicle.gd")
const RoverCtrlScript := preload("res://scripts/physics/rover_controller.gd")

enum TandemState {
	STOWED_TRANSIT = 0,
	DEPLOYING = 1,
	ROV_ACTIVE_TANDEM = 2,
	RECOVERING = 3,
}

enum ControlFocus {
	FOCUS_KEMI = 0,
	FOCUS_ROV = 1,
}

enum KemiCamMode {
	CHASE = 0,
	MAST_FPV = 1,
	BOW_FIXED = 2,
	WINCH_DECK = 3,
}

signal state_changed(new_state: int)
signal focus_changed(new_focus: int)
signal toast_message(text: String)
signal rov_recovered_completed(carried_label: String)

const DEPLOY_DURATION_S: float = 1.8
const RECOVER_DURATION_S: float = 1.8
const RECOVER_MAX_HORIZ_M: float = 7.5
const RECOVER_MAX_DEPTH_M: float = 5.5

var state: int = TandemState.STOWED_TRANSIT
var control_focus: int = ControlFocus.FOCUS_KEMI
var kemi_cam_mode: int = KemiCamMode.CHASE
var kemi: RigidBody3D = null
var kemi_chase_cam: Camera3D = null
var kemi_chase_yaw_deg: float = 0.0
var kemi_chase_pitch_deg: float = -12.5
var kemi_chase_dist: float = 2.85
var support_mode: String = "drift" # "drift" | "loiter" | "follow_rov"
var carry_rov_enabled: bool = true # false = Sadece Tekne (ROVsuz — hızlı sürüş & dubalı pist!)
var cable_length_m: float = 50.0
var harbor_service_active: bool = false
var harbor_dock_dist_m: float = 999.0
var _anim_t: float = 0.0

var _usv_cfg = null
var _rov: ROVVehicle = null
var _tether: TetherSim = null
var _world: UnderwaterWorld = null

var _anim_start_pos: Vector3 = Vector3.ZERO
var _anim_start_basis: Basis = Basis.IDENTITY
var _pending_carried_label: String = ""
var _sim_time_cache: float = 0.0
var _wave_amp_cache: float = 0.22
var _chase_cam_initialized: bool = false
var _chase_cam_base_pos: Vector3 = Vector3.ZERO
var _chase_shake_amp: float = 0.0
var _chase_shake_phase: float = 0.0
var _harbor_toast_shown: bool = false
var _rov_saved_col_layer: int = 1
var _rov_saved_col_mask: int = 1
var _rov_col_disabled: bool = false


func setup(
	usv_cfg,
	rov_ref: ROVVehicle,
	tether_ref: TetherSim,
	world_ref: UnderwaterWorld,
	cable_len_m: float
) -> void:
	teardown()

	_usv_cfg = usv_cfg.duplicate_config() if (usv_cfg != null and usv_cfg.has_method("duplicate_config")) else (usv_cfg if usv_cfg != null else USVConfigScript.create_default())
	_rov = rov_ref
	_tether = tether_ref
	_world = world_ref

	support_mode = _normalize_support_mode(str(_usv_cfg.support_mode) if _usv_cfg != null else "drift")
	carry_rov_enabled = bool(_usv_cfg.carry_rov_enabled) if (_usv_cfg != null and _usv_cfg.get("carry_rov_enabled") != null) else true
	cable_length_m = clampf(cable_len_m, 15.0, 500.0)
	state = TandemState.STOWED_TRANSIT
	control_focus = ControlFocus.FOCUS_KEMI
	kemi_cam_mode = KemiCamMode.CHASE
	kemi_chase_dist = clampf(float(_usv_cfg.length_m) * 1.95, 2.35, 3.45) if _usv_cfg != null else 2.85
	harbor_service_active = false
	harbor_dock_dist_m = 999.0
	_harbor_toast_shown = false
	_chase_shake_amp = 0.0
	_chase_shake_phase = 0.0
	_anim_t = 0.0
	_pending_carried_label = ""
	_chase_cam_initialized = false

	# Instantiate surface support vessel via preloaded USVVehicle
	kemi = USVVehicleScript.new()
	kemi.name = "USVMothership"
	kemi.config = _usv_cfg
	add_child(kemi)
	kemi.rebuild_from_config(_usv_cfg)
	kemi.reset_pose(Vector3(0.0, 0.05, 0.0), 0.0)
	kemi.pilot_control_active = true
	kemi.external_tether_force = Vector3.ZERO
	kemi.external_tether_drag_active = false
	kemi.recovery_beacon_active = false
	kemi.winch_anim_speed = 0.0
	if kemi.controller != null:
		kemi.controller.armed = true
		kemi.controller.set_mode(RoverCtrlScript.Mode.MANUAL, kemi.global_position)

	# Create smooth external chase camera
	kemi_chase_cam = Camera3D.new()
	kemi_chase_cam.name = "KemiChaseCamera"
	kemi_chase_cam.near = 0.05
	kemi_chase_cam.far = 900.0
	kemi_chase_cam.fov = 52.0
	add_child(kemi_chase_cam)
	_snap_chase_cam()

	# Lock ROV cleanly in stern cradle in STOWED_TRANSIT (or hide & offload mass in Solo-Boat mode!)
	if _rov != null and is_instance_valid(_rov):
		kemi.add_collision_exception_with(_rov)
		_rov.add_collision_exception_with(kemi)
		_set_rov_collision_enabled(false)
		_rov.freeze = true
		_rov.physics_active = false
		_rov.linear_velocity = Vector3.ZERO
		_rov.angular_velocity = Vector3.ZERO
		_rov.external_tether_force = Vector3.ZERO
		_rov.global_transform = kemi.get_cradle_world_transform()
		if carry_rov_enabled:
			_rov.visible = true
			var rov_mass_kg: float = _get_rov_dry_mass_kg()
			kemi.set_stowed_rov_mass(rov_mass_kg)
		else:
			_rov.visible = false
			kemi.set_stowed_rov_mass(0.0)
	if kemi.has_method("set_cradle_straps_visible"):
		kemi.call("set_cradle_straps_visible", carry_rov_enabled)
	if kemi.has_method("set_dvl_enabled") and _usv_cfg != null:
		kemi.call("set_dvl_enabled", bool(_usv_cfg.has_dvl))
	if kemi.has_method("set_sonar_enabled") and _usv_cfg != null:
		kemi.call("set_sonar_enabled", bool(_usv_cfg.has_sonar))

	# Disable tether while stowed on deck
	if _tether != null and is_instance_valid(_tether):
		_tether.moving_anchor_enabled = true
		_tether.max_tether_length = cable_length_m
		_tether.tether_enabled = false
		_tether.visible = false
		_tether.last_anchor_pull_force = Vector3.ZERO
		_tether.is_dragging_anchor = false

	state_changed.emit(state)
	focus_changed.emit(control_focus)


func get_vessel_short_name() -> String:
	if kemi != null and is_instance_valid(kemi) and kemi.config != null:
		var sn: String = str(kemi.config.short_name)
		if not sn.is_empty():
			return sn
	if _usv_cfg != null:
		var sn2: String = str(_usv_cfg.short_name)
		if not sn2.is_empty():
			return sn2
	return "Su Üstü Bot"


func get_vessel_display_name() -> String:
	if kemi != null and is_instance_valid(kemi) and kemi.config != null:
		var dn: String = str(kemi.config.display_name)
		if not dn.is_empty():
			return dn
	if _usv_cfg != null:
		var dn2: String = str(_usv_cfg.display_name)
		if not dn2.is_empty():
			return dn2
	return "Su Üstü Ana Tekne"


func get_support_mode_label(mode_str: String = "") -> String:
	var m: String = support_mode if mode_str.is_empty() else mode_str
	match m:
		"loiter":
			return "GPS LOITER"
		"follow_rov":
			return "USBL ROV Takip"
		_:
			return "Serbest / Sürüklenebilir"


func get_kemi_cam_name() -> String:
	match kemi_cam_mode:
		KemiCamMode.MAST_FPV:
			return "Direk FPV"
		KemiCamMode.BOW_FIXED:
			return "Burun Sabit"
		KemiCamMode.WINCH_DECK:
			return "Kıç Vinç"
		_:
			return "Dış Takip"


func request_deploy_rov() -> bool:
	if not carry_rov_enabled:
		toast_message.emit("🚤 Sadece Tekne modu aktif (ROV taşınmıyor) — Atölyeden ROV yükünü açabilirsiniz!")
		_play_audio_chirp(360.0, 0.12)
		return false
	if state != TandemState.STOWED_TRANSIT:
		return false
	if kemi == null or not is_instance_valid(kemi) or _rov == null or not is_instance_valid(_rov):
		return false

	state = TandemState.DEPLOYING
	_anim_t = 0.0
	_anim_start_pos = _rov.global_position
	_anim_start_basis = _rov.global_transform.basis
	_rov.freeze = true
	_rov.physics_active = false
	_rov.linear_velocity = Vector3.ZERO
	_rov.angular_velocity = Vector3.ZERO

	# Hold vessel steady during winch drop & spin stern winch drum
	kemi.pilot_control_active = false
	kemi.pilot_throttle = 0.0
	kemi.pilot_steer = 0.0
	kemi.winch_anim_speed = 6.5
	kemi.recovery_beacon_active = false
	if kemi.has_method("set_cradle_straps_visible"):
		kemi.call("set_cradle_straps_visible", false)
	if kemi.controller != null:
		kemi.controller.clear_guided_target()
		kemi.controller.set_mode(RoverCtrlScript.Mode.LOITER, kemi.global_position)

	# Enable moving-anchor umbilical immediately so operator sees cable unspooling
	if _tether != null and is_instance_valid(_tether):
		_tether.moving_anchor_enabled = true
		_tether.max_tether_length = cable_length_m
		_tether.slack_length = minf(6.0, cable_length_m)
		var t_on: bool = (_tether.physics_mode != TetherSim.PhysicsMode.OFF) and (not TetherSim.TETHER_SUSPENDED)
		_tether.tether_enabled = t_on
		_tether.visible = t_on
		_tether.reset_chain(kemi.get_tether_winch_world(), _rov.get_tether_lug_world())

	_play_audio_chirp(620.0, 0.22)
	state_changed.emit(state)
	toast_message.emit("▼ %s: ROV vinç ile denize indiriliyor..." % get_vessel_short_name())
	if _wave_amp_cache >= 0.52:
		toast_message.emit("🌊 Yüksek Dalga (%.2f m) — İndirme sırasında DVL/LOITER önerilir!" % _wave_amp_cache)
	return true


func request_recover_rov(force_winch: bool = false) -> bool:
	if state != TandemState.ROV_ACTIVE_TANDEM:
		return false
	if kemi == null or not is_instance_valid(kemi) or _rov == null or not is_instance_valid(_rov):
		return false

	var r_pos: Vector3 = _rov.global_position
	var k_pos: Vector3 = kemi.global_position
	var horiz_d: float = Vector2(r_pos.x - k_pos.x, r_pos.z - k_pos.z).length()
	var depth_m: float = maxf(0.0, -r_pos.y)
	var dist_3d: float = r_pos.distance_to(k_pos)

	if not force_winch and (horiz_d > RECOVER_MAX_HORIZ_M or depth_m > RECOVER_MAX_DEPTH_M):
		kemi.recovery_beacon_active = true
		_play_audio_chirp(390.0, 0.14)
		toast_message.emit(
			"%s — yaklaşın (< %.1f m yatay, < %.1f m derinlik) — şu an %.1f m | [G] tekrar basın"
			% [get_vessel_short_name(), RECOVER_MAX_HORIZ_M, RECOVER_MAX_DEPTH_M, dist_3d]
		)
		return false

	# Capture any carried sample label before stowing onto vessel deck
	_pending_carried_label = ""
	if _rov.grabbed_item != null and is_instance_valid(_rov.grabbed_item):
		_pending_carried_label = str(_rov.grabbed_item.get_meta("label", "Numune"))

	state = TandemState.RECOVERING
	_anim_t = 0.0
	_anim_start_pos = _rov.global_position
	_anim_start_basis = _rov.global_transform.basis

	_set_rov_collision_enabled(false)
	_rov.freeze = true
	_rov.physics_active = false
	_rov.linear_velocity = Vector3.ZERO
	_rov.angular_velocity = Vector3.ZERO
	_rov.external_tether_force = Vector3.ZERO

	kemi.pilot_control_active = false
	kemi.pilot_throttle = 0.0
	kemi.pilot_steer = 0.0
	kemi.external_tether_force = Vector3.ZERO
	kemi.external_tether_drag_active = false
	kemi.winch_anim_speed = -7.5
	kemi.recovery_beacon_active = true
	if kemi.controller != null:
		kemi.controller.set_mode(RoverCtrlScript.Mode.HOLD, kemi.global_position)

	_play_audio_chirp(760.0, 0.22)
	state_changed.emit(state)
	toast_message.emit("▲ %s: ROV vinç ile güverteye çekiliyor..." % get_vessel_short_name())
	return true


func toggle_control_focus() -> void:
	if state != TandemState.ROV_ACTIVE_TANDEM:
		return
	if kemi == null or not is_instance_valid(kemi) or _rov == null or not is_instance_valid(_rov):
		return

	if control_focus == ControlFocus.FOCUS_ROV:
		control_focus = ControlFocus.FOCUS_KEMI
		# Safely hold ROV underwater in DEPTH_HOLD while operator drives surface vessel
		_rov.pilot_surge = 0.0
		_rov.pilot_sway = 0.0
		_rov.pilot_heave = 0.0
		_rov.pilot_pitch = 0.0
		_rov.pilot_yaw = 0.0
		_rov.pilot_roll = 0.0
		var rov_euler: Vector3 = _rov.global_transform.basis.get_euler(EULER_ORDER_YXZ)
		_rov.controller.set_mode(
			FlightController.Mode.DEPTH_HOLD,
			maxf(0.4, -_rov.global_position.y),
			rov_euler.y,
			_rov.global_position,
			maxf(0.8, _rov.altimeter_m)
		)
		# Give manual helm control back to surface vessel
		kemi.pilot_control_active = true
		if kemi.controller != null:
			if kemi.controller.mode in [RoverCtrlScript.Mode.HOLD, RoverCtrlScript.Mode.LOITER, RoverCtrlScript.Mode.FOLLOW_ROV]:
				kemi.controller.set_mode(RoverCtrlScript.Mode.MANUAL, kemi.global_position)
		_play_audio_chirp(860.0, 0.11)
		focus_changed.emit(control_focus)
		toast_message.emit("⇄ Kontrol: %s (ROV su altında DEPTH HOLD'da bekliyor)" % get_vessel_short_name())
	else:
		control_focus = ControlFocus.FOCUS_ROV
		kemi.pilot_control_active = false
		kemi.pilot_throttle = 0.0
		kemi.pilot_steer = 0.0
		_apply_support_mode_to_vessel()
		_play_audio_chirp(980.0, 0.11)
		focus_changed.emit(control_focus)
		toast_message.emit("⇄ Kontrol: ROV Sualtı (%s: %s)" % [get_vessel_short_name(), get_support_mode_label()])


func cycle_support_mode() -> String:
	match support_mode:
		"drift":
			support_mode = "loiter"
		"loiter":
			support_mode = "follow_rov"
		_:
			support_mode = "drift"

	if _usv_cfg != null:
		_usv_cfg.support_mode = support_mode
	if kemi != null and is_instance_valid(kemi) and kemi.config != null:
		kemi.config.support_mode = support_mode
		if state == TandemState.ROV_ACTIVE_TANDEM and control_focus == ControlFocus.FOCUS_ROV:
			_apply_support_mode_to_vessel()

	_play_audio_chirp(740.0, 0.09)
	toast_message.emit("⚓ %s Destek Modu: %s" % [get_vessel_short_name(), get_support_mode_label()])
	return support_mode


func cycle_kemi_camera() -> int:
	var has_bow: bool = (kemi != null and is_instance_valid(kemi) and kemi.get_bow_camera() != null)
	match kemi_cam_mode:
		KemiCamMode.CHASE:
			kemi_cam_mode = KemiCamMode.MAST_FPV
		KemiCamMode.MAST_FPV:
			kemi_cam_mode = KemiCamMode.BOW_FIXED if has_bow else KemiCamMode.WINCH_DECK
		KemiCamMode.BOW_FIXED:
			kemi_cam_mode = KemiCamMode.WINCH_DECK
		_:
			kemi_cam_mode = KemiCamMode.CHASE
	_play_audio_chirp(820.0, 0.07)
	return kemi_cam_mode


func command_guided_waypoint(world_pos: Vector3) -> bool:
	if kemi == null or not is_instance_valid(kemi) or kemi.controller == null:
		return false
	var target := Vector3(world_pos.x, 0.0, world_pos.z)
	kemi.controller.set_guided_target(target)
	var dist_m: int = int(roundf(kemi.controller.get_guided_distance_m(kemi.global_position)))
	_play_audio_chirp(880.0, 0.10)
	toast_message.emit("🧭 Otopilot Rota: (%.0f, %.0f) — %d m (Varışta LOITER)" % [target.x, target.z, dist_m])
	return true


func cancel_guided_waypoint() -> void:
	if kemi == null or not is_instance_valid(kemi) or kemi.controller == null:
		return
	kemi.controller.clear_guided_target()
	if state == TandemState.ROV_ACTIVE_TANDEM and control_focus == ControlFocus.FOCUS_ROV:
		_apply_support_mode_to_vessel()
	else:
		kemi.controller.set_mode(RoverCtrlScript.Mode.MANUAL, kemi.global_position)
	_play_audio_chirp(560.0, 0.08)
	toast_message.emit("🧭 Otopilot rotası iptal edildi")


func step_harbor_service(delta: float, in_zone: bool, dist_m: float) -> Dictionary:
	harbor_service_active = in_zone
	harbor_dock_dist_m = maxf(0.0, dist_m)
	var res: Dictionary = {
		"in_zone": in_zone,
		"dist_m": harbor_dock_dist_m,
		"vessel_battery_pct": float(kemi.battery_percent) if (kemi != null and is_instance_valid(kemi)) else 100.0,
		"hull_integrity_pct": float(kemi.hull_integrity_pct) if (kemi != null and is_instance_valid(kemi)) else 100.0,
		"rov_battery_pct": float(_rov.battery_percent) if (_rov != null and is_instance_valid(_rov)) else 100.0,
		"servicing": false,
	}
	if in_zone:
		if not _harbor_toast_shown:
			_harbor_toast_shown = true
			_play_audio_chirp(1040.0, 0.14)
			toast_message.emit("⚓ Ana Liman Servis İskelesi — Hızlı Şarj & Gövde Bakımı Aktif")
		if kemi != null and is_instance_valid(kemi) and kemi.has_method("recharge_and_repair"):
			var svc: Dictionary = kemi.call("recharge_and_repair", delta) as Dictionary
			res["vessel_battery_pct"] = float(svc.get("battery_percent", kemi.battery_percent))
			res["hull_integrity_pct"] = float(svc.get("hull_integrity_pct", kemi.hull_integrity_pct))
			res["servicing"] = true
		if state == TandemState.STOWED_TRANSIT and carry_rov_enabled and _rov != null and is_instance_valid(_rov):
			var prev_rbat: float = _rov.battery_percent
			_rov.battery_percent = minf(100.0, _rov.battery_percent + 22.0 * maxf(0.0, delta))
			if _rov.battery_percent > prev_rbat:
				_rov.battery_dead = false
				if _rov.config != null:
					var cap_mah: float = maxf(1000.0, _rov.config.battery_capacity_ah * 1000.0)
					_rov.battery_mah_used = cap_mah * clampf(1.0 - _rov.battery_percent * 0.01, 0.0, 1.0)
			res["rov_battery_pct"] = _rov.battery_percent
	elif dist_m > 20.0:
		_harbor_toast_shown = false
	return res


func set_kemi_mode(mode_id: int) -> void:
	if kemi == null or not is_instance_valid(kemi) or kemi.controller == null:
		return
	kemi.controller.set_mode(mode_id, kemi.global_position)
	_play_audio_chirp(720.0 + float(mode_id) * 24.0, 0.08)


func toggle_kemi_lights() -> bool:
	if kemi == null or not is_instance_valid(kemi):
		return false
	kemi.set_leds_enabled(not kemi.leds_enabled)
	_play_audio_chirp(920.0 if kemi.leds_enabled else 520.0, 0.08)
	return kemi.leds_enabled


func set_cable_length_m(len_m: float) -> void:
	cable_length_m = clampf(len_m, 15.0, 500.0)
	if _tether != null and is_instance_valid(_tether):
		_tether.max_tether_length = cable_length_m
		if _tether.slack_length > cable_length_m:
			_tether.slack_length = cable_length_m


func step_physics(delta: float, sim_time: float, base_current: Vector3, wave_amp: float) -> void:
	_sim_time_cache = sim_time
	_wave_amp_cache = wave_amp
	if kemi == null or not is_instance_valid(kemi):
		return

	# 1) Feed live ocean environment to surface vessel
	kemi.wave_time_s = sim_time
	kemi.wave_amplitude_m = wave_amp
	if _world != null and is_instance_valid(_world):
		kemi.water_density = _world.get_water_density_kg_m3()
		kemi.surface_current_world = _world.sample_fluid_velocity(kemi.global_position, base_current)
	else:
		kemi.water_density = 1025.0
		kemi.surface_current_world = base_current

	# Real dynamic wind from WeatherTimeSystem when available, otherwise Beaufort-consistent breeze
	var wt_wind := Vector3.ZERO
	if _world != null and is_instance_valid(_world) and _world.has_method("get_wind_world"):
		wt_wind = _world.call("get_wind_world") as Vector3
	if wt_wind.length_squared() > 0.01:
		kemi.wind_world = wt_wind
	else:
		var wind_spd: float = clampf((wave_amp - 0.08) * 9.0, 0.0, 12.0)
		var cur_h := Vector3(base_current.x, 0.0, base_current.z)
		var wind_dir: Vector3 = cur_h.normalized() if cur_h.length_squared() > 1e-4 else Vector3(0.707, 0.0, 0.707)
		kemi.wind_world = wind_dir * wind_spd

	if _rov != null and is_instance_valid(_rov):
		kemi.tracked_rov_pos_world = _rov.global_position

	_check_guided_arrival()

	# Keep stern cradle locking straps synced with stowed ROV state
	if kemi.has_method("set_cradle_straps_visible"):
		kemi.call("set_cradle_straps_visible", state == TandemState.STOWED_TRANSIT and carry_rov_enabled)

	# 2) Tandem State Machine physical stepping
	match state:
		TandemState.STOWED_TRANSIT:
			kemi.external_tether_force = Vector3.ZERO
			kemi.external_tether_drag_active = false
			kemi.winch_anim_speed = 0.0
			if _rov != null and is_instance_valid(_rov):
				_rov.freeze = true
				_rov.physics_active = false
				_rov.linear_velocity = Vector3.ZERO
				_rov.angular_velocity = Vector3.ZERO
				_rov.global_transform = kemi.get_cradle_world_transform()

		TandemState.DEPLOYING:
			_anim_t += delta
			var frac: float = clampf(_anim_t / DEPLOY_DURATION_S, 0.0, 1.0)
			var s: float = frac * frac * (3.0 - 2.0 * frac)
			var cradle_xf: Transform3D = kemi.get_cradle_world_transform()
			var drop_pos: Vector3 = _compute_deploy_target_world()
			var level_basis: Basis = _compute_vessel_yaw_basis()
			if _rov != null and is_instance_valid(_rov):
				_rov.freeze = true
				_rov.physics_active = false
				_rov.global_position = cradle_xf.origin.lerp(drop_pos, s)
				_rov.global_transform.basis = cradle_xf.basis.orthonormalized().slerp(level_basis, s)
			# Offload ROV weight into water progressively so vessel visibly rises out of water
			var mass_frac: float = clampf(1.0 - (frac - 0.30) / 0.45, 0.0, 1.0)
			kemi.set_stowed_rov_mass(_get_rov_dry_mass_kg() * mass_frac)
			kemi.external_tether_force = Vector3.ZERO
			kemi.external_tether_drag_active = false
			kemi.winch_anim_speed = 6.5
			if _tether != null and is_instance_valid(_tether):
				_tether.set_dynamic_anchor(kemi.get_tether_winch_world(), kemi.linear_velocity)
			if frac >= 1.0:
				_finish_deploy(drop_pos, level_basis)

		TandemState.ROV_ACTIVE_TANDEM:
			kemi.winch_anim_speed = 2.0 if (_tether != null and _tether.is_dragging_anchor) else 0.0
			if _tether != null and is_instance_valid(_tether):
				_tether.set_dynamic_anchor(kemi.get_tether_winch_world(), kemi.linear_velocity)
				kemi.external_tether_force = _tether.last_anchor_pull_force
				kemi.external_tether_drag_active = _tether.is_dragging_anchor
			else:
				kemi.external_tether_force = Vector3.ZERO
				kemi.external_tether_drag_active = false

			# Light up green stern beacon automatically when ROV returns near surface for pickup
			if _rov != null and is_instance_valid(_rov):
				var h_d: float = Vector2(_rov.global_position.x - kemi.global_position.x, _rov.global_position.z - kemi.global_position.z).length()
				var dep: float = maxf(0.0, -_rov.global_position.y)
				if h_d <= RECOVER_MAX_HORIZ_M and dep <= RECOVER_MAX_DEPTH_M:
					kemi.recovery_beacon_active = true

		TandemState.RECOVERING:
			_anim_t += delta
			var frac: float = clampf(_anim_t / RECOVER_DURATION_S, 0.0, 1.0)
			var s: float = frac * frac * (3.0 - 2.0 * frac)
			var cradle_xf: Transform3D = kemi.get_cradle_world_transform()
			if _rov != null and is_instance_valid(_rov):
				_rov.freeze = true
				_rov.physics_active = false
				_rov.global_position = _anim_start_pos.lerp(cradle_xf.origin, s)
				_rov.global_transform.basis = _anim_start_basis.orthonormalized().slerp(cradle_xf.basis.orthonormalized(), s)
			# Gradually restore ROV mass onto vessel hull as winch lifts it clear of the water
			var mass_in_frac: float = clampf((frac - 0.40) / 0.50, 0.0, 1.0)
			kemi.set_stowed_rov_mass(_get_rov_dry_mass_kg() * mass_in_frac)
			kemi.external_tether_force = Vector3.ZERO
			kemi.external_tether_drag_active = false
			kemi.winch_anim_speed = -7.5
			if _tether != null and is_instance_valid(_tether):
				_tether.set_dynamic_anchor(kemi.get_tether_winch_world(), kemi.linear_velocity)
			if frac >= 1.0:
				_finish_recover()


func step_visuals(
	delta: float,
	pilot_throttle: float,
	pilot_steer: float,
	pan_cmd: float,
	tilt_cmd: float,
	menu_blocking: bool
) -> void:
	if kemi == null or not is_instance_valid(kemi):
		return

	var allow_pilot: bool = (control_focus == ControlFocus.FOCUS_KEMI) and (not menu_blocking) and (state == TandemState.STOWED_TRANSIT or state == TandemState.ROV_ACTIVE_TANDEM)
	if allow_pilot:
		kemi.pilot_control_active = true
		kemi.pilot_throttle = clampf(pilot_throttle, -1.0, 1.0)
		kemi.pilot_steer = clampf(pilot_steer, -1.0, 1.0)
		if absf(pan_cmd) > 0.001 or absf(tilt_cmd) > 0.001:
			kemi.adjust_mast_pan_tilt(pan_cmd * 80.0 * delta, tilt_cmd * 55.0 * delta)
	else:
		kemi.pilot_control_active = false
		kemi.pilot_throttle = 0.0
		kemi.pilot_steer = 0.0

	_check_guided_arrival()
	_update_chase_cam(delta)


func _check_guided_arrival() -> void:
	if kemi != null and is_instance_valid(kemi) and kemi.controller != null and kemi.controller.guided_just_arrived:
		kemi.controller.guided_just_arrived = false
		_play_audio_chirp(1020.0, 0.14)
		toast_message.emit("⚓ Hedef noktaya varıldı — LOITER konum tutma aktif!")


func get_active_kemi_camera() -> Camera3D:
	if kemi != null and is_instance_valid(kemi):
		if kemi_cam_mode == KemiCamMode.MAST_FPV:
			var mc: Camera3D = kemi.get_mast_fpv_camera()
			if mc != null and is_instance_valid(mc):
				return mc
		elif kemi_cam_mode == KemiCamMode.BOW_FIXED:
			var bc: Camera3D = kemi.get_bow_camera()
			if bc != null and is_instance_valid(bc):
				return bc
		elif kemi_cam_mode == KemiCamMode.WINCH_DECK:
			var wc: Camera3D = kemi.get_winch_camera() if kemi.has_method("get_winch_camera") else null
			if wc != null and is_instance_valid(wc):
				return wc
	return kemi_chase_cam


func apply_floating_origin_shift(shift_xz: Vector3) -> void:
	apply_origin_shift(shift_xz)


func apply_origin_shift(shift_xz: Vector3) -> void:
	var sxz := Vector3(shift_xz.x, 0.0, shift_xz.z)
	if sxz.length_squared() < 1e-10:
		return
	_anim_start_pos -= sxz
	if kemi != null and is_instance_valid(kemi):
		kemi.global_position -= sxz
		kemi.home_pos_world -= sxz
		kemi.tracked_rov_pos_world -= sxz
		if kemi.controller != null:
			kemi.controller.loiter_pos -= sxz
			kemi.controller.guided_target -= sxz
		if kemi._surface_fx != null and is_instance_valid(kemi._surface_fx):
			for pt in kemi._surface_fx._trail:
				if pt is Dictionary and pt.has("center"):
					pt["center"] = (pt["center"] as Vector3) - sxz
	if kemi_chase_cam != null and is_instance_valid(kemi_chase_cam):
		kemi_chase_cam.global_position -= sxz
		_chase_cam_base_pos -= sxz


func get_tandem_telemetry(rov: ROVVehicle = null, tether: TetherSim = null) -> Dictionary:
	return get_hud_state(rov, tether)


func get_hud_state(rov: ROVVehicle, tether: TetherSim) -> Dictionary:
	var use_rov: ROVVehicle = rov if (rov != null and is_instance_valid(rov)) else _rov
	var use_tether: TetherSim = tether if (tether != null and is_instance_valid(tether)) else _tether

	var v_tel: Dictionary = kemi.get_telemetry() if (kemi != null and is_instance_valid(kemi)) else {}
	var v_pos: Vector3 = kemi.global_position if (kemi != null and is_instance_valid(kemi)) else Vector3.ZERO
	var v_draft_m: float = float(v_tel.get("draft_m", 0.12))
	var seabed_y: float = UnderwaterWorld.get_seabed_height(v_pos.x, v_pos.z)
	var depth_under_keel: float = maxf(0.0, -seabed_y - v_draft_m)

	var r_pos: Vector3 = use_rov.global_position if (use_rov != null and is_instance_valid(use_rov)) else v_pos
	var r_depth: float = maxf(0.0, -r_pos.y)
	var r_horiz_d: float = Vector2(r_pos.x - v_pos.x, r_pos.z - v_pos.z).length()
	var r_dist_3d: float = r_pos.distance_to(v_pos)
	var can_recover_now: bool = (state == TandemState.ROV_ACTIVE_TANDEM) and (r_horiz_d <= RECOVER_MAX_HORIZ_M) and (r_depth <= RECOVER_MAX_DEPTH_M)

	var tether_dist: float = r_dist_3d
	if kemi != null and is_instance_valid(kemi) and use_rov != null and is_instance_valid(use_rov):
		tether_dist = kemi.get_tether_winch_world().distance_to(use_rov.get_tether_lug_world())
	var t_deployed: float = use_tether.slack_length if (use_tether != null and is_instance_valid(use_tether)) else 0.0
	var t_tension: float = use_tether.last_tension_ratio if (use_tether != null and is_instance_valid(use_tether)) else 0.0
	var t_drag: bool = use_tether.is_dragging_anchor if (use_tether != null and is_instance_valid(use_tether)) else false
	var t_pull: Vector3 = use_tether.last_anchor_pull_force if (use_tether != null and is_instance_valid(use_tether)) else Vector3.ZERO

	var bat_pct: float = float(v_tel.get("battery_percent", 100.0))
	var bat_v: float = lerpf(19.2, 25.0, clampf(bat_pct * 0.01, 0.0, 1.0))

	var anim_dur: float = DEPLOY_DURATION_S if state == TandemState.DEPLOYING else RECOVER_DURATION_S
	var anim_prog: float = clampf(_anim_t / maxf(0.01, anim_dur), 0.0, 1.0) if (state == TandemState.DEPLOYING or state == TandemState.RECOVERING) else 0.0

	var state_names := ["GÜVERTEDE SEYİR", "İNİŞ", "ROV SUALTI", "GERİ ALIM"]
	return {
		"state": state,
		"state_name": state_names[clampi(state, 0, state_names.size() - 1)],
		"control_focus": control_focus,
		"kemi_cam_mode": kemi_cam_mode,
		"kemi_cam_name": get_kemi_cam_name(),
		"support_mode": support_mode,
		"support_mode_label": get_support_mode_label(),
		"cable_length_m": cable_length_m,
		"anim_progress": anim_prog,
		"vessel_variant_id": str(v_tel.get("variant_id", "")),
		"vessel_display_name": get_vessel_display_name(),
		"vessel_short_name": get_vessel_short_name(),
		"vessel_pos": v_pos,
		"vessel_speed_mps": float(v_tel.get("speed_mps", 0.0)),
		"vessel_speed_knots": float(v_tel.get("speed_knots", 0.0)),
		"vessel_heading_deg": float(v_tel.get("heading_deg", 0.0)),
		"vessel_cog_deg": float(v_tel.get("cog_deg", 0.0)),
		"vessel_draft_m": v_draft_m,
		"vessel_draft_cm": v_draft_m * 100.0,
		"vessel_froude": float(v_tel.get("froude", 0.0)),
		"vessel_battery_pct": bat_pct,
		"vessel_battery_v": bat_v,
		"vessel_mode": int(v_tel.get("mode", 0)),
		"vessel_mode_name": str(v_tel.get("mode_name", "MANUAL")),
		"vessel_lights_on": bool(v_tel.get("leds_enabled", false)),
		"propulsion_type": str(v_tel.get("propulsion_type", "")),
		"pitch_deg": float(v_tel.get("pitch_deg", 0.0)),
		"roll_deg": float(v_tel.get("roll_deg", 0.0)),
		"throttle_pct": float(v_tel.get("throttle_pct", 0.0)),
		"nozzle_or_rudder_deg": float(v_tel.get("nozzle_or_rudder_deg", 0.0)),
		"wind_mps": float(v_tel.get("wind_mps", 0.0)),
		"wind_dir_deg": float(v_tel.get("wind_dir_deg", 0.0)),
		"hull_integrity_pct": float(v_tel.get("hull_integrity_pct", 100.0)),
		"guided_active": bool(v_tel.get("guided_active", false)),
		"guided_target": v_tel.get("guided_target", Vector3.ZERO),
		"guided_dist_m": float(v_tel.get("guided_dist_m", 0.0)),
		"harbor_service_active": harbor_service_active,
		"harbor_dock_dist_m": snappedf(harbor_dock_dist_m, 0.1),
		"carry_rov_enabled": carry_rov_enabled,
		"has_dvl": bool(v_tel.get("has_dvl", true)),
		"dvl_enabled": bool(v_tel.get("dvl_enabled", true)),
		"dvl_hold_active": bool(v_tel.get("dvl_hold_active", false)),
		"has_sonar": bool(v_tel.get("has_sonar", true)),
		"sonar_enabled": bool(v_tel.get("sonar_enabled", true)),
		"drift_speed_mps": float(v_tel.get("drift_speed_mps", 0.0)),
		"mast_pan_deg": float(v_tel.get("mast_pan_deg", 0.0)),
		"mast_tilt_deg": float(v_tel.get("mast_tilt_deg", -6.0)),
		"has_bow_camera": bool(v_tel.get("has_bow_camera", false)),
		"recovery_beacon_active": bool(kemi.recovery_beacon_active) if (kemi != null and is_instance_valid(kemi)) else false,
		"stowed_rov_mass_kg": float(v_tel.get("stowed_rov_mass_kg", 0.0)),
		"depth_under_keel_m": depth_under_keel,
		"rov_pos": r_pos,
		"rov_depth_m": r_depth,
		"rov_horiz_dist_m": r_horiz_d,
		"rov_dist_3d_m": r_dist_3d,
		"can_recover_now": can_recover_now,
		"tether_dist_m": tether_dist,
		"tether_deployed_m": t_deployed,
		"tether_tension_ratio": t_tension,
		"is_dragging_anchor": t_drag,
		"anchor_pull_force": t_pull,
		"anchor_pull_n": t_pull.length(),
	}


func teardown() -> void:
	if _tether != null and is_instance_valid(_tether):
		_tether.moving_anchor_enabled = false
		_tether.last_anchor_pull_force = Vector3.ZERO
		_tether.is_dragging_anchor = false
		_tether.anchor_velocity = Vector3.ZERO

	if _rov != null and is_instance_valid(_rov):
		if kemi != null and is_instance_valid(kemi):
			kemi.remove_collision_exception_with(_rov)
			_rov.remove_collision_exception_with(kemi)
		_set_rov_collision_enabled(true)
		_rov.visible = true
		_rov.freeze = false
		_rov.physics_active = true

	if kemi != null and is_instance_valid(kemi):
		if kemi.get_parent() == self:
			remove_child(kemi)
		kemi.queue_free()
	kemi = null

	if kemi_chase_cam != null and is_instance_valid(kemi_chase_cam):
		if kemi_chase_cam.get_parent() == self:
			remove_child(kemi_chase_cam)
		kemi_chase_cam.queue_free()
	kemi_chase_cam = null

	state = TandemState.STOWED_TRANSIT
	control_focus = ControlFocus.FOCUS_KEMI
	kemi_cam_mode = KemiCamMode.CHASE
	harbor_service_active = false
	harbor_dock_dist_m = 999.0
	_harbor_toast_shown = false
	_chase_shake_amp = 0.0
	_chase_shake_phase = 0.0
	_anim_t = 0.0
	_pending_carried_label = ""
	_chase_cam_initialized = false
	_rov = null
	_tether = null
	_world = null


func _finish_deploy(drop_pos: Vector3, level_basis: Basis) -> void:
	if kemi == null or not is_instance_valid(kemi) or _rov == null or not is_instance_valid(_rov):
		return

	kemi.set_stowed_rov_mass(0.0)
	kemi.winch_anim_speed = 0.0
	kemi.external_tether_force = Vector3.ZERO
	kemi.external_tether_drag_active = false
	if kemi.has_method("set_cradle_straps_visible"):
		kemi.call("set_cradle_straps_visible", false)

	_rov.global_transform = Transform3D(level_basis, drop_pos)
	_rov.linear_velocity = Vector3.ZERO
	_rov.angular_velocity = Vector3.ZERO
	_set_rov_collision_enabled(true)
	_rov.freeze = false
	_rov.physics_active = true
	_rov.controller.armed = true
	var yaw_rad: float = level_basis.get_euler(EULER_ORDER_YXZ).y
	_rov.controller.set_mode(
		FlightController.Mode.DEPTH_HOLD,
		1.8,
		yaw_rad,
		drop_pos,
		maxf(1.0, _rov.altimeter_m)
	)
	_rov.controller.target_depth_m = 1.8

	if _tether != null and is_instance_valid(_tether):
		_tether.moving_anchor_enabled = true
		_tether.max_tether_length = cable_length_m
		_tether.slack_length = minf(6.0, cable_length_m)
		var t_on: bool = (_tether.physics_mode != TetherSim.PhysicsMode.OFF) and (not TetherSim.TETHER_SUSPENDED)
		_tether.tether_enabled = t_on
		_tether.visible = t_on
		_tether.reset_chain(kemi.get_tether_winch_world(), _rov.get_tether_lug_world())

	state = TandemState.ROV_ACTIVE_TANDEM
	control_focus = ControlFocus.FOCUS_ROV
	kemi.pilot_control_active = false
	kemi.pilot_throttle = 0.0
	kemi.pilot_steer = 0.0
	_apply_support_mode_to_vessel()

	_play_audio_chirp(980.0, 0.16)
	state_changed.emit(state)
	focus_changed.emit(control_focus)
	toast_message.emit(
		"✔ ROV suya indi (%.0f m kablo) — %s: %s | [B] Su Üstü ↔ ROV"
		% [cable_length_m, get_vessel_short_name(), get_support_mode_label()]
	)


func _finish_recover() -> void:
	if kemi == null or not is_instance_valid(kemi) or _rov == null or not is_instance_valid(_rov):
		return

	var carried_lbl: String = _pending_carried_label
	_pending_carried_label = ""

	# Lock ROV safely into stern cradle & restore stowed hull mass
	_set_rov_collision_enabled(false)
	_rov.freeze = true
	_rov.physics_active = false
	_rov.linear_velocity = Vector3.ZERO
	_rov.angular_velocity = Vector3.ZERO
	_rov.external_tether_force = Vector3.ZERO
	_rov.global_transform = kemi.get_cradle_world_transform()
	kemi.set_stowed_rov_mass(_get_rov_dry_mass_kg())
	kemi.winch_anim_speed = 0.0
	kemi.recovery_beacon_active = false
	kemi.external_tether_force = Vector3.ZERO
	kemi.external_tether_drag_active = false
	if kemi.has_method("set_cradle_straps_visible"):
		kemi.call("set_cradle_straps_visible", carry_rov_enabled)

	# Recharge ROV battery & clear minor wear on board the mothership
	_rov.battery_percent = 100.0
	_rov.battery_mah_used = 0.0
	_rov.battery_dead = false
	_rov.bms_tier = 0
	if _rov.config != null:
		_rov.battery_voltage = _rov.config.battery_voltage_nominal
	_rov.hull_health_pct = 100.0
	_rov.hull_warning_timer = 0.0
	if _rov.damage != null:
		_rov.damage.dome_scratch_level = 0.0
		_rov.damage.leak_detected = false
		_rov.damage.leak_water_kg = 0.0
		_rov.damage.pressure_warning_active = false
	_rov.rearm_after_recovery()

	# Stow tether while ROV is on deck
	if _tether != null and is_instance_valid(_tether):
		_tether.tether_enabled = false
		_tether.visible = false
		_tether.last_anchor_pull_force = Vector3.ZERO
		_tether.is_dragging_anchor = false

	state = TandemState.STOWED_TRANSIT
	control_focus = ControlFocus.FOCUS_KEMI
	kemi.pilot_control_active = true
	if kemi.controller != null:
		kemi.controller.set_mode(RoverCtrlScript.Mode.MANUAL, kemi.global_position)

	_play_audio_chirp(1140.0, 0.18)
	state_changed.emit(state)
	focus_changed.emit(control_focus)
	rov_recovered_completed.emit(carried_lbl)
	if not carried_lbl.is_empty():
		toast_message.emit("✔ %s: ROV ve '%s' güverteye alındı — ROV bataryası şarj edildi!" % [get_vessel_short_name(), carried_lbl])
	else:
		toast_message.emit("✔ %s: ROV kızağa kilitlendi — batarya ve sistemler yenilendi!" % get_vessel_short_name())


func _apply_support_mode_to_vessel() -> void:
	if kemi == null or not is_instance_valid(kemi) or kemi.controller == null:
		return
	kemi.controller.set_support_mode(support_mode, kemi.global_position)


func _compute_vessel_yaw_basis() -> Basis:
	if kemi == null or not is_instance_valid(kemi):
		return Basis.IDENTITY
	var fwd_h := Vector3(-kemi.global_transform.basis.z.x, 0.0, -kemi.global_transform.basis.z.z)
	if fwd_h.length_squared() < 1e-5:
		return Basis.IDENTITY
	return Basis.looking_at(fwd_h.normalized(), Vector3.UP)


func _compute_deploy_target_world() -> Vector3:
	if kemi == null or not is_instance_valid(kemi):
		return Vector3(0.0, -1.9, 0.65)
	var yaw_b: Basis = _compute_vessel_yaw_basis()
	var aft_world: Vector3 = yaw_b * Vector3(0.0, 0.0, 0.65)
	var target: Vector3 = kemi.global_position + Vector3(aft_world.x, -1.9, aft_world.z)
	var safe_floor: float = UnderwaterWorld.get_seabed_height(target.x, target.z) + 1.25
	if target.y < safe_floor:
		target.y = safe_floor
	return target


func _get_rov_dry_mass_kg() -> float:
	if _rov != null and is_instance_valid(_rov) and _rov.config != null:
		return maxf(1.0, float(_rov.config.dry_mass_kg))
	return 11.5


func _set_rov_collision_enabled(enabled: bool) -> void:
	if _rov == null or not is_instance_valid(_rov):
		return
	if not enabled:
		if not _rov_col_disabled:
			_rov_saved_col_layer = _rov.collision_layer
			_rov_saved_col_mask = _rov.collision_mask
			_rov.collision_layer = 0
			_rov.collision_mask = 0
			_rov_col_disabled = true
	else:
		if _rov_col_disabled:
			_rov.collision_layer = _rov_saved_col_layer
			_rov.collision_mask = _rov_saved_col_mask
			_rov_col_disabled = false


func _compute_chase_cam_look_pt() -> Vector3:
	var yaw_b: Basis = _compute_vessel_yaw_basis()
	return kemi.global_position + Vector3(0.0, 0.24, 0.0) + yaw_b * Vector3(0.0, 0.0, -0.42)


func _snap_chase_cam() -> void:
	if kemi == null or not is_instance_valid(kemi) or kemi_chase_cam == null or not is_instance_valid(kemi_chase_cam):
		return
	var target_pos: Vector3 = _compute_chase_cam_target_pos()
	_chase_cam_base_pos = target_pos
	kemi_chase_cam.global_position = target_pos
	kemi_chase_cam.fov = 52.0
	var look_pt: Vector3 = _compute_chase_cam_look_pt()
	if target_pos.distance_to(look_pt) > 0.1:
		kemi_chase_cam.look_at(look_pt, Vector3.UP)
	_chase_cam_initialized = true


func _update_chase_cam(delta: float) -> void:
	if kemi == null or not is_instance_valid(kemi) or kemi_chase_cam == null or not is_instance_valid(kemi_chase_cam):
		return
	var target_pos: Vector3 = _compute_chase_cam_target_pos()
	if not _chase_cam_initialized:
		_chase_cam_base_pos = target_pos
		_chase_cam_initialized = true
	else:
		var smooth: float = clampf(1.0 - exp(-delta * 7.5), 0.0, 1.0)
		_chase_cam_base_pos = _chase_cam_base_pos.lerp(target_pos, smooth)

	# Speed-reactive dynamic FOV (52 deg at rest -> 65 deg at ~8.5 m/s planing speed)
	var target_fov: float = lerpf(52.0, 65.0, clampf(kemi.speed_mps / 8.5, 0.0, 1.0))
	kemi_chase_cam.fov = lerpf(kemi_chase_cam.fov, target_fov, clampf(delta * 4.5, 0.0, 1.0))

	# Subtle damped wave-slam micro-shake (<= 0.07 m, decays smoothly over ~0.35 s)
	if kemi.last_slam_intensity > 0.20:
		var inject: float = clampf((kemi.last_slam_intensity - 0.16) * 0.085, 0.0, 0.07)
		_chase_shake_amp = maxf(_chase_shake_amp, inject)
	var shake_y: float = 0.0
	var shake_roll_rad: float = 0.0
	if _chase_shake_amp > 0.0008:
		_chase_shake_phase += delta * 36.0
		shake_y = sin(_chase_shake_phase) * _chase_shake_amp
		shake_roll_rad = deg_to_rad(sin(_chase_shake_phase * 0.72) * _chase_shake_amp * 14.0)
		_chase_shake_amp *= exp(-delta * 8.5)
		if _chase_shake_amp < 0.0008:
			_chase_shake_amp = 0.0

	kemi_chase_cam.global_position = _chase_cam_base_pos + Vector3(0.0, shake_y, 0.0)
	var look_pt: Vector3 = _compute_chase_cam_look_pt()
	if kemi_chase_cam.global_position.distance_to(look_pt) > 0.1:
		kemi_chase_cam.look_at(look_pt, Vector3.UP)
		if absf(shake_roll_rad) > 1e-4:
			kemi_chase_cam.rotate_object_local(Vector3.BACK, shake_roll_rad)


func _compute_chase_cam_target_pos() -> Vector3:
	var yaw_b: Basis = _compute_vessel_yaw_basis()
	var orbit_b: Basis = yaw_b * Basis(Vector3.UP, deg_to_rad(kemi_chase_yaw_deg)) * Basis(Vector3.RIGHT, deg_to_rad(kemi_chase_pitch_deg))
	var dist_c: float = clampf(kemi_chase_dist, 1.25, 10.0)
	var desired: Vector3 = kemi.global_position + Vector3(0.0, 0.26, 0.0) + orbit_b * Vector3(0.0, 0.0, dist_c)
	var wave_y: float = UnderwaterWorld.get_wave_height(desired.x, desired.z, _sim_time_cache, _wave_amp_cache) if _wave_amp_cache > 0.002 else 0.0
	desired.y = maxf(desired.y, wave_y + 0.44)
	return desired


func _play_audio_chirp(freq_hz: float, dur_s: float) -> void:
	var aud: Node = get_node_or_null("/root/ROVAudio")
	if aud == null and is_inside_tree():
		var arr: Array[Node] = get_tree().get_nodes_in_group("rov_audio")
		if not arr.is_empty():
			aud = arr[0]
	if aud != null and aud.has_method("play_chirp"):
		aud.call("play_chirp", freq_hz, dur_s)


static func _normalize_support_mode(m: String) -> String:
	if m == "loiter" or m == "follow_rov":
		return m
	return "drift"
