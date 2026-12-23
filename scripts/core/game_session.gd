extends Node

## Persistent GameSession Autoload Singleton:
##   Survives workshop_scene.tscn <-> dive_scene.tscn transitions seamlessly.
##   Stores active ROVConfig, selected dive site & environment profile,
##   damage & battery return state from dives, and user preferences (player_prefs.json).

signal session_updated()
signal repair_completed()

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

# Player Preferences (mirrored with ContextualTutorialManager & user://player_prefs.json)
var tutorials_enabled: bool = true
var world_markers_enabled: bool = true
var battery_drain_scale: float = 1.0
var completed_tutorials: Array[String] = []


func _ready() -> void:
	if active_config == null:
		active_config = ROVConfig.create_bluerov2_standard()
	load_prefs()


func ensure_config() -> ROVConfig:
	if active_config == null:
		active_config = ROVConfig.create_bluerov2_standard()
	return active_config


func set_active_config(cfg: ROVConfig) -> void:
	if cfg != null:
		active_config = cfg.duplicate_config()
		session_updated.emit()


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


func apply_to_rov(rov: ROVVehicle) -> void:
	if rov == null or not has_dive_return_state:
		return
	rov.battery_percent = battery_percent
	rov.battery_mah_used = battery_mah_used
	rov.battery_dead = battery_dead
	rov.bms_tier = bms_tier
	if rov.damage != null and not damage_snapshot.is_empty():
		rov.damage.dome_scratch_level = float(damage_snapshot.get("dome_scratch_level", 0.0))
		if damage_snapshot.has("light_states"):
			rov.damage.light_states = (damage_snapshot["light_states"] as PackedInt32Array).duplicate()
		if damage_snapshot.has("thruster_efficiency"):
			rov.damage.thruster_efficiency = (damage_snapshot["thruster_efficiency"] as PackedFloat32Array).duplicate()
		if damage_snapshot.has("thruster_fouled"):
			rov.damage.thruster_fouled = (damage_snapshot["thruster_fouled"] as PackedByteArray).duplicate()
		if damage_snapshot.has("esc_burned"):
			var eb: PackedByteArray = (damage_snapshot["esc_burned"] as PackedByteArray).duplicate()
			rov.damage.esc_burned = eb
			for i in range(mini(eb.size(), rov.config.thrusters.size())):
				if eb[i] != 0:
					rov.set_thruster_failed(i, true)
		if damage_snapshot.has("esc_thermal_stress"):
			rov.damage.esc_thermal_stress = (damage_snapshot["esc_thermal_stress"] as PackedFloat32Array).duplicate()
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


func load_prefs(path: String = PREFS_PATH) -> void:
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		var d := parsed as Dictionary
		tutorials_enabled = bool(d.get("tutorials_enabled", true))
		world_markers_enabled = bool(d.get("world_markers_enabled", true))
		var sc: float = float(d.get("battery_drain_scale", 1.0))
		battery_drain_scale = 8.0 if sc >= 6.0 else (4.0 if sc >= 2.5 else 1.0)
		completed_tutorials.clear()
		var comp_v: Variant = d.get("completed_tutorials", [])
		if comp_v is Array:
			for item in (comp_v as Array):
				var sid: String = str(item)
				if not sid.is_empty() and not completed_tutorials.has(sid):
					completed_tutorials.append(sid)


func save_prefs(path: String = PREFS_PATH) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"tutorials_enabled": tutorials_enabled,
		"world_markers_enabled": world_markers_enabled,
		"battery_drain_scale": battery_drain_scale,
		"completed_tutorials": completed_tutorials.duplicate(),
	}, "\t"))
	f.close()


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
