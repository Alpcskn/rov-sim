class_name USVAudio
extends Node

## Zero-asset procedural surface vessel audio synthesizer using AudioStreamGenerator.
## Matches ROVAudio architecture and operates cleanly under --audio-driver Dummy:
##   - Dual-propeller marine brushless hum (Kemi Utras / Kemi Carrier / BlueBoat)
##   - High-pitched pressurized waterjet impeller whine + jet spray + cavitation crackle (Kemi Jet)
##   - Wave hull slap / bow slamming splash burst
##   - Bow wake rush & wind wash proportional to surface speed
##   - Motorized stern ROV winch tone during deploy / recovery
##   - Procedural maritime weather ambience: howling bandpass wind, pattering storm rain,
##     delayed rolling thunder rumble, hollow buoy knock + splash, and distant harbor buoy bell.

const SAMPLE_RATE: float = 22050.0

var muted: bool = false
var _active: bool = false
var _throttle_load: float = 0.0
var _is_jet: bool = false
var _speed_mps: float = 0.0
var _winch_active: bool = false

var _wind_mps: float = 0.0
var _rain_01: float = 0.0
var _near_harbor_01: float = 0.0
var _cavitation: float = 0.0

var _thunder_pending: bool = false
var _thunder_delay: float = 0.0
var _thunder_intensity: float = 1.0
var _thunder_env: float = 0.0

var _buoy_splash_env: float = 0.0
var _buoy_knock_env: float = 0.0
var _harbor_bell_timer: float = 8.0
var _harbor_bell_env: float = 0.0

var _player: AudioStreamPlayer = null
var _playback: AudioStreamGeneratorPlayback = null

var _phase_motor: float = 0.0
var _phase_motor2: float = 0.0
var _phase_winch: float = 0.0
var _phase_slap: float = 0.0
var _phase_thunder: float = 0.0
var _phase_thunder_lfo: float = 0.0
var _phase_buoy: float = 0.0
var _phase_bell1: float = 0.0
var _phase_bell2: float = 0.0
var _phase_bell3: float = 0.0
var _wind_lfo_phase: float = 0.0

var _slap_env: float = 0.0
var _lp_noise: float = 0.0
var _lp_wind_lo: float = 0.0
var _lp_wind_hi: float = 0.0
var _lp_rain: float = 0.0
var _lp_thunder: float = 0.0
var _rain_drop_env: float = 0.0


func _ready() -> void:
	add_to_group("usv_audio")
	_harbor_bell_timer = randf_range(7.0, 11.0)
	_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = SAMPLE_RATE
	gen.buffer_length = 0.12
	_player.stream = gen
	_player.volume_db = -10.0
	add_child(_player)


func _exit_tree() -> void:
	_playback = null
	if _player != null and is_instance_valid(_player):
		_player.stop()
		_player.stream = null


func set_muted(m: bool) -> void:
	muted = m
	if _player != null and is_instance_valid(_player):
		_player.stream_paused = muted


func silence() -> void:
	_active = false
	_throttle_load = 0.0
	_speed_mps = 0.0
	_winch_active = false
	_slap_env = 0.0
	_cavitation = 0.0
	_thunder_pending = false
	_thunder_delay = 0.0
	_thunder_env = 0.0
	_buoy_splash_env = 0.0
	_buoy_knock_env = 0.0
	_harbor_bell_env = 0.0
	if _player != null and is_instance_valid(_player):
		_player.stop()
	_playback = null


func set_state(
	throttle_load: float,
	is_jet: bool,
	speed_mps: float,
	slam: float,
	winch_active: bool,
	active_flag: bool
) -> void:
	_throttle_load = clampf(throttle_load, 0.0, 1.0)
	_is_jet = is_jet
	_speed_mps = maxf(0.0, speed_mps)
	_winch_active = winch_active
	_active = active_flag
	if slam > 0.08:
		_slap_env = maxf(_slap_env, clampf(slam * 0.45, 0.12, 0.48))
		_phase_slap = 0.0
	if not _active:
		if _player != null and is_instance_valid(_player) and _player.playing:
			_player.stop()
		_playback = null


func set_weather_ambience(wind_mps: float, rain_01: float, near_harbor_01: float) -> void:
	_wind_mps = clampf(wind_mps, 0.0, 40.0)
	_rain_01 = clampf(rain_01, 0.0, 1.0)
	_near_harbor_01 = clampf(near_harbor_01, 0.0, 1.0)


func trigger_thunder(delay_s: float = 1.4, intensity: float = 1.0) -> void:
	_thunder_pending = true
	_thunder_delay = maxf(0.0, delay_s)
	_thunder_intensity = clampf(intensity, 0.1, 1.5)


func trigger_buoy_splash(intensity: float = 0.85) -> void:
	var inten: float = clampf(intensity, 0.1, 1.0)
	_buoy_splash_env = maxf(_buoy_splash_env, inten)
	_buoy_knock_env = maxf(_buoy_knock_env, inten)
	_phase_buoy = 0.0


func set_cavitation(cav_01: float) -> void:
	_cavitation = clampf(cav_01, 0.0, 1.0)


func get_audio_debug_state() -> Dictionary:
	return {
		"wind_mps": _wind_mps,
		"rain_01": _rain_01,
		"near_harbor_01": _near_harbor_01,
		"thunder_pending": _thunder_pending,
		"thunder_delay_s": _thunder_delay,
		"thunder_env": _thunder_env,
		"buoy_splash_env": _buoy_splash_env,
		"cavitation": _cavitation,
		"active": _active,
		"muted": muted,
	}


func _decay_envelopes_fallback(delta: float) -> void:
	var dt: float = maxf(0.0, delta)
	if _slap_env > 0.0:
		_slap_env = maxf(0.0, _slap_env - 5.2 * dt)
	if _thunder_env > 0.0:
		_thunder_env *= exp(-dt / 1.15)
		if _thunder_env < 0.003:
			_thunder_env = 0.0
	if _buoy_splash_env > 0.0:
		_buoy_splash_env = maxf(0.0, _buoy_splash_env - 2.3 * dt)
	if _buoy_knock_env > 0.0:
		_buoy_knock_env = maxf(0.0, _buoy_knock_env - 8.5 * dt)
	if _harbor_bell_env > 0.0:
		_harbor_bell_env *= exp(-dt / 0.85)
		if _harbor_bell_env < 0.002:
			_harbor_bell_env = 0.0


func _process(delta: float) -> void:
	# Always tick scheduled thunder delay & distant harbor bell timer (safe under --audio-driver Dummy)
	if _thunder_pending:
		_thunder_delay -= maxf(0.0, delta)
		if _thunder_delay <= 0.0:
			_thunder_pending = false
			_thunder_delay = 0.0
			_thunder_env = maxf(_thunder_env, clampf(_thunder_intensity * 0.68, 0.16, 0.90))
			_phase_thunder = 0.0
			_phase_thunder_lfo = 0.0

	if _near_harbor_01 > 0.2:
		_harbor_bell_timer -= maxf(0.0, delta)
		if _harbor_bell_timer <= 0.0:
			_harbor_bell_timer = randf_range(7.0, 11.0)
			_harbor_bell_env = clampf(0.28 + _near_harbor_01 * 0.55, 0.20, 0.85)
			_phase_bell1 = 0.0
			_phase_bell2 = 0.0
			_phase_bell3 = 0.0
	else:
		_harbor_bell_timer = minf(_harbor_bell_timer, 7.5)

	if muted or not _active or _player == null or not is_instance_valid(_player):
		_decay_envelopes_fallback(delta)
		return
	if not _player.playing:
		_player.play()
		_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback
	if _playback == null:
		_decay_envelopes_fallback(delta)
		return

	var frames: int = mini(_playback.get_frames_available(), 1024)
	if frames <= 0:
		_decay_envelopes_fallback(delta)
		return

	var inv_sr: float = 1.0 / SAMPLE_RATE
	var base_freq: float = (260.0 + _throttle_load * 700.0) if _is_jet else (76.0 + _throttle_load * 145.0)
	var harm_mul: float = 1.98 if _is_jet else 2.04
	var motor_gain: float = (0.015 + _throttle_load * (0.14 if _is_jet else 0.12))
	var spray_gain: float = clampf(_speed_mps / 7.5, 0.0, 1.0) * 0.11 + (_throttle_load * 0.08 if _is_jet else _throttle_load * 0.03)
	var wind_fac: float = clampf((_wind_mps - 1.8) / 14.5, 0.0, 1.0)
	var wind_gain: float = wind_fac * 0.135
	var rain_gain: float = _rain_01 * 0.095
	var cav_gain: float = _cavitation * 0.125
	var bell_gain: float = _near_harbor_01 * 0.055
	var thunder_decay_per_sample: float = exp(-inv_sr / 1.15)
	var bell_decay_per_sample: float = exp(-inv_sr / 0.85)

	for _i in range(frames):
		var white: float = randf_range(-1.0, 1.0)
		_lp_noise = _lp_noise * 0.94 + white * 0.06

		# 1) Motor / Waterjet impeller
		_phase_motor = fmod(_phase_motor + base_freq * inv_sr, 1.0)
		_phase_motor2 = fmod(_phase_motor2 + (base_freq * harm_mul) * inv_sr, 1.0)
		var motor_s: float = (sin(_phase_motor * TAU) * 0.68 + sin(_phase_motor2 * TAU) * 0.32) * motor_gain

		# 2) Wake wash & spray
		var wash_s: float = (_lp_noise * 1.9 + white * 0.25) * spray_gain

		# 3) Pressurized waterjet cavitation hiss & micro-bubble crackle
		var cav_s: float = 0.0
		if cav_gain > 0.002:
			var hp_cav: float = white - _lp_noise
			var crackle: float = (white * white * white) * 2.2 if absf(white) > 0.72 else 0.0
			cav_s = (hp_cav * 0.72 + crackle * 0.55) * cav_gain

		# 4) Wave hull slap / bow slam
		var slap_s: float = 0.0
		if _slap_env > 0.002:
			_phase_slap = fmod(_phase_slap + (95.0 + _slap_env * 90.0) * inv_sr, 1.0)
			slap_s = (sin(_phase_slap * TAU) * 0.55 + (_lp_noise * 1.4 + white * 0.45)) * _slap_env
			_slap_env = maxf(0.0, _slap_env - 5.2 * inv_sr)

		# 5) Stern motorized winch tone
		var winch_s: float = 0.0
		if _winch_active:
			_phase_winch = fmod(_phase_winch + 340.0 * inv_sr, 1.0)
			winch_s = (sin(_phase_winch * TAU) * 0.60 + sin(_phase_winch * TAU * 2.0) * 0.40) * 0.085

		# 6) Howling wind bandpass noise (two-cutoff difference filter + slow gust LFO)
		var wind_s: float = 0.0
		if wind_gain > 0.001:
			_wind_lfo_phase = fmod(_wind_lfo_phase + (0.22 + wind_fac * 0.35) * inv_sr, 1.0)
			var gust_mod: float = 0.75 + 0.25 * sin(_wind_lfo_phase * TAU)
			var a_hi: float = clampf(0.065 + wind_fac * 0.085, 0.05, 0.20)
			var a_lo: float = a_hi * 0.28
			_lp_wind_hi += (white - _lp_wind_hi) * a_hi
			_lp_wind_lo += (white - _lp_wind_lo) * a_lo
			wind_s = (_lp_wind_hi - _lp_wind_lo) * 2.4 * wind_gain * gust_mod

		# 7) Storm rain high-freq hiss + pattering droplet impulses
		var rain_s: float = 0.0
		if rain_gain > 0.001:
			_lp_rain = _lp_rain * 0.76 + white * 0.24
			var rain_hp: float = white - _lp_rain
			if randf() < (_rain_01 * 0.0085):
				_rain_drop_env = maxf(_rain_drop_env, randf_range(0.25, 0.65))
			_rain_drop_env = maxf(0.0, _rain_drop_env - 48.0 * inv_sr)
			rain_s = (rain_hp * 0.80 + white * _rain_drop_env * 0.55) * rain_gain

		# 8) Delayed rolling low-frequency thunder rumble (40-95 Hz modulated filtered noise, ~3.2 s)
		var thunder_s: float = 0.0
		if _thunder_env > 0.003:
			_lp_thunder = _lp_thunder * 0.986 + white * 0.014
			_phase_thunder_lfo = fmod(_phase_thunder_lfo + 1.85 * inv_sr, 1.0)
			var th_freq: float = 48.0 + 42.0 * (0.5 + 0.5 * sin(_phase_thunder_lfo * TAU))
			_phase_thunder = fmod(_phase_thunder + th_freq * inv_sr, 1.0)
			var roll_mod: float = 0.68 + 0.32 * sin(_phase_thunder_lfo * TAU * 2.3)
			thunder_s = (sin(_phase_thunder * TAU) * 0.36 + _lp_thunder * 5.2) * _thunder_env * roll_mod * 0.42
			_thunder_env *= thunder_decay_per_sample
			if _thunder_env < 0.003:
				_thunder_env = 0.0

		# 9) Hollow plastic buoy knock + water splash burst
		var buoy_s: float = 0.0
		if _buoy_knock_env > 0.002 or _buoy_splash_env > 0.002:
			if _buoy_knock_env > 0.002:
				_phase_buoy = fmod(_phase_buoy + 195.0 * inv_sr, 1.0)
				var knock_tone: float = sin(_phase_buoy * TAU) * 0.65 + sin(_phase_buoy * TAU * 1.78) * 0.35
				buoy_s += knock_tone * _buoy_knock_env * 0.24
				_buoy_knock_env = maxf(0.0, _buoy_knock_env - 8.5 * inv_sr)
			if _buoy_splash_env > 0.002:
				buoy_s += ((white - _lp_noise) * 0.55 + _lp_noise * 1.15) * _buoy_splash_env * 0.20
				_buoy_splash_env = maxf(0.0, _buoy_splash_env - 2.3 * inv_sr)

		# 10) Distant harbor buoy bell metallic chime
		var bell_s: float = 0.0
		if _harbor_bell_env > 0.002 and bell_gain > 0.001:
			_phase_bell1 = fmod(_phase_bell1 + 432.0 * inv_sr, 1.0)
			_phase_bell2 = fmod(_phase_bell2 + 648.0 * inv_sr, 1.0)
			_phase_bell3 = fmod(_phase_bell3 + 874.0 * inv_sr, 1.0)
			bell_s = (sin(_phase_bell1 * TAU) * 0.58 + sin(_phase_bell2 * TAU) * 0.28 + sin(_phase_bell3 * TAU) * 0.14) * _harbor_bell_env * bell_gain
			_harbor_bell_env *= bell_decay_per_sample
			if _harbor_bell_env < 0.002:
				_harbor_bell_env = 0.0

		var out_sample: float = clampf(motor_s + wash_s + cav_s + slap_s + winch_s + wind_s + rain_s + thunder_s + buoy_s + bell_s, -0.82, 0.82)
		_playback.push_frame(Vector2(out_sample, out_sample))
