class_name SurfaceFX
extends Node3D

## Live surface hydrodynamics visual effects for USV vessels:
##   - Noise-textured, lighting-aware Kelvin V-wake diverging foam ribbon (custom fBM + cellular shader)
##   - Realistic bow spray curtain & wave-slamming splash GPUParticles3D
##   - High-speed waterjet arching Rooster Tail plume GPUParticles3D
##   - Subtle aerated surface churn at ROV tether water entry point during tether drag

const MAX_TRAIL_POINTS: int = 56
const TRAIL_MAX_AGE_S: float = 4.5
const SAMPLE_INTERVAL_S: float = 0.070

const WAKE_SHADER_CODE: String = """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, unshaded;

uniform float sim_time = 0.0;
uniform float night_factor : hint_range(0.0, 1.0) = 0.0;
uniform vec3 sun_color : source_color = vec3(1.0, 0.96, 0.90);
uniform float foam_scale = 2.6;
uniform float churn_speed = 0.65;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.57);
	return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
	float h1 = hash21(p);
	float h2 = hash21(p + vec2(19.3, 47.1));
	return vec2(h1, h2);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

float fbm(vec2 p) {
	float val = 0.0;
	float amp = 0.5;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 3; i++) {
		val += amp * vnoise(p);
		p = rot * p * 2.04 + vec2(11.3, 6.7);
		amp *= 0.5;
	}
	return val;
}

float cell_lace(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 nb = vec2(float(x), float(y));
			vec2 pt = nb + hash22(i + nb) * 0.78 + 0.11 - f;
			float d = dot(pt, pt);
			if (d < d1) {
				d2 = d1;
				d1 = d;
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	float edge = sqrt(d2) - sqrt(d1);
	return 1.0 - smoothstep(0.04, 0.28, edge);
}

void fragment() {
	// Per-vertex attributes packed into COLOR:
	//   r = age_t (0 fresh stern boil -> 1 old dissipating froth)
	//   g = is_arm (1.0 Kelvin V-arm, 0.0 central propwash)
	//   b = speed_norm (0..1)
	//   a = longitudinal fade envelope
	float age_t = clamp(COLOR.r, 0.0, 1.0);
	float is_arm = COLOR.g;
	float spd_n = clamp(COLOR.b, 0.0, 1.0);
	float env_alpha = clamp(COLOR.a, 0.0, 1.0);

	vec2 uv = UV;
	float lat_coord = (uv.x - 0.5) * (is_arm > 0.5 ? 3.2 : 4.2) * (1.0 - age_t * 0.22);
	vec2 flow_uv = vec2(lat_coord, uv.y * foam_scale);
	vec2 drift = vec2(
		sin(sim_time * 0.38 + uv.y * 1.35) * 0.16,
		-sim_time * churn_speed * (0.24 + 0.20 * (1.0 - age_t))
	);

	// Domain-warped lateral feathering completely eliminates rigid ribbon lines
	float warp = fbm(flow_uv * 0.85 + drift * 0.55);
	float u_warped = clamp(uv.x + (warp - 0.5) * 0.30, 0.0, 1.0);
	float edge_guard = smoothstep(0.0, 0.14, uv.x) * smoothstep(1.0, 0.86, uv.x);
	float lat_bell = pow(sin(u_warped * PI), is_arm > 0.5 ? 1.40 : 1.15) * edge_guard;

	// Multi-octave turbulent foam + lacy cellular sea froth
	float n_macro = fbm(flow_uv * 1.15 + drift + vec2(warp * 0.75, -warp * 0.55));
	float n_fine = fbm(flow_uv * 3.05 - drift * 1.30 + vec2(5.1, 8.9));
	float lace = cell_lace(flow_uv * 2.35 + vec2(warp * 0.52, drift.y * 0.65));

	// Fresh wake = dense aerated boil; older wake = breaks into delicate lacy sea froth
	float dissolve = mix(0.22, 0.62, pow(age_t, 0.85));
	float foam_field = (n_macro * 0.52 + n_fine * 0.26 + lace * 0.28) * (0.50 + 0.70 * lat_bell);
	float foam_mask = smoothstep(dissolve, dissolve + 0.28, foam_field);
	float froth_core = smoothstep(dissolve + 0.10, dissolve + 0.36, (n_fine * 0.42 + lace * 0.58) * (0.48 + 0.72 * lat_bell));
	float sub_veil = smoothstep(0.18, 0.68, n_macro * lat_bell) * (1.0 - age_t * 0.55) * 0.50;

	// Day/Sunset/Night lighting awareness (dim slate-silver ~0.18..0.28 luma at night, warm kiss at sunset)
	vec3 day_foam = mix(vec3(0.84, 0.92, 0.96), sun_color * 0.98, 0.32);
	vec3 night_foam = vec3(0.18, 0.24, 0.31) * mix(vec3(1.0), clamp(sun_color * 1.20, vec3(0.75), vec3(1.12)), 0.35);
	vec3 foam_col = mix(day_foam, night_foam, night_factor);

	vec3 day_veil = mix(vec3(0.20, 0.52, 0.64), sun_color * vec3(0.42, 0.62, 0.68), 0.24);
	vec3 night_veil = vec3(0.04, 0.08, 0.13);
	vec3 veil_col = mix(day_veil, night_veil, night_factor);

	float alpha = max(foam_mask * 0.92, sub_veil) * env_alpha;
	alpha *= mix(0.84, 1.12, spd_n) * mix(1.0, 0.74, night_factor);
	alpha = clamp(alpha, 0.0, 0.88);
	if (alpha < 0.008) {
		discard;
	}

	ALBEDO = mix(veil_col, foam_col, clamp(foam_mask * 0.70 + froth_core * 0.50, 0.0, 1.0));
	ALPHA = alpha;
}
"""

var _wake_mi: MeshInstance3D
var _wake_mesh: ImmediateMesh
var _wake_mat: ShaderMaterial

var _bow_splash: GPUParticles3D
var _bow_mat: StandardMaterial3D
var _bow_pm: ParticleProcessMaterial

var _rooster_tail: GPUParticles3D
var _rooster_mat: StandardMaterial3D
var _rooster_pm: ParticleProcessMaterial

var _tether_drag_splash: GPUParticles3D
var _tether_drag_mat: StandardMaterial3D

var _trail: Array[Dictionary] = []
var _sample_accum: float = 0.0
var _accum_dist_m: float = 0.0
var _last_night_factor: float = 0.0
var _last_sun_color: Color = Color(1.0, 0.96, 0.90)


func _ready() -> void:
	top_level = true # World-space FX node independent of parent vessel rotation/translation
	_setup_wake_mesh()
	_setup_particles()


func _setup_wake_mesh() -> void:
	_wake_mesh = ImmediateMesh.new()
	var wake_shader := Shader.new()
	wake_shader.code = WAKE_SHADER_CODE

	_wake_mat = ShaderMaterial.new()
	_wake_mat.shader = wake_shader
	_wake_mat.render_priority = 0 # Draws cleanly above water_surface.gdshader (render_priority = -2)
	_wake_mat.set_shader_parameter("sim_time", 0.0)
	_wake_mat.set_shader_parameter("night_factor", _last_night_factor)
	_wake_mat.set_shader_parameter("sun_color", Vector3(_last_sun_color.r, _last_sun_color.g, _last_sun_color.b))

	_wake_mi = MeshInstance3D.new()
	_wake_mi.name = "KelvinWakeRibbon"
	_wake_mi.mesh = _wake_mesh
	_wake_mi.material_override = _wake_mat
	_wake_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_wake_mi)


func _setup_particles() -> void:
	# Soft radial misty sea-spray texture (64x64) so droplets blend smoothly into continuous mist
	var spray_tex := GradientTexture2D.new()
	spray_tex.width = 64
	spray_tex.height = 64
	spray_tex.fill = GradientTexture2D.FILL_RADIAL
	spray_tex.fill_from = Vector2(0.5, 0.5)
	spray_tex.fill_to = Vector2(0.5, 0.0)
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.24, 0.56, 1.0])
	grad.colors = PackedColorArray([
		Color(0.96, 0.99, 1.0, 0.62),
		Color(0.86, 0.95, 1.0, 0.36),
		Color(0.70, 0.90, 0.98, 0.10),
		Color(0.58, 0.84, 0.96, 0.0),
	])
	spray_tex.gradient = grad

	# Lifetime opacity fade so spray dissipates into mist organically
	var life_grad := Gradient.new()
	life_grad.offsets = PackedFloat32Array([0.0, 0.14, 0.62, 1.0])
	life_grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.0),
		Color(0.94, 0.98, 1.0, 1.0),
		Color(0.80, 0.92, 0.98, 0.52),
		Color(0.66, 0.86, 0.96, 0.0),
	])
	var life_ramp := GradientTexture1D.new()
	life_ramp.gradient = life_grad

	# Expanding mist scale curve (tight spray core -> billowing sea mist)
	var bow_scale_curve := Curve.new()
	bow_scale_curve.add_point(Vector2(0.0, 0.55))
	bow_scale_curve.add_point(Vector2(0.45, 1.20))
	bow_scale_curve.add_point(Vector2(1.0, 1.75))
	var bow_scale_tex := CurveTexture.new()
	bow_scale_tex.curve = bow_scale_curve

	var plume_scale_curve := Curve.new()
	plume_scale_curve.add_point(Vector2(0.0, 0.50))
	plume_scale_curve.add_point(Vector2(0.42, 1.38))
	plume_scale_curve.add_point(Vector2(1.0, 2.05))
	var plume_scale_tex := CurveTexture.new()
	plume_scale_tex.curve = plume_scale_curve

	# 1) Bow spray curtain & wave-slamming burst emitter
	_bow_mat = StandardMaterial3D.new()
	_bow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bow_mat.albedo_texture = spray_tex
	_bow_mat.albedo_color = Color(0.88, 0.96, 1.0, 0.54)
	_bow_mat.vertex_color_use_as_albedo = true
	_bow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_bow_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_bow_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED

	var drop_mesh := QuadMesh.new()
	drop_mesh.size = Vector2(0.105, 0.105)
	drop_mesh.material = _bow_mat

	_bow_splash = GPUParticles3D.new()
	_bow_splash.name = "BowSplashParticles"
	_bow_splash.amount = 140
	_bow_splash.lifetime = 0.62
	_bow_splash.local_coords = false
	_bow_splash.emitting = false
	_bow_splash.one_shot = false
	_bow_splash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bow_splash.visibility_aabb = AABB(Vector3(-8.0, -4.0, -8.0), Vector3(16.0, 10.0, 16.0))
	_bow_splash.draw_pass_1 = drop_mesh
	_bow_pm = ParticleProcessMaterial.new()
	_bow_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_bow_pm.emission_box_extents = Vector3(0.28, 0.04, 0.16)
	_bow_pm.direction = Vector3(0.0, 0.88, 0.42)
	_bow_pm.spread = 64.0
	_bow_pm.initial_velocity_min = 1.15
	_bow_pm.initial_velocity_max = 3.10
	_bow_pm.gravity = Vector3(0.0, -9.2, 0.0)
	_bow_pm.damping_min = 0.45
	_bow_pm.damping_max = 1.10
	_bow_pm.scale_min = 0.65
	_bow_pm.scale_max = 1.35
	_bow_pm.scale_curve = bow_scale_tex
	_bow_pm.color = Color(0.92, 0.97, 1.0, 0.68)
	_bow_pm.color_ramp = life_ramp
	_bow_splash.process_material = _bow_pm
	add_child(_bow_splash)

	# 2) High-speed waterjet arching misty Rooster Tail plume
	_rooster_mat = StandardMaterial3D.new()
	_rooster_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_rooster_mat.albedo_texture = spray_tex
	_rooster_mat.albedo_color = Color(0.90, 0.97, 1.0, 0.60)
	_rooster_mat.vertex_color_use_as_albedo = true
	_rooster_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_rooster_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_rooster_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED

	var plume_mesh := QuadMesh.new()
	plume_mesh.size = Vector2(0.135, 0.135)
	plume_mesh.material = _rooster_mat

	_rooster_tail = GPUParticles3D.new()
	_rooster_tail.name = "RoosterTailPlume"
	_rooster_tail.amount = 160
	_rooster_tail.lifetime = 0.78
	_rooster_tail.local_coords = false
	_rooster_tail.emitting = false
	_rooster_tail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rooster_tail.visibility_aabb = AABB(Vector3(-10.0, -4.0, -10.0), Vector3(20.0, 10.0, 20.0))
	_rooster_tail.draw_pass_1 = plume_mesh
	_rooster_pm = ParticleProcessMaterial.new()
	_rooster_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_rooster_pm.emission_sphere_radius = 0.06
	_rooster_pm.direction = Vector3(0.0, 0.48, 1.0) # Sprays aft (+Z) and upward (+Y)
	_rooster_pm.spread = 14.0
	_rooster_pm.initial_velocity_min = 3.8
	_rooster_pm.initial_velocity_max = 7.8
	_rooster_pm.gravity = Vector3(0.0, -9.8, 0.0)
	_rooster_pm.damping_min = 0.65
	_rooster_pm.damping_max = 1.45
	_rooster_pm.scale_min = 0.68
	_rooster_pm.scale_max = 1.50
	_rooster_pm.scale_curve = plume_scale_tex
	_rooster_pm.color = Color(0.92, 0.98, 1.0, 0.72)
	_rooster_pm.color_ramp = life_ramp
	_rooster_tail.process_material = _rooster_pm
	add_child(_rooster_tail)

	# 3) Subtle aerated surface churn at ROV tether water entry point
	_tether_drag_mat = StandardMaterial3D.new()
	_tether_drag_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tether_drag_mat.albedo_texture = spray_tex
	_tether_drag_mat.albedo_color = Color(0.84, 0.94, 0.98, 0.46)
	_tether_drag_mat.vertex_color_use_as_albedo = true
	_tether_drag_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_tether_drag_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_tether_drag_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED

	var churn_mesh := QuadMesh.new()
	churn_mesh.size = Vector2(0.09, 0.09)
	churn_mesh.material = _tether_drag_mat

	_tether_drag_splash = GPUParticles3D.new()
	_tether_drag_splash.name = "TetherDragChurnFX"
	_tether_drag_splash.amount = 48
	_tether_drag_splash.lifetime = 0.52
	_tether_drag_splash.local_coords = false
	_tether_drag_splash.emitting = false
	_tether_drag_splash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tether_drag_splash.visibility_aabb = AABB(Vector3(-4.0, -2.0, -4.0), Vector3(8.0, 5.0, 8.0))
	_tether_drag_splash.draw_pass_1 = churn_mesh
	var tether_pm := ParticleProcessMaterial.new()
	tether_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	tether_pm.emission_ring_radius = 0.14
	tether_pm.emission_ring_inner_radius = 0.02
	tether_pm.emission_ring_height = 0.04
	tether_pm.direction = Vector3(0.0, 1.0, 0.0)
	tether_pm.spread = 72.0
	tether_pm.initial_velocity_min = 0.32
	tether_pm.initial_velocity_max = 1.05
	tether_pm.gravity = Vector3(0.0, -4.8, 0.0)
	tether_pm.damping_min = 0.8
	tether_pm.damping_max = 1.6
	tether_pm.scale_min = 0.55
	tether_pm.scale_max = 1.30
	tether_pm.scale_curve = bow_scale_tex
	tether_pm.color = Color(0.86, 0.95, 0.98, 0.58)
	tether_pm.color_ramp = life_ramp
	_tether_drag_splash.process_material = tether_pm
	add_child(_tether_drag_splash)


func get_last_night_factor() -> float:
	return _last_night_factor


func get_wake_material() -> Material:
	return _wake_mat


func is_tether_drag_fx_emitting() -> bool:
	return _tether_drag_splash != null and _tether_drag_splash.emitting


func clear_wake() -> void:
	_trail.clear()
	_sample_accum = 0.0
	_accum_dist_m = 0.0
	if _wake_mesh != null:
		_wake_mesh.clear_surfaces()
	if _bow_splash != null:
		_bow_splash.emitting = false
	if _rooster_tail != null:
		_rooster_tail.emitting = false
	if _tether_drag_splash != null:
		_tether_drag_splash.emitting = false


func _apply_lighting_state(night_factor: float, sun_color: Color, sim_time: float) -> void:
	var nf: float = clampf(night_factor, 0.0, 1.0)
	_last_night_factor = nf
	_last_sun_color = sun_color

	if _wake_mat != null:
		_wake_mat.set_shader_parameter("sim_time", sim_time)
		_wake_mat.set_shader_parameter("night_factor", nf)
		_wake_mat.set_shader_parameter("sun_color", Vector3(sun_color.r, sun_color.g, sun_color.b))

	var day_spray: Color = Color(0.90, 0.96, 1.0).lerp(sun_color, 0.28)
	var night_spray := Color(0.20, 0.27, 0.36)
	var spray_col: Color = day_spray.lerp(night_spray, nf)

	if _bow_mat != null:
		_bow_mat.albedo_color = Color(spray_col.r, spray_col.g, spray_col.b, lerpf(0.56, 0.34, nf))
	if _rooster_mat != null:
		var day_plume: Color = Color(0.92, 0.97, 1.0).lerp(sun_color, 0.24)
		var night_plume := Color(0.22, 0.29, 0.38)
		var plume_col: Color = day_plume.lerp(night_plume, nf)
		_rooster_mat.albedo_color = Color(plume_col.r, plume_col.g, plume_col.b, lerpf(0.62, 0.38, nf))
	if _tether_drag_mat != null:
		var day_churn: Color = Color(0.84, 0.94, 0.98).lerp(sun_color, 0.24)
		var night_churn := Color(0.18, 0.25, 0.33)
		var churn_col: Color = day_churn.lerp(night_churn, nf)
		_tether_drag_mat.albedo_color = Color(churn_col.r, churn_col.g, churn_col.b, lerpf(0.48, 0.30, nf))


func update_fx(
	delta: float,
	vessel: Node3D,
	speed_mps: float,
	wave_time: float,
	wave_amp: float,
	slam_intensity: float,
	rooster_intensity: float,
	hull_width: float,
	night_factor: float = 0.0,
	sun_color: Color = Color(1.0, 0.96, 0.90),
	tether_drag_active: bool = false,
	tether_anchor_world: Vector3 = Vector3.ZERO
) -> void:
	# Always sync day/night lighting uniforms even before tree check so state stays consistent
	_apply_lighting_state(night_factor, sun_color, wave_time)

	if vessel == null or not is_instance_valid(vessel) or not is_inside_tree():
		return

	var xform: Transform3D = vessel.global_transform
	var b_right: Vector3 = xform.basis.x
	var b_aft: Vector3 = xform.basis.z
	var b_right_xz := Vector3(b_right.x, 0.0, b_right.z)
	if b_right_xz.length_squared() < 1e-4:
		b_right_xz = Vector3.RIGHT
	else:
		b_right_xz = b_right_xz.normalized()

	var b_aft_xz := Vector3(b_aft.x, 0.0, b_aft.z)
	if b_aft_xz.length_squared() < 1e-4:
		b_aft_xz = Vector3.BACK
	else:
		b_aft_xz = b_aft_xz.normalized()

	var half_w: float = maxf(0.18, hull_width * 0.45)

	# 1) Age existing Kelvin wake points and drop expired samples (> TRAIL_MAX_AGE_S)
	var kept: Array[Dictionary] = []
	for pt in _trail:
		var new_age: float = float(pt["age"]) + delta
		if new_age < TRAIL_MAX_AGE_S:
			pt["age"] = new_age
			kept.append(pt)
	_trail = kept

	# 2) Sample new stern point when moving across the surface
	_sample_accum += delta
	if speed_mps > 0.65 and _sample_accum >= SAMPLE_INTERVAL_S:
		_sample_accum = 0.0
		var stern_center: Vector3 = xform.origin + b_aft_xz * 0.50
		var stern_xz := Vector3(stern_center.x, 0.0, stern_center.z)
		var step_d: float = 0.0
		if not _trail.is_empty():
			var prev_c: Vector3 = _trail[_trail.size() - 1]["center"] as Vector3
			var d_prev: float = stern_xz.distance_to(prev_c)
			if d_prev <= 6.0:
				step_d = d_prev
		_accum_dist_m += step_d
		_trail.append({
			"center": stern_xz,
			"right": b_right_xz,
			"half_w": half_w,
			"speed": clampf(speed_mps, 0.0, 10.0),
			"age": 0.0,
			"dist_m": _accum_dist_m,
		})
		if _trail.size() > MAX_TRAIL_POINTS:
			_trail.pop_front()

	# 3) Rebuild organic Kelvin V-wake foam ribbons (port arm, starboard arm, and center propwash)
	if _wake_mesh != null:
		_wake_mesh.clear_surfaces()
		if _trail.size() >= 2:
			_build_wake_ribbon(wave_time, wave_amp)

	# 4) Bow spray curtain + slamming burst particles
	if _bow_splash != null:
		var bow_pos: Vector3 = xform.origin - b_aft_xz * 0.54
		var bow_wy: float = UnderwaterWorld.get_wave_height(bow_pos.x, bow_pos.z, wave_time, wave_amp) if wave_amp > 0.001 else 0.0
		_bow_splash.global_position = Vector3(bow_pos.x, bow_wy + 0.06, bow_pos.z)
		_bow_splash.global_transform.basis = Basis.looking_at(-b_aft_xz, Vector3.UP)
		var speed_spray: float = clampf((speed_mps - 1.6) / 5.2, 0.0, 1.0)
		var slam_clamped: float = clampf(slam_intensity, 0.0, 1.0)
		var spray_amt: float = clampf(maxf(slam_clamped, speed_spray), 0.0, 1.0)
		if _bow_pm != null:
			_bow_pm.emission_box_extents = Vector3(half_w * 0.62, 0.04, 0.16)
			_bow_pm.initial_velocity_min = lerpf(1.05, 2.25, slam_clamped)
			_bow_pm.initial_velocity_max = lerpf(2.65, 5.10, maxf(slam_clamped, speed_spray * 0.65))
		_bow_splash.emitting = (spray_amt > 0.06)
		_bow_splash.amount_ratio = clampf(spray_amt, 0.12, 1.0)

	# 5) High-speed arching waterjet Rooster Tail plume
	if _rooster_tail != null:
		var jet_pos: Vector3 = xform.origin + b_aft_xz * 0.64
		var jet_wy: float = UnderwaterWorld.get_wave_height(jet_pos.x, jet_pos.z, wave_time, wave_amp) if wave_amp > 0.001 else 0.0
		_rooster_tail.global_position = Vector3(jet_pos.x, maxf(jet_pos.y, jet_wy + 0.05), jet_pos.z)
		_rooster_tail.global_transform.basis = Basis.looking_at(-b_aft_xz, Vector3.UP)
		var r_int: float = clampf(rooster_intensity, 0.0, 1.0)
		if _rooster_pm != null:
			_rooster_pm.initial_velocity_min = lerpf(2.8, 5.2, r_int)
			_rooster_pm.initial_velocity_max = lerpf(4.8, 8.8, r_int)
		_rooster_tail.emitting = (r_int > 0.08)
		_rooster_tail.amount_ratio = clampf(r_int, 0.12, 1.0)

	# 6) Subtle aerated water-entry churn when ROV tether is actively dragging / taut
	if _tether_drag_splash != null:
		if tether_drag_active:
			var entry_pos: Vector3 = tether_anchor_world
			if entry_pos.is_equal_approx(Vector3.ZERO) and xform.origin.length() > 4.0:
				entry_pos = xform.origin + b_aft_xz * 0.58
			var entry_wy: float = UnderwaterWorld.get_wave_height(entry_pos.x, entry_pos.z, wave_time, wave_amp) if wave_amp > 0.001 else 0.0
			_tether_drag_splash.global_position = Vector3(entry_pos.x, entry_wy + 0.03, entry_pos.z)
			_tether_drag_splash.emitting = true
			_tether_drag_splash.amount_ratio = clampf(0.45 + speed_mps * 0.10, 0.45, 1.0)
		else:
			_tether_drag_splash.emitting = false


func _build_wake_ribbon(wave_time: float, wave_amp: float) -> void:
	var n: int = _trail.size()
	var has_valid_seg: bool = false
	for i in range(n - 1):
		var d_chk: float = (_trail[i + 1]["center"] as Vector3).distance_to(_trail[i]["center"] as Vector3)
		if d_chk >= 0.10 and d_chk <= 6.0:
			has_valid_seg = true
			break
	if not has_valid_seg:
		return

	_wake_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)

	# Emit 3 organic strips: Port Kelvin V-arm (-1), Starboard Kelvin V-arm (+1), and Central Propwash (0)
	for arm in [-1.0, 1.0, 0.0]:
		for i in range(n - 1):
			var p0: Dictionary = _trail[i]
			var p1: Dictionary = _trail[i + 1]
			var seg_d: float = (p1["center"] as Vector3).distance_to(p0["center"] as Vector3)
			if seg_d < 0.10 or seg_d > 6.0:
				continue

			var q0: Dictionary = _sample_strip_edges(p0, arm, wave_time, wave_amp)
			var q1: Dictionary = _sample_strip_edges(p1, arm, wave_time, wave_amp)

			var c0: Color = q0["meta_color"] as Color
			var c1: Color = q1["meta_color"] as Color
			var v0: float = float(q0["v_along"])
			var v1: float = float(q1["v_along"])

			var l0: Vector3 = q0["left"] as Vector3
			var m0: Vector3 = q0["center"] as Vector3
			var r0: Vector3 = q0["right"] as Vector3
			var l1: Vector3 = q1["left"] as Vector3
			var m1: Vector3 = q1["center"] as Vector3
			var r1: Vector3 = q1["right"] as Vector3

			# Cross-section UVs: left = 0.0, crest = 0.5, right = 1.0; v = cumulative_dist_m * 0.45
			_wake_mesh.surface_set_normal(Vector3.UP); _wake_mesh.surface_set_uv(Vector2(0.0, v0)); _wake_mesh.surface_set_color(c0); _wake_mesh.surface_add_vertex(l0)
			_wake_mesh.surface_set_normal(Vector3.UP); _wake_mesh.surface_set_uv(Vector2(0.5, v0)); _wake_mesh.surface_set_color(c0); _wake_mesh.surface_add_vertex(m0)
			_wake_mesh.surface_set_normal(Vector3.UP); _wake_mesh.surface_set_uv(Vector2(0.5, v1)); _wake_mesh.surface_set_color(c1); _wake_mesh.surface_add_vertex(m1)

			_wake_mesh.surface_set_normal(Vector3.UP); _wake_mesh.surface_set_uv(Vector2(0.0, v0)); _wake_mesh.surface_set_color(c0); _wake_mesh.surface_add_vertex(l0)
			_wake_mesh.surface_set_normal(Vector3.UP); _wake_mesh.surface_set_uv(Vector2(0.5, v1)); _wake_mesh.surface_set_color(c1); _wake_mesh.surface_add_vertex(m1)
			_wake_mesh.surface_set_normal(Vector3.UP); _wake_mesh.surface_set_uv(Vector2(0.0, v1)); _wake_mesh.surface_set_color(c1); _wake_mesh.surface_add_vertex(l1)

			_wake_mesh.surface_set_normal(Vector3.UP); _wake_mesh.surface_set_uv(Vector2(0.5, v0)); _wake_mesh.surface_set_color(c0); _wake_mesh.surface_add_vertex(m0)
			_wake_mesh.surface_set_normal(Vector3.UP); _wake_mesh.surface_set_uv(Vector2(1.0, v0)); _wake_mesh.surface_set_color(c0); _wake_mesh.surface_add_vertex(r0)
			_wake_mesh.surface_set_normal(Vector3.UP); _wake_mesh.surface_set_uv(Vector2(1.0, v1)); _wake_mesh.surface_set_color(c1); _wake_mesh.surface_add_vertex(r1)

			_wake_mesh.surface_set_normal(Vector3.UP); _wake_mesh.surface_set_uv(Vector2(0.5, v0)); _wake_mesh.surface_set_color(c0); _wake_mesh.surface_add_vertex(m0)
			_wake_mesh.surface_set_normal(Vector3.UP); _wake_mesh.surface_set_uv(Vector2(1.0, v1)); _wake_mesh.surface_set_color(c1); _wake_mesh.surface_add_vertex(r1)
			_wake_mesh.surface_set_normal(Vector3.UP); _wake_mesh.surface_set_uv(Vector2(0.5, v1)); _wake_mesh.surface_set_color(c1); _wake_mesh.surface_add_vertex(m1)

	_wake_mesh.surface_end()


func _sample_strip_edges(pt: Dictionary, arm: float, wave_time: float, wave_amp: float) -> Dictionary:
	var age: float = float(pt["age"])
	var age_t: float = clampf(age / TRAIL_MAX_AGE_S, 0.0, 1.0)
	var spd: float = float(pt["speed"])
	var spd_fac: float = clampf(spd / 4.0, 0.25, 1.45)
	var spd_norm: float = clampf(spd / 7.5, 0.0, 1.0)
	var center: Vector3 = pt["center"] as Vector3
	var rdir: Vector3 = pt["right"] as Vector3
	var base_hw: float = float(pt["half_w"])
	var dist_m: float = float(pt.get("dist_m", 0.0))

	# Kelvin V-angle spread (~19.5 deg -> tan(19.5 deg) ≈ 0.354)
	var spread: float = base_hw + age * (0.28 + 0.14 * spd_fac)
	var ribbon_hw: float
	var offset: float
	var base_alpha: float
	var is_arm: float = 1.0 if absf(arm) > 0.5 else 0.0

	if is_arm > 0.5:
		offset = arm * spread
		# Generous organic width so noise-warped lateral feathering dissolves naturally
		ribbon_hw = 0.18 + age_t * 0.48 * spd_fac
		base_alpha = 0.72
	else:
		offset = 0.0
		ribbon_hw = base_hw * (0.72 + age_t * 0.95)
		base_alpha = 0.56

	var fade_in: float = smoothstep(0.0, 0.14, age)
	var fade_out: float = pow(1.0 - age_t, 1.45)
	var alpha: float = clampf(base_alpha * fade_in * fade_out * clampf(spd / 2.0, 0.22, 1.0), 0.0, 0.88)

	var p_left: Vector3 = center + rdir * (offset - ribbon_hw)
	var p_mid: Vector3 = center + rdir * offset
	var p_right: Vector3 = center + rdir * (offset + ribbon_hw)
	var y_l: float = (UnderwaterWorld.get_wave_height(p_left.x, p_left.z, wave_time, wave_amp) if wave_amp > 0.001 else 0.0) + 0.036
	var y_m: float = (UnderwaterWorld.get_wave_height(p_mid.x, p_mid.z, wave_time, wave_amp) if wave_amp > 0.001 else 0.0) + 0.040
	var y_r: float = (UnderwaterWorld.get_wave_height(p_right.x, p_right.z, wave_time, wave_amp) if wave_amp > 0.001 else 0.0) + 0.036

	return {
		"left": Vector3(p_left.x, y_l, p_left.z),
		"center": Vector3(p_mid.x, y_m, p_mid.z),
		"right": Vector3(p_right.x, y_r, p_right.z),
		"v_along": dist_m * 0.45,
		"meta_color": Color(age_t, is_arm, spd_norm, alpha),
	}
