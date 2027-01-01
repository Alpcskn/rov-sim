class_name RoverController
extends RefCounted

## ArduRover surface vessel autopilot & guidance controller.
## Supports MANUAL, STEERING, HOLD (free drift), LOITER (station-keeping that yields smoothly
## to determined ROV tether drag), RTL (Return-To-Launch), and FOLLOW_ROV (USBL overhead tracking).

enum Mode {
	MANUAL = 0,
	STEERING = 3,
	HOLD = 4,
	LOITER = 5,
	RTL = 11,
	GUIDED = 15,
	FOLLOW_ROV = 20,
}

var mode: int = Mode.MANUAL
var armed: bool = true
var loiter_pos: Vector3 = Vector3.ZERO
var loiter_pos_set: bool = false
var dvl_hold_active: bool = false
var guided_target: Vector3 = Vector3.ZERO
var guided_active: bool = false
var guided_just_arrived: bool = false
var _following_rov_active: bool = false


func set_mode(new_mode: int, current_pos: Vector3 = Vector3.ZERO) -> void:
	mode = new_mode
	if mode == Mode.LOITER:
		loiter_pos = current_pos
		loiter_pos_set = true
	else:
		dvl_hold_active = false
	if mode != Mode.FOLLOW_ROV:
		_following_rov_active = false
	if mode != Mode.GUIDED:
		guided_active = false


func set_guided_target(target_world: Vector3) -> void:
	guided_target = Vector3(target_world.x, 0.0, target_world.z)
	guided_active = true
	guided_just_arrived = false
	mode = Mode.GUIDED
	dvl_hold_active = false
	_following_rov_active = false


func clear_guided_target() -> void:
	guided_active = false
	guided_just_arrived = false


func get_guided_distance_m(current_pos: Vector3) -> float:
	return Vector2(guided_target.x - current_pos.x, guided_target.z - current_pos.z).length()


func set_support_mode(support_mode: String, current_pos: Vector3 = Vector3.ZERO) -> void:
	match support_mode:
		"loiter":
			set_mode(Mode.LOITER, current_pos)
		"follow_rov":
			set_mode(Mode.FOLLOW_ROV, current_pos)
		_:
			set_mode(Mode.HOLD, current_pos)


func get_mode_name(m: int = -1) -> String:
	var use_m: int = mode if m < 0 else m
	return mode_name_static(use_m)


static func mode_name_static(m: int) -> String:
	match m:
		Mode.MANUAL:
			return "MANUAL"
		Mode.STEERING:
			return "STEERING"
		Mode.HOLD:
			return "HOLD"
		Mode.LOITER:
			return "LOITER"
		Mode.RTL:
			return "RTL"
		Mode.GUIDED:
			return "GUIDED"
		Mode.FOLLOW_ROV:
			return "FOLLOW_ROV"
		_:
			return "MANUAL"


func step_control(
	dt: float,
	body: RigidBody3D,
	cfg,
	pilot_throttle: float,
	pilot_steer: float,
	home_pos: Vector3,
	rov_pos: Vector3,
	is_tether_dragged: bool,
	has_dvl: bool = true
) -> Dictionary:
	var m_name: String = get_mode_name()
	if not armed or body == null:
		dvl_hold_active = false
		return {"throttle": 0.0, "steer": 0.0, "mode_name": m_name, "dvl_hold_active": false}

	var pos: Vector3 = body.global_position
	var yaw_rate: float = body.angular_velocity.y # Negative = turning right, Positive = turning left

	match mode:
		Mode.MANUAL:
			dvl_hold_active = false
			return {
				"throttle": clampf(pilot_throttle, -1.0, 1.0),
				"steer": clampf(pilot_steer, -1.0, 1.0),
				"mode_name": m_name,
				"dvl_hold_active": false,
			}

		Mode.STEERING:
			dvl_hold_active = false
			var p_thr: float = clampf(pilot_throttle, -1.0, 1.0)
			var p_str: float = clampf(pilot_steer, -1.0, 1.0)
			var max_yaw_rate: float = 1.65 if (cfg != null and str(cfg.propulsion_type) == "waterjet") else 1.40
			var desired_yaw_rate: float = -p_str * max_yaw_rate
			var yaw_err: float = yaw_rate - desired_yaw_rate # >0 means yawing too left -> need +steer (right)
			var steer_out: float = clampf(p_str + yaw_err * 0.42, -1.0, 1.0)
			return {
				"throttle": p_thr,
				"steer": steer_out,
				"mode_name": m_name,
				"dvl_hold_active": false,
			}

		Mode.HOLD:
			# Zero thrust/steering -> vessel drifts freely with waves, wind, current & ROV tether
			dvl_hold_active = false
			return {
				"throttle": 0.0,
				"steer": 0.0,
				"mode_name": m_name,
				"dvl_hold_active": false,
			}

		Mode.LOITER:
			if not loiter_pos_set:
				loiter_pos = pos
				loiter_pos_set = true

			var to_hold := Vector3(loiter_pos.x - pos.x, 0.0, loiter_pos.z - pos.z)
			var dist: float = to_hold.length()
			var effective_dvl: bool = has_dvl and (cfg == null or bool(cfg.has_dvl))

			# Always yield smoothly when actively pulled by ROV tether past cable length
			if is_tether_dragged:
				dvl_hold_active = false
				var drag_thr_cap: float = 0.14 if effective_dvl else 0.10
				if dist > 2.2:
					loiter_pos = loiter_pos.lerp(pos, clampf(dt * 0.65, 0.0, 0.4))
				if dist < 0.70:
					return {"throttle": 0.0, "steer": 0.0, "mode_name": m_name, "dvl_hold_active": false}
				var nav_drag: Dictionary = _navigate_to_point(body, cfg, loiter_pos, drag_thr_cap, 0.70, 5.5)
				return {
					"throttle": float(nav_drag["throttle"]),
					"steer": float(nav_drag["steer"]),
					"mode_name": m_name,
					"dvl_hold_active": false,
				}

			if effective_dvl:
				# Active DVL velocity-damped PD station-keeping: tightly holds spot against waves/wind/storm
				dvl_hold_active = true
				var v_xz := Vector3(body.linear_velocity.x, 0.0, body.linear_velocity.z)
				if dist < 0.18 and v_xz.length() < 0.06:
					return {"throttle": 0.0, "steer": 0.0, "mode_name": m_name, "dvl_hold_active": true}
				var dvl_nav: Dictionary = _loiter_dvl_pd(body, cfg, to_hold, v_xz, 0.85)
				return {
					"throttle": float(dvl_nav["throttle"]),
					"steer": float(dvl_nav["steer"]),
					"mode_name": m_name,
					"dvl_hold_active": true,
				}
			else:
				# GPS-only loose hold: no velocity damping, wide CEP deadband -> visibly drifts 2-4+ m in wind/waves
				dvl_hold_active = false
				if dist < 2.8:
					return {"throttle": 0.0, "steer": 0.0, "mode_name": m_name, "dvl_hold_active": false}
				var nav_gps: Dictionary = _navigate_to_point(body, cfg, loiter_pos, 0.30, 2.5, 9.5)
				return {
					"throttle": float(nav_gps["throttle"]),
					"steer": float(nav_gps["steer"]),
					"mode_name": m_name,
					"dvl_hold_active": false,
				}

		Mode.FOLLOW_ROV:
			dvl_hold_active = false
			var to_rov := Vector3(rov_pos.x - pos.x, 0.0, rov_pos.z - pos.z)
			var dist: float = to_rov.length()
			if dist > 8.0:
				_following_rov_active = true
			elif dist <= 6.0:
				_following_rov_active = false

			if not _following_rov_active:
				return {"throttle": 0.0, "steer": 0.0, "mode_name": m_name, "dvl_hold_active": false}

			var max_follow_thr: float = 0.35 if is_tether_dragged else 0.72
			var nav: Dictionary = _navigate_to_point(body, cfg, rov_pos, max_follow_thr, 5.5, 18.0)
			return {
				"throttle": float(nav["throttle"]),
				"steer": float(nav["steer"]),
				"mode_name": m_name,
				"dvl_hold_active": false,
			}

		Mode.RTL:
			dvl_hold_active = false
			var to_home := Vector3(home_pos.x - pos.x, 0.0, home_pos.z - pos.z)
			var dist: float = to_home.length()
			if dist < 4.0:
				mode = Mode.HOLD
				return {"throttle": 0.0, "steer": 0.0, "mode_name": get_mode_name(), "dvl_hold_active": false}

			var nav: Dictionary = _navigate_to_point(body, cfg, home_pos, 0.75, 3.5, 20.0)
			return {
				"throttle": float(nav["throttle"]),
				"steer": float(nav["steer"]),
				"mode_name": m_name,
				"dvl_hold_active": false,
			}

		Mode.GUIDED:
			dvl_hold_active = false
			var dist_g: float = get_guided_distance_m(pos)
			if not guided_active or dist_g < 3.5:
				guided_active = false
				guided_just_arrived = true
				loiter_pos = pos
				loiter_pos_set = true
				mode = Mode.LOITER
				return {
					"throttle": 0.0,
					"steer": 0.0,
					"mode_name": "LOITER",
					"dvl_hold_active": false,
				}
			var nav_g: Dictionary = _navigate_to_point(body, cfg, guided_target, 0.84, 3.0, 22.0)
			return {
				"throttle": float(nav_g["throttle"]),
				"steer": float(nav_g["steer"]),
				"mode_name": m_name,
				"dvl_hold_active": false,
			}

		_:
			dvl_hold_active = false
			return {"throttle": 0.0, "steer": 0.0, "mode_name": m_name, "dvl_hold_active": false}


func _loiter_dvl_pd(
	body: RigidBody3D,
	cfg,
	to_hold_xz: Vector3,
	vel_xz: Vector3,
	max_throttle: float
) -> Dictionary:
	# PD ground-locked correction vector: strong restoring force + active drift velocity damping
	var corr: Vector3 = to_hold_xz * 1.45 - vel_xz * 1.95
	var corr_mag: float = corr.length()
	if corr_mag < 0.05:
		return {"throttle": 0.0, "steer": 0.0}

	var dir: Vector3 = corr / corr_mag
	var fwd := Vector3(-body.global_transform.basis.z.x, 0.0, -body.global_transform.basis.z.z)
	fwd = Vector3(0.0, 0.0, -1.0) if fwd.length_squared() < 1e-5 else fwd.normalized()
	var right := Vector3(body.global_transform.basis.x.x, 0.0, body.global_transform.basis.x.z)
	right = Vector3(1.0, 0.0, 0.0) if right.length_squared() < 1e-5 else right.normalized()

	var fwd_dot: float = fwd.dot(dir)
	var right_dot: float = right.dot(dir)
	var dist: float = to_hold_xz.length()
	var yaw_rate: float = body.angular_velocity.y
	var is_jet: bool = (cfg != null and str(cfg.propulsion_type) == "waterjet")
	var desired_thr: float = clampf(corr_mag * 0.58, 0.0, max_throttle)

	if is_jet:
		var bearing_err_j: float = atan2(right_dot, fwd_dot)
		var steer_j: float = clampf(bearing_err_j * 1.35 + yaw_rate * 0.30, -1.0, 1.0)
		var thr_j: float = 0.0
		if fwd_dot < -0.68 and dist < 2.2:
			thr_j = -clampf(desired_thr * 0.90, 0.14, max_throttle * 0.85)
			steer_j = -steer_j
		else:
			var align_j: float = clampf(0.28 + 0.72 * maxf(0.0, fwd_dot), 0.28, 1.0)
			thr_j = clampf(desired_thr * align_j, minf(0.14, maxf(0.04, desired_thr)), max_throttle)
		return {"throttle": thr_j, "steer": steer_j}

	# Dual-prop: back up directly if error is nearly astern & close, else pivot sharply bow-into-correction
	if fwd_dot < -0.60 and dist < 2.8:
		var rev_bearing: float = atan2(-right_dot, -fwd_dot)
		var steer_r: float = clampf(-rev_bearing * 1.45 + yaw_rate * 0.32, -1.0, 1.0)
		return {
			"throttle": -clampf(desired_thr * 1.05, 0.0, max_throttle),
			"steer": steer_r,
		}

	var bearing_err: float = atan2(right_dot, fwd_dot)
	var steer: float = clampf(bearing_err * 1.65 + yaw_rate * 0.34, -1.0, 1.0)
	var thr: float = 0.0
	if fwd_dot > 0.25:
		thr = desired_thr * clampf(fwd_dot, 0.35, 1.0)
	return {
		"throttle": clampf(thr, -max_throttle, max_throttle),
		"steer": steer,
	}


func _navigate_to_point(
	body: RigidBody3D,
	cfg,
	target_world: Vector3,
	max_throttle: float,
	stop_dist_m: float,
	full_dist_m: float
) -> Dictionary:
	var pos: Vector3 = body.global_position
	var delta_xz := Vector3(target_world.x - pos.x, 0.0, target_world.z - pos.z)
	var dist: float = delta_xz.length()
	if dist < 0.05:
		return {"throttle": 0.0, "steer": 0.0}

	var dir_to_target: Vector3 = delta_xz / dist
	var fwd := Vector3(-body.global_transform.basis.z.x, 0.0, -body.global_transform.basis.z.z)
	if fwd.length_squared() < 1e-5:
		fwd = Vector3(0.0, 0.0, -1.0)
	else:
		fwd = fwd.normalized()
	var right := Vector3(body.global_transform.basis.x.x, 0.0, body.global_transform.basis.x.z)
	if right.length_squared() < 1e-5:
		right = Vector3(1.0, 0.0, 0.0)
	else:
		right = right.normalized()

	var fwd_dot: float = fwd.dot(dir_to_target)
	var right_dot: float = right.dot(dir_to_target)
	var bearing_err: float = atan2(right_dot, fwd_dot) # >0 = target to starboard (right)
	var yaw_rate: float = body.angular_velocity.y

	var steer: float = clampf(bearing_err * 1.15 + yaw_rate * 0.28, -1.0, 1.0)
	var dist_frac: float = clampf((dist - stop_dist_m) / maxf(1.0, full_dist_m - stop_dist_m), 0.15, 1.0)
	var is_jet: bool = (cfg != null and str(cfg.propulsion_type) == "waterjet")

	var throttle: float = 0.0
	if is_jet:
		# Waterjet needs modest forward flow to vector-turn cleanly
		var align_fac: float = clampf(0.32 + 0.68 * maxf(0.0, fwd_dot), 0.30, 1.0)
		throttle = clampf(max_throttle * dist_frac * align_fac, 0.14, max_throttle)
	else:
		# Dual-prop can pivot in place when facing away, then advance smoothly once aligned
		if fwd_dot > 0.15:
			throttle = max_throttle * dist_frac * clampf(fwd_dot, 0.25, 1.0)
		elif fwd_dot < -0.70 and dist < 3.5:
			# Close target directly behind: gentle reverse backing
			throttle = -max_throttle * 0.45 * dist_frac
			steer = -steer
		else:
			# Pivot on spot toward target
			throttle = 0.0

	return {
		"throttle": clampf(throttle, -max_throttle, max_throttle),
		"steer": steer,
	}
