shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float depth_m : hint_range(0.0, 80.0) = 2.0;
uniform float turbidity : hint_range(0.0, 1.0) = 0.14;
uniform bool isp_correction = false;
uniform int vision_mode = 0; // 0: RAW OPTICAL, 1: X-ROV ISP, 2: NVG GREEN, 3: CRIMSON THERMAL/EDGE
uniform bool lights_on = true;
uniform float light_level : hint_range(0.0, 1.0) = 1.0;
uniform int env_profile = 0; // 0: OPEN_SEA, 1: NIGHT_DIVE, 2: TURBID_LAKE, 3: COASTAL_REEF, 4: TEST_POOL
uniform float backscatter_glare : hint_range(0.0, 1.0) = 0.0;
uniform float dome_scratch_level : hint_range(0.0, 1.0) = 0.0;
uniform float shutter_flash : hint_range(0.0, 1.0) = 0.0;
uniform float impact_flash : hint_range(0.0, 1.0) = 0.0;
uniform float silt_cloud : hint_range(0.0, 1.0) = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float smooth_noise(vec2 uv) {
	vec2 i = floor(uv);
	vec2 f = fract(uv);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

void fragment() {
	vec2 centered = SCREEN_UV - vec2(0.5);
	float r2 = dot(centered, centered);

	// Subtle crisp optical glass lens refraction + acrylic dome crack refraction when damaged!
	vec2 uv_dist = SCREEN_UV + centered * (r2 * 0.014);
	float crack_mask = 0.0;
	if (dome_scratch_level > 0.01) {
		// Impact crack epicenter in upper-right quadrant of acrylic dome
		vec2 cp = SCREEN_UV - vec2(0.74, 0.28);
		float cr_dist = length(cp * vec2(1.5, 1.0));
		float ang = atan(cp.y, cp.x);
		float spokes = abs(sin(ang * 5.0 + sin(cr_dist * 14.0) * 0.6));
		float radial_crack = smoothstep(0.032, 0.0, spokes) * smoothstep(0.42 * dome_scratch_level + 0.08, 0.01, cr_dist);
		float ring_crack = smoothstep(0.012, 0.0, abs(cr_dist - 0.11 * dome_scratch_level)) * smoothstep(0.35, 0.6, dome_scratch_level);
		// Fine abrasion scratches across lens face
		float sc1 = smoothstep(0.004, 0.0, abs((SCREEN_UV.y - 0.34) - (SCREEN_UV.x - 0.55) * 0.52)) * smoothstep(0.38, 0.05, length(SCREEN_UV - vec2(0.62, 0.38)));
		float sc2 = smoothstep(0.0035, 0.0, abs((SCREEN_UV.y - 0.62) + (SCREEN_UV.x - 0.36) * 0.38)) * smoothstep(0.28, 0.04, length(SCREEN_UV - vec2(0.36, 0.62)));
		crack_mask = clamp((radial_crack * 0.95 + ring_crack * 0.85 + (sc1 + sc2) * 0.65) * dome_scratch_level, 0.0, 1.0);
		uv_dist += normalize(cp + vec2(0.0001)) * (crack_mask * 0.012);
	}
	vec2 shift = centered * (0.0012 + r2 * 0.0015);
	float cr = texture(screen_tex, clamp(uv_dist + shift, vec2(0.001), vec2(0.999))).r;
	float cg = texture(screen_tex, clamp(uv_dist, vec2(0.001), vec2(0.999))).g;
	float cb = texture(screen_tex, clamp(uv_dist - shift, vec2(0.001), vec2(0.999))).b;
	vec3 col = vec3(cr, cg, cb);

	// Wavelength attenuation (Beer-Lambert: red drops rapidly with depth, blue penetrates farthest)
	float eff_depth = max(0.0, depth_m) * (lights_on ? mix(0.90, 0.55, light_level) : 0.96);
	float att_r = exp(-eff_depth * 0.052);
	float att_g = exp(-eff_depth * 0.020);
	float att_b = exp(-eff_depth * 0.011);

	col.r *= mix(0.42, 1.0, att_r);
	col.g *= mix(0.76, 1.0, att_g);
	col.b *= mix(0.84, 1.0, att_b);

	// Environment-specific subtle underwater optical scatter (3D fog & sky already handle depth sorting!)
	vec3 water_tint = mix(vec3(0.045, 0.23, 0.38), vec3(0.006, 0.024, 0.062), clamp(depth_m / 28.0, 0.0, 1.0));
	float haze = clamp(turbidity * 0.055 + depth_m * 0.0008, 0.0, 0.10);
	if (env_profile == 1) {
		// NIGHT_DIVE: deep midnight-navy ocean darkness + subtle low-light CMOS camera sensor grain
		water_tint = vec3(0.004, 0.012, 0.026);
		haze = clamp(0.03 + turbidity * 0.05, 0.0, 0.12);
		if (light_level < 0.06 && vision_mode != 2 && vision_mode != 3) {
			float mx = max(col.r, max(col.g, col.b));
			float mn = min(col.r, min(col.g, col.b));
			float emissive_keep = smoothstep(0.32, 0.68, mx) * (0.45 + 0.55 * clamp((mx - mn) * 2.5, 0.0, 1.0));
			col *= mix(0.14, 1.0, emissive_keep);
		}
		float grain = (hash21(SCREEN_UV * vec2(640.0, 360.0) + vec2(fract(TIME * 17.3), fract(TIME * 11.7))) - 0.5) * 0.026;
		col += vec3(grain * 0.85, grain * 0.95, grain * 1.10);
	} else if (env_profile == 2) {
		// TURBID_LAKE (Jerlov 3C): authentic desaturated dark slate-olive harbor/lake silt
		water_tint = mix(vec3(0.16, 0.19, 0.095), vec3(0.045, 0.055, 0.028), clamp(depth_m / 18.0, 0.0, 1.0));
		haze = clamp(0.13 + turbidity * 0.17, 0.13, 0.32);
	} else if (env_profile == 3) {
		// COASTAL_REEF (Jerlov II): natural Aegean / Marmara planktonic teal-emerald
		water_tint = mix(vec3(0.05, 0.25, 0.27), vec3(0.008, 0.045, 0.058), clamp(depth_m / 24.0, 0.0, 1.0));
		haze = clamp(0.04 + turbidity * 0.075, 0.04, 0.14);
	} else if (env_profile == 4) {
		// TEST_POOL: crystal-clear chlorinated freshwater calibration pool
		water_tint = vec3(0.10, 0.34, 0.45);
		haze = 0.02;
	}

	vec3 silt_tint = vec3(0.38, 0.36, 0.24);
	col = mix(col, water_tint, haze);
	col = mix(col, silt_tint, clamp(silt_cloud * 0.32, 0.0, 0.36));

	// Realistic Headlamp Backscatter Glare (high LED power in turbid/silty water blinds optical contrast!)
	if (backscatter_glare > 0.01 && vision_mode != 3) {
		float d_left = length((SCREEN_UV - vec2(0.31, 0.56)) * vec2(1.25, 1.0));
		float d_right = length((SCREEN_UV - vec2(0.69, 0.56)) * vec2(1.25, 1.0));
		float d_center = length((SCREEN_UV - vec2(0.50, 0.54)) * vec2(1.05, 1.0));
		float beam_lobes = exp(-d_left * d_left * 5.2) + exp(-d_right * d_right * 5.2) + exp(-d_center * d_center * 3.0) * 0.55;
		beam_lobes = clamp(beam_lobes * 0.68, 0.0, 1.0);

		// Smooth drifting suspended particulate haze inside headlamp beam cones (zero blocky grid!)
		vec2 p_uv = SCREEN_UV * vec2(9.0, 6.0) + vec2(TIME * 0.14, -TIME * 0.09);
		float n1 = smooth_noise(p_uv);
		float n2 = smooth_noise(p_uv * 2.3 + vec2(-TIME * 0.18, TIME * 0.12));
		float particulate = (n1 * 0.65 + n2 * 0.35 - 0.5) * 0.22;
		float glare_amt = clamp(backscatter_glare * (0.28 + beam_lobes * 0.84 + particulate * beam_lobes), 0.0, 0.84);

		vec3 glare_col = (env_profile == 2)
			? vec3(0.62, 0.57, 0.34)
			: vec3(0.54, 0.72, 0.82);
		// Contrast washout + milky particulate bloom
		vec3 washed = mix(vec3(dot(col, vec3(0.3, 0.59, 0.11))), col, 1.0 - glare_amt * 0.55);
		col = mix(washed, glare_col, glare_amt * 0.72);
		col += glare_col * beam_lobes * backscatter_glare * 0.22;
	}

	// Mode 1: X-ROV ISP Crisp Contrast & True Color Restore
	if (vision_mode == 1 || (vision_mode == 0 && isp_correction)) {
		float red_boost = clamp(1.0 / max(0.68, mix(0.68, 1.0, att_r)), 1.0, 1.6);
		col.r = clamp(col.r * red_boost, 0.0, 1.0);
		col = clamp((col - 0.5) * 1.12 + 0.5, 0.0, 1.0);
	}
	// Mode 2: Soft Eye-Comfortable Sage-Green NVG Intensifier
	else if (vision_mode == 2) {
		float lum = dot(col, vec3(0.299, 0.587, 0.114));
		float gain_nvg = (env_profile == 1) ? 2.65 : 1.45;
		float boosted = clamp(pow(lum * gain_nvg + 0.05, 0.84), 0.0, 1.0);
		float scan = 0.975 + 0.025 * sin(SCREEN_UV.y * 520.0);
		col = vec3(boosted * 0.22, boosted * 0.90, boosted * 0.46) * scan;
	}
	// Mode 3: Clean Slate-Crimson Thermal & Edge Synthetic Vision
	else if (vision_mode == 3) {
		vec2 px = vec2(1.0 / 1280.0, 1.0 / 720.0) * 1.5;
		float l_c = dot(texture(screen_tex, uv_dist).rgb, vec3(0.3, 0.59, 0.11));
		float l_r = dot(texture(screen_tex, uv_dist + vec2(px.x, 0.0)).rgb, vec3(0.3, 0.59, 0.11));
		float l_u = dot(texture(screen_tex, uv_dist + vec2(0.0, px.y)).rgb, vec3(0.3, 0.59, 0.11));
		float edge = clamp((abs(l_c - l_r) + abs(l_c - l_u)) * 8.0, 0.0, 1.0);
		float heat = clamp(pow(l_c * 1.25, 0.9), 0.0, 1.0);
		vec3 slate_bg = vec3(0.14, 0.16, 0.17);
		vec3 mid_red = vec3(0.82, 0.20, 0.22);
		vec3 hot_hi = vec3(0.98, 0.92, 0.82);
		col = mix(slate_bg, mid_red, clamp(heat * 1.25, 0.0, 1.0));
		col = mix(col, hot_hi, smoothstep(0.65, 1.0, heat));
		col += vec3(0.16, 0.78, 0.48) * edge * 0.65;
	}

	// Ultra-subtle corner vignette (stronger only slightly in NIGHT_DIVE)
	float vig_str = (env_profile == 1) ? 0.34 : 0.16;
	float vig = 1.0 - r2 * vig_str;
	col *= clamp(vig, 0.72, 1.0);

	if (dome_scratch_level > 0.01 && crack_mask > 0.01) {
		// Bright internal specular light catch along acrylic micro-cracks & scratches
		vec3 glass_glint = mix(vec3(0.82, 0.92, 0.96), vec3(0.95, 0.98, 1.0), crack_mask);
		col = mix(col, glass_glint, clamp(crack_mask * 0.68, 0.0, 0.72));
	}

	if (impact_flash > 0.01) {
		float edge_m = smoothstep(0.12, 0.55, r2);
		col = mix(col, vec3(0.88, 0.16, 0.18), clamp(impact_flash * edge_m * 0.72, 0.0, 0.65));
	}

	if (shutter_flash > 0.01) {
		col = mix(col, vec3(1.0, 1.0, 1.0), clamp(shutter_flash * 0.85, 0.0, 0.85));
	}

	COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}
