class_name WeatherTimeSystem
extends Node3D

## Dynamic maritime weather, sea state, rain, lightning, fog & smooth Day/Night
## controller for the Open-Ocean map (`acik_deniz_kemi`).

signal weather_changed(weather_id: String, label_tr: String)
signal lightning_struck()

const WEATHER_ORDER: Array[String] = ["auto", "sunny", "cloudy", "foggy", "windy", "storm"]
const CONCRETE_WEATHERS: Array[String] = ["sunny", "cloudy", "foggy", "windy", "storm"]

const WEATHER_PRESETS: Dictionary = {
	"auto": {
		"label_tr": "Rastgele Dinamik",
		"wave_amp": 0.14,
		"wind_mps": 2.4,
		"fog_density": 0.00045,
		"rain": 0.0,
		"cloud": 0.14,
	},
	"sunny": {
		"label_tr": "Güneşli (Sakin)",
		"wave_amp": 0.14,
		"wind_mps": 2.4,
		"fog_density": 0.00045,
		"rain": 0.0,
		"cloud": 0.14,
	},
	"cloudy": {
		"label_tr": "Parçalı Bulutlu",
		"wave_amp": 0.28,
		"wind_mps": 5.4,
		"fog_density": 0.0012,
		"rain": 0.0,
		"cloud": 0.60,
	},
	"foggy": {
		"label_tr": "Sisli (Düşük Görüş)",
		"wave_amp": 0.20,
		"wind_mps": 3.2,
		"fog_density": 0.0175,
		"rain": 0.0,
		"cloud": 0.78,
	},
	"windy": {
		"label_tr": "Rüzgarlı / Dalgalı",
		"wave_amp": 0.50,
		"wind_mps": 11.2,
		"fog_density": 0.0018,
		"rain": 0.12,
		"cloud": 0.68,
	},
	"storm": {
		"label_tr": "Fırtına (Yağmur + Şimşek)",
		"wave_amp": 0.72,
		"wind_mps": 16.5,
		"fog_density": 0.0085,
		"rain": 1.0,
		"cloud": 0.96,
	},
}

const WEATHER_WEIGHTS: Dictionary = {
	"sunny": 2.6,
	"cloudy": 2.4,
	"foggy": 1.4,
	"windy": 1.9,
	"storm": 1.15,
}

const TIME_ORDER: Array[String] = ["auto", "morning", "noon", "sunset", "night"]

const TIME_MODES: Dictionary = {
	"auto": {"label_tr": "Gece-Gündüz Döngüsü", "hour": 10.8},
	"morning": {"label_tr": "Altın Şafak", "hour": 7.1},
	"noon": {"label_tr": "Öğlen", "hour": 12.8},
	"sunset": {"label_tr": "Gün Batımı", "hour": 18.4},
	"night": {"label_tr": "Ay Işıklı Gece", "hour": 23.2},
}

const AUTO_HOLD_MIN_S: float = 190.0
const AUTO_HOLD_MAX_S: float = 260.0
const AUTO_TRANSITION_S: float = 28.0
const MANUAL_TRANSITION_S: float = 8.0
const AUTO_TIME_RATE_H_PER_S: float = 0.032
const DEFAULT_START_HOUR: float = 10.8

const LIGHTNING_INTERVAL_MIN_S: float = 10.0
const LIGHTNING_INTERVAL_MAX_S: float = 22.0
const LIGHTNING_DECAY_S: float = 0.45

const FOG_MIN_DENSITY: float = 0.00045
const FOG_MAX_DENSITY: float = 0.0175

var _rng := RandomNumberGenerator.new()
var _weather_preset: String = "auto"
var _weather_id: String = "sunny"
var _time_mode: String = "auto"

var _hour_24: float = DEFAULT_START_HOUR
var _target_hour_24: float = DEFAULT_START_HOUR
var _time_transitioning: bool = false

var _from_wave_amp: float = 0.14
var _from_wind_mps: float = 2.4
var _from_fog_density: float = 0.00045
var _from_rain_01: float = 0.0
var _from_cloud_cover: float = 0.14

var _to_wave_amp: float = 0.14
var _to_wind_mps: float = 2.4
var _to_fog_density: float = 0.00045
var _to_rain_01: float = 0.0
var _to_cloud_cover: float = 0.14

var _wave_amp: float = 0.14
var _wind_mps: float = 2.4
var _fog_density: float = 0.00045
var _rain_01: float = 0.0
var _cloud_cover: float = 0.14

var _trans_t: float = 1.0
var _trans_dur: float = AUTO_TRANSITION_S
var _next_shift_s: float = 220.0
var _wind_base_az_rad: float = 0.66
var _elapsed_s: float = 0.0

var _lightning_flash: float = 0.0
var _lightning_age_s: float = 99.0
var _lightning_cooldown_s: float = 14.0

var _rain_particles: GPUParticles3D
var _rain_process_mat: ParticleProcessMaterial
var _rain_draw_mat: StandardMaterial3D
var _rain_ready: bool = false
var _last_state: Dictionary = {}


static func get_weather_options() -> Array[Array]:
	var out: Array[Array] = []
	for id: String in WEATHER_ORDER:
		var spec: Dictionary = WEATHER_PRESETS[id]
		out.append([id, str(spec["label_tr"])])
	return out


static func get_time_options() -> Array[Array]:
	var out: Array[Array] = []
	for id: String in TIME_ORDER:
		var spec: Dictionary = TIME_MODES[id]
		out.append([id, str(spec["label_tr"])])
	return out


func _ready() -> void:
	top_level = true
	_ensure_rain_node()
	if _last_state.is_empty():
		setup(0)


func setup(seed_val: int = 0) -> void:
	if seed_val == 0:
		_rng.randomize()
	else:
		_rng.seed = seed_val
	_elapsed_s = 0.0
	_wind_base_az_rad = _rng.randf_range(0.35, 1.15)
	_weather_preset = "auto"
	_weather_id = "sunny"
	_apply_concrete_instant("sunny")
	_next_shift_s = _rng.randf_range(AUTO_HOLD_MIN_S, AUTO_HOLD_MAX_S)
	_time_mode = "auto"
	_hour_24 = DEFAULT_START_HOUR
	_target_hour_24 = DEFAULT_START_HOUR
	_time_transitioning = false
	_lightning_flash = 0.0
	_lightning_age_s = 99.0
	_lightning_cooldown_s = _rng.randf_range(LIGHTNING_INTERVAL_MIN_S, LIGHTNING_INTERVAL_MAX_S)
	_ensure_rain_node()
	_update_rain_fx(Vector3.ZERO, _compute_wind_vec())
	_last_state = _build_state_dict()


func set_weather_preset(preset_id: String, instant: bool = false) -> void:
	var pid: String = preset_id if WEATHER_PRESETS.has(preset_id) else "auto"
	_weather_preset = pid
	if pid == "auto":
		_next_shift_s = _rng.randf_range(AUTO_HOLD_MIN_S, AUTO_HOLD_MAX_S)
		if instant and not CONCRETE_WEATHERS.has(_weather_id):
			_weather_id = "sunny"
			_apply_concrete_instant("sunny")
			weather_changed.emit(_weather_id, _get_weather_label(_weather_id))
		_last_state = _build_state_dict()
		return

	var changed: bool = (_weather_id != pid)
	_weather_id = pid
	if instant:
		_apply_concrete_instant(pid)
	else:
		_begin_transition(pid, MANUAL_TRANSITION_S)
	if pid == "storm":
		_lightning_cooldown_s = _rng.randf_range(LIGHTNING_INTERVAL_MIN_S * 0.5, LIGHTNING_INTERVAL_MAX_S * 0.75)
	if changed or instant:
		weather_changed.emit(_weather_id, _get_weather_label(_weather_id))
	_update_rain_fx(global_position if is_inside_tree() else Vector3.ZERO, _compute_wind_vec())
	_last_state = _build_state_dict()


func set_time_mode(mode_id: String, instant: bool = true) -> void:
	var mid: String = mode_id if TIME_MODES.has(mode_id) else "auto"
	_time_mode = mid
	if mid == "auto":
		_time_transitioning = false
		_target_hour_24 = _hour_24
	else:
		var target_h: float = float(TIME_MODES[mid]["hour"])
		_target_hour_24 = _wrap_hour(target_h)
		if instant:
			_hour_24 = _target_hour_24
			_time_transitioning = false
		else:
			_time_transitioning = true
	_last_state = _build_state_dict()


func set_time_hour(hour_24: float) -> void:
	_hour_24 = _wrap_hour(hour_24)
	_target_hour_24 = _hour_24
	_time_transitioning = false
	_last_state = _build_state_dict()


func trigger_lightning_now() -> void:
	_lightning_age_s = 0.0
	_lightning_flash = 1.0
	_lightning_cooldown_s = _rng.randf_range(LIGHTNING_INTERVAL_MIN_S, LIGHTNING_INTERVAL_MAX_S)
	lightning_struck.emit()
	_last_state = _build_state_dict()


func step(delta: float, focus_pos: Vector3) -> Dictionary:
	var dt: float = maxf(delta, 0.0)
	_elapsed_s += dt

	# 1) Auto weather schedule & smooth cross-fade
	if _trans_t < 1.0:
		_trans_t = minf(1.0, _trans_t + dt / maxf(_trans_dur, 0.01))
		var s: float = _smooth01(_trans_t)
		_wave_amp = lerpf(_from_wave_amp, _to_wave_amp, s)
		_wind_mps = lerpf(_from_wind_mps, _to_wind_mps, s)
		_fog_density = lerpf(_from_fog_density, _to_fog_density, s)
		_rain_01 = lerpf(_from_rain_01, _to_rain_01, s)
		_cloud_cover = lerpf(_from_cloud_cover, _to_cloud_cover, s)
	elif _weather_preset == "auto":
		_next_shift_s -= dt
		if _next_shift_s <= 0.0:
			var next_id: String = _pick_next_weather(_weather_id)
			_weather_id = next_id
			_begin_transition(next_id, AUTO_TRANSITION_S)
			_next_shift_s = _rng.randf_range(AUTO_HOLD_MIN_S, AUTO_HOLD_MAX_S)
			if next_id == "storm":
				_lightning_cooldown_s = _rng.randf_range(LIGHTNING_INTERVAL_MIN_S, LIGHTNING_INTERVAL_MAX_S)
			weather_changed.emit(_weather_id, _get_weather_label(_weather_id))

	# 2) Day/Night clock
	if _time_mode == "auto":
		_hour_24 = _wrap_hour(_hour_24 + AUTO_TIME_RATE_H_PER_S * dt)
	elif _time_transitioning:
		var diff: float = _shortest_hour_delta(_hour_24, _target_hour_24)
		var step_h: float = 2.6 * dt
		if absf(diff) <= step_h:
			_hour_24 = _target_hour_24
			_time_transitioning = false
		else:
			_hour_24 = _wrap_hour(_hour_24 + signf(diff) * step_h)

	# 3) Lightning decay & periodic storm strikes
	if _lightning_flash > 0.0 or _lightning_age_s < LIGHTNING_DECAY_S:
		_lightning_age_s += dt
		var u: float = clampf(1.0 - _lightning_age_s / LIGHTNING_DECAY_S, 0.0, 1.0)
		_lightning_flash = u * u
	else:
		_lightning_flash = 0.0

	if _weather_id == "storm" and _rain_01 > 0.55:
		_lightning_cooldown_s -= dt
		if _lightning_cooldown_s <= 0.0:
			trigger_lightning_now()

	# 4) Rain particles following focus position above surface
	var wind_vec: Vector3 = _compute_wind_vec()
	_update_rain_fx(focus_pos, wind_vec)

	_last_state = _build_state_dict(wind_vec)
	return _last_state


func get_state_dict() -> Dictionary:
	if _last_state.is_empty():
		_last_state = _build_state_dict()
	return _last_state.duplicate()


func get_state() -> Dictionary:
	return get_state_dict()


func _apply_concrete_instant(wid: String) -> void:
	var spec: Dictionary = WEATHER_PRESETS[wid]
	_wave_amp = float(spec["wave_amp"])
	_wind_mps = float(spec["wind_mps"])
	_fog_density = float(spec["fog_density"])
	_rain_01 = float(spec["rain"])
	_cloud_cover = float(spec["cloud"])
	_from_wave_amp = _wave_amp
	_from_wind_mps = _wind_mps
	_from_fog_density = _fog_density
	_from_rain_01 = _rain_01
	_from_cloud_cover = _cloud_cover
	_to_wave_amp = _wave_amp
	_to_wind_mps = _wind_mps
	_to_fog_density = _fog_density
	_to_rain_01 = _rain_01
	_to_cloud_cover = _cloud_cover
	_trans_t = 1.0


func _begin_transition(wid: String, duration_s: float) -> void:
	var spec: Dictionary = WEATHER_PRESETS[wid]
	_from_wave_amp = _wave_amp
	_from_wind_mps = _wind_mps
	_from_fog_density = _fog_density
	_from_rain_01 = _rain_01
	_from_cloud_cover = _cloud_cover
	_to_wave_amp = float(spec["wave_amp"])
	_to_wind_mps = float(spec["wind_mps"])
	_to_fog_density = float(spec["fog_density"])
	_to_rain_01 = float(spec["rain"])
	_to_cloud_cover = float(spec["cloud"])
	_trans_dur = maxf(duration_s, 0.01)
	_trans_t = 0.0


func _pick_next_weather(current_id: String) -> String:
	var total_w: float = 0.0
	for wid: String in CONCRETE_WEATHERS:
		if wid == current_id:
			continue
		total_w += float(WEATHER_WEIGHTS.get(wid, 1.0))
	var r: float = _rng.randf_range(0.0, maxf(total_w, 0.001))
	var accum: float = 0.0
	for wid: String in CONCRETE_WEATHERS:
		if wid == current_id:
			continue
		accum += float(WEATHER_WEIGHTS.get(wid, 1.0))
		if r <= accum:
			return wid
	return "cloudy" if current_id != "cloudy" else "sunny"


func _get_weather_label(wid: String) -> String:
	if WEATHER_PRESETS.has(wid):
		return str(WEATHER_PRESETS[wid]["label_tr"])
	return "Güneşli (Sakin)"


func _compute_wind_vec() -> Vector3:
	var az: float = _wind_base_az_rad + sin(_elapsed_s * 0.0085) * 0.30
	return Vector3(cos(az), 0.0, sin(az)) * _wind_mps


func _build_state_dict(wind_vec_override: Vector3 = Vector3.INF) -> Dictionary:
	var wind_vec: Vector3 = _compute_wind_vec() if wind_vec_override == Vector3.INF else wind_vec_override

	# Solar geometry: sunrise ~6.6 h, noon peak ~12.6 h (+62°), sunset ~18.6 h, nadir ~0.6 h (-62°).
	var angle_rad: float = ((_hour_24 - 6.6) / 24.0) * TAU
	var sun_elev_deg: float = sin(angle_rad) * 62.0
	var sun_az_deg: float = fposmod(90.0 + (_hour_24 - 6.6) * 15.0, 360.0)

	var night_factor: float = 1.0 - _smoothstep(-10.0, 8.0, sun_elev_deg)
	var dusk_band: float = 1.0 - clampf(absf(sun_elev_deg - 2.5) / 14.0, 0.0, 1.0)
	var dusk_factor: float = _smooth01(dusk_band)
	var fog_factor: float = clampf((_fog_density - FOG_MIN_DENSITY) / (FOG_MAX_DENSITY - FOG_MIN_DENSITY), 0.0, 1.0)

	# Directional vector pointing TOWARD sun by day/dusk, smoothly handed off to moon during deep night.
	var sun_vec: Vector3 = _dir_from_elev_az(sun_elev_deg, sun_az_deg)
	var moon_elev_deg: float = clampf(-sun_elev_deg * 0.62 + 12.0, 22.0, 56.0)
	var moon_az_deg: float = fposmod(sun_az_deg + 165.0, 360.0)
	var moon_vec: Vector3 = _dir_from_elev_az(moon_elev_deg, moon_az_deg)
	var light_dir: Vector3 = moon_vec if sun_elev_deg < -5.0 else sun_vec

	# Base astronomical palette (day clear -> golden dusk/dawn -> moonlit night).
	var day_zenith := Color(0.14, 0.42, 0.78)
	var day_horizon := Color(0.58, 0.77, 0.92)
	var day_nadir := Color(0.015, 0.06, 0.14)
	var day_sun_glow := Color(1.0, 0.96, 0.86)
	var day_sun_col := Color(1.0, 0.96, 0.88)
	var day_amb_col := Color(0.36, 0.56, 0.74)

	var dusk_zenith := Color(0.16, 0.24, 0.48)
	var dusk_horizon := Color(0.96, 0.52, 0.28)
	var dusk_nadir := Color(0.03, 0.04, 0.09)
	var dusk_sun_glow := Color(1.0, 0.58, 0.28)
	var dusk_sun_col := Color(1.0, 0.64, 0.36)
	var dusk_amb_col := Color(0.48, 0.36, 0.38)

	var night_zenith := Color(0.012, 0.025, 0.065)
	var night_horizon := Color(0.032, 0.058, 0.115)
	var night_nadir := Color(0.004, 0.008, 0.020)
	var night_moon_glow := Color(0.62, 0.74, 0.96)
	var night_moon_col := Color(0.58, 0.70, 0.92)
	var night_amb_col := Color(0.08, 0.13, 0.24)

	var sky_zenith: Color = day_zenith.lerp(dusk_zenith, dusk_factor).lerp(night_zenith, night_factor)
	var sky_horizon: Color = day_horizon.lerp(dusk_horizon, dusk_factor).lerp(night_horizon, night_factor)
	var sky_nadir: Color = day_nadir.lerp(dusk_nadir, dusk_factor).lerp(night_nadir, night_factor)
	var sun_glow: Color = day_sun_glow.lerp(dusk_sun_glow, dusk_factor).lerp(night_moon_glow, night_factor)
	var sun_col: Color = day_sun_col.lerp(dusk_sun_col, dusk_factor).lerp(night_moon_col, night_factor)
	var amb_col: Color = day_amb_col.lerp(dusk_amb_col, dusk_factor).lerp(night_amb_col, night_factor)

	var sun_energy: float = lerpf(lerpf(1.48, 1.15, dusk_factor), 0.28, night_factor)
	var amb_energy: float = lerpf(lerpf(0.42, 0.42, dusk_factor), 0.24, night_factor)
	var exposure: float = lerpf(lerpf(0.88, 0.94, dusk_factor), 1.08, night_factor)

	# Overcast / storm darkening & cool maritime desaturation.
	var overcast_t: float = clampf((_cloud_cover - 0.25) / 0.75, 0.0, 1.0)
	var ov_day_z := Color(0.24, 0.30, 0.36)
	var ov_day_h := Color(0.42, 0.48, 0.54)
	var ov_night_z := Color(0.015, 0.020, 0.032)
	var ov_night_h := Color(0.032, 0.042, 0.058)
	var storm_t: float = clampf(_rain_01, 0.0, 1.0)
	var ov_z: Color = ov_day_z.lerp(ov_night_z, night_factor).lerp(Color(0.06, 0.08, 0.11), storm_t * 0.55)
	var ov_h: Color = ov_day_h.lerp(ov_night_h, night_factor).lerp(Color(0.11, 0.14, 0.18), storm_t * 0.55)

	sky_zenith = sky_zenith.lerp(ov_z, overcast_t * 0.72)
	sky_horizon = sky_horizon.lerp(ov_h, overcast_t * 0.68)
	sky_nadir = sky_nadir.lerp(ov_z * 0.25, overcast_t * 0.5)
	amb_col = amb_col.lerp(ov_h, overcast_t * 0.45)

	sun_energy *= (1.0 - overcast_t * 0.58 - storm_t * 0.22)
	amb_energy *= (1.0 - overcast_t * 0.22 - storm_t * 0.18)

	# Sea-mist fog blend keeps ocean horizon seamlessly merged into sky dome.
	var mist_day := Color(0.62, 0.69, 0.73)
	var mist_dusk := Color(0.68, 0.50, 0.42)
	var mist_night := Color(0.05, 0.075, 0.115)
	var mist_col: Color = mist_day.lerp(mist_dusk, dusk_factor * 0.75).lerp(mist_night, night_factor)
	sky_horizon = sky_horizon.lerp(mist_col, fog_factor * 0.85)
	sky_zenith = sky_zenith.lerp(mist_col * 0.88, fog_factor * 0.62)
	amb_col = amb_col.lerp(mist_col, fog_factor * 0.40)

	# Dramatic lightning illumination pulse during storms.
	if _lightning_flash > 0.001:
		var bolt_col := Color(0.76, 0.87, 1.0)
		var f: float = _lightning_flash
		sky_zenith = sky_zenith.lerp(bolt_col * 0.72, f * 0.48)
		sky_horizon = sky_horizon.lerp(bolt_col * 0.90, f * 0.62)
		sun_glow = sun_glow.lerp(bolt_col, f * 0.75)
		sun_col = sun_col.lerp(bolt_col, f * 0.75)
		sun_energy += f * 2.6
		amb_energy += f * 0.95
		exposure += f * 0.14

	var wind_dir_deg: float = fposmod(rad_to_deg(atan2(wind_vec.x, -wind_vec.z)), 360.0) if wind_vec.length_squared() > 1e-6 else fposmod(rad_to_deg(_wind_base_az_rad), 360.0)

	return {
		"weather_preset": _weather_preset,
		"weather_id": _weather_id,
		"weather_label_tr": _get_weather_label(_weather_id),
		"time_mode": _time_mode,
		"time_label_tr": str(TIME_MODES[_time_mode]["label_tr"]),
		"hour_24": _hour_24,
		"night_factor": night_factor,
		"dusk_factor": dusk_factor,
		"fog_factor": fog_factor,
		"wave_amp": _wave_amp,
		"wind_vec": wind_vec,
		"wind_mps": _wind_mps,
		"wind_dir_deg": wind_dir_deg,
		"cloud_cover": _cloud_cover,
		"fog_density": _fog_density,
		"rain_01": _rain_01,
		"lightning_flash": _lightning_flash,
		"sun_elevation_deg": sun_elev_deg,
		"sun_azimuth_deg": sun_az_deg,
		"sun_dir": light_dir,
		"sky_zenith": sky_zenith,
		"sky_horizon": sky_horizon,
		"sky_nadir": sky_nadir,
		"sun_glow_color": sun_glow,
		"sun_energy": maxf(sun_energy, 0.08),
		"sun_color": sun_col,
		"ambient_color": amb_col,
		"ambient_energy": maxf(amb_energy, 0.12),
		"next_shift_s": maxf(_next_shift_s, 0.0),
		"exposure": exposure,
	}


func _ensure_rain_node() -> void:
	if _rain_ready:
		return
	_rain_ready = true

	var streak_tex := GradientTexture2D.new()
	streak_tex.width = 4
	streak_tex.height = 32
	streak_tex.fill = GradientTexture2D.FILL_LINEAR
	streak_tex.fill_from = Vector2(0.5, 0.0)
	streak_tex.fill_to = Vector2(0.5, 1.0)
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.25, 0.65, 1.0])
	grad.colors = PackedColorArray([
		Color(0.86, 0.93, 1.0, 0.0),
		Color(0.90, 0.96, 1.0, 0.72),
		Color(0.86, 0.94, 1.0, 0.42),
		Color(0.82, 0.90, 1.0, 0.0),
	])
	streak_tex.gradient = grad

	_rain_draw_mat = StandardMaterial3D.new()
	_rain_draw_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_rain_draw_mat.albedo_texture = streak_tex
	_rain_draw_mat.albedo_color = Color(0.84, 0.91, 0.98, 0.34)
	_rain_draw_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_rain_draw_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_rain_draw_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_rain_draw_mat.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED

	var streak_mesh: ArrayMesh = _build_crossed_rain_streak_mesh(0.018, 0.72)
	streak_mesh.surface_set_material(0, _rain_draw_mat)

	_rain_process_mat = ParticleProcessMaterial.new()
	_rain_process_mat.particle_flag_align_y = true
	_rain_process_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_rain_process_mat.emission_box_extents = Vector3(26.0, 5.0, 26.0)
	_rain_process_mat.direction = Vector3(0.0, -1.0, 0.0)
	_rain_process_mat.spread = 3.5
	_rain_process_mat.initial_velocity_min = 21.0
	_rain_process_mat.initial_velocity_max = 27.0
	_rain_process_mat.gravity = Vector3(0.0, -9.8, 0.0)
	_rain_process_mat.scale_min = 0.80
	_rain_process_mat.scale_max = 1.25

	_rain_particles = GPUParticles3D.new()
	_rain_particles.name = "AtmosphericRainFX"
	_rain_particles.amount = 900
	_rain_particles.amount_ratio = 0.0
	_rain_particles.lifetime = 1.15
	_rain_particles.preprocess = 0.0
	_rain_particles.local_coords = false
	_rain_particles.emitting = false
	_rain_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain_particles.visibility_aabb = AABB(Vector3(-36.0, -28.0, -36.0), Vector3(72.0, 38.0, 72.0))
	_rain_particles.process_material = _rain_process_mat
	_rain_particles.draw_pass_1 = streak_mesh
	add_child(_rain_particles)


func _build_crossed_rain_streak_mesh(width: float, height: float) -> ArrayMesh:
	var hw: float = width * 0.5
	var hh: float = height * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Quad A (XY plane)
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(-hw, hh, 0.0))
	st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(Vector3(hw, hh, 0.0))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(hw, -hh, 0.0))
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(-hw, hh, 0.0))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(hw, -hh, 0.0))
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(Vector3(-hw, -hh, 0.0))

	# Quad B (ZY plane, 90° orthogonal so streak stays crisp from every azimuth)
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(0.0, hh, -hw))
	st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(Vector3(0.0, hh, hw))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(0.0, -hh, hw))
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(Vector3(0.0, hh, -hw))
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(Vector3(0.0, -hh, hw))
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(Vector3(0.0, -hh, -hw))

	return st.commit()


func _update_rain_fx(focus_pos: Vector3, wind_vec: Vector3) -> void:
	if _rain_particles == null:
		return
	var above_surface: bool = focus_pos.y > -0.6
	var active: bool = (_rain_01 > 0.02) and above_surface
	if is_inside_tree():
		_rain_particles.global_position = focus_pos + Vector3(0.0, 15.0, 0.0) - wind_vec * 0.35
	else:
		_rain_particles.position = focus_pos + Vector3(0.0, 15.0, 0.0) - wind_vec * 0.35

	var slant_dir: Vector3 = Vector3(wind_vec.x * 0.42, -23.0, wind_vec.z * 0.42)
	var fall_speed: float = clampf(slant_dir.length(), 20.0, 31.0)
	_rain_process_mat.direction = slant_dir.normalized()
	_rain_process_mat.initial_velocity_min = fall_speed * 0.88
	_rain_process_mat.initial_velocity_max = fall_speed * 1.12
	_rain_process_mat.gravity = Vector3(wind_vec.x * 0.65, -9.8, wind_vec.z * 0.65)

	_rain_particles.amount_ratio = clampf(_rain_01, 0.0, 1.0)
	_rain_particles.emitting = active
	_rain_particles.visible = above_surface and _rain_01 > 0.01

	var base_alpha: float = lerpf(0.16, 0.44, _rain_01)
	var night_dim: float = 1.0 - _smoothstep(-10.0, 8.0, sin(((_hour_24 - 6.6) / 24.0) * TAU) * 62.0)
	var col: Color = Color(0.84, 0.91, 0.98, base_alpha).lerp(Color(0.50, 0.60, 0.76, base_alpha * 0.82), night_dim * 0.55)
	if _lightning_flash > 0.01:
		col = col.lerp(Color(0.92, 0.96, 1.0, minf(base_alpha + 0.25, 0.78)), _lightning_flash * 0.8)
	_rain_draw_mat.albedo_color = col


static func _dir_from_elev_az(elev_deg: float, az_deg: float) -> Vector3:
	var el: float = deg_to_rad(elev_deg)
	var az: float = deg_to_rad(az_deg)
	var ce: float = cos(el)
	return Vector3(ce * sin(az), sin(el), -ce * cos(az)).normalized()


static func _wrap_hour(h: float) -> float:
	var w: float = fmod(h, 24.0)
	if w < 0.0:
		w += 24.0
	return w


static func _shortest_hour_delta(from_h: float, to_h: float) -> float:
	var d: float = fmod(to_h - from_h + 36.0, 24.0) - 12.0
	return d


static func _smooth01(x: float) -> float:
	var t: float = clampf(x, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _smoothstep(edge0: float, edge1: float, x: float) -> float:
	return _smooth01((x - edge0) / maxf(edge1 - edge0, 0.0001))
