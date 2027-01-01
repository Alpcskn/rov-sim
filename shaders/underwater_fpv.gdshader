shader_type canvas_item;

uniform vec2 preview_size = vec2(320.0, 180.0);

uniform float depth_m : hint_range(0.0, 80.0) = 2.0;
uniform float turbidity : hint_range(0.0, 1.0) = 0.14;
uniform bool isp_correction = false;
uniform int vision_mode = 0;
uniform bool lights_on = true;
uniform float light_level : hint_range(0.0, 1.0) = 1.0;
uniform int env_profile = 0;
uniform float backscatter_glare : hint_range(0.0, 1.0) = 0.0;
uniform float dome_scratch_level : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 centered = UV - vec2(0.5);
	float r2 = dot(centered, centered);
	vec2 shift = centered * 0.0014;
	float cr = texture(TEXTURE, clamp(UV + shift, vec2(0.001), vec2(0.999))).r;
	float cg = texture(TEXTURE, UV).g;
	float cb = texture(TEXTURE, clamp(UV - shift, vec2(0.001), vec2(0.999))).b;
	vec3 col = vec3(cr, cg, cb);

	float eff_depth = max(0.0, depth_m) * (lights_on ? mix(0.90, 0.55, light_level) : 0.96);
	float att_r = exp(-eff_depth * 0.052);
	col.r *= mix(0.45, 1.0, att_r);

	vec3 water_tint = mix(vec3(0.045, 0.23, 0.38), vec3(0.006, 0.024, 0.062), clamp(depth_m / 28.0, 0.0, 1.0));
	float haze = clamp(turbidity * 0.055 + depth_m * 0.0008, 0.0, 0.10);
	if (env_profile == 1) {
		water_tint = vec3(0.004, 0.012, 0.026);
		haze = 0.04;
		if (light_level < 0.06 && vision_mode != 2 && vision_mode != 3) {
			float mx = max(col.r, max(col.g, col.b));
			col *= mix(0.16, 1.0, smoothstep(0.32, 0.68, mx));
		}
	} else if (env_profile == 2) {
		water_tint = mix(vec3(0.16, 0.19, 0.095), vec3(0.045, 0.055, 0.028), clamp(depth_m / 18.0, 0.0, 1.0));
		haze = clamp(0.13 + turbidity * 0.17, 0.13, 0.32);
	} else if (env_profile == 3) {
		water_tint = mix(vec3(0.05, 0.25, 0.27), vec3(0.008, 0.045, 0.058), clamp(depth_m / 24.0, 0.0, 1.0));
		haze = clamp(0.04 + turbidity * 0.075, 0.04, 0.14);
	} else if (env_profile == 4) {
		water_tint = vec3(0.10, 0.34, 0.45);
		haze = 0.02;
	}
	col = mix(col, water_tint, haze);

	if (backscatter_glare > 0.01 && vision_mode != 3) {
		float d_c = length((UV - vec2(0.5, 0.54)) * vec2(1.1, 1.0));
		float lobe = clamp(exp(-d_c * d_c * 3.4), 0.0, 1.0);
		vec3 glare_col = (env_profile == 2) ? vec3(0.62, 0.57, 0.34) : vec3(0.54, 0.72, 0.82);
		col = mix(col, glare_col, clamp(backscatter_glare * (0.25 + lobe * 0.72), 0.0, 0.76));
	}

	if (vision_mode == 1 || (vision_mode == 0 && isp_correction)) {
		float red_boost = clamp(1.0 / max(0.70, mix(0.70, 1.0, att_r)), 1.0, 1.6);
		col.r = clamp(col.r * red_boost, 0.0, 1.0);
		col = clamp((col - 0.5) * 1.12 + 0.5, 0.0, 1.0);
	} else if (vision_mode == 2) {
		float lum = dot(col, vec3(0.299, 0.587, 0.114));
		float gain_nvg = (env_profile == 1) ? 2.5 : 1.45;
		float boosted = clamp(pow(lum * gain_nvg + 0.05, 0.85), 0.0, 1.0);
		col = vec3(boosted * 0.22, boosted * 0.90, boosted * 0.46);
	} else if (vision_mode == 3) {
		float lum = dot(col, vec3(0.299, 0.587, 0.114));
		float heat = clamp(pow(lum * 1.25, 0.9), 0.0, 1.0);
		col = mix(vec3(0.14, 0.16, 0.17), vec3(0.82, 0.20, 0.22), clamp(heat * 1.25, 0.0, 1.0));
		col = mix(col, vec3(0.98, 0.92, 0.82), smoothstep(0.65, 1.0, heat));
	}

	if (dome_scratch_level > 0.01) {
		vec2 cp = UV - vec2(0.74, 0.28);
		float cr_dist = length(cp * vec2(1.5, 1.0));
		float spokes = abs(sin(atan(cp.y, cp.x) * 5.0 + sin(cr_dist * 14.0) * 0.6));
		float cm = clamp(smoothstep(0.032, 0.0, spokes) * smoothstep(0.40 * dome_scratch_level + 0.06, 0.01, cr_dist) * dome_scratch_level, 0.0, 1.0);
		col = mix(col, vec3(0.88, 0.96, 1.0), cm * 0.65);
	}

	float vig = 1.0 - r2 * 0.16;
	col *= clamp(vig, 0.84, 1.0);
	// Clip the image itself to the inside of the rounded picture-in-picture frame.
	vec2 corner = abs(UV - 0.5) * preview_size - 0.5 * preview_size + vec2(12.0);
	float mask = 1.0 - smoothstep(11.25, 12.25, length(max(corner, vec2(0.0))));
	COLOR = vec4(clamp(col, 0.0, 1.0), mask);
}
