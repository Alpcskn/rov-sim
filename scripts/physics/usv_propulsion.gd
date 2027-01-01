class_name USVPropulsion
extends RefCounted

## Surface vessel propulsion physics:
##   - Dual-propeller differential drive (Degz Kemi Utras, Kemi Carrier, BlueBoat 2x M200)
##     with true 360-deg zero-radius pivot and partial stern ventilation.
##   - Vectored Waterjet (Degz Kemi Jet) with ±30 deg steering nozzle, weak coasting rudder
##     (~18% authority at zero throttle), animated Reverse Bucket (~52% reverse efficiency),
##     and air-intake ventilation with 0.35 s repressurization recovery.

const MAX_NOZZLE_DEG: float = 30.0
const VENT_RECOVERY_SEC: float = 0.35

var _port_actual: float = 0.0
var _stbd_actual: float = 0.0
var _jet_actual: float = 0.0
var _nozzle_deg: float = 0.0
var _bucket_frac: float = 0.0
var _vent_recovery_timer: float = 0.0


func reset() -> void:
	_port_actual = 0.0
	_stbd_actual = 0.0
	_jet_actual = 0.0
	_nozzle_deg = 0.0
	_bucket_frac = 0.0
	_vent_recovery_timer = 0.0


func compute_propulsion(
	dt: float,
	body: RigidBody3D,
	cfg,
	throttle_cmd: float,
	steer_cmd: float,
	stern_submerged: float,
	forward_speed_mps: float
) -> Dictionary:
	if body == null or cfg == null:
		return {
			"force": Vector3.ZERO,
			"torque": Vector3.ZERO,
			"port_cmd": 0.0,
			"stbd_cmd": 0.0,
			"nozzle_deg": 0.0,
			"bucket_frac": 0.0,
			"ventilation": false,
			"rooster_intensity": 0.0,
			"power_w": 22.0,
		}

	var thr: float = clampf(throttle_cmd, -1.0, 1.0)
	var str_c: float = clampf(steer_cmd, -1.0, 1.0)
	var b_basis: Basis = body.global_transform.basis
	var max_fwd: float = maxf(20.0, float(cfg.max_thrust_fwd_n))
	var max_rev: float = maxf(15.0, float(cfg.max_thrust_rev_n))
	var is_jet: bool = (str(cfg.propulsion_type) == "waterjet" and str(cfg.variant_id) != "blueboat")
	var tau_resp: float = clampf(dt * 8.5, 0.0, 1.0)

	var force_local := Vector3.ZERO
	var torque_local := Vector3.ZERO
	var ventilation_active: bool = false
	var rooster_intensity: float = 0.0
	var power_w: float = 22.0 # Avionics + mast camera + RF link baseline

	if is_jet:
		# --- VECTORED WATERJET (Degz Kemi Jet) ---
		var bucket_target: float = clampf(-thr, 0.0, 1.0) if thr < -0.02 else 0.0
		_bucket_frac = lerpf(_bucket_frac, bucket_target, clampf(dt * 9.0, 0.0, 1.0))

		var nozzle_target: float = str_c * MAX_NOZZLE_DEG
		_nozzle_deg = lerpf(_nozzle_deg, nozzle_target, clampf(dt * 12.0, 0.0, 1.0))

		var pump_target: float = absf(thr)
		# Small minimum idle jet flow when actively steering near low throttle
		if pump_target < 0.05 and absf(str_c) > 0.05:
			pump_target = 0.0
		_jet_actual = lerpf(_jet_actual, pump_target, tau_resp)
		_port_actual = thr
		_stbd_actual = thr

		# Air intake ventilation when stern wave crest exposes flush bottom intake
		var intake_mul: float = 1.0
		if stern_submerged < 0.10:
			ventilation_active = true
			_vent_recovery_timer = VENT_RECOVERY_SEC
			intake_mul = 0.20
		elif _vent_recovery_timer > 0.0:
			_vent_recovery_timer = maxf(0.0, _vent_recovery_timer - dt)
			var rec_t: float = 1.0 - (_vent_recovery_timer / VENT_RECOVERY_SEC)
			intake_mul = lerpf(0.25, 1.0, rec_t)
			ventilation_active = (_vent_recovery_timer > VENT_RECOVERY_SEC * 0.45)

		var nozzle_rad: float = deg_to_rad(_nozzle_deg)
		var stern_arm_z: float = float(cfg.length_m) * 0.48

		if _bucket_frac > 0.05:
			# Reverse bucket deployed (~52% braking/reverse efficiency)
			var rev_eff: float = max_rev / max_fwd # ~0.51..0.53
			var rev_thrust: float = _jet_actual * max_fwd * rev_eff * intake_mul
			# Redirected forward-down jet produces +Z (aft) force on hull
			force_local.z += rev_thrust * cos(nozzle_rad * 0.5)
			# Reverse bucket deflects side jet slightly for reverse steering
			var rev_lat: float = rev_thrust * sin(nozzle_rad) * 0.45
			force_local.x += rev_lat
			torque_local.y += stern_arm_z * rev_lat
		else:
			# Forward vectored jet thrust
			var fwd_thrust: float = _jet_actual * max_fwd * intake_mul
			var fx_jet: float = -fwd_thrust * sin(nozzle_rad) # Steer right (+nozzle) -> stern pushed left (-X) -> bow turns right (-Y torque)
			var fz_jet: float = -fwd_thrust * cos(nozzle_rad)
			force_local.x += fx_jet
			force_local.z += fz_jet
			torque_local.y += stern_arm_z * fx_jet
			# Small bow-up thrust line moment (nozzle slightly below CoG)
			torque_local.x += -fz_jet * 0.025

		# Realistic weak skeg/rudder authority (~18%) when coasting at zero throttle
		if absf(forward_speed_mps) > 0.15 and absf(str_c) > 0.01:
			var coast_weight: float = clampf(1.0 - _jet_actual * 2.5, 0.12, 1.0)
			var skeg_f: float = -str_c * signf(forward_speed_mps) * 0.18 * (4.2 * absf(forward_speed_mps) + 2.6 * forward_speed_mps * forward_speed_mps) * coast_weight * clampf(stern_submerged * 2.5, 0.0, 1.0)
			force_local.x += skeg_f * 0.35
			torque_local.y += stern_arm_z * skeg_f

		# Rooster tail plume when jet pushes forward in water
		if not ventilation_active and _bucket_frac < 0.25 and _jet_actual > 0.12 and stern_submerged > 0.11:
			var spd_fac: float = clampf(maxf(0.0, forward_speed_mps) / 6.0, 0.0, 1.0)
			rooster_intensity = clampf(_jet_actual * (1.0 - _bucket_frac) * (0.35 + 0.65 * spd_fac), 0.0, 1.0)

		power_w = 24.0 + (_jet_actual * _jet_actual * 860.0 + _jet_actual * 45.0) * (0.65 if ventilation_active else 1.0)
	else:
		# --- DUAL-PROPELLER DIFFERENTIAL DRIVE (Kemi Utras / Kemi Carrier / BlueBoat 2x M200) ---
		_nozzle_deg = lerpf(_nozzle_deg, 0.0, tau_resp)
		_bucket_frac = lerpf(_bucket_frac, 0.0, tau_resp)

		# True 360-deg zero-radius pivot when throttle is near zero and steering is applied
		var port_target: float = clampf(thr + str_c, -1.0, 1.0)
		var stbd_target: float = clampf(thr - str_c, -1.0, 1.0)

		# Keep pure pivot balanced on spot by matching fwd/rev magnitude when throttle ~ 0
		if absf(thr) < 0.06 and absf(str_c) > 0.05:
			var rev_ratio: float = clampf(max_rev / max_fwd, 0.5, 1.0)
			if port_target > 0.0:
				port_target *= rev_ratio
			if stbd_target > 0.0:
				stbd_target *= rev_ratio

		_port_actual = lerpf(_port_actual, port_target, tau_resp)
		_stbd_actual = lerpf(_stbd_actual, stbd_target, tau_resp)

		# Partial ventilation if stern pops out of steep wave
		var prop_mul: float = 1.0
		if stern_submerged < 0.24:
			prop_mul = lerpf(0.45, 1.0, clampf(stern_submerged / 0.24, 0.0, 1.0))
			ventilation_active = (stern_submerged < 0.14)

		var half_fwd: float = max_fwd * 0.5
		var half_rev: float = max_rev * 0.5
		var t_port: float = (_port_actual * half_fwd if _port_actual >= 0.0 else _port_actual * half_rev) * prop_mul
		var t_stbd: float = (_stbd_actual * half_fwd if _stbd_actual >= 0.0 else _stbd_actual * half_rev) * prop_mul

		# Thruster lateral spacing scaled proportionally with vessel beam
		var x_arm: float = clampf(float(cfg.beam_m) * 0.395, 0.32, 0.54) if str(cfg.hull_type) == "catamaran" else (clampf(float(cfg.beam_m) * 0.22, 0.20, 0.32) if str(cfg.hull_type) == "outrigger" else clampf(float(cfg.beam_m) * 0.34, 0.16, 0.28))

		# Forward thrust is along -Z; port at -x_arm pushing -Z produces -Y torque (right turn)
		force_local.z = -(t_port + t_stbd)
		torque_local.y = -(t_port - t_stbd) * x_arm
		# Slight pitch trim from under-stern thruster offset
		torque_local.x = (t_port + t_stbd) * 0.035

		# Boost pivot torque authority cleanly for narrow monohull dual-Utras so 360-deg pivot is crisp
		if str(cfg.hull_type) == "monohull":
			torque_local.y *= 1.45

		var max_elec_w: float = 220.0 if str(cfg.variant_id) == "blueboat" else (350.0 if str(cfg.variant_id) == "kemi_carrier" else 310.0)
		var load_sq: float = 0.5 * (_port_actual * _port_actual + _stbd_actual * _stbd_actual)
		power_w = 20.0 + load_sq * max_elec_w

	var force_world: Vector3 = b_basis * force_local
	var torque_world: Vector3 = b_basis * torque_local

	return {
		"force": force_world,
		"torque": torque_world,
		"port_cmd": _port_actual,
		"stbd_cmd": _stbd_actual,
		"nozzle_deg": _nozzle_deg,
		"bucket_frac": _bucket_frac,
		"ventilation": ventilation_active,
		"rooster_intensity": rooster_intensity,
		"power_w": power_w,
	}
