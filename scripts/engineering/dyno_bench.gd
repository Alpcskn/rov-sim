class_name DynoBench
extends RefCounted

## Virtual Tow-Tank & Engineering Dynamometer Suite for ROV vehicle design validation.
## Runs deterministic Fossen 6-DoF benchmarks on any ROVConfig:
##   1. 6-DoF Bollard Pull & Power Budget (via live RPI ThrusterMixer)
##   2. Hydrodynamic Drag Polar, Top Speed (m/s & knots), Max Holdable Current & Battery Endurance Curve
##   3. Roll / Pitch Free-Decay Hydrostatic Stability Simulation (30 deg release, 8 sec)
##   4. Depth Hold PID 1.0m Step-Response Simulation (rise time, overshoot %, settling)
##   5. Single-Thruster Fault Resilience Matrix (per-thruster failure survival score)
##   6. Markdown Engineering Report & CSV Export


static func run_full_benchmark(config: ROVConfig) -> Dictionary:
	var hydro: Dictionary = config.analyze_hydrostatics()
	var auth: Dictionary = ThrusterMixer.compute_authority_report(config)
	var bollard: Dictionary = _bench_bollard_pull(config)
	var polar: Dictionary = _bench_drag_polar_and_endurance(config, bollard)
	var roll_decay: Dictionary = _bench_roll_free_decay(config, hydro)
	var step_resp: Dictionary = _bench_depth_step_response(config, bollard)
	var fault_matrix: Array[Dictionary] = _bench_fault_resilience(config)

	var max_thrust_n: float = maxf(
		maxf(float(bollard["surge_fwd_n"]), float(bollard["surge_rev_n"])),
		maxf(float(bollard["sway_n"]), maxf(float(bollard["heave_up_n"]), float(bollard["heave_down_n"])))
	)
	var failure_reason: String = ""
	var score: float = 0.0
	var grade: String = "F"
	var avg_fault_surv: float = 0.0
	for fm in fault_matrix:
		avg_fault_surv += float(fm["survival_pct"])
	if fault_matrix.size() > 0:
		avg_fault_surv /= float(fault_matrix.size())

	if max_thrust_n < 1.0:
		polar["top_speed_surge_mps"] = 0.0
		polar["top_speed_surge_knots"] = 0.0
		polar["top_speed_sway_mps"] = 0.0
		polar["top_speed_heave_mps"] = 0.0
		polar["max_current_hold_mps"] = 0.0
		polar["best_cruise_mps"] = 0.0
		polar["cruise_endurance_min"] = 0.0
		polar["full_throttle_min"] = 0.0
		polar["max_range_m"] = 0.0
		score = 0.0
		grade = "F"
		failure_reason = "İtki Yok / Ölü Araç (max_thrust < 1.0 N)"
	else:
		# Composite Engineering Readiness Score (0 - 100)
		var net_kgf: float = float(hydro["net_buoyancy_kgf"])
		var abs_net: float = absf(net_kgf)
		var abs_pitch: float = absf(float(hydro.get("static_pitch_deg", 0.0)))
		var abs_roll: float = absf(float(hydro.get("static_roll_deg", 0.0)))
		var is_hydro_stable: bool = bool(hydro["is_stable"]) and (not bool(roll_decay["capsized"]))

		if is_hydro_stable:
			score += 25.0
		if abs_net <= 0.5:
			score += 10.0
		elif abs_net <= 1.0:
			score += 5.0
		score += clampf(float(auth["controllability_pct"]) * 0.25, 0.0, 25.0)
		score += clampf(float(polar["top_speed_surge_mps"]) / 2.2 * 15.0, 0.0, 15.0)
		score += clampf(float(polar["cruise_endurance_min"]) / 60.0 * 10.0, 0.0, 10.0)
		score += clampf(avg_fault_surv * 0.15, 0.0, 15.0)

		# Heavy honesty penalties for severe buoyancy/trim defects (AX-14 / #78)
		var reasons: PackedStringArray = []
		var cap_f: bool = false
		var cap_c: bool = false
		if not is_hydro_stable:
			score = minf(score, 35.0)
			cap_f = true
			reasons.append("Hidrostatik kararsızlık / alabora")
		if abs_net > 0.5:
			score -= clampf((abs_net - 0.5) * 18.0, 8.0, 35.0)
			cap_c = true
			reasons.append("Aşırı net yüzdürme (%+.2f kgf)" % net_kgf)
			if abs_net > 2.0:
				cap_f = true
		if abs_pitch > 10.0:
			score -= clampf((abs_pitch - 10.0) * 0.85, 10.0, 35.0)
			cap_c = true
			reasons.append("Aşırı statik pitch (%.1f°)" % float(hydro.get("static_pitch_deg", 0.0)))
			if abs_pitch > 25.0:
				cap_f = true
		if abs_roll > 5.0:
			score -= clampf((abs_roll - 5.0) * 1.40, 10.0, 35.0)
			cap_c = true
			reasons.append("Aşırı statik roll (%.1f°)" % float(hydro.get("static_roll_deg", 0.0)))
			if abs_roll > 15.0:
				cap_f = true
		if not bool(roll_decay["stable"]):
			cap_c = true
			if reasons.is_empty():
				reasons.append("Yalpa salınım testi başarısız (%.1f°)" % float(roll_decay["final_roll_deg"]))

		score = clampf(score, 0.0, 100.0)
		if cap_f:
			score = minf(score, 39.0)
		elif cap_c:
			score = minf(score, 59.0)

		grade = "C"
		if score >= 88.0: grade = "S"
		elif score >= 75.0: grade = "A"
		elif score >= 60.0: grade = "B"
		elif score < 40.0: grade = "F"
		failure_reason = "; ".join(reasons)

	return {
		"design_name": config.design_name,
		"score": clampf(score, 0.0, 100.0),
		"grade": grade,
		"failure_reason": failure_reason,
		"hydrostatics": hydro,
		"authority": auth,
		"bollard": bollard,
		"polar": polar,
		"roll_decay": roll_decay,
		"step_response": step_resp,
		"fault_matrix": fault_matrix,
		"avg_fault_survival_pct": avg_fault_surv,
	}


static func _eval_mixer_wrench(config: ROVConfig, mixer: ThrusterMixer, cmd: Array[float], inflow_local: Vector3 = Vector3.ZERO) -> Dictionary:
	var u_arr: PackedFloat32Array = mixer.allocate_6dof(cmd[0], cmd[1], cmd[2], cmd[3], cmd[4], cmd[5])
	var wake_pairs: Array[Dictionary] = ROVVehicle.compute_wake_pairs(config.thrusters)
	var force := Vector3.ZERO
	var torque := Vector3.ZERO
	var amps: float = 0.85
	for i in range(config.thrusters.size()):
		var t: Dictionary = config.thrusters[i]
		if bool(t.get("failed", false)):
			continue
		var u: float = u_arr[i]
		var mag: float = absf(u)
		var dir: Vector3 = ROVConfig.get_thruster_force_dir_local(t)
		var pos: Vector3 = ROVConfig.get_thruster_pos_local(t)
		var max_fwd: float = float(t.get("max_thrust_fwd_kgf", 5.25)) * ROVConfig.GRAVITY
		var max_rev: float = float(t.get("max_thrust_rev_kgf", 4.10)) * ROVConfig.GRAVITY
		var exit_v: float = maxf(2.0, float(t.get("exit_vel_mps", 4.6)))
		var v_par: float = inflow_local.dot(dir)
		var v_ax: float = v_par * (1.0 if u >= 0.0 else -1.0)
		var j_fac: float = clampf(1.0 - 0.52 * (v_ax / exit_v), 0.30, 1.28)
		var v_perp: float = (inflow_local - dir * v_par).length()
		var cross_eff: float = clampf(1.0 - 0.14 * pow(v_perp / exit_v, 2.0), 0.72, 1.0)
		var wake_eff: float = ROVVehicle.compute_wake_efficiency(i, wake_pairs, u_arr)
		var curve: float = 0.32 * mag + 0.68 * mag * mag
		var fn: float = (max_fwd if u >= 0.0 else -max_rev) * curve * j_fac * cross_eff * wake_eff
		var fv: Vector3 = dir * fn
		force += fv
		torque += (pos - config.cog_offset).cross(fv)
		amps += float(t.get("max_current_a", 24.0)) * pow(mag, 1.85)
	return {
		"force": force,
		"torque": torque,
		"amps": amps,
		"power_w": amps * config.battery_voltage_nominal,
	}


static func _bench_bollard_pull(config: ROVConfig) -> Dictionary:
	var mixer := ThrusterMixer.new()
	mixer.rebuild(config)
	var surge_fwd: Dictionary = _eval_mixer_wrench(config, mixer, [1.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	var surge_rev: Dictionary = _eval_mixer_wrench(config, mixer, [-1.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	var sway: Dictionary = _eval_mixer_wrench(config, mixer, [0.0, 1.0, 0.0, 0.0, 0.0, 0.0])
	var heave_up: Dictionary = _eval_mixer_wrench(config, mixer, [0.0, 0.0, 1.0, 0.0, 0.0, 0.0])
	var heave_dn: Dictionary = _eval_mixer_wrench(config, mixer, [0.0, 0.0, -1.0, 0.0, 0.0, 0.0])
	var pitch: Dictionary = _eval_mixer_wrench(config, mixer, [0.0, 0.0, 0.0, 1.0, 0.0, 0.0])
	var yaw: Dictionary = _eval_mixer_wrench(config, mixer, [0.0, 0.0, 0.0, 0.0, 1.0, 0.0])
	var roll: Dictionary = _eval_mixer_wrench(config, mixer, [0.0, 0.0, 0.0, 0.0, 0.0, 1.0])

	return {
		"surge_fwd_n": maxf(0.0, -(surge_fwd["force"] as Vector3).z),
		"surge_fwd_w": float(surge_fwd["power_w"]),
		"surge_rev_n": maxf(0.0, (surge_rev["force"] as Vector3).z),
		"sway_n": absf((sway["force"] as Vector3).x),
		"heave_up_n": maxf(0.0, (heave_up["force"] as Vector3).y),
		"heave_down_n": maxf(0.0, -(heave_dn["force"] as Vector3).y),
		"pitch_nm": absf((pitch["torque"] as Vector3).x),
		"yaw_nm": absf((yaw["torque"] as Vector3).y),
		"roll_nm": absf((roll["torque"] as Vector3).z),
	}


static func _solve_terminal_speed(config: ROVConfig, mixer: ThrusterMixer, axis_cmd: Array[float], axis_idx: int, sign_dir: float) -> float:
	var v: float = 0.0
	var dt: float = 0.05
	var eff_m: float = config.dry_mass_kg + config.added_mass_linear[axis_idx]
	for _s in range(160):
		var inflow := Vector3.ZERO
		inflow[axis_idx] = v * sign_dir
		var res: Dictionary = _eval_mixer_wrench(config, mixer, axis_cmd, inflow)
		var f_t: float = (res["force"] as Vector3)[axis_idx] * sign_dir
		var f_d: float = v * (config.drag_linear[axis_idx] + config.drag_quad[axis_idx] * absf(v))
		var acc: float = (f_t - f_d) / maxf(1.0, eff_m)
		v = maxf(0.0, v + acc * dt)
	return v


static func _bench_drag_polar_and_endurance(config: ROVConfig, _bollard: Dictionary) -> Dictionary:
	var mixer := ThrusterMixer.new()
	mixer.rebuild(config)

	var v_surge: float = _solve_terminal_speed(config, mixer, [1.0, 0.0, 0.0, 0.0, 0.0, 0.0], 2, -1.0)
	var v_sway: float = _solve_terminal_speed(config, mixer, [0.0, 1.0, 0.0, 0.0, 0.0, 0.0], 0, 1.0)
	var v_heave: float = _solve_terminal_speed(config, mixer, [0.0, 0.0, 1.0, 0.0, 0.0, 0.0], 1, 1.0)

	var batt_wh: float = config.battery_capacity_ah * config.battery_voltage_nominal * 0.85 # 85% usable DoD
	var speed_curve: Array[Vector2] = [] # (speed_mps, power_w)
	var drag_curve: Array[Vector2] = []  # (speed_mps, drag_n)
	var range_curve: Array[Vector2] = [] # (speed_mps, range_km)

	var best_range_m: float = 0.0
	var best_cruise_v: float = 0.5
	var best_cruise_min: float = 60.0

	for k in range(1, 21):
		var frac: float = float(k) / 20.0
		var v: float = _solve_terminal_speed(config, mixer, [frac, 0.0, 0.0, 0.0, 0.0, 0.0], 2, -1.0)
		var res: Dictionary = _eval_mixer_wrench(config, mixer, [frac, 0.0, 0.0, 0.0, 0.0, 0.0], Vector3(0.0, 0.0, -v))
		var p_w: float = maxf(18.0, float(res["power_w"]))
		var drag_n: float = v * (config.drag_linear.z + config.drag_quad.z * v)
		var hours: float = batt_wh / p_w
		var range_m: float = v * hours * 3600.0
		speed_curve.append(Vector2(v, p_w))
		drag_curve.append(Vector2(v, drag_n))
		range_curve.append(Vector2(v, range_m * 0.001))
		if range_m > best_range_m:
			best_range_m = range_m
			best_cruise_v = v
			best_cruise_min = hours * 60.0

	var full_throttle_w: float = speed_curve[speed_curve.size() - 1].y if not speed_curve.is_empty() else 120.0
	return {
		"top_speed_surge_mps": v_surge,
		"top_speed_surge_knots": v_surge * 1.94384,
		"top_speed_sway_mps": v_sway,
		"top_speed_heave_mps": v_heave,
		"max_current_hold_mps": v_surge * 0.92,
		"battery_wh": batt_wh,
		"best_cruise_mps": best_cruise_v,
		"cruise_endurance_min": best_cruise_min,
		"full_throttle_min": (batt_wh / maxf(18.0, full_throttle_w)) * 60.0,
		"max_range_m": best_range_m,
		"speed_power_curve": speed_curve,
		"drag_curve": drag_curve,
		"range_curve": range_curve,
	}


static func _bench_roll_free_decay(config: ROVConfig, hydro: Dictionary) -> Dictionary:
	# Simulates 30° initial roll tilt with thrusters OFF over 8.0 seconds
	var phi: float = deg_to_rad(30.0)
	var omega: float = 0.0
	var sx: float = maxf(0.15, config.hull_size_hint.x)
	var sy: float = maxf(0.12, config.hull_size_hint.y)
	var iz: float = (1.0 / 12.0) * config.dry_mass_kg * (sx * sx + sy * sy) * 1.25 + config.added_mass_angular.z
	if config.inertia_override.z > 1e-5:
		iz = config.inertia_override.z + config.added_mass_angular.z
	iz = maxf(0.05, iz)

	var buoy_n: float = float(hydro["buoyancy_n"])
	var bg_vec: Vector3 = hydro.get("bg_vector", config.cob_offset - config.cog_offset) as Vector3
	var bg_x: float = bg_vec.x
	var bg_y: float = float(hydro["bg_y_m"])
	var d_ang: float = maxf(0.4, config.drag_angular.z)

	var samples: Array[Vector2] = [] # (time_s, roll_deg)
	var dt: float = 0.01
	var zero_crossings: Array[float] = []
	var prev_phi: float = phi
	var max_abs_deg: float = 30.0

	for step_i in range(801):
		var t: float = float(step_i) * dt
		if step_i % 4 == 0:
			samples.append(Vector2(t, rad_to_deg(phi)))
		# Exact right-handed Z-roll restoring torque: (r_rot x [0, buoy_n, 0]).z = -buoy_n * (bg_y*sin(phi) - bg_x*cos(phi))
		# Equilibrium tan(phi) = bg_x / bg_y matches hydrostatic_assembly static_roll_deg!
		var tau_rest: float = -buoy_n * (bg_y * sin(phi) - bg_x * cos(phi))
		var tau_damp: float = -omega * (d_ang * 1.5 + d_ang * 2.5 * absf(omega))
		var alpha: float = (tau_rest + tau_damp) / iz
		omega += alpha * dt
		phi += omega * dt
		phi = clampf(phi, -PI, PI)
		max_abs_deg = maxf(max_abs_deg, absf(rad_to_deg(phi)))
		if (prev_phi > 0.0 and phi <= 0.0) or (prev_phi < 0.0 and phi >= 0.0):
			zero_crossings.append(t)
		prev_phi = phi

	var nat_period_s: float = 0.0
	if zero_crossings.size() >= 2:
		nat_period_s = (zero_crossings[1] - zero_crossings[0]) * 2.0
	var final_deg: float = absf(rad_to_deg(phi))
	var static_roll_abs: float = absf(float(hydro.get("static_roll_deg", 0.0)))
	var capsized: bool = final_deg > 70.0 or max_abs_deg > 85.0

	return {
		"samples": samples,
		"natural_period_s": nat_period_s,
		"final_roll_deg": final_deg,
		"signed_final_roll_deg": rad_to_deg(phi),
		"capsized": capsized,
		"stable": (not capsized and final_deg < 6.0 and static_roll_abs <= 5.0),
	}


static func _bench_depth_step_response(config: ROVConfig, bollard: Dictionary) -> Dictionary:
	# Simulates DEPTH_HOLD PID tracking a 1.0 m dive step (2.0 m -> 3.0 m) over 8 seconds
	var depth: float = 2.0
	var vel_down: float = 0.0
	var target: float = 3.0
	var integral: float = 0.0
	var u_act: float = 0.0

	var eff_m: float = maxf(1.0, config.dry_mass_kg + config.added_mass_linear.y)
	var max_up_n: float = maxf(1.0, float(bollard["heave_up_n"]))
	var max_dn_n: float = maxf(1.0, float(bollard["heave_down_n"]))
	var disp_m: float = config.water_density * (config.displaced_volume_liters * 0.001)
	var net_buoy_n: float = (disp_m - config.dry_mass_kg) * ROVConfig.GRAVITY

	var kp: float = float(config.pid_gains.get("depth_p", 1.38))
	var ki: float = float(config.pid_gains.get("depth_i", 0.42))
	var kd: float = float(config.pid_gains.get("depth_d", 0.92))
	var ff_heave: float = clampf(-net_buoy_n / 85.0, -0.58, 0.58)

	var samples: Array[Vector2] = []
	var dt: float = 0.01
	var max_depth: float = depth
	var rise_time_s: float = -1.0

	for step_i in range(801):
		var t: float = float(step_i) * dt
		if step_i % 4 == 0:
			samples.append(Vector2(t, depth))
		var err: float = target - depth
		integral = clampf(integral + err * dt, -2.2, 2.2)
		var vel_up: float = -vel_down
		var cmd_heave: float = clampf(-err * kp - integral * ki - vel_up * kd + ff_heave, -0.94, 0.94)
		u_act = lerpf(u_act, cmd_heave, dt / (0.065 + dt))

		var mag: float = absf(u_act)
		var curve: float = 0.32 * mag + 0.68 * mag * mag
		var f_thrust_up: float = (max_up_n if u_act >= 0.0 else -max_dn_n) * curve
		var f_drag_down: float = -vel_down * (config.drag_linear.y + config.drag_quad.y * absf(vel_down))
		# Net downward force = -net_buoy_n - f_thrust_up + f_drag_down
		var acc_down: float = (-net_buoy_n - f_thrust_up + f_drag_down) / eff_m
		vel_down += acc_down * dt
		depth += vel_down * dt
		if depth > max_depth:
			max_depth = depth
		if rise_time_s < 0.0 and depth >= 2.90:
			rise_time_s = t

	var overshoot_pct: float = maxf(0.0, (max_depth - target) * 100.0)
	var ss_err_cm: float = absf(target - depth) * 100.0
	return {
		"samples": samples,
		"target_m": target,
		"rise_time_s": rise_time_s if rise_time_s > 0.0 else 8.0,
		"overshoot_pct": overshoot_pct,
		"steady_error_cm": ss_err_cm,
	}


static func _bench_fault_resilience(config: ROVConfig) -> Array[Dictionary]:
	var base_bollard: Dictionary = _bench_bollard_pull(config)
	var base_surge: float = maxf(1.0, float(base_bollard["surge_fwd_n"]))
	var base_heave: float = maxf(1.0, float(base_bollard["heave_up_n"]))
	var base_yaw: float = maxf(0.1, float(base_bollard["yaw_nm"]))

	var rows: Array[Dictionary] = []
	for i in range(config.thrusters.size()):
		var test_cfg: ROVConfig = config.duplicate_config()
		test_cfg.thrusters[i]["failed"] = true
		var b: Dictionary = _bench_bollard_pull(test_cfg)
		var r_surge: float = clampf(float(b["surge_fwd_n"]) / base_surge, 0.0, 1.0)
		var r_heave: float = clampf(float(b["heave_up_n"]) / base_heave, 0.0, 1.0)
		var r_yaw: float = clampf(float(b["yaw_nm"]) / base_yaw, 0.0, 1.0)
		var surv: float = (r_surge * 0.4 + r_heave * 0.35 + r_yaw * 0.25) * 100.0
		rows.append({
			"idx": i,
			"name": str(config.thrusters[i].get("name", "M%d" % (i + 1))),
			"surge_pct": r_surge * 100.0,
			"heave_pct": r_heave * 100.0,
			"yaw_pct": r_yaw * 100.0,
			"survival_pct": surv,
		})
	return rows


static func export_markdown_report(bench: Dictionary, path: String = "user://exports/dyno_report.md") -> String:
	var dir_path: String = path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	var hydro: Dictionary = bench["hydrostatics"]
	var boll: Dictionary = bench["bollard"]
	var pol: Dictionary = bench["polar"]
	var rd: Dictionary = bench["roll_decay"]
	var sr: Dictionary = bench["step_response"]

	var md: String = "# ROVLab Mühendislik Dinamometre Raporu — %s\n\n" % str(bench["design_name"])
	md += "- **Genel Mühendislik Puanı:** `%.1f / 100` (**Sınıf: %s**)\n" % [float(bench["score"]), str(bench["grade"])]
	md += "- **Net Yüzdürme:** `%.2f kgf` | **Doğrultma Kolu (BG):** `%.1f cm` | **Stabil:** `%s`\n" % [
		float(hydro["net_buoyancy_kgf"]), float(hydro["bg_y_m"]) * 100.0, "EVET" if bool(hydro["is_stable"]) else "HAYIR"
	]
	md += "- **6-DoF Bollard İtki:** İleri `%.1f N` | Geri `%.1f N` | Yana `%.1f N` | Dikey `%.1f N` | Yaw `%.2f N·m`\n" % [
		float(boll["surge_fwd_n"]), float(boll["surge_rev_n"]), float(boll["sway_n"]), float(boll["heave_up_n"]), float(boll["yaw_nm"])
	]
	md += "- **Maksimum Hızlar:** İleri `%.2f m/s (%.2f kn)` | Yana `%.2f m/s` | Dikey `%.2f m/s`\n" % [
		float(pol["top_speed_surge_mps"]), float(pol["top_speed_surge_knots"]), float(pol["top_speed_sway_mps"]), float(pol["top_speed_heave_mps"])
	]
	md += "- **Menzil & Batarya:** En verimli seyir `%.2f m/s` -> `%.0f dk` (`%.2f km`) | Tam gaz `%.0f dk`\n" % [
		float(pol["best_cruise_mps"]), float(pol["cruise_endurance_min"]), float(pol["max_range_m"]) * 0.001, float(pol["full_throttle_min"])
	]
	md += "- **30° Yalpa Salınım Testi:** Doğal Periyot `%.2f sn` | Son Açı `%.1f°` | Alabora: `%s`\n" % [
		float(rd["natural_period_s"]), float(rd["final_roll_deg"]), "EVET" if bool(rd["capsized"]) else "HAYIR"
	]
	md += "- **Depth Hold 1.0 m Basamak Tepkisi:** Yükselme `%.2f sn` | Aşım `%%%.1f` | Kalıcı Hata `%.1f cm`\n\n" % [
		float(sr["rise_time_s"]), float(sr["overshoot_pct"]), float(sr["steady_error_cm"])
	]
	md += "## Tek Motor Arıza Dayanıklılık Matrisi\n| Motor | İleri İtki | Dikey İtki | Yaw | Hayatta Kalma |\n|---|---|---|---|---|\n"
	for row in bench["fault_matrix"]:
		md += "| %s | %.0f%% | %.0f%% | %.0f%% | **%.0f%%** |\n" % [
			str(row["name"]), float(row["surge_pct"]), float(row["heave_pct"]), float(row["yaw_pct"]), float(row["survival_pct"])
		]
	f.store_string(md)
	f.close()
	return ProjectSettings.globalize_path(path)


static func export_telemetry_csv(history: Array[Dictionary], path: String = "user://exports/dive_telemetry.csv") -> String:
	var dir_path: String = path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_line("time_s,depth_m,target_depth_m,speed_mps,pitch_deg,roll_deg,power_w,thrust_n,drag_n,esc_temp_c")
	for h in history:
		f.store_line("%.3f,%.3f,%.3f,%.3f,%.2f,%.2f,%.1f,%.2f,%.2f,%.1f" % [
			float(h.get("t", 0.0)), float(h.get("depth", 0.0)), float(h.get("target_depth", 0.0)),
			float(h.get("speed", 0.0)), float(h.get("pitch", 0.0)), float(h.get("roll", 0.0)),
			float(h.get("power_w", 0.0)), float(h.get("thrust_n", 0.0)), float(h.get("drag_n", 0.0)),
			float(h.get("temp_c", 20.0)),
		])
	f.close()
	return ProjectSettings.globalize_path(path)
