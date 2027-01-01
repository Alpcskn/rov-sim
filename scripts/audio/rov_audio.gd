extends Node

## Multi-layer zero-asset procedural subsea audio synthesizer using AudioStreamGenerator:
##   - Deep abyssal hydrophone ambient pressure rumble
##   - RPM-reactive brushless thruster harmonic whine & prop-wash cavitation
##   - Hydrothermal vent boiling rumble when near deep canyon chimneys
##   - Deep hydrostatic hull creak pulses (> 45% enclosure crush depth)
##   - Metallic collision thud impact synthesis
##   - Blackbox proximity-accelerated acoustic pinger (1320 Hz) & tactile UI chirps

const SAMPLE_RATE: float = 22050.0

var muted: bool = false
var thruster_load: float = 0.0
var depth_m: float = 2.0
var crush_depth_m: float = 100.0
var pinger_distance_m: float = 50.0
var vent_proximity: float = 0.0 # 0..1
var blade_imbalance: float = 0.0 # 0..1 (vibrating buzz when a thruster blade is damaged!)
var brush_active: bool = false
var _loops_silenced: bool = false

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _phase_hum: float = 0.0
var _phase_hum2: float = 0.0
var _phase_ping: float = 0.0
var _phase_chirp: float = 0.0
var _phase_thud: float = 0.0
var _phase_creak: float = 0.0
var _brown_lp: float = 0.0
var _ping_timer: float = 0.0
var _ping_env: float = 0.0
var _chirp_freq: float = 880.0
var _chirp_env: float = 0.0
var _chirp_decay: float = 6.0
var _thud_env: float = 0.0
var _creak_timer: float = 0.0
var _creak_env: float = 0.0
var _arc_env: float = 0.0
var _phase_arc: float = 0.0
var _implosion_env: float = 0.0
var _phase_imp: float = 0.0
var _phase_brush: float = 0.0


func _ready() -> void:
	add_to_group("rov_audio")
	_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = SAMPLE_RATE
	gen.buffer_length = 0.12
	_player.stream = gen
	_player.volume_db = -8.0
	add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback


func _exit_tree() -> void:
	_playback = null
	if _player != null and is_instance_valid(_player):
		_player.stop()
		_player.stream = null


func toggle_mute() -> bool:
	muted = not muted
	if _player != null:
		_player.stream_paused = muted
	return muted


func silence_underwater_loops() -> void:
	thruster_load = 0.0
	depth_m = 0.0
	pinger_distance_m = 999.0
	vent_proximity = 0.0
	blade_imbalance = 0.0
	brush_active = false
	_ping_timer = 0.0
	_ping_env = 0.0
	_creak_timer = 0.0
	_creak_env = 0.0
	_thud_env = 0.0
	_arc_env = 0.0
	_implosion_env = 0.0
	_brown_lp = 0.0
	_phase_hum = 0.0
	_phase_hum2 = 0.0
	_phase_brush = 0.0
	_loops_silenced = true
	if _player != null and is_instance_valid(_player):
		_player.stop()
	_playback = null


func set_telemetry_state(p_load: float, p_depth_m: float, p_pinger_dist: float, p_vent_prox: float = 0.0, p_imbalance: float = 0.0, p_crush_depth_m: float = -1.0) -> void:
	thruster_load = clampf(p_load, 0.0, 1.0)
	depth_m = maxf(0.0, p_depth_m)
	pinger_distance_m = maxf(0.5, p_pinger_dist)
	vent_proximity = clampf(p_vent_prox, 0.0, 1.0)
	blade_imbalance = clampf(p_imbalance, 0.0, 1.0)
	if p_crush_depth_m > 1.0:
		crush_depth_m = p_crush_depth_m
	if thruster_load > 0.001 or depth_m > 0.05 or vent_proximity > 0.001 or pinger_distance_m < 50.0 or blade_imbalance > 0.001:
		_loops_silenced = false


func get_creak_threshold_m() -> float:
	var eff_crush: float = crush_depth_m if crush_depth_m > 1.0 else 100.0
	return eff_crush * 0.45


func play_shutter() -> void:
	if muted:
		return
	_chirp_freq = 1650.0
	_chirp_env = 0.34
	_chirp_decay = 24.0
	_thud_env = maxf(_thud_env, 0.16)


func play_repair_complete() -> void:
	if muted:
		return
	_chirp_freq = 1280.0
	_chirp_env = 0.36
	_chirp_decay = 3.2


func play_chirp(freq_hz: float = 880.0, duration_sec: float = 0.14) -> void:
	if muted:
		return
	_chirp_freq = clampf(freq_hz, 220.0, 2600.0)
	_chirp_env = 0.30
	_chirp_decay = 1.0 / maxf(0.04, duration_sec)


func play_impact(dv_mps: float = 2.0) -> void:
	if muted:
		return
	_thud_env = clampf(dv_mps * 0.22, 0.18, 0.58)
	_phase_thud = 0.0


func play_electric_arc() -> void:
	if muted:
		return
	_arc_env = 0.48
	_phase_arc = 0.0


func play_pressure_creak() -> void:
	if muted:
		return
	_creak_env = maxf(_creak_env, 0.26)


func play_implosion() -> void:
	if muted:
		return
	_implosion_env = 0.72
	_thud_env = maxf(_thud_env, 0.65)
	_phase_imp = 0.0


func set_brush_active(active: bool) -> void:
	brush_active = active
	if active:
		_loops_silenced = false


func _process(delta: float) -> void:
	if muted or _player == null or not is_instance_valid(_player):
		return
	if _loops_silenced and _chirp_env <= 0.001 and _thud_env <= 0.002 and _arc_env <= 0.001 and _implosion_env <= 0.001:
		return
	if not _player.playing:
		_player.play()
		_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback
	if _playback == null:
		return

	# Blackbox acoustic beacon
	if not _loops_silenced and pinger_distance_m < 34.0:
		var interval: float = lerpf(0.28, 2.2, clampf(pinger_distance_m / 34.0, 0.0, 1.0))
		_ping_timer += delta
		if _ping_timer >= interval:
			_ping_timer = 0.0
			_ping_env = lerpf(0.22, 0.04, clampf(pinger_distance_m / 34.0, 0.0, 1.0))
	else:
		_ping_timer = 0.0

	# Deep hydrostatic hull creak (proportional: > 45% enclosure crush depth)
	var creak_thresh: float = get_creak_threshold_m()
	if not _loops_silenced and depth_m > creak_thresh:
		_creak_timer += delta
		var eff_crush: float = crush_depth_m if crush_depth_m > 1.0 else 100.0
		var creak_int: float = lerpf(5.5, 1.8, clampf((depth_m - creak_thresh) / maxf(10.0, eff_crush * 0.45), 0.0, 1.0))
		if _creak_timer >= creak_int:
			_creak_timer = 0.0
			_creak_env = 0.14
	else:
		_creak_timer = 0.0

	var frames: int = mini(_playback.get_frames_available(), 1024)
	if frames <= 0:
		return

	var inv_sr: float = 1.0 / SAMPLE_RATE
	var loop_mul: float = 0.0 if _loops_silenced else 1.0
	var hum_freq: float = 92.0 + thruster_load * 215.0
	var hum_gain: float = (0.012 + thruster_load * 0.14) * loop_mul
	var cav_gain: float = thruster_load * thruster_load * 0.085 * loop_mul
	var amb_gain: float = (0.055 + clampf(depth_m / 35.0, 0.0, 1.0) * 0.032) * loop_mul
	var vent_gain: float = vent_proximity * 0.14 * loop_mul

	for _i in range(frames):
		var noise: float = randf_range(-1.0, 1.0)
		_brown_lp = _brown_lp * 0.985 + noise * 0.015

		_phase_hum = fmod(_phase_hum + hum_freq * inv_sr, 1.0)
		_phase_hum2 = fmod(_phase_hum2 + (hum_freq * 2.02) * inv_sr, 1.0)
		var hum: float = (sin(_phase_hum * TAU) * 0.72 + sin(_phase_hum2 * TAU) * 0.28) * hum_gain
		if blade_imbalance > 0.05:
			hum += sin(_phase_hum * TAU * 0.35) * sin(_phase_hum2 * TAU * 2.4) * (blade_imbalance * thruster_load * 0.14)
		var cav: float = (_brown_lp * 2.2 + noise * 0.35) * cav_gain
		var amb: float = _brown_lp * 4.5 * amb_gain
		var vent: float = (_brown_lp * 3.8 + noise * 0.25) * vent_gain

		var ping: float = 0.0
		if _ping_env > 0.001:
			_phase_ping = fmod(_phase_ping + 1320.0 * inv_sr, 1.0)
			ping = sin(_phase_ping * TAU) * _ping_env
			_ping_env = maxf(0.0, _ping_env - 6.5 * inv_sr)

		var chirp: float = 0.0
		if _chirp_env > 0.001:
			_phase_chirp = fmod(_phase_chirp + _chirp_freq * inv_sr, 1.0)
			chirp = sin(_phase_chirp * TAU) * _chirp_env
			_chirp_env = maxf(0.0, _chirp_env - _chirp_decay * inv_sr)

		var thud: float = 0.0
		if _thud_env > 0.002:
			_phase_thud = fmod(_phase_thud + (68.0 + _thud_env * 80.0) * inv_sr, 1.0)
			thud = (sin(_phase_thud * TAU) * 0.75 + _brown_lp * 1.6) * _thud_env
			_thud_env = maxf(0.0, _thud_env - 3.6 * inv_sr)

		var creak: float = 0.0
		if _creak_env > 0.001:
			_phase_creak = fmod(_phase_creak + (185.0 + sin(_phase_hum * TAU) * 28.0) * inv_sr, 1.0)
			creak = sin(_phase_creak * TAU) * _creak_env
			_creak_env = maxf(0.0, _creak_env - 0.55 * inv_sr)

		var arc: float = 0.0
		if _arc_env > 0.001:
			_phase_arc = fmod(_phase_arc + (920.0 + noise * 480.0) * inv_sr, 1.0)
			arc = (signf(sin(_phase_arc * TAU)) * 0.45 + noise * 0.55) * _arc_env
			_arc_env = maxf(0.0, _arc_env - 2.4 * inv_sr)

		var imp: float = 0.0
		if _implosion_env > 0.001:
			_phase_imp = fmod(_phase_imp + (44.0 + _implosion_env * 65.0) * inv_sr, 1.0)
			imp = (sin(_phase_imp * TAU) * 0.65 + noise * 0.45) * _implosion_env
			_implosion_env = maxf(0.0, _implosion_env - 0.85 * inv_sr)

		var brush: float = 0.0
		if brush_active:
			_phase_brush = fmod(_phase_brush + 310.0 * inv_sr, 1.0)
			brush = (sin(_phase_brush * TAU) * 0.25 + (_brown_lp * 1.6 + noise * 0.35)) * 0.12

		var sample: float = clampf(amb + hum + cav + vent + ping + chirp + thud + creak + arc + imp + brush, -0.82, 0.82)
		_playback.push_frame(Vector2(sample, sample))
