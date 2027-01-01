class_name WaterplaneBuoyancySolver
extends RefCounted

## Multi-station hydrostatic waterplane buoyancy, wave slamming, metacentric righting,
## anisotropic hull drag, Froude/Savitsky planing lift, and aerodynamic windage solver
## for USVs (monohull 15 stations, outrigger carrier 16 stations, catamaran 12 stations).
##
## Coordinate convention: -Z forward (bow), +Z aft (stern), +Y up, +X starboard.

const GRAVITY: float = 9.80665
const REF_WATER_RHO: float = 1025.0
const AIR_RHO: float = 1.225

var _stations: Array[Dictionary] = []
var _prev_submerged: PackedFloat32Array = PackedFloat32Array()
var _configured_variant: String = ""
var _configured_hull_type: String = ""
var _configured_dry_mass: float = 0.0
var _configured_length: float = 0.0
var _configured_beam: float = 0.0
var _waterplane_area_m2: float = 0.36
var _nominal_empty_draft_m: float = 0.072
var _nominal_empty_sub_frac: float = 0.30
var _keel_bottom_local_y: float = -0.115
var _freeboard_bias_m: float = 0.045


func configure(cfg) -> void:
	if cfg == null:
		return
	_configured_variant = str(cfg.variant_id)
	_configured_hull_type = str(cfg.hull_type)
	_configured_dry_mass = float(cfg.dry_mass_kg)
	_configured_length = float(cfg.length_m)
	_configured_beam = float(cfg.beam_m)
	_stations.clear()

	var L: float = maxf(0.6, float(cfg.length_m))
	var B: float = maxf(0.3, float(cfg.beam_m))
	var hull_type: String = str(cfg.hull_type)
	var v_empty: float = maxf(0.005, float(cfg.dry_mass_kg) / REF_WATER_RHO)

	var raw_stations: Array[Dictionary] = []
	var target_awp: float = 0.36
	var freeboard_bias: float = 0.045

	if hull_type == "catamaran":
		# 12 stations: 6 along port pontoon + 6 along starboard pontoon (scaled to beam_m)
		target_awp = clampf(L * B * 0.21, 0.30, 0.44)
		freeboard_bias = 0.048
		var z_fracs: Array[float] = [-0.40, -0.24, -0.08, 0.08, 0.24, 0.40]
		var w_fracs: Array[float] = [0.76, 1.04, 1.18, 1.18, 1.04, 0.80]
		var x_arm: float = clampf(B * 0.395, 0.30, 0.56)
		for side in [-1.0, 1.0]:
			for i in range(z_fracs.size()):
				var z: float = z_fracs[i] * L
				raw_stations.append({
					"x": side * x_arm,
					"z": z,
					"weight": w_fracs[i],
					"deadrise_off": 0.0,
					"is_bow": (i <= 1),
					"is_stern": (i >= 4),
				})
	elif hull_type == "outrigger":
		# 16 stations: 10 central hull (5 slices x port/stbd) + 6 outrigger pontoon (3 port + 3 stbd)
		target_awp = clampf(L * B * 0.23, 0.36, 0.52)
		freeboard_bias = 0.052
		var z_c: Array[float] = [-0.39, -0.20, 0.0, 0.20, 0.39]
		var w_c: Array[float] = [0.72, 1.02, 1.18, 1.08, 0.84]
		var central_hb: float = clampf(B * 0.28, 0.18, 0.36)
		var x_c_frac: Array[float] = [0.24, 0.58, 0.72, 0.72, 0.62]
		for i in range(z_c.size()):
			for side in [-1.0, 1.0]:
				raw_stations.append({
					"x": side * (central_hb * x_c_frac[i]),
					"z": z_c[i] * L,
					"weight": w_c[i],
					"deadrise_off": -0.008,
					"is_bow": (i <= 1),
					"is_stern": (i >= 3),
				})
		var z_o: Array[float] = [-0.26, 0.0, 0.26]
		var w_o: Array[float] = [0.58, 0.72, 0.58]
		var x_out: float = clampf(B * 0.43, 0.36, 0.62)
		for side in [-1.0, 1.0]:
			for i in range(z_o.size()):
				raw_stations.append({
					"x": side * x_out,
					"z": z_o[i] * L,
					"weight": w_o[i],
					"deadrise_off": 0.012,
					"is_bow": (i == 0),
					"is_stern": (i == 2),
				})
	else:
		# Monohull (Kemi Utras / Kemi Jet): 15 stations (5 slices x keel + port chine + stbd chine)
		target_awp = clampf(L * B * 0.40, 0.28, 0.44)
		freeboard_bias = 0.045
		var z_m: Array[float] = [-0.38, -0.19, 0.0, 0.19, 0.38]
		var w_keel: Array[float] = [0.70, 1.05, 1.22, 1.12, 0.82]
		var w_chine: Array[float] = [0.46, 0.82, 0.98, 0.92, 0.70]
		var chine_x_frac: Array[float] = [0.34, 0.78, 0.94, 0.92, 0.80]
		var hb: float = B * 0.5
		for i in range(z_m.size()):
			var z: float = z_m[i] * L
			raw_stations.append({
				"x": 0.0,
				"z": z,
				"weight": w_keel[i],
				"deadrise_off": -0.018, # Deep-V keel deeper than chines (~18 deg deadrise)
				"is_bow": (i <= 1),
				"is_stern": (i >= 3),
			})
			var cx: float = hb * chine_x_frac[i]
			for side in [-1.0, 1.0]:
				raw_stations.append({
					"x": side * cx,
					"z": z,
					"weight": w_chine[i],
					"deadrise_off": 0.009,
					"is_bow": (i <= 1),
					"is_stern": (i >= 3),
				})

	# Normalize station areas to exact target_awp and center longitudinal buoyancy moment at calm trim
	var total_w: float = 0.0
	for s in raw_stations:
		total_w += float(s["weight"])
	total_w = maxf(0.001, total_w)

	_waterplane_area_m2 = target_awp
	_freeboard_bias_m = freeboard_bias
	var base_draft: float = v_empty / target_awp # ~0.064..0.074 m -> dry recessed bay even with stowed ROV
	var station_h: float = 0.24 # Vertical buoyant envelope height (supports dry mass + heavy stowed ROV)

	# Compute initial equilibrium volume with deadrise offsets so empty equilibrium sits cleanly at y = +freeboard_bias
	var avg_off: float = 0.0
	for s in raw_stations:
		var a_i: float = target_awp * (float(s["weight"]) / total_w)
		s["area"] = a_i
		avg_off += a_i * float(s["deadrise_off"])
	avg_off /= target_awp

	# Compute weighted Z centroid so calm-water trim sits dead level at 0 deg pitch
	var z_moment: float = 0.0
	var vol_check: float = 0.0
	for s in raw_stations:
		var y_bot: float = -(base_draft + freeboard_bias - (float(s["deadrise_off"]) - avg_off))
		y_bot = minf(y_bot, -(freeboard_bias + 0.025))
		s["y_bot"] = y_bot
		var sub0: float = clampf(-(y_bot + freeboard_bias), 0.0, station_h)
		vol_check += float(s["area"]) * sub0
		z_moment += float(s["area"]) * sub0 * float(s["z"])

	var z_shift: float = z_moment / maxf(1e-5, vol_check)
	var vol_scale: float = v_empty / maxf(1e-5, vol_check)
	var min_y_bot: float = 0.0

	for s in raw_stations:
		var a_i: float = float(s["area"]) * vol_scale
		var y_bot: float = float(s["y_bot"])
		var y_center: float = y_bot + station_h * 0.5
		min_y_bot = minf(min_y_bot, y_bot)
		_stations.append({
			"local_pos": Vector3(float(s["x"]), y_center, float(s["z"]) - z_shift),
			"area_m2": a_i,
			"height_m": station_h,
			"y_bot": y_bot,
			"is_bow": bool(s["is_bow"]),
			"is_stern": bool(s["is_stern"]),
		})

	_waterplane_area_m2 = target_awp * vol_scale
	_keel_bottom_local_y = min_y_bot
	_nominal_empty_draft_m = -(min_y_bot + freeboard_bias)
	_nominal_empty_sub_frac = clampf(base_draft / station_h, 0.15, 0.65)
	_prev_submerged.resize(_stations.size())
	_prev_submerged.fill(_nominal_empty_sub_frac)


func get_station_count() -> int:
	return _stations.size()


func compute_hull_forces(
	body: RigidBody3D,
	cfg,
	stowed_mass_kg: float,
	wave_time: float,
	wave_amp: float,
	water_rho: float,
	surface_current: Vector3,
	wind_vel: Vector3
) -> Dictionary:
	if body == null or cfg == null:
		return {
			"force": Vector3.ZERO,
			"torque": Vector3.ZERO,
			"submerged_fraction": 0.0,
			"draft_m": 0.0,
			"froude": 0.0,
			"slam_intensity": 0.0,
			"stern_submerged": 0.0,
		}
	if _stations.is_empty() or _configured_variant != str(cfg.variant_id) or _configured_hull_type != str(cfg.hull_type) or absf(_configured_dry_mass - float(cfg.dry_mass_kg)) > 0.05 or absf(_configured_length - float(cfg.length_m)) > 0.02 or absf(_configured_beam - float(cfg.beam_m)) > 0.02:
		configure(cfg)

	var xform: Transform3D = body.global_transform
	var b_basis: Basis = xform.basis
	var body_pos: Vector3 = xform.origin
	var lin_vel: Vector3 = body.linear_velocity
	var ang_vel: Vector3 = body.angular_velocity
	var total_mass: float = maxf(2.0, float(cfg.dry_mass_kg) + maxf(0.0, stowed_mass_kg))
	var rho: float = clampf(water_rho, 950.0, 1100.0)

	# 1) Multi-station buoyancy, vertical waterplane damping & bow slamming
	var total_force := Vector3.ZERO
	var total_torque := Vector3.ZERO
	var total_area: float = 0.0
	var sub_area_accum: float = 0.0
	var stern_sub_accum: float = 0.0
	var stern_count: int = 0
	var max_slam: float = 0.0
	var keel_draft_sum: float = 0.0
	var keel_draft_count: int = 0

	# Heave critical damping tuned cleanly for 60 Hz explicit/symplectic stability
	var k_heave: float = rho * GRAVITY * _waterplane_area_m2
	var c_heave_total: float = 0.62 * 2.0 * sqrt(maxf(1.0, k_heave * total_mass))
	c_heave_total = minf(c_heave_total, total_mass * 24.0)

	var n_st: int = _stations.size()
	for i in range(n_st):
		var st: Dictionary = _stations[i]
		var lp: Vector3 = st["local_pos"] as Vector3
		var area_i: float = float(st["area_m2"])
		var h_i: float = float(st["height_m"])
		var half_h: float = h_i * 0.5

		var wp: Vector3 = xform * lp
		var wave_y: float = UnderwaterWorld.get_wave_height(wp.x, wp.z, wave_time, wave_amp) if wave_amp > 0.001 else 0.0
		var wave_y_next: float = UnderwaterWorld.get_wave_height(wp.x, wp.z, wave_time + 0.04, wave_amp) if wave_amp > 0.001 else 0.0
		var wave_vy: float = (wave_y_next - wave_y) * 25.0

		var bottom_y: float = wp.y - half_h
		var sub_depth: float = clampf(wave_y - bottom_y, 0.0, h_i)
		var sub_frac_i: float = sub_depth / h_i

		total_area += area_i
		sub_area_accum += area_i * sub_frac_i
		keel_draft_sum += maxf(0.0, wave_y - bottom_y)
		keel_draft_count += 1

		if bool(st["is_stern"]):
			stern_sub_accum += sub_frac_i
			stern_count += 1

		if sub_depth > 0.0001:
			var r_world: Vector3 = wp - body_pos
			var pt_vel: Vector3 = lin_vel + ang_vel.cross(r_world)
			var rel_vy: float = pt_vel.y - wave_vy

			# Archimedes upward force
			var f_buoy: float = rho * GRAVITY * area_i * sub_depth

			# Vertical waterplane heave damping
			var area_ratio: float = area_i / maxf(0.01, _waterplane_area_m2)
			var damp_scale: float = clampf(0.35 + 0.65 * sub_frac_i, 0.35, 1.0)
			var f_damp_y: float = -rel_vy * (c_heave_total * area_ratio * damp_scale)
			# Quadratic splash damping for large heave velocity
			f_damp_y += -rel_vy * absf(rel_vy) * (area_i * 42.0)

			# Bow slamming impulse on fast water re-entry
			var prev_s: float = _prev_submerged[i]
			if bool(st["is_bow"]) and prev_s <= 0.04 and sub_frac_i > 0.05 and rel_vy < -0.45:
				var slam_v: float = clampf((-rel_vy - 0.35) / 2.2, 0.0, 1.0)
				max_slam = maxf(max_slam, slam_v)
				f_damp_y += slam_v * total_mass * 3.8 * area_ratio * float(n_st) * 0.25

			var fy_total: float = clampf(f_buoy + f_damp_y, -total_mass * 30.0 * area_ratio, total_mass * 65.0 * area_ratio)
			var f_vec := Vector3(0.0, fy_total, 0.0)
			total_force += f_vec
			total_torque += r_world.cross(f_vec)

		_prev_submerged[i] = sub_frac_i

	var sub_frac: float = clampf(sub_area_accum / maxf(0.01, total_area), 0.0, 1.0)
	var stern_sub: float = clampf(stern_sub_accum / maxf(1.0, float(stern_count)), 0.0, 1.0)
	var mean_draft_m: float = keel_draft_sum / maxf(1.0, float(keel_draft_count))

	# 2) Metacentric CoB-CoG righting torque + gentle self-righting so vessel never stays inverted
	var up_body: Vector3 = b_basis.y
	var righting_axis: Vector3 = up_body.cross(Vector3.UP)
	var righting_sin: float = righting_axis.length()
	var gm_factor: float = 1.65 if str(cfg.hull_type) == "catamaran" else (1.45 if str(cfg.hull_type) == "outrigger" else 1.05)
	var bg_eff: float = 0.14 * gm_factor
	var righting_mag: float = total_mass * GRAVITY * bg_eff * maxf(0.30, minf(1.0, sub_frac * 2.2))
	if righting_sin > 1e-4:
		total_torque += (righting_axis / righting_sin) * (righting_sin * righting_mag)
	# Self-righting recovery boost if rolled past 85 deg or upside-down
	if up_body.y < 0.08:
		var roll_dir: Vector3 = righting_axis.normalized() if righting_sin > 0.08 else b_basis.z.normalized()
		var invert_fac: float = clampf((0.08 - up_body.y) / 1.08, 0.0, 1.0)
		total_torque += roll_dir * (total_mass * GRAVITY * 0.22 * (0.4 + 0.8 * invert_fac))

	# 3) Relative water velocity, Froude number & Savitsky Planing Lift
	var v_rel_world: Vector3 = lin_vel - surface_current
	var v_rel_local: Vector3 = b_basis.inverse() * v_rel_world
	var v_fwd: float = -v_rel_local.z # -Z is bow forward
	var v_sway: float = v_rel_local.x # +X is starboard
	var v_heave: float = v_rel_local.y

	var safe_stowed_kg: float = maxf(0.0, stowed_mass_kg)
	var carries_rov: bool = safe_stowed_kg > 1.0
	var is_jet_variant: bool = (str(cfg.variant_id) == "kemi_jet" or str(cfg.propulsion_type) == "waterjet")
	# Realistic hydrodynamic + deck-cradle drag penalty when carrying an ROV (+16% base, +34% on Kemi Jet)
	var rov_drag_mul: float = (1.34 if is_jet_variant else 1.16) if carries_rov else 1.0

	var l_wl: float = maxf(0.55, float(cfg.length_m) * 0.94)
	var froude: float = maxf(0.0, v_fwd) / sqrt(GRAVITY * l_wl)

	var planing_t: float = 0.0
	var eff_planing_t: float = 0.0
	if bool(cfg.planing_enabled) and sub_frac > 0.03 and v_fwd > 1.5:
		# Heavy stowed payload delays planing transition and suppresses dynamic planing lift above 5 kg
		var payload_ratio: float = clampf(safe_stowed_kg / maxf(1.0, float(cfg.max_payload_kg)), 0.0, 1.2)
		var fr_onset: float = 0.85 + payload_ratio * 0.30
		var fr_full: float = 1.55 + payload_ratio * 0.38
		planing_t = smoothstep(fr_onset, fr_full, froude)

		var planing_lift_mul: float = 1.0
		if safe_stowed_kg > 5.0:
			var heavy_t: float = clampf((safe_stowed_kg - 5.0) / maxf(1.0, float(cfg.max_payload_kg) - 5.0), 0.0, 1.0)
			planing_lift_mul = lerpf(1.0, 0.28, heavy_t)
		eff_planing_t = planing_t * planing_lift_mul

		# Dynamic hydrodynamic lift (Savitsky-style) lifts forward chine onto plane while keeping stern jet intake wet
		var lift_cap: float = total_mass * GRAVITY * 0.24 * planing_lift_mul
		var dyn_lift: float = clampf(0.5 * rho * 0.022 * v_fwd * v_fwd * eff_planing_t, 0.0, lift_cap)
		var lift_world := Vector3(0.0, dyn_lift, 0.0)
		total_force += lift_world

		# Trim pitch moment: nose-up (+X local torque pitches -Z bow upward to +3.5..5.0 deg)
		var target_trim_deg: float = lerpf(1.6, 4.4, eff_planing_t)
		var current_pitch_deg: float = rad_to_deg(asin(clampf(-b_basis.z.y, -1.0, 1.0)))
		var pitch_err_rad: float = deg_to_rad(target_trim_deg - current_pitch_deg)
		var trim_torque_local := Vector3(clampf(pitch_err_rad * total_mass * 2.6, -18.0, 26.0) * eff_planing_t, 0.0, 0.0)
		total_torque += b_basis * trim_torque_local

	# 4) Anisotropic hydrodynamic hull drag (calibrated from vessel top speed + wetted fraction)
	var wetted_scale: float = clampf(sub_frac / maxf(0.12, _nominal_empty_sub_frac), 0.18, 1.85)
	if sub_frac < 0.01:
		wetted_scale = 0.0
	# Longitudinal wetted surface scales sub-linearly with displacement (~S ∝ ∇^0.52) so ROV-loaded
	# hulls sit deeper and lose ~15-22% speed (with stronger penalty on Kemi Jet).
	var wetted_lon: float = pow(wetted_scale, 0.52) if wetted_scale > 0.0 else 0.0

	var max_v: float = maxf(1.5, float(cfg.max_speed_mps))
	var max_t: float = maxf(30.0, float(cfg.max_thrust_fwd_n))
	var c_lin_lon: float = clampf(0.028 * max_t / max_v * 3.0, 2.4, 6.5)

	# Steady-state target quadratic drag at max_v
	var c_quad_at_max: float = maxf(1.2, (max_t - c_lin_lon * max_v) / (max_v * max_v))
	var c_quad_lon: float = c_quad_at_max
	if bool(cfg.planing_enabled):
		# Displacement drag higher before planing, drops cleanly onto plane calibrated to max_speed_mps (~16 kt solo)
		var c_quad_disp: float = c_quad_at_max * 1.85
		# Wave-making hump bump around Fr ~ 0.68
		var hump_d: float = exp(-pow((froude - 0.68) / 0.26, 2.0)) * 0.22
		# Compensate for ~24% reduced solo planing draft (0.76^0.52 ≈ 0.867) so solo top speed lands at ~15-16 kt
		var c_quad_plane_comp: float = c_quad_at_max / 0.88
		c_quad_lon = lerpf(c_quad_disp * (1.0 + hump_d), c_quad_plane_comp, eff_planing_t)
	else:
		# Subtle hump drag rise near displacement speed limit
		var hump_d: float = exp(-pow((froude - 0.72) / 0.30, 2.0)) * 0.14
		c_quad_lon *= (1.0 + hump_d)

	# Reverse drag is ~1.35x higher than forward bow entry
	var lon_dir_mul: float = 1.0 if v_fwd >= 0.0 else 1.35
	var f_drag_z: float = -v_rel_local.z * (c_lin_lon + c_quad_lon * absf(v_rel_local.z) * lon_dir_mul) * wetted_lon * rov_drag_mul

	# Lateral keel drag (~8x stronger than longitudinal!) for crisp rail-like cornering
	var c_lin_lat: float = c_lin_lon * 5.2
	var c_quad_lat: float = maxf(c_quad_at_max * 8.2, 42.0)
	var f_drag_x: float = -v_sway * (c_lin_lat + c_quad_lat * absf(v_sway)) * wetted_scale

	# Small residual local heave drag
	var f_drag_y: float = -v_heave * (c_lin_lon * 1.6) * wetted_scale

	var drag_local := Vector3(f_drag_x, f_drag_y, f_drag_z)
	total_force += b_basis * drag_local

	# Inward carving heel torque in high-speed V-hull turns:
	# Turning right (starboard): boat slides port (v_sway < 0) -> f_drag_x > 0 -> roll starboard down (negative local Z torque).
	var carve_arm: float = 0.085 if str(cfg.hull_type) == "monohull" else (0.042 if str(cfg.hull_type) == "outrigger" else 0.025)
	var carve_speed_fac: float = clampf(absf(v_fwd) / 2.2, 0.0, 1.35)
	var carve_torque_z: float = -f_drag_x * carve_arm * carve_speed_fac
	total_torque += b_basis * Vector3(0.0, 0.0, clampf(carve_torque_z, -24.0, 24.0))

	# 5) Hydrodynamic rotational damping (roll, pitch, yaw)
	var ang_local: Vector3 = b_basis.inverse() * ang_vel
	var d_scale: float = clampf(0.25 + 0.75 * wetted_scale, 0.12, 1.55)
	var c_pitch: float = total_mass * 0.48 * d_scale
	var c_roll: float = total_mass * (0.42 if str(cfg.hull_type) != "monohull" else 0.28) * d_scale
	var c_yaw_lin: float = total_mass * (0.42 if str(cfg.hull_type) == "catamaran" else 0.34) * d_scale
	var c_yaw_quad: float = c_yaw_lin * 0.65

	var ang_damp_local := Vector3(
		-ang_local.x * (c_pitch + c_pitch * 0.35 * absf(ang_local.x)),
		-ang_local.y * (c_yaw_lin + c_yaw_quad * absf(ang_local.y)),
		-ang_local.z * (c_roll + c_roll * 0.35 * absf(ang_local.z))
	)
	total_torque += b_basis * ang_damp_local

	# 6) Aerodynamic windage on above-water superstructure (+ stowed ROV deck windage)
	var v_air_world: Vector3 = wind_vel - lin_vel
	if v_air_world.length_squared() > 0.01:
		var v_air_local: Vector3 = b_basis.inverse() * v_air_world
		var a_front: float = float(cfg.beam_m) * float(cfg.height_m) * 0.58
		var a_side: float = float(cfg.length_m) * float(cfg.height_m) * 0.62
		if carries_rov:
			var load_wind_scale: float = clampf(safe_stowed_kg / 12.0, 0.35, 1.35)
			var deck_drag_extra: float = 0.095 if is_jet_variant else 0.065
			a_front += deck_drag_extra * load_wind_scale
			a_side += (deck_drag_extra * 1.35) * load_wind_scale
		var fx_w: float = 0.5 * AIR_RHO * 1.05 * a_side * v_air_local.x * absf(v_air_local.x)
		var fz_w: float = 0.5 * AIR_RHO * 0.85 * a_front * v_air_local.z * absf(v_air_local.z)
		var f_wind_world: Vector3 = b_basis * Vector3(fx_w, 0.0, fz_w)
		total_force += f_wind_world
		# Center of wind pressure sits slightly above deck and slightly aft -> subtle weathercocking
		var wind_arm_world: Vector3 = b_basis * Vector3(0.0, 0.18, 0.06)
		total_torque += wind_arm_world.cross(f_wind_world)

	return {
		"force": total_force,
		"torque": total_torque,
		"submerged_fraction": sub_frac,
		"draft_m": mean_draft_m,
		"froude": froude,
		"slam_intensity": max_slam,
		"stern_submerged": stern_sub,
		"planing_factor": eff_planing_t,
		"rov_drag_mul": rov_drag_mul,
	}
