class_name OceanCurrentField
extends RefCounted

## Physical 3-Layer Dynamic Ocean Current, Gust, Beaufort Sea State & Salinity Engine.
## Implements ROVLAB_ORTAMLAR_GORSELLIK_VE_USV_PLANI.md Section 3:
##   - 5 Beaufort Sea State Presets (Test Pool B0 .. Stormy Offshore B5-B6)
##   - 2-Octave Smooth Time-Varying Gusts & Compass Direction Wander
##   - 3-Layer Depth Shear (Surface Wind/Ekman 0..-6m, Mid-Water, Sub-Thermocline Counter-Flow)
##   - Seabed Boundary-Layer Friction Slowdown (< 1.5 m above seabed)
##   - Direct Salinity Coupling (1000 Freshwater / 1025 Seawater / 1030 High-Salinity Med)
##   - Deterministic Reproducible Seed ("Rastgele Deniz Üret")

enum BeaufortPreset {
	POOL_B0 = 0,
	CALM_BAY_B1 = 1,
	OPEN_SEA_B3 = 2,
	STRAIT_B4 = 3,
	STORM_B5 = 4,
}

const PRESETS: Array[Dictionary] = [
	{
		"id": BeaufortPreset.POOL_B0,
		"label": "Havuz B0",
		"full_name": "Kapalı Test Havuzu (B0 — Durgun)",
		"wave_m": 0.0,
		"current_mps": 0.0,
		"gust_strength": 0.0,
		"dir_wander_deg": 0.0,
		"dynamic_enabled": false,
		"multilayer_enabled": false,
		"turbidity": 0.03,
		"salinity": 1000.0,
	},
	{
		"id": BeaufortPreset.CALM_BAY_B1,
		"label": "Koy B1",
		"full_name": "Sakin Koy (B1–B2 — Hafif Sürüklenme)",
		"wave_m": 0.18,
		"current_mps": 0.14,
		"gust_strength": 0.15,
		"dir_wander_deg": 18.0,
		"dynamic_enabled": true,
		"multilayer_enabled": false,
		"turbidity": 0.14,
		"salinity": 1025.0,
	},
	{
		"id": BeaufortPreset.OPEN_SEA_B3,
		"label": "Açık B3",
		"full_name": "Açık Deniz (B3 — Doğal Çırpıntı & Akıntı)",
		"wave_m": 0.38,
		"current_mps": 0.28,
		"gust_strength": 0.30,
		"dir_wander_deg": 28.0,
		"dynamic_enabled": true,
		"multilayer_enabled": true,
		"turbidity": 0.18,
		"salinity": 1025.0,
	},
	{
		"id": BeaufortPreset.STRAIT_B4,
		"label": "Boğaz B4",
		"full_name": "Boğaz / Kanal Akıntısı (B4 — Çapraz Katman)",
		"wave_m": 0.75,
		"current_mps": 0.65,
		"gust_strength": 0.35,
		"dir_wander_deg": 32.0,
		"dynamic_enabled": true,
		"multilayer_enabled": true,
		"turbidity": 0.28,
		"salinity": 1025.0,
	},
	{
		"id": BeaufortPreset.STORM_B5,
		"label": "Fırtına B5",
		"full_name": "Fırtınalı Offshore (B5–B6 — Şiddetli Sağanak)",
		"wave_m": 1.45,
		"current_mps": 1.05,
		"gust_strength": 0.45,
		"dir_wander_deg": 42.0,
		"dynamic_enabled": true,
		"multilayer_enabled": true,
		"turbidity": 0.38,
		"salinity": 1030.0,
	},
]

var beaufort_preset: int = BeaufortPreset.CALM_BAY_B1
var base_speed_mps: float = 0.0
var base_dir_deg: float = 90.0
var wave_height_m: float = 0.14
var turbidity: float = 0.16
var salinity_kg_m3: float = 1025.0
var thermocline_depth_m: float = 18.0
var dynamic_gusts_enabled: bool = false
var gust_strength: float = 0.30
var dir_wander_deg: float = 28.0
var multilayer_shear_enabled: bool = true
var seed_id: int = 10420


func apply_beaufort_preset(preset_id: int) -> Dictionary:
	var pid: int = clampi(preset_id, 0, PRESETS.size() - 1)
	var p: Dictionary = PRESETS[pid]
	beaufort_preset = pid
	base_speed_mps = float(p["current_mps"])
	wave_height_m = float(p["wave_m"])
	gust_strength = float(p["gust_strength"])
	dir_wander_deg = float(p["dir_wander_deg"])
	dynamic_gusts_enabled = bool(p["dynamic_enabled"])
	multilayer_shear_enabled = bool(p["multilayer_enabled"])
	turbidity = float(p["turbidity"])
	salinity_kg_m3 = float(p["salinity"])
	return p


func randomize_sea(custom_seed: int = -1) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	if custom_seed >= 0:
		seed_id = custom_seed
	else:
		rng.randomize()
		seed_id = rng.randi_range(10000, 99999)
	rng.seed = seed_id

	var profile_pick: int = rng.randi_range(0, 4)
	var beaufort_pick: int = BeaufortPreset.POOL_B0 if profile_pick == 4 else rng.randi_range(1, 4)
	apply_beaufort_preset(beaufort_pick)

	base_dir_deg = roundf(rng.randf_range(0.0, 355.0) / 5.0) * 5.0
	if beaufort_pick != BeaufortPreset.POOL_B0:
		base_speed_mps = snappedf(clampf(base_speed_mps * rng.randf_range(0.75, 1.25), 0.08, 1.35), 0.02)
		wave_height_m = snappedf(clampf(wave_height_m * rng.randf_range(0.70, 1.25), 0.06, 1.50), 0.02)
		thermocline_depth_m = snappedf(rng.randf_range(10.0, 24.0), 1.0)
		gust_strength = snappedf(rng.randf_range(0.15, 0.45), 0.05)
		dir_wander_deg = roundf(rng.randf_range(15.0, 42.0))
		dynamic_gusts_enabled = true
		multilayer_shear_enabled = rng.randf() > 0.25

	if profile_pick == 2 or profile_pick == 4: # TURBID_LAKE or TEST_POOL -> freshwater
		salinity_kg_m3 = 1000.0
	else:
		salinity_kg_m3 = 1030.0 if rng.randf() > 0.65 else 1025.0

	if profile_pick == 2:
		turbidity = snappedf(rng.randf_range(0.58, 0.88), 0.02)
	elif profile_pick == 3:
		turbidity = snappedf(rng.randf_range(0.22, 0.42), 0.02)
	elif profile_pick == 4:
		turbidity = 0.03

	return {
		"seed": seed_id,
		"env_profile": profile_pick,
		"beaufort": beaufort_pick,
		"speed_mps": base_speed_mps,
		"dir_deg": base_dir_deg,
		"wave_m": wave_height_m,
		"salinity": salinity_kg_m3,
	}


func get_instantaneous_base_current(time_s: float, speed_override: float = -1.0, dir_override_deg: float = NAN) -> Vector3:
	var spd: float = base_speed_mps if speed_override < 0.0 else speed_override
	var dir_deg: float = base_dir_deg if is_nan(dir_override_deg) else dir_override_deg
	if spd <= 1e-4:
		return Vector3.ZERO
	if dynamic_gusts_enabled:
		var g_n: float = _smooth_noise_1d(time_s / 34.0, float(seed_id % 997) * 0.13)
		var g_n2: float = _smooth_noise_1d(time_s / 15.0, float((seed_id * 7) % 991) * 0.19)
		var gust_f: float = 1.0 + gust_strength * (g_n * 0.68 + g_n2 * 0.32)
		spd = maxf(0.0, spd * gust_f)
		var d_n: float = _smooth_noise_1d(time_s / 48.0, float((seed_id * 13) % 983) * 0.23)
		dir_deg += d_n * dir_wander_deg
	var rad: float = deg_to_rad(dir_deg)
	return Vector3(sin(rad), 0.0, -cos(rad)) * spd


func sample_depth_layer_current(world_pos: Vector3, time_s: float, base_override: Vector3 = Vector3(NAN, NAN, NAN), seabed_y: float = -100.0) -> Vector3:
	var base_v: Vector3 = get_instantaneous_base_current(time_s) if is_nan(base_override.x) else base_override
	var spd0: float = Vector2(base_v.x, base_v.z).length()
	if spd0 <= 1e-4:
		return Vector3.ZERO

	var depth_m: float = maxf(0.0, -world_pos.y)
	var vel: Vector3 = base_v
	if multilayer_shear_enabled:
		var base_ang: float = atan2(base_v.x, -base_v.z)
		var layer_spd_mul: float = 1.0
		var layer_rot_rad: float = 0.0
		if depth_m < 6.0:
			# Surface wind/wave Ekman drift layer (stronger, slight veer)
			var surf_t: float = 1.0 - clampf(depth_m / 6.0, 0.0, 1.0)
			layer_spd_mul = lerpf(1.0, 1.15, surf_t)
			layer_rot_rad = deg_to_rad(-18.0 * surf_t)
		elif depth_m > thermocline_depth_m - 3.0:
			# Sub-thermocline cross / counter-current (Bosphorus / deep ocean shear!)
			var deep_t: float = clampf((depth_m - (thermocline_depth_m - 3.0)) / 6.0, 0.0, 1.0)
			layer_spd_mul = lerpf(1.0, 0.72, deep_t)
			layer_rot_rad = deg_to_rad(65.0 * deep_t)
		var ang_l: float = base_ang + layer_rot_rad
		vel = Vector3(sin(ang_l), 0.0, -cos(ang_l)) * (spd0 * layer_spd_mul)
	else:
		var shear: float = lerpf(1.12, 0.72, clampf(depth_m / 30.0, 0.0, 1.0))
		vel = base_v * shear

	# Bottom seabed boundary-layer slowdown within 1.5 m of the seafloor
	var alt_m: float = world_pos.y - seabed_y
	if alt_m < 1.5:
		var bl_f: float = lerpf(0.38, 1.0, clampf(alt_m / 1.5, 0.0, 1.0))
		vel *= bl_f
	return vel


func get_layer_summary(time_s: float) -> Dictionary:
	var v_surf: Vector3 = sample_depth_layer_current(Vector3(0.0, -2.0, 0.0), time_s)
	var v_mid: Vector3 = sample_depth_layer_current(Vector3(0.0, -10.0, 0.0), time_s)
	var v_deep: Vector3 = sample_depth_layer_current(Vector3(0.0, -(thermocline_depth_m + 5.0), 0.0), time_s)
	return {
		"surface_speed": v_surf.length(),
		"surface_deg": fposmod(rad_to_deg(atan2(v_surf.x, -v_surf.z)), 360.0) if v_surf.length() > 1e-4 else fposmod(base_dir_deg, 360.0),
		"mid_speed": v_mid.length(),
		"mid_deg": fposmod(rad_to_deg(atan2(v_mid.x, -v_mid.z)), 360.0) if v_mid.length() > 1e-4 else fposmod(base_dir_deg, 360.0),
		"deep_speed": v_deep.length(),
		"deep_deg": fposmod(rad_to_deg(atan2(v_deep.x, -v_deep.z)), 360.0) if v_deep.length() > 1e-4 else fposmod(base_dir_deg + (65.0 if multilayer_shear_enabled else 0.0), 360.0),
	}


static func _smooth_noise_1d(x: float, phase: float) -> float:
	# Smooth C2 value noise in [-1, +1]
	var t: float = x + phase
	var i0: float = floorf(t)
	var f: float = t - i0
	var u: float = f * f * (3.0 - 2.0 * f)
	var a: float = _hash1(i0)
	var b: float = _hash1(i0 + 1.0)
	return lerpf(a, b, u) * 2.0 - 1.0


static func _hash1(n: float) -> float:
	return fposmod(sin(n * 127.1 + 311.7) * 43758.5453123, 1.0)
