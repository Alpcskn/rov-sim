class_name USVVehicle
extends RigidBody3D

## Complete 6-DoF Surface Vessel (USV / İDA) RigidBody3D for ROVLab.
## Integrates USVConfig, WaterplaneBuoyancySolver, USVPropulsion, RoverController,
## DegzKemiModel / BlueBoatModel, SurfaceFX (Kelvin wake + rooster tail), and USVAudio.
##
## Coordinate convention: -Z forward (bow), +Z aft (stern), +Y up, +X starboard.

const USVConfigScript := preload("res://scripts/core/usv_config.gd")
const BuoyancyScript := preload("res://scripts/physics/waterplane_buoyancy.gd")
const PropulsionScript := preload("res://scripts/physics/usv_propulsion.gd")
const RoverCtrlScript := preload("res://scripts/physics/rover_controller.gd")
const KemiModelScript := preload("res://scripts/models/degz_kemi_model.gd")
const BlueBoatModelScript := preload("res://scripts/models/blueboat_model.gd")
const SurfaceFXScript := preload("res://scripts/world/surface_fx.gd")
const USVAudioScript := preload("res://scripts/audio/usv_audio.gd")

var config = null
var controller = null
var buoyancy_solver = null
var propulsion = null

var physics_active: bool = true
var pilot_throttle: float = 0.0
var pilot_steer: float = 0.0
var pilot_control_active: bool = true

var external_tether_force: Vector3 = Vector3.ZERO
var external_tether_drag_active: bool = false

var wave_time_s: float = 0.0
var wave_amplitude_m: float = 0.28
var water_density: float = 1025.0
var surface_current_world: Vector3 = Vector3.ZERO
var wind_world: Vector3 = Vector3.ZERO

var home_pos_world: Vector3 = Vector3.ZERO
var tracked_rov_pos_world: Vector3 = Vector3.ZERO

var mast_pan_deg: float = 0.0
var mast_tilt_deg: float = -6.0
var horizon_stabilize: bool = true
var leds_enabled: bool = false
var dvl_enabled: bool = true
var sonar_enabled: bool = true
var dvl_hold_active: bool = false
var drift_speed_mps: float = 0.0
var winch_anim_speed: float = 0.0
var recovery_beacon_active: bool = false

var battery_percent: float = 100.0
var hull_integrity_pct: float = 100.0
var speed_mps: float = 0.0
var speed_knots: float = 0.0
var heading_deg: float = 0.0
var course_over_ground_deg: float = 0.0
var draft_m: float = 0.0
var froude_number: float = 0.0

var env_night_factor: float = 0.0
var env_sun_color: Color = Color(1.0, 0.96, 0.90)
var env_rain_01: float = 0.0
var env_near_harbor_01: float = 0.0

var stowed_rov_mass_kg: float = 0.0
var last_power_w: float = 22.0
var last_cmd_throttle: float = 0.0
var last_cmd_steer: float = 0.0
var last_port_cmd: float = 0.0
var last_stbd_cmd: float = 0.0
var last_nozzle_deg: float = 0.0
var last_bucket_frac: float = 0.0
var last_ventilation: bool = false
var last_rooster_intensity: float = 0.0
var last_slam_intensity: float = 0.0
var last_submerged_fraction: float = 0.0
var last_mode_name: String = "MANUAL"

# Internal nodes & model refs
var _visual_root: Node3D = null
var _model_root: Node3D = null
var _collision_shape: CollisionShape3D = null
var _surface_fx = null
var _surface_fx_has_12_args: bool = false
var _usv_audio = null

var _mast_pan_node: Node3D = null
var _mast_tilt_node: Node3D = null
var _mast_cam: Camera3D = null
var _bow_cam: Camera3D = null
var _bow_cam_pod: Node3D = null
var _winch_cam: Camera3D = null
var _cradle_straps: Node3D = null
var _cradle_straps_visible: bool = true
var _prop_nodes: Array[Node3D] = []
var _nozzle_node: Node3D = null
var _bucket_node: Node3D = null
var _led_lights: Array[Light3D] = []
var _led_bar_mat: StandardMaterial3D = null
var _winch_drum: Node3D = null
var _recovery_beacon_nodes: Array[Node3D] = []
var _recovery_beacon_mat: StandardMaterial3D = null
var _cradle_anchor: Node3D = null
var _winch_anchor: Node3D = null
var _beacon_clock: float = 0.0
var _led_level: float = 0.0
var _slam_wear_cooldown: float = 0.0


func _init() -> void:
	controller = RoverCtrlScript.new()
	buoyancy_solver = BuoyancyScript.new()
	propulsion = PropulsionScript.new()
	gravity_scale = 1.0
	can_sleep = false
	linear_damp = 0.0
	angular_damp = 0.0
	collision_layer = 4
	collision_mask = 1


func _ready() -> void:
	add_to_group("usv_vehicle")
	_ensure_child_containers()
	if config == null:
		rebuild_from_config(USVConfigScript.create_by_variant("kemi_utras"))
	elif _model_root == null:
		rebuild_from_config(config)


func _ensure_child_containers() -> void:
	if _visual_root == null:
		_visual_root = Node3D.new()
		_visual_root.name = "VisualRoot"
		add_child(_visual_root)

	if _collision_shape == null:
		_collision_shape = CollisionShape3D.new()
		_collision_shape.name = "HullCollisionShape"
		add_child(_collision_shape)

	if _surface_fx == null:
		_surface_fx = SurfaceFXScript.new()
		_surface_fx.name = "SurfaceFX"
		add_child(_surface_fx)
		_detect_surface_fx_signature()

	if _usv_audio == null:
		_usv_audio = USVAudioScript.new()
		_usv_audio.name = "USVAudio"
		add_child(_usv_audio)


func _detect_surface_fx_signature() -> void:
	_surface_fx_has_12_args = false
	if _surface_fx == null or not is_instance_valid(_surface_fx):
		return
	for m in _surface_fx.get_method_list():
		if str(m.get("name", "")) == "update_fx":
			var args_arr: Array = m.get("args", []) as Array
			_surface_fx_has_12_args = (args_arr.size() >= 12)
			break


func rebuild_from_config(cfg) -> void:
	_ensure_child_containers()
	config = cfg if cfg != null else USVConfigScript.create_by_variant("kemi_utras")

	# Remove previous visual vessel model cleanly
	if _model_root != null and is_instance_valid(_model_root):
		_visual_root.remove_child(_model_root)
		_model_root.queue_free()
		_model_root = null

	var built: Dictionary
	if str(config.hull_type) == "catamaran" or str(config.variant_id) == "blueboat":
		built = BlueBoatModelScript.build_vessel(config)
	else:
		built = KemiModelScript.build_vessel(config)

	_model_root = built.get("root") as Node3D
	if _model_root != null:
		_visual_root.add_child(_model_root)

	_mast_pan_node = built.get("mast_pan_node") as Node3D
	_mast_tilt_node = built.get("mast_tilt_node") as Node3D
	_mast_cam = built.get("mast_cam") as Camera3D
	_bow_cam = built.get("bow_cam") as Camera3D
	_bow_cam_pod = built.get("bow_cam_pod") as Node3D
	_winch_cam = built.get("winch_cam") as Camera3D
	_cradle_straps = built.get("cradle_straps") as Node3D
	set_cradle_straps_visible(_cradle_straps_visible)
	_prop_nodes.clear()
	for pn in (built.get("prop_nodes", []) as Array):
		if pn is Node3D:
			_prop_nodes.append(pn as Node3D)
	_nozzle_node = built.get("nozzle_node") as Node3D
	_bucket_node = built.get("bucket_node") as Node3D
	_led_lights.clear()
	for ll in (built.get("led_lights", []) as Array):
		if ll is Light3D:
			_led_lights.append(ll as Light3D)
	_led_bar_mat = built.get("led_bar_mat") as StandardMaterial3D
	_winch_drum = built.get("winch_drum") as Node3D
	_recovery_beacon_nodes.clear()
	for rb in (built.get("recovery_beacon_nodes", []) as Array):
		if rb is Node3D:
			_recovery_beacon_nodes.append(rb as Node3D)
	_recovery_beacon_mat = built.get("recovery_beacon_mat") as StandardMaterial3D
	_cradle_anchor = built.get("cradle_anchor") as Node3D
	_winch_anchor = built.get("winch_anchor") as Node3D

	# Clean BoxShape3D hull collider (layer 4, mask 1 -> collides with world/buoys, never stowed ROV)
	collision_layer = 4
	collision_mask = 1
	var box := BoxShape3D.new()
	box.size = Vector3(float(config.beam_m), 0.34, float(config.length_m))
	_collision_shape.shape = box
	_collision_shape.position = Vector3(0.0, 0.02, 0.0)

	# Configure mass, realistic rotational inertia & physics solvers
	_apply_mass_and_inertia()
	buoyancy_solver.configure(config)
	propulsion.reset()
	set_leds_enabled(leds_enabled)
	_update_mast_gimbal()


func _apply_mass_and_inertia() -> void:
	if config == null:
		return
	var total_m: float = maxf(2.0, float(config.dry_mass_kg) + maxf(0.0, stowed_rov_mass_kg))
	mass = total_m
	var L: float = float(config.length_m)
	var B: float = float(config.beam_m)
	var H: float = minf(0.45, float(config.height_m))
	# Principal moments of inertia (kg*m^2) including modest added inertia for realistic wave pitch/roll feel
	var ix: float = total_m * (L * L + H * H) / 12.0 * 1.25
	var iy: float = total_m * (L * L + B * B) / 12.0 * 1.25
	var iz: float = total_m * (B * B + H * H) / 12.0 * (1.45 if str(config.hull_type) != "monohull" else 1.35)
	inertia = Vector3(maxf(0.4, ix), maxf(0.4, iy), maxf(0.35, iz))


func set_stowed_rov_mass(mass_kg: float) -> void:
	stowed_rov_mass_kg = maxf(0.0, mass_kg)
	_apply_mass_and_inertia()


func reset_pose(pos: Vector3, yaw_deg: float = 0.0) -> void:
	global_position = pos
	global_rotation = Vector3(0.0, deg_to_rad(yaw_deg), 0.0)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	home_pos_world = pos
	if controller != null:
		controller.loiter_pos = pos
		controller.loiter_pos_set = true
		controller.clear_guided_target()
	if propulsion != null:
		propulsion.reset()
	if _surface_fx != null and is_instance_valid(_surface_fx):
		_surface_fx.clear_wake()
	_update_mast_gimbal()


func get_tether_winch_world() -> Vector3:
	if _winch_anchor != null and is_instance_valid(_winch_anchor):
		return _winch_anchor.global_position
	var loc: Vector3 = Vector3(0.0, 0.24, 0.56)
	if config != null and config.rov_carrier_bay is Dictionary:
		loc = config.rov_carrier_bay.get("winch_local", loc) as Vector3
	return global_transform * loc


func get_cradle_world_transform() -> Transform3D:
	if _cradle_anchor != null and is_instance_valid(_cradle_anchor):
		return _cradle_anchor.global_transform
	var loc: Vector3 = Vector3(0.0, 0.15, 0.46)
	if config != null and config.rov_carrier_bay is Dictionary:
		loc = config.rov_carrier_bay.get("cradle_local", loc) as Vector3
	return global_transform * Transform3D(Basis.IDENTITY, loc)


func get_mast_fpv_camera() -> Camera3D:
	return _mast_cam


func get_bow_camera() -> Camera3D:
	if config != null and not bool(config.has_bow_camera):
		return null
	return _bow_cam


func get_winch_camera() -> Camera3D:
	return _winch_cam


func set_cradle_straps_visible(vis: bool) -> void:
	_cradle_straps_visible = vis
	if _cradle_straps != null and is_instance_valid(_cradle_straps):
		_cradle_straps.visible = vis


func set_environment_state(night_factor: float, sun_color: Color, rain_01: float, near_harbor_01: float) -> void:
	env_night_factor = clampf(night_factor, 0.0, 1.0)
	env_sun_color = sun_color
	env_rain_01 = clampf(rain_01, 0.0, 1.0)
	env_near_harbor_01 = clampf(near_harbor_01, 0.0, 1.0)


func get_usv_audio() -> Node:
	return _usv_audio


func trigger_thunder(delay_s: float = 1.4, intensity: float = 1.0) -> void:
	if _usv_audio != null and is_instance_valid(_usv_audio) and _usv_audio.has_method("trigger_thunder"):
		_usv_audio.call("trigger_thunder", delay_s, intensity)


func trigger_buoy_splash(intensity: float = 0.85) -> void:
	var inten: float = clampf(intensity, 0.0, 1.0)
	if inten >= 0.35:
		hull_integrity_pct = maxf(25.0, hull_integrity_pct - inten * 0.45)
	if _usv_audio != null and is_instance_valid(_usv_audio) and _usv_audio.has_method("trigger_buoy_splash"):
		_usv_audio.call("trigger_buoy_splash", inten)


func recharge_and_repair(delta: float, charge_rate_pct_per_s: float = 18.0, repair_rate_pct_per_s: float = 25.0) -> Dictionary:
	var dt: float = maxf(0.0, delta)
	var prev_bat: float = battery_percent
	var prev_hull: float = hull_integrity_pct
	battery_percent = minf(100.0, battery_percent + maxf(0.0, charge_rate_pct_per_s) * dt)
	hull_integrity_pct = minf(100.0, hull_integrity_pct + maxf(0.0, repair_rate_pct_per_s) * dt)
	return {
		"battery_percent": battery_percent,
		"hull_integrity_pct": hull_integrity_pct,
		"charged_delta": battery_percent - prev_bat,
		"repaired_delta": hull_integrity_pct - prev_hull,
		"fully_serviced": (battery_percent >= 99.95 and hull_integrity_pct >= 99.95),
	}


func set_bow_camera_installed(installed: bool) -> void:
	if config != null:
		config.has_bow_camera = installed
	if _bow_cam_pod != null and is_instance_valid(_bow_cam_pod):
		_bow_cam_pod.visible = installed


func adjust_mast_pan_tilt(d_pan_deg: float, d_tilt_deg: float) -> void:
	mast_pan_deg = clampf(mast_pan_deg + d_pan_deg, -90.0, 90.0)
	mast_tilt_deg = clampf(mast_tilt_deg + d_tilt_deg, -45.0, 20.0)
	_update_mast_gimbal()


func center_mast_camera() -> void:
	mast_pan_deg = 0.0
	mast_tilt_deg = -6.0
	_update_mast_gimbal()


func set_dvl_enabled(on: bool) -> void:
	dvl_enabled = on
	if not dvl_enabled:
		dvl_hold_active = false


func set_sonar_enabled(on: bool) -> void:
	sonar_enabled = on


func set_leds_enabled(on: bool) -> void:
	leds_enabled = on
	var allow_led: bool = (config == null or bool(config.has_led_bar))
	var eff_on: bool = leds_enabled and allow_led
	if not is_inside_tree() or not physics_active:
		_led_level = 1.0 if eff_on else 0.0
		_apply_led_level(_led_level, eff_on)
	else:
		# Make visible immediately on turn-on and ramp beam energy smoothly in _update_visual_animations
		if eff_on:
			for ll in _led_lights:
				if ll != null and is_instance_valid(ll):
					ll.visible = true


func _apply_led_level(level: float, eff_on: bool) -> void:
	var lv: float = clampf(level, 0.0, 1.0)
	for ll in _led_lights:
		if ll != null and is_instance_valid(ll):
			ll.visible = eff_on or (lv > 0.02)
			if ll is SpotLight3D:
				var sp := ll as SpotLight3D
				sp.light_energy = 11.5 * lv
				sp.spot_range = lerpf(42.0, 68.0, lv)
				sp.spot_angle = 54.0
				sp.spot_attenuation = 1.12
			else:
				ll.light_energy = 11.5 * lv
	if _led_bar_mat != null:
		_led_bar_mat.emission_energy_multiplier = lerpf(0.20, 6.2, lv)


func _physics_process(delta: float) -> void:
	if not physics_active or config == null:
		if _usv_audio != null and is_instance_valid(_usv_audio):
			_usv_audio.set_state(0.0, false, 0.0, 0.0, false, false)
		return

	# 1) Multi-station buoyancy, hull drag, planing & windage
	var hull_res: Dictionary = buoyancy_solver.compute_hull_forces(
		self,
		config,
		stowed_rov_mass_kg,
		wave_time_s,
		wave_amplitude_m,
		water_density,
		surface_current_world,
		wind_world
	)
	apply_central_force(hull_res["force"] as Vector3)
	apply_torque(hull_res["torque"] as Vector3)

	last_submerged_fraction = float(hull_res["submerged_fraction"])
	draft_m = float(hull_res["draft_m"])
	froude_number = float(hull_res["froude"])
	last_slam_intensity = float(hull_res["slam_intensity"])
	var stern_sub: float = float(hull_res["stern_submerged"])

	# Light hull wear on heavy wave slamming
	if _slam_wear_cooldown > 0.0:
		_slam_wear_cooldown = maxf(0.0, _slam_wear_cooldown - delta)
	if last_slam_intensity > 0.65 and _slam_wear_cooldown <= 0.0:
		hull_integrity_pct = maxf(30.0, hull_integrity_pct - last_slam_intensity * 0.40)
		_slam_wear_cooldown = 1.5

	# 2) ArduRover controller (pilot inputs when focused, autonomous support mode otherwise)
	# Manual override safety: significant stick/keyboard input cancels GUIDED autopilot immediately
	if pilot_control_active and controller != null and controller.mode == RoverCtrlScript.Mode.GUIDED:
		if absf(pilot_throttle) > 0.12 or absf(pilot_steer) > 0.25:
			controller.clear_guided_target()
			controller.set_mode(RoverCtrlScript.Mode.MANUAL, global_position)

	var in_thr: float = pilot_throttle if pilot_control_active else 0.0
	var in_str: float = pilot_steer if pilot_control_active else 0.0
	var is_dragged: bool = external_tether_drag_active or (external_tether_force.length_squared() > 4.0)
	var use_dvl: bool = dvl_enabled and (config == null or bool(config.has_dvl))
	var ctrl_res: Dictionary = controller.step_control(
		delta,
		self,
		config,
		in_thr,
		in_str,
		home_pos_world,
		tracked_rov_pos_world,
		is_dragged,
		use_dvl
	)
	var cmd_thr: float = float(ctrl_res["throttle"])
	var cmd_str: float = float(ctrl_res["steer"])
	last_cmd_throttle = cmd_thr
	last_cmd_steer = cmd_str
	last_mode_name = str(ctrl_res["mode_name"])
	dvl_hold_active = bool(ctrl_res.get("dvl_hold_active", false))

	# 3) Propulsion (dual-prop differential vs vectored waterjet + reverse bucket)
	var v_local: Vector3 = global_transform.basis.inverse() * (linear_velocity - surface_current_world)
	var fwd_speed: float = -v_local.z
	var prop_res: Dictionary = propulsion.compute_propulsion(
		delta,
		self,
		config,
		cmd_thr,
		cmd_str,
		stern_sub,
		fwd_speed
	)
	apply_central_force(prop_res["force"] as Vector3)
	apply_torque(prop_res["torque"] as Vector3)

	last_port_cmd = float(prop_res["port_cmd"])
	last_stbd_cmd = float(prop_res["stbd_cmd"])
	last_nozzle_deg = float(prop_res["nozzle_deg"])
	last_bucket_frac = float(prop_res["bucket_frac"])
	last_ventilation = bool(prop_res["ventilation"])
	last_rooster_intensity = float(prop_res["rooster_intensity"])
	last_power_w = float(prop_res["power_w"])

	# 4) External ROV tether pull applied at stern winch offset (realistic pull + weathervane pivot)
	if external_tether_force.length_squared() > 1e-6:
		var winch_off: Vector3 = get_tether_winch_world() - global_position
		var clamped_arm := Vector3(winch_off.x, clampf(winch_off.y, -0.06, 0.08), winch_off.z)
		apply_force(external_tether_force, clamped_arm)

	# 5) Update surface navigation telemetry & battery consumption
	var horiz_v := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	speed_mps = horiz_v.length()
	speed_knots = speed_mps * 1.943844
	var v_ground_local: Vector3 = global_transform.basis.inverse() * horiz_v
	if last_mode_name == "HOLD" or last_mode_name == "LOITER":
		drift_speed_mps = speed_mps
	else:
		drift_speed_mps = absf(v_ground_local.x)

	var fwd_w: Vector3 = -global_transform.basis.z
	heading_deg = fposmod(rad_to_deg(atan2(fwd_w.x, -fwd_w.z)), 360.0)
	if speed_mps > 0.15:
		course_over_ground_deg = fposmod(rad_to_deg(atan2(horiz_v.x, -horiz_v.z)), 360.0)
	else:
		course_over_ground_deg = heading_deg

	var batt_wh: float = maxf(100.0, float(config.battery_wh))
	var wh_used: float = (last_power_w * delta) / 3600.0
	battery_percent = clampf(battery_percent - (wh_used / batt_wh) * 100.0, 0.0, 100.0)

	# 6) Animate 3D moving parts, gimbal, wake FX & procedural audio
	_update_visual_animations(delta)
	_update_mast_gimbal()

	if _surface_fx != null and is_instance_valid(_surface_fx):
		if _surface_fx_has_12_args:
			_surface_fx.update_fx(
				delta,
				self,
				speed_mps,
				wave_time_s,
				wave_amplitude_m,
				last_slam_intensity,
				last_rooster_intensity,
				float(config.beam_m),
				env_night_factor,
				env_sun_color,
				external_tether_drag_active,
				get_tether_winch_world()
			)
		else:
			_surface_fx.update_fx(
				delta,
				self,
				speed_mps,
				wave_time_s,
				wave_amplitude_m,
				last_slam_intensity,
				last_rooster_intensity,
				float(config.beam_m)
			)

	if _usv_audio != null and is_instance_valid(_usv_audio):
		var thr_load: float = maxf(absf(last_port_cmd), absf(last_stbd_cmd))
		var is_jet: bool = (str(config.propulsion_type) == "waterjet" and str(config.variant_id) != "blueboat")
		var wind_spd_a: float = Vector2(wind_world.x, wind_world.z).length()
		if _usv_audio.has_method("set_weather_ambience"):
			_usv_audio.call("set_weather_ambience", wind_spd_a, env_rain_01, env_near_harbor_01)
		if _usv_audio.has_method("set_cavitation"):
			var cav_01: float = 0.0
			if is_jet:
				if last_ventilation:
					cav_01 = clampf(0.45 + thr_load * 0.55, 0.0, 1.0)
				elif thr_load > 0.65:
					cav_01 = clampf((thr_load - 0.65) / 0.35 * 0.45, 0.0, 0.55)
			_usv_audio.call("set_cavitation", cav_01)
		_usv_audio.set_state(thr_load, is_jet, speed_mps, last_slam_intensity, absf(winch_anim_speed) > 0.05, visible)


func _update_visual_animations(delta: float) -> void:
	# Spin dual propellers
	if _prop_nodes.size() >= 2:
		if is_instance_valid(_prop_nodes[0]):
			_prop_nodes[0].rotate_z(last_port_cmd * 34.0 * delta)
		if is_instance_valid(_prop_nodes[1]):
			_prop_nodes[1].rotate_z(-last_stbd_cmd * 34.0 * delta)
	elif _prop_nodes.size() == 1 and is_instance_valid(_prop_nodes[0]):
		_prop_nodes[0].rotate_z(last_port_cmd * 34.0 * delta)

	# Steerable waterjet nozzle (±30 deg Y) & hinged reverse bucket (respects Blender stowed rest pitch)
	if _nozzle_node != null and is_instance_valid(_nozzle_node):
		_nozzle_node.rotation_degrees.y = last_nozzle_deg
	if _bucket_node != null and is_instance_valid(_bucket_node):
		var rest_x: float = float(_bucket_node.get_meta("rest_rot_x_deg", 0.0))
		_bucket_node.rotation_degrees.x = rest_x + last_bucket_frac * 56.0

	# Stern winch drum rotation
	if _winch_drum != null and is_instance_valid(_winch_drum) and absf(winch_anim_speed) > 0.01:
		_winch_drum.rotate_x(winch_anim_speed * delta)

	# Recovery guide beacon pulse
	_beacon_clock += delta
	if _recovery_beacon_mat != null:
		if recovery_beacon_active:
			_recovery_beacon_mat.emission_energy_multiplier = 3.8 + 2.4 * sin(_beacon_clock * 7.5)
		else:
			_recovery_beacon_mat.emission_energy_multiplier = 0.75

	# Smooth bow LED lightbar ramp
	var allow_led: bool = (config == null or bool(config.has_led_bar))
	var eff_on: bool = leds_enabled and allow_led
	var target_lv: float = 1.0 if eff_on else 0.0
	if absf(_led_level - target_lv) > 0.001 or (eff_on and _led_level < 1.0):
		_led_level = lerpf(_led_level, target_lv, clampf(delta * 8.0, 0.0, 1.0))
		if absf(_led_level - target_lv) < 0.008:
			_led_level = target_lv
		_apply_led_level(_led_level, eff_on)


func _update_mast_gimbal() -> void:
	if _mast_pan_node == null or not is_instance_valid(_mast_pan_node):
		return
	var tilt_basis := Basis(Vector3.RIGHT, deg_to_rad(mast_tilt_deg))
	if horizon_stabilize:
		var fwd_h := Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z)
		if fwd_h.length_squared() < 1e-5:
			fwd_h = Vector3(0.0, 0.0, -1.0)
		else:
			fwd_h = fwd_h.normalized()
		var yaw_basis := Basis.looking_at(fwd_h, Vector3.UP)
		var pan_basis := Basis(Vector3.UP, deg_to_rad(-mast_pan_deg))
		var local_pan: Basis = global_transform.basis.inverse() * (yaw_basis * pan_basis)
		_mast_pan_node.transform.basis = local_pan.orthonormalized()
	else:
		_mast_pan_node.transform.basis = Basis(Vector3.UP, deg_to_rad(-mast_pan_deg))

	if _mast_tilt_node != null and is_instance_valid(_mast_tilt_node):
		_mast_tilt_node.transform.basis = tilt_basis


func get_telemetry() -> Dictionary:
	var b: Basis = global_transform.basis
	var pitch_deg: float = rad_to_deg(asin(clampf(-b.z.y, -1.0, 1.0)))
	var roll_deg: float = rad_to_deg(atan2(b.x.y, b.y.y))
	var is_jet: bool = (config != null and str(config.propulsion_type) == "waterjet" and str(config.variant_id) != "blueboat")
	var wind_spd: float = Vector2(wind_world.x, wind_world.z).length()
	var wind_dir_deg: float = fposmod(rad_to_deg(atan2(wind_world.x, -wind_world.z)), 360.0) if wind_spd > 0.05 else 0.0
	var g_active: bool = bool(controller.guided_active) if controller != null else false
	var g_target: Vector3 = controller.guided_target if controller != null else Vector3.ZERO
	var g_dist: float = snappedf(controller.get_guided_distance_m(global_position), 0.1) if (controller != null and g_active) else 0.0
	return {
		"variant_id": str(config.variant_id) if config != null else "",
		"display_name": str(config.display_name) if config != null else "",
		"short_name": str(config.short_name) if config != null else "",
		"hull_type": str(config.hull_type) if config != null else "",
		"propulsion_type": str(config.propulsion_type) if config != null else "",
		"speed_mps": speed_mps,
		"speed_knots": speed_knots,
		"heading_deg": heading_deg,
		"cog_deg": course_over_ground_deg,
		"pitch_deg": pitch_deg,
		"roll_deg": roll_deg,
		"draft_m": draft_m,
		"froude": froude_number,
		"submerged_fraction": last_submerged_fraction,
		"slam_intensity": last_slam_intensity,
		"ventilation": last_ventilation,
		"rooster_intensity": last_rooster_intensity,
		"port_cmd": last_port_cmd,
		"stbd_cmd": last_stbd_cmd,
		"nozzle_deg": last_nozzle_deg,
		"bucket_frac": last_bucket_frac,
		"throttle_pct": snappedf(last_cmd_throttle * 100.0, 1.0),
		"nozzle_or_rudder_deg": snappedf(last_nozzle_deg if is_jet else last_cmd_steer * 28.0, 0.5),
		"wind_mps": snappedf(wind_spd, 0.1),
		"wind_dir_deg": snappedf(wind_dir_deg, 1.0),
		"hull_integrity_pct": snappedf(hull_integrity_pct, 0.5),
		"guided_active": g_active,
		"guided_target": g_target,
		"guided_dist_m": g_dist,
		"power_w": last_power_w,
		"battery_percent": battery_percent,
		"mode": int(controller.mode) if controller != null else 0,
		"mode_name": last_mode_name,
		"armed": bool(controller.armed) if controller != null else false,
		"stowed_rov_mass_kg": stowed_rov_mass_kg,
		"total_mass_kg": mass,
		"mast_pan_deg": mast_pan_deg,
		"mast_tilt_deg": mast_tilt_deg,
		"horizon_stabilize": horizon_stabilize,
		"leds_enabled": leds_enabled,
		"has_bow_camera": bool(config.has_bow_camera) if config != null else false,
		"has_dvl": bool(config.has_dvl) if config != null else false,
		"dvl_enabled": dvl_enabled,
		"dvl_hold_active": dvl_hold_active,
		"has_sonar": bool(config.has_sonar) if config != null else false,
		"sonar_enabled": sonar_enabled,
		"drift_speed_mps": drift_speed_mps,
		"payload_role_tr": str(config.payload_role_tr) if config != null else "",
		"rov_carry_score": int(config.rov_carry_score) if config != null else 0,
		"carry_rov_enabled": bool(config.carry_rov_enabled) if config != null else true,
		"support_mode": str(config.support_mode) if config != null else "drift",
		"position": global_position,
		"velocity": linear_velocity,
	}
