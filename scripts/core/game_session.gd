extends Node

## Persistent GameSession Autoload Singleton:
##   Survives workshop_scene.tscn <-> dive_scene.tscn transitions seamlessly.
##   Stores active ROVConfig, selected dive site & environment profile,
##   damage & battery return state from dives, and user preferences (player_prefs.json).

signal session_updated()
signal repair_completed()
signal prefs_changed(prefs: Dictionary)

const PREFS_PATH := "user://player_prefs.json"

var active_config: ROVConfig = null
var selected_site_id: String = "baslangic"
var selected_env_profile: int = UnderwaterWorld.EnvironmentProfile.OPEN_SEA
var use_scene_flow: bool = true

# Persistent ROV wear/damage/battery state (carries back to Workshop after a dive!)
var has_dive_return_state: bool = false
var battery_percent: float = 100.0
var battery_mah_used: float = 0.0
var battery_dead: bool = false
var bms_tier: int = 0
var damage_snapshot: Dictionary = {}

# Player Preferences (SINGLE source of truth for user://player_prefs.json)
var tutorials_enabled: bool = true
var world_markers_enabled: bool = true
var battery_drain_scale: float = 1.0
var tether_mode: String = "realistic" # "realistic" | "simplified" | "off"
var completed_tutorials: Array[String] = []

# Faz 5 — Open Sea Kemi (USV Mothership) & Configurable Cable Length
var selected_usv_variant: String = "kemi_utras" # "kemi_utras" | "kemi_jet" | "kemi_carrier" | "blueboat"
var selected_usv_livery: String = "degz_black" # "degz_black" | "degz_orange" | "tactical_red" | "marine_yellow" | "blue_robotics"
var selected_usv_bow_cam: bool = true
var selected_usv_support_mode: String = "drift" # "drift" | "loiter" | "follow_rov"
var usv_carry_rov: bool = true # false = Sadece Tekne (ROVsuz, daha hızlı & hafif!)
var usv_has_dvl: bool = true # DVL dalga/akıntı dengeleme sensörü
var usv_has_sonar: bool = true # Yüzey Ping360 / alt-su sonarı (sis/gecede kritik!)
var weather_preset: String = "auto" # "auto" | "sunny" | "cloudy" | "foggy" | "windy" | "storm"
var time_of_day_mode: String = "auto" # "auto" | "morning" | "noon" | "sunset" | "night"
var tether_length_preset: String = "auto" # "auto" | "30" | "50" | "100" | "150" | "250" | "custom"
var custom_tether_length_m: float = 50.0 # Used when tether_length_preset == "custom" (15..500 m)
var open_sea_seed: int = 0 # 0 = fresh random seed each launch
var usv_slalom_records: Dictionary = {} # {variant_id: best_lap_s} persisted per vessel
var last_custom_design_path: String = "" # Most recently saved/launched custom CAD vehicle (.rov.json)
var last_selected_variant: String = "" # "cad" or built-in variant_id


func _ready() -> void:
	load_prefs()
	if active_config == null:
		if last_selected_variant == "cad" and not last_custom_design_path.is_empty() and FileAccess.file_exists(last_custom_design_path):
			var restored: ROVConfig = ROVConfig.load_from_file(last_custom_design_path)
			if restored != null:
				restored.custom_design_path = last_custom_design_path
				active_config = restored
		if active_config == null:
			active_config = ROVConfig.create_bluerov2_standard()


func ensure_config() -> ROVConfig:
	if active_config == null:
		active_config = ROVConfig.create_bluerov2_standard()
	return active_config


func set_active_config(cfg: ROVConfig) -> void:
	if cfg != null:
		active_config = cfg.duplicate_config()
		if not active_config.cad_file_path.is_empty() or not active_config.custom_design_path.is_empty():
			last_selected_variant = "cad"
			if not active_config.custom_design_path.is_empty():
				last_custom_design_path = active_config.custom_design_path
		else:
			last_selected_variant = active_config.variant_id
		session_updated.emit()


func remember_custom_design(design_path: String, make_active_pref: bool = true, path: String = PREFS_PATH) -> void:
	if design_path.is_empty():
		return
	last_custom_design_path = design_path
	if make_active_pref:
		last_selected_variant = "cad"
	save_prefs(path)
	prefs_changed.emit(get_all_prefs())


func remember_builtin_variant(variant_id: String, path: String = PREFS_PATH) -> void:
	last_selected_variant = variant_id
	save_prefs(path)
	prefs_changed.emit(get_all_prefs())


func set_selected_site(site_id: String, env_profile: int = -1) -> void:
	var meta: Dictionary = UnderwaterWorld.get_dive_site_meta(site_id)
	selected_site_id = str(meta.get("id", "baslangic"))
	if env_profile >= 0:
		selected_env_profile = env_profile
	else:
		selected_env_profile = int(meta.get("default_profile", UnderwaterWorld.EnvironmentProfile.OPEN_SEA))
	session_updated.emit()


func save_from_rov(rov: ROVVehicle) -> void:
	if rov == null:
		return
	if rov.config != null:
		active_config = rov.config.duplicate_config()
	battery_percent = rov.battery_percent
	battery_mah_used = rov.battery_mah_used
	battery_dead = rov.battery_dead
	bms_tier = rov.bms_tier
	if rov.damage != null:
		damage_snapshot = {
			"variant_id": rov.config.variant_id if rov.config != null else "",
			"thruster_count": rov.config.thrusters.size() if rov.config != null else 0,
			"dome_scratch_level": rov.damage.dome_scratch_level,
			"light_states": rov.damage.light_states.duplicate(),
			"thruster_efficiency": rov.damage.thruster_efficiency.duplicate(),
			"thruster_fouled": rov.damage.thruster_fouled.duplicate(),
			"esc_burned": rov.damage.esc_burned.duplicate(),
			"esc_thermal_stress": rov.damage.esc_thermal_stress.duplicate(),
			"leak_detected": rov.damage.leak_detected,
			"leak_water_kg": rov.damage.leak_water_kg,
			"enclosure_imploded": rov.damage.enclosure_imploded,
			"pressure_warning_active": rov.damage.pressure_warning_active,
		}
	has_dive_return_state = true
	session_updated.emit()


static func _resize_float_array(src: PackedFloat32Array, target_len: int, fill_val: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(maxi(0, target_len))
	for i in range(out.size()):
		out[i] = src[i] if i < src.size() else fill_val
	return out


static func _resize_byte_array(src: PackedByteArray, target_len: int, fill_val: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(maxi(0, target_len))
	for i in range(out.size()):
		out[i] = src[i] if i < src.size() else fill_val
	return out


func apply_to_rov(rov: ROVVehicle) -> void:
	if rov == null or not has_dive_return_state:
		return
	var cur_vid: String = rov.config.variant_id if rov.config != null else ""
	var cur_tcnt: int = rov.config.thrusters.size() if rov.config != null else 0
	var snap_vid: String = str(damage_snapshot.get("variant_id", ""))
	var snap_tcnt: int = int(damage_snapshot.get("thruster_count", -1))
	if not damage_snapshot.is_empty():
		var vid_mismatch: bool = (not snap_vid.is_empty() and not cur_vid.is_empty() and snap_vid != cur_vid)
		var cnt_mismatch: bool = (snap_tcnt >= 0 and cur_tcnt > 0 and snap_tcnt != cur_tcnt)
		if vid_mismatch or cnt_mismatch:
			push_warning("GameSession.apply_to_rov: damage snapshot mismatch (%s/%d vs %s/%d); repairing safely" % [snap_vid, snap_tcnt, cur_vid, cur_tcnt])
			repair_and_recharge()
			return

	rov.battery_dead = battery_dead
	rov.battery_mah_used = battery_mah_used
	if battery_dead:
		rov.battery_voltage = 0.0
		rov.battery_percent = 0.0
		rov.bms_tier = maxi(bms_tier, 4)
	else:
		rov.battery_percent = battery_percent
		rov.bms_tier = bms_tier
	if rov.damage != null and not damage_snapshot.is_empty():
		rov.damage.dome_scratch_level = float(damage_snapshot.get("dome_scratch_level", 0.0))
		if damage_snapshot.has("light_states"):
			rov.damage.light_states = (damage_snapshot["light_states"] as PackedInt32Array).duplicate()
		if damage_snapshot.has("thruster_efficiency"):
			var eff_in: PackedFloat32Array = damage_snapshot["thruster_efficiency"] as PackedFloat32Array
			rov.damage.thruster_efficiency = _resize_float_array(eff_in, cur_tcnt, 1.0) if cur_tcnt > 0 else eff_in.duplicate()
		if damage_snapshot.has("thruster_fouled"):
			var fl_in: PackedByteArray = damage_snapshot["thruster_fouled"] as PackedByteArray
			rov.damage.thruster_fouled = _resize_byte_array(fl_in, cur_tcnt, 0) if cur_tcnt > 0 else fl_in.duplicate()
		if damage_snapshot.has("esc_burned"):
			var eb_in: PackedByteArray = damage_snapshot["esc_burned"] as PackedByteArray
			var eb: PackedByteArray = _resize_byte_array(eb_in, cur_tcnt, 0) if cur_tcnt > 0 else eb_in.duplicate()
			rov.damage.esc_burned = eb
			for i in range(mini(eb.size(), cur_tcnt)):
				if eb[i] != 0:
					rov.set_thruster_failed(i, true)
		if damage_snapshot.has("esc_thermal_stress"):
			var ts_in: PackedFloat32Array = damage_snapshot["esc_thermal_stress"] as PackedFloat32Array
			rov.damage.esc_thermal_stress = _resize_float_array(ts_in, cur_tcnt, 0.0) if cur_tcnt > 0 else ts_in.duplicate()
		rov.damage.leak_detected = bool(damage_snapshot.get("leak_detected", false))
		rov.damage.leak_water_kg = float(damage_snapshot.get("leak_water_kg", 0.0))
		rov.damage.enclosure_imploded = bool(damage_snapshot.get("enclosure_imploded", false))
		rov.damage.pressure_warning_active = bool(damage_snapshot.get("pressure_warning_active", false))


func has_damage_or_drain() -> bool:
	if not has_dive_return_state:
		return false
	if battery_dead or battery_percent < 99.5:
		return true
	if bool(damage_snapshot.get("leak_detected", false)) or bool(damage_snapshot.get("enclosure_imploded", false)):
		return true
	if float(damage_snapshot.get("dome_scratch_level", 0.0)) > 0.02:
		return true
	var eb_v: Variant = damage_snapshot.get("esc_burned", PackedByteArray())
	if eb_v is PackedByteArray:
		for f in (eb_v as PackedByteArray):
			if f != 0:
				return true
	var th_v: Variant = damage_snapshot.get("thruster_efficiency", PackedFloat32Array())
	if th_v is PackedFloat32Array:
		for hv in (th_v as PackedFloat32Array):
			if hv < 0.99:
				return true
	return false


func get_status_summary_tr() -> String:
	if not has_dive_return_state:
		return "Araç dalışa hazır — Pil %100 | Hasar yok"
	var parts: PackedStringArray = ["Pil %%%d" % int(roundf(battery_percent))]
	if battery_dead:
		parts.append("BATARYA ÖLÜ (0.0 V)")
	if bool(damage_snapshot.get("enclosure_imploded", false)):
		parts.append("BASINÇLI HAZNE PATLADI")
	if bool(damage_snapshot.get("leak_detected", false)):
		parts.append("SIZINTI %.2f kg" % float(damage_snapshot.get("leak_water_kg", 0.0)))
	var burned_cnt: int = 0
	var eb_v: Variant = damage_snapshot.get("esc_burned", PackedByteArray())
	if eb_v is PackedByteArray:
		for f in (eb_v as PackedByteArray):
			if f != 0:
				burned_cnt += 1
	if burned_cnt > 0:
		parts.append("%d ESC Yanık" % burned_cnt)
	var scr: float = float(damage_snapshot.get("dome_scratch_level", 0.0))
	if scr > 0.02:
		parts.append("Kubbe Çizik %%%d" % int(roundf(scr * 100.0)))
	return " | ".join(parts)


func repair_and_recharge() -> void:
	battery_percent = 100.0
	battery_mah_used = 0.0
	battery_dead = false
	bms_tier = 0
	damage_snapshot.clear()
	has_dive_return_state = false
	if active_config != null:
		for t in active_config.thrusters:
			t["failed"] = false
	repair_completed.emit()
	session_updated.emit()


static func _normalize_tether_mode(mode_val: String) -> String:
	var low: String = mode_val.strip_edges().to_lower()
	if low == "simplified" or low == "off":
		return low
	return "realistic"


func is_usv_site(site_id: String = "") -> bool:
	var sid: String = selected_site_id if site_id.is_empty() else site_id
	return sid == "acik_deniz_kemi"


func is_kemi_site(site_id: String = "") -> bool:
	return is_usv_site(site_id)


func get_effective_tether_length_m(site_id: String = "") -> float:
	var sid: String = selected_site_id if site_id.is_empty() else site_id
	match tether_length_preset:
		"30": return 30.0
		"50": return 50.0
		"100": return 100.0
		"150": return 150.0
		"250": return 250.0
		"custom": return clampf(custom_tether_length_m, 15.0, 500.0)
		_:
			var meta: Dictionary = UnderwaterWorld.get_dive_site_meta(sid)
			return float(meta.get("max_tether_m", 50.0 if sid == "acik_deniz_kemi" else 185.0))


func set_tether_length_preset(preset: String, custom_m: float = -1.0, path: String = PREFS_PATH) -> void:
	var p: String = preset.strip_edges().to_lower()
	if not (p in ["auto", "30", "50", "100", "150", "250", "custom"]):
		p = "auto"
	tether_length_preset = p
	if custom_m > 0.0:
		custom_tether_length_m = clampf(custom_m, 15.0, 500.0)
	if active_config != null:
		active_config.set("custom_tether_length_m", 0.0 if p == "auto" else get_effective_tether_length_m())
	save_prefs(path)
	prefs_changed.emit(get_all_prefs())
	session_updated.emit()


func set_usv_selection(variant_id: String, livery_id: String = "", bow_cam: Variant = null, support_mode: String = "", path: String = PREFS_PATH) -> void:
	if variant_id in ["kemi_utras", "kemi_jet", "kemi_carrier", "blueboat"]:
		selected_usv_variant = variant_id
	if not livery_id.is_empty() and livery_id in ["degz_black", "degz_orange", "tactical_red", "marine_yellow", "blue_robotics"]:
		selected_usv_livery = livery_id
	if bow_cam != null:
		selected_usv_bow_cam = bool(bow_cam)
	if not support_mode.is_empty() and support_mode in ["drift", "loiter", "follow_rov"]:
		selected_usv_support_mode = support_mode
	save_prefs(path)
	prefs_changed.emit(get_all_prefs())
	session_updated.emit()


func set_usv_options(carry_rov: Variant = null, has_dvl: Variant = null, has_sonar: Variant = null, path: String = PREFS_PATH) -> void:
	if carry_rov != null:
		usv_carry_rov = bool(carry_rov)
	if has_dvl != null:
		usv_has_dvl = bool(has_dvl)
	if has_sonar != null:
		usv_has_sonar = bool(has_sonar)
	save_prefs(path)
	prefs_changed.emit(get_all_prefs())
	session_updated.emit()


func set_weather_settings(preset_id: String = "", time_mode: String = "", path: String = PREFS_PATH) -> void:
	if not preset_id.is_empty() and preset_id in ["auto", "sunny", "cloudy", "foggy", "windy", "storm"]:
		weather_preset = preset_id
	if not time_mode.is_empty() and time_mode in ["auto", "morning", "noon", "sunset", "night"]:
		time_of_day_mode = time_mode
	save_prefs(path)
	prefs_changed.emit(get_all_prefs())
	session_updated.emit()


func set_usv_slalom_records(records: Dictionary, path: String = PREFS_PATH) -> void:
	if records.is_empty():
		return
	var changed: bool = false
	for k in records.keys():
		var vid: String = str(k)
		var val: float = float(records[k])
		if not vid.is_empty() and val > 0.0:
			var prev: float = float(usv_slalom_records.get(vid, 0.0))
			if prev <= 0.0 or val < prev - 0.001:
				usv_slalom_records[vid] = snappedf(val, 0.01)
				changed = true
	if changed:
		save_prefs(path)
		prefs_changed.emit(get_all_prefs())


func get_usv_slalom_records() -> Dictionary:
	return usv_slalom_records.duplicate(true)


func get_all_prefs() -> Dictionary:
	return {
		"tutorials_enabled": tutorials_enabled,
		"world_markers_enabled": world_markers_enabled,
		"battery_drain_scale": battery_drain_scale,
		"tether_mode": tether_mode,
		"tether_type": ensure_config().tether_type,
		"completed_tutorials": completed_tutorials.duplicate(),
		"selected_usv_variant": selected_usv_variant,
		"selected_usv_livery": selected_usv_livery,
		"selected_usv_bow_cam": selected_usv_bow_cam,
		"selected_usv_support_mode": selected_usv_support_mode,
		"usv_carry_rov": usv_carry_rov,
		"usv_has_dvl": usv_has_dvl,
		"usv_has_sonar": usv_has_sonar,
		"weather_preset": weather_preset,
		"time_of_day_mode": time_of_day_mode,
		"tether_length_preset": tether_length_preset,
		"custom_tether_length_m": custom_tether_length_m,
		"usv_slalom_records": usv_slalom_records.duplicate(true),
		"last_custom_design_path": last_custom_design_path,
		"last_selected_variant": last_selected_variant,
	}


func get_pref(key: String, default_val: Variant = null) -> Variant:
	match key:
		"tutorials_enabled": return tutorials_enabled
		"world_markers_enabled": return world_markers_enabled
		"battery_drain_scale": return battery_drain_scale
		"tether_mode": return tether_mode
		"tether_type": return ensure_config().tether_type
		"completed_tutorials": return completed_tutorials.duplicate()
		"selected_usv_variant": return selected_usv_variant
		"selected_usv_livery": return selected_usv_livery
		"selected_usv_bow_cam": return selected_usv_bow_cam
		"selected_usv_support_mode": return selected_usv_support_mode
		"usv_carry_rov": return usv_carry_rov
		"usv_has_dvl": return usv_has_dvl
		"usv_has_sonar": return usv_has_sonar
		"weather_preset": return weather_preset
		"time_of_day_mode": return time_of_day_mode
		"tether_length_preset": return tether_length_preset
		"custom_tether_length_m": return custom_tether_length_m
		"usv_slalom_records": return usv_slalom_records.duplicate(true)
		"last_custom_design_path": return last_custom_design_path
		"last_selected_variant": return last_selected_variant
		_: return default_val


func set_pref(key: String, value: Variant, path: String = PREFS_PATH) -> void:
	match key:
		"tutorials_enabled":
			tutorials_enabled = bool(value)
		"world_markers_enabled":
			world_markers_enabled = bool(value)
		"battery_drain_scale":
			var sc: float = float(value)
			battery_drain_scale = 8.0 if sc >= 6.0 else (4.0 if sc >= 2.5 else 1.0)
		"tether_mode":
			tether_mode = _normalize_tether_mode(str(value))
		"tether_type":
			if not TetherSim.CABLES.has(str(value)):
				return
			ensure_config().tether_type = str(value)
		"completed_tutorials":
			completed_tutorials.clear()
			if value is Array:
				for item in (value as Array):
					var sid: String = str(item)
					if not sid.is_empty() and not completed_tutorials.has(sid):
						completed_tutorials.append(sid)
		_:
			return
	save_prefs(path)
	prefs_changed.emit(get_all_prefs())


func set_tutorials_enabled(enabled: bool, path: String = PREFS_PATH) -> void:
	set_pref("tutorials_enabled", enabled, path)


func set_world_markers_enabled(enabled: bool, path: String = PREFS_PATH) -> void:
	set_pref("world_markers_enabled", enabled, path)


func set_battery_drain_scale(scale_val: float, path: String = PREFS_PATH) -> void:
	set_pref("battery_drain_scale", scale_val, path)


func set_tether_mode(mode_val: String, path: String = PREFS_PATH) -> void:
	set_pref("tether_mode", mode_val, path)


func mark_tutorial_completed(tut_id: String, path: String = PREFS_PATH) -> void:
	if tut_id.is_empty() or completed_tutorials.has(tut_id):
		return
	completed_tutorials.append(tut_id)
	save_prefs(path)
	prefs_changed.emit(get_all_prefs())


func reset_tutorials(path: String = PREFS_PATH) -> void:
	completed_tutorials.clear()
	save_prefs(path)
	prefs_changed.emit(get_all_prefs())


func load_prefs(path: String = PREFS_PATH) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		var d := parsed as Dictionary
		tutorials_enabled = bool(d.get("tutorials_enabled", true))
		world_markers_enabled = bool(d.get("world_markers_enabled", true))
		var sc: float = float(d.get("battery_drain_scale", 1.0))
		battery_drain_scale = 8.0 if sc >= 6.0 else (4.0 if sc >= 2.5 else 1.0)
		tether_mode = _normalize_tether_mode(str(d.get("tether_mode", "realistic")))
		var t_kind: String = str(d.get("tether_type", "neutral"))
		if active_config != null:
			active_config.tether_type = t_kind if TetherSim.CABLES.has(t_kind) else "neutral"
		var uv: String = str(d.get("selected_usv_variant", "kemi_utras"))
		if uv in ["kemi_utras", "kemi_jet", "kemi_carrier", "blueboat"]:
			selected_usv_variant = uv
		var ul: String = str(d.get("selected_usv_livery", "degz_black"))
		if ul in ["degz_black", "degz_orange", "tactical_red", "marine_yellow", "blue_robotics"]:
			selected_usv_livery = ul
		selected_usv_bow_cam = bool(d.get("selected_usv_bow_cam", true))
		var usm: String = str(d.get("selected_usv_support_mode", "drift"))
		if usm in ["drift", "loiter", "follow_rov"]:
			selected_usv_support_mode = usm
		usv_carry_rov = bool(d.get("usv_carry_rov", true))
		usv_has_dvl = bool(d.get("usv_has_dvl", true))
		usv_has_sonar = bool(d.get("usv_has_sonar", true))
		var wp_s: String = str(d.get("weather_preset", "auto"))
		if wp_s in ["auto", "sunny", "cloudy", "foggy", "windy", "storm"]:
			weather_preset = wp_s
		var tm_s: String = str(d.get("time_of_day_mode", "auto"))
		if tm_s in ["auto", "morning", "noon", "sunset", "night"]:
			time_of_day_mode = tm_s
		var tlp: String = str(d.get("tether_length_preset", "auto"))
		if tlp in ["auto", "30", "50", "100", "150", "250", "custom"]:
			tether_length_preset = tlp
		custom_tether_length_m = clampf(float(d.get("custom_tether_length_m", 50.0)), 15.0, 500.0)
		usv_slalom_records.clear()
		var rec_v: Variant = d.get("usv_slalom_records", {})
		if rec_v is Dictionary:
			for rk in (rec_v as Dictionary).keys():
				var rv: float = float((rec_v as Dictionary)[rk])
				if rv > 0.0:
					usv_slalom_records[str(rk)] = rv
		last_custom_design_path = str(d.get("last_custom_design_path", ""))
		last_selected_variant = str(d.get("last_selected_variant", ""))
		completed_tutorials.clear()
		var comp_v: Variant = d.get("completed_tutorials", [])
		if comp_v is Array:
			for item in (comp_v as Array):
				var sid: String = str(item)
				if not sid.is_empty() and not completed_tutorials.has(sid):
					completed_tutorials.append(sid)
		prefs_changed.emit(get_all_prefs())
		return true
	return false


func save_prefs(path: String = PREFS_PATH) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(get_all_prefs(), "\t"))
	f.close()
	return OK


func get_unmounted_rack_items(cfg: ROVConfig = null) -> Dictionary:
	## Maps each env_atolye RackSlot_* name to the accessory GLBs currently NOT mounted on cfg.
	var c: ROVConfig = cfg if cfg != null else ensure_config()
	var ft: String = c.get_front_tool_id()
	var out: Dictionary = {}
	if ft != "newton":
		out["RackSlot_Gripper"] = ["acc_newton_gripper.glb"]
	if ft != "rope_cutter":
		out["RackSlot_Cutter"] = ["acc_rope_cutter.glb"]
	if ft != "cleaning_brush":
		out["RackSlot_Brush"] = ["acc_cleaning_brush.glb"]
	if ft != "lift_bag":
		out["RackSlot_LiftBag"] = ["acc_lift_bag_dispenser.glb"]
	if ft != "thermal_probe":
		out["RackSlot_Probe"] = ["acc_thermal_probe.glb"]
	if ft != "heavy_arm_5dof":
		out["RackSlot_HeavyArm"] = ["acc_heavy_arm_5dof.glb"]
	var sensors: Array[String] = []
	if not c.has_sonar:
		sensors.append("acc_ping360_sonar.glb")
	if not c.has_dvl:
		sensors.append("acc_dvl_a50.glb")
	if not c.has_altimeter():
		sensors.append("acc_ping1d_altimeter.glb")
	if not c.has_lasers():
		sensors.append("acc_scaling_lasers.glb")
	if not sensors.is_empty():
		out["RackSlot_Sensors"] = sensors
	return out
