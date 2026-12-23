class_name MAVLinkParams
extends RefCounted

## Authentic ArduSub 4.1 Parameter Store for QGroundControl & BlueOS Cockpit:
##   - ArduPilot encodes ALL PARAM_VALUE / PARAM_SET numeric values as IEEE-754 floats
##     while param_type advertises MAV_PARAM_TYPE (INT8=2, INT16=4, INT32=6, REAL32=9).
##   - Two-way synchronized with ROVVehicle, ROVConfig (PID gains, thrusters, battery)
##     and ArduSub JSButton BTN0..15_FUNCTION / BTN0..15_SFUNCTION tables.

const MAV_PARAM_TYPE_INT8: int = 2
const MAV_PARAM_TYPE_INT16: int = 4
const MAV_PARAM_TYPE_INT32: int = 6
const MAV_PARAM_TYPE_REAL32: int = 9

# Official ArduSub JSButton::button_function_t codes
const BTN_FN_DISABLED: int = 0
const BTN_FN_SHIFT: int = 1
const BTN_FN_ARM_TOGGLE: int = 2
const BTN_FN_ARM: int = 3
const BTN_FN_DISARM: int = 4
const BTN_FN_MODE_MANUAL: int = 5
const BTN_FN_MODE_STABILIZE: int = 6
const BTN_FN_MODE_DEPTH_HOLD: int = 7
const BTN_FN_MODE_POSHOLD: int = 8
const BTN_FN_MODE_AUTO: int = 9
const BTN_FN_MODE_SURFACE: int = 10
const BTN_FN_MODE_GUIDED: int = 11
const BTN_FN_MODE_ALTHOLD_TERRAIN: int = 12
const BTN_FN_MOUNT_CENTER: int = 21
const BTN_FN_MOUNT_TILT_UP: int = 22
const BTN_FN_MOUNT_TILT_DOWN: int = 23
const BTN_FN_LIGHTS1_CYCLE: int = 31
const BTN_FN_LIGHTS1_BRIGHTER: int = 32
const BTN_FN_LIGHTS1_DIMMER: int = 33
const BTN_FN_GAIN_TOGGLE: int = 41
const BTN_FN_GAIN_INC: int = 42
const BTN_FN_GAIN_DEC: int = 43
const BTN_FN_SERVO1_MIN: int = 51     # Gripper Open
const BTN_FN_SERVO1_MAX: int = 52     # Gripper Close
const BTN_FN_SERVO1_TOGGLE: int = 53  # Gripper / Active Tool
const BTN_FN_ROLL_PITCH_TOGGLE: int = 71
const BTN_FN_CUSTOM_LASERS: int = 81
const BTN_FN_CUSTOM_PHOTO: int = 82
const BTN_FN_CUSTOM_TOOL_CYCLE: int = 83

var param_order: Array[String] = []
var param_defs: Dictionary = {}


func _init() -> void:
	_build_defaults()


func _add(name_id: String, ptype: int, val: float, min_v: float = -1e9, max_v: float = 1e9) -> void:
	if not param_defs.has(name_id):
		param_order.append(name_id)
	param_defs[name_id] = {
		"name": name_id,
		"type": ptype,
		"value": float(roundi(val)) if ptype != MAV_PARAM_TYPE_REAL32 else val,
		"min": min_v,
		"max": max_v,
	}


func _build_defaults() -> void:
	param_order.clear()
	param_defs.clear()

	# System & Frame
	_add("FORMAT_VERSION", MAV_PARAM_TYPE_INT16, 13.0, 0.0, 999.0)
	_add("SYSID_THISMAV", MAV_PARAM_TYPE_INT16, 1.0, 1.0, 255.0)
	_add("SYSID_MYGCS", MAV_PARAM_TYPE_INT16, 255.0, 1.0, 255.0)
	_add("FRAME_CONFIG", MAV_PARAM_TYPE_INT8, 1.0, 0.0, 7.0)
	_add("BRD_SAFETYENABLE", MAV_PARAM_TYPE_INT8, 0.0, 0.0, 1.0)
	_add("ARMING_CHECK", MAV_PARAM_TYPE_INT32, 1.0, 0.0, 65535.0)

	# Motor directions (1 = Normal, -1 = Reversed) for up to 12 motors
	for mi in range(1, 13):
		_add("MOT_%d_DIRECTION" % mi, MAV_PARAM_TYPE_INT8, 1.0, -1.0, 1.0)
	# SERVO1..8 motor output functions (33..40 = Motor1..8) & reversed flags
	for si in range(1, 9):
		_add("SERVO%d_FUNCTION" % si, MAV_PARAM_TYPE_INT16, float(32 + si), 0.0, 200.0)
		_add("SERVO%d_REVERSED" % si, MAV_PARAM_TYPE_INT8, 0.0, 0.0, 1.0)

	# Joystick & Pilot Gains
	_add("JS_GAIN_DEFAULT", MAV_PARAM_TYPE_REAL32, 0.50, 0.1, 1.0)
	_add("JS_GAIN_MIN", MAV_PARAM_TYPE_REAL32, 0.25, 0.05, 0.9)
	_add("JS_GAIN_MAX", MAV_PARAM_TYPE_REAL32, 1.0, 0.2, 1.0)
	_add("JS_GAIN_STEPS", MAV_PARAM_TYPE_INT8, 4.0, 1.0, 10.0)
	_add("JS_THR_GAIN", MAV_PARAM_TYPE_REAL32, 1.0, 0.1, 1.5)
	_add("PILOT_SPEED_UP", MAV_PARAM_TYPE_REAL32, 100.0, 10.0, 500.0)
	_add("PILOT_SPEED_DN", MAV_PARAM_TYPE_REAL32, 100.0, 10.0, 500.0)
	_add("PILOT_ACCEL_Z", MAV_PARAM_TYPE_REAL32, 250.0, 20.0, 1000.0)

	# ArduSub Default Mode-3 Button Table (BTN0..15)
	var btn_def: Array[int] = [
		BTN_FN_MODE_DEPTH_HOLD,   # BTN0 (A)
		BTN_FN_MODE_STABILIZE,    # BTN1 (B)
		BTN_FN_MODE_MANUAL,       # BTN2 (X)
		BTN_FN_SERVO1_TOGGLE,     # BTN3 (Y)
		BTN_FN_DISARM,            # BTN4 (Back)
		BTN_FN_DISABLED,          # BTN5 (Guide)
		BTN_FN_ARM,               # BTN6 (Start)
		BTN_FN_ROLL_PITCH_TOGGLE, # BTN7 (L3)
		BTN_FN_SHIFT,             # BTN8 (L1/LB)
		BTN_FN_CUSTOM_PHOTO,      # BTN9 (R1/RB)
		BTN_FN_DISABLED,          # BTN10 (R3)
		BTN_FN_MOUNT_TILT_UP,     # BTN11 (DPad Up)
		BTN_FN_MOUNT_TILT_DOWN,   # BTN12 (DPad Down)
		BTN_FN_GAIN_DEC,          # BTN13 (DPad Left)
		BTN_FN_GAIN_INC,          # BTN14 (DPad Right)
		BTN_FN_MOUNT_CENTER,      # BTN15 (Aux)
	]
	var btn_sdef: Array[int] = [
		BTN_FN_MODE_POSHOLD,      # BTN0 Shift
		BTN_FN_MODE_AUTO,         # BTN1 Shift
		BTN_FN_MODE_GUIDED,       # BTN2 Shift
		BTN_FN_CUSTOM_TOOL_CYCLE, # BTN3 Shift
		BTN_FN_DISABLED,          # BTN4 Shift
		BTN_FN_DISABLED,          # BTN5 Shift
		BTN_FN_ARM_TOGGLE,        # BTN6 Shift
		BTN_FN_DISABLED,          # BTN7 Shift
		BTN_FN_SHIFT,             # BTN8 Shift
		BTN_FN_CUSTOM_LASERS,     # BTN9 Shift
		BTN_FN_DISABLED,          # BTN10 Shift
		BTN_FN_LIGHTS1_BRIGHTER,  # BTN11 Shift
		BTN_FN_LIGHTS1_DIMMER,    # BTN12 Shift
		BTN_FN_SERVO1_MIN,        # BTN13 Shift (Open)
		BTN_FN_SERVO1_MAX,        # BTN14 Shift (Close)
		BTN_FN_MODE_SURFACE,      # BTN15 Shift
	]
	for bi in range(16):
		_add("BTN%d_FUNCTION" % bi, MAV_PARAM_TYPE_INT8, float(btn_def[bi]), 0.0, 127.0)
		_add("BTN%d_SFUNCTION" % bi, MAV_PARAM_TYPE_INT8, float(btn_sdef[bi]), 0.0, 127.0)

	# Camera / Lights / Servos
	_add("CAM_TILT_STEP", MAV_PARAM_TYPE_REAL32, 5.0, 0.5, 45.0)
	_add("LIGHTS_STEP", MAV_PARAM_TYPE_REAL32, 25.0, 1.0, 100.0)
	_add("MNT1_TYPE", MAV_PARAM_TYPE_INT8, 1.0, 0.0, 10.0)
	_add("MNT1_PITCH_MIN", MAV_PARAM_TYPE_REAL32, -5500.0, -9000.0, 0.0)
	_add("MNT1_PITCH_MAX", MAV_PARAM_TYPE_REAL32, 5500.0, 0.0, 9000.0)
	_add("SERVO9_FUNCTION", MAV_PARAM_TYPE_INT16, 59.0, 0.0, 200.0)
	_add("SERVO10_FUNCTION", MAV_PARAM_TYPE_INT16, 28.0, 0.0, 200.0)
	_add("RC9_MIN", MAV_PARAM_TYPE_INT16, 1100.0, 800.0, 1500.0)
	_add("RC9_MAX", MAV_PARAM_TYPE_INT16, 1900.0, 1500.0, 2200.0)
	_add("RC10_MIN", MAV_PARAM_TYPE_INT16, 1100.0, 800.0, 1500.0)
	_add("RC10_MAX", MAV_PARAM_TYPE_INT16, 1900.0, 1500.0, 2200.0)

	# Attitude / Depth / Position PIDs
	_add("ATC_ANG_RLL_P", MAV_PARAM_TYPE_REAL32, 1.65, 0.1, 10.0)
	_add("ATC_ANG_PIT_P", MAV_PARAM_TYPE_REAL32, 1.65, 0.1, 10.0)
	_add("ATC_RAT_RLL_D", MAV_PARAM_TYPE_REAL32, 0.46, 0.0, 4.0)
	_add("ATC_RAT_PIT_D", MAV_PARAM_TYPE_REAL32, 0.46, 0.0, 4.0)
	_add("ATC_ANG_YAW_P", MAV_PARAM_TYPE_REAL32, 1.28, 0.1, 8.0)
	_add("ATC_RAT_YAW_D", MAV_PARAM_TYPE_REAL32, 0.44, 0.0, 4.0)
	_add("PSC_POSZ_P", MAV_PARAM_TYPE_REAL32, 1.38, 0.1, 8.0)
	_add("PSC_ACCZ_I", MAV_PARAM_TYPE_REAL32, 0.42, 0.0, 4.0)
	_add("PSC_VELZ_P", MAV_PARAM_TYPE_REAL32, 0.92, 0.0, 6.0)
	_add("PSC_POSXY_P", MAV_PARAM_TYPE_REAL32, 1.18, 0.1, 8.0)
	_add("PSC_VELXY_P", MAV_PARAM_TYPE_REAL32, 0.44, 0.0, 4.0)
	_add("PSC_VELXY_D", MAV_PARAM_TYPE_REAL32, 1.06, 0.0, 6.0)

	# Battery, Sensors & Failsafes
	_add("BATT_MONITOR", MAV_PARAM_TYPE_INT8, 4.0, 0.0, 30.0)
	_add("BATT_CAPACITY", MAV_PARAM_TYPE_REAL32, 18000.0, 500.0, 100000.0)
	_add("BATT_LOW_VOLT", MAV_PARAM_TYPE_REAL32, 13.2, 6.0, 30.0)
	_add("BATT_CRT_VOLT", MAV_PARAM_TYPE_REAL32, 12.4, 6.0, 30.0)
	_add("FS_BATT_ENABLE", MAV_PARAM_TYPE_INT8, 1.0, 0.0, 3.0)
	_add("FS_LEAK_ENABLE", MAV_PARAM_TYPE_INT8, 1.0, 0.0, 3.0)
	_add("FS_PILOT_INPUT", MAV_PARAM_TYPE_INT8, 1.0, 0.0, 2.0)
	_add("FS_PILOT_TIMEOUT", MAV_PARAM_TYPE_REAL32, 3.0, 0.2, 30.0)
	_add("FS_TEMP_ENABLE", MAV_PARAM_TYPE_INT8, 1.0, 0.0, 2.0)
	_add("FS_TEMP_MAX", MAV_PARAM_TYPE_REAL32, 85.0, 40.0, 120.0)
	_add("FS_EKF_ACTION", MAV_PARAM_TYPE_INT8, 0.0, 0.0, 3.0)
	_add("BARO_PRIMARY", MAV_PARAM_TYPE_INT8, 1.0, 0.0, 2.0)
	_add("RNGFND1_TYPE", MAV_PARAM_TYPE_INT8, 1.0, 0.0, 40.0)
	_add("RNGFND1_ORIENT", MAV_PARAM_TYPE_INT8, 25.0, 0.0, 40.0)
	_add("SURFACE_DEPTH", MAV_PARAM_TYPE_REAL32, -10.0, -200.0, 0.0)
	_add("WPNAV_SPEED", MAV_PARAM_TYPE_REAL32, 120.0, 10.0, 500.0)
	_add("WPNAV_RADIUS", MAV_PARAM_TYPE_REAL32, 100.0, 10.0, 1000.0)


func get_count() -> int:
	return param_order.size()


func get_param_value(name_id: String, fallback: float = 0.0) -> float:
	if param_defs.has(name_id):
		var d: Dictionary = param_defs[name_id] as Dictionary
		return float(d["value"])
	return fallback


func get_param_by_index(idx: int) -> Dictionary:
	if idx < 0 or idx >= param_order.size():
		return {}
	var pname: String = param_order[idx]
	var d: Dictionary = (param_defs[pname] as Dictionary).duplicate()
	d["index"] = idx
	d["count"] = param_order.size()
	return d


func get_param_by_name(param_id: String) -> Dictionary:
	var clean_id: String = param_id.strip_edges()
	var idx: int = param_order.find(clean_id)
	if idx < 0:
		return {}
	return get_param_by_index(idx)


func is_shift_held(buttons_mask: int) -> bool:
	for bi in range(16):
		if (buttons_mask & (1 << bi)) != 0:
			var fn: int = int(get_param_value("BTN%d_FUNCTION" % bi, 0.0))
			if fn == BTN_FN_SHIFT:
				return true
	return false


func get_button_function(btn_idx: int, shifted: bool) -> int:
	if btn_idx < 0 or btn_idx > 15:
		return BTN_FN_DISABLED
	var key: String = "BTN%d_SFUNCTION" % btn_idx if shifted else "BTN%d_FUNCTION" % btn_idx
	return int(roundi(get_param_value(key, 0.0)))


func sync_from_rov(rov: ROVVehicle) -> void:
	if rov == null or rov.config == null:
		return
	var cfg: ROVConfig = rov.config
	var sw: Dictionary = cfg.ardusub_software
	var frame_v: float = 1.0
	if int(sw.get("frame_config", -1)) >= 0:
		frame_v = float(int(sw["frame_config"]))
	elif cfg.variant_id == "bluerov2_heavy" or cfg.thrusters.size() >= 8:
		frame_v = 2.0
	elif cfg.thrusters.size() <= 4:
		frame_v = 0.0
	_set_cached("FRAME_CONFIG", frame_v)
	_set_cached("JS_GAIN_DEFAULT", rov.pilot_gain)
	_set_cached("BATT_CAPACITY", cfg.battery_capacity_ah * 1000.0)

	var sw_dirs: Dictionary = sw.get("mot_directions", {}) as Dictionary
	var sw_sfuncs: Dictionary = sw.get("servo_functions", {}) as Dictionary
	var sw_srev: Dictionary = sw.get("servo_reversed", {}) as Dictionary
	for mi in range(12):
		var mkey: String = str(mi + 1)
		var dir_v: float = 1.0
		if sw_dirs.has(mkey):
			dir_v = -1.0 if float(sw_dirs[mkey]) < 0.0 else 1.0
		elif mi < cfg.thrusters.size():
			dir_v = -1.0 if bool(cfg.thrusters[mi].get("reversed", false)) else 1.0
		_set_cached("MOT_%d_DIRECTION" % (mi + 1), dir_v)
		if mi < 8:
			if sw_sfuncs.has(mkey):
				_set_cached("SERVO%d_FUNCTION" % (mi + 1), float(sw_sfuncs[mkey]))
			if sw_srev.has(mkey):
				_set_cached("SERVO%d_REVERSED" % (mi + 1), float(sw_srev[mkey]))

	# Merge any imported .param keys directly into live QGC/Cockpit parameter store!
	var imp_params: Dictionary = sw.get("imported_params", {}) as Dictionary
	for pk in imp_params.keys():
		var pks: String = str(pk)
		if param_defs.has(pks):
			_set_cached(pks, float(imp_params[pk]))
		elif pks.length() <= 16:
			_add(pks, MAV_PARAM_TYPE_REAL32, float(imp_params[pk]))

	var gains: Dictionary = cfg.pid_gains
	_set_cached("ATC_ANG_RLL_P", float(gains.get("att_p", 1.65)))
	_set_cached("ATC_ANG_PIT_P", float(gains.get("att_p", 1.65)))
	_set_cached("ATC_RAT_RLL_D", float(gains.get("att_d", 0.46)))
	_set_cached("ATC_RAT_PIT_D", float(gains.get("att_d", 0.46)))
	_set_cached("ATC_ANG_YAW_P", float(gains.get("yaw_p", 1.28)))
	_set_cached("ATC_RAT_YAW_D", float(gains.get("yaw_d", 0.44)))
	_set_cached("PSC_POSZ_P", float(gains.get("depth_p", 1.38)))
	_set_cached("PSC_ACCZ_I", float(gains.get("depth_i", 0.42)))
	_set_cached("PSC_VELZ_P", float(gains.get("depth_d", 0.92)))
	_set_cached("PSC_POSXY_P", float(gains.get("pos_p", 1.18)))
	_set_cached("PSC_VELXY_P", float(gains.get("pos_i", 0.44)))
	_set_cached("PSC_VELXY_D", float(gains.get("pos_d", 1.06)))


func set_param(param_id: String, raw_val: float, rov: ROVVehicle) -> Dictionary:
	var clean_id: String = param_id.strip_edges()
	if not param_defs.has(clean_id) or is_nan(raw_val) or is_inf(raw_val):
		return {}
	var entry: Dictionary = param_defs[clean_id] as Dictionary
	var ptype: int = int(entry["type"])
	var clamped_v: float = clampf(raw_val, float(entry["min"]), float(entry["max"]))
	if ptype != MAV_PARAM_TYPE_REAL32:
		clamped_v = float(roundi(clamped_v))
	if clean_id.begins_with("MOT_") and clean_id.ends_with("_DIRECTION"):
		clamped_v = -1.0 if clamped_v < 0.0 else 1.0
	entry["value"] = clamped_v

	# Live two-way propagation to ROVVehicle / ROVConfig
	if rov != null:
		if clean_id == "JS_GAIN_DEFAULT":
			var g_min: float = get_param_value("JS_GAIN_MIN", 0.25)
			var g_max: float = get_param_value("JS_GAIN_MAX", 1.0)
			rov.pilot_gain = clampf(clamped_v, g_min, g_max)
			entry["value"] = rov.pilot_gain
		elif clean_id == "BATT_CAPACITY" and rov.config != null:
			rov.config.battery_capacity_ah = maxf(0.5, clamped_v * 0.001)
		elif clean_id.begins_with("MOT_") and clean_id.ends_with("_DIRECTION") and rov.config != null:
			var mid_str: String = clean_id.trim_prefix("MOT_").trim_suffix("_DIRECTION")
			var m_num: int = int(mid_str) - 1
			if m_num >= 0 and m_num < rov.config.thrusters.size():
				rov.config.thrusters[m_num]["reversed"] = (clamped_v < 0.0)
				var md: Dictionary = rov.config.ardusub_software.get("mot_directions", {}) as Dictionary
				md[str(m_num + 1)] = -1 if clamped_v < 0.0 else 1
				rov.config.ardusub_software["mot_directions"] = md
				rov.mixer.rebuild(rov.config)
		elif rov.config != null:
			_apply_pid_param(clean_id, clamped_v, rov.config)

	return get_param_by_name(clean_id)


func _set_cached(name_id: String, val: float) -> void:
	if not param_defs.has(name_id):
		return
	var d: Dictionary = param_defs[name_id] as Dictionary
	var ptype: int = int(d["type"])
	d["value"] = float(roundi(val)) if ptype != MAV_PARAM_TYPE_REAL32 else val


func _apply_pid_param(clean_id: String, val: float, cfg: ROVConfig) -> void:
	match clean_id:
		"ATC_ANG_RLL_P", "ATC_ANG_PIT_P":
			cfg.pid_gains["att_p"] = val
			_set_cached("ATC_ANG_RLL_P", val)
			_set_cached("ATC_ANG_PIT_P", val)
		"ATC_RAT_RLL_D", "ATC_RAT_PIT_D":
			cfg.pid_gains["att_d"] = val
			_set_cached("ATC_RAT_RLL_D", val)
			_set_cached("ATC_RAT_PIT_D", val)
		"ATC_ANG_YAW_P": cfg.pid_gains["yaw_p"] = val
		"ATC_RAT_YAW_D": cfg.pid_gains["yaw_d"] = val
		"PSC_POSZ_P": cfg.pid_gains["depth_p"] = val
		"PSC_ACCZ_I": cfg.pid_gains["depth_i"] = val
		"PSC_VELZ_P": cfg.pid_gains["depth_d"] = val
		"PSC_POSXY_P": cfg.pid_gains["pos_p"] = val
		"PSC_VELXY_P": cfg.pid_gains["pos_i"] = val
		"PSC_VELXY_D": cfg.pid_gains["pos_d"] = val
