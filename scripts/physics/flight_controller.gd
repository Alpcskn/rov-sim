class_name FlightController
extends RefCounted

## ArduSub-inspired underwater ROV flight controller with live tunable PID gains:
##   MANUAL:        Direct pilot 6-DoF commands -> thruster mixer
##   STABILIZE:     Auto-levels/holds Roll & Pitch trim and locks Yaw smoothly
##   DEPTH_HOLD:    STABILIZE + zero-rubber-band PID depth hold with buoyancy & payload feedforward
##   POS_HOLD:      DEPTH_HOLD + DVL horizontal XZ station-keeping against ocean currents
##   ALTITUDE_HOLD: STABILIZE + Terrain-Following constant height above seabed (Altimeter PID)
##   SURFACE:       Station-keeping + smooth controlled ascent to surface (0.05 m)
##   GUIDED:        Autonomous 3D waypoint/reposition navigation from GCS (QGC/Cockpit)
##   AUTO:          Autonomous multi-waypoint mission execution from QGC Mission Plan

enum Mode {
	MANUAL = 0,
	STABILIZE = 1,
	DEPTH_HOLD = 2,
	POS_HOLD = 3,
	ALTITUDE_HOLD = 4,
	SURFACE = 5,
	GUIDED = 6,
	AUTO = 7,
}

const MAX_TARGET_ALTITUDE_M: float = 18.0
const MAX_AUTO_SPEED_MPS: float = 1.6
const HOLD_BRAKE_TIMEOUT_S: float = 0.40
const HOLD_INTEGRAL_CLAMP: float = 0.65
const NAV_INTEGRAL_KI: float = 0.25
const NAV_INTEGRAL_OUT_CLAMP: float = 0.50

var mode: int = Mode.DEPTH_HOLD
var armed: bool = true

var target_depth_m: float = 2.0
var target_altitude_m: float = 1.8
var target_yaw_rad: float = 0.0
var target_pitch_rad: float = 0.0
var target_roll_rad: float = 0.0
var target_pos_xz: Vector2 = Vector2.ZERO
var guided_target_world: Vector3 = Vector3(0.0, -2.0, 0.0)
var guided_target_yaw_rad: float = NAN
var wp_speed_mps: float = MAX_AUTO_SPEED_MPS
var mission_waypoints_world: Array[Vector3] = []
var mission_current_idx: int = 0
var last_reached_wp_idx: int = -1

var _depth_integral: float = 0.0
var _pitch_integral: float = 0.0
var _roll_integral: float = 0.0
var _pos_integral: Vector2 = Vector2.ZERO
var _nav_integral: Vector2 = Vector2.ZERO
var _yaw_locked: bool = false
var _depth_locked: bool = false
var _pos_locked: bool = false
var _depth_brake_timer: float = 0.0
var _pos_brake_timer: float = 0.0
var _guided_target_set: bool = false
var _mission_complete: bool = false
var _alt_filtered: float = 2.0
var _ang_local_filt: Vector3 = Vector3.ZERO


static func get_mode_name(m: int) -> String:
	match m:
		Mode.MANUAL:
			return "MANUEL"
		Mode.STABILIZE:
			return "STABILIZE"
		Mode.DEPTH_HOLD:
			return "DEPTH HOLD"
		Mode.POS_HOLD:
			return "POS HOLD (DVL)"
		Mode.ALTITUDE_HOLD:
			return "ALT HOLD (DİP TAKİP)"
		Mode.SURFACE:
			return "SURFACE (YÜZEY)"
		Mode.GUIDED:
			return "GUIDED (HEDEF)"
		Mode.AUTO:
			return "AUTO (GÖREV)"
		_:
			return "BİLİNMİYOR"


func reset_targets(current_depth_m: float, current_yaw_rad: float, current_pos_world: Vector3 = Vector3.ZERO, current_alt_m: float = 2.0) -> void:
	target_depth_m = maxf(0.0, current_depth_m)
	target_altitude_m = clampf(current_alt_m, 0.45, MAX_TARGET_ALTITUDE_M)
	_alt_filtered = target_altitude_m
	target_yaw_rad = current_yaw_rad
	target_pitch_rad = 0.0
	target_roll_rad = 0.0
	target_pos_xz = Vector2(current_pos_world.x, current_pos_world.z)
	_depth_integral = 0.0
	_pitch_integral = 0.0
	_roll_integral = 0.0
	_pos_integral = Vector2.ZERO
	_nav_integral = Vector2.ZERO
	_ang_local_filt = Vector3.ZERO
	_depth_brake_timer = 0.0
	_pos_brake_timer = 0.0
	_guided_target_set = false
	_yaw_locked = true
	_depth_locked = true
	_pos_locked = true


func is_pos_locked() -> bool:
	return _pos_locked


func is_depth_locked() -> bool:
	return _depth_locked


func is_mission_complete() -> bool:
	return _mission_complete


func set_mode(new_mode: int, current_depth_m: float, current_yaw_rad: float, current_pos_world: Vector3 = Vector3.ZERO, current_alt_m: float = 2.0) -> void:
	var prev_guided_set: bool = _guided_target_set
	var prev_guided_pt: Vector3 = guided_target_world
	mode = clampi(new_mode, Mode.MANUAL, Mode.AUTO)
	reset_targets(current_depth_m, current_yaw_rad, current_pos_world, current_alt_m)
	if mode == Mode.SURFACE:
		target_depth_m = 0.05
		_depth_locked = true
	elif mode == Mode.GUIDED:
		if prev_guided_set:
			guided_target_world = prev_guided_pt
			_guided_target_set = true
		else:
			guided_target_world = Vector3(current_pos_world.x, minf(-0.25, current_pos_world.y), current_pos_world.z)
			_guided_target_set = true


func set_guided_target(world_pos: Vector3, yaw_rad: float = NAN) -> void:
	guided_target_world = Vector3(world_pos.x, minf(-0.15, world_pos.y), world_pos.z)
	guided_target_yaw_rad = yaw_rad
	_guided_target_set = true
	target_depth_m = maxf(0.15, -guided_target_world.y)
	target_pos_xz = Vector2(guided_target_world.x, guided_target_world.z)
	_nav_integral = Vector2.ZERO
	_depth_locked = true
	_pos_locked = true


func set_mission_waypoints(wps: Array[Vector3], reset_index: bool = true) -> void:
	mission_waypoints_world = wps.duplicate()
	_mission_complete = false
	_nav_integral = Vector2.ZERO
	last_reached_wp_idx = -1
	if reset_index:
		mission_current_idx = 0
	elif mission_waypoints_world.is_empty():
		mission_current_idx = 0
	else:
		mission_current_idx = clampi(mission_current_idx, 0, mission_waypoints_world.size() - 1)


func pop_reached_waypoint() -> int:
	var out: int = last_reached_wp_idx
	last_reached_wp_idx = -1
	return out


func adjust_attitude_trim(d_pitch_rad: float, d_roll_rad: float) -> void:
	target_pitch_rad = clampf(target_pitch_rad + d_pitch_rad, deg_to_rad(-42.0), deg_to_rad(42.0))
	target_roll_rad = clampf(target_roll_rad + d_roll_rad, deg_to_rad(-42.0), deg_to_rad(42.0))


func level_attitude_trim() -> void:
	target_pitch_rad = 0.0
	target_roll_rad = 0.0
	_pitch_integral = 0.0
	_roll_integral = 0.0


func compute_control(
	dt: float,
	pilot_surge: float,
	pilot_sway: float,
	pilot_heave: float,
	pilot_pitch: float,
	pilot_yaw: float,
	pilot_roll: float,
	body_basis: Basis,
	angular_vel_world: Vector3,
	linear_vel_world: Vector3,
	current_depth_m: float,
	config: ROVConfig,
	body_pos_world: Vector3 = Vector3.ZERO,
	extra_payload_kg: float = 0.0,
	current_alt_m: float = 5.0,
	can_pitch: bool = true,
	can_roll: bool = true,
	submergence: float = 1.0,
	bow_steering: bool = false
) -> Dictionary:
	if not armed:
		return {"surge": 0.0, "sway": 0.0, "heave": 0.0, "pitch": 0.0, "yaw": 0.0, "roll": 0.0}

	if mode == Mode.MANUAL:
		return {
			"surge": pilot_surge,
			"sway": pilot_sway,
			"heave": pilot_heave,
			"pitch": pilot_pitch * 0.72,
			"yaw": pilot_yaw,
			"roll": pilot_roll * 0.72,
		}

	var gains: Dictionary = config.pid_gains
	var att_p: float = float(gains.get("att_p", 2.15))
	var att_i: float = float(gains.get("att_i", 2.55))
	var att_d: float = float(gains.get("att_d", 0.48))
	if bow_steering:
		# In stern-first flow the tail fins lead the hull. Increase rate damping
		# and reduce the accumulated trim correction as speed builds in reverse.
		var backing := smoothstep(0.0, 1.6, linear_vel_world.dot(body_basis.z))
		att_d *= lerpf(1.0, 2.35, backing)
		att_i *= lerpf(1.0, 0.31, backing)
	var yaw_p: float = float(gains.get("yaw_p", 1.28))
	var yaw_d: float = float(gains.get("yaw_d", 0.44))
	var dep_p: float = float(gains.get("depth_p", 1.38))
	var dep_i: float = float(gains.get("depth_i", 0.42))
	var dep_d: float = float(gains.get("depth_d", 0.92))
	var pos_p: float = float(gains.get("pos_p", 1.18))
	var pos_i: float = float(gains.get("pos_i", 0.44))
	var pos_d: float = float(gains.get("pos_d", 1.06))

	var euler: Vector3 = body_basis.get_euler(EULER_ORDER_YXZ)
	var cur_pitch: float = euler.x
	var cur_yaw: float = euler.y
	var cur_roll: float = euler.z
	var ang_alpha: float = clampf(dt / (0.025 + dt), 0.0, 1.0)
	_ang_local_filt = _ang_local_filt.lerp(body_basis.inverse() * angular_vel_world, ang_alpha)
	var ang_local: Vector3 = _ang_local_filt

	# 1) Roll & Pitch attitude hold + conditional anti-windup Integral (active ONLY if axis has physical authority!)
	if absf(pilot_pitch) > 0.08:
		adjust_attitude_trim(pilot_pitch * deg_to_rad(30.0) * dt, 0.0)
		_pitch_integral = 0.0
	if absf(pilot_roll) > 0.08:
		adjust_attitude_trim(0.0, -pilot_roll * deg_to_rad(30.0) * dt)
		_roll_integral = 0.0

	var pitch_ref := target_pitch_rad
	if bow_steering and mode in [Mode.STABILIZE, Mode.DEPTH_HOLD, Mode.POS_HOLD, Mode.ALTITUDE_HOLD]:
		# Tilt into depth changes at speed, returning to the pilot trim on release.
		var cruise := clampf(-linear_vel_world.dot(body_basis.z) / 3.5, -1.0, 1.0)
		pitch_ref += deg_to_rad(15.0) * pilot_heave * cruise
		if absf(pilot_heave) <= 0.08 and mode == Mode.DEPTH_HOLD:
			# Brake vertical motion with the nose when returning to level flight.
			pitch_ref -= cruise * clampf(linear_vel_world.y * 0.10, -0.10, 0.10)
	var pitch_err: float = _wrap_angle(pitch_ref - cur_pitch)
	var out_pitch: float = 0.0
	if can_pitch:
		var raw_p: float = pitch_err * att_p + _pitch_integral * att_i - ang_local.x * att_d + pilot_pitch * 0.22
		if absf(pilot_pitch) <= 0.08 and (absf(raw_p) < 0.92 or pitch_err * _pitch_integral < 0.0):
			_pitch_integral = clampf(_pitch_integral + pitch_err * dt, -0.85, 0.85)
		out_pitch = clampf(pitch_err * att_p + _pitch_integral * att_i - ang_local.x * att_d + pilot_pitch * 0.22, -1.0, 1.0)
	else:
		_pitch_integral = 0.0

	var roll_err: float = _wrap_angle(target_roll_rad - cur_roll)
	var out_roll: float = 0.0
	if can_roll:
		var raw_r_term: float = roll_err * att_p + _roll_integral * att_i - ang_local.z * att_d
		if absf(pilot_roll) <= 0.08 and (absf(raw_r_term) < 0.92 or roll_err * _roll_integral < 0.0):
			_roll_integral = clampf(_roll_integral + roll_err * dt, -0.85, 0.85)
		out_roll = clampf(-(roll_err * att_p + _roll_integral * att_i - ang_local.z * att_d) + pilot_roll * 0.22, -1.0, 1.0)
	else:
		_roll_integral = 0.0

	var nav_active: bool = (mode == Mode.GUIDED or (mode == Mode.AUTO and not _mission_complete))
	var active_wp: Vector3 = body_pos_world
	var has_active_wp: bool = false
	if mode == Mode.GUIDED:
		if not _guided_target_set:
			guided_target_world = Vector3(body_pos_world.x, minf(-0.25, body_pos_world.y), body_pos_world.z)
			_guided_target_set = true
		active_wp = guided_target_world
		has_active_wp = true
	elif mode == Mode.AUTO and not _mission_complete and mission_current_idx >= 0 and mission_current_idx < mission_waypoints_world.size():
		active_wp = mission_waypoints_world[mission_current_idx]
		has_active_wp = true

	# 2) Smooth ArduSub Closed-Loop Yaw Rate Control + Heading Lock (zero spaceship spin-out!)
	var out_yaw: float = 0.0
	if nav_active and has_active_wp:
		var wp_dx: float = active_wp.x - body_pos_world.x
		var wp_dz: float = active_wp.z - body_pos_world.z
		if wp_dx * wp_dx + wp_dz * wp_dz > 0.35:
			target_yaw_rad = atan2(-wp_dx, -wp_dz)
		elif mode == Mode.GUIDED and not is_nan(guided_target_yaw_rad):
			target_yaw_rad = guided_target_yaw_rad
		_yaw_locked = true
		var nav_yaw_err: float = _wrap_angle(cur_yaw - target_yaw_rad)
		out_yaw = clampf(nav_yaw_err * yaw_p + ang_local.y * yaw_d, -0.68, 0.68)
	elif absf(pilot_yaw) > 0.05:
		_yaw_locked = false
		target_yaw_rad = cur_yaw
		# Target yaw rate capped at ~66 deg/s at 100% gain (~33 deg/s at 50%, ~16.5 deg/s at 25%)
		var des_yaw_rate: float = -pilot_yaw * deg_to_rad(66.0)
		out_yaw = clampf((ang_local.y - des_yaw_rate) * 0.78 + pilot_yaw * 0.18, -0.64, 0.64)
	else:
		if not _yaw_locked:
			if absf(ang_local.y) > 0.14:
				target_yaw_rad = cur_yaw
				out_yaw = clampf(ang_local.y * (yaw_d + 0.10), -0.55, 0.55)
			else:
				target_yaw_rad = cur_yaw
				_yaw_locked = true
		if _yaw_locked:
			var yaw_err: float = _wrap_angle(cur_yaw - target_yaw_rad)
			out_yaw = clampf(yaw_err * yaw_p + ang_local.y * yaw_d, -0.68, 0.68)

	# Thruster-capacity-aware buoyancy + payload feedforward (adapts from M100 micro to T500 heavy!)
	var comp: float = clampf(1.0 - current_depth_m * config.foam_compressibility, 0.86, 1.0)
	var depth_rho: float = config.water_density * clampf(1.0 + current_depth_m * 0.00012, 1.0, 1.025)
	var displaced_mass: float = depth_rho * (config.displaced_volume_liters * 0.001) * comp
	var net_buoy_n: float = (displaced_mass - (config.dry_mass_kg + extra_payload_kg)) * ROVConfig.GRAVITY
	var vert_cap_n: float = maxf(24.0, _compute_vertical_thrust_capacity_n(config) * 0.85)
	var sub_scale: float = clampf(submergence, 0.0, 1.0)
	var ff_heave: float = clampf((-net_buoy_n * sub_scale) / vert_cap_n, -0.80, 0.80)
	var max_dep_i: float = HOLD_INTEGRAL_CLAMP / maxf(0.10, dep_i)
	var max_pos_i: float = HOLD_INTEGRAL_CLAMP / maxf(0.10, pos_i)

	# 3) Vertical control: DEPTH_HOLD / POS_HOLD / SURFACE / GUIDED / AUTO or ALTITUDE_HOLD
	#    with conditional integrator anti-windup (halts I accumulation while saturated!)
	var out_heave: float = pilot_heave
	var vert_auto: bool = (mode == Mode.DEPTH_HOLD or mode == Mode.POS_HOLD or mode == Mode.ALTITUDE_HOLD or mode == Mode.SURFACE or mode == Mode.AUTO or nav_active)
	if mode == Mode.SURFACE:
		target_depth_m = 0.05
		_depth_locked = true
		var surf_err: float = target_depth_m - current_depth_m
		var raw_surf: float = -surf_err * dep_p - _depth_integral * dep_i - linear_vel_world.y * dep_d + ff_heave
		if absf(raw_surf) < 0.82 or (surf_err * _depth_integral < 0.0):
			_depth_integral = clampf(_depth_integral + surf_err * dt, -max_dep_i, max_dep_i)
		out_heave = clampf(-surf_err * dep_p - _depth_integral * dep_i - linear_vel_world.y * dep_d + ff_heave, -0.85, 0.75)
	elif nav_active and has_active_wp:
		target_depth_m = maxf(0.15, -active_wp.y)
		_depth_locked = true
		var nav_d_err: float = target_depth_m - current_depth_m
		var raw_nav_h: float = -nav_d_err * dep_p - _depth_integral * dep_i - linear_vel_world.y * dep_d + ff_heave
		if absf(raw_nav_h) < 0.90 or (nav_d_err * _depth_integral < 0.0):
			_depth_integral = clampf(_depth_integral + nav_d_err * dt, -max_dep_i, max_dep_i)
		out_heave = clampf(-nav_d_err * dep_p - _depth_integral * dep_i - linear_vel_world.y * dep_d + ff_heave, -0.94, 0.94)
	elif mode == Mode.DEPTH_HOLD or mode == Mode.POS_HOLD or mode == Mode.AUTO or nav_active:
		if absf(pilot_heave) > 0.08:
			_depth_locked = false
			_depth_brake_timer = 0.0
			target_depth_m = 0.0 if (pilot_heave > 0.08 and current_depth_m <= 0.20) else maxf(0.0, current_depth_m)
			_depth_integral = 0.0
			out_heave = pilot_heave
		else:
			if not _depth_locked:
				_depth_brake_timer += dt
				if absf(linear_vel_world.y) > 0.16 and _depth_brake_timer < HOLD_BRAKE_TIMEOUT_S:
					target_depth_m = 0.0 if current_depth_m <= 0.12 else maxf(0.0, current_depth_m)
					out_heave = clampf(-linear_vel_world.y * 0.78 + ff_heave, -0.85, 0.85)
				else:
					target_depth_m = 0.0 if current_depth_m <= 0.12 else maxf(0.0, current_depth_m)
					_depth_integral = 0.0
					_depth_brake_timer = 0.0
					_depth_locked = true
			if _depth_locked:
				var depth_err: float = target_depth_m - current_depth_m
				var raw_dh: float = -depth_err * dep_p - _depth_integral * dep_i - linear_vel_world.y * dep_d + ff_heave
				if absf(raw_dh) < 0.90 or (depth_err * _depth_integral < 0.0):
					_depth_integral = clampf(_depth_integral + depth_err * dt, -max_dep_i, max_dep_i)
				out_heave = clampf(-depth_err * dep_p - _depth_integral * dep_i - linear_vel_world.y * dep_d + ff_heave, -0.94, 0.94)
	elif mode == Mode.ALTITUDE_HOLD:
		_alt_filtered = lerpf(_alt_filtered, clampf(current_alt_m, 0.05, 35.0), clampf(dt * 8.0, 0.0, 1.0))
		if absf(pilot_heave) > 0.08:
			target_altitude_m = clampf(target_altitude_m + pilot_heave * 1.8 * dt, 0.45, MAX_TARGET_ALTITUDE_M)
			_depth_integral = 0.0
		var alt_err: float = target_altitude_m - _alt_filtered # > 0 means need to go UP (+Y)
		var raw_ah: float = alt_err * dep_p + _depth_integral * dep_i - linear_vel_world.y * dep_d + ff_heave
		if absf(raw_ah) < 0.88 or (alt_err * _depth_integral < 0.0):
			_depth_integral = clampf(_depth_integral + alt_err * dt, -max_dep_i, max_dep_i)
		out_heave = clampf(alt_err * dep_p + _depth_integral * dep_i - linear_vel_world.y * dep_d + ff_heave, -0.92, 0.92)
		target_depth_m = max(0.2, current_depth_m - alt_err)

	# 4) Horizontal station-keeping / Autonomous navigation + tilted-body vertical heave projection
	var out_surge: float = pilot_surge
	var out_sway: float = pilot_sway
	if vert_auto and absf(out_heave) > 0.001:
		var heave_local: Vector3 = body_basis.inverse() * Vector3(0.0, out_heave, 0.0)
		out_heave = clampf(heave_local.y, -0.95, 0.95)
		if not bow_steering and mode != Mode.POS_HOLD and mode != Mode.SURFACE and mode != Mode.AUTO and not nav_active and absf(pilot_surge) <= 0.08 and absf(pilot_sway) <= 0.08:
			out_surge = clampf(out_surge - heave_local.z, -0.85, 0.85)
			out_sway = clampf(out_sway + heave_local.x, -0.85, 0.85)

	if nav_active and has_active_wp:
		var err_wp_xz := Vector2(active_wp.x - body_pos_world.x, active_wp.z - body_pos_world.z)
		var dist_wp_xz: float = err_wp_xz.length()
		var vel_xz_nav := Vector2(linear_vel_world.x, linear_vel_world.z)
		var spd_cap: float = clampf(wp_speed_mps, 0.2, MAX_AUTO_SPEED_MPS)
		var cruise_spd: float = clampf(dist_wp_xz * 0.80, 0.0, spd_cap)
		var des_vel_xz: Vector2 = err_wp_xz.normalized() * cruise_spd if dist_wp_xz > 0.04 else Vector2.ZERO
		if dist_wp_xz < 3.5:
			var max_nav_i: float = NAV_INTEGRAL_OUT_CLAMP / NAV_INTEGRAL_KI
			_nav_integral = (_nav_integral * maxf(0.0, 1.0 - 0.12 * dt) + err_wp_xz * dt).limit_length(max_nav_i)
		else:
			_nav_integral *= maxf(0.0, 1.0 - 0.6 * dt)
		var nav_cmd_world: Vector2 = err_wp_xz * 0.54 + _nav_integral * NAV_INTEGRAL_KI + (des_vel_xz - vel_xz_nav) * pos_d
		var nav_cmd_local: Vector3 = body_basis.inverse() * Vector3(nav_cmd_world.x, 0.0, nav_cmd_world.y)
		out_sway = clampf(nav_cmd_local.x, -0.95, 0.95)
		out_surge = clampf(-nav_cmd_local.z, -0.95, 0.95)
		if mode == Mode.AUTO and not _mission_complete and body_pos_world.distance_to(active_wp) < 1.25:
			last_reached_wp_idx = mission_current_idx
			_nav_integral = Vector2.ZERO
			if mission_current_idx + 1 < mission_waypoints_world.size():
				mission_current_idx += 1
			else:
				_mission_complete = true
				target_pos_xz = Vector2(active_wp.x, active_wp.z)
				target_depth_m = maxf(0.15, -active_wp.y)
				_pos_locked = true
				_pos_integral = Vector2.ZERO
	elif mode == Mode.POS_HOLD or mode == Mode.SURFACE or mode == Mode.AUTO or nav_active:
		var pos_xz := Vector2(body_pos_world.x, body_pos_world.z)
		var vel_xz := Vector2(linear_vel_world.x, linear_vel_world.z)
		if absf(pilot_surge) > 0.08 or absf(pilot_sway) > 0.08:
			_pos_locked = false
			_pos_brake_timer = 0.0
			target_pos_xz = pos_xz
			_pos_integral = Vector2.ZERO
		else:
			if not _pos_locked:
				_pos_brake_timer += dt
				if vel_xz.length() > 0.22 and _pos_brake_timer < HOLD_BRAKE_TIMEOUT_S:
					target_pos_xz = pos_xz
					var vel_local: Vector3 = body_basis.inverse() * Vector3(vel_xz.x, 0.0, vel_xz.y)
					out_sway = clampf(-vel_local.x * 0.78, -0.65, 0.65)
					out_surge = clampf(vel_local.z * 0.78, -0.65, 0.65)
				else:
					target_pos_xz = pos_xz
					_pos_integral = Vector2.ZERO
					_pos_brake_timer = 0.0
					_pos_locked = true
			if _pos_locked:
				var err_xz: Vector2 = target_pos_xz - pos_xz
				if err_xz.length() > 8.0:
					err_xz = err_xz.normalized() * 8.0
				var raw_cmd_xz: Vector2 = err_xz * pos_p + _pos_integral * pos_i - vel_xz * pos_d
				if raw_cmd_xz.length() < 0.90 or err_xz.dot(_pos_integral) < 0.0:
					_pos_integral = (_pos_integral + err_xz * dt).limit_length(max_pos_i)
				var cmd_world_xz: Vector2 = err_xz * pos_p + _pos_integral * pos_i - vel_xz * pos_d
				var cmd_local: Vector3 = body_basis.inverse() * Vector3(cmd_world_xz.x, 0.0, cmd_world_xz.y)
				out_sway = clampf(cmd_local.x, -0.95, 0.95)
				out_surge = clampf(-cmd_local.z, -0.95, 0.95)

	return {
		"surge": out_surge,
		"sway": out_sway,
		"heave": out_heave,
		"pitch": out_pitch,
		"yaw": out_yaw,
		"roll": out_roll,
	}


static func _compute_vertical_thrust_capacity_n(config: ROVConfig) -> float:
	if config == null or config.thrusters.is_empty():
		return 85.0
	var cap_n: float = 0.0
	for t in config.thrusters:
		if bool(t.get("failed", false)):
			continue
		var dir: Vector3 = ROVConfig.get_thruster_force_dir_local(t)
		var fwd_n: float = float(t.get("max_thrust_fwd_kgf", 5.25)) * ROVConfig.GRAVITY
		cap_n += absf(dir.y) * fwd_n
	return cap_n if cap_n > 2.0 else 85.0


static func _wrap_angle(a: float) -> float:
	var r: float = fmod(a + PI, TAU)
	if r < 0.0:
		r += TAU
	return r - PI
