class_name ThrusterMixer
extends RefCounted

## Redistributed Damped Moore-Penrose Pseudoinverse (RPI) 6-DoF Wrench Allocation Mixer.
## Features:
##   - Arbitrary N-thruster placement & live fault reconfiguration
##   - Iterative saturation redistribution (RPI): when any thruster hits ±1.0, unsaturated
##     thrusters absorb remaining wrench demand cleanly
##   - Wrench Matrix Rank, Condition Number & Controllability Health Score diagnostics

var _thruster_count: int = 0
var _w_rows: Array[PackedFloat64Array] = [] # 6 x N
var _pinv: Array[PackedFloat64Array] = []   # N x 6
var _axis_scale: PackedFloat64Array = PackedFloat64Array()
var _char_arm: float = 0.25
var _failed_mask: Array[bool] = []
var use_custom_ardusub_matrix: bool = false
var _custom_matrix: Array = []
var _custom_pin_to_row: PackedInt32Array = PackedInt32Array()
var _custom_eff_sign: PackedFloat64Array = PackedFloat64Array()


func rebuild(config: ROVConfig) -> void:
	_thruster_count = config.thrusters.size()
	_w_rows.clear()
	_pinv.clear()
	_failed_mask.clear()
	use_custom_ardusub_matrix = false
	_custom_matrix.clear()
	_custom_pin_to_row = PackedInt32Array()
	_custom_eff_sign = PackedFloat64Array()
	_axis_scale.resize(6)
	_axis_scale.fill(1.0)
	if _thruster_count == 0:
		return

	# Check if user enabled exact ArduSub firmware matrix mode ("custom_ardusub")
	var sw: Dictionary = config.ardusub_software
	var sw_mode: String = str(sw.get("mixer_mode", "auto_rpi"))
	var sw_mat: Variant = sw.get("motor_matrix_nx6", [])
	if sw_mode == "custom_ardusub" and sw_mat is Array and not (sw_mat as Array).is_empty():
		use_custom_ardusub_matrix = true
		_custom_matrix = (sw_mat as Array).duplicate(true)
		var mp: Dictionary = ArduSubValidator.build_pin_and_dir_mapping(config, sw)
		_custom_pin_to_row = mp["pin_to_mat_row"]
		_custom_eff_sign = mp["eff_sign"]

	var arm_sum: float = 0.0
	var active_arms: int = 0
	for t in config.thrusters:
		var pos: Vector3 = ROVConfig.get_thruster_pos_local(t)
		var arm: float = (pos - config.cog_offset).length()
		if arm > 0.02:
			arm_sum += arm
			active_arms += 1
	_char_arm = max(0.12, arm_sum / float(active_arms)) if active_arms > 0 else 0.25

	for _r in range(6):
		var row := PackedFloat64Array()
		row.resize(_thruster_count)
		row.fill(0.0)
		_w_rows.append(row)

	for j in range(_thruster_count):
		var t: Dictionary = config.thrusters[j]
		var is_failed: bool = bool(t.get("failed", false))
		_failed_mask.append(is_failed)
		if is_failed:
			continue
		var pos: Vector3 = ROVConfig.get_thruster_pos_local(t)
		var dir: Vector3 = ROVConfig.get_thruster_force_dir_local(t)
		var r: Vector3 = pos - config.cog_offset
		var tau: Vector3 = r.cross(dir) / _char_arm

		_w_rows[0][j] = dir.x
		_w_rows[1][j] = dir.y
		_w_rows[2][j] = dir.z
		_w_rows[3][j] = tau.x
		_w_rows[4][j] = tau.y
		_w_rows[5][j] = tau.z

	var active_mask: Array[bool] = []
	for j in range(_thruster_count):
		active_mask.append(not _failed_mask[j])

	_pinv = _compute_pinv(active_mask)

	# Zero rotational columns with parasitic translation coupling or insufficient authority
	for k in [3, 4, 5]:
		var w_ach := PackedFloat64Array()
		w_ach.resize(6)
		w_ach.fill(0.0)
		for r in range(6):
			var s_val: float = 0.0
			for j in range(_thruster_count):
				s_val += _w_rows[r][j] * _pinv[j][k]
			w_ach[r] = s_val
		var self_gain: float = w_ach[k]
		var trans_leak: float = Vector3(float(w_ach[0]), float(w_ach[1]), float(w_ach[2])).length()
		if self_gain < 0.12 or trans_leak > self_gain * 0.35:
			for j in range(_thruster_count):
				_pinv[j][k] = 0.0

	# Normalize each axis column so 1.0 pilot command utilizes full 100% authority
	for k in range(6):
		var max_col: float = 0.0
		for j in range(_thruster_count):
			max_col = maxf(max_col, absf(_pinv[j][k]))
		if max_col > 1e-4:
			_axis_scale[k] = 1.0 / max_col
			for j in range(_thruster_count):
				_pinv[j][k] /= max_col
		else:
			_axis_scale[k] = 0.0


func has_axis_authority(axis_idx: int) -> bool:
	## axis_idx: 0=Sway(X), 1=Heave(Y), 2=Surge(Z), 3=Pitch(rotX), 4=Yaw(rotY), 5=Roll(rotZ)
	if _thruster_count == 0:
		return false
	if use_custom_ardusub_matrix and not _custom_matrix.is_empty():
		var col_map := {0: 5, 1: 3, 2: 4, 3: 1, 4: 2, 5: 0}
		var mc: int = int(col_map.get(axis_idx, -1))
		if mc < 0:
			return false
		for j in range(_thruster_count):
			if j < _failed_mask.size() and _failed_mask[j]:
				continue
			var mri: int = _custom_pin_to_row[j] if j < _custom_pin_to_row.size() else j
			if mri >= 0 and mri < _custom_matrix.size():
				var row_m: Array = _custom_matrix[mri]
				if mc < row_m.size() and absf(float(row_m[mc])) > 0.05:
					return true
		return false
	if _axis_scale.size() != 6 or axis_idx < 0 or axis_idx >= 6:
		return false
	return _axis_scale[axis_idx] > 1e-4


func has_pitch_authority() -> bool:
	return has_axis_authority(3)


func has_roll_authority() -> bool:
	return has_axis_authority(5)


func _compute_pinv(active_mask: Array[bool]) -> Array[PackedFloat64Array]:
	var lambda_sq: float = 0.04 * 0.04
	var a_mat: Array[PackedFloat64Array] = []
	for i in range(6):
		var a_row := PackedFloat64Array()
		a_row.resize(6)
		for k in range(6):
			var sum_val: float = 0.0
			for j in range(_thruster_count):
				if active_mask[j]:
					sum_val += _w_rows[i][j] * _w_rows[k][j]
			if i == k:
				sum_val += lambda_sq
			a_row[k] = sum_val
		a_mat.append(a_row)

	var a_inv: Array[PackedFloat64Array] = _invert_6x6(a_mat)
	var pinv_out: Array[PackedFloat64Array] = []
	for j in range(_thruster_count):
		var p_row := PackedFloat64Array()
		p_row.resize(6)
		if not active_mask[j]:
			p_row.fill(0.0)
		else:
			for k in range(6):
				var acc: float = 0.0
				for i in range(6):
					acc += _w_rows[i][j] * a_inv[i][k]
				p_row[k] = acc
		pinv_out.append(p_row)
	return pinv_out


func allocate_6dof(
	surge: float,
	sway: float,
	heave: float,
	pitch: float,
	yaw: float,
	roll: float
) -> PackedFloat32Array:
	## Maps pilot/controller demands to [-1, 1] per-thruster commands using attitude-prioritized
	## Redistributed Pseudo-Inverse (RPI) allocation.
	var out := PackedFloat32Array()
	out.resize(_thruster_count)
	out.fill(0.0)
	if _thruster_count == 0 or _pinv.is_empty():
		return out

	# Exact ArduSub Firmware Matrix Execution Mode (reproduces real firmware behavior & bugs faithfully!)
	if use_custom_ardusub_matrix and not _custom_matrix.is_empty():
		var stick := [roll, pitch, yaw, heave, surge, sway]
		var max_abs: float = 1.0
		var raw_u := PackedFloat64Array()
		raw_u.resize(_thruster_count)
		for j in range(_thruster_count):
			if _failed_mask[j]:
				raw_u[j] = 0.0
				continue
			var mri: int = _custom_pin_to_row[j] if j < _custom_pin_to_row.size() else j
			var u_val: float = 0.0
			if mri >= 0 and mri < _custom_matrix.size():
				var row_m: Array = _custom_matrix[mri]
				for k in range(mini(6, row_m.size())):
					u_val += float(row_m[k]) * float(stick[k])
			var sgn: float = _custom_eff_sign[j] if j < _custom_eff_sign.size() else 1.0
			u_val *= sgn
			raw_u[j] = u_val
			max_abs = maxf(max_abs, absf(u_val))
		# ArduSub AP_Motors6DOF proportional desaturation when any motor > 1.0
		for j in range(_thruster_count):
			out[j] = clampf(float(raw_u[j] / max_abs), -1.0, 1.0)
		return out

	var desired_trans := [sway, heave, -surge, 0.0, 0.0, 0.0]
	var desired_rot := [0.0, 0.0, 0.0, pitch, -yaw, -roll]

	var u_rot := PackedFloat64Array()
	var u_trans := PackedFloat64Array()
	u_rot.resize(_thruster_count)
	u_trans.resize(_thruster_count)

	var max_rot: float = 1.0
	for j in range(_thruster_count):
		if _failed_mask[j]:
			u_rot[j] = 0.0
			u_trans[j] = 0.0
			continue
		var vr: float = 0.0
		var vt: float = 0.0
		var prow: PackedFloat64Array = _pinv[j]
		for k in range(6):
			vr += prow[k] * float(desired_rot[k])
			vt += prow[k] * float(desired_trans[k])
		u_rot[j] = vr
		u_trans[j] = vt
		max_rot = maxf(max_rot, absf(vr))

	if max_rot > 1.0:
		for j in range(_thruster_count):
			u_rot[j] /= max_rot

	var max_abs_rot: float = 0.0
	for j in range(_thruster_count):
		max_abs_rot = maxf(max_abs_rot, absf(u_rot[j]))

	var u_tot := PackedFloat64Array()
	u_tot.resize(_thruster_count)
	var any_sat: bool = false
	var max_total: float = 1.0
	for j in range(_thruster_count):
		var c: float = u_rot[j] + u_trans[j]
		u_tot[j] = c
		if absf(c) > 1.001:
			any_sat = true
		max_total = maxf(max_total, absf(c))

	# Attitude-Prioritized Headroom Saturation:
	# When attitude trim (e.g. STABILIZE holding heavy front arm) occupies vertical thrusters,
	# reserve u_rot headroom first and scale u_trans to fit the remaining [1.0 - |u_rot|] envelope!
	if any_sat and max_abs_rot > 0.05:
		var trans_scale: float = 1.0
		for j in range(_thruster_count):
			if _failed_mask[j]:
				continue
			var ur: float = u_rot[j]
			var ut: float = u_trans[j]
			if absf(ur + ut) > 1.0 and absf(ut) > 1e-4:
				var lim: float = 1.0 - ur if ut > 0.0 else -1.0 - ur
				var s_j: float = clampf(lim / ut, 0.0, 1.0)
				trans_scale = minf(trans_scale, s_j)
		for j in range(_thruster_count):
			out[j] = 0.0 if _failed_mask[j] else clampf(float(u_rot[j] + u_trans[j] * trans_scale), -1.0, 1.0)
		return out

	# Redistributed Pseudo-Inverse pass when pure translation or combined axes saturate
	if any_sat and _thruster_count >= 5:
		var locked := PackedByteArray()
		locked.resize(_thruster_count)
		locked.fill(0)
		var u_rpi := PackedFloat64Array()
		u_rpi.resize(_thruster_count)
		u_rpi.fill(0.0)

		# Target wrench achieved by the ideal linear sum
		var w_target := PackedFloat64Array()
		w_target.resize(6)
		for r in range(6):
			var s_v: float = 0.0
			for j in range(_thruster_count):
				s_v += _w_rows[r][j] * u_tot[j]
			w_target[r] = s_v

		var active_mask: Array[bool] = []
		for j in range(_thruster_count):
			active_mask.append(not _failed_mask[j])

		var converged: bool = false
		for _iter in range(2):
			var w_rem := PackedFloat64Array()
			w_rem.resize(6)
			for r in range(6):
				var used_w: float = 0.0
				for j in range(_thruster_count):
					if locked[j] == 1:
						used_w += _w_rows[r][j] * u_rpi[j]
				w_rem[r] = w_target[r] - used_w

			var p_sub: Array[PackedFloat64Array] = _compute_pinv(active_mask)
			var newly_sat: bool = false
			for j in range(_thruster_count):
				if _failed_mask[j] or locked[j] == 1:
					continue
				var uj: float = 0.0
				for r in range(6):
					uj += p_sub[j][r] * w_rem[r]
				if absf(uj) > 1.0:
					u_rpi[j] = clampf(uj, -1.0, 1.0)
					locked[j] = 1
					active_mask[j] = false
					newly_sat = true
				else:
					u_rpi[j] = uj
			if not newly_sat:
				converged = true
				break

		if converged:
			for j in range(_thruster_count):
				out[j] = 0.0 if _failed_mask[j] else clampf(float(u_rpi[j]), -1.0, 1.0)
			return out

	# Clean proportional desaturation fallback
	for j in range(_thruster_count):
		if _failed_mask[j]:
			out[j] = 0.0
		else:
			out[j] = clampf(float(u_tot[j] / max_total), -1.0, 1.0)
	return out


static func compute_authority_report(config: ROVConfig) -> Dictionary:
	var max_fx_pos: float = 0.0
	var max_fx_neg: float = 0.0
	var max_fy_pos: float = 0.0
	var max_fy_neg: float = 0.0
	var max_fz_pos: float = 0.0 # Forward (-Z)
	var max_fz_neg: float = 0.0 # Backward (+Z)

	var max_tx: float = 0.0 # Pitch
	var max_ty: float = 0.0 # Yaw
	var max_tz: float = 0.0 # Roll

	var active_count: int = 0
	var spin_balance: int = 0
	var max_power_w: float = 0.0
	for t in config.thrusters:
		if bool(t.get("failed", false)):
			continue
		active_count += 1
		spin_balance += int(t.get("spin_dir", 1))
		max_power_w += float(t.get("max_current_a", 24.0)) * config.battery_voltage_nominal

		var dir: Vector3 = ROVConfig.get_thruster_force_dir_local(t)
		var pos: Vector3 = ROVConfig.get_thruster_pos_local(t)
		var r: Vector3 = pos - config.cog_offset
		var fwd_n: float = float(t.get("max_thrust_fwd_kgf", 5.25)) * ROVConfig.GRAVITY
		var rev_n: float = float(t.get("max_thrust_rev_kgf", 4.10)) * ROVConfig.GRAVITY

		max_fx_pos += maxf(dir.x * fwd_n, -dir.x * rev_n)
		max_fx_neg += maxf(-dir.x * fwd_n, dir.x * rev_n)
		max_fy_pos += maxf(dir.y * fwd_n, -dir.y * rev_n)
		max_fy_neg += maxf(-dir.y * fwd_n, dir.y * rev_n)
		max_fz_pos += maxf(-dir.z * fwd_n, dir.z * rev_n)
		max_fz_neg += maxf(dir.z * fwd_n, -dir.z * rev_n)

		var tau_fwd: Vector3 = r.cross(dir) * fwd_n
		var tau_rev: Vector3 = r.cross(-dir) * rev_n
		max_tx += maxf(absf(tau_fwd.x), absf(tau_rev.x))
		max_ty += maxf(absf(tau_fwd.y), absf(tau_rev.y))
		max_tz += maxf(absf(tau_fwd.z), absf(tau_rev.z))

	# Estimate actuated DoF rank & controllability score
	var rank: int = 0
	var unactuated: PackedStringArray = []
	if max_fz_pos >= 1.0: rank += 1
	else: unactuated.append("İleri/Geri (Surge)")
	if minf(max_fx_pos, max_fx_neg) >= 1.0: rank += 1
	else: unactuated.append("Yana Kayma (Sway)")
	if max_fy_pos >= 1.0: rank += 1
	else: unactuated.append("Dalış/Çıkış (Heave)")
	if max_ty >= 0.05: rank += 1
	else: unactuated.append("Dönüş (Yaw)")
	if max_tx >= 0.25: rank += 1
	if max_tz >= 0.25: rank += 1

	var ctrl_score: float = clampf((float(rank) / 6.0) * 100.0, 0.0, 100.0)
	var thrust_to_weight: float = max_fz_pos / maxf(1.0, config.dry_mass_kg * ROVConfig.GRAVITY)

	return {
		"active_thrusters": active_count,
		"total_thrusters": config.thrusters.size(),
		"dof_rank": rank,
		"controllability_pct": ctrl_score,
		"spin_balance": spin_balance,
		"max_power_w": max_power_w,
		"thrust_to_weight": thrust_to_weight,
		"surge_fwd_n": max_fz_pos,
		"surge_rev_n": max_fz_neg,
		"sway_n": minf(max_fx_pos, max_fx_neg),
		"heave_up_n": max_fy_pos,
		"heave_down_n": max_fy_neg,
		"pitch_nm": max_tx,
		"yaw_nm": max_ty,
		"roll_nm": max_tz,
		"unactuated_axes": unactuated,
	}


static func _invert_6x6(m: Array[PackedFloat64Array]) -> Array[PackedFloat64Array]:
	var aug: Array[PackedFloat64Array] = []
	for i in range(6):
		var row := PackedFloat64Array()
		row.resize(12)
		for j in range(6):
			row[j] = m[i][j]
			row[j + 6] = 1.0 if i == j else 0.0
		aug.append(row)

	for col in range(6):
		var pivot_row: int = col
		var best_val: float = absf(aug[col][col])
		for r in range(col + 1, 6):
			var v: float = absf(aug[r][col])
			if v > best_val:
				best_val = v
				pivot_row = r

		if pivot_row != col:
			var tmp: PackedFloat64Array = aug[col]
			aug[col] = aug[pivot_row]
			aug[pivot_row] = tmp

		var diag: float = aug[col][col]
		if absf(diag) < 1e-12:
			diag = 1e-12
		for j in range(12):
			aug[col][j] /= diag

		for r in range(6):
			if r == col:
				continue
			var factor: float = aug[r][col]
			if absf(factor) < 1e-15:
				continue
			for j in range(12):
				aug[r][j] -= factor * aug[col][j]

	var inv: Array[PackedFloat64Array] = []
	for i in range(6):
		var r_out := PackedFloat64Array()
		r_out.resize(6)
		for j in range(6):
			r_out[j] = aug[i][j + 6]
		inv.append(r_out)
	return inv
