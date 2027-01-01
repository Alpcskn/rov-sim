// Transparent draw priority (-2) is paired with AcrylicDome render_priority (+1) in UnderwaterWorld & PBRMaterials.
shader_type spatial;
render_mode blend_mix, cull_disabled, specular_schlick_ggx;

uniform vec4 shallow_color : source_color = vec4(0.12, 0.46, 0.66, 0.50);
uniform vec4 deep_color : source_color = vec4(0.03, 0.16, 0.32, 0.68);
uniform vec4 snell_sky_color : source_color = vec4(0.54, 0.78, 0.92, 1.0);
uniform vec4 snell_edge_color : source_color = vec4(0.04, 0.18, 0.32, 1.0);
uniform float snell_emission : hint_range(0.0, 1.0) = 0.24;
uniform vec4 above_sky_color : source_color = vec4(0.62, 0.82, 0.96, 1.0);
uniform float whitecap_strength : hint_range(0.0, 1.0) = 0.65;
uniform float wave_amp : hint_range(0.0, 0.8) = 0.14;
uniform float wave_speed : hint_range(0.1, 3.0) = 1.05;
uniform float sim_time = 0.0;

// Dynamic weather & day/night optional uniforms (safe sunlit defaults for non-USV maps)
uniform vec3 sun_dir = vec3(-0.22, 0.72, -0.45);
uniform vec3 sun_color : source_color = vec3(1.0, 0.96, 0.88);
uniform float sun_specular_str : hint_range(0.0, 3.0) = 1.15;
uniform float cloud_cover : hint_range(0.0, 1.0) = 0.20;
uniform float night_factor : hint_range(0.0, 1.0) = 0.0;
uniform vec3 sky_horizon_tint : source_color = vec3(0.38, 0.64, 0.86);

// Extended ocean surface uniforms (wind alignment, rain micro-ripples, sunlit crest SSS & waterline contact foam)
uniform vec2 wind_dir = vec2(0.78, 0.62);
uniform float wind_strength : hint_range(0.0, 1.0) = 0.20;
uniform float rain_01 : hint_range(0.0, 1.0) = 0.0;
uniform float subsurface_strength : hint_range(0.0, 1.5) = 0.85;
uniform float shore_foam_strength : hint_range(0.0, 1.0) = 0.72;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;

varying vec3 v_world_pos;
varying float v_radial_dist;

// CRITICAL INVARIANT: Must remain 100% mathematically identical to UnderwaterWorld.get_wave_height().
float wave_h(vec2 xz, float t) {
	float w1 = sin(xz.x * 0.32 + xz.y * 0.14 + t * 1.15) * 0.55;
	float w2 = cos(xz.y * 0.27 - xz.x * 0.18 + t * 0.92) * 0.35;
	float w3 = sin((xz.x - xz.y) * 0.62 + t * 1.65) * 0.16;
	return (w1 + w2 + w3) * wave_amp;
}

// Exact analytical gradient (dh/dx, dh/dz) of wave_h for crisp, sculptural wave slopes.
vec2 wave_grad(vec2 xz, float t) {
	float c1 = cos(xz.x * 0.32 + xz.y * 0.14 + t * 1.15) * 0.55;
	float s2 = sin(xz.y * 0.27 - xz.x * 0.18 + t * 0.92) * 0.35;
	float c3 = cos((xz.x - xz.y) * 0.62 + t * 1.65) * 0.16;
	float dh_dx = (c1 * 0.32 + s2 * 0.18 + c3 * 0.62) * wave_amp;
	float dh_dz = (c1 * 0.14 - s2 * 0.27 - c3 * 0.62) * wave_amp;
	return vec2(dh_dx, dh_dz);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float val = 0.0;
	float amp = 0.5;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 3; i++) {
		val += amp * vnoise(p);
		p = rot * p * 2.04 + vec2(13.7, 7.9);
		amp *= 0.5;
	}
	return val;
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = sim_time * wave_speed;
	float r_local = length(VERTEX.xz);
	// Exact physics-synced wave height everywhere within 320 m; gentle taper near 750 m outer horizon rim
	// keeps the far ocean edge razor-flat against the sky dome with zero sawtooth jitter.
	float horizon_taper = 1.0 - smoothstep(320.0, 730.0, r_local);
	VERTEX.y += wave_h(wp.xz, t) * horizon_taper;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_radial_dist = r_local;
}

void fragment() {
	float t = sim_time * wave_speed;
	float h0 = wave_h(v_world_pos.xz, t);

	// Preserve original underwater ripple normal for Snell's Window view
	float eps = 0.28;
	float r1_u = sin(v_world_pos.x * 2.0 + t * 1.8) * cos(v_world_pos.z * 1.8 - t * 1.5) * 0.04;
	float r2_u = sin(v_world_pos.x * 4.8 - v_world_pos.z * 4.2 + t * 2.4) * 0.025;
	vec3 wn;
	float slope_mag = 0.0;
	float norm_h = (wave_amp > 0.001) ? clamp(h0 / max(wave_amp * 0.95, 0.05), -1.0, 1.0) : 0.0;

	vec2 wdir = normalize(length(wind_dir) > 0.001 ? wind_dir : vec2(0.78, 0.62));
	vec2 wperp = vec2(-wdir.y, wdir.x);

	if (!FRONT_FACING) {
		float hx = wave_h(v_world_pos.xz + vec2(eps, 0.0), t);
		float hz = wave_h(v_world_pos.xz + vec2(0.0, eps), t);
		wn = -normalize(vec3((h0 - hx) * 0.42 + r1_u, 1.0, (h0 - hz) * 0.42 + r2_u));
	} else {
		vec2 grad = wave_grad(v_world_pos.xz, t);
		slope_mag = length(grad);

		// Wave-amplitude-driven crest sharpness gives swells a sculptural, volumetric Gerstner profile
		// while VERTEX.y stays 100% locked to wave_h().
		float amp_t = smoothstep(0.10, 0.68, wave_amp);
		float crest_sharp = mix(1.0, 1.48, smoothstep(-0.15, 0.85, norm_h) * amp_t);
		float slope_gain = mix(0.92, 1.32, amp_t) * crest_sharp;
		float far_normal_fade = 1.0 - smoothstep(260.0, 720.0, v_radial_dist);

		// Multi-directional analytical capillary ripples (distance-attenuated to prevent far shimmer)
		float detail_fade = 1.0 - smoothstep(42.0, 260.0, v_radial_dist);
		float chop_boost = mix(0.85, 1.80, smoothstep(0.12, 0.65, wave_amp)) * (0.85 + 0.35 * wind_strength);
		vec2 wp_w = vec2(dot(v_world_pos.xz, wdir), dot(v_world_pos.xz, wperp));
		float k1 = sin(v_world_pos.x * 0.72 + v_world_pos.z * 0.34 + t * 1.45);
		float k2 = cos(v_world_pos.x * 0.46 - v_world_pos.z * 0.88 + t * 1.18);
		float k3 = sin(wp_w.x * 1.85 + wp_w.y * 0.95 - t * 2.15);
		float k4 = cos(wp_w.x * 2.35 - wp_w.y * 1.75 + t * 2.55);
		float k5 = sin(v_world_pos.x * 3.95 + v_world_pos.z * 2.55 + t * 3.20);
		float k6 = cos(v_world_pos.x * 4.65 - v_world_pos.z * 3.85 - t * 2.85);
		float dx_cap = (k1 * 0.050 + k2 * 0.040 + k3 * 0.032 + k4 * 0.024 + k5 * 0.017 + k6 * 0.013) * chop_boost * detail_fade;
		float dz_cap = (k1 * 0.026 - k2 * 0.062 + k3 * 0.024 - k4 * 0.022 + k5 * 0.012 - k6 * 0.015) * chop_boost * detail_fade;

		// Subtle close-range raindrop impact ripples during storms
		if (rain_01 > 0.02 && v_radial_dist < 48.0) {
			float rain_fade = rain_01 * (1.0 - smoothstep(10.0, 46.0, v_radial_dist));
			float rp1 = sin(v_world_pos.x * 8.4 + t * 9.5) * cos(v_world_pos.z * 8.1 - t * 8.7);
			float rp2 = cos(v_world_pos.x * 11.7 - v_world_pos.z * 9.3 + t * 11.2);
			dx_cap += (rp1 * 0.028 + rp2 * 0.018) * rain_fade;
			dz_cap += (rp2 * 0.026 - rp1 * 0.020) * rain_fade;
		}

		wn = normalize(vec3(
			-grad.x * slope_gain * far_normal_fade + dx_cap,
			1.0,
			-grad.y * slope_gain * far_normal_fade + dz_cap
		));
	}

	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);

	float ndv = clamp(abs(dot(NORMAL, normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, 2.8);

	vec3 col = mix(deep_color.rgb, shallow_color.rgb, clamp(0.5 + h0 * 0.9 + r1_u * 1.2, 0.0, 1.0));
	float alpha = mix(shallow_color.a, deep_color.a, fresnel);
	vec3 emis = vec3(0.0);
	float rough_out = 0.08;
	float metal_out = 0.12;
	float spec_out = 0.50;

	// Environment-adaptive Snell's Window skylight when looking up from underwater (preserved intact)
	if (!FRONT_FACING) {
		float snell = smoothstep(0.18, 0.72, ndv);
		float shimmer = 0.92 + 0.08 * sin(v_world_pos.x * 0.7 + t * 1.6) * cos(v_world_pos.z * 0.6 - t * 1.3);
		vec3 sky_glow = snell_sky_color.rgb * shimmer;
		col = mix(snell_edge_color.rgb, sky_glow, snell);
		emis = sky_glow * snell * snell_emission;
		alpha = mix(0.62, 0.26, snell);
	} else {
		// Above-water dielectric ocean palette: deep sapphire-cobalt (sunny) -> steel-teal (cloudy/foggy) -> slate-navy (night/storm)
		metal_out = 0.0;
		spec_out = mix(0.56, 0.28, cloud_cover * 0.6);

		vec3 sunny_deep = vec3(0.006, 0.042, 0.135);
		vec3 sunny_mid = vec3(0.013, 0.108, 0.245);
		vec3 sunny_crest = vec3(0.028, 0.228, 0.340);

		vec3 overcast_deep = vec3(0.009, 0.033, 0.052);
		vec3 overcast_mid = vec3(0.022, 0.074, 0.102);
		vec3 overcast_crest = vec3(0.044, 0.124, 0.154);

		vec3 night_deep = vec3(0.003, 0.007, 0.020);
		vec3 night_mid = vec3(0.007, 0.017, 0.040);
		vec3 night_crest = vec3(0.015, 0.036, 0.064);

		float ov_t = clamp((cloud_cover - 0.18) / 0.78, 0.0, 1.0);
		vec3 surf_deep = mix(mix(sunny_deep, overcast_deep, ov_t), night_deep, night_factor);
		vec3 surf_mid = mix(mix(sunny_mid, overcast_mid, ov_t), night_mid, night_factor);
		vec3 surf_crest_tint = mix(mix(sunny_crest, overcast_crest, ov_t), night_crest, night_factor);

		float crest_grad = clamp(0.44 + norm_h * 0.42 + (wn.x + wn.z) * 0.28, 0.0, 1.0);
		col = mix(surf_deep, surf_mid, crest_grad);
		col = mix(col, surf_crest_tint, smoothstep(0.54, 1.0, crest_grad) * 0.62);

		vec3 view_dir_w = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
		vec3 sdir = normalize(length(sun_dir) > 0.0001 ? sun_dir : vec3(0.0, 1.0, 0.0));
		vec3 refl_w = reflect(-view_dir_w, wn);
		float sun_above = smoothstep(-0.04, 0.09, sdir.y);

		// Organic multi-layer whitecap crests + wind-aligned Langmuir foam streaks
		float sea_chop = smoothstep(0.20, 0.56, wave_amp);
		float steep_crest = smoothstep(0.14, 0.46, h0) * (0.55 + 0.65 * smoothstep(0.08, 0.24, slope_mag)) * sea_chop;
		vec2 foam_uv1 = v_world_pos.xz * 0.24 + wdir * (-t * 0.09);
		vec2 foam_uv2 = vec2(
			v_world_pos.x * 0.71 - v_world_pos.z * 0.71,
			v_world_pos.x * 0.71 + v_world_pos.z * 0.71
		) * 0.56 + wperp * (t * 0.11);
		float fn_macro = fbm(foam_uv1);
		float fn_lace = fbm(foam_uv2 + vec2(fn_macro * 0.9, -fn_macro * 0.6));
		float foam_pat = smoothstep(0.42, 0.74, fn_macro * 0.58 + fn_lace * 0.42);
		float crest_foam = steep_crest * foam_pat;

		// Wind-aligned Langmuir streaks stretched along wind_dir in windy/storm sea states
		vec2 lang_uv = vec2(dot(v_world_pos.xz, wdir) * 0.09 - t * 0.12, dot(v_world_pos.xz, wperp) * 0.42);
		float streak_n = fbm(lang_uv + vec2(0.0, fn_macro * 0.45));
		float wind_factor = max(smoothstep(0.36, 0.74, wave_amp), smoothstep(0.32, 0.85, wind_strength));
		float wind_streaks = smoothstep(0.58, 0.83, streak_n) * wind_factor * 0.34;

		// Subtle depth-aware waterline contact foam around piers, islands, hulls & buoys
		float shore_foam = 0.0;
		if (shore_foam_strength > 0.01 && v_radial_dist < 220.0) {
			float depth_raw = texture(depth_texture, SCREEN_UV).x;
			if (depth_raw > 0.00001 && depth_raw < 0.99999) {
				vec4 view_scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth_raw, 1.0);
				if (abs(view_scene.w) > 0.0001) {
					view_scene.xyz /= view_scene.w;
					vec3 world_scene = (INV_VIEW_MATRIX * vec4(view_scene.xyz, 1.0)).xyz;
					float vert_depth = v_world_pos.y - world_scene.y;
					float ray_dist = (-view_scene.z) - (-VERTEX.z);
					if (vert_depth > -0.04 && vert_depth < 0.14 && ray_dist > 0.0 && ray_dist < 0.28) {
						float contact_d = max(vert_depth, 0.0);
						float edge_band = 1.0 - smoothstep(0.01, 0.14, contact_d);
						float lap = 0.65 + 0.35 * sin(t * 2.4 - contact_d * 14.0 + fn_macro * 4.5);
						float edge_noise = smoothstep(0.36, 0.78, fn_lace * 0.65 + fn_macro * 0.35 + edge_band * 0.25);
						float calm_scale = mix(0.20, 1.0, smoothstep(0.05, 0.24, wave_amp));
						float dist_fade = 1.0 - smoothstep(130.0, 215.0, v_radial_dist);
						shore_foam = edge_band * lap * edge_noise * shore_foam_strength * calm_scale * dist_fade * 0.32;
					}
				}
			}
		}

		float foam = clamp((crest_foam + wind_streaks) * whitecap_strength + shore_foam, 0.0, 0.84);

		// Subsurface turquoise translucency on sunlit/backlit wave crests
		float back_lit = pow(max(dot(-view_dir_w, sdir), 0.0), 3.0);
		float side_lit = pow(max(dot(wn, sdir) * 0.5 + 0.5, 0.0), 1.6) * 0.42;
		float crest_thin = smoothstep(0.04, 0.86, norm_h) * smoothstep(0.07, 0.44, wave_amp);
		float sss_factor = crest_thin * (back_lit * 0.90 + side_lit) * sun_above * (1.0 - cloud_cover * 0.62) * (1.0 - night_factor * 0.92) * subsurface_strength;
		vec3 sss_tint = mix(vec3(0.025, 0.43, 0.46), vec3(0.12, 0.50, 0.44) * max(sun_color, vec3(0.35)), 0.32);
		col += sss_tint * sss_factor * (1.0 - foam * 0.78);

		// Physically-based Schlick Fresnel (F0 = 0.02) blending into realistic sky/horizon reflection
		float sky_fresnel = clamp(0.02 + 0.98 * pow(1.0 - ndv, 5.2), 0.0, 1.0);
		float refl_up = clamp(refl_w.y, 0.0, 1.0);
		vec3 sky_zen_est = mix(sky_horizon_tint * vec3(0.32, 0.56, 0.94), sky_horizon_tint * 0.68, cloud_cover);
		vec3 sky_refl_col = mix(sky_horizon_tint, sky_zen_est, pow(refl_up, 0.60) * 0.64);
		float horizon_dist_blend = smoothstep(240.0, 680.0, v_radial_dist);
		float fresnel_mix = clamp(sky_fresnel * mix(0.46, 0.36, cloud_cover * 0.45) + horizon_dist_blend * 0.56, 0.0, 0.92) * (1.0 - foam * 0.68);
		col = mix(col, sky_refl_col, fresnel_mix);

		// Lighting-aware foam coloration (sunlit/sunset warm white -> overcast slate -> dark moonlit silver)
		vec3 foam_lit = mix(vec3(0.87, 0.93, 0.98), sun_color, 0.24);
		vec3 foam_overcast = mix(foam_lit, vec3(0.68, 0.75, 0.80), ov_t * 0.40);
		vec3 foam_night = vec3(0.20, 0.26, 0.34);
		vec3 foam_col = mix(foam_overcast, foam_night, night_factor * 0.80);
		col = mix(col, foam_col, foam * 0.84);

		// Crisp solar / lunar specular glitter path in world space
		float sun_dot = max(dot(refl_w, sdir), 0.0);
		float spec_pow = mix(130.0, 34.0, cloud_cover);
		float sun_glint = pow(sun_dot, spec_pow) * sun_specular_str * (1.0 - cloud_cover * 0.74) * sun_above;
		float sun_broad = pow(sun_dot, 22.0) * 0.15 * (1.0 - cloud_cover * 0.76) * sun_above;
		float glint_night_scale = mix(1.0, 0.48, night_factor);
		float foam_mask = 1.0 - foam * 0.82;

		// Subtle horizon sky bounce + subsurface crest shimmer + specular glitter
		emis = sky_horizon_tint * max(sky_fresnel, horizon_dist_blend * 0.65) * mix(0.07, 0.13, night_factor) * (1.0 - foam * 0.55);
		emis += sss_tint * sss_factor * 0.20 * (1.0 - foam * 0.78);
		emis += sun_color * (sun_glint + sun_broad) * glint_night_scale * foam_mask;

		rough_out = mix(mix(0.08, 0.24, cloud_cover * 0.5), 0.54, foam);
		// Richly opaque above-water alpha (0.96..1.0) prevents shallow pier/land transparency bleed
		alpha = clamp(mix(0.965, 1.0, clamp(sky_fresnel * 1.45 + 0.22, 0.0, 1.0)) + foam * 0.04, 0.96, 1.0);
	}

	ALBEDO = col;
	EMISSION = emis;
	ROUGHNESS = rough_out;
	METALLIC = metal_out;
	SPECULAR = spec_out;
	ALPHA = alpha;
}
