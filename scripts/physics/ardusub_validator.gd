class_name ArduSubValidator
extends RefCounted

## ROVLab v3 Physics × Software Cross-Validation Engine (Phase 4)
##
## Bridges the physical CAD thruster geometry (W_CAD in ArduSub NED frame)
## with the user's loaded Pixhawk ArduSub firmware/parameter mixing matrix (M_ArduSub),
## pin mapping (SERVO1..16_FUNCTION), and motor/servo directions (MOT_k_DIRECTION, SERVO_REVERSED).
##
## Closed-loop 6x6 system gain matrix:
##     G = W_CAD * D_pin_dir * M_ArduSub
##
## Axes order (standard ArduSub AP_Motors6DOF):
##     0: Roll (+right down), 1: Pitch (+nose up), 2: Yaw (+CW/starboard),
##     3: Throttle (+up),     4: Forward (+bow),   5: Lateral (+starboard)

const AXIS_NAMES: PackedStringArray = ["Roll", "Pitch", "Yaw", "Throttle", "Forward", "Lateral"]
const AXIS_NAMES_TR: PackedStringArray = ["Roll (Yalpa)", "Pitch (Yunuslama)", "Yaw (Sapma)", "Throttle (Dikey)", "Forward (İleri)", "Lateral (Yana)"]

const STANDARD_FRAME_NAMES: Dictionary = {
	0: "BlueROV1 (6 Motor)",
	1: "Vectored (BlueROV2 Standart 6 Motor)",
	2: "Vectored-6DOF (BlueROV2 Heavy 8 Motor)",
	3: "Vectored-6DOF-90 (8 Motor)",
	4: "SimpleROV-3 (3 Motor)",
	5: "SimpleROV-4 (4 Motor)",
	6: "SimpleROV-5 (5 Motor)",
	7: "CUSTOM (Özel Matris)",
}

const STANDARD_MATRICES: Dictionary = {
	1: [
		[0.0, 0.0, 1.0, 0.0, -1.0, 1.0],
		[0.0, 0.0, -1.0, 0.0, -1.0, -1.0],
		[0.0, 0.0, -1.0, 0.0, 1.0, 1.0],
		[0.0, 0.0, 1.0, 0.0, 1.0, -1.0],
		[1.0, 0.0, 0.0, -1.0, 0.0, 0.0],
		[-1.0, 0.0, 0.0, -1.0, 0.0, 0.0],
	],
	2: [
		[0.0, 0.0, 1.0, 0.0, -1.0, 1.0],
		[0.0, 0.0, -1.0, 0.0, -1.0, -1.0],
		[0.0, 0.0, -1.0, 0.0, 1.0, 1.0],
		[0.0, 0.0, 1.0, 0.0, 1.0, -1.0],
		[1.0, -1.0, 0.0, -1.0, 0.0, 0.0],
		[-1.0, -1.0, 0.0, -1.0, 0.0, 0.0],
		[1.0, 1.0, 0.0, -1.0, 0.0, 0.0],
		[-1.0, 1.0, 0.0, -1.0, 0.0, 0.0],
	],
	5: [
		[0.0, 0.0, -1.0, 0.0, 1.0, 0.0],
		[0.0, 0.0, 1.0, 0.0, 1.0, 0.0],
		[-1.0, 0.0, 0.0, 1.0, 0.0, 0.0],
		[1.0, 0.0, 0.0, 1.0, 0.0, 0.0],
	],
}


## ---------------------------------------------------------------------------
## Invoke Python Analyzer Script (scripts/tools/ardusub_firmware_analyzer.py)
## ---------------------------------------------------------------------------
static func run_python_analyzer(input_path: String, extra_param_path: String = "") -> Dictionary:
	var in_abs: String = ProjectSettings.globalize_path(input_path)
	if not FileAccess.file_exists(in_abs) and not FileAccess.file_exists(input_path):
		return {"ok": false, "error": "Dosya bulunamadı: %s" % input_path}
	var script_abs: String = ProjectSettings.globalize_path("res://scripts/tools/ardusub_firmware_analyzer.py")
	if not FileAccess.file_exists(script_abs):
		return {"ok": false, "error": "ArduSub analiz betiği bulunamadı: scripts/tools/ardusub_firmware_analyzer.py"}

	var cache_dir_abs: String = ProjectSettings.globalize_path("user://cad_cache")
	DirAccess.make_dir_recursive_absolute(cache_dir_abs)
	var unique_tag: String = "%d_%d" % [Time.get_ticks_usec(), randi() & 0xFFFF]
	var out_json_abs: String = cache_dir_abs.path_join("ardusub_analyze_%s.json" % unique_tag)
	if FileAccess.file_exists(out_json_abs):
		DirAccess.remove_absolute(out_json_abs)

	var last_err: String = ""
	for py_cmd in ["python", "python3", "py"]:
		if FileAccess.file_exists(out_json_abs):
			DirAccess.remove_absolute(out_json_abs)
		var args := PackedStringArray()
		if py_cmd == "py":
			args.append("-3")
		args.append(script_abs)
		args.append(in_abs)
		if not extra_param_path.is_empty():
			args.append("--param")
			args.append(ProjectSettings.globalize_path(extra_param_path))
		args.append("--out")
		args.append(out_json_abs)

		var out_lines: Array = []
		var exit_code: int = OS.execute(py_cmd, args, out_lines, true)
		if exit_code == 0 and FileAccess.file_exists(out_json_abs):
			var f := FileAccess.open(out_json_abs, FileAccess.READ)
			if f != null:
				var parsed: Variant = JSON.parse_string(f.get_as_text())
				f.close()
				DirAccess.remove_absolute(out_json_abs)
				if parsed is Dictionary:
					return parsed as Dictionary
		if FileAccess.file_exists(out_json_abs):
			DirAccess.remove_absolute(out_json_abs)
		last_err = "\n".join(PackedStringArray(out_lines)).strip_edges()
		if last_err.is_empty():
			last_err = "exit=%d (%s)" % [exit_code, py_cmd]

	return {"ok": false, "error": "Python ArduSub analiz hatası: %s" % last_err}


## ---------------------------------------------------------------------------
## Coordinate Conversion: Godot -> ArduSub NED & Physical Wrench W_CAD (6 x N)
## ---------------------------------------------------------------------------
static func godot_to_ned(v: Vector3) -> Vector3:
	return Vector3(-v.z, v.x, -v.y)


static func ned_to_godot(v: Vector3) -> Vector3:
	return Vector3(v.y, -v.z, -v.x)


static func compute_char_arm(config: ROVConfig) -> float:
	var s: float = 0.0
	var cnt: int = 0
	for t in config.thrusters:
		var arm: float = (ROVConfig.get_thruster_pos_local(t) - config.cog_offset).length()
		if arm > 0.02:
			s += arm
			cnt += 1
	return maxf(0.16, s / float(cnt)) if cnt > 0 else 0.25


static func build_w_cad_ardusub(config: ROVConfig, normalize_torque: bool = true) -> Array[PackedFloat64Array]:
	## Returns 6 x N wrench matrix in ArduSub axis order:
	## [0:Roll, 1:Pitch, 2:Yaw, 3:Throttle(+Up), 4:Forward(+Bow), 5:Lateral(+Right)]
	var n: int = config.thrusters.size()
	var char_arm: float = compute_char_arm(config) if normalize_torque else 1.0
	var w: Array[PackedFloat64Array] = []
	for _r in range(6):
		var row := PackedFloat64Array()
		row.resize(n)
		row.fill(0.0)
		w.append(row)

	for j in range(n):
		var t: Dictionary = config.thrusters[j]
		if bool(t.get("failed", false)):
			continue
		var pos_g: Vector3 = ROVConfig.get_thruster_pos_local(t) - config.cog_offset
		var dir_g: Vector3 = ROVConfig.get_thruster_force_dir_local(t)
		var r_ned: Vector3 = godot_to_ned(pos_g)
		var f_ned: Vector3 = godot_to_ned(dir_g)
		var tau_ned: Vector3 = r_ned.cross(f_ned) / char_arm

		w[0][j] = tau_ned.x   # Roll (+right down)
		w[1][j] = tau_ned.y   # Pitch (+nose up)
		w[2][j] = tau_ned.z   # Yaw (+CW / starboard)
		w[3][j] = -f_ned.z    # Throttle (+Up = -Z_NED = +Y_Godot)
		w[4][j] = f_ned.x     # Forward (+Bow = +X_NED = -Z_Godot)
		w[5][j] = f_ned.y     # Lateral (+Starboard = +Y_NED = +X_Godot)
	return w


static func _servo_func_to_motor_idx(func_id: int) -> int:
	if func_id >= 33 and func_id <= 40:
		return func_id - 33 # 0..7
	if func_id >= 82 and func_id <= 85:
		return func_id - 74 # 8..11
	return -1


static func build_pin_and_dir_mapping(config: ROVConfig, sw: Dictionary) -> Dictionary:
	## Maps each physical CAD motor j (0..N-1, wired to Pixhawk output channel j+1)
	## to the logical ArduSub matrix row index and combined direction sign (+1 / -1).
	var n: int = config.thrusters.size()
	var mat: Array = sw.get("motor_matrix_nx6", []) as Array
	var n_sw: int = mat.size()
	var servo_funcs: Dictionary = sw.get("servo_functions", {}) as Dictionary
	var servo_rev: Dictionary = sw.get("servo_reversed", {}) as Dictionary
	var mot_dirs: Dictionary = sw.get("mot_directions", {}) as Dictionary

	var pin_to_mat_row := PackedInt32Array()
	var eff_sign := PackedFloat64Array()
	pin_to_mat_row.resize(n)
	eff_sign.resize(n)

	var seen_motor_funcs: Dictionary = {}
	var dup_pins: PackedStringArray = []
	var missing_pins: PackedStringArray = []

	for j in range(n):
		var ch_key: String = str(j + 1)
		var mat_row: int = j
		if servo_funcs.has(ch_key):
			var fid: int = int(servo_funcs[ch_key])
			var mapped: int = _servo_func_to_motor_idx(fid)
			if mapped >= 0:
				mat_row = mapped
				if seen_motor_funcs.has(mapped):
					dup_pins.append("SERVO%d & SERVO%d -> Motor %d" % [int(seen_motor_funcs[mapped]), j + 1, mapped + 1])
				else:
					seen_motor_funcs[mapped] = j + 1
			elif fid == 0:
				mat_row = -1
				missing_pins.append("SERVO%d_FUNCTION=0 (kapalı/atanmamış)" % (j + 1))
			else:
				mat_row = -1
				missing_pins.append("SERVO%d_FUNCTION=%d (motor dışı)" % [j + 1, fid])

		var d_sign: float = 1.0
		if mat_row >= 0:
			var mot_key: String = str(mat_row + 1)
			if mot_dirs.has(mot_key) and float(mot_dirs[mot_key]) < 0.0:
				d_sign *= -1.0
		if servo_rev.has(ch_key) and int(servo_rev[ch_key]) != 0:
			d_sign *= -1.0

		pin_to_mat_row[j] = mat_row if (mat_row >= 0 and mat_row < n_sw) else -1
		eff_sign[j] = d_sign

	return {
		"pin_to_mat_row": pin_to_mat_row,
		"eff_sign": eff_sign,
		"dup_pins": dup_pins,
		"missing_pins": missing_pins,
	}


## ---------------------------------------------------------------------------
## COMPLETE 7-CHECK CLOSED-LOOP VALIDATION ENGINE
## ---------------------------------------------------------------------------
static func validate(config: ROVConfig, sw: Dictionary) -> Dictionary:
	var checks: Array[Dictionary] = []
	var mat_raw: Array = sw.get("motor_matrix_nx6", []) as Array
	var n_cad: int = config.thrusters.size()
	var n_sw: int = mat_raw.size()

	var mapping: Dictionary = build_pin_and_dir_mapping(config, sw)
	var pin_to_row: PackedInt32Array = mapping["pin_to_mat_row"]
	var eff_sign: PackedFloat64Array = mapping["eff_sign"]
	var dup_pins: PackedStringArray = mapping["dup_pins"]
	var missing_pins: PackedStringArray = mapping["missing_pins"]

	# --- CHECK 1: Firmware Identity, Motor Count & SERVO_FUNCTION Pin Mapping ---
	var c1_status: String = "PASS"
	var c1_details: PackedStringArray = []
	if bool(sw.get("is_wrong_autopilot", false)):
		c1_status = "FAIL"
		c1_details.append("KRİTİK: Yüklenen yazılım ArduSub değil (%s)!" % str(sw.get("autopilot_kind", "Bilinmeyen")))
	if n_cad == 0:
		c1_status = "FAIL"
		c1_details.append("CAD aracında hiç itici motor tanımlı değil.")
	elif n_sw == 0:
		c1_status = "WARN"
		c1_details.append("Henüz ArduSub motor matrisi yüklenmedi (.param / .apj / .hex / .bin seçin).")
	elif n_cad != n_sw:
		c1_status = "FAIL"
		c1_details.append("Motor sayısı uyuşmuyor! CAD: %d motor, Yazılım Matrisi: %d motor." % [n_cad, n_sw])
	if not dup_pins.is_empty():
		c1_status = "FAIL"
		c1_details.append("Çift pin çakışması: %s" % ", ".join(dup_pins))
	if not missing_pins.is_empty():
		if c1_status == "PASS": c1_status = "WARN"
		c1_details.append("Eksik SERVO çıkışı: %s" % ", ".join(missing_pins))
	if c1_details.is_empty():
		c1_details.append("%d CAD motoru ↔ %d yazılım motoru ve SERVO pin haritası birebir uyumlu." % [n_cad, n_sw])

	checks.append({
		"id": 1,
		"title": "1. Yazılım Kimliği, Motor Sayısı & Pin Eşleşmesi",
		"status": c1_status,
		"detail": " ".join(c1_details),
		"fix_hint": "Doğru ArduSub sürümü + FRAME_CONFIG seçin ve SERVO1..N_FUNCTION = 33..40 atayın." if c1_status != "PASS" else "",
	})

	# Compute W_CAD (6 x N) and Closed-Loop G = W_CAD * D * M (6 x 6)
	var w_cad: Array[PackedFloat64Array] = build_w_cad_ardusub(config, true)
	var g_mat: Array = []
	for _r in range(6):
		var gr := PackedFloat64Array()
		gr.resize(6)
		gr.fill(0.0)
		g_mat.append(gr)

	for c_axis in range(6):
		for r_axis in range(6):
			var acc: float = 0.0
			for j in range(n_cad):
				var mrow_idx: int = pin_to_row[j]
				if mrow_idx >= 0 and mrow_idx < n_sw:
					var row_m: Array = mat_raw[mrow_idx]
					if c_axis < row_m.size():
						acc += w_cad[r_axis][j] * eff_sign[j] * float(row_m[c_axis])
			g_mat[r_axis][c_axis] = acc

	# --- CHECK 2: Diagonal Sign & Individual Reversed ("Fighting") Motor Detection ---
	var c2_status: String = "PASS"
	var c2_issues: PackedStringArray = []
	var reversed_motors: Dictionary = {} # motor_num_1based -> axis_name

	if n_sw > 0 and n_cad > 0:
		for k in range(6):
			# Does software actually command axis k?
			var cmd_norm: float = 0.0
			for j in range(n_cad):
				var mri: int = pin_to_row[j]
				if mri >= 0 and mri < n_sw:
					var r_cmd: Array = mat_raw[mri] as Array
					if k < r_cmd.size():
						cmd_norm += absf(float(r_cmd[k]))
			if cmd_norm < 0.05:
				continue
			var g_kk: float = float(g_mat[k][k])
			if g_kk < -0.05:
				c2_status = "FAIL"
				var bad_m: PackedStringArray = []
				for j in range(n_cad):
					var mri: int = pin_to_row[j]
					if mri >= 0 and mri < n_sw:
						var r_chk: Array = mat_raw[mri] as Array
						if k >= r_chk.size():
							continue
						var contrib: float = w_cad[k][j] * eff_sign[j] * float(r_chk[k])
						if contrib < -0.04:
							var param_m: int = mri + 1
							bad_m.append("M%d" % param_m)
							reversed_motors[param_m] = AXIS_NAMES[k]
				c2_issues.append("%s ekseni TERS! (G=%.2f) — %s ters itiyor." % [AXIS_NAMES_TR[k], g_kk, ", ".join(bad_m)])
			else:
				# Even if net axis G_kk >= 0, catch individual opposing ("fighting") motors!
				for j in range(n_cad):
					var mri: int = pin_to_row[j]
					if mri >= 0 and mri < n_sw:
						var r_opp: Array = mat_raw[mri] as Array
						if k >= r_opp.size():
							continue
						var contrib: float = w_cad[k][j] * eff_sign[j] * float(r_opp[k])
						if contrib < -0.10:
							var param_m2: int = mri + 1
							c2_status = "FAIL"
							reversed_motors[param_m2] = AXIS_NAMES[k]
							c2_issues.append("M%d (SERVO%d) motoru %s ekseninde DİĞERLERİNE TERS çalışıyor (katkı=%.2f)!" % [param_m2, j + 1, AXIS_NAMES[k], contrib])
	else:
		c2_status = "WARN"
		c2_issues.append("Matris yüklenmediği için işaret kontrolü yapılamadı.")

	var rev_hint: String = ""
	if not reversed_motors.is_empty():
		var m_keys: PackedStringArray = []
		for mk in reversed_motors.keys():
			m_keys.append("MOT_%d_DIRECTION=-1" % int(mk))
		rev_hint = "Çözüm: %s yapın veya Sekme 1'de ilgili motorun üfleme yönünü 180° çevirin." % ", ".join(m_keys)

	checks.append({
		"id": 2,
		"title": "2. Eksen İşareti & Ters Bağlı Motor Kontrolü",
		"status": c2_status,
		"detail": " | ".join(c2_issues) if not c2_issues.is_empty() else "Tüm aktif eksenlerde motorlar doğru yönde itiyor (sıfır ters motor!).",
		"fix_hint": rev_hint,
		"reversed_motors": reversed_motors.keys(),
	})

	# --- CHECK 3: Off-Diagonal Cross-Axis Coupling / Leakage (>12% WARN, >28% FAIL) ---
	var c3_status: String = "PASS"
	var c3_issues: PackedStringArray = []
	var max_leak_pct: float = 0.0

	if n_sw > 0 and n_cad > 0:
		for c_ax in range(6):
			var diag_abs: float = absf(float(g_mat[c_ax][c_ax]))
			if diag_abs < 0.08:
				continue
			for r_ax in range(6):
				if r_ax == c_ax:
					continue
				var leak_pct: float = (absf(float(g_mat[r_ax][c_ax])) / diag_abs) * 100.0
				max_leak_pct = maxf(max_leak_pct, leak_pct)
				if leak_pct > 28.0:
					c3_status = "FAIL"
					c3_issues.append("+%s komutunda %%%.0f istenmeyen %s kaçağı!" % [AXIS_NAMES[c_ax], leak_pct, AXIS_NAMES[r_ax]])
				elif leak_pct > 12.0:
					if c3_status == "PASS": c3_status = "WARN"
					c3_issues.append("+%s komutunda %%%.0f %s kaçağı." % [AXIS_NAMES[c_ax], leak_pct, AXIS_NAMES[r_ax]])
	else:
		c3_status = "WARN"
		c3_issues.append("Matris bekleniyor.")

	checks.append({
		"id": 3,
		"title": "3. Eksenler Arası İstenmeyen Sapma / Kaçak",
		"status": c3_status,
		"detail": " | ".join(c3_issues) if not c3_issues.is_empty() else "Temiz eksen ayrımı! Maksimum çapraz kaçak %%%.1f (< %%12)." % max_leak_pct,
		"fix_hint": "'Matrisi Otomatik İyileştir' tuşuyla gerçek CAD açınıza özel sıfır-kaçaklı matris üretin." if c3_status != "PASS" else "",
		"max_leak_pct": max_leak_pct,
	})

	# --- CHECK 4: Rank(W_CAD) vs Rank(G) Dead Axis Detection ---
	var rank_cad: int = _matrix_rank_6xn(w_cad, n_cad)
	var rank_g: int = _matrix_rank_6x6(g_mat) if n_sw > 0 else 0
	var c4_status: String = "PASS"
	var c4_detail: String = "CAD Mekanik Rank: %d/6  |  Yazılım Kontrol Rank: %d/6." % [rank_cad, rank_g]
	if n_sw == 0:
		c4_status = "WARN"
		c4_detail = "CAD %d/6 serbestlik derecesine sahip (yazılım matrisi yüklenmedi)." % rank_cad
	elif rank_g < rank_cad:
		c4_status = "FAIL" if (rank_cad - rank_g) >= 2 else "WARN"
		c4_detail = "Ölü eksen tespit edildi! Araç mekaniği %d/6 eksen sürebiliyor ama yazılım yalnız %d/6 ekseni kullanıyor." % [rank_cad, rank_g]

	checks.append({
		"id": 4,
		"title": "4. Kontrol Edilebilirlik & Eksik/Ölü Eksen (Rank)",
		"status": c4_status,
		"detail": c4_detail,
		"fix_hint": "FRAME_CONFIG seçimini araç motor düzeniyle eşleştirin veya özel matris üretin." if c4_status != "PASS" else "",
		"rank_cad": rank_cad,
		"rank_g": rank_g,
	})

	# --- CHECK 5: Forward / Reverse Thrust Asymmetry Drift ---
	var c5_status: String = "PASS"
	var c5_detail: String = "İleri/Geri itki asimetrisi dengeli."
	if n_sw > 0 and n_cad > 0:
		var sim_fwd: Dictionary = simulate_virtual_stick(config, sw, [0.0, 0.0, 0.0, 0.0, 1.0, 0.0])
		var f_fwd: Vector3 = sim_fwd["net_force_ned_n"] as Vector3
		var t_fwd: Vector3 = sim_fwd["net_torque_ned_nm"] as Vector3
		var char_arm: float = compute_char_arm(config)
		var main_f: float = maxf(1.0, absf(f_fwd.x))
		var drift_yaw_pct: float = (absf(t_fwd.z / char_arm) / main_f) * 100.0
		var drift_lat_pct: float = (absf(f_fwd.y) / main_f) * 100.0
		var worst_asym: float = maxf(drift_yaw_pct, drift_lat_pct)
		if worst_asym > 18.0:
			c5_status = "WARN"
			c5_detail = "Tam İleri (+Fwd) komutunda motor ileri/geri itki farkından %%%.0f yanal/yaw kayması oluşuyor." % worst_asym
		else:
			c5_detail = "Asimetrik ileri/geri itki kayması düşük (%%%.1f)." % worst_asym

	checks.append({
		"id": 5,
		"title": "5. İleri/Geri İtki Asimetrisi Kayması",
		"status": c5_status,
		"detail": c5_detail,
		"fix_hint": "Simetrik motor yönleri (ön/arka çiftleri karşılıklı) kaymayı azaltır." if c5_status != "PASS" else "",
	})

	# --- CHECK 6: CW / CCW Propeller Reaction Torque Balance ---
	var spin_sum: int = 0
	for t in config.thrusters:
		if not bool(t.get("failed", false)):
			spin_sum += int(t.get("spin_dir", 1))
	var c6_status: String = "PASS" if abs(spin_sum) <= 1 else "WARN"
	checks.append({
		"id": 6,
		"title": "6. Pervane CW / CCW Reaksiyon Torku Dengesi",
		"status": c6_status,
		"detail": "CW/CCW pervane çiftleri dengeli (fark=%d)." % spin_sum if c6_status == "PASS" else "Pervane dönüş yönleri dengesiz (CW-CCW farkı=%d)! Tam gazda karşı-tork savrulması olur." % spin_sum,
		"fix_hint": "Sekme 1'de karşılıklı motorları zıt CW/CCW yapın." if c6_status != "PASS" else "",
	})

	# --- CHECK 7: PID Gains & Battery / Leak Failsafe Sanity ---
	var c7_status: String = "PASS"
	var c7_notes: PackedStringArray = []
	var params_d: Dictionary = sw.get("imported_params", sw.get("params", {})) as Dictionary
	if not params_d.is_empty():
		var rat_rll_p: float = float(params_d.get("ATC_RAT_RLL_P", -1.0))
		if rat_rll_p > 0.0:
			if config.dry_mass_kg < 6.5 and rat_rll_p > 0.45:
				c7_status = "WARN"
				c7_notes.append("Hafif araçta (%.1f kg) ATC_RAT_RLL_P=%.2f çok yüksek (salınım riski)." % [config.dry_mass_kg, rat_rll_p])
			elif config.dry_mass_kg > 25.0 and rat_rll_p < 0.06:
				c7_status = "WARN"
				c7_notes.append("Ağır araçta (%.1f kg) ATC_RAT_RLL_P=%.2f çok düşük (yavaş tepki)." % [config.dry_mass_kg, rat_rll_p])
		var batt_crt: float = float(params_d.get("BATT_CRT_VOLT", -1.0))
		if batt_crt > 0.0 and batt_crt >= config.battery_voltage_nominal * 0.96:
			c7_status = "FAIL"
			c7_notes.append("BATT_CRT_VOLT (%.1fV) nominal batarya voltajına (%.1fV) çok yakın/yüksek — anında failsafe tetiklenir!" % [batt_crt, config.battery_voltage_nominal])
		if params_d.has("FS_LEAK_ENABLE") and int(params_d["FS_LEAK_ENABLE"]) == 0:
			if c7_status == "PASS": c7_status = "WARN"
			c7_notes.append("FS_LEAK_ENABLE=0 (su sızıntısı koruması kapalı).")
	if c7_notes.is_empty():
		c7_notes.append("PID kazançları ve batarya/sızıntı failsafe limitleri %.1f kg araç için güvenli aralıkta." % config.dry_mass_kg)

	checks.append({
		"id": 7,
		"title": "7. PID Kazanç & Batarya / Sızıntı Failsafe Kontrolü",
		"status": c7_status,
		"detail": " | ".join(c7_notes),
		"fix_hint": "Batarya hücre sayısına göre BATT_LOW_VOLT / BATT_CRT_VOLT ve FS_LEAK_ENABLE=1 ayarlayın." if c7_status != "PASS" else "",
	})

	var fails: int = 0
	var warns: int = 0
	for ch in checks:
		if str(ch["status"]) == "FAIL":
			fails += 1
		elif str(ch["status"]) == "WARN":
			warns += 1

	var overall: String = "FAIL" if fails > 0 else ("WARN" if warns > 0 else "PASS")
	var score: float = clampf(100.0 - float(fails) * 24.0 - float(warns) * 8.0, 0.0, 100.0)
	return {
		"overall": overall,
		"score": score,
		"fail_count": fails,
		"warn_count": warns,
		"pass_count": checks.size() - fails - warns,
		"checks": checks,
		"gain_matrix_6x6": g_mat,
		"rank_cad": rank_cad,
		"rank_g": rank_g,
	}


## ---------------------------------------------------------------------------
## AUTO-OPTIMIZE ARDUSUB N x 6 MATRIX DIRECTLY FROM CAD GEOMETRY!
## ---------------------------------------------------------------------------
static func optimize_matrix_from_cad(config: ROVConfig) -> Array:
	var n: int = config.thrusters.size()
	if n == 0:
		return []
	var w_cad: Array[PackedFloat64Array] = build_w_cad_ardusub(config, true)
	# Damped Right Pseudoinverse with L2 regularization (extra damping on pitch/roll to suppress leakage):
	# M_raw = W^T * (W * W^T + diag(lambda_i^2))^-1 (N x 6)
	var a_mat: Array[PackedFloat64Array] = []
	for i in range(6):
		var r := PackedFloat64Array()
		r.resize(6)
		var lam2_i: float = (0.08 * 0.08) if i == 1 else (0.045 * 0.045)
		for k in range(6):
			var s: float = 0.0
			for j in range(n):
				s += w_cad[i][j] * w_cad[k][j]
			if i == k:
				s += lam2_i
			r[k] = s
		a_mat.append(r)

	var a_inv: Array[PackedFloat64Array] = _invert_6x6(a_mat)
	var m_raw: Array = []
	for j in range(n):
		var row: Array = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
		for k in range(6):
			var acc: float = 0.0
			for i in range(6):
				acc += w_cad[i][j] * a_inv[i][k]
			row[k] = acc
		m_raw.append(row)

	# Normalize each column to [-1.0, +1.0], zeroing weak unactuated columns & numerical dust
	for k in range(6):
		# Check self-authority before keeping column
		var self_g: float = 0.0
		for j in range(n):
			self_g += w_cad[k][j] * float((m_raw[j] as Array)[k])
		var max_c: float = 0.0
		for j in range(n):
			max_c = maxf(max_c, absf(float((m_raw[j] as Array)[k])))
		var min_auth: float = 0.14 if k == 1 else 0.08
		if self_g < min_auth or max_c < 1e-4:
			for j in range(n):
				(m_raw[j] as Array)[k] = 0.0
		else:
			for j in range(n):
				var v: float = clampf(float((m_raw[j] as Array)[k]) / max_c, -1.0, 1.0)
				if absf(v) < 0.025:
					v = 0.0
				(m_raw[j] as Array)[k] = snappedf(clampf(v, -1.0, 1.0), 0.001)
	return m_raw


## ---------------------------------------------------------------------------
## LIVE 6-DOF VIRTUAL STICK SIMULATOR (Per-Motor PWM + True 3D Force/Torque)
## ---------------------------------------------------------------------------
static func simulate_virtual_stick(config: ROVConfig, sw: Dictionary, stick_rpytfl: Array) -> Dictionary:
	var n: int = config.thrusters.size()
	var mat_raw: Array = sw.get("motor_matrix_nx6", []) as Array
	var mapping: Dictionary = build_pin_and_dir_mapping(config, sw)
	var pin_to_row: PackedInt32Array = mapping["pin_to_mat_row"]
	var eff_sign: PackedFloat64Array = mapping["eff_sign"]

	var pwms := PackedFloat32Array()
	var thrusts_n := PackedFloat32Array()
	pwms.resize(n)
	thrusts_n.resize(n)
	pwms.fill(1500.0)
	thrusts_n.fill(0.0)

	var net_f_godot := Vector3.ZERO
	var net_t_godot := Vector3.ZERO

	for j in range(n):
		var t: Dictionary = config.thrusters[j]
		if bool(t.get("failed", false)):
			continue
		var mri: int = pin_to_row[j]
		var u: float = 0.0
		if mri >= 0 and mri < mat_raw.size():
			var row_m: Array = mat_raw[mri]
			for k in range(mini(6, mini(row_m.size(), stick_rpytfl.size()))):
				u += float(row_m[k]) * float(stick_rpytfl[k])
		u = clampf(u * eff_sign[j], -1.0, 1.0)
		pwms[j] = 1500.0 + u * 400.0

		var max_f_n: float = float(t.get("max_thrust_fwd_kgf", 5.25)) * ROVConfig.GRAVITY if u >= 0.0 else float(t.get("max_thrust_rev_kgf", 4.10)) * ROVConfig.GRAVITY
		var f_scalar: float = u * max_f_n
		thrusts_n[j] = f_scalar
		var dir_g: Vector3 = ROVConfig.get_thruster_force_dir_local(t)
		var r_g: Vector3 = ROVConfig.get_thruster_pos_local(t) - config.cog_offset
		var f_vec: Vector3 = dir_g * f_scalar
		net_f_godot += f_vec
		net_t_godot += r_g.cross(f_vec)

	return {
		"motor_pwms": pwms,
		"motor_thrusts_n": thrusts_n,
		"net_force_godot_n": net_f_godot,
		"net_torque_godot_nm": net_t_godot,
		"net_force_ned_n": godot_to_ned(net_f_godot),
		"net_torque_ned_nm": godot_to_ned(net_t_godot),
	}


## ---------------------------------------------------------------------------
## 3 EXPORTERS: Verified .param, ArduSub AP_Motors6DOF.cpp & custom_motors.lua
## ---------------------------------------------------------------------------
static func export_verified_param(config: ROVConfig, sw: Dictionary) -> String:
	var lines: PackedStringArray = [
		"# ROVLab v3 Verified ArduSub Parameters — %s" % config.design_name,
		"# SysID\tCompID\tName\tValue\tType",
	]
	var fc: int = int(sw.get("frame_config", 7))
	if fc < 0: fc = 7
	lines.append("1\t1\tFRAME_CONFIG\t%d\t6" % fc)
	var mot_dirs: Dictionary = sw.get("mot_directions", {}) as Dictionary
	var servo_funcs: Dictionary = sw.get("servo_functions", {}) as Dictionary
	var servo_rev: Dictionary = sw.get("servo_reversed", {}) as Dictionary
	var emitted_mot_dirs: Dictionary = {}
	for i in range(config.thrusters.size()):
		var ch: int = i + 1
		var ch_key: String = str(ch)
		var func_id: int = int(servo_funcs[ch_key]) if servo_funcs.has(ch_key) else ((32 + ch) if ch <= 8 else (73 + ch))
		lines.append("1\t1\tSERVO%d_FUNCTION\t%d\t2" % [ch, func_id])
		var mapped_m: int = _servo_func_to_motor_idx(func_id)
		var mot_num: int = (mapped_m + 1) if mapped_m >= 0 else ch
		if mapped_m >= 0 and not emitted_mot_dirs.has(mot_num):
			var d_val: int = int(mot_dirs.get(str(mot_num), 1))
			lines.append("1\t1\tMOT_%d_DIRECTION\t%d\t2" % [mot_num, d_val])
			emitted_mot_dirs[mot_num] = true
		if int(servo_rev.get(ch_key, 0)) != 0:
			lines.append("1\t1\tSERVO%d_REVERSED\t1\t2" % ch)
	lines.append("1\t1\tBATT_CAPACITY\t%d\t6" % int(round(config.battery_capacity_ah * 1000.0)))
	lines.append("1\t1\tFS_LEAK_ENABLE\t1\t2")
	return "\n".join(lines) + "\n"


static func export_ardusub_cpp(config: ROVConfig, sw: Dictionary) -> String:
	var mat: Array = sw.get("motor_matrix_nx6", []) as Array
	var lines: PackedStringArray = [
		"// ROVLab v3 Generated AP_Motors6DOF::setup_motors() — SUB_FRAME_CUSTOM",
		"// Vehicle: %s (%d thrusters)" % [config.design_name, mat.size()],
		"case SUB_FRAME_CUSTOM:",
		"    _frame_class_string = \"CUSTOM\";",
		"    _frame_type_string = \"%s\";" % config.design_name.replace("\"", ""),
	]
	for i in range(mat.size()):
		var r: Array = mat[i]
		if r.size() < 6:
			continue
		lines.append(
			"    add_motor_raw_6dof(AP_MOTORS_MOT_%d, %6.3ff, %6.3ff, %6.3ff, %6.3ff, %6.3ff, %6.3ff, %d);"
			% [i + 1, float(r[0]), float(r[1]), float(r[2]), float(r[3]), float(r[4]), float(r[5]), i + 1]
		)
	lines.append("    break;")
	return "\n".join(lines) + "\n"


static func export_ardusub_lua(config: ROVConfig, sw: Dictionary) -> String:
	var mat: Array = sw.get("motor_matrix_nx6", []) as Array
	var lines: PackedStringArray = [
		"-- ROVLab v3 Generated ArduSub Custom Motor Matrix (Lua Script)",
		"-- Place in SD Card: APM/scripts/custom_motors.lua and set SCR_ENABLE=1, FRAME_CONFIG=7",
		"-- Vehicle: %s" % config.design_name,
		"local function setup_custom_motors()",
	]
	for i in range(mat.size()):
		var r: Array = mat[i]
		if r.size() < 6:
			continue
		lines.append(
			"    Motors_6DoF:add_motor(%d, %.3f, %.3f, %.3f, %.3f, %.3f, %.3f, %d)"
			% [i, float(r[0]), float(r[1]), float(r[2]), float(r[3]), float(r[4]), float(r[5]), i + 1]
		)
	lines.append("    gcs:send_text(6, \"ROVLab custom %d-motor matrix loaded!\")" % mat.size())
	lines.append("end")
	lines.append("setup_custom_motors()")
	return "\n".join(lines) + "\n"


## ---------------------------------------------------------------------------
## LINEAR ALGEBRA HELPERS (6x6 Invert & Numerical Matrix Rank)
## ---------------------------------------------------------------------------
static func _invert_6x6(mat: Array[PackedFloat64Array]) -> Array[PackedFloat64Array]:
	var aug: Array[PackedFloat64Array] = []
	for i in range(6):
		var row := PackedFloat64Array()
		row.resize(12)
		for k in range(6):
			row[k] = mat[i][k]
			row[k + 6] = 1.0 if i == k else 0.0
		aug.append(row)

	for col in range(6):
		var pivot_r: int = col
		var best: float = absf(aug[col][col])
		for r in range(col + 1, 6):
			var v: float = absf(aug[r][col])
			if v > best:
				best = v
				pivot_r = r
		if pivot_r != col:
			var tmp: PackedFloat64Array = aug[col]
			aug[col] = aug[pivot_r]
			aug[pivot_r] = tmp
		var piv_row: PackedFloat64Array = aug[col]
		var piv: float = piv_row[col]
		if absf(piv) < 1e-11:
			continue
		for k in range(12):
			piv_row[k] /= piv
		aug[col] = piv_row
		for r in range(6):
			if r == col:
				continue
			var target_row: PackedFloat64Array = aug[r]
			var fac: float = target_row[col]
			if absf(fac) > 1e-13:
				for k in range(12):
					target_row[k] -= fac * piv_row[k]
				aug[r] = target_row

	var inv: Array[PackedFloat64Array] = []
	for i in range(6):
		var row := PackedFloat64Array()
		row.resize(6)
		for k in range(6):
			row[k] = aug[i][k + 6]
		inv.append(row)
	return inv


static func _matrix_rank_6xn(rows: Array[PackedFloat64Array], ncols: int) -> int:
	if ncols <= 0:
		return 0
	var a: Array[PackedFloat64Array] = []
	for r in range(6):
		var cp := PackedFloat64Array()
		cp.resize(ncols)
		for c in range(ncols):
			cp[c] = rows[r][c]
		a.append(cp)
	var rank: int = 0
	var row_i: int = 0
	for col in range(ncols):
		if row_i >= 6:
			break
		var piv_r: int = row_i
		var max_v: float = absf(a[row_i][col])
		for r in range(row_i + 1, 6):
			var v: float = absf(a[r][col])
			if v > max_v:
				max_v = v
				piv_r = r
		if max_v < 0.04:
			continue
		if piv_r != row_i:
			var t: PackedFloat64Array = a[row_i]
			a[row_i] = a[piv_r]
			a[piv_r] = t
		var r_piv: PackedFloat64Array = a[row_i]
		var piv: float = r_piv[col]
		for r in range(row_i + 1, 6):
			var r_cur: PackedFloat64Array = a[r]
			var fac: float = r_cur[col] / piv
			for c in range(col, ncols):
				r_cur[c] -= fac * r_piv[c]
			a[r] = r_cur
		rank += 1
		row_i += 1
	return rank


static func _matrix_rank_6x6(g_mat: Array) -> int:
	var rows: Array[PackedFloat64Array] = []
	for r in range(6):
		rows.append(g_mat[r] as PackedFloat64Array)
	return _matrix_rank_6xn(rows, 6)
