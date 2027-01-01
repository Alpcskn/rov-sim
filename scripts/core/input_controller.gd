extends Node

## Data-Driven Remappable Keyboard + Official ArduSub / BlueROV2 / QGC / Cockpit Gamepad Controller:
##   - Official ArduSub Modes 1, 2, 3 (BlueROV2 Standard Default), 4
##   - Button Label Presets: Xbox / Logitech F310 / PlayStation
##   - Automatic bipolar (-1..+1) vs unipolar (0..1) trigger normalization & unified 0.55 threshold
##   - Safe Roll/Pitch stick toggle guard (`enable_roll_pitch_toggle = false` by default; Shift+Y when enabled)
##   - Per-Axis Invert, Deadzone (0.02..0.30) and Expo (0.0..0.80)
##   - Persistent JSON save/load at user://controls_config.json (v4 migrates v1/v2/v3 cleanly)

signal command_triggered(cmd_id: String)
signal config_reloaded()
signal axis_param_changed(axis_name: String, dz: float, expo: float)

const CONFIG_PATH := "user://controls_config.json"
const TRIGGER_THRESHOLD: float = 0.55

enum JoyProfile {
	ARDUSUB_STANDARD = 0, # Mode 3: Left = Surge/Sway, Right = Heave/Yaw
	CLASSIC_GAME = 1,     # Mode 2: Left = Heave/Yaw, Right = Surge/Sway
	MODE_1 = 2,           # Mode 1: Left = Surge/Yaw, Right = Heave/Sway
	MODE_4 = 3,           # Mode 4: Left = Heave/Sway, Right = Surge/Yaw
}

enum ControllerPreset {
	XBOX = 0,
	LOGITECH_F310 = 1,
	PLAYSTATION = 2,
}

# Action metadata for the in-game Controls Settings UI
const ACTION_CATALOG: Array[Dictionary] = [
	{"id": "move_surge_pos", "label": "İleri (Surge +)", "category": "axis_key"},
	{"id": "move_surge_neg", "label": "Geri (Surge -)", "category": "axis_key"},
	{"id": "move_sway_neg", "label": "Sola Kayma (Sway -)", "category": "axis_key"},
	{"id": "move_sway_pos", "label": "Sağa Kayma (Sway +)", "category": "axis_key"},
	{"id": "move_heave_pos", "label": "Yukarı Çıkış (Heave +)", "category": "axis_key"},
	{"id": "move_heave_neg", "label": "Aşağı Dalış (Heave -)", "category": "axis_key"},
	{"id": "move_yaw_neg", "label": "Sola Dönüş (Yaw -)", "category": "axis_key"},
	{"id": "move_yaw_pos", "label": "Sağa Dönüş (Yaw +)", "category": "axis_key"},
	{"id": "move_pitch_pos", "label": "Burun Yukarı (Pitch +)", "category": "axis_key"},
	{"id": "move_pitch_neg", "label": "Burun Aşağı (Pitch -)", "category": "axis_key"},
	{"id": "move_roll_neg", "label": "Sola Yatış (Roll -)", "category": "axis_key"},
	{"id": "move_roll_pos", "label": "Sağa Yatış (Roll +)", "category": "axis_key"},
	{"id": "cam_tilt_up", "label": "Kamera Gimbal Yukarı", "category": "both"},
	{"id": "cam_tilt_down", "label": "Kamera Gimbal Aşağı", "category": "both"},
	{"id": "arm", "label": "ARM (Motorları Aç)", "category": "both"},
	{"id": "disarm", "label": "DISARM (Motorları Kilitle)", "category": "both"},
	{"id": "mode_manual", "label": "Mod: MANUAL", "category": "both"},
	{"id": "mode_stabilize", "label": "Mod: STABILIZE", "category": "both"},
	{"id": "mode_depth_hold", "label": "Mod: DEPTH HOLD", "category": "both"},
	{"id": "mode_pos_hold", "label": "Mod: POS HOLD (DVL)", "category": "both"},
	{"id": "mode_alt_hold", "label": "Mod: ALT HOLD (Dip Takip)", "category": "joy"},
	{"id": "toggle_roll_pitch", "label": "Roll/Pitch Çubuk Geçişi", "category": "joy"},
	{"id": "level_trim", "label": "Pitch/Roll Trimini Sıfırla", "category": "both"},
	{"id": "lights_down", "label": "Lumen Fener Kıs (-%25)", "category": "both"},
	{"id": "lights_up", "label": "Lumen Fener Aç (+%25 / Döngü)", "category": "both"},
	{"id": "toggle_lasers", "label": "10 cm Ölçüm Lazeri", "category": "both"},
	{"id": "toggle_isp", "label": "Görüntü Modu / ISP", "category": "both"},
	{"id": "cycle_camera", "label": "Kamera Görünümü (FPV/Dış)", "category": "both"},
	{"id": "gain_down", "label": "Pilot Gücü (Gain -)", "category": "both"},
	{"id": "gain_up", "label": "Pilot Gücü (Gain +)", "category": "both"},
	{"id": "arm_control", "label": "5 eksenli kol / Araç kontrolü", "category": "both"},
	{"id": "arm_center", "label": "Kolu merkezle", "category": "both"},
	{"id": "tool_use", "label": "Kıskaç / Aktif Alet Kullan", "category": "both"},
	{"id": "take_photo", "label": "İnceleme Fotoğrafı Çek", "category": "both"},
	{"id": "maintenance_repair", "label": "TMS Bakım & Onarım", "category": "key"},
	{"id": "gimbal_center", "label": "Kamera Gimbalini Ortala (0°)", "category": "joy"},
	{"id": "reset_rov", "label": "Aracı Başlangıca Sıfırla", "category": "both"},
]

var active_gamepad_name: String = "Klavye + Fare"
var joy_profile: int = JoyProfile.ARDUSUB_STANDARD
var controller_preset: int = ControllerPreset.XBOX
var enable_roll_pitch_toggle: bool = false # Guarded: disabled by default so Y/MANUAL never hijacks sticks!
var roll_pitch_mode: bool = false # Only active when enable_roll_pitch_toggle == true and toggled via Shift+Y
var shift_axis: int = JOY_AXIS_TRIGGER_LEFT
var capture_suppressed: bool = false # True while ControlsSettings is listening for a rebind
var keyboard_suppressed: bool = false # True while a LineEdit text field has keyboard focus

var key_bindings: Dictionary = {}
var joy_bindings: Dictionary = {}
var axis_settings: Dictionary = {}

var _smoothed_axes: Dictionary = {
	"surge": 0.0, "sway": 0.0, "heave": 0.0,
	"pitch": 0.0, "yaw": 0.0, "roll": 0.0,
}
var _rt_was_pressed: bool = false
var _axis_btn_was_pressed: Dictionary = {}
var _trigger_bipolar: Dictionary = {}


func _ready() -> void:
	_load_defaults(JoyProfile.ARDUSUB_STANDARD)
	load_config()
	_sync_input_map()
	Input.joy_connection_changed.connect(_on_joy_changed)
	_refresh_gamepad_name()


func _on_joy_changed(_device: int, _connected: bool) -> void:
	_trigger_bipolar.clear()
	_axis_btn_was_pressed.clear()
	_refresh_gamepad_name()


func _refresh_gamepad_name() -> void:
	var pads: Array[int] = Input.get_connected_joypads()
	if pads.is_empty():
		active_gamepad_name = "Klavye + Fare"
	else:
		var raw_name: String = Input.get_joy_name(pads[0])
		active_gamepad_name = "Kumanda: %s" % raw_name
		var low: String = raw_name.to_lower()
		if low.contains("ps4") or low.contains("ps5") or low.contains("dualshock") or low.contains("dualsense") or low.contains("playstation"):
			controller_preset = ControllerPreset.PLAYSTATION
		elif low.contains("f310") or low.contains("f710") or low.contains("logitech"):
			controller_preset = ControllerPreset.LOGITECH_F310


func _load_defaults(profile_id: int) -> void:
	joy_profile = profile_id
	roll_pitch_mode = false
	shift_axis = JOY_AXIS_TRIGGER_LEFT

	key_bindings = {
		"move_surge_pos": KEY_W,
		"move_surge_neg": KEY_S,
		"move_sway_neg": KEY_A,
		"move_sway_pos": KEY_D,
		"move_heave_pos": KEY_SPACE,
		"move_heave_neg": KEY_SHIFT,
		"move_yaw_neg": KEY_Q,
		"move_yaw_pos": KEY_E,
		"move_pitch_pos": KEY_U,
		"move_pitch_neg": KEY_J,
		"move_roll_neg": KEY_Z,
		"move_roll_pos": KEY_Y,
		"cam_tilt_up": KEY_UP,
		"cam_tilt_down": KEY_DOWN,
		"arm": KEY_M,
		"disarm": KEY_BACKSPACE,
		"mode_manual": KEY_1,
		"mode_stabilize": KEY_2,
		"mode_depth_hold": KEY_3,
		"mode_pos_hold": KEY_4,
		"level_trim": KEY_X,
		"lights_down": KEY_SEMICOLON,
		"lights_up": KEY_L,
		"toggle_lasers": KEY_K,
		"toggle_isp": KEY_I,
		"cycle_camera": KEY_V,
		"gain_down": KEY_BRACKETLEFT,
		"gain_up": KEY_BRACKETRIGHT,
		"tool_use": KEY_F,
		"arm_control": KEY_F2,
		"arm_center": KEY_HOME,
		"take_photo": KEY_C,
		"maintenance_repair": KEY_H,
		"reset_rov": KEY_R,
	}

	# ArduSub / QGC / Cockpit Standard Gamepad Button Map (+ LT Shift Modifier)
	joy_bindings = {
		"arm": {"type": "btn", "index": JOY_BUTTON_START, "shift": false},
		"disarm": {"type": "btn", "index": JOY_BUTTON_BACK, "shift": false},
		"reset_rov": {"type": "btn", "index": JOY_BUTTON_BACK, "shift": true},
		"mode_stabilize": {"type": "btn", "index": JOY_BUTTON_A, "shift": false},
		"mode_pos_hold": {"type": "btn", "index": JOY_BUTTON_A, "shift": true},
		"mode_depth_hold": {"type": "btn", "index": JOY_BUTTON_B, "shift": false},
		"mode_alt_hold": {"type": "btn", "index": JOY_BUTTON_B, "shift": true},
		"mode_manual": {"type": "btn", "index": JOY_BUTTON_X, "shift": false},
		"toggle_lasers": {"type": "btn", "index": JOY_BUTTON_X, "shift": true},
		"toggle_roll_pitch": {"type": "btn", "index": JOY_BUTTON_Y, "shift": true},
		"level_trim": {"type": "btn", "index": JOY_BUTTON_Y, "shift": false},
		"lights_down": {"type": "btn", "index": JOY_BUTTON_LEFT_SHOULDER, "shift": false},
		"toggle_isp": {"type": "btn", "index": JOY_BUTTON_LEFT_SHOULDER, "shift": true},
		"lights_up": {"type": "btn", "index": JOY_BUTTON_RIGHT_SHOULDER, "shift": false},
		"cycle_camera": {"type": "btn", "index": JOY_BUTTON_RIGHT_SHOULDER, "shift": true},
		"cam_tilt_up": {"type": "btn", "index": JOY_BUTTON_DPAD_UP, "shift": false},
		"cam_tilt_down": {"type": "btn", "index": JOY_BUTTON_DPAD_DOWN, "shift": false},
		"gain_down": {"type": "btn", "index": JOY_BUTTON_DPAD_LEFT, "shift": false},
		"gain_up": {"type": "btn", "index": JOY_BUTTON_DPAD_RIGHT, "shift": false},
		"tool_use": {"type": "axis", "index": JOY_AXIS_TRIGGER_RIGHT, "dir": 1.0, "shift": false},
		"take_photo": {"type": "axis", "index": JOY_AXIS_TRIGGER_RIGHT, "dir": 1.0, "shift": true},
		"gimbal_center": {"type": "btn", "index": JOY_BUTTON_LEFT_STICK, "shift": false},
	}

	_apply_axis_profile(profile_id)


func _apply_axis_profile(profile_id: int) -> void:
	joy_profile = clampi(profile_id, JoyProfile.ARDUSUB_STANDARD, JoyProfile.MODE_4)
	roll_pitch_mode = false
	if joy_profile == JoyProfile.CLASSIC_GAME:
		# Official ArduSub Mode 2 (Drone): Left = Heave/Yaw, Right = Surge/Sway
		axis_settings = {
			"heave": {"joy_axis": JOY_AXIS_LEFT_Y, "invert": true, "deadzone": 0.12, "expo": 0.35},
			"yaw": {"joy_axis": JOY_AXIS_LEFT_X, "invert": false, "deadzone": 0.12, "expo": 0.35},
			"surge": {"joy_axis": JOY_AXIS_RIGHT_Y, "invert": true, "deadzone": 0.12, "expo": 0.35},
			"sway": {"joy_axis": JOY_AXIS_RIGHT_X, "invert": false, "deadzone": 0.12, "expo": 0.35},
			"pitch": {"joy_axis": JOY_AXIS_RIGHT_Y, "invert": false, "deadzone": 0.12, "expo": 0.35},
			"roll": {"joy_axis": JOY_AXIS_RIGHT_X, "invert": false, "deadzone": 0.12, "expo": 0.35},
		}
	elif joy_profile == JoyProfile.MODE_1:
		# Official ArduSub Mode 1: Left = Surge/Yaw, Right = Heave/Sway
		axis_settings = {
			"surge": {"joy_axis": JOY_AXIS_LEFT_Y, "invert": true, "deadzone": 0.12, "expo": 0.35},
			"yaw": {"joy_axis": JOY_AXIS_LEFT_X, "invert": false, "deadzone": 0.12, "expo": 0.35},
			"heave": {"joy_axis": JOY_AXIS_RIGHT_Y, "invert": true, "deadzone": 0.12, "expo": 0.35},
			"sway": {"joy_axis": JOY_AXIS_RIGHT_X, "invert": false, "deadzone": 0.12, "expo": 0.35},
			"pitch": {"joy_axis": JOY_AXIS_LEFT_Y, "invert": false, "deadzone": 0.12, "expo": 0.35},
			"roll": {"joy_axis": JOY_AXIS_RIGHT_X, "invert": false, "deadzone": 0.12, "expo": 0.35},
		}
	elif joy_profile == JoyProfile.MODE_4:
		# Official ArduSub Mode 4: Left = Heave/Sway, Right = Surge/Yaw
		axis_settings = {
			"heave": {"joy_axis": JOY_AXIS_LEFT_Y, "invert": true, "deadzone": 0.12, "expo": 0.35},
			"sway": {"joy_axis": JOY_AXIS_LEFT_X, "invert": false, "deadzone": 0.12, "expo": 0.35},
			"surge": {"joy_axis": JOY_AXIS_RIGHT_Y, "invert": true, "deadzone": 0.12, "expo": 0.35},
			"yaw": {"joy_axis": JOY_AXIS_RIGHT_X, "invert": false, "deadzone": 0.12, "expo": 0.35},
			"pitch": {"joy_axis": JOY_AXIS_RIGHT_Y, "invert": false, "deadzone": 0.12, "expo": 0.35},
			"roll": {"joy_axis": JOY_AXIS_LEFT_X, "invert": false, "deadzone": 0.12, "expo": 0.35},
		}
	else:
		# Official ArduSub / BlueROV2 Mode 3 Standard: Left = Surge/Sway, Right = Heave/Yaw
		axis_settings = {
			"surge": {"joy_axis": JOY_AXIS_LEFT_Y, "invert": true, "deadzone": 0.12, "expo": 0.35},
			"sway": {"joy_axis": JOY_AXIS_LEFT_X, "invert": false, "deadzone": 0.12, "expo": 0.35},
			"heave": {"joy_axis": JOY_AXIS_RIGHT_Y, "invert": true, "deadzone": 0.12, "expo": 0.35},
			"yaw": {"joy_axis": JOY_AXIS_RIGHT_X, "invert": false, "deadzone": 0.12, "expo": 0.35},
			"pitch": {"joy_axis": JOY_AXIS_LEFT_Y, "invert": false, "deadzone": 0.12, "expo": 0.35},
			"roll": {"joy_axis": JOY_AXIS_LEFT_X, "invert": false, "deadzone": 0.12, "expo": 0.35},
		}


static func get_profile_label(profile_id: int) -> String:
	match profile_id:
		JoyProfile.MODE_1:
			return "ArduSub Mode 1 (Sol: İleri/Yaw, Sağ: Dikey/Yana)"
		JoyProfile.CLASSIC_GAME:
			return "ArduSub Mode 2 (Sol: Dikey/Yaw, Sağ: İleri/Yana)"
		JoyProfile.MODE_4:
			return "ArduSub Mode 4 (Sol: Dikey/Yana, Sağ: İleri/Yaw)"
		_:
			return "ArduSub Mode 3 (Standart — Sol: İleri/Yana, Sağ: Dikey/Yaw)"


func set_enable_roll_pitch_toggle(enabled: bool) -> void:
	enable_roll_pitch_toggle = enabled
	if not enabled:
		roll_pitch_mode = false
	save_config()
	config_reloaded.emit()


func toggle_roll_pitch_guarded() -> bool:
	if not enable_roll_pitch_toggle:
		roll_pitch_mode = false
		return false
	roll_pitch_mode = not roll_pitch_mode
	return roll_pitch_mode


func apply_controller_preset(preset_id: int, reset_bindings: bool = false) -> void:
	controller_preset = clampi(preset_id, ControllerPreset.XBOX, ControllerPreset.PLAYSTATION)
	if reset_bindings:
		# Only overwrite bindings when explicitly requested via Reset to Defaults!
		joy_bindings["arm"] = {"type": "btn", "index": JOY_BUTTON_START, "shift": false}
		joy_bindings["disarm"] = {"type": "btn", "index": JOY_BUTTON_BACK, "shift": false}
		joy_bindings["reset_rov"] = {"type": "btn", "index": JOY_BUTTON_BACK, "shift": true}
		joy_bindings["mode_stabilize"] = {"type": "btn", "index": JOY_BUTTON_A, "shift": false}
		joy_bindings["mode_pos_hold"] = {"type": "btn", "index": JOY_BUTTON_A, "shift": true}
		joy_bindings["mode_depth_hold"] = {"type": "btn", "index": JOY_BUTTON_B, "shift": false}
		joy_bindings["mode_alt_hold"] = {"type": "btn", "index": JOY_BUTTON_B, "shift": true}
		joy_bindings["mode_manual"] = {"type": "btn", "index": JOY_BUTTON_X, "shift": false}
		joy_bindings["toggle_lasers"] = {"type": "btn", "index": JOY_BUTTON_X, "shift": true}
		joy_bindings["level_trim"] = {"type": "btn", "index": JOY_BUTTON_Y, "shift": false}
		joy_bindings["toggle_roll_pitch"] = {"type": "btn", "index": JOY_BUTTON_Y, "shift": true}
		joy_bindings["lights_down"] = {"type": "btn", "index": JOY_BUTTON_LEFT_SHOULDER, "shift": false}
		joy_bindings["toggle_isp"] = {"type": "btn", "index": JOY_BUTTON_LEFT_SHOULDER, "shift": true}
		joy_bindings["lights_up"] = {"type": "btn", "index": JOY_BUTTON_RIGHT_SHOULDER, "shift": false}
		joy_bindings["cycle_camera"] = {"type": "btn", "index": JOY_BUTTON_RIGHT_SHOULDER, "shift": true}
		joy_bindings["cam_tilt_up"] = {"type": "btn", "index": JOY_BUTTON_DPAD_UP, "shift": false}
		joy_bindings["cam_tilt_down"] = {"type": "btn", "index": JOY_BUTTON_DPAD_DOWN, "shift": false}
		joy_bindings["gain_down"] = {"type": "btn", "index": JOY_BUTTON_DPAD_LEFT, "shift": false}
		joy_bindings["gain_up"] = {"type": "btn", "index": JOY_BUTTON_DPAD_RIGHT, "shift": false}
		joy_bindings["tool_use"] = {"type": "axis", "index": JOY_AXIS_TRIGGER_RIGHT, "dir": 1.0, "shift": false}
		joy_bindings["take_photo"] = {"type": "axis", "index": JOY_AXIS_TRIGGER_RIGHT, "dir": 1.0, "shift": true}
		joy_bindings["gimbal_center"] = {"type": "btn", "index": JOY_BUTTON_LEFT_STICK, "shift": false}
	save_config()
	config_reloaded.emit()


func apply_profile(profile_id: int) -> void:
	_apply_axis_profile(profile_id)
	_sync_input_map()
	save_config()
	config_reloaded.emit()


func reset_to_defaults(profile_id: int = JoyProfile.ARDUSUB_STANDARD) -> void:
	_load_defaults(profile_id)
	_sync_input_map()
	save_config()
	config_reloaded.emit()


func rebind_key(action_id: String, keycode: int) -> void:
	key_bindings[action_id] = keycode
	_sync_input_map()
	save_config()
	config_reloaded.emit()


func rebind_joy(action_id: String, bind_dict: Dictionary) -> void:
	joy_bindings[action_id] = bind_dict.duplicate(true)
	_sync_input_map()
	save_config()
	config_reloaded.emit()


func set_axis_param(axis_name: String, param: String, val: Variant, persist: bool = true) -> void:
	if not axis_settings.has(axis_name):
		return
	if param == "deadzone":
		axis_settings[axis_name][param] = clampf(float(val), 0.02, 0.30)
	elif param == "expo":
		axis_settings[axis_name][param] = clampf(float(val), 0.0, 0.80)
	else:
		axis_settings[axis_name][param] = val
	if persist:
		save_config()
	axis_param_changed.emit(
		axis_name,
		float(axis_settings[axis_name].get("deadzone", 0.12)),
		float(axis_settings[axis_name].get("expo", 0.35))
	)


func _sync_input_map() -> void:
	# Keep legacy "rov_gripper" action bound to tool_use key for full backward compatibility
	if not InputMap.has_action("rov_gripper"):
		InputMap.add_action("rov_gripper", 0.12)
	InputMap.action_erase_events("rov_gripper")
	var k_ev := InputEventKey.new()
	k_ev.physical_keycode = int(key_bindings.get("tool_use", KEY_F)) as Key
	InputMap.action_add_event("rov_gripper", k_ev)


func save_config(path: String = CONFIG_PATH) -> Error:
	var payload: Dictionary = {
		"version": 4,
		"joy_profile": joy_profile,
		"controller_preset": controller_preset,
		"enable_roll_pitch_toggle": enable_roll_pitch_toggle,
		"shift_axis": shift_axis,
		"key_bindings": key_bindings,
		"joy_bindings": joy_bindings,
		"axis_settings": axis_settings,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(payload, "\t"))
	f.close()
	return OK


func load_config(path: String = CONFIG_PATH) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return false
	var d: Dictionary = parsed
	var cfg_ver: int = int(d.get("version", 1))
	if d.has("key_bindings") and d["key_bindings"] is Dictionary:
		for k in (d["key_bindings"] as Dictionary).keys():
			key_bindings[str(k)] = int(d["key_bindings"][k])
	if d.has("joy_bindings") and d["joy_bindings"] is Dictionary:
		for k in (d["joy_bindings"] as Dictionary).keys():
			if d["joy_bindings"][k] is Dictionary:
				joy_bindings[str(k)] = (d["joy_bindings"][k] as Dictionary).duplicate(true)
	if cfg_ver >= 3:
		if d.has("joy_profile"):
			_apply_axis_profile(int(d["joy_profile"]))
		if d.has("shift_axis"):
			shift_axis = int(d["shift_axis"])
		if d.has("axis_settings") and d["axis_settings"] is Dictionary:
			for k in (d["axis_settings"] as Dictionary).keys():
				if d["axis_settings"][k] is Dictionary and axis_settings.has(str(k)):
					var src: Dictionary = d["axis_settings"][k]
					axis_settings[str(k)]["joy_axis"] = int(src.get("joy_axis", axis_settings[str(k)]["joy_axis"]))
					axis_settings[str(k)]["invert"] = bool(src.get("invert", axis_settings[str(k)]["invert"]))
					axis_settings[str(k)]["deadzone"] = clampf(float(src.get("deadzone", 0.12)), 0.02, 0.30)
					axis_settings[str(k)]["expo"] = clampf(float(src.get("expo", 0.35)), 0.0, 0.80)
		if cfg_ver >= 4:
			controller_preset = clampi(int(d.get("controller_preset", ControllerPreset.XBOX)), ControllerPreset.XBOX, ControllerPreset.PLAYSTATION)
			enable_roll_pitch_toggle = bool(d.get("enable_roll_pitch_toggle", false))
			roll_pitch_mode = false
		else:
			# v3 -> v4 migration: keep custom sticks/keys, guard Shift+Y roll/pitch toggle OFF by default
			enable_roll_pitch_toggle = false
			roll_pitch_mode = false
			joy_bindings["toggle_roll_pitch"] = {"type": "btn", "index": JOY_BUTTON_Y, "shift": true}
			joy_bindings["level_trim"] = {"type": "btn", "index": JOY_BUTTON_Y, "shift": false}
			save_config(path)
	else:
		# Auto-migrate legacy v1/v2 saved configs (which had Mode 2/3 sticks swapped) to true ArduSub Mode 3 (v4)!
		_apply_axis_profile(JoyProfile.ARDUSUB_STANDARD)
		enable_roll_pitch_toggle = false
		roll_pitch_mode = false
		joy_bindings["toggle_roll_pitch"] = {"type": "btn", "index": JOY_BUTTON_Y, "shift": true}
		joy_bindings["level_trim"] = {"type": "btn", "index": JOY_BUTTON_Y, "shift": false}
		save_config(path)
	_sync_input_map()
	return true


static func normalize_trigger_axis(raw: float, is_bipolar: bool = false) -> float:
	if is_bipolar or raw < -0.02:
		return clampf((raw + 1.0) * 0.5, 0.0, 1.0)
	return clampf(raw, 0.0, 1.0)


func _read_trigger_normalized(dev: int, axis_id: int) -> float:
	var raw: float = Input.get_joy_axis(dev, axis_id as JoyAxis)
	if raw < -0.02:
		_trigger_bipolar[axis_id] = true
	return normalize_trigger_axis(raw, bool(_trigger_bipolar.get(axis_id, false)))


func is_shift_held() -> bool:
	var pads: Array[int] = Input.get_connected_joypads()
	if pads.is_empty():
		return false
	return _read_trigger_normalized(pads[0], shift_axis) > TRIGGER_THRESHOLD


func _is_key_down(action_id: String) -> bool:
	if keyboard_suppressed:
		return false
	var kc: int = int(key_bindings.get(action_id, 0))
	if kc <= 0:
		return false
	return Input.is_physical_key_pressed(kc as Key)


func _is_joy_binding_held(dev: int, action_id: String, shifted: bool) -> bool:
	var bd_v: Variant = joy_bindings.get(action_id)
	if not (bd_v is Dictionary):
		return false
	var bd := bd_v as Dictionary
	if bool(bd.get("shift", false)) != shifted:
		return false
	var btype: String = str(bd.get("type", ""))
	var idx: int = int(bd.get("index", -1))
	if idx < 0:
		return false
	if btype == "btn":
		return Input.is_joy_button_pressed(dev, idx as JoyButton)
	if btype == "axis":
		if idx == JOY_AXIS_TRIGGER_LEFT or idx == JOY_AXIS_TRIGGER_RIGHT:
			return _read_trigger_normalized(dev, idx) > TRIGGER_THRESHOLD
		var dir_v: float = float(bd.get("dir", 1.0))
		return (Input.get_joy_axis(dev, idx as JoyAxis) * dir_v) > TRIGGER_THRESHOLD
	return false


func is_tool_held() -> bool:
	if _is_key_down("tool_use"):
		return true
	var pads: Array[int] = Input.get_connected_joypads()
	if not pads.is_empty():
		return _is_joy_binding_held(pads[0], "tool_use", is_shift_held())
	return false


func is_repair_held() -> bool:
	return _is_key_down("maintenance_repair")


func get_raw_stick_vectors() -> Dictionary:
	var pads: Array[int] = Input.get_connected_joypads()
	if pads.is_empty():
		return {"connected": false, "left": Vector2.ZERO, "right": Vector2.ZERO, "lt": 0.0, "rt": 0.0}
	var dev: int = pads[0]
	return {
		"connected": true,
		"left": Vector2(Input.get_joy_axis(dev, JOY_AXIS_LEFT_X), Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y)),
		"right": Vector2(Input.get_joy_axis(dev, JOY_AXIS_RIGHT_X), Input.get_joy_axis(dev, JOY_AXIS_RIGHT_Y)),
		"lt": _read_trigger_normalized(dev, JOY_AXIS_TRIGGER_LEFT),
		"rt": _read_trigger_normalized(dev, JOY_AXIS_TRIGGER_RIGHT),
	}


func get_live_inputs_summary() -> Dictionary:
	var pads: Array[int] = Input.get_connected_joypads()
	var pressed_btns: PackedStringArray = []
	var lt_v: float = 0.0
	var rt_v: float = 0.0
	if not pads.is_empty():
		var dev: int = pads[0]
		lt_v = _read_trigger_normalized(dev, JOY_AXIS_TRIGGER_LEFT)
		rt_v = _read_trigger_normalized(dev, JOY_AXIS_TRIGGER_RIGHT)
		for bi in [
			JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y,
			JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER,
			JOY_BUTTON_BACK, JOY_BUTTON_START,
			JOY_BUTTON_LEFT_STICK, JOY_BUTTON_RIGHT_STICK,
			JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN,
			JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT,
		]:
			if Input.is_joy_button_pressed(dev, bi as JoyButton):
				pressed_btns.append(format_joy({"type": "btn", "index": bi, "shift": false}, controller_preset))
	return {
		"connected": not pads.is_empty(),
		"buttons": pressed_btns,
		"lt": lt_v,
		"rt": rt_v,
		"shift": lt_v > TRIGGER_THRESHOLD,
	}


func _unhandled_input(ev: InputEvent) -> void:
	if capture_suppressed:
		return
	if ev is InputEventJoypadButton:
		var jb := ev as InputEventJoypadButton
		if jb.pressed:
			var shifted: bool = is_shift_held()
			for cmd_id in joy_bindings.keys():
				var bd: Dictionary = joy_bindings[cmd_id]
				if str(bd.get("type", "")) == "btn" and int(bd.get("index", -1)) == int(jb.button_index) and bool(bd.get("shift", false)) == shifted:
					if str(cmd_id) == "toggle_roll_pitch":
						if not enable_roll_pitch_toggle:
							roll_pitch_mode = false
							return
						roll_pitch_mode = not roll_pitch_mode
					command_triggered.emit(str(cmd_id))
					return


func _read_joy_axis_shaped(axis_name: String) -> float:
	var pads: Array[int] = Input.get_connected_joypads()
	if pads.is_empty() or not axis_settings.has(axis_name):
		return 0.0
	var cfg: Dictionary = axis_settings[axis_name]
	var jax: int = int(cfg.get("joy_axis", -1))
	if jax < 0:
		return 0.0
	var raw: float = Input.get_joy_axis(pads[0], jax as JoyAxis)
	if bool(cfg.get("invert", false)):
		raw = -raw
	return shape_axis_custom(raw, float(cfg.get("deadzone", 0.12)), float(cfg.get("expo", 0.35)))


static func shape_axis_custom(raw: float, deadzone: float = 0.12, expo: float = 0.35) -> float:
	var a: float = absf(raw)
	var dz: float = clampf(deadzone, 0.01, 0.45)
	if a < dz:
		return 0.0
	var norm: float = clampf((a - dz) / (1.0 - dz), 0.0, 1.0)
	var curved: float = lerpf(norm, norm * norm * norm, clampf(expo, 0.0, 0.9))
	return curved * (1.0 if raw >= 0.0 else -1.0)


func sample_axes(dt: float = 0.016, moving_arm: bool = false) -> Dictionary:
	# Dynamically monitor all analog axis-bound actions from joy_bindings (no hardcoded RT/D-Pad)
	var pads: Array[int] = Input.get_connected_joypads()
	var shifted: bool = is_shift_held() if not pads.is_empty() else false
	if not pads.is_empty() and not capture_suppressed:
		var dev: int = pads[0]
		for action_id in joy_bindings.keys():
			var aid_s: String = str(action_id)
			var bd_v: Variant = joy_bindings[action_id]
			if not (bd_v is Dictionary) or str((bd_v as Dictionary).get("type", "")) != "axis":
				continue
			var active_now: bool = _is_joy_binding_held(dev, aid_s, shifted)
			var was_active: bool = bool(_axis_btn_was_pressed.get(aid_s, false))
			if active_now and not was_active:
				command_triggered.emit(aid_s)
			_axis_btn_was_pressed[aid_s] = active_now
		_rt_was_pressed = bool(_axis_btn_was_pressed.get("tool_use", false)) or bool(_axis_btn_was_pressed.get("take_photo", false))
	else:
		_axis_btn_was_pressed.clear()
		_rt_was_pressed = false

	# Keyboard digital axes
	var k_surge: float = (1.0 if _is_key_down("move_surge_pos") else 0.0) - (1.0 if _is_key_down("move_surge_neg") else 0.0)
	var k_sway: float = (1.0 if _is_key_down("move_sway_pos") else 0.0) - (1.0 if _is_key_down("move_sway_neg") else 0.0)
	var k_heave: float = (1.0 if _is_key_down("move_heave_pos") else 0.0) - (1.0 if _is_key_down("move_heave_neg") else 0.0)
	var k_yaw: float = (1.0 if _is_key_down("move_yaw_pos") else 0.0) - (1.0 if _is_key_down("move_yaw_neg") else 0.0)
	var k_pitch: float = (1.0 if _is_key_down("move_pitch_pos") else 0.0) - (1.0 if _is_key_down("move_pitch_neg") else 0.0)
	var k_roll: float = (1.0 if _is_key_down("move_roll_pos") else 0.0) - (1.0 if _is_key_down("move_roll_neg") else 0.0)

	# Gamepad analog axes (roll_pitch_mode strictly guarded by enable_roll_pitch_toggle!)
	var rp_active: bool = enable_roll_pitch_toggle and roll_pitch_mode and not moving_arm
	var j_heave: float = _read_joy_axis_shaped("heave")
	var j_yaw: float = _read_joy_axis_shaped("yaw")
	var j_surge: float = 0.0 if rp_active else _read_joy_axis_shaped("surge")
	var j_sway: float = 0.0 if rp_active else _read_joy_axis_shaped("sway")
	var j_pitch: float = _read_joy_axis_shaped("pitch") if rp_active else 0.0
	var j_roll: float = _read_joy_axis_shaped("roll") if rp_active else 0.0

	var raw_surge: float = clampf(k_surge + j_surge, -1.0, 1.0)
	var raw_sway: float = clampf(k_sway + j_sway, -1.0, 1.0)
	var raw_heave: float = clampf(k_heave + j_heave, -1.0, 1.0)
	var raw_yaw: float = clampf(k_yaw + j_yaw, -1.0, 1.0)
	var raw_pitch: float = clampf(k_pitch + j_pitch, -1.0, 1.0)
	var raw_roll: float = clampf(k_roll + j_roll, -1.0, 1.0)

	# Camera gimbal tilt (Keyboard keys or dynamic joy_bindings for cam_tilt_up / cam_tilt_down)
	var tilt: float = (1.0 if _is_key_down("cam_tilt_up") else 0.0) - (1.0 if _is_key_down("cam_tilt_down") else 0.0)
	if not pads.is_empty():
		if _is_joy_binding_held(pads[0], "cam_tilt_up", shifted):
			tilt = 1.0
		elif _is_joy_binding_held(pads[0], "cam_tilt_down", shifted):
			tilt = -1.0

	# Joint speeds are limited by the servos. Do not carry pilot inertia across modes.
	if moving_arm:
		clear_axis_history()
		return {"arm": Vector4(-raw_sway, raw_heave, raw_surge, -raw_yaw), "cam_tilt": tilt}

	# Smooth underwater pilot command shaping:
	# - Digital keyboard keys ramp smoothly (4.2/s rise, 6.4/s fall) so brief taps allow delicate
	#   inspection maneuvering while sustained holds build organically into full underwater power.
	# - Analog gamepad sticks (already shaped with deadzone + cubic expo) use gentle 8.5/s smoothing.
	var dt_c: float = maxf(dt, 0.001)
	var axis_pairs := [
		["surge", raw_surge, absf(j_surge) > 0.04],
		["sway", raw_sway, absf(j_sway) > 0.04],
		["heave", raw_heave, absf(j_heave) > 0.04],
		["pitch", raw_pitch, absf(j_pitch) > 0.04],
		["yaw", raw_yaw, absf(j_yaw) > 0.04],
		["roll", raw_roll, absf(j_roll) > 0.04],
	]
	for ap in axis_pairs:
		var a_key: String = str(ap[0])
		var target_v: float = float(ap[1])
		var is_analog: bool = bool(ap[2])
		var cur_v: float = float(_smoothed_axes[a_key])
		var rate: float = 7.5 if is_analog else (2.8 if absf(target_v) > absf(cur_v) else 5.2)
		var alpha: float = 1.0 - exp(-rate * dt_c)
		var next_v: float = lerpf(cur_v, target_v, alpha)
		if absf(target_v) < 0.001 and absf(next_v) < 0.008:
			next_v = 0.0
		_smoothed_axes[a_key] = next_v

	return {
		"surge": float(_smoothed_axes["surge"]),
		"sway": float(_smoothed_axes["sway"]),
		"heave": float(_smoothed_axes["heave"]),
		"pitch": float(_smoothed_axes["pitch"]),
		"yaw": float(_smoothed_axes["yaw"]),
		"roll": float(_smoothed_axes["roll"]),
		"cam_tilt": tilt,
	}


func clear_axis_history() -> void:
	for axis in _smoothed_axes:
		_smoothed_axes[axis] = 0.0


func get_key_for_action(action_id: String) -> int:
	return int(key_bindings.get(action_id, 0))


static func format_key(kc: int) -> String:
	if kc <= 0:
		return "—"
	return OS.get_keycode_string(kc as Key)


static func format_joy(bd: Variant, preset: int = ControllerPreset.XBOX) -> String:
	if not (bd is Dictionary):
		return "—"
	var d: Dictionary = bd
	var is_ps: bool = (preset == ControllerPreset.PLAYSTATION)
	var prefix: String = ("L2 + " if is_ps else "LT + ") if bool(d.get("shift", false)) else ""
	var t: String = str(d.get("type", "btn"))
	var idx: int = int(d.get("index", -1))
	if t == "axis":
		var anames := {
			JOY_AXIS_LEFT_X: "Sol Çubuk X", JOY_AXIS_LEFT_Y: "Sol Çubuk Y",
			JOY_AXIS_RIGHT_X: "Sağ Çubuk X", JOY_AXIS_RIGHT_Y: "Sağ Çubuk Y",
			JOY_AXIS_TRIGGER_LEFT: "L2 (Sol Tetik)" if is_ps else "LT (Sol Tetik)",
			JOY_AXIS_TRIGGER_RIGHT: "R2 (Sağ Tetik)" if is_ps else "RT (Sağ Tetik)",
		}
		return prefix + str(anames.get(idx, "Eksen %d" % idx))
	var bnames: Dictionary
	if is_ps:
		bnames = {
			JOY_BUTTON_A: "Çarpı (×)", JOY_BUTTON_B: "Daire (○)", JOY_BUTTON_X: "Kare (□)", JOY_BUTTON_Y: "Üçgen (△)",
			JOY_BUTTON_BACK: "Share", JOY_BUTTON_START: "Options",
			JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
			JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1",
			JOY_BUTTON_DPAD_UP: "D-Pad Yukarı", JOY_BUTTON_DPAD_DOWN: "D-Pad Aşağı",
			JOY_BUTTON_DPAD_LEFT: "D-Pad Sol", JOY_BUTTON_DPAD_RIGHT: "D-Pad Sağ",
		}
	else:
		bnames = {
			JOY_BUTTON_A: "A (Alt)", JOY_BUTTON_B: "B (Sağ)", JOY_BUTTON_X: "X (Sol)", JOY_BUTTON_Y: "Y (Üst)",
			JOY_BUTTON_BACK: "Back (View)", JOY_BUTTON_START: "Start (Menu)",
			JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
			JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
			JOY_BUTTON_DPAD_UP: "D-Pad Yukarı", JOY_BUTTON_DPAD_DOWN: "D-Pad Aşağı",
			JOY_BUTTON_DPAD_LEFT: "D-Pad Sol", JOY_BUTTON_DPAD_RIGHT: "D-Pad Sağ",
		}
	return prefix + str(bnames.get(idx, "Buton %d" % idx))
