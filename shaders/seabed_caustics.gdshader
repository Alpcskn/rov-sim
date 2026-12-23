shader_type spatial;
render_mode specular_schlick_ggx;

// Shadow-Aware Natural Seabed Shader with 3-Octave FBM Sediment/Gravel Detail & Sunlight Caustics
uniform vec4 sand_color : source_color = vec4(0.45, 0.44, 0.38, 1.0);
uniform vec4 rock_color : source_color = vec4(0.24, 0.28, 0.31, 1.0);
uniform vec4 moss_color : source_color = vec4(0.19, 0.27, 0.21, 1.0);
uniform vec4 caustic_color : source_color = vec4(0.54, 0.84, 0.96, 1.0);
uniform float caustic_intensity : hint_range(0.0, 2.5) = 0.72;
uniform float caustic_scale : hint_range(0.05, 1.5) = 0.25;
uniform float turbidity : hint_range(0.0, 1.0) = 0.14;

varying vec3 world_pos;
varying vec3 world_nrm;

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

float hash12(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm3(vec2 p) {
	float v = 0.0;
	v += 0.55 * vnoise(p);
	v += 0.30 * vnoise(p * 2.13 + vec2(11.3, 7.1));
	v += 0.15 * vnoise(p * 4.47 + vec2(-5.2, 19.4));
	return v;
}

float voronoi_caustic(vec2 x, float t) {
	vec2 n = floor(x);
	vec2 f = fract(x);
	float md1 = 8.0;
	float md2 = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = hash2(n + g);
			o = 0.5 + 0.42 * sin(t + 6.2831 * o);
			vec2 r = g + o - f;
			float d = dot(r, r);
			if (d < md1) {
				md2 = md1;
				md1 = d;
			} else if (d < md2) {
				md2 = d;
			}
		}
	}
	float edge = sqrt(md2) - sqrt(md1);
	return pow(clamp(1.0 - edge * 2.2, 0.0, 1.0), 3.4);
}

float sand_ripple_h(vec2 xz) {
	float warp = sin(xz.x * 0.65 + xz.y * 0.45) * 0.65;
	float r1 = sin(xz.x * 4.4 + xz.y * 1.8 + warp) * 0.5 + 0.5;
	float r2 = sin(xz.x * 10.2 - xz.y * 6.8) * 0.18;
	float rock_f = sin(xz.x * 2.0) * cos(xz.y * 2.2) * 0.45;
	return r1 * 0.62 + r2 + rock_f * 0.22;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float slope = smoothstep(0.54, 0.88, world_nrm.y);
	float macro_fbm = fbm3(world_pos.xz * 0.16);
	float grain_fbm = fbm3(world_pos.xz * 1.45);
	float strata = sin(world_pos.y * 4.2 + macro_fbm * 3.0) * 0.5 + 0.5;
	float moss_mask = smoothstep(0.46, 0.78, macro_fbm) * (1.0 - slope * 0.55);

	float eps = 0.09;
	float h0 = sand_ripple_h(world_pos.xz);
	float hx = sand_ripple_h(world_pos.xz + vec2(eps, 0.0));
	float hz = sand_ripple_h(world_pos.xz + vec2(0.0, eps));
	vec3 bump_w = normalize(vec3((h0 - hx) * (1.4 + (1.0 - slope) * 1.2), 1.0, (h0 - hz) * (1.4 + (1.0 - slope) * 1.2)));
	vec3 n_w = normalize(mix(world_nrm, bump_w, 0.45));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_w, 0.0)).xyz);

	vec3 rock_col = rock_color.rgb * (0.76 + strata * 0.26 + grain_fbm * 0.14);
	vec3 sand_col = sand_color.rgb * (0.82 + h0 * 0.14 + (macro_fbm - 0.5) * 0.22 + (grain_fbm - 0.5) * 0.12);
	vec3 base_col = mix(rock_col, sand_col, slope);
	base_col = mix(base_col, moss_color.rgb * (0.85 + grain_fbm * 0.25), moss_mask * 0.42);

	ALBEDO = clamp(base_col, vec3(0.0), vec3(1.0));
	ROUGHNESS = mix(0.86, 0.96, slope);
	METALLIC = 0.02;
}

void light() {
	float ndl = max(dot(NORMAL, LIGHT), 0.0);
	float atten_ndl = ndl * ATTENUATION;
	vec3 base_diff = LIGHT_COLOR * atten_ndl * (1.0 / 3.14159265);
	// Caustics ONLY appear where unshadowed directional sunlight reaches the seafloor (zero shadow glow!)
	if (LIGHT_IS_DIRECTIONAL && caustic_intensity > 0.001 && atten_ndl > 0.001) {
		float depth_m = max(0.0, -world_pos.y);
		float depth_fade = exp(-depth_m * (0.088 + turbidity * 0.09)) * clamp(world_nrm.y, 0.0, 1.0);
		float t = TIME * 0.95;
		float c1 = voronoi_caustic(world_pos.xz * caustic_scale, t);
		float c2 = voronoi_caustic(world_pos.xz * (caustic_scale * 1.6) + vec2(4.2, -2.7), -t * 0.80);
		float c_val = (c1 * 0.72 + c2 * 0.42) * caustic_intensity * depth_fade;
		DIFFUSE_LIGHT += base_diff * (vec3(1.0) + caustic_color.rgb * (c_val * 2.4));
		SPECULAR_LIGHT += caustic_color.rgb * LIGHT_COLOR * atten_ndl * (c_val * 0.14);
	} else {
		DIFFUSE_LIGHT += base_diff;
	}
}
